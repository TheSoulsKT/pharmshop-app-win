'use strict';
// Покупка и продление подписки: порт логики BuyVpn.kt (тарифы, способы оплаты, статус платежа).
// Здесь только чистые функции без сети и без Electron, чтобы их можно было проверить тестами.
// Суммы сервер отдаёт в копейках.

const ID_RE = /^[A-Za-z0-9_-]{1,128}$/;

/** Названия способов оплаты, как в vpnProviderName (BuyVpn.kt). Незнакомый id показывается как есть. */
const PROVIDERS = {
  platega: 'СБП',
  aurapay: 'СБП 2',
  antilopay: 'СБП 3',
  cryptobot: 'CryptoBot (через Telegram)',
  xrocket: 'xRocket (через Telegram)',
  lzt: 'LZT Market'
};
const providerName = id => PROVIDERS[id] || String(id);

/** Название тарифа для показа: тарифы приходят с VPN-сервера, поэтому переименование делаем здесь (как vpnPlanName в BuyVpn.kt). */
function planName(name) {
  const n = String(name == null ? '' : name).trim();
  if (/пиздат/i.test(n)) return 'Лучший';
  return n.slice(0, 1).toUpperCase() + n.slice(1);
}

const int = v => (Number.isFinite(Number(v)) ? Math.trunc(Number(v)) : 0);

/**
 * Каталог для экрана покупки. Бессрочные тарифы не берём; порядок: по сроку, потом по цене.
 * methods — способы оплаты в порядке сервера.
 */
function catalog(plans, prov) {
  const list = [];
  for (const p of Array.isArray(plans) ? plans : []) {
    if (!p || typeof p !== 'object' || p.is_lifetime) continue;
    const uuid = String(p.uuid || '');
    if (!ID_RE.test(uuid)) continue;
    list.push({
      uuid, name: planName(p.name), days: int(p.days), devices: int(p.devices),
      price: int(p.total_price_display), popular: !!p.is_popular, special: !!p.is_special
    });
  }
  list.sort((a, b) => a.days - b.days || a.price - b.price);
  const methods = [];
  const arr = prov && Array.isArray(prov.providers) ? prov.providers : [];
  for (const id of arr) {
    if (typeof id === 'string' && ID_RE.test(id) && !methods.some(m => m.id === id)) methods.push({ id, name: providerName(id) });
  }
  return { plans: list, methods };
}

/** Итоги по способам оплаты (с комиссией, копейки). base — сумма без выбора способа, -1 если сервер её не дал. */
function totalsOf(q) {
  const byProvider = {};
  const pt = q && typeof q === 'object' ? q.provider_totals : null;
  if (pt && typeof pt === 'object') {
    for (const [k, v] of Object.entries(pt)) if (typeof v === 'number' && isFinite(v) && v >= 0) byProvider[k] = Math.trunc(v);
  }
  const b = q && typeof q.total_display_minor === 'number' && isFinite(q.total_display_minor) ? Math.trunc(q.total_display_minor) : -1;
  return { base: b, byProvider };
}
const quoteTotals = totalsOf;
function renewTotals(q) {
  const t = totalsOf(q);
  const end = q && typeof q.new_end_date === 'string' ? q.new_end_date.slice(0, 40) : '';
  return { base: t.base, byProvider: t.byProvider, newEnd: end };
}

/** Тип состояния заказа/платежа (statusKind в OrderStatus.kt): 0 ждём, 1 в работе, 2 готово, 3 отмена/ошибка, 4 неизвестно, 5 проверка. */
function statusKind(raw) {
  const s = String(raw == null ? '' : raw).toLowerCase().trim();
  const has = list => list.some(x => s.includes(x));
  if (!s) return 4;
  if (['completed', 'complete', 'done', 'delivered', 'success', 'succeeded', 'fulfilled', 'finished', 'sent'].includes(s)) return 2;
  if (has(['cancel', 'fail', 'expire', 'refund', 'reject', 'error'])) return 3;
  if (has(['complet', 'success', 'fulfil', 'finish'])) return 2;
  if (has(['review', 'moderat', 'verif', 'on_hold', 'onhold'])) return 5;
  if (has(['paid', 'process', 'progress', 'deliver', 'confirm', 'send', 'queue', 'work'])) return 1;
  if (has(['pend', 'wait', 'new', 'creat', 'unpaid', 'await'])) return 0;
  return 4;
}

/** Ответ /payments/{id}/status → 'done' | 'failed' | 'wait'. */
function payState(j) {
  const o = j && typeof j === 'object' ? j : {};
  const k = statusKind(o.status);
  if (o.fulfillment === 'done' || k === 2) return 'done';
  if (k === 3) return 'failed';
  return 'wait';
}

