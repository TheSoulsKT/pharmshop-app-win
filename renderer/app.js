'use strict';
// Интерфейс. Всё, что пришло с сервера (названия серверов, тарифа), выводится только через textContent.

const $ = id => document.getElementById(id);
let st = null;
let screen = 'auto';          // auto | settings
let tgTimer = null;
let logsOpen = false;

async function call(fn, ...args) {
  const r = await fn(...args);
  if (!r.ok) throw new Error(r.error);
  return r.data;
}

function show(id, on) { $(id).hidden = !on; }
function setErr(id, msg) { const e = $(id); e.textContent = msg || ''; e.hidden = !msg; }
let toastT = 0;
function toast(msg) { const t = $('toast'); t.textContent = msg; t.hidden = false; clearTimeout(toastT); toastT = setTimeout(() => { t.hidden = true; }, 2500); }

function fmtBytes(b) {
  if (b == null) return '';
  const u = ['Б', 'КБ', 'МБ', 'ГБ', 'ТБ']; let i = 0, v = b;
  while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
  return `${v.toFixed(i > 1 ? 1 : 0)} ${u[i]}`;
}
function fmtDate(s) {
  if (!s) return '';
  const d = new Date(s);
  return isNaN(d) ? s : d.toLocaleDateString('ru-RU', { day: 'numeric', month: 'long', year: 'numeric' });
}
function daysWord(n) {
  const m10 = n % 10, m100 = n % 100;
  if (m10 === 1 && m100 !== 11) return 'день';
  if (m10 >= 2 && m10 <= 4 && (m100 < 10 || m100 >= 20)) return 'дня';
  return 'дней';
}

// ---------- отрисовка ----------

function render() {
  if (!st) return;
  const needLogin = !st.hasSub && !st.loggedIn;
  show('btn-settings', !needLogin);
  show('view-login', screen !== 'settings' && needLogin);
  show('view-main', screen !== 'settings' && !needLogin);
  show('view-settings', screen === 'settings' && !needLogin);
  if (screen === 'settings' && needLogin) screen = 'auto';
  if (!needLogin) { renderMain(); if (screen === 'settings') renderSettings(); }
}

function renderMain() {
  const btn = $('connect');
  const s = st.status;
  btn.className = 'power' + (s === 'connected' ? ' connected' : s === 'connecting' ? ' connecting' : s === 'error' ? ' error' : '');
  btn.disabled = st.busy || (s !== 'connected' && (!st.servers.length || !st.xrayAvailable || !st.windows));
  btn.setAttribute('aria-label', s === 'connected' ? 'Отключить' : 'Подключить');
  $('status').textContent = { disconnected: 'Отключено', connecting: 'Подключение…', connected: 'Подключено', error: 'Ошибка' }[s];
  $('status-sub').textContent = s === 'connected' ? st.activeServer : (s === 'disconnected' && st.servers.length ? `Сервер: ${st.selected}` : '');
  setErr('main-err', s === 'error' ? st.error : '');
  show('warn-core', !st.xrayAvailable);
  show('warn-os', !st.windows);

  // подписка
  const si = st.subInfo;
  show('subcard', !!si);
  if (si) {
    $('sub-name').textContent = si.name || 'Подписка';
    const b = $('sub-badge');
    b.textContent = si.frozen ? 'заморожена' : si.active ? 'активна' : 'не активна';
    b.className = 'badge ' + (si.active && !si.frozen ? 'ok' : 'bad');
    let line = '';
    if (si.lifetime) line = 'Бессрочная';
    else if (si.endDate) line = `Действует до ${fmtDate(si.endDate)}` + (si.daysLeft != null ? ` · ${si.daysLeft} ${daysWord(si.daysLeft)}` : '');
    $('sub-line').textContent = line;
    const hasLimit = si.limit && si.limit > 0 && si.used != null;
    show('sub-bar', !!hasLimit);
    if (hasLimit) $('sub-bar').firstElementChild.style.width = Math.min(100, si.used / si.limit * 100) + '%';
    $('sub-traffic').textContent = si.used != null ? (hasLimit ? `${fmtBytes(si.used)} из ${fmtBytes(si.limit)}` : `Израсходовано ${fmtBytes(si.used)}`) : '';
  }

  $('cache-note').textContent = st.loading ? '· обновление…' : st.fromCache ? '· из сохранённой копии' : '';
  const ul = $('servers');
  ul.textContent = '';
  for (const sv of st.servers) {
    const li = document.createElement('li');
    if (sv.name === st.selected) li.className = 'sel';
    const r = document.createElement('span'); r.className = 'radio';
    const n = document.createElement('span'); n.className = 'name'; n.textContent = sv.name; n.title = sv.name;
    const ms = document.createElement('span'); ms.className = 'ms';
    if (sv.ping == null) ms.textContent = '';
    else if (sv.ping < 0) { ms.textContent = 'нет ответа'; ms.classList.add('bad'); }
    else { ms.textContent = `${sv.ping} мс`; ms.classList.add(sv.ping < 120 ? 'good' : sv.ping < 300 ? 'mid' : 'bad'); }
    li.append(r, n, ms);
    li.addEventListener('click', () => pick(sv.name));
    ul.appendChild(li);
  }
  show('empty', !st.servers.length && !st.loading);
}

