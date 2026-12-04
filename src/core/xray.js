'use strict';
// Запуск и остановка xray.exe. Конфиг пишется во временный файл (в нём ключи сервера) и удаляется при остановке.

const { spawn, execFile } = require('child_process');
const fs = require('fs');
const path = require('path');
const { EventEmitter } = require('events');
const { tcpOnce } = require('./ping');

class Xray extends EventEmitter {
  /** @param {string[]} dirs каталоги, где ищем xray.exe; @param {string} runDir каталог для временных файлов */
  constructor(dirs, runDir) {
    super();
    this.dirs = dirs;
    this.runDir = runDir;
    this.proc = null;
    this.tail = [];
    this.stopping = false;
  }

  binDir() {
    const exe = process.platform === 'win32' ? 'xray.exe' : 'xray';
    for (const d of this.dirs) if (d && fs.existsSync(path.join(d, exe))) return d;
    return null;
  }
  available() { return !!this.binDir(); }
  geoAvailable() { const d = this.binDir(); return !!d && fs.existsSync(path.join(d, 'geoip.dat')); }
  running() { return !!this.proc; }
  lastLines() { return this.tail.slice(-12).join('\n'); }

  push(chunk) {
    for (const l of String(chunk).split(/\r?\n/)) {
      if (!l.trim()) continue;
      this.tail.push(l.trim());
      if (this.tail.length > 200) this.tail.shift();
      this.emit('line', l.trim());
    }
  }

  /** Проверяет конфиг командой `xray run -test`. */
  test(exe, cwd, cfgFile, env) {
    return new Promise((resolve, reject) => {
      execFile(exe, ['run', '-test', '-config', cfgFile], { cwd, env, windowsHide: true, timeout: 20000 }, (err, stdout, stderr) => {
        if (err) reject(new Error(((stdout || '') + (stderr || '')).trim().split(/\r?\n/).slice(-6).join('\n') || err.message));
        else resolve();
      });
    });
  }

  async start(configJson, probePort) {
    if (this.proc) await this.stop();
    const dir = this.binDir();
    if (!dir) throw new Error('Не найден xray.exe. Переустановите приложение или положите ядро в папку resources/xray');
    const exe = path.join(dir, process.platform === 'win32' ? 'xray.exe' : 'xray');
    fs.mkdirSync(this.runDir, { recursive: true });
    this.cfgFile = path.join(this.runDir, 'config.json');
    fs.writeFileSync(this.cfgFile, configJson, { mode: 0o600 });
    const env = Object.assign({}, process.env, { XRAY_LOCATION_ASSET: dir });
    this.tail = [];
    try {
      await this.test(exe, dir, this.cfgFile, env);
    } catch (e) {
      this.cleanup();
      throw new Error('Ядро отклонило конфиг:\n' + e.message);
    }
    this.stopping = false;
    const proc = spawn(exe, ['run', '-config', this.cfgFile], { cwd: dir, env, windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'] });
    this.proc = proc;
    proc.stdout.on('data', d => this.push(d));
    proc.stderr.on('data', d => this.push(d));
    proc.on('error', e => this.push('spawn: ' + e.message));
    proc.on('exit', (code, sig) => {
      const wasStopping = this.stopping;
      if (this.proc === proc) this.proc = null;
      this.cleanup();
      this.emit('exit', { code, signal: sig, expected: wasStopping });
    });
    // ждём, пока ядро откроет локальный порт (до 6 с)
    const t0 = Date.now();
    while (Date.now() - t0 < 6000) {
      if (this.proc !== proc) throw new Error('Ядро завершилось сразу после запуска:\n' + (this.lastLines() || 'без вывода'));
      if (await tcpOnce('127.0.0.1', probePort, 300) >= 0) return;
      await new Promise(r => setTimeout(r, 150));
    }
    await this.stop();
    throw new Error('Ядро не открыло локальный порт за 6 секунд:\n' + (this.lastLines() || 'без вывода'));
  }

  cleanup() { if (this.cfgFile) { try { fs.unlinkSync(this.cfgFile); } catch (e) { /* уже удалён */ } } }

  stop() {
    return new Promise(resolve => {
      const p = this.proc;
      if (!p) { this.cleanup(); resolve(); return; }
      this.stopping = true;
      p.once('exit', () => resolve());
      try {
        if (process.platform === 'win32') execFile('taskkill', ['/PID', String(p.pid), '/T', '/F'], { windowsHide: true }, () => {});
        else p.kill('SIGTERM');
      } catch (e) { /* уже завершён */ }
      setTimeout(() => { try { p.kill('SIGKILL'); } catch (e) { /* уже завершён */ } resolve(); }, 3000);
    });
  }

  /** Синхронная остановка на выходе из приложения. */
  stopSync() {
    const p = this.proc;
    if (p) {
      this.stopping = true;
      try {
        if (process.platform === 'win32') require('child_process').execFileSync('taskkill', ['/PID', String(p.pid), '/T', '/F'], { windowsHide: true, stdio: 'ignore' });
        else p.kill('SIGKILL');
      } catch (e) { /* уже завершён */ }
    }
    this.cleanup();
  }
}

module.exports = { Xray };
