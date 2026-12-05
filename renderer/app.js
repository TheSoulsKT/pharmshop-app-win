'use strict';
// Интерфейс. Всё, что пришло с сервера (названия серверов, тарифа), выводится только через textContent.

const $ = id => document.getElementById(id);
let st = null;
let screen = 'auto';          // auto | settings | vpn | plans
let tgTimer = null;
let logsOpen = false;
let subKey = '';
const MODES = ['system', 'tun', 'proxy'];
let modeTabs = null, loginTabs = null;
let heroHold = null, loginHold = null, prevStatus = null;

async function call(fn, ...args) {
  const r = await fn(...args);
  if (!r.ok) throw new Error(r.error);
  return r.data;
}

function show(id, on) { $(id).hidden = !on; }
function setErr(id, msg) { const e = $(id); e.textContent = msg || ''; e.hidden = !msg; }
const toast = msg => UI.toast(msg);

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

const themeKey = () => [Theme.skin.id, Theme.light ? 1 : 0, Theme.c.accent, Theme.prefs().cat, Theme.prefs().anim].join(',');
function renderSeason() {
  const box = $('season'); box.textContent = '';
  const b = Hero.banner();
  if (b) box.appendChild(b);
}

function render() {
  if (!st) return;
  if (st.payPending && !prevPending) { payGaveUp = false; payTries = 0; }   // новый платёж: проверки начинаем заново
  prevPending = !!st.payPending;
  const needLogin = !st.hasSub && !st.loggedIn;
  show('btn-settings', !needLogin);
  show('view-login', needLogin);
  show('view-main', screen === 'auto' && !needLogin);
  show('view-settings', screen === 'settings' && !needLogin);
  show('view-vpn', screen === 'vpn' && !needLogin);
  show('view-plans', screen === 'plans' && !needLogin);
  show('btn-plans', !needLogin);
  if (screen !== 'auto' && needLogin) screen = 'auto';
  if (needLogin) {
    loginHold.show('login|' + themeKey(), () => Hero.make({ cs: 2, title: 'Войдите в VPN', sub: 'Через Telegram или по почте. Ключ подписки появится здесь', stats: [] }));
  }
  if (!needLogin) { renderMain(); renderUpdate(); if (screen !== 'auto') renderSettings(); if (screen === 'plans') renderPlans(); }
}

const MODE_LABEL = { system: 'системный прокси', tun: 'TUN', proxy: 'только прокси' };

function modeHint() {
  if (st.mode === 'system') return 'Браузеры и большинство программ. Права администратора не нужны.';
  if (st.mode === 'tun') return 'Весь трафик компьютера, включая игры и программы без поддержки прокси. Нужны права администратора.';
  return `Системные настройки не меняются. В нужной программе укажите SOCKS5 127.0.0.1:${st.settings.socksPort} или HTTP 127.0.0.1:${st.settings.httpPort}.`;
}