/** Срок продления: null — «1 месяц», иначе целое от 3 до 365. */
function validDays(v) {
  if (v == null) return null;
  if (!Number.isInteger(v) || v < 3 || v > 365) throw new Error('Срок продления: от 3 до 365 дней');
  return v;
}

/** Ссылка на страницу оплаты: только https. Пустая строка — ссылки нет или она небезопасна. */
function safeUrl(u) {
  try {
    const p = new URL(String(u || ''));
    return p.protocol === 'https:' ? p.toString() : '';
  } catch (e) { return ''; }
}

// ---------- заморозка, устройства, ссылка, трафик, баланс, смена тарифа ----------

const str = (v, n = 80) => (typeof v === 'string' ? v.slice(0, n) : '');

/** Тарифы для «Больше устройств»: тот же срок, устройств больше, не текущий и не бессрочный; по числу устройств (как startUpgrade в BuyVpn.kt). */
function upgradeCandidates(plans, subscription) {
  const s = subscription && typeof subscription === 'object' ? subscription : {};
  const days = int(s.days), devices = int(s.devices), cur = String(s.plan_uuid || '');
  const out = [];
  for (const p of Array.isArray(plans) ? plans : []) {
    if (!p || typeof p !== 'object' || p.is_lifetime) continue;
    const uuid = String(p.uuid || '');
    if (!ID_RE.test(uuid) || uuid === cur) continue;
    if (int(p.days) === days && int(p.devices) > devices) out.push({ uuid, name: planName(p.name), devices: int(p.devices) });
  }
  return out.sort((a, b) => a.devices - b.devices);
}

/** Расчёт доплаты по тарифу: charge в копейках, enough — хватает ли баланса. */
function upgradeView(plan, q) {
  const o = q && typeof q === 'object' ? q : {};
  return { uuid: plan.uuid, name: plan.name, devices: plan.devices, charge: int(o.charged_display_minor), enough: o.enough_balance !== false };
}

/** Пакеты докупки трафика: только с понятным размером и ценой. */
function packsView(packs) {
  const out = [];
  for (const p of Array.isArray(packs) ? packs : []) {
    const gb = int(p && p.gb);
    if (gb > 0 && gb <= 100000) out.push({ gb, price: int(p.total_display) });
  }
  return out;
}

/** Баланс аккаунта в копейках; -1, если сервер его не дал. */
function balanceOf(profile) {
  const v = profile && profile.balance_display_minor;
  return typeof v === 'number' && isFinite(v) ? Math.trunc(v) : -1;
}

/** Сумма пополнения в рублях: целое от 1 до 100000. Возвращает копейки. */
function topupMinor(rub) {
  if (!Number.isInteger(rub) || rub < 1 || rub > 100000) throw new Error('Сумма пополнения: от 1 до 100000 ₽');
  return rub * 100;
}

/** Размер пакета трафика: целое число ГБ от 1 до 100000. */
function validGb(v) {
  if (!Number.isInteger(v) || v < 1 || v > 100000) throw new Error('Неверный размер пакета');
  return v;
}

/** Устройство из ответа сервера для показа (без лишних полей). */
function deviceView(d) {
  const o = d && typeof d === 'object' ? d : {};
  const id = Number.isInteger(o.id) ? o.id : Number.isFinite(Number(o.id)) && String(o.id).trim() !== '' ? Math.trunc(Number(o.id)) : null;
  return {
    id, hwid: str(o.hwid, 128),
    name: str(o.name) || str(o.model) || 'Устройство',
    os: str(o.os), ip: str(o.ip, 64), lastSeen: str(o.last_seen, 40)
  };
}

function blockView(b) {
  const o = b && typeof b === 'object' ? b : {};
  return { hwid: str(o.hwid, 128), name: str(o.name) || 'Устройство', blockedAt: str(o.blocked_at, 40) };
}

/**
 * Можно ли сейчас обновить ссылку. Если рано — возвращает строку со временем, когда станет можно (как в BuyVpn.kt), иначе ''.
 * now — Date (для проверки в тестах).
 */
function rotateWait(availableAt, now = new Date()) {
  const a = typeof availableAt === 'string' ? availableAt : '';
  if (a.length < 19 || a === 'null') return '';
  const cur = now.toISOString().slice(0, 19);
  return a.slice(0, 19) > cur ? a : '';
}

module.exports = {
  upgradeCandidates, upgradeView, packsView, balanceOf, topupMinor, validGb, deviceView, blockView, rotateWait,
  ID_RE, PROVIDERS, providerName, planName, catalog, quoteTotals, renewTotals, statusKind, payState, validDays, safeUrl };
