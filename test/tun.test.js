'use strict';
// Проверка логики TUN без Windows: команды подменены, проверяется порядок, откат и обработка ошибок.
const assert = require('assert');
const fs = require('fs'), os = require('os'), path = require('path');
const { EventEmitter } = require('events');
const { Tun } = require('../src/core/tun');
const { buildConfig } = require('../src/core/config');
const sub = require('../src/core/sub');

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'tn-'));
fs.writeFileSync(path.join(dir, 'tun2socks.exe'), '');
fs.writeFileSync(path.join(dir, 'wintun.dll'), '');

function fakeEnv(opts = {}) {
  const calls = [];
  let proc = null;
  const run = async (file, args) => {
    calls.push([file, ...args]);
    const joined = args.join(' ');
    if (file === 'powershell.exe' && joined.includes('Get-NetRoute')) return opts.noRoute ? '' : '{"NextHop":"192.168.1.1","InterfaceIndex":12}';
    if (file === 'powershell.exe' && joined.includes('Get-NetAdapter')) return opts.noAdapter ? '' : '27\r\n';
    if (file === 'taskkill.exe') { setImmediate(() => proc && proc.emit('exit', 1, null)); return ''; }
    if (file === 'netsh.exe' && joined.includes('ipv6 add') && opts.ipv6Fails) throw new Error('Отказано в доступе');
    if (file === 'route.exe' && joined.startsWith('add 8.8.8.8') && opts.routeFails) throw new Error('Неверный параметр');
    return '';
  };
  const spawn = (file, args, o) => {
    calls.push(['spawn', file, ...args]);
    proc = new EventEmitter(); proc.stdout = new EventEmitter(); proc.stderr = new EventEmitter(); proc.pid = 4242; proc.cwd = o.cwd;
    if (opts.dies) setImmediate(() => { proc.stderr.emit('data', 'wintun: access denied'); proc.emit('exit', 1, null); });
    return proc;
  };
  const tun = new Tun({ dirs: [dir], run, runSync: (f, a) => calls.push(['sync', f, ...a]), spawn, resolve: async h => (h === 'nohost.example' ? [] : ['203.0.113.7']), adapterWaitMs: opts.wait || 1500 });
  return { tun, calls, proc: () => proc };
}
const idx = (calls, pred) => calls.findIndex(pred);
const has = (calls, ...parts) => calls.some(c => parts.every(p => c.includes(p)));

let n = 0;
const t = async (name, fn) => { try { await fn(); n++; console.log('ok  ', name); } catch (e) { console.error('FAIL', name, '\n', e.stack); process.exitCode = 1; } };