function renderMain() {
  const btn = $('connect');
  const s = st.status;
  document.documentElement.dataset.vpn = s;     // дизайн: свечение фона по состоянию
  const canConnect = !(st.busy || (s !== 'connected' && (!st.servers.length || !st.xrayAvailable || !st.windows || (st.mode === 'tun' && !st.tunAvailable))));
  btn.disabled = !canConnect || s === 'connecting';
  btn.classList.toggle('stop', s === 'connected');
  btn.setAttribute('aria-label', s === 'connected' ? 'Отключить' : 'Подключить');
  $('connect-text').textContent = s === 'connected' ? 'Отключить' : s === 'connecting' ? 'Подключаемся…' : 'Подключить';

  // карточка с котом
  const si0 = st.subInfo;
  const react = prevStatus && prevStatus !== s ? (s === 'connected' ? 1 : s === 'error' ? 3 : s === 'connecting' ? 4 : prevStatus === 'connected' ? 2 : 0) : 0;
  prevStatus = s;
  const noSub = !st.servers.length && !st.loading;
  let hs;
  if (noSub) {
    hs = si0 && si0.frozen
      ? { cs: 1, title: 'Подписка заморожена', sub: 'Разморозьте её в личном кабинете, чтобы снова пользоваться VPN' }
      : { cs: 2, title: 'Нет активной подписки', sub: 'Оформите тариф в разделе «Подписки» — ключ появится здесь сразу после оплаты' };
  } else {
    const plan = si0 && si0.name ? UI.fmt.planName(si0.name) : '';
    const where = s === 'connected' ? [plan, st.activeServer, MODE_LABEL[st.activeMode]].filter(Boolean).join(' · ') : '';
    hs = s === 'connected' ? { cs: 0, title: 'Защита включена', sub: where }
      : s === 'connecting' ? { cs: 4, title: 'Подключаемся…', sub: 'Кот просыпается, секунду' }
      : s === 'error' ? { cs: 3, title: 'Не удалось подключиться', sub: String(st.error || 'Попробуйте ещё раз').split('\n')[0].slice(0, 90) }
      : { cs: 3, title: 'VPN выключен', sub: 'Нажмите «Подключить» — и кот проснётся' };
  }
  if (si0 && hs.cs !== 1 && hs.cs !== 2) {
    hs.stats = [
      ['Осталось', si0.lifetime ? 'Бессрочно' : si0.daysLeft != null ? UI.fmt.days(si0.daysLeft) : '—'],
      ['Действует до', si0.lifetime ? '∞' : UI.fmt.date(si0.endDate) || '—'],
      ['Серверов', String(st.servers.length)]
    ];
  }
  heroHold.show([hs.cs, hs.title, hs.sub, JSON.stringify(hs.stats || ''), themeKey()].join('|'), () => Hero.make(Object.assign({ react }, hs)));
  modeTabs.select(MODES.indexOf(st.mode), true);
  $('modes').classList.toggle('locked', st.busy || s === 'connected');
  $('mode-hint').textContent = modeHint();
  const wt = $('warn-tun');
  // нехватку компонентов TUN показывает блок докачки (warn-core)
  if (st.mode === 'tun' && st.windows && !st.isAdmin && s !== 'connected') { wt.textContent = 'При подключении Windows запросит права администратора, приложение перезапустится и подключится само.'; wt.hidden = false; }
  else wt.hidden = true;
  setErr('main-err', s === 'error' ? st.error : '');
  const needTun = st.mode === 'tun' && st.windows && !st.tunAvailable;
  const core = st.core || { status: 'idle' };
  const showCore = st.windows && (!st.xrayAvailable || needTun) && !(core.status === 'done' && !core.error);
  show('warn-core', showCore);
  if (showCore) {
    const what = !st.xrayAvailable ? 'ядро Xray' : 'компоненты TUN (tun2socks, wintun)';
    $('core-text').textContent = core.status === 'working' ? `Скачиваем компоненты… ${core.text || ''}`
      : core.status === 'error' ? `Не удалось скачать ${what}: ${core.error}`
      : core.error ? core.error : `Не найдено: ${what}. Их можно скачать с GitHub.`;
    $('core-btn').hidden = core.status === 'working';
    $('core-btn').textContent = core.status === 'error' ? 'Повторить' : 'Скачать';
  }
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
    else if (si.endDate) line = `Действует до ${fmtDate(si.endDate)}`;
    $('sub-line').textContent = line;
    const hasLimit = si.limit && si.limit > 0 && si.used != null;
    const key = [si.daysLeft, si.lifetime, si.used, si.limit, si.frozen, Theme.c.accent].join('|');
    if (key !== subKey) {               // пересобираем только при изменении, чтобы не перезапускать анимацию
      subKey = key;
      const ring = $('sub-ring'); ring.textContent = '';
      const C = Theme.c;
      if (!si.lifetime && si.daysLeft != null) {
        const total = [31, 93, 186, 366].find(t => t >= si.daysLeft) || si.daysLeft;
        ring.appendChild(UI.daysRing(si.frozen ? C.cyan : si.daysLeft > 7 ? C.accent : si.daysLeft > 3 ? C.amber : C.red, si.daysLeft, total, daysWord(si.daysLeft)));
      } else ring.appendChild(Ic.icon(si.frozen ? 'SNOW' : 'STAR', 34, C.accent));
      const bar = $('sub-bar'); bar.textContent = '';
      if (hasLimit) { const f = si.used / si.limit; bar.appendChild(UI.gradBar(f > 0.9 ? C.red : C.accent, f > 0.9 ? C.amber : C.accent2 || C.accent, f)); }
    }
    $('sub-traffic').textContent = si.used != null ? (hasLimit ? `${fmtBytes(si.used)} из ${fmtBytes(si.limit)}` : `Израсходовано ${fmtBytes(si.used)}`) : '';
  }

  $('cache-note').textContent = st.loading ? '· обновление…' : st.fromCache ? '· из сохранённой копии' : '';
  const ul = $('servers');
  ul.textContent = '';
  for (const sv of st.servers) {
    const li = document.createElement('li');
    if (sv.name === st.selected) li.className = 'sel';
    const r = document.createElement('span'); r.className = 'radio';
    const [fl, title] = UI.splitName(sv.name);
    const n = document.createElement('span'); n.className = 'name'; n.textContent = title; n.title = sv.name;
    const ms = document.createElement('span'); ms.className = 'ms';
    if (sv.ping == null) ms.textContent = '';
    else if (sv.ping < 0) { ms.textContent = 'нет ответа'; ms.classList.add('bad'); }
    else { ms.textContent = `${sv.ping} мс`; ms.classList.add(sv.ping < 120 ? 'good' : sv.ping < 300 ? 'mid' : 'bad'); }
    li.append(r, UI.flag(fl, 18), n, ms);
    li.addEventListener('click', () => pick(sv.name));
    ul.appendChild(li);
  }
  show('empty', !st.servers.length && !st.loading);
}

// ---------- обновления ----------
function renderUpdate() {
  const u = st.update, { h } = UI;
  const ban = $('upd-banner'), box = $('upd-box');
  if (!u) { ban.hidden = true; return; }
  const auto = u.mode === 'auto';
  const act = u.status === 'available' ? (auto ? ['Скачать', () => call(window.vpn.updDownload)] : ['Открыть страницу', () => call(window.vpn.updOpen)])
    : u.status === 'ready' ? ['Установить и перезапустить', () => call(window.vpn.updInstall)] : null;
  const run = fn => async () => { try { await fn(); } catch (e) { toast(e.message); } };

  // плашка на главном экране
  const key = [u.status, u.version, u.progress].join('|');
  const showBan = ['available', 'downloading', 'ready'].includes(u.status);
  ban.hidden = !showBan;
  if (showBan && ban.dataset.k !== key) {
    ban.dataset.k = key; ban.textContent = '';
    const title = u.status === 'downloading' ? `Загрузка обновления… ${u.progress}%` : u.status === 'ready' ? `Версия ${u.version} скачана` : `Доступна версия ${u.version}`;
    ban.append(Ic.icon('BOLT', 26, Theme.c.accent),
      h('div', { class: 'upd-text' }, h('b', { text: title }), u.notes && u.status === 'available' ? h('div', { class: 'muted small upd-notes', text: u.notes }) : null,
        u.status === 'downloading' ? UI.gradBar(Theme.c.accent, Theme.c.accent2 || Theme.c.accent, u.progress / 100) : null),
      act ? UI.btn(act[0], true, run(act[1])) : null);
  }

  // раздел в настройках
  const line = { idle: '', checking: 'Проверяем…', none: 'Установлена последняя версия', available: `Доступна версия ${u.version}`, downloading: `Загрузка ${u.progress}%`, ready: `Версия ${u.version} готова к установке`, error: u.error || 'Не удалось проверить' }[u.status];
  const k2 = [u.status, u.version, u.progress, u.mode, u.error].join('|');
  if (box.dataset.k !== k2) {
    box.dataset.k = k2; box.textContent = '';
    box.append(h('div', { class: 'card upd-set' },
      h('div', { class: 'upd-text' }, h('b', { text: `Версия ${u.current}` }), h('div', { class: u.status === 'error' ? 'err-text small' : 'muted small', text: line + (!auto && u.status === 'available' ? ' · автоустановка недоступна в этой сборке' : '') })),
      act ? UI.btn(act[0], true, run(act[1])) : UI.btn('Проверить', false, run(() => call(window.vpn.updCheck)))));
    box.firstChild.querySelector('.btn:not(.primary)') && (box.firstChild.querySelector('.btn').disabled = u.status === 'checking');
  }
}

