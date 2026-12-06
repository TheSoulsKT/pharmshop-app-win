'use strict';
// Проверка пинга и скорости (порт SpeedTest.kt). Запросы идут через fetch сессии Electron, а она использует
// системный прокси Windows: пока VPN включён, тест показывает скорость через него.
// Пинг — время ответа на пустой запрос (6 замеров, медиана; дрожание — средняя разница соседних замеров).
// Скорость — скачивание и отдача через speed.cloudflare.com (публичный сервис Cloudflare для таких тестов).

const VPN_URL = 'https://pvpn.vitrinka.net/';
const NET_URL = 'https://speed.cloudflare.com/__down?bytes=0';
const DOWN_URL = 'https://speed.cloudflare.com/__down?bytes=25000000';
const UP_URL = 'https://speed.cloudflare.com/__up';
const DOWN_SECONDS = 8;
const UP_SECONDS = 6;

const mbps = (bytes, ms) => (ms <= 0 ? 0 : bytes * 8 / 1e6 / (ms / 1000));

/** Медиана и дрожание по списку замеров (мс). null, если удачных замеров меньше трёх. */
function summarize(times) {
  if (!Array.isArray(times) || times.length < 3) return null;
  const sorted = times.slice().sort((a, b) => a - b);
  let j = 0;
  for (let i = 1; i < times.length; i++) j += Math.abs(times[i] - times[i - 1]);
  return { ping: Math.round(sorted[Math.floor(sorted.length / 2)]), jitter: Math.round(j / (times.length - 1)) };
}

const sleep = ms => new Promise(r => setTimeout(r, ms));

async function pingUrl(fetchFn, url, ctl) {
  const times = [];
  for (let i = 0; i < 6; i++) {
    if (ctl.signal.aborted) return null;
    const t0 = process.hrtime.bigint();
    try {
      const r = await fetchFn(url, { method: 'GET', cache: 'no-store', signal: AbortSignal.any([ctl.signal, AbortSignal.timeout(4000)]) });
      await r.arrayBuffer();
      times.push(Number(process.hrtime.bigint() - t0) / 1e6);
    } catch (e) { /* этот замер не удался — пропускаем */ }
    await sleep(80);
  }
  return summarize(times);
}

/** Несколько потоков качают или отдают данные, пока не выйдет время. Возвращает Мбит/с. */
async function transfer(seconds, threads, ctl, report, work) {
  let total = 0;
  const t0 = Date.now();
  const stop = new AbortController();
  const abort = () => stop.abort();
  ctl.signal.addEventListener('abort', abort, { once: true });
  const timer = setTimeout(abort, seconds * 1000);
  if (ctl.signal.aborted) abort();   // тест уже остановлен
  const tick = setInterval(() => report(mbps(total, Date.now() - t0)), 300);
  try {
    await Promise.all(Array.from({ length: threads }, () => work(stop.signal, n => { total += n; }).catch(() => {})));
  } finally {
    clearTimeout(timer); clearInterval(tick);
    ctl.signal.removeEventListener('abort', abort);
  }
  if (ctl.signal.aborted) return -1;
  const v = mbps(total, Date.now() - t0);
  return total > 0 ? v : -1;
}

/**
 * Запуск теста. fetchFn — fetch сессии; onUpdate(result, stage) вызывается по мере готовности.
 * Результат: { vpnPing, vpnJitter, netPing, netJitter, down, up } (-1 — не удалось).
 */
async function run(fetchFn, ctl, onUpdate) {
  const r = { vpnPing: -1, vpnJitter: -1, netPing: -1, netJitter: -1, down: -1, up: -1 };
  const upd = stage => onUpdate(Object.assign({}, r), stage);

  upd('Пинг до сайта VPN…');
  const a = await pingUrl(fetchFn, VPN_URL, ctl);
  if (a) { r.vpnPing = a.ping; r.vpnJitter = a.jitter; }
  upd('Пинг до интернета…');
  const b = await pingUrl(fetchFn, NET_URL, ctl);
  if (b) { r.netPing = b.ping; r.netJitter = b.jitter; }

  upd('Скачивание…');
  r.down = await transfer(DOWN_SECONDS, 4, ctl, v => { r.down = v; upd('Скачивание…'); }, async (signal, add) => {
    while (!signal.aborted) {
      const res = await fetchFn(DOWN_URL, { cache: 'no-store', signal });
      const reader = res.body.getReader();
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        add(value.length);
      }
    }
  });
  upd('Отдача…');
  const chunk = Buffer.alloc(1024 * 1024, 0x61);
  r.up = await transfer(UP_SECONDS, 3, ctl, v => { r.up = v; upd('Отдача…'); }, async (signal, add) => {
    while (!signal.aborted) {
      const res = await fetchFn(UP_URL, { method: 'POST', body: chunk, cache: 'no-store', signal, headers: { 'Content-Type': 'application/octet-stream' } });
      await res.arrayBuffer();
      add(chunk.length);
    }
  });
  upd('');
  return r;
}

module.exports = { run, summarize, mbps, DOWN_SECONDS, UP_SECONDS };