(async () => {
  await t('available: нужны оба файла', () => {
    assert.ok(new Tun({ dirs: [dir] }).available());
    const d2 = fs.mkdtempSync(path.join(os.tmpdir(), 'tn2-'));
    fs.writeFileSync(path.join(d2, 'tun2socks.exe'), '');
    assert.ok(!new Tun({ dirs: [d2] }).available());
  });

  await t('resolveHosts: IP как есть, имена резолвятся, IPv6 и неизвестные имена — ошибка', async () => {
    const { tun } = fakeEnv();
    assert.deepStrictEqual(await tun.resolveHosts(['1.2.3.4', 'vpn.example.com', 'vpn.example.com']), { '1.2.3.4': '1.2.3.4', 'vpn.example.com': '203.0.113.7' });
    await assert.rejects(tun.resolveHosts(['2001:db8::1']), /только IPv6/);
    await assert.rejects(tun.resolveHosts(['nohost.example']), /IPv4-адрес сервера nohost\.example/);
  });

  await t('start: серверы мимо туннеля раньше, чем уходит весь трафик; параметры tun2socks и netsh', async () => {
    const { tun, calls } = fakeEnv();
    await tun.start({ socksPort: 10808, ips: ['203.0.113.7', '203.0.113.7', '198.51.100.9'], dns: '1.1.1.1' });
    assert.ok(tun.running());
    const sp = calls.find(c => c[0] === 'spawn');
    assert.deepStrictEqual(sp.slice(2), ['--device', 'tun://PharmVPN', '--proxy', 'socks5://127.0.0.1:10808', '--loglevel', 'warn']);
    const host1 = idx(calls, c => c[0] === 'route.exe' && c[2] === '203.0.113.7');
    const host2 = idx(calls, c => c[0] === 'route.exe' && c[2] === '198.51.100.9');
    const spawnAt = idx(calls, c => c[0] === 'spawn');
    const lo = idx(calls, c => c[0] === 'route.exe' && c[2] === '0.0.0.0');
    const hi = idx(calls, c => c[0] === 'route.exe' && c[2] === '128.0.0.0');
    assert.ok(host1 >= 0 && host2 >= 0 && host1 < spawnAt && host2 < spawnAt && spawnAt < lo && lo < hi);
    assert.strictEqual(calls.filter(c => c[0] === 'route.exe' && c[2] === '203.0.113.7').length, 1);   // дубликат не добавляется
    assert.deepStrictEqual(calls[host1], ['route.exe', 'add', '203.0.113.7', 'mask', '255.255.255.255', '192.168.1.1', 'metric', '1', 'if', '12']);
    assert.deepStrictEqual(calls[lo], ['route.exe', 'add', '0.0.0.0', 'mask', '128.0.0.0', '198.18.0.1', 'metric', '5', 'if', '27']);
    assert.ok(has(calls, 'netsh.exe', 'address=198.18.0.2', 'mask=255.254.0.0'));
    assert.ok(has(calls, 'netsh.exe', 'dnsservers', 'address=1.1.1.1'));
    assert.ok(has(calls, 'netsh.exe', 'metric=1'));
    assert.ok(has(calls, 'netsh.exe', 'ipv6', 'prefix=::/1', 'interface=27'));
    assert.ok(has(calls, 'netsh.exe', 'ipv6', 'prefix=8000::/1'));
    await tun.stop();
  });

  await t('stop: все маршруты удаляются, процесс убивается, повторный stop безопасен', async () => {
    const { tun, calls } = fakeEnv();
    const exits = []; tun.on('exit', e => exits.push(e));
    await tun.start({ socksPort: 1080, ips: ['203.0.113.7'], dns: '9.9.9.9' });
    const before = calls.length;
    await tun.stop();
    const after = calls.slice(before);
    assert.ok(after.some(c => c[0] === 'route.exe' && c[1] === 'delete' && c[2] === '203.0.113.7'));
    assert.ok(after.some(c => c[0] === 'route.exe' && c[1] === 'delete' && c[2] === '0.0.0.0'));
    assert.ok(after.some(c => c[0] === 'route.exe' && c[1] === 'delete' && c[2] === '128.0.0.0'));
    assert.ok(after.some(c => c[0] === 'netsh.exe' && c.includes('delete') && c.includes('prefix=::/1')));
    assert.ok(after.some(c => c[0] === 'taskkill.exe' && c.includes('4242')));
    assert.ok(!tun.running());
    assert.strictEqual(exits.length, 1); assert.strictEqual(exits[0].expected, true);
    await tun.stop();
  });

  await t('stopSync (выход из приложения) чистит маршруты и процесс', async () => {
    const { tun, calls } = fakeEnv();
    await tun.start({ socksPort: 1080, ips: ['203.0.113.7'], dns: '1.1.1.1' });
    tun.stopSync();
    assert.ok(calls.some(c => c[0] === 'sync' && c[1] === 'route.exe' && c[2] === 'delete' && c[3] === '0.0.0.0'));
    assert.ok(calls.some(c => c[0] === 'sync' && c[1] === 'taskkill.exe'));
    assert.ok(!tun.running());
  });

  await t('нет основного маршрута → ошибка, ничего не запущено', async () => {
    const { tun, calls } = fakeEnv({ noRoute: true });
    await assert.rejects(tun.start({ socksPort: 1, ips: ['1.1.1.1'], dns: '1.1.1.1' }), /основной сетевой маршрут/);
    assert.ok(!calls.some(c => c[0] === 'spawn'));
  });

  await t('адаптер не появился → ошибка и откат уже добавленных маршрутов', async () => {
    const { tun, calls } = fakeEnv({ noAdapter: true, wait: 700 });
    await assert.rejects(tun.start({ socksPort: 1, ips: ['203.0.113.7'], dns: '1.1.1.1' }), /Адаптер TUN не появился/);
    assert.ok(calls.some(c => c[0] === 'route.exe' && c[1] === 'delete' && c[2] === '203.0.113.7'));
    assert.ok(!tun.running());
  });

  await t('tun2socks сразу упал → ошибка с выводом процесса', async () => {
    const { tun } = fakeEnv({ dies: true, noAdapter: true });
    await assert.rejects(tun.start({ socksPort: 1, ips: ['203.0.113.7'], dns: '1.1.1.1' }), /tun2socks завершился[\s\S]*access denied/);
  });

  await t('сбой добавления маршрута к серверу → откат', async () => {
    const { tun, calls } = fakeEnv({ routeFails: true });
    await assert.rejects(tun.start({ socksPort: 1, ips: ['8.8.8.8'], dns: '1.1.1.1' }), /Неверный параметр/);
    assert.ok(!calls.some(c => c[0] === 'spawn'));
  });

  await t('IPv6-маршрут не добавился → туннель всё равно поднят', async () => {
    const { tun } = fakeEnv({ ipv6Fails: true });
    await tun.start({ socksPort: 1, ips: ['203.0.113.7'], dns: '1.1.1.1' });
    assert.ok(tun.running());
    await tun.stop();
  });

  await t('неожиданный выход tun2socks даёт событие exit с expected=false', async () => {
    const { tun, proc } = fakeEnv();
    await tun.start({ socksPort: 1, ips: ['203.0.113.7'], dns: '1.1.1.1' });
    const p = new Promise(r => tun.on('exit', r));
    proc().emit('exit', 2, null);
    const e = await p;
    assert.strictEqual(e.expected, false);
    assert.ok(!tun.running());
  });

  await t('buildConfig в режиме TUN: адреса заменены на IP, SNI и Host сохранены, RU-direct отключён', () => {
    const [s] = sub.parse('vless://u@vpn.example.com:443?type=ws&security=tls&path=%2Fp#X');
    assert.deepStrictEqual(sub.allEndpoints(s), [['vpn.example.com', 443]]);
    const c = JSON.parse(buildConfig(s, { tun: true, pins: { 'vpn.example.com': '203.0.113.7' }, bypassRu: true, geoAvailable: true }));
    const o = c.outbounds[0];
    assert.strictEqual(o.settings.vnext[0].address, '203.0.113.7');
    assert.strictEqual(o.streamSettings.tlsSettings.serverName, 'vpn.example.com');
    assert.strictEqual(o.streamSettings.wsSettings.headers.Host, 'vpn.example.com');
    assert.ok(!JSON.stringify(c).includes('geoip:ru'));
    const keep = JSON.parse(buildConfig(sub.parse('vless://u@vpn.example.com:443?type=ws&security=tls&sni=real.example&host=cdn.example&path=%2Fp#X')[0], { tun: true, pins: { 'vpn.example.com': '203.0.113.7' } }));
    assert.strictEqual(keep.outbounds[0].streamSettings.tlsSettings.serverName, 'real.example');   // заданное не перезаписывается
    assert.strictEqual(keep.outbounds[0].streamSettings.wsSettings.headers.Host, 'cdn.example');
    const noTun = JSON.parse(buildConfig(s, { pins: { 'vpn.example.com': '203.0.113.7' } }));
    assert.strictEqual(noTun.outbounds[0].settings.vnext[0].address, 'vpn.example.com');             // вне TUN подмены нет
  });

  console.log(`\n${n} проверок пройдено`);
})();