function renderSettings() {
  const c = st.settings;
  $('set-auto').checked = c.autostart; $('set-hidden').checked = c.startHidden;
  $('set-autoconn').checked = c.autoConnect; $('set-tray').checked = c.closeToTray;
  $('set-updauto').checked = c.autoUpdate;
  show('apply-note', st.status === 'connected'); show('apply-note-vpn', st.status === 'connected');
  if (screen === 'vpn') renderVpn();
  $('ver').textContent = `Версия ${st.version}`;
}


// ---------- экран «Настройки VPN» ----------
let vpnKey = '';
function renderVpn() {
  const box = $('vpn-body'), c = st.settings;
  const key = JSON.stringify([c, st.geoAvailable, st.mode, st.dnsPresets.length]);
  if (key === vpnKey || box.contains(document.activeElement) && /INPUT|TEXTAREA/.test(document.activeElement.tagName)) return;
  vpnKey = key;
  const { h } = UI, tun = st.mode === 'tun';
  const save = patch => saveSetting(patch);
  const sw = (t, sub, k, on = true) => UI.switchRow(t, sub, c[k], v => save({ [k]: v }), on);
  const group = (icon, color, title, sub, ...rows) => h('div', { class: 'vgroup', vars: { '--c': color } },
    h('div', { class: 'vg-head' }, h('span', { class: 'vg-ic' }, Ic.icon(icon, 20)), h('div', {}, h('div', { class: 'vg-title', text: title }), h('div', { class: 'vg-sub', text: sub }))), ...rows);

  const active = [['Обход DPI', c.fragment], ['IPv6', c.ipv6], ['РФ напрямую', c.bypassRu && st.geoAvailable && !tun], ['Без рекламы', c.adBlock && st.geoAvailable],
    ['Mux', c.mux], ['Лучший сервер', c.autoBest], ['Доступ из сети', c.allowLan]].filter(x => x[1]).map(x => x[0]);
  const summary = h('div', { class: 'vsum' },
    h('div', { class: 'vsum-n', text: String(active.length) }),
    h('div', { class: 'vsum-t' }, h('b', { text: active.length ? 'Включено опций' : 'Всё по умолчанию' }),
      h('div', { class: 'vsum-pills' }, active.length ? active.map(a => h('span', { class: 'pill', text: a })) : h('span', { class: 'muted small', text: 'Включите нужное ниже. Для большинства людей достаточно настроек по умолчанию' }))));

  const dns = h('div', { class: 'dnsgrid' }, st.dnsPresets.map((p, i) => h('button', { type: 'button', class: 'dns-card press' + (c.dns === i ? ' on' : ''), onclick: () => save({ dns: i }) },
    h('b', { text: p.title }), h('span', { text: p.note }))));

  const ta = h('textarea', { id: 'set-direct', class: 'direct-ta', rows: '4', spellcheck: 'false', placeholder: 'example.com\nbank.ru\n192.168.1.0/24' });
  ta.value = c.customDirect || '';
  const sp = h('input', { id: 'set-socks', type: 'number', min: '1024', max: '65535' }), hp = h('input', { id: 'set-http', type: 'number', min: '1024', max: '65535' });
  sp.value = c.socksPort; hp.value = c.httpPort;
  const lvl = ['none', 'error', 'warning', 'info'];

  box.textContent = '';
  box.append(summary,
    group('SHIELD', 'var(--accent)', 'Обход блокировок', 'Защита от слежки и фильтрации',
      sw('Обход DPI', 'Дробит начало TLS-рукопожатия. Помогает там, где VPN режут по сигнатуре', 'fragment'),
      c.fragment ? UI.segmented(['Мягкий обход', 'Сильный обход'], c.fragStrong ? 1 : 0, i => save({ fragStrong: i === 1 })) : null,
      sw('Разрешить IPv6', 'По умолчанию закрыт, чтобы адрес не утекал мимо VPN', 'ipv6'),
      sw('Блокировать рекламу', st.geoAvailable ? 'Домены рекламы и трекеров отсекаются прямо в ядре' : 'Недоступно: рядом с ядром нет geosite.dat', 'adBlock', st.geoAvailable)),
    group('BOLT', 'var(--green)', 'Скорость', 'Как быстрее открывать сайты',
      sw('Российские сайты напрямую', !st.geoAvailable ? 'Недоступно: рядом с ядром нет geoip.dat' : tun ? 'В режиме TUN не работает: прямой трафик ушёл бы обратно в туннель' : 'Домены .ru, .su, .рф и IP России идут мимо VPN', 'bypassRu', st.geoAvailable && !tun),
      sw('Мультиплексирование (Mux)', 'Несколько запросов в одном соединении. Быстрее на слабых каналах', 'mux'),
      sw('Сразу лучший сервер', 'При подключении выбирается сервер с наименьшим пингом', 'autoBest')),
    group('GLOBE', Theme.c.cyan, 'DNS', 'Кто отвечает на запросы имён, если подписка не задаёт свой', dns),
    group('LINK', Theme.c.violet, 'Свои исключения', tun ? 'В режиме TUN не работает' : 'Эти сайты и адреса всегда идут напрямую, мимо VPN',
      ta, h('div', { class: 'row' }, UI.btn('Сохранить список', false, () => save({ customDirect: ta.value }).then(() => toast('Список сохранён'))),
        h('span', { class: 'muted small', text: 'Домены или IPv4, через пробел, запятую или с новой строки' }))),
    group('SLIDERS', 'var(--amber)', 'Сеть и порты', 'Куда подключаются другие программы',
      h('div', { class: 'row ports' }, h('label', { class: 'half' }, 'SOCKS-порт', sp), h('label', { class: 'half' }, 'HTTP-порт', hp)),
      UI.btn('Сохранить порты', false, () => save({ socksPort: parseInt(sp.value, 10), httpPort: parseInt(hp.value, 10) }).then(() => toast('Порты сохранены'))),
      sw('Доступ из локальной сети', 'Прокси увидят телефон и другие устройства дома. Включайте только в доверенной сети', 'allowLan')),
    group('CLOCK', Theme.c.red, 'Журнал ядра', 'Сколько подробностей писать, когда что-то не работает',
      UI.segmented(['Тихо', 'Ошибки', 'Обычный', 'Подробный'], Math.max(0, lvl.indexOf(c.logLevel)), i => save({ logLevel: lvl[i] }))));
}


