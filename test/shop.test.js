'use strict';
// Покупка и продление: каталог тарифов, статус платежа, запросы к кабинету.
const assert = require('assert');
const shop = require('../src/core/shop');
const { VpnApi, AuthException } = require('../src/core/api');

(async () => {
  // название тарифа
  assert.strictEqual(shop.planName('  пиздатый '), 'Лучший');
  assert.strictEqual(shop.planName('Пиздатый'), 'Лучший');
  assert.strictEqual(shop.planName('базовый'), 'Базовый');
  assert.strictEqual(shop.planName(null), '');
  assert.strictEqual(shop.providerName('platega'), 'СБП');
  assert.strictEqual(shop.providerName('newpay'), 'newpay');

  // каталог: без бессрочных и без тарифов без нормального uuid, по сроку, потом по цене
  const cat = shop.catalog([
    { uuid: 'b', name: 'про', days: 90, devices: 5, total_price_display: 90000 },
    { uuid: 'a2', name: 'базовый', days: 30, devices: 3, total_price_display: 25000, is_popular: true },
    { uuid: 'a1', name: 'базовый', days: 30, devices: 1, total_price_display: 11800 },
    { uuid: 'life', name: 'навсегда', days: 0, is_lifetime: true, total_price_display: 1 },
    { uuid: 'bad uuid!', name: 'x', days: 30 },
    null
  ], { providers: ['platega', 'cryptobot', 'platega', 'bad id!', 7] });
  assert.deepStrictEqual(cat.plans.map(p => p.uuid), ['a1', 'a2', 'b']);
  assert.strictEqual(cat.plans[1].popular, true);
  assert.strictEqual(cat.plans[0].name, 'Базовый');
  assert.deepStrictEqual(cat.methods, [{ id: 'platega', name: 'СБП' }, { id: 'cryptobot', name: 'CryptoBot (через Telegram)' }]);
  assert.deepStrictEqual(shop.catalog('junk', null), { plans: [], methods: [] });

  // суммы
  assert.deepStrictEqual(shop.quoteTotals({ total_display_minor: 11800, provider_totals: { platega: 12400, x: -1, y: 'a' } }), { base: 11800, byProvider: { platega: 12400 } });
  assert.deepStrictEqual(shop.quoteTotals(null), { base: -1, byProvider: {} });
  assert.strictEqual(shop.renewTotals({ new_end_date: '2027-01-05T10:00:00Z', provider_totals: {} }).newEnd, '2027-01-05T10:00:00Z');

  // состояние платежа
  assert.strictEqual(shop.payState({ status: 'paid', fulfillment: 'done' }), 'done');
  assert.strictEqual(shop.payState({ status: 'completed' }), 'done');
  assert.strictEqual(shop.payState({ status: 'paid' }), 'wait');         // оплачено, но ключ ещё не выдан
  assert.strictEqual(shop.payState({ status: 'expired' }), 'failed');
  assert.strictEqual(shop.payState({ status: 'canceled' }), 'failed');
  assert.strictEqual(shop.payState({ status: 'pending' }), 'wait');
  assert.strictEqual(shop.payState(null), 'wait');

  // срок продления и ссылка оплаты
  assert.strictEqual(shop.validDays(null), null);
  assert.strictEqual(shop.validDays(7), 7);
  assert.throws(() => shop.validDays(2));
  assert.throws(() => shop.validDays(366));
  assert.throws(() => shop.validDays('30'));
  assert.strictEqual(shop.safeUrl('https://pay.example/x?y=1'), 'https://pay.example/x?y=1');
  assert.strictEqual(shop.safeUrl('http://pay.example'), '');
  assert.strictEqual(shop.safeUrl('javascript:alert(1)'), '');
  assert.strictEqual(shop.safeUrl('file:///c:/windows'), '');
  assert.strictEqual(shop.safeUrl(''), '');

  // id подписки
  assert.strictEqual(VpnApi.subId({ id: 12 }), '12');
  assert.strictEqual(VpnApi.subId({ id: null, uuid: 'u-1' }), 'u-1');
  assert.strictEqual(VpnApi.subId({ id: 'null', subscription_id: 's' }), 's');
  assert.strictEqual(VpnApi.subId({}), '');

  // запросы: адреса как в Android (VpnApi.kt)
  const mk = () => {
    const api = new VpnApi({ get() {}, set() {}, refresh: '' }, () => {});
    api.calls = [];
    return api;
  };
  let api = mk();
  api.authed = async (m, p, b) => { api.calls.push([m, p, b]); return '{}'; };
  await api.plans(); await api.providers(); await api.quote('u1'); await api.paymentStatus('p1');
  await api.renewQuote('s1', null); await api.renewQuote('s1', 30); await api.renew('s1', 'platega', null); await api.renew('s1', 'platega', 90);
  assert.deepStrictEqual(api.calls.map(c => c[0] + ' ' + c[1]), [
    'GET /api/client/plans', 'GET /api/client/payments/providers', 'GET /api/client/payments/quote?plan_uuid=u1',
    'GET /api/client/payments/p1/status', 'GET /api/client/subscriptions/s1/renew-quote', 'GET /api/client/subscriptions/s1/renew-quote?days=30',
    'POST /api/client/subscriptions/s1/renew', 'POST /api/client/subscriptions/s1/renew']);
  assert.deepStrictEqual(JSON.parse(api.calls[6][2]), { provider: 'platega' });
  assert.deepStrictEqual(JSON.parse(api.calls[7][2]), { provider: 'platega', days: 90 });

  // платёж: при обрыве связи повторяем с тем же ключом, ответ сервера не повторяем
  api = mk();
  api.authed = async (m, p, b) => {
    api.calls.push([m, p, b]);
    if (api.calls.length === 1) throw Object.assign(new Error('reset'), { code: 'ECONNRESET' });
    return '{"payment_id":"pay1","invoice_url":"https://pay.example/1"}';
  };
  const r = await api.intent('plan-1', 'platega');
  assert.strictEqual(r.payment_id, 'pay1');
  assert.strictEqual(api.calls.length, 2);
  const b1 = JSON.parse(api.calls[0][2]), b2 = JSON.parse(api.calls[1][2]);
  assert.strictEqual(api.calls[0][1], '/api/client/payments/intent');
  assert.deepStrictEqual([b1.plan_uuid, b1.provider], ['plan-1', 'platega']);
  assert.strictEqual(b1.idempotency_key, b2.idempotency_key);
  assert(/^[0-9a-f]{24}$/.test(b1.idempotency_key));

  api = mk();
  api.authed = async () => { api.calls.push(1); throw new Error('HTTP 400: bad'); };
  await assert.rejects(() => api.intent('p', 'x'), /HTTP 400/);
  assert.strictEqual(api.calls.length, 1, 'ошибку сервера не повторяем');

  api = mk();
  api.authed = async () => { api.calls.push(1); throw new AuthException('Сессия истекла'); };
  await assert.rejects(() => api.intent('p', 'x'), AuthException);
  assert.strictEqual(api.calls.length, 1);

  api = mk();
  api.authed = async () => { api.calls.push(1); throw Object.assign(new Error('t'), { code: 'ETIMEDOUT' }); };
  await assert.rejects(() => api.intent('p', 'x'), /t/);
  assert.strictEqual(api.calls.length, 2, 'два захода, не больше');

  // ---------- заморозка, устройства, ссылка, трафик, баланс, смена тарифа ----------
  // «Больше устройств»: тот же срок, устройств больше, не текущий, не бессрочный; по числу устройств
  const plans = [
    { uuid: 'p1', name: 'базовый', days: 30, devices: 1 },
    { uuid: 'p3', name: 'про', days: 30, devices: 3 },
    { uuid: 'p5', name: 'макс', days: 30, devices: 5 },
    { uuid: 'q5', name: 'другой срок', days: 90, devices: 5 },
    { uuid: 'life', name: 'навсегда', days: 30, devices: 9, is_lifetime: true },
    { uuid: 'bad id!', name: 'x', days: 30, devices: 7 }, null
  ];
  assert.deepStrictEqual(shop.upgradeCandidates(plans, { days: 30, devices: 1, plan_uuid: 'p1' }).map(p => p.uuid), ['p3', 'p5']);
  assert.deepStrictEqual(shop.upgradeCandidates(plans, { days: 30, devices: 3, plan_uuid: 'p3' }).map(p => p.uuid), ['p5']);
  assert.deepStrictEqual(shop.upgradeCandidates(plans, { days: 30, devices: 5, plan_uuid: 'p5' }), []);
  assert.deepStrictEqual(shop.upgradeCandidates('junk', null), []);
  assert.deepStrictEqual(shop.upgradeView({ uuid: 'p3', name: 'Про', devices: 3 }, { charged_display_minor: 5000, enough_balance: false }), { uuid: 'p3', name: 'Про', devices: 3, charge: 5000, enough: false });
  assert.strictEqual(shop.upgradeView({ uuid: 'p3', name: 'Про', devices: 3 }, {}).enough, true);

  // пакеты трафика и баланс
  assert.deepStrictEqual(shop.packsView([{ gb: 10, total_display: 9900 }, { gb: 0, total_display: 1 }, { gb: 'x' }, null, { gb: 50, total_display: 39900 }]), [{ gb: 10, price: 9900 }, { gb: 50, price: 39900 }]);
  assert.deepStrictEqual(shop.packsView(null), []);
  assert.strictEqual(shop.balanceOf({ balance_display_minor: 12345 }), 12345);
  assert.strictEqual(shop.balanceOf({}), -1);
  assert.strictEqual(shop.balanceOf(null), -1);
  assert.strictEqual(shop.topupMinor(100), 10000);
  for (const bad of [0, -5, 1.5, 100001, '10', null]) assert.throws(() => shop.topupMinor(bad));
  assert.strictEqual(shop.validGb(10), 10);
  for (const bad of [0, 2.5, '5', null]) assert.throws(() => shop.validGb(bad));

  // устройства
  assert.deepStrictEqual(shop.deviceView({ id: 7, hwid: 'abc', name: '', model: 'Windows PC', os: 'Windows', ip: '1.2.3.4', last_seen: '2026-11-22T14:08:52Z' }),
    { id: 7, hwid: 'abc', name: 'Windows PC', os: 'Windows', ip: '1.2.3.4', lastSeen: '2026-11-22T14:08:52Z' });
  assert.strictEqual(shop.deviceView({ id: '12' }).id, 12);
  assert.strictEqual(shop.deviceView({}).id, null);
  assert.strictEqual(shop.deviceView({}).name, 'Устройство');
  assert.deepStrictEqual(shop.blockView({ hwid: 'h', blocked_at: '2026-11-01T10:00:00Z' }), { hwid: 'h', name: 'Устройство', blockedAt: '2026-11-01T10:00:00Z' });

  // новая ссылка: пока рано, возвращается время, когда можно
  const now = new Date('2026-12-05T12:00:00Z');
  assert.strictEqual(shop.rotateWait('2026-12-06T08:30:00Z', now), '2026-12-06T08:30:00Z');
  assert.strictEqual(shop.rotateWait('2026-12-05T11:59:59Z', now), '');
  assert.strictEqual(shop.rotateWait('', now), '');
  assert.strictEqual(shop.rotateWait(null, now), '');
  assert.strictEqual(shop.rotateWait('null', now), '');

  // запросы кабинета: адреса и тела (заглушка вместо сети)
  {
    const calls = [];
    const api = new VpnApi({ get: () => '', set() {}, refresh: '' }, () => {});
    api.authed = async (m, p, b) => { calls.push([m, p, b || null]); return p.endsWith('/traffic/packs') ? '{"packs":[{"gb":10}]}' : '{"ok":1}'; };
    await api.freeze('s1'); await api.unfreeze('s1'); await api.rotateLink('s1');
    await api.disconnectDevice('s1', 7); await api.unblockDevice('s1', 'hw');
    assert.deepStrictEqual(await api.trafficPacks('s1'), [{ gb: 10 }]);
    await api.trafficIntent('s1', 10, 'platega'); await api.topup(10000, 'platega');
    await api.upgradeQuote('s1', 'p3'); await api.upgrade('s1', 'p3'); await api.profile(); await api.devices('s1'); await api.deviceBlocks('s1');
    assert.deepStrictEqual(calls, [
      ['POST', '/api/client/subscriptions/s1/freeze', '{}'],
      ['POST', '/api/client/subscriptions/s1/unfreeze', '{}'],
      ['POST', '/api/client/subscriptions/s1/rotate-link', '{}'],
      ['DELETE', '/api/client/subscriptions/s1/devices/7', null],
      ['POST', '/api/client/subscriptions/s1/device-blocks/unblock', '{"hwid":"hw"}'],
      ['GET', '/api/client/subscriptions/s1/traffic/packs', null],
      ['POST', '/api/client/subscriptions/s1/traffic-intent', '{"gb_amount":10,"provider":"platega"}'],
      ['POST', '/api/client/payments/topup', '{"amount_display_minor":10000,"provider":"platega"}'],
      ['POST', '/api/client/subscriptions/s1/upgrade/quote', '{"new_plan_uuid":"p3"}'],
      ['POST', '/api/client/subscriptions/s1/upgrade', '{"new_plan_uuid":"p3"}'],
      ['GET', '/api/client/me/profile', null],
      ['GET', '/api/client/subscriptions/s1/devices', null],
      ['GET', '/api/client/subscriptions/s1/device-blocks', null]
    ]);
  }

  // данные чужой подписки из заголовков ответа (subscription-userinfo, profile-title)
  {
    const sub = require('../src/core/sub');
    const now = Date.parse('2026-12-06T00:00:00Z');
    const m = sub.parseMeta({ 'subscription-userinfo': 'upload=100; download=900; total=10000; expire=1798675200', 'profile-title': 'base64:VGVzdCDQn9GA0L7QstCw0LnQtNC10YA=' }, now);
    assert.deepStrictEqual([m.name, m.used, m.limit, m.daysLeft, m.endDate.slice(0, 10)], ['Test Провайдер', 1000, 10000, 25, '2026-12-31']);
    const u = sub.parseMeta({ 'subscription-userinfo': 'upload=0; download=5; total=0; expire=0' }, now);
    assert.deepStrictEqual([u.used, u.limit, u.expire, u.daysLeft], [5, null, null, null]);   // total=0 и expire=0: без лимита и срока
    assert.strictEqual(sub.parseMeta({}, now), null);
    assert.strictEqual(sub.parseMeta({ 'subscription-userinfo': 'мусор' }, now), null);
    assert.strictEqual(sub.parseMeta({ 'subscription-userinfo': 'expire=1', 'profile-title': 'x' }, now).daysLeft, 0);
  }

  console.log('shop.test: ok');
})().catch(e => { console.error(e); process.exit(1); });
