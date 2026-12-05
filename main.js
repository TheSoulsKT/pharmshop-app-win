'use strict';
const { app, BrowserWindow, Tray, Menu, nativeImage, ipcMain, shell, safeStorage, clipboard, session, net } = require('electron');
const path = require('path');
const { spawn } = require('child_process');

const { Store } = require('./src/core/store');
const { VpnApi, AuthException } = require('./src/core/api');
const shop = require('./src/core/shop');
const sub = require('./src/core/sub');
const { buildConfig, DNS_PRESETS, LOG_LEVELS, parseDirect } = require('./src/core/config');
const { Xray } = require('./src/core/xray');
const { SysProxy } = require('./src/core/sysproxy');
const { ping } = require('./src/core/ping');
const { Tun, isAdmin } = require('./src/core/tun');
const { Updater } = require('./src/core/updater');
const { ensureCore } = require('./src/core/fetchcore');

// проверка и загрузка обновлений идёт из главного процесса только с GitHub; страницам окна по-прежнему всё внешнее запрещено их CSP
const GITHUB_RE = /^https:\/\/(api\.github\.com|github\.com|[a-z0-9-]+\.githubusercontent\.com|www\.wintun\.net)\//;
const CABINET_URL = 'https://pvpn.vitrinka.net/app/plans';
const HIDDEN = process.argv.includes('--hidden');

const RELAUNCHED = process.argv.includes('--relaunched');   // запущен заново с правами администратора для режима TUN
let haveLock = app.requestSingleInstanceLock();
if (!haveLock && !RELAUNCHED) { app.quit(); process.exit(0); }

let win = null, tray = null, quitting = false;
let store, api, xray, sysproxy, tun, upd, coreDir, lastBotUrl = '';
const MODES = ['system', 'tun', 'proxy'];
const logBuf = [];
const S = {
  status: 'disconnected',   // disconnected | connecting | connected | error
  error: '', busy: false,
  servers: [],              // [{ name, ping }]  (полные данные серверов остаются в процессе)
  list: [],                 // VpnServer[]
  core: { status: 'idle', text: '', error: '' },   // докачка ядра и TUN-компонентов
  fromCache: false, loading: false, subInfo: null, subs: [], activeServer: '', activeMode: '', isAdmin: false
};

function log(tag, msg) {
  const line = `${new Date().toLocaleTimeString('ru-RU')} [${tag}] ${String(msg).slice(0, 500)}`;
  logBuf.push(line);
  if (logBuf.length > 300) logBuf.shift();
  if (win && !win.isDestroyed()) win.webContents.send('log', line);
}

function publicState() {
  return {
    status: S.status, error: S.error, busy: S.busy, loading: S.loading, fromCache: S.fromCache,
    servers: S.servers, selected: store.get('server'), activeServer: S.activeServer,
    loggedIn: api.loggedIn(), hasSub: !!store.get('subUrl'), subInfo: S.subInfo, subs: subsView(), payPending: !!store.get('vpnPay'),
    mode: store.get('mode'), activeMode: S.activeMode, isAdmin: S.isAdmin, tunAvailable: tun.available(),
    settings: {
      dns: store.get('dns'), fragment: store.get('fragment'), ipv6: store.get('ipv6'), bypassRu: store.get('bypassRu'),
      socksPort: store.get('socksPort'), httpPort: store.get('httpPort'),
      adBlock: store.get('adBlock'), mux: store.get('mux'), allowLan: store.get('allowLan'), fragStrong: store.get('fragStrong'),
      autoBest: store.get('autoBest'), logLevel: store.get('logLevel'), customDirect: store.get('customDirect'),
      autostart: store.get('autostart'), startHidden: store.get('startHidden'),
      autoConnect: store.get('autoConnect'), closeToTray: store.get('closeToTray'), autoUpdate: store.get('autoUpdate')
    },
    update: upd ? upd.state : null, core: S.core,
    dnsPresets: DNS_PRESETS.map(p => ({ title: p.title, note: p.note })),
    xrayAvailable: xray.available(), geoAvailable: xray.geoAvailable(),
    version: app.getVersion(), windows: process.platform === 'win32'
  };
}

function push() {
  if (win && !win.isDestroyed()) win.webContents.send('state', publicState());
  updateTray();
}

// ---------- докачка ядра ----------

