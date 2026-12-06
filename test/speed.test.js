'use strict';
// Тест скорости: расчёт пинга, дрожания и Мбит/с, остановка в любой момент (сеть заменена заглушкой).
const assert = require('assert');
const speed = require('../src/core/speed');

(async () => {
  // медиана и дрожание: медиана из замеров, дрожание — средняя разница соседних (как в SpeedTest.kt)
  assert.strictEqual(speed.summarize([10, 20]), null);
  assert.strictEqual(speed.summarize(null), null);
  assert.deepStrictEqual(speed.summarize([10, 30, 20, 20, 20, 20]), { ping: 20, jitter: 6 });
  assert.deepStrictEqual(speed.summarize([50, 50, 50]), { ping: 50, jitter: 0 });
  assert.strictEqual(speed.mbps(1250000, 1000), 10);
  assert.strictEqual(speed.mbps(100, 0), 0);

  // сеть-заглушка: ответ сразу, скачивание отдаёт куски, отдача принимает
  const fakeFetch = async (url, o = {}) => {
    if (o.signal && o.signal.aborted) throw new Error('aborted');
    if (url.includes('bytes=25000000')) {
      let n = 0;
      return { body: { getReader: () => ({ read: async () => { await new Promise(r => setTimeout(r, 5)); if (o.signal.aborted) throw new Error('aborted'); return ++n > 1000 ? { done: true } : { done: false, value: new Uint8Array(65536) }; } }) } };
    }
    return { arrayBuffer: async () => new ArrayBuffer(0) };
  };

  // уже остановленный тест заканчивается сразу и ничего не меряет
  const ctl1 = new AbortController(); ctl1.abort();
  let t0 = Date.now();
  const r1 = await speed.run(fakeFetch, ctl1, () => {});
  assert(Date.now() - t0 < 1500, 'остановленный тест не должен ждать таймеры');
  assert.deepStrictEqual(r1, { vpnPing: -1, vpnJitter: -1, netPing: -1, netJitter: -1, down: -1, up: -1 });

  // остановка на ходу: до скачивания пинги успевают, потом стоп — результат скачивания -1
  const ctl2 = new AbortController();
  const stages = [];
  t0 = Date.now();
  const p = speed.run(fakeFetch, ctl2, (r, stage) => { stages.push(stage); if (stage === 'Скачивание…') setTimeout(() => ctl2.abort(), 400); });
  const r2 = await p;
  assert(Date.now() - t0 < 6000, 'стоп во время скачивания должен срабатывать сразу');
  assert(r2.vpnPing >= 0 && r2.netPing >= 0, 'пинги измерены до остановки');
  assert.strictEqual(r2.down, -1);
  assert(stages.includes('Пинг до сайта VPN…') && stages.includes('Скачивание…'));

  console.log('speed.test: ok');
})().catch(e => { console.error(e); process.exit(1); });