// ---------- экран «Подписки и покупка» ----------
// Две вкладки, как в Android (BuyVpn.kt): «Подписки» — все подписки аккаунта, «Купить» — срок, тариф, способ оплаты и сумма внизу.
// Состояние покупки живёт в shopS и не сбрасывается при переключении вкладок и обновлении данных.
let plansTab = -1, plansTabs = null, planBodyKey = '';
const shopS = { cat: null, loading: false, err: '', plan: null, method: '', quote: null, qTok: 0, payBusy: false };
let payTimer = null, payGen = 0, payActive = false, payGaveUp = false, payTries = 0, payNote = '', prevPending = false;

const rub = UI.fmt.rub;
const openCabinet = () => call(window.vpn.openCabinet).catch(e => toast(e.message));

function shopReset() { shopS.cat = null; shopS.loading = false; shopS.err = ''; shopS.plan = null; shopS.method = ''; shopS.quote = null; planBodyKey = ''; }

/** Тарифы и способы оплаты. Выбор по умолчанию: популярный тариф и первый способ. */
let catPromise = null;
function loadCatalog(force) {
  if (!catPromise) catPromise = fetchCatalog(force).finally(() => { catPromise = null; });
  return catPromise;
}
async function fetchCatalog(force) {
  shopS.loading = true; shopS.err = ''; planBodyKey = '';
  if (screen === 'plans') renderPlans();
  try {
    const cat = await call(window.vpn.shopCatalog, !!force);
    shopS.cat = cat;
    const keep = shopS.plan && cat.plans.find(p => p.uuid === shopS.plan.uuid);
    shopS.plan = keep || cat.plans.find(p => p.popular) || cat.plans[0] || null;
    if (!cat.methods.some(m => m.id === shopS.method)) shopS.method = cat.methods[0] ? cat.methods[0].id : '';
  } catch (e) { shopS.err = e.message; }
  shopS.loading = false; planBodyKey = '';
  if (screen === 'plans') renderPlans();
  return shopS.cat;
}

function totalMinor() {
  const q = shopS.quote;
  if (!q) return -1;
  const v = q.byProvider[shopS.method];
  return v >= 0 ? v : q.base;
}
function paintTotal() {
  const m = totalMinor();
  $('pay-total').textContent = m >= 0 ? rub(m) : shopS.quote ? '—' : '…';
}
function requestQuote() {
  const p = shopS.plan;
  if (!p) return;
  const my = ++shopS.qTok;
  $('pay-cap').textContent = `К оплате · ${UI.fmt.days(p.days)}`;
  shopS.quote = null; paintTotal();
  call(window.vpn.shopQuote, p.uuid)
    .then(q => { if (my === shopS.qTok) { shopS.quote = q; paintTotal(); } })
    .catch(() => { if (my === shopS.qTok) { shopS.quote = { base: -1, byProvider: {} }; paintTotal(); } });
}
function setPayInfo(t) { const e = $('pay-info'); e.textContent = t || ''; e.hidden = !t; }

async function payNow() {
  if (shopS.payBusy || !shopS.plan || !shopS.method) return;
  shopS.payBusy = true; $('pay-go').disabled = true; setPayInfo('Создаём платёж…');
  try {
    const r = await call(window.vpn.shopPay, shopS.plan.uuid, shopS.method);
    setPayInfo(r.opened ? 'Платёж создан. Оплатите в браузере и вернитесь сюда.' : 'Не удалось открыть браузер. Ссылка на оплату скопирована: вставьте её в адресную строку.');
    payGaveUp = false; pollPay(true);
  } catch (e) { setPayInfo('Ошибка: ' + e.message); }
  shopS.payBusy = false; $('pay-go').disabled = false;
}