function renderSettings() {
  const c = st.settings;
  const sel = $('set-dns');
  if (!sel.options.length) st.dnsPresets.forEach((p, i) => { const o = document.createElement('option'); o.value = i; o.textContent = `${p.title} — ${p.note}`; sel.appendChild(o); });
  sel.value = String(c.dns);
  $('set-fragment').checked = c.fragment; $('set-ipv6').checked = c.ipv6; $('set-ru').checked = c.bypassRu;
  $('set-ru').disabled = !st.geoAvailable;
  $('ru-hint').textContent = st.geoAvailable ? 'Домены .ru/.su/.рф и IP России идут мимо VPN' : 'Недоступно: рядом с ядром нет geoip.dat';
  $('set-auto').checked = c.autostart; $('set-hidden').checked = c.startHidden;
  $('set-autoconn').checked = c.autoConnect; $('set-tray').checked = c.closeToTray;
  if (document.activeElement !== $('set-socks')) $('set-socks').value = c.socksPort;
  if (document.activeElement !== $('set-http')) $('set-http').value = c.httpPort;
  show('apply-note', st.status === 'connected');
  $('ver').textContent = `Версия ${st.version}`;
}

// ---------- действия ----------

async function pick(name) { try { await call(window.vpn.select, name); } catch (e) { toast(e.message); } }

async function toggleConnect() {
  try { await call(st.status === 'connected' ? window.vpn.disconnect : window.vpn.connect); } catch (e) { toast(e.message); }
}

function busy(btn, on) { btn.disabled = on; }

async function loginWith(fn, btn, errId) {
  setErr(errId, '');
  busy(btn, true);
  try { await fn(); } catch (e) { setErr(errId, e.message); } finally { busy(btn, false); }
}

function stopTg() {
  clearInterval(tgTimer); tgTimer = null;
  show('tg-wait', false); show('tg-start', true);
}

async function startTg() {
  setErr('login-err', '');
  let info;
  try { info = await call(window.vpn.tgStart); } catch (e) { setErr('login-err', e.message); return; }
  show('tg-start', false); show('tg-wait', true);
  $('tg-number').textContent = info.number != null ? `Код: ${info.number}` : '';
  const until = Date.now() + info.expiresIn * 1000;
  let polling = false;
  tgTimer = setInterval(async () => {
    if (polling) return;
    if (Date.now() > until) { stopTg(); setErr('login-err', 'Время входа истекло. Попробуйте ещё раз.'); return; }
    polling = true;
    try {
      const s = await call(window.vpn.tgPoll, info.pollId);
      if (s === 'confirmed') stopTg();
      else if (s !== 'pending') { stopTg(); setErr('login-err', 'Вход не подтверждён или срок истёк. Попробуйте ещё раз.'); }
    } catch (e) { stopTg(); setErr('login-err', e.message); }
    polling = false;
  }, 2000);
}

