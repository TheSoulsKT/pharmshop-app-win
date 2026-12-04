'use strict';
// Проверка жизненного цикла Xray на поддельном «xray» (Node-скрипт): запуск, ожидание порта, остановка, отказ конфига, падение.
const assert = require('assert');
const fs = require('fs'), os = require('os'), path = require('path');
const { Xray } = require('../src/core/xray');

if (process.platform === 'win32') { console.log('пропущено на Windows'); process.exit(0); }

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'fx-'));
const bin = path.join(dir, 'xray');
fs.writeFileSync(bin, `#!${process.execPath}
const fs = require('fs'), net = require('net');
const a = process.argv.slice(2);
const cfgPath = a[a.indexOf('-config') + 1];
const raw = fs.readFileSync(cfgPath, 'utf8');
if (raw.includes('BAD')) { console.error('infra/conf: bad config'); process.exit(23); }
if (a.includes('-test')) process.exit(0);
const port = JSON.parse(raw).inbounds[1].port;
if (raw.includes('NOPORT')) { setInterval(() => {}, 1000); return; }
net.createServer(s => s.end()).listen(port, '127.0.0.1');
console.log('Xray started');
if (raw.includes('CRASH')) setTimeout(() => process.exit(3), 700);
`, { mode: 0o755 });

const cfg = (extra, port) => JSON.stringify({ inbounds: [{}, { port }], extra });
let n = 0;
const t = async (name, fn) => { try { await fn(); n++; console.log('ok  ', name); } catch (e) { console.error('FAIL', name, '\n', e.stack); process.exitCode = 1; } };

(async () => {
  const run = path.join(dir, 'run');
  await t('start → порт открыт, stop → процесс и конфиг удалены', async () => {
    const x = new Xray([dir], run);
    assert.ok(x.available());
    const exits = [];
    x.on('exit', e => exits.push(e));
    await x.start(cfg('ok', 34561), 34561);
    assert.ok(x.running());
    assert.ok(fs.existsSync(path.join(run, 'config.json')));
    assert.strictEqual(fs.statSync(path.join(run, 'config.json')).mode & 0o077, 0);   // конфиг с ключами — только владельцу
    await x.stop();
    assert.ok(!x.running());
    assert.ok(!fs.existsSync(path.join(run, 'config.json')));
    assert.strictEqual(exits.length, 1);
    assert.strictEqual(exits[0].expected, true);
  });
  await t('ядро отклонило конфиг → понятная ошибка, файла нет', async () => {
    const x = new Xray([dir], run);
    await assert.rejects(x.start(cfg('BAD', 34562), 34562), /Ядро отклонило конфиг[\s\S]*bad config/);
    assert.ok(!x.running());
    assert.ok(!fs.existsSync(path.join(run, 'config.json')));
  });
  await t('ядро не открыло порт → ошибка и остановка', async () => {
    const x = new Xray([dir], run);
    await assert.rejects(x.start(cfg('NOPORT', 34563), 34563), /не открыло локальный порт/);
    assert.ok(!x.running());
  });
  await t('падение после старта → exit с expected=false', async () => {
    const x = new Xray([dir], run);
    const p = new Promise(r => x.on('exit', r));
    await x.start(cfg('CRASH', 34564), 34564);
    const e = await p;
    assert.strictEqual(e.expected, false);
    assert.strictEqual(e.code, 3);
    assert.ok(!x.running());
  });
  await t('повторный start останавливает прежний процесс', async () => {
    const x = new Xray([dir], run);
    await x.start(cfg('ok', 34565), 34565);
    await x.start(cfg('ok', 34566), 34566);
    assert.ok(x.running());
    await x.stop();
  });
  await t('нет бинарника → понятная ошибка', async () => {
    const x = new Xray([path.join(dir, 'nope')], run);
    assert.ok(!x.available());
    await assert.rejects(x.start('{}', 1), /Не найден xray\.exe/);
  });
  console.log(`\n${n} проверок пройдено`);
})();