// ----- ожидание оплаты: раз в 4 секунды, до 4 минут; оплачен и выдан — подписка уже в списке -----
function paintPending() {
  const on = !!st.payPending;
  $('plans-pending').hidden = !on;
  if (on) $('pend-note').textContent = payNote || '⏳ Ждём подтверждение оплаты…';
}
function pollPay(reset) {
  clearTimeout(payTimer); payTimer = null;
  const my = ++payGen;   // новая проверка гасит старую: «ждём»/сбой от прежней цепочки игнорируем, «оплачено» и «отменён» учитываем всегда
  if (reset) { payTries = 0; payGaveUp = false; }
  if (!st || !st.payPending) { payActive = false; return; }
  payActive = true;
  payNote = reset ? '⏳ Проверяем оплату…' : '⏳ Ждём подтверждение оплаты…';
  paintPending();
  call(window.vpn.payStatus).then(res => {
    if (res === 'done') { payActive = false; payNote = ''; toast('Оплата прошла — подписка готова'); plansTab = 0; planBodyKey = ''; if (screen === 'plans') renderPlans(); return; }
    if (res === 'failed') { payActive = false; payNote = ''; toast('Платёж отменён или истёк'); return; }
    if (my !== payGen) return;
    if (res === 'none') { payActive = false; return; }
    if (++payTries >= 60) { payActive = false; payGaveUp = true; payNote = 'Оплата пока не подтвердилась. Нажмите «Проверить сейчас» после оплаты.'; paintPending(); return; }
    payTimer = setTimeout(() => pollPay(false), 4000);
  }).catch(e => { if (my !== payGen) return; payActive = false; payGaveUp = true; payNote = e.message; paintPending(); });
}

// ----- шторка со списком и ввод своего срока -----
function listSheet(title, items, onPick) {
  UI.sheet(title, (box, close) => {
    box.appendChild(UI.h('div', { class: 'sheet-list' }, items.map((t, i) => UI.h('button', { type: 'button', class: 'sheet-item rip press', text: t, onclick: () => { close(); onPick(i); } }))));
  });
}
function askCustomDays(done) {
  UI.sheet('Свой срок, дней', (box, close) => {
    const inp = UI.h('input', { type: 'number', min: '3', max: '365', placeholder: 'от 3 до 365' });
    const err = UI.h('div', { class: 'err', hidden: true });
    const go = () => {
      const n = parseInt(inp.value, 10);
      if (!(n >= 3 && n <= 365)) { err.textContent = 'Введите число от 3 до 365'; err.hidden = false; return; }
      close(); done(n);
    };
    inp.addEventListener('keydown', e => { if (e.key === 'Enter') go(); });
    box.append(inp, err, UI.btnGrid([UI.gbtn('Отмена', false, close), UI.gbtn('Продолжить', true, go)]));
  });
}

// ----- продление: срок → цена → способ оплаты → страница оплаты -----
function renewFlow(x) {
  const opts = ['1 месяц', '7 дней', '14 дней', '60 дней', '90 дней', 'Свой срок…'];
  const vals = [null, 7, 14, 60, 90, -1];
  listSheet('На сколько продлить?', opts, i => (vals[i] === -1 ? askCustomDays(n => renewQuote(x, n)) : renewQuote(x, vals[i])));
}
async function renewQuote(x, days) {
  toast('Считаем цену…');
  let cat, q;
  try {
    cat = shopS.cat || await loadCatalog(false);
    q = await call(window.vpn.shopRenewQuote, x.id, days);
  } catch (e) { toast(e.message); return; }
  if (!st.loggedIn) return;
  if (!cat || !cat.methods.length) { toast(shopS.err ? 'Не удалось загрузить способы оплаты: ' + shopS.err : 'Оплата сейчас недоступна'); return; }
  const items = cat.methods.map(m => (q.byProvider[m.id] >= 0 ? `${m.name} — ${rub(q.byProvider[m.id])}` : m.name));
  const title = q.newEnd.length >= 10 ? `Продлить до ${UI.fmt.date(q.newEnd)}` : 'Продлить подписку';
  listSheet(title, items, async i => {
    try {
      const r = await call(window.vpn.shopRenew, x.id, cat.methods[i].id, days);
      toast(r.opened ? 'Платёж создан. Оплатите в браузере' : 'Браузер не открылся, ссылка на оплату скопирована');
      payGaveUp = false; pollPay(true);
    } catch (e) { toast(e.message); }
  });
}