async function downloadCore() {
  if (process.platform !== 'win32' || S.core.status === 'working') return;
  const need = { xray: !xray.available(), tun: !tun.available() };
  if (!need.xray && !need.tun) return;
  const set = p => { Object.assign(S.core, p); push(); };
  set({ status: 'working', text: 'Подготовка…', error: '' });
  const hdr = { 'User-Agent': 'PharmShopVPN', Accept: 'application/vnd.github+json' };
  const fetchOk = async url => {
    const r = await net.fetch(url, { headers: hdr, signal: AbortSignal.timeout(120000) });
    if (!r.ok) throw new Error(`${new URL(url).host}: ответ ${r.status}`);
    return r;
  };
  try {
    const { notes } = await ensureCore({
      dir: coreDir, need, log,
      onStep: text => set({ text }),
      get: async url => Buffer.from(await (await fetchOk(url)).arrayBuffer()),
      getJson: async url => (await fetchOk(url)).json()
    });
    log('core', notes.length ? 'докачка завершена с замечаниями: ' + notes.join('; ') : 'докачка завершена');
    set({ status: 'done', text: '', error: notes.join('\n') });
  } catch (e) {
    log('core', 'докачка не удалась: ' + e.message);
    set({ status: 'error', text: '', error: e.message });
  }
}

// ---------- подписка и серверы ----------

function pickSubscription(subs) {
  const usable = s => s && s.subscription_url && s.is_active && !s.is_frozen;
  return subs.find(usable) || subs.find(s => s && s.subscription_url) || null;
}

function infoOf(s) {
  if (!s) return null;
  const num = v => (typeof v === 'number' && isFinite(v) ? v : null);
  const str = v => (typeof v === 'string' ? v.slice(0, 80) : '');
  return {
    name: str(s.plan_name) || str(s.name), endDate: str(s.end_date), daysLeft: num(s.days_left),
    active: !!s.is_active, frozen: !!(s.is_frozen || s.frozen), lifetime: !!s.is_lifetime,
    used: num(s.used_traffic_bytes), limit: num(s.traffic_limit_bytes)
  };
}

let subsAll = [];            // все подписки кабинета (с ссылками, наружу не уходят)
const subsView = () => subsAll.map((x, i) => Object.assign({ id: i, selectable: !!x.subscription_url, current: !!x.subscription_url && x.subscription_url === store.get('subUrl'), renewable: shop.ID_RE.test(VpnApi.subId(x)) }, infoOf(x)));

async function loadServers() {
  const url = store.get('subUrl');
  if (!url) { S.list = []; S.servers = []; S.subInfo = null; push(); return; }
  S.loading = true; push();
  try {
    const { list, fromCache } = await api.loadServers(url);
    S.list = list; S.fromCache = fromCache;
    const old = new Map(S.servers.map(x => [x.name, x.ping]));
    S.servers = list.map(x => ({ name: x.name, ping: old.has(x.name) ? old.get(x.name) : null }));
    if (!list.some(x => x.name === store.get('server'))) store.set({ server: list[0].name });
    log('sub', `серверов: ${list.length}${fromCache ? ' (из сохранённой копии)' : ''}`);
  } finally { S.loading = false; push(); }
}

async function syncAccount() {
  const subs = await api.subscriptions();
  subsAll = subs.filter(x => x && typeof x === 'object');
  // выбранную пользователем подписку не трогаем, пока она есть в кабинете
  const cur = store.get('subUrl');
  const s = subsAll.find(x => x.subscription_url && x.subscription_url === cur) || pickSubscription(subsAll);
  S.subInfo = infoOf(s);
  if (s && s.subscription_url !== cur) store.set({ subUrl: s.subscription_url, subRaw: '', subAt: 0 });
  if (!s) { S.list = []; S.servers = []; log('sub', 'в кабинете нет подписок'); push(); return; }
  await loadServers();
}

async function pingAll() {
  const items = S.list.map((s, i) => ({ s, i, ep: sub.endpoint(s) }));
  let next = 0;
  const worker = async () => {
    while (next < items.length) {
      const it = items[next++];
      const v = it.ep ? await ping(it.ep[0], it.ep[1]) : -1;
      if (S.servers[it.i] && S.servers[it.i].name === it.s.name) { S.servers[it.i].ping = v; push(); }
    }
  };
  await Promise.all([worker(), worker(), worker(), worker()]);
}

// ---------- покупка и продление ----------

