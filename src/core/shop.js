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

module.exports = { ID_RE, PROVIDERS, providerName, planName, catalog, quoteTotals, renewTotals, statusKind, payState, validDays, safeUrl };