// ----- вкладка «Подписки» -----
function paintMine() {
  const subs = st.subs || [], { h } = UI, box = $('plans-body'), C = Theme.c;
  const card = x => {
    const ok = x.active && !x.frozen;
    const stateText = x.frozen ? 'Заморожена' : x.active ? 'Активна' : 'Не активна';
    const left = x.lifetime ? 'Бессрочная' : x.daysLeft != null ? `Осталось ${UI.fmt.days(x.daysLeft)}` : '';
    const until = !x.lifetime && x.endDate ? `до ${fmtDate(x.endDate)}` : '';
    const hasLimit = x.limit && x.limit > 0 && x.used != null;
    const f = hasLimit ? x.used / x.limit : 0;
    const tone = x.frozen ? C.cyan : ok ? C.green : C.red;
    const use = x.current ? h('span', { class: 'badge ok', text: 'Выбрана' })
      : x.selectable ? UI.btn('Использовать', false, async () => { try { await call(window.vpn.useSub, x.id); toast('Подписка выбрана'); } catch (e) { toast(e.message); } })
        : h('span', { class: 'muted small', text: 'Нет ссылки' });
    const renew = x.renewable && !x.lifetime && st.loggedIn ? UI.btn('Продлить', true, () => renewFlow(x)) : null;
    return h('div', { class: 'plan-card' + (x.current ? ' cur' : ''), vars: { '--c': tone } },
      h('div', { class: 'pc-ic' }, Ic.icon(x.frozen ? 'SNOW' : x.lifetime ? 'STAR' : 'CROWN', 24)),
      h('div', { class: 'pc-main' },
        h('div', { class: 'pc-top' }, h('b', { class: 'pc-name', text: UI.fmt.planName(x.name) || 'Подписка' }), h('span', { class: 'badge ' + (ok ? 'ok' : 'bad'), text: stateText })),
        h('div', { class: 'muted small', text: [left, until].filter(Boolean).join(' · ') }),
        hasLimit ? h('div', {}, UI.gradBar(f > 0.9 ? C.red : C.accent, f > 0.9 ? C.amber : C.accent2 || C.accent, f), h('div', { class: 'muted small', text: `${fmtBytes(x.used)} из ${fmtBytes(x.limit)}` })) : (x.used != null ? h('div', { class: 'muted small', text: `Израсходовано ${fmtBytes(x.used)}` }) : null)),
      h('div', { class: 'pc-act' }, use, renew));
  };
  box.textContent = '';
  if (!subs.length) {
    box.append(UI.emptyCard('Подписок пока нет', 'Выберите тариф — ключ появится здесь сразу после оплаты.', 'Выбрать тариф', () => switchPlansTab(1)));
  } else {
    box.append(h('div', { class: 'sec-title', text: subs.length > 1 ? `Мои подписки (${subs.length})` : 'Моя подписка' }), h('div', { class: 'plan-list' }, subs.map(card)));
  }
  box.append(h('div', { class: 'row plans-foot' },
    UI.btn(st.loading ? 'Обновляем…' : 'Обновить список', false, async () => { try { await call(window.vpn.refresh); toast('Список обновлён'); } catch (e) { toast(e.message); } }),
    UI.btn('Личный кабинет', false, openCabinet)),
    h('p', { class: 'hint', text: 'Устройства, заморозка и новая ссылка подписки пока доступны в личном кабинете.' }));
}

// ----- вкладка «Купить» -----
function paintBuy() {
  const { h } = UI, box = $('plans-body');
  box.textContent = '';
  if (!st.loggedIn) {
    box.append(UI.emptyCard('Нужен вход в аккаунт', 'Покупка работает после входа через Telegram или по почте. Сейчас приложение использует ссылку подписки.', 'Открыть личный кабинет', openCabinet));
    return;
  }
  if (shopS.loading && !shopS.cat) { box.append(h('p', { class: 'muted', text: 'Загружаем тарифы…' })); return; }
  if (shopS.err && !shopS.cat) {
    box.append(h('div', { class: 'err', text: 'Не удалось загрузить тарифы: ' + shopS.err }), UI.btn('Повторить', true, () => loadCatalog(true)));
    return;
  }
  const cat = shopS.cat;
  if (!cat || !cat.plans.length || !cat.methods.length) { box.append(UI.emptyCard('Покупка сейчас недоступна', 'Загляните позже.', null)); return; }

  const dayVals = [...new Set(cat.plans.map(p => p.days))];
  const daysRow = h('div', { class: 'days-row' }), planBox = h('div', { class: 'tplans' }), methodRow = h('div', { class: 'methods' });

  const pickPlan = p => { shopS.plan = p; paintDays(); paintPlans(); requestQuote(); };
  function paintDays() {
    daysRow.textContent = '';
    for (const d of dayVals) {
      const on = d === shopS.plan.days;
      daysRow.appendChild(h('button', {
        type: 'button', class: 'days-chip rip press' + (on ? ' on' : ''), text: UI.fmt.days(d),
        onclick: () => {
          const inDays = cat.plans.filter(p => p.days === d);   // тот же тариф на новый срок, иначе популярный, иначе первый
          pickPlan(inDays.find(p => p.name === shopS.plan.name) || inDays.find(p => p.popular) || inDays[0]);
        }
      }));
    }
  }
  function paintPlans() {
    planBox.textContent = '';
    for (const p of cat.plans.filter(x => x.days === shopS.plan.days)) {
      const on = p.uuid === shopS.plan.uuid;
      const tag = p.special ? 'Особый' : p.popular ? 'Популярный' : '';
      planBox.appendChild(h('button', { type: 'button', class: 'tplan rip press' + (on ? ' on' : ''), onclick: () => pickPlan(p) },
        h('span', { class: 'tp-n', text: String(p.devices) }),
        h('span', { class: 'tp-mid' }, h('span', { class: 'tp-name' }, h('b', { text: p.name || 'Тариф' }), tag ? h('span', { class: 'tp-pill', text: tag }) : null), h('span', { class: 'muted small', text: UI.fmt.devices(p.devices) })),
        h('b', { class: 'tp-price', text: rub(p.price) }),
        h('span', { class: 'tp-check' }, on ? Ic.icon('CHECK', 14) : null)));
    }
  }
  function paintMethods() {
    methodRow.textContent = '';
    for (const m of cat.methods) {
      methodRow.appendChild(h('button', { type: 'button', class: 'method rip press' + (m.id === shopS.method ? ' on' : ''), text: m.name, onclick: () => { shopS.method = m.id; paintMethods(); paintTotal(); } }));
    }
  }
  paintDays(); paintPlans(); paintMethods();
  box.append(UI.label('CLOCK', 'На какой срок'), daysRow, UI.label('STAR', 'Тариф'), planBox, UI.label('WALLET', 'Способ оплаты'), methodRow,
    h('p', { class: 'hint', text: 'Комиссия способа оплаты уже учтена в сумме внизу. Оплата откроется в браузере.' }));
}