const CATALOG_TTL = 3 * 60000;   // тарифы и способы оплаты почти не меняются: держим в памяти несколько минут
let catalogCache = null;         // { key, at, data }
let payLock = false;             // платёж уже создаётся: второй не запускаем

/** Вызовы кабинета: если сессия кончилась, окно узнаёт об этом сразу (экран входа), а не по следующему событию. */
async function acct(fn) {
  try { return await fn(); }
  catch (e) { if (e instanceof AuthException) { catalogCache = null; subsAll = []; push(); } throw e; }
}

function needId(v, what) {
  if (typeof v !== 'string' || !shop.ID_RE.test(v)) throw new Error(`Неверный ${what}`);
  return v;
}

function subFor(idx) {
  const x = Number.isInteger(idx) ? subsAll[idx] : null;
  const id = x ? VpnApi.subId(x) : '';
  if (!x || !shop.ID_RE.test(id)) throw new Error('У этой подписки нет номера: продлить её здесь нельзя. Откройте личный кабинет');
  return id;
}

async function catalogGet(force) {
  const key = store.get('refreshEnc');
  if (!force && catalogCache && catalogCache.key === key && Date.now() - catalogCache.at < CATALOG_TTL) return catalogCache.data;
  const [plans, prov] = await Promise.all([api.plans(), api.providers()]);
  const data = shop.catalog(plans, prov);
  catalogCache = { key, at: Date.now(), data };
  return data;
}

function needProvider(p) {
  needId(p, 'способ оплаты');
  if (catalogCache && !catalogCache.data.methods.some(m => m.id === p)) throw new Error('Такого способа оплаты нет');
  return p;
}

/** Платёж создан: запоминаем его номер (чтобы узнать об оплате) и открываем страницу оплаты в браузере. */
async function openInvoice(r) {
  const id = String(r && r.payment_id != null ? r.payment_id : '');
  const url = shop.safeUrl(r && r.invoice_url);
  if (shop.ID_RE.test(id)) { store.set({ vpnPay: id }); push(); }
  if (!url) throw new Error('Сайт не вернул ссылку на оплату');
  log('shop', 'платёж создан, открываю страницу оплаты');
  try { await shell.openExternal(url); return { opened: true, copied: false }; }
  catch (e) { clipboard.writeText(url); return { opened: false, copied: true }; }   // браузер не открылся: ссылка в буфере обмена
}

async function createPayment(make) {
  if (payLock) throw new Error('Платёж уже создаётся, подождите секунду');
  payLock = true;
  try { return await openInvoice(await acct(make)); } finally { payLock = false; }
}

/** 'done' | 'failed' | 'wait' | 'none'. Сбой сети — просто «ждём дальше»; оплачено — обновляем подписки. */
async function payStatus() {
  const id = store.get('vpnPay');
  if (!id) return 'none';
  let res = 'wait';
  try { res = shop.payState(await acct(() => api.paymentStatus(id))); }
  catch (e) { if (e instanceof AuthException) throw e; }
  if (res === 'done' || res === 'failed') {
    store.set({ vpnPay: '' });
    log('shop', res === 'done' ? 'оплата подтверждена' : 'платёж отменён или истёк');
    if (res === 'done') { try { await syncAccount(); } catch (e) { log('sub', e.message); } }
    push();
  }
  return res;
}

// ---------- подключение ----------

function fail(msg) { S.status = 'error'; S.error = msg; S.activeServer = ''; S.activeMode = ''; log('vpn', msg.split('\n')[0]); push(); }

/** Запускает копию приложения с правами администратора (окно UAC). true — копия запущена, эту можно закрывать. */
function relaunchElevated() {
  return new Promise(resolve => {
    const exe = process.env.PORTABLE_EXECUTABLE_FILE || process.execPath;
    const args = (app.isPackaged ? [] : [app.getAppPath()]).concat(['--relaunched', '--connect']);
    const q = x => `'${String(x).replace(/'/g, "''")}'`;
    const script = `$ErrorActionPreference = 'Stop'; Start-Process -FilePath ${q(exe)} -ArgumentList ${args.map(q).join(',')} -Verb RunAs`;
    const p = spawn('powershell.exe', ['-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-Command', script], { windowsHide: true, stdio: 'ignore' });
    p.on('error', () => resolve(false));
    p.on('exit', code => resolve(code === 0));
  });
}

