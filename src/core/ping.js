'use strict';
const net = require('net');

/** Лучшее из трёх TCP-соединений, мс. -1 — сервер не ответил. */
function tcpOnce(host, port, timeout) {
  return new Promise(resolve => {
    const t0 = process.hrtime.bigint();
    const s = net.connect({ host, port });
    let done = false;
    const fin = v => { if (done) return; done = true; s.destroy(); resolve(v); };
    s.setTimeout(timeout, () => fin(-1));
    s.once('connect', () => fin(Number((process.hrtime.bigint() - t0) / 1000000n)));
    s.once('error', () => fin(-1));
  });
}

async function ping(host, port) {
  let best = -1;
  for (let i = 0; i < 3; i++) {
    const v = await tcpOnce(host, port, 2000);
    if (v < 0) { if (best < 0) return -1; continue; }
    best = best < 0 ? v : Math.min(best, v);
  }
  return best;
}

module.exports = { ping, tcpOnce };