function switchPlansTab(i) {
  plansTab = i; planBodyKey = ''; plansTabs.select(i, true);
  renderPlans();
}

function renderPlans() {
  if (!st.loggedIn) { if (shopS.cat || shopS.err) shopReset(); }
  else if (!shopS.cat && !shopS.loading && !shopS.err) loadCatalog(false);
  if (plansTab < 0) plansTab = (st.subs || []).length ? 0 : 1;
  plansTabs.select(plansTab, false);
  if (st.payPending && !payActive && !payGaveUp) pollPay(true);
  paintPending();
  const key = plansTab === 0 ? ['m', JSON.stringify(st.subs || []), st.loading, st.loggedIn, Theme.c.accent].join('|')
    : ['b', st.loggedIn, !!shopS.cat, shopS.loading, shopS.err].join('|');
  if (key !== planBodyKey) {
    planBodyKey = key;
    if (plansTab === 0) paintMine(); else paintBuy();
    if (plansTab === 1 && shopS.cat && shopS.plan) requestQuote();
  }
  const canPay = plansTab === 1 && st.loggedIn && !!shopS.cat && shopS.cat.plans.length > 0 && shopS.cat.methods.length > 0;
  show('pay-bar', canPay);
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
  for (const p of ['tg', 'mail', 'url']) show('pane-' + p, p === name);
  setErr('login-err', '');
}

async function saveSetting(patch) {
  const id = screen === 'vpn' ? 'vpn-err' : 'set-err';
  try { await call(window.vpn.setSettings, patch); setErr(id, ''); } catch (e) { setErr(id, e.message); }
}

function bind() {
  $('connect').addEventListener('click', toggleConnect);
  $('btn-settings').addEventListener('click', () => { screen = screen === 'settings' ? 'auto' : 'settings'; render(); });
  $('btn-back').addEventListener('click', () => { screen = 'auto'; render(); });
  $('btn-vpnset').addEventListener('click', () => { screen = 'vpn'; render(); });
  $('btn-plans').addEventListener('click', () => { screen = screen === 'plans' ? 'auto' : 'plans'; render(); });
  $('btn-plansmain').addEventListener('click', () => { screen = 'plans'; render(); });
  $('btn-plans-back').addEventListener('click', () => { screen = 'auto'; render(); });
  $('pay-go').addEventListener('click', payNow);
  $('pend-check').addEventListener('click', () => pollPay(true));
  $('pend-drop').addEventListener('click', async () => { clearTimeout(payTimer); payGen++; payActive = false; payNote = ''; try { await call(window.vpn.payCancel); } catch (e) { toast(e.message); } });
  $('btn-vpn-back').addEventListener('click', () => { screen = 'auto'; render(); });

  $('tg-start').addEventListener('click', startTg);
  $('tg-cancel').addEventListener('click', stopTg);
  $('tg-reopen').addEventListener('click', () => call(window.vpn.tgReopen).catch(e => toast(e.message)));
  $('pane-mail').addEventListener('submit', e => { e.preventDefault(); loginWith(() => call(window.vpn.loginEmail, $('in-email').value, $('in-pass').value).then(() => { $('in-pass').value = ''; }), $('mail-go'), 'login-err'); });
  $('pane-url').addEventListener('submit', e => { e.preventDefault(); loginWith(() => call(window.vpn.manualUrl, $('in-url').value).then(() => { $('in-url').value = ''; }), $('url-go'), 'login-err'); });
  for (const id of ['btn-cabinet-login']) $(id).addEventListener('click', () => call(window.vpn.openCabinet).catch(e => toast(e.message)));

  $('core-btn').addEventListener('click', () => call(window.vpn.coreDownload).catch(e => toast(e.message)));
  $('btn-ping').addEventListener('click', () => call(window.vpn.pingAll).catch(e => toast(e.message)));
  $('btn-refresh').addEventListener('click', async () => { try { await call(window.vpn.refresh); toast('Список обновлён'); } catch (e) { toast(e.message); } });

  const bool = { 'set-updauto': 'autoUpdate', 'set-auto': 'autostart', 'set-hidden': 'startHidden', 'set-autoconn': 'autoConnect', 'set-tray': 'closeToTray' };
  for (const [id, key] of Object.entries(bool)) $(id).addEventListener('change', e => saveSetting({ [key]: e.target.checked }));

  $('empty').appendChild(UI.emptyCard('Серверов нет', 'Для работы нужна действующая подписка.', 'Купить подписку', () => { plansTab = 1; planBodyKey = ''; screen = 'plans'; render(); }));
  $('set-tiles').appendChild(UI.grid([
    UI.tile('CLOCK', 'Журнал', Theme.c.cyan, async () => {
      logsOpen = !logsOpen;
      show('logbox', logsOpen); show('logbtns', logsOpen);
      if (logsOpen) { const l = await call(window.vpn.logs); $('logbox').textContent = l.join('\n'); $('logbox').scrollTop = 1e9; }
    }),
    UI.tile('USERS', 'Кабинет', Theme.c.violet, openCabinet),
    UI.tile('LOGOUT', 'Выйти', Theme.c.red, () => UI.confirmSheet('Выйти из аккаунта?', 'Сохранённая подписка будет удалена.', 'Выйти', async () => {
      try { await call(window.vpn.logout); screen = 'auto'; plansTab = -1; shopReset(); payNote = ''; payActive = false; payGen++; clearTimeout(payTimer); } catch (e) { toast(e.message); }
    }, { danger: true }))
  ]));
  $('btn-copylog').addEventListener('click', () => call(window.vpn.copyLogs).then(() => toast('Журнал скопирован')));

  window.vpn.onState(s => { st = s; render(); });
  window.vpn.onLog(line => {
    if (!logsOpen) return;
    const b = $('logbox'); const atEnd = b.scrollTop + b.clientHeight >= b.scrollHeight - 8;
    b.textContent += (b.textContent ? '\n' : '') + line;
    if (atEnd) b.scrollTop = 1e9;
  });
}