async function elevate() {
  S.busy = true; S.error = ''; S.status = 'connecting'; push();
  log('tun', 'для режима TUN нужны права администратора, запрашиваю у Windows');
  const ok = await relaunchElevated();
  if (ok) { quitting = true; app.quit(); return; }   // новая копия сама подключится (--connect)
  S.busy = false;
  fail('Для режима TUN нужны права администратора. Запрос Windows отклонён.');
}

async function stopAll() {
  await tun.stop();          // сначала маршруты: трафик снова идёт напрямую
  await xray.stop();
  await sysproxy.restore();
}

async function connect() {
  if (S.busy || S.status === 'connected') return;
  const mode = MODES.includes(store.get('mode')) ? store.get('mode') : 'system';
  if (mode === 'tun' && process.platform === 'win32' && !(await isAdmin())) return elevate();
  S.busy = true; S.error = ''; S.status = 'connecting'; push();
  try {
    if (!sysproxy.supported()) throw new Error('Подключение работает только в Windows');
    if (!S.list.length) await loadServers();
    if (!S.list.length) throw new Error('Нет серверов: добавьте подписку');
    let server = S.list.find(x => x.name === store.get('server')) || S.list[0];
    if (store.get('autoBest') && S.list.length > 1) {      // «сразу лучший сервер»: берём с минимальным пингом
      if (!S.servers.some(x => x.ping > 0)) { try { await pingAll(); } catch (e) { /* без пинга остаётся выбранный */ } }
      const best = S.servers.filter(x => x.ping > 0).sort((a, b) => a.ping - b.ping)[0];
      const bs = best && S.list.find(x => x.name === best.name);
      if (bs) server = bs;
    }
    const opts = {
      dns: store.get('dns'), ipv6: store.get('ipv6'), fragment: store.get('fragment'),
      bypassRu: store.get('bypassRu'), geoAvailable: xray.geoAvailable(),
      socksPort: store.get('socksPort'), httpPort: store.get('httpPort'), tun: mode === 'tun', pins: {},
      adBlock: store.get('adBlock'), mux: store.get('mux'), allowLan: store.get('allowLan'), fragStrong: store.get('fragStrong'),
      logLevel: store.get('logLevel'), customDirect: store.get('customDirect')
    };
    if (mode === 'tun') {
      if (!tun.available()) throw new Error('Для режима TUN не найдены tun2socks.exe и wintun.dll. Переустановите приложение или выберите другой режим');
      const hosts = sub.allEndpoints(server).map(e => e[0]);
      if (!hosts.length) throw new Error('Не удалось определить адрес сервера для режима TUN');
      opts.pins = await tun.resolveHosts(hosts);   // имя сервера нельзя резолвить уже внутри туннеля
    }
    await xray.start(buildConfig(server, opts), opts.socksPort);
    if (mode === 'system') {
      try { await sysproxy.enable(opts.httpPort); }
      catch (e) { throw new Error('Не удалось включить системный прокси: ' + e.message); }
    } else if (mode === 'tun') {
      await tun.start({ socksPort: opts.socksPort, ips: Object.values(opts.pins), dns: DNS_PRESETS[opts.dns].servers[0] });
    }
    S.status = 'connected'; S.activeServer = server.name; S.activeMode = mode;
    log('vpn', `подключено: ${server.name} (${mode})`);
  } catch (e) {
    try { await stopAll(); } catch (e2) { /* уже остановлено */ }
    fail(e.message || String(e));
  } finally { S.busy = false; push(); }
}

async function disconnect(silent) {
  if (S.busy && !silent) return;
  S.busy = true; push();
  try { await stopAll(); } catch (e) { log('vpn', 'ошибка при отключении: ' + e.message); }
  S.status = 'disconnected'; S.activeServer = ''; S.activeMode = ''; S.busy = false;
  if (!silent) log('vpn', 'отключено');
  push();
}

// ---------- IPC ----------

const handle = (ch, fn) => ipcMain.handle(ch, async (_e, ...args) => {
  try { return { ok: true, data: await fn(...args) }; }
  catch (e) { log('err', `${ch}: ${e.message}`); return { ok: false, error: e.message || String(e) }; }
});

function validBool(v) { return v === true || v === false; }
function validPort(v) { return Number.isInteger(v) && v >= 1024 && v <= 65535; }

