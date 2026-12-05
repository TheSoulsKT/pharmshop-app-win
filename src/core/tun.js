'use strict';
// Режим TUN для Windows: tun2socks создаёт виртуальный адаптер (wintun) и отдаёт весь трафик в локальный SOCKS Xray.
// Нужны права администратора (адаптер и маршруты).
//
// Порядок запуска:
//   1. узнаём основной маршрут (шлюз и интерфейс);
//   2. до всяких изменений добавляем маршруты к IP серверов VPN через прежний шлюз, иначе трафик самого ядра уйдёт в туннель (петля);
//   3. запускаем tun2socks, ждём появления адаптера, задаём адрес, DNS и низкую метрику;
//   4. перенаправляем весь трафик двумя маршрутами 0.0.0.0/1 и 128.0.0.0/1 (основной маршрут не трогаем, поэтому откат простой);
//   5. то же для IPv6 — пакеты уходят в туннель, где ядро их блокирует (утечек мимо VPN нет).
// Все маршруты непостоянные: исчезают при перезагрузке, а маршруты через адаптер удаляются вместе с ним.

const { spawn: nodeSpawn, execFile, execFileSync } = require('child_process');
const { EventEmitter } = require('events');
const fs = require('fs');
const path = require('path');
const dns = require('dns').promises;
const net = require('net');

const NAME = 'PharmVPN';
const ADDR = '198.18.0.2';        // диапазон 198.18.0.0/15 зарезервирован для тестов и не встречается в обычных сетях
const MASK = '255.254.0.0';
const GW = '198.18.0.1';
const METRIC = '5';

function defaultRun(file, args) {
  return new Promise((resolve, reject) => {
    execFile(file, args, { windowsHide: true, timeout: 20000 }, (err, stdout, stderr) => {
      if (err) reject(new Error(((stderr || '') + (stdout || '') || err.message).toString().trim().split(/\r?\n/).slice(-3).join(' ')));
      else resolve(String(stdout));
    });
  });
}

function defaultRunSync(file, args) {
  try { execFileSync(file, args, { windowsHide: true, stdio: 'ignore', timeout: 10000 }); } catch (e) { /* уже удалено */ }
}

const ps = script => ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', script];

// основной IPv4-маршрут с наименьшей суммарной метрикой (адаптер самого VPN не учитываем)
const PS_ROUTE = `$r = Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceAlias -ne '${NAME}' } | ForEach-Object { $m = (Get-NetIPInterface -InterfaceIndex $_.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).InterfaceMetric; [pscustomobject]@{ NextHop = $_.NextHop; InterfaceIndex = $_.InterfaceIndex; M = $_.RouteMetric + $m } } | Sort-Object M | Select-Object -First 1 NextHop, InterfaceIndex; if ($r) { $r | ConvertTo-Json -Compress }`;
const PS_ADAPTER = `$a = Get-NetAdapter -Name '${NAME}' -ErrorAction SilentlyContinue; if ($a) { $a.ifIndex }`;

/** Есть ли права администратора (fltmc выполняется только в таком случае). */
async function isAdmin(run = defaultRun) {
  if (process.platform !== 'win32') return false;
  try { await run('fltmc.exe', []); return true; } catch (e) { return false; }
}

class Tun extends EventEmitter {
  /**
   * @param {object} o { dirs, log, run, runSync, spawn, resolve, adapterWaitMs }
   * run/runSync/spawn/resolve подменяются в тестах
   */
  constructor(o = {}) {
    super();
    this.dirs = o.dirs || [];
    this.log = o.log || (() => {});
    this.run = o.run || defaultRun;
    this.runSync = o.runSync || defaultRunSync;
    this.spawn = o.spawn || nodeSpawn;
    this.lookup = o.resolve || (h => dns.lookup(h, { all: true, family: 4 }).then(r => r.map(x => x.address)));
    this.adapterWaitMs = o.adapterWaitMs || 10000;
    this.proc = null;
    this.stopping = false;
    this.routes = [];
    this.tail = [];
  }

  binDir() {
    for (const d of this.dirs) {
      if (d && fs.existsSync(path.join(d, 'tun2socks.exe')) && fs.existsSync(path.join(d, 'wintun.dll'))) return d;
    }
    return null;
  }
  available() { return !!this.binDir(); }
  running() { return !!this.proc; }
  lastLines() { return this.tail.slice(-8).join('\n'); }

  /** host → IPv4. Имя нельзя резолвить внутри туннеля, поэтому находим адреса заранее. */
  async resolveHosts(hosts) {
    const pins = {};
    for (const h of new Set(hosts)) {
      if (net.isIPv4(h)) { pins[h] = h; continue; }
      if (net.isIPv6(h)) throw new Error(`Сервер ${h} имеет только IPv6-адрес: в режиме TUN такие серверы не поддерживаются`);
      let ips = [];
      try { ips = await this.lookup(h); } catch (e) { /* ниже понятная ошибка */ }
      if (!ips.length) throw new Error(`Не удалось определить IPv4-адрес сервера ${h}. Проверьте интернет`);
      pins[h] = ips[0];
    }
    return pins;
  }

  async defaultRoute() {
    const out = (await this.run('powershell.exe', ps(PS_ROUTE))).trim();
    let j = null;
    try { j = JSON.parse(out); } catch (e) { /* пусто */ }
    if (!j || !Number.isInteger(j.InterfaceIndex)) throw new Error('Не найден основной сетевой маршрут. Проверьте подключение к интернету');
    return { gateway: j.NextHop && j.NextHop !== '::' ? j.NextHop : '0.0.0.0', ifIndex: j.InterfaceIndex };
  }