function setTab(name) {
  document.querySelectorAll('.tab').forEach(t => t.classList.toggle('active', t.dataset.tab === name));
  for (const p of ['tg', 'mail', 'url']) show('pane-' + p, p === name);
  setErr('login-err', '');
}

async function saveSetting(patch) {
  try { await call(window.vpn.setSettings, patch); setErr('set-err', ''); } catch (e) { setErr('set-err', e.message); }
}

function bind() {
  $('connect').addEventListener('click', toggleConnect);
  $('btn-settings').addEventListener('click', () => { screen = screen === 'settings' ? 'auto' : 'settings'; render(); });
  $('btn-back').addEventListener('click', () => { screen = 'auto'; render(); });
  document.querySelectorAll('.tab').forEach(t => t.addEventListener('click', () => setTab(t.dataset.tab)));

  $('tg-start').addEventListener('click', startTg);
  $('tg-cancel').addEventListener('click', stopTg);
  $('tg-reopen').addEventListener('click', () => call(window.vpn.tgReopen).catch(e => toast(e.message)));
  $('pane-mail').addEventListener('submit', e => { e.preventDefault(); loginWith(() => call(window.vpn.loginEmail, $('in-email').value, $('in-pass').value).then(() => { $('in-pass').value = ''; }), $('mail-go'), 'login-err'); });
  $('pane-url').addEventListener('submit', e => { e.preventDefault(); loginWith(() => call(window.vpn.manualUrl, $('in-url').value).then(() => { $('in-url').value = ''; }), $('url-go'), 'login-err'); });
  for (const id of ['btn-cabinet-login', 'btn-cabinet-main', 'btn-cabinet-set']) $(id).addEventListener('click', () => call(window.vpn.openCabinet).catch(e => toast(e.message)));

  $('btn-ping').addEventListener('click', () => call(window.vpn.pingAll).catch(e => toast(e.message)));
  $('btn-refresh').addEventListener('click', async () => { try { await call(window.vpn.refresh); toast('Список обновлён'); } catch (e) { toast(e.message); } });

  $('set-dns').addEventListener('change', e => saveSetting({ dns: parseInt(e.target.value, 10) }));
  const bool = { 'set-fragment': 'fragment', 'set-ipv6': 'ipv6', 'set-ru': 'bypassRu', 'set-auto': 'autostart', 'set-hidden': 'startHidden', 'set-autoconn': 'autoConnect', 'set-tray': 'closeToTray' };
  for (const [id, key] of Object.entries(bool)) $(id).addEventListener('change', e => saveSetting({ [key]: e.target.checked }));
  $('btn-ports').addEventListener('click', () => saveSetting({ socksPort: parseInt($('set-socks').value, 10), httpPort: parseInt($('set-http').value, 10) }).then(() => toast('Порты сохранены')));

  $('btn-logout').addEventListener('click', async () => {
    if (!confirm('Выйти из аккаунта и удалить сохранённую подписку?')) return;
    try { await call(window.vpn.logout); screen = 'auto'; } catch (e) { toast(e.message); }
  });
  $('btn-logs').addEventListener('click', async () => {
    logsOpen = !logsOpen;
    show('logbox', logsOpen); show('logbtns', logsOpen);
    if (logsOpen) { const l = await call(window.vpn.logs); $('logbox').textContent = l.join('\n'); $('logbox').scrollTop = 1e9; }
  });
  $('btn-copylog').addEventListener('click', () => call(window.vpn.copyLogs).then(() => toast('Журнал скопирован')));

  window.vpn.onState(s => { st = s; render(); });
  window.vpn.onLog(line => {
    if (!logsOpen) return;
    const b = $('logbox'); const atEnd = b.scrollTop + b.clientHeight >= b.scrollHeight - 8;
    b.textContent += (b.textContent ? '\n' : '') + line;
    if (atEnd) b.scrollTop = 1e9;
  });
}

(async function init() {
  bind();
  try { st = await call(window.vpn.state); render(); } catch (e) { toast(e.message); }
})();