function setupIpc() {
  handle('state:get', () => publicState());
  handle('log:get', () => logBuf.slice());
  handle('log:copy', () => { clipboard.writeText(logBuf.join('\n')); });

  handle('auth:email', async (email, password) => {
    if (typeof email !== 'string' || typeof password !== 'string' || !email.trim() || !password) throw new Error('Введите почту и пароль');
    await api.loginEmail(email.trim(), password);
    log('auth', 'вход выполнен');
    try { await syncAccount(); } finally { push(); }   // вход уже выполнен, даже если подписку получить не удалось
  });
  handle('auth:tgStart', async () => {
    const j = await api.startTelegramLogin();
    const url = String(j.bot_url || '');
    const okUrl = /^https:\/\/(t\.me|telegram\.me)\//.test(url) || url.startsWith('tg://');
    lastBotUrl = okUrl ? url : '';
    if (okUrl) shell.openExternal(url).catch(() => {});
    return { pollId: String(j.poll_id || ''), number: j.number == null ? null : Number(j.number), expiresIn: Number(j.expires_in) || 300, botUrl: okUrl ? url : '' };
  });
  handle('auth:tgReopen', () => { if (lastBotUrl) return shell.openExternal(lastBotUrl); });
  handle('auth:tgPoll', async pollId => {
    const st = await api.pollTelegramLogin(pollId);
    if (st === 'confirmed') {
      log('auth', 'вход через Telegram выполнен');
      try { await syncAccount(); } finally { push(); }
    }
    return st;
  });
  handle('auth:manual', async url => {
    const u = String(url || '').trim();
    let p; try { p = new URL(u); } catch (e) { throw new Error('Это не похоже на ссылку'); }
    if (p.protocol !== 'https:' && p.protocol !== 'http:') throw new Error('Ссылка должна начинаться с https://');
    store.set({ subUrl: u, subRaw: '', subAt: 0, server: '' });
    S.subInfo = null; subsAll = [];
    try { await loadServers(); } catch (e) { store.set({ subUrl: '' }); S.list = []; S.servers = []; push(); throw e; }
  });
  handle('auth:logout', async () => {
    await disconnect(true);
    api.logout(); catalogCache = null; S.list = []; S.servers = []; S.subInfo = null; subsAll = []; S.status = 'disconnected'; S.error = '';
    push();
  });

  handle('sub:use', async id => {
    const x = Number.isInteger(id) ? subsAll[id] : null;
    if (!x || !x.subscription_url) throw new Error('У этой подписки нет ссылки: её нельзя выбрать');
    if (S.busy || S.status === 'connected') throw new Error('Чтобы сменить подписку, сначала отключите VPN');
    store.set({ subUrl: x.subscription_url, subRaw: '', subAt: 0, server: '' });
    S.subInfo = infoOf(x); push();
    await loadServers();
  });
  handle('sub:refresh', async () => { if (api.loggedIn()) await syncAccount(); else await loadServers(); });
  handle('servers:select', name => {
    if (!S.list.some(x => x.name === name)) throw new Error('Такого сервера нет');
    store.set({ server: name }); push();
  });
  handle('servers:ping', () => { pingAll().catch(() => {}); });

  handle('shop:catalog', force => acct(() => catalogGet(!!force)));
  handle('shop:quote', async planUuid => shop.quoteTotals(await acct(() => api.quote(needId(planUuid, 'тариф')))));
  handle('shop:pay', (planUuid, provider) => {
    needId(planUuid, 'тариф'); needProvider(provider);
    return createPayment(() => api.intent(planUuid, provider));
  });
  handle('shop:renewQuote', async (idx, days) => {
    const sid = subFor(idx), d = shop.validDays(days);
    try { return shop.renewTotals(await acct(() => api.renewQuote(sid, d))); }
    catch (e) { if (e instanceof AuthException) throw e; return shop.renewTotals(null); }   // цену узнать не вышло: продлить всё равно можно
  });
  handle('shop:renew', (idx, provider, days) => {
    const sid = subFor(idx), d = shop.validDays(days);
    needProvider(provider);
    return createPayment(() => api.renew(sid, provider, d));
  });
  handle('shop:status', () => payStatus());
  handle('shop:cancel', () => { store.set({ vpnPay: '' }); push(); });
  handle('vpn:connect', () => connect());
  handle('vpn:disconnect', () => disconnect());

  handle('settings:set', patch => {
    if (!patch || typeof patch !== 'object') return;
    const next = {};
    if (patch.mode !== undefined) {
      if (!MODES.includes(patch.mode)) throw new Error('Неизвестный режим');
      if (S.busy || S.status === 'connected') throw new Error('Режим можно менять только при отключённом VPN');
      next.mode = patch.mode;
    }
    if (Number.isInteger(patch.dns) && patch.dns >= 0 && patch.dns < DNS_PRESETS.length) next.dns = patch.dns;
    for (const k of ['fragment', 'ipv6', 'bypassRu', 'adBlock', 'mux', 'allowLan', 'fragStrong', 'autoBest', 'autostart', 'startHidden', 'autoConnect', 'closeToTray', 'autoUpdate']) if (validBool(patch[k])) next[k] = patch[k];
    if (patch.logLevel !== undefined) {
      if (!LOG_LEVELS.includes(patch.logLevel)) throw new Error('Неизвестный уровень журнала');
      next.logLevel = patch.logLevel;
    }
    if (patch.customDirect !== undefined) {
      if (typeof patch.customDirect !== 'string' || patch.customDirect.length > 6000) throw new Error('Список слишком длинный');
      const d = parseDirect(patch.customDirect);
      if (d.bad.length) throw new Error('Не получилось разобрать: ' + d.bad.slice(0, 3).join(', ') + '. Нужны домены (example.com) или IPv4 (1.2.3.4, 10.0.0.0/8)');
      if (d.domains.length + d.ips.length > 300) throw new Error('Не больше 300 записей');
      next.customDirect = d.domains.concat(d.ips).join('\n');
    }
    const sp = patch.socksPort !== undefined ? patch.socksPort : store.get('socksPort');
    const hp = patch.httpPort !== undefined ? patch.httpPort : store.get('httpPort');
    if (patch.socksPort !== undefined || patch.httpPort !== undefined) {
      if (!validPort(sp) || !validPort(hp)) throw new Error('Порт должен быть числом от 1024 до 65535');
      if (sp === hp) throw new Error('Порты SOCKS и HTTP должны отличаться');
      next.socksPort = sp; next.httpPort = hp;
    }
    store.set(next);
    if ('autostart' in next && app.isPackaged) app.setLoginItemSettings({ openAtLogin: next.autostart, args: ['--hidden'] });
    push();
  });
  handle('core:download', () => { downloadCore(); });
  handle('update:check', () => { upd.check(); });
  handle('update:download', () => { upd.download(); });
  handle('update:install', () => { if (!upd.install()) throw new Error('Обновление ещё не скачано'); });
  handle('update:open', () => shell.openExternal(upd.pageUrl()));
  handle('external:cabinet', () => shell.openExternal(CABINET_URL));
}