// ---------- оформление ----------
function buildAppearance() {
  const { h } = UI, box = $('appearance'), pr = Theme.prefs();
  const set = patch => { Theme.set(patch); buildAppearance(); };
  const seg = (labels, vals, key) => UI.segmented(labels, Math.max(0, vals.indexOf(pr[key])), i => set({ [key]: vals[i] }));
  box.textContent = '';
  box.append(
    seg(['Тёмная', 'Светлая', 'Как в системе'], [1, 2, 0], 'theme'),
    h('div', { class: 'skins' }, Theme.SKINS.map(k => h('button', { type: 'button', class: 'chip' + (pr.skin === k.id ? ' primary' : ''), onclick: () => set({ skin: k.id }) }, h('span', { class: 'em', text: k.emoji }), k.title))),
    h('div', { class: 'sec-title', text: 'Акцентный цвет' }),
    h('div', { class: 'swatches' },
      h('button', { type: 'button', class: 'sw auto' + (!pr.accent ? ' on' : ''), title: 'Как в теме', onclick: () => set({ accent: 0 }) }),
      Theme.ACCENTS.map(a => h('button', { type: 'button', class: 'sw' + (pr.accent === a.id ? ' on' : ''), title: a.title, vars: { '--c': a.dark }, onclick: () => set({ accent: a.id }) }))),
    h('div', { class: 'sec-title', text: 'Кот-аватарка' }),
    h('div', { class: 'cats' }, window.CATS.map((c, i) => h('button', { type: 'button', class: 'chip' + (pr.cat === i ? ' primary' : ''), onclick: () => set({ cat: i }) },
      (() => { const m = h('span', { class: 'cat-mini' }, Ic.cat(i, 46)); m.style.background = c.bg; return m; })(), c.title))),
    h('div', { class: 'sec-title', text: 'Размер текста и скругление' }),
    seg(['Мелкий', 'Обычный', 'Крупный'], [0, 1, 2], 'textSize'),
    seg(['Острые', 'Обычные', 'Круглые'], [0, 1, 2], 'corner'),
    UI.switchRow('Сезонная плашка', 'Поздравление на главном экране', !pr.hideBanner, v => set({ hideBanner: !v })),
    UI.switchRow('Анимации', null, pr.anim, v => set({ anim: v })),
    UI.switchRow('Анимированный фон', 'Снег, листья, звёзды и т. д. по теме', pr.fx, v => set({ fx: v })),
    h('div', { class: 'sr-sub', text: 'Плотность фона' }), seg(['Редкий', 'Обычный', 'Густой'], [0, 1, 2], 'fxDensity'),
    h('div', { class: 'row', style: { marginTop: '10px' } }, UI.btn('Показать заставку', false, () => Splash.show())));
}

(async function init() {
  $('btn-settings').appendChild(Ic.icon('GEAR', 20));
  $('vpnset-ic').appendChild(Ic.icon('SLIDERS', 18));
  $('plansmain-ic').appendChild(Ic.icon('CROWN', 18));
  $('btn-plans').appendChild(Ic.icon('CROWN', 20));
  $('connect-ic').appendChild(Ic.icon('POWER', 20));
  heroHold = Hero.holder(); $('hero-box').appendChild(heroHold);
  loginHold = Hero.holder(); $('login-hero').appendChild(loginHold);
  renderSeason();
  document.addEventListener('themechange', () => { renderSeason(); if (st) render(); });
  Fx.init($('fx'));
  buildAppearance();
  loginTabs = UI.tabs(['Telegram', 'Почта', 'Ссылка'], ['SEND' in Ic.names ? 'SEND' : 'BOLT', 'WALLET', 'LINK'], 0, i => setTab(['tg', 'mail', 'url'][i]));
  $('login-tabs').appendChild(loginTabs.root);
  plansTabs = UI.tabs(['Подписки', 'Купить'], ['CROWN', 'BAG'], 0, i => switchPlansTab(i));
  $('plans-tabs').appendChild(plansTabs.root);
  modeTabs = UI.tabs(['Системный', 'TUN', 'Прокси'], ['PHONE', 'BOLT', 'LINK'], 0, async i => {
    try { await call(window.vpn.setSettings, { mode: MODES[i] }); } catch (e) { toast(e.message); }
  });
  $('modes').appendChild(modeTabs.root);
  bind();
  document.addEventListener('pointerdown', e => {      // волна от касания, как в Android
    const el = e.target.closest && e.target.closest('.rip');
    if (!el || el.disabled || !Theme.animOn()) return;
    const r = el.getBoundingClientRect(), d = Math.max(r.width, r.height) * 2;
    const w = UI.h('i', { class: 'ripple', style: { width: d + 'px', height: d + 'px', left: e.clientX - r.left - d / 2 + 'px', top: e.clientY - r.top - d / 2 + 'px' } });
    el.appendChild(w); setTimeout(() => w.remove(), 600);
  });
  try { st = await call(window.vpn.state); render(); } catch (e) { toast(e.message); }
  Splash.showIfFirstRun();
})();