  async waitAdapter(proc) {
    const t0 = Date.now();
    while (Date.now() - t0 < this.adapterWaitMs) {
      if (this.proc !== proc) throw new Error('tun2socks завершился при запуске:\n' + (this.lastLines() || 'без вывода'));
      let out = '';
      try { out = (await this.run('powershell.exe', ps(PS_ADAPTER))).trim(); } catch (e) { /* ещё нет */ }
      const idx = parseInt(out, 10);
      if (idx > 0) return idx;
      await new Promise(r => setTimeout(r, 300));
    }
    throw new Error('Адаптер TUN не появился за 10 секунд.\n' + (this.lastLines() || 'tun2socks ничего не вывел'));
  }

  async addRoute4(dest, mask, gateway, metric, ifIndex) {
    await this.run('route.exe', ['add', dest, 'mask', mask, gateway, 'metric', metric, 'if', String(ifIndex)]);
    this.routes.push({ v: 4, dest, mask });
  }

  /**
   * @param {object} o { socksPort, ips: string[] (IPv4 серверов VPN), dns: string }
   */
  async start(o) {
    if (this.proc) await this.stop();
    const dir = this.binDir();
    if (!dir) throw new Error('Не найдены tun2socks.exe и wintun.dll для режима TUN. Переустановите приложение');
    this.tail = [];
    this.routes = [];
    this.stopping = false;
    try {
      const gw = await this.defaultRoute();
      this.log('tun', `основной маршрут: шлюз ${gw.gateway}, интерфейс ${gw.ifIndex}`);

      // 1. серверы VPN — мимо туннеля
      for (const ip of new Set(o.ips)) await this.addRoute4(ip, '255.255.255.255', gw.gateway, '1', gw.ifIndex);

      // 2. адаптер
      const proc = this.spawn(path.join(dir, 'tun2socks.exe'),
        ['--device', `tun://${NAME}`, '--proxy', `socks5://127.0.0.1:${o.socksPort}`, '--loglevel', 'warn'],
        { cwd: dir, windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'] });
      this.proc = proc;
      const push = d => { for (const l of String(d).split(/\r?\n/)) if (l.trim()) { this.tail.push(l.trim()); if (this.tail.length > 100) this.tail.shift(); this.log('tun2socks', l.trim()); } };
      proc.stdout && proc.stdout.on('data', push);
      proc.stderr && proc.stderr.on('data', push);
      proc.on('error', e => push('spawn: ' + e.message));
      proc.on('exit', (code, sig) => {
        const expected = this.stopping;
        if (this.proc === proc) this.proc = null;
        this.emit('exit', { code, signal: sig, expected });
      });
      const idx = await this.waitAdapter(proc);

      // 3. адрес, DNS, метрика
      await this.run('netsh.exe', ['interface', 'ipv4', 'set', 'address', `name=${NAME}`, 'source=static', `address=${ADDR}`, `mask=${MASK}`]);
      await this.run('netsh.exe', ['interface', 'ipv4', 'set', 'dnsservers', `name=${NAME}`, 'source=static', `address=${o.dns}`, 'register=none', 'validate=no']);
      await this.run('netsh.exe', ['interface', 'ipv4', 'set', 'interface', `interface=${NAME}`, 'metric=1']);

      // 4. весь IPv4-трафик в туннель
      await this.addRoute4('0.0.0.0', '128.0.0.0', GW, METRIC, idx);
      await this.addRoute4('128.0.0.0', '128.0.0.0', GW, METRIC, idx);

      // 5. IPv6 уходит в туннель и блокируется ядром; если система не даёт добавить маршрут, остаётся предупреждение
      for (const prefix of ['::/1', '8000::/1']) {
        try {
          await this.run('netsh.exe', ['interface', 'ipv6', 'add', 'route', `prefix=${prefix}`, `interface=${idx}`, `metric=${METRIC}`, 'store=active']);
          this.routes.push({ v: 6, prefix, idx });
        } catch (e) { this.log('tun', `IPv6-маршрут ${prefix} не добавлен: ${e.message}`); }
      }
      this.log('tun', 'туннель поднят');
    } catch (e) {
      await this.stop();
      throw e;
    }
  }

  async stop() {
    this.stopping = true;
    const routes = this.routes.splice(0).reverse();
    for (const r of routes) {
      try {
        if (r.v === 4) await this.run('route.exe', ['delete', r.dest, 'mask', r.mask]);
        else await this.run('netsh.exe', ['interface', 'ipv6', 'delete', 'route', `prefix=${r.prefix}`, `interface=${r.idx}`]);
      } catch (e) { /* маршрут уже исчез вместе с адаптером */ }
    }
    const p = this.proc;
    if (p) {
      await new Promise(resolve => {
        const done = () => resolve();
        p.once('exit', done);
        this.run('taskkill.exe', ['/PID', String(p.pid), '/T', '/F']).catch(() => {});
        setTimeout(done, 3000);
      });
      if (this.proc === p) this.proc = null;
    }
  }

  /** Синхронная очистка при выходе из приложения. */
  stopSync() {
    this.stopping = true;
    for (const r of this.routes.splice(0).reverse()) {
      if (r.v === 4) this.runSync('route.exe', ['delete', r.dest, 'mask', r.mask]);
      else this.runSync('netsh.exe', ['interface', 'ipv6', 'delete', 'route', `prefix=${r.prefix}`, `interface=${r.idx}`]);
    }
    if (this.proc) this.runSync('taskkill.exe', ['/PID', String(this.proc.pid), '/T', '/F']);
    this.proc = null;
  }
}

module.exports = { Tun, isAdmin, NAME, GW, ADDR };