// ---------- окно и трей ----------

function showWindow() { if (!win) return; if (win.isMinimized()) win.restore(); win.show(); win.focus(); }

function createWindow() {
  win = new BrowserWindow({
    width: 440, height: 720, minWidth: 380, minHeight: 560, show: false,
    backgroundColor: '#0e1318', autoHideMenuBar: true, title: 'PharmShop VPN',
    icon: path.join(__dirname, 'build', 'tray.png'),
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true, nodeIntegration: false, sandbox: true, spellcheck: false
    }
  });
  win.setMenu(null);
  win.loadFile(path.join(__dirname, 'renderer', 'index.html'));
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  win.webContents.on('will-navigate', e => e.preventDefault());
  win.once('ready-to-show', () => { if (RELAUNCHED || !(HIDDEN || store.get('startHidden')) || !app.isPackaged) win.show(); });
  win.on('close', e => {
    if (!quitting && store.get('closeToTray')) { e.preventDefault(); win.hide(); }
  });
  win.on('session-end', () => { tun.stopSync(); xray.stopSync(); sysproxy.restoreSync(); });
  win.webContents.on('did-finish-load', push);
}

function updateTray() {
  if (!tray) return;
  const on = S.status === 'connected';
  tray.setToolTip(on ? `PharmShop VPN: подключено (${S.activeServer})` : 'PharmShop VPN: отключено');
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: 'Открыть', click: showWindow },
    { label: on ? 'Отключить' : 'Подключить', enabled: !S.busy && (on || S.list.length > 0), click: () => (on ? disconnect() : connect()) },
    { type: 'separator' },
    { label: 'Выход', click: () => { quitting = true; app.quit(); } }
  ]));
}

function createTray() {
  const img = nativeImage.createFromPath(path.join(__dirname, 'build', 'tray.png'));
  tray = new Tray(img.isEmpty() ? nativeImage.createEmpty() : img);
  tray.on('click', showWindow);
  updateTray();
}

// ---------- запуск ----------

app.on('second-instance', showWindow);

app.whenReady().then(async () => {
  if (!haveLock) {   // копия с правами администратора ждёт, пока выйдет прежняя
    for (let i = 0; i < 25 && !haveLock; i++) { await new Promise(r => setTimeout(r, 400)); haveLock = app.requestSingleInstanceLock(); }
    if (!haveLock) { app.quit(); return; }
  }
  const ud = app.getPath('userData');
  store = new Store(ud, safeStorage);
  api = new VpnApi(store, log);
  const res = process.resourcesPath;
  coreDir = path.join(ud, 'core');   // сюда докачиваются компоненты, которых нет в сборке
  xray = new Xray([path.join(res || '', 'xray'), path.join(__dirname, 'resources', 'xray'), process.env.XRAY_DIR || '', coreDir], path.join(ud, 'run'));
  sysproxy = new SysProxy(ud);
  tun = new Tun({ dirs: [path.join(res || '', 'xray'), path.join(__dirname, 'resources', 'xray'), process.env.XRAY_DIR || '', coreDir], log });
  isAdmin().then(v => { S.isAdmin = v; push(); });

  // политика безопасности: ни разрешений, ни внешних загрузок
  session.defaultSession.setPermissionRequestHandler((_wc, _perm, cb) => cb(false));
  session.defaultSession.webRequest.onBeforeRequest((d, cb) => cb({ cancel: !/^(file|devtools|chrome-extension):/.test(d.url) && !GITHUB_RE.test(d.url) }));

  xray.on('line', l => log('xray', l));
  xray.on('exit', async ({ code, expected }) => {
    if (expected) return;
    log('xray', `ядро завершилось (код ${code})`);
    try { await tun.stop(); await sysproxy.restore(); } catch (e) { /* ничего */ }
    if (S.status === 'connected' || S.status === 'connecting') fail('Ядро Xray неожиданно остановилось.\n' + xray.lastLines());
  });
  tun.on('exit', async ({ code, expected }) => {
    if (expected) return;
    log('tun', `tun2socks завершился (код ${code})`);
    try { await tun.stop(); await xray.stop(); } catch (e) { /* ничего */ }
    if (S.status === 'connected' || S.status === 'connecting') fail('Туннель TUN неожиданно остановился.\n' + tun.lastLines());
  });

  // прошлый запуск мог завершиться аварийно с включённым прокси
  if (sysproxy.hasBackup()) { await sysproxy.restore().catch(() => {}); log('proxy', 'восстановлены настройки прокси после аварийного завершения'); }

  upd = new Updater({
    version: app.getVersion(), packaged: app.isPackaged, portable: !!process.env.PORTABLE_EXECUTABLE_FILE, log,
    fetchJson: async url => {
      const r = await net.fetch(url, { headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'PharmShopVPN' }, signal: AbortSignal.timeout(15000) });
      if (!r.ok) throw new Error(`GitHub вернул ${r.status}`);
      return r.json();
    }
  });
  upd.on('change', push);
  upd.schedule(() => app.isPackaged && store.get('autoUpdate'));
  setupIpc();
  createWindow();
  createTray();
  if (!xray.available()) log('xray', 'xray.exe не найден в сборке — докачиваем');
  downloadCore().catch(() => {});

  if (store.get('subUrl')) {
    // сразу показываем сохранённый список, свежий подтягиваем в фоне
    try {
      const cached = store.get('subRaw');
      if (cached) {
        S.list = sub.parse(cached); S.fromCache = true;
        S.servers = S.list.map(x => ({ name: x.name, ping: null }));
        push();
      }
    } catch (e) { /* копия повреждена */ }
    (api.loggedIn() ? syncAccount() : loadServers())
      .catch(e => log('sub', e.message))
      .finally(() => { if ((store.get('autoConnect') || process.argv.includes('--connect')) && S.list.length) connect(); });
  }
});

app.on('before-quit', () => { quitting = true; tun && tun.stopSync(); xray && xray.stopSync(); sysproxy && sysproxy.restoreSync(); });
app.on('window-all-closed', () => { /* остаёмся в трее */ });
