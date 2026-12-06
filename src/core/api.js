'use strict';
// Личный кабинет VPN (pvpn.vitrinka.net): вход, подписки, скачивание подписки.
// Порт VpnApi.kt и VpnSub.download. Короткий токен живёт только в памяти, долгий ключ входа лежит в Store.

const https = require('https');
const http = require('http');
const crypto = require('crypto');
const os = require('os');
const sub = require('./sub');

const BASE = 'https://pvpn.vitrinka.net';
const AUTH = '/api/client/web';
// Панель выбирает формат ответа по User-Agent; браузерный даёт веб-страницу, поэтому у нас свой.
const SUB_UA = 'PharmShopVPN/1.0 (Windows; Xray-core)';
const API_UA = 'PharmShopApp/1.0';

class AuthException extends Error {}
/** Сбой сети (таймаут, обрыв, нет связи): у таких ошибок Node есть строковый code вроде ECONNRESET. Ответы сервера его не имеют. */
const isNetError = e => !!e && typeof e.code === 'string' && /^E[A-Z0-9]+$/.test(e.code);
class ApiFail extends Error { constructor(msg, captcha) { super(msg); this.captcha = !!captcha; } }

function request({ method = 'GET', url, headers = {}, body = null, timeout = 20000 }) {
  return new Promise((resolve, reject) => {
    const u = new URL(url);
    const lib = u.protocol === 'http:' ? http : https;
    const req = lib.request(u, { method, headers, timeout }, res => {
      const chunks = [];
      res.on('data', c => chunks.push(c));
      res.on('end', () => resolve({
        code: res.statusCode || 0,
        text: Buffer.concat(chunks).toString('utf8'),
        cookies: res.headers['set-cookie'] || [],
        headers: res.headers
      }));
      res.on('error', reject);
    });
    req.on('timeout', () => req.destroy(Object.assign(new Error('Превышено время ожидания ответа'), { code: 'ETIMEDOUT' })));
    req.on('error', reject);
    if (body != null) req.write(body);
    req.end();
  });
}

class VpnApi {
  constructor(store, log) {
    this.store = store;
    this.log = log || (() => {});
    this.token = '';
    this.tokenExp = 0;
  }

  async raw(method, path, body, bearer, cookie, referer) {
    const headers = {
      Accept: 'application/json', 'User-Agent': API_UA,
      Origin: BASE, Referer: referer || `${BASE}/app/plans`
    };
    if (bearer) headers.Authorization = `Bearer ${bearer}`;
    if (cookie) headers.Cookie = `client_refresh=${cookie}`;
    let buf = null;
    if (body != null) {
      buf = Buffer.from(body, 'utf8');
      headers['Content-Type'] = 'application/json';
      headers['Content-Length'] = buf.length;
    }
    return request({ method, url: BASE + path, headers, body: buf });
  }

  static errOf(r) {
    const t = r.text.trim();
    if (t.startsWith('{')) {
      try {
        const j = JSON.parse(t);
        for (const k of ['detail', 'error', 'message']) {
          if (j[k] != null) return `HTTP ${r.code}: ${String(typeof j[k] === 'string' ? j[k] : JSON.stringify(j[k])).slice(0, 200)}`;
        }
      } catch (e) { /* не JSON */ }
    }
    return `HTTP ${r.code}`;
  }

  static failOf(r, path) {
    if (r.code === 429) return new ApiFail('Слишком много попыток. Подождите немного.', false);
    let code = '', reason = '', msg = '';
    try {
      const j = JSON.parse(r.text.trim());
      code = j.code || '';
      reason = (j.context && j.context.reason) || '';
      for (const k of ['message', 'detail', 'error']) if (typeof j[k] === 'string' && j[k]) { msg = j[k]; break; }
    } catch (e) { /* не JSON */ }
    if (code === 'app.captcha') {
      const t = reason === 'captcha_replay' ? 'Проверка устарела. Попробуйте ещё раз.'
        : reason === 'captcha_missing' ? 'Проверка ещё не завершилась. Подождите секунду и повторите.'
          : 'Проверка не пройдена. Попробуйте ещё раз.';
      return new ApiFail(t, true);
    }
    if (r.code === 404 || r.code === 405) return new ApiFail(`Сервер не знает адрес ${path} (HTTP ${r.code})`, false);
    return new ApiFail(msg ? `${msg.slice(0, 200)} (HTTP ${r.code})` : `Ошибка сервера (HTTP ${r.code})`, false);
  }

  // ---------- сессия ----------

  loggedIn() {
    return !!this.store.refresh || (!!this.token && Date.now() < this.tokenExp);
  }

  logout() {
    this.token = ''; this.tokenExp = 0;
    this.store.refresh = '';
    this.store.set({ subUrl: '', subRaw: '', subAt: 0, server: '', vpnPay: '' });
  }

  saveSession(j, cookies) {
    const s = j.session || j;
    if (!s.access_token) throw new Error('Сервер не вернул токен');
    this.token = s.access_token;
    this.tokenExp = Date.now() + (Number(s.expires_in) || 3600) * 1000;
    for (const ck of cookies) {
      if (ck.startsWith('client_refresh=')) {
        const v = ck.slice('client_refresh='.length).split(';')[0].trim();
        if (v) this.store.refresh = v;
      }
    }
  }

  /** Продлевает токен по ключу входа. Метод запроса у сайта не известен — пробуем по очереди, как в Android-версии. */
  async refreshToken() {
    const rc = this.store.refresh;
    if (!rc) throw new AuthException('Нужно войти заново');
    let last = 0, denied = 0, other = 0;
    for (const [m, b] of [['POST', null], ['POST', '{}'], ['GET', null]]) {
      const r = await this.raw(m, `${AUTH}/auth/refresh`, b, null, rc);
      if (r.code >= 200 && r.code < 300) { this.saveSession(JSON.parse(r.text), r.cookies); return; }
      last = r.code;
      const panelDenied = r.code === 401 || (r.code === 403 && r.text.trimStart().startsWith('{'));
      if (panelDenied) denied++;
      else if (r.code !== 404 && r.code !== 405) other++;
    }
    if (denied > 0 && other === 0) { this.logout(); throw new AuthException('Сессия истекла, войдите заново'); }
    throw new Error(last === 403 ? 'Доступ к серверу VPN временно закрыт (код 403). Попробуйте позже' : `Не удалось продлить сессию (код ${last})`);
  }

  async ensureToken() {
    if (this.token && Date.now() < this.tokenExp - 60000) return this.token;
    if (!this._refreshing) this._refreshing = this.refreshToken().finally(() => { this._refreshing = null; });
    await this._refreshing;
    return this.token;
  }

  async authed(method, path, body) {
    let r = await this.raw(method, path, body, await this.ensureToken(), null);
    if (r.code === 401) {
      this.tokenExp = 0;
      r = await this.raw(method, path, body, await this.ensureToken(), null);
      if (r.code === 401) { this.logout(); throw new AuthException('Сессия истекла, войдите заново'); }
    }
    if (r.code < 200 || r.code >= 300) throw new Error(VpnApi.errOf(r));
    return r.text;
  }

  // ---------- вход через Telegram ----------

  /** { poll_id, bot_url, number, expires_in } */
  async startTelegramLogin() {
    const r = await this.raw('POST', `${AUTH}/telegram-login`, JSON.stringify({ slug: null }), null, null);
    if (r.code < 200 || r.code >= 300) throw new Error(VpnApi.errOf(r));
    return JSON.parse(r.text);
  }

  /** "pending" | "confirmed" | другое состояние (например, истёк срок). */
  async pollTelegramLogin(pollId) {
    if (!/^[A-Za-z0-9_-]{1,128}$/.test(String(pollId))) throw new Error('Неверный идентификатор входа');
    const r = await this.raw('GET', `${AUTH}/telegram-login/${pollId}`, null, null, null);
    if (r.code < 200 || r.code >= 300) throw new Error(VpnApi.errOf(r));
    const j = JSON.parse(r.text);
    if (j.state === 'confirmed') this.saveSession(j, r.cookies);
    return j.state || '';
  }

  // ---------- вход по почте ----------

  async authPost(path, bodyObj, referer, withCaptcha) {
    if (withCaptcha) {
      const cap = await this.solveCaptcha(referer);
      if (cap) bodyObj.captcha = cap;
    }
    const r = await this.raw('POST', path, JSON.stringify(bodyObj), null, null, referer);
    if (r.code < 200 || r.code >= 300) { this.log('vpn', `${path} → HTTP ${r.code}`); throw VpnApi.failOf(r, path); }
    return r;
  }

  async loginEmail(email, password) {
    const ref = `${BASE}/login`;
    let r;
    try {
      r = await this.authPost(`${AUTH}/auth/login`, { email, password }, ref, false);
    } catch (e) {
      if (!(e instanceof ApiFail) || !e.captcha) throw e;
      r = await this.authPost(`${AUTH}/auth/login`, { email, password }, ref, true);
    }
    this.saveSession(JSON.parse(r.text), r.cookies);
  }

  // Адреса регистрации и сброса пароля выведены по адресам входа (как в VpnApi.kt). Если сервер ответит 404/405, ошибка покажет путь.
  async registerRequest(email, password) {
    await this.authPost(`${AUTH}/auth/register/request`, { email, password, slug: null }, `${BASE}/register`, true);
  }

  async registerConfirm(email, code, password) {
    const r = await this.authPost(`${AUTH}/auth/register/confirm`, { email, code, password, slug: null }, `${BASE}/register`, false);
    this.saveSession(JSON.parse(r.text), r.cookies);
  }

  async resetRequest(email) {
    await this.authPost(`${AUTH}/auth/password/reset/request`, { email }, `${BASE}/reset`, true);
  }

  /** true — сайт сразу вошёл в аккаунт (токен сохранён), false — нужно войти с новым паролем. */
  async resetConfirm(email, code, newPassword) {
    const r = await this.authPost(`${AUTH}/auth/password/reset/confirm`, { email, code, new_password: newPassword }, `${BASE}/reset`, false);
    let j;
    try { j = JSON.parse(r.text); } catch (e) { return false; }
    const s = j && (j.session || j);
    if (!s || !s.access_token) return false;
    this.saveSession(j, r.cookies);
    return true;
  }

  /** Капча сайта (ALTCHA, подбор по PBKDF2). Пустая строка — капча выключена. Каждая капча одноразовая. */
  async solveCaptcha(referer) {
    const r = await this.raw('GET', '/api/captcha/challenge', null, null, null, referer);
    if (r.code < 200 || r.code >= 300) throw VpnApi.failOf(r, '/api/captcha/challenge');
    return solveChallengeText(r.text);
  }

  // ---------- подписки ----------

  async subscriptions() {
    const subs = JSON.parse(await this.authed('GET', '/api/client/me/subscriptions'));
    if (!Array.isArray(subs)) return [];
    this.syncUrl(subs);
    return subs;
  }

  // ---------- тарифы, оплата, продление (порт VpnApi.kt) ----------

  /** id подписки в адресах API. Поле в ответе называется по-разному — берём первое найденное. */
  static subId(s) {
    for (const k of ['id', 'uuid', 'subscription_id', 'subscription_uuid']) {
      const v = s && s[k];
      if (v != null && String(v) !== '' && String(v) !== 'null') return String(v);
    }
    return '';
  }

  async plans() { return JSON.parse(await this.authed('GET', '/api/client/plans')); }

  /** { providers: [id…], provider_fee_percent: { id: % } } */
  async providers() { return JSON.parse(await this.authed('GET', '/api/client/payments/providers')); }

  /** Цена тарифа; provider_totals — итог по каждому способу оплаты (с комиссией), в копейках. */
  async quote(planUuid) {
    return JSON.parse(await this.authed('GET', `/api/client/payments/quote?plan_uuid=${encodeURIComponent(planUuid)}`));
  }

  /** Создаёт платёж. В ответе: payment_id и invoice_url (страница оплаты). Один ключ на оба захода: при повторе сервер не создаст дубль. */
  async intent(planUuid, provider) {
    const body = JSON.stringify({ plan_uuid: planUuid, provider, idempotency_key: crypto.randomBytes(12).toString('hex') });
    let last = null;
    for (let i = 0; i < 2; i++) {
      try {
        return JSON.parse(await this.authed('POST', '/api/client/payments/intent', body));
      } catch (e) {
        if (!isNetError(e)) throw e;   // ответ сервера повторять незачем; повторяем только таймаут и обрыв связи
        last = e;
      }
    }
    throw last || new Error('Не удалось создать платёж');
  }

  /** { status: "paid", fulfillment: "done", subscription_id … } */
  async paymentStatus(id) {
    return JSON.parse(await this.authed('GET', `/api/client/payments/${encodeURIComponent(id)}/status`));
  }

  /** Цена продления: provider_totals по способам оплаты (копейки), new_end_date. days = null — «1 месяц». */
  async renewQuote(subId, days) {
    const q = days != null ? `?days=${encodeURIComponent(days)}` : '';
    return JSON.parse(await this.authed('GET', `/api/client/subscriptions/${encodeURIComponent(subId)}/renew-quote${q}`));
  }

  /** Платёж на продление. В ответе: payment_id, invoice_url. Без days сайт продлевает на «1 месяц». */
  async renew(subId, provider, days) {
    const b = { provider };
    if (days != null) b.days = days;
    return JSON.parse(await this.authed('POST', `/api/client/subscriptions/${encodeURIComponent(subId)}/renew`, JSON.stringify(b)));
  }

  // ---------- устройства, заморозка, ссылка, трафик, баланс, смена тарифа (порт VpnApi.kt) ----------

  /** Устройства: id, hwid, name, os, model, os_version, ip, first_seen, last_seen. */
  async devices(subId) { return JSON.parse(await this.authed('GET', `/api/client/subscriptions/${encodeURIComponent(subId)}/devices`)); }

  /** Отключённые устройства: hwid, name, blocked_at. */
  async deviceBlocks(subId) { return JSON.parse(await this.authed('GET', `/api/client/subscriptions/${encodeURIComponent(subId)}/device-blocks`)); }

  /** Отключает устройство (оно попадает в список отключённых). deviceId — числовой id из devices(). */
  async disconnectDevice(subId, deviceId) {
    await this.authed('DELETE', `/api/client/subscriptions/${encodeURIComponent(subId)}/devices/${encodeURIComponent(deviceId)}`);
  }

  async unblockDevice(subId, hwid) {
    await this.authed('POST', `/api/client/subscriptions/${encodeURIComponent(subId)}/device-blocks/unblock`, JSON.stringify({ hwid }));
  }

  /** Новая ссылка подписки; старая перестаёт работать. В ответе: id, subscription_url, rotated_at. */
  async rotateLink(subId) {
    return JSON.parse(await this.authed('POST', `/api/client/subscriptions/${encodeURIComponent(subId)}/rotate-link`, '{}'));
  }

  /** Замораживает подписку. В ответе: id, is_active, is_frozen, auto_renew_enabled, auto_renew_days. */
  async freeze(subId) { return JSON.parse(await this.authed('POST', `/api/client/subscriptions/${encodeURIComponent(subId)}/freeze`, '{}')); }

  async unfreeze(subId) { return JSON.parse(await this.authed('POST', `/api/client/subscriptions/${encodeURIComponent(subId)}/unfreeze`, '{}')); }

  /** Пакеты докупки трафика: gb, total_display (копейки, с комиссией), currency. */
  async trafficPacks(subId) {
    const j = JSON.parse(await this.authed('GET', `/api/client/subscriptions/${encodeURIComponent(subId)}/traffic/packs`));
    return j && Array.isArray(j.packs) ? j.packs : [];
  }

  /** Платёж за пакет трафика. В ответе: payment_id, invoice_url. */
  async trafficIntent(subId, gb, provider) {
    return JSON.parse(await this.authed('POST', `/api/client/subscriptions/${encodeURIComponent(subId)}/traffic-intent`, JSON.stringify({ gb_amount: gb, provider })));
  }

  /** Пополнение баланса аккаунта; сумма в копейках. В ответе: payment_id, invoice_url. */
  async topup(amountMinor, provider) {
    return JSON.parse(await this.authed('POST', '/api/client/payments/topup', JSON.stringify({ amount_display_minor: amountMinor, provider })));
  }

  /** Профиль: balance_display_minor — баланс в копейках. */
  async profile() { return JSON.parse(await this.authed('GET', '/api/client/me/profile')); }

  /** Расчёт смены тарифа: charged_display_minor (доплата, копейки), enough_balance, remaining_days, devices, plan_name. */
  async upgradeQuote(subId, newPlanUuid) {
    return JSON.parse(await this.authed('POST', `/api/client/subscriptions/${encodeURIComponent(subId)}/upgrade/quote`, JSON.stringify({ new_plan_uuid: newPlanUuid })));
  }

  /** Меняет тариф: доплата сразу списывается с баланса. В ответе: plan_uuid, devices, end_date, charged_display_minor. */
  async upgrade(subId, newPlanUuid) {
    return JSON.parse(await this.authed('POST', `/api/client/subscriptions/${encodeURIComponent(subId)}/upgrade`, JSON.stringify({ new_plan_uuid: newPlanUuid })));
  }

  /** Если сохранённая ссылка подписки больше не числится в кабинете (перевыпуск), берём ссылку действующей подписки. */
  syncUrl(subs) {
    const cur = this.store.get('subUrl');
    if (!cur) return;
    let fresh = null;
    for (const s of subs) {
      const u = s && s.subscription_url;
      if (!u) continue;
      if (u === cur) return;
      if (!fresh && s.is_active && !s.is_frozen) fresh = u;
    }
    if (fresh) this.store.set({ subUrl: fresh, subRaw: '', subAt: 0 });
  }

  /** Скачивает подписку (до 5 редиректов). HWID уходит только на исходный хост. */
  async downloadSub(url) { return (await this.downloadSubFull(url)).text; }

  /** То же, но с заголовками ответа (срок и трафик чужих подписок приходят в них). */
  async downloadSubFull(url) {
    let u;
    try { u = new URL(url); } catch (e) { throw new sub.SubException('Некорректная ссылка подписки'); }
    if (u.protocol !== 'https:' && u.protocol !== 'http:') throw new sub.SubException('Ссылка подписки должна начинаться с https://');
    const origin = u.host;
    for (let i = 0; i <= 5; i++) {
      const headers = { 'User-Agent': SUB_UA, Accept: '*/*' };
      if (u.host === origin) {
        headers['x-hwid'] = this.store.get('hwid');
        headers['x-device-os'] = 'Windows';
        headers['x-ver-os'] = String(os.release()).replace(/[^\x20-\x7e]/g, '').slice(0, 64);
        headers['x-device-model'] = 'Windows PC';
      }
      const r = await request({ url: u.toString(), headers, timeout: 20000 });
      if ([301, 302, 303, 307, 308].includes(r.code) && r.headers.location) { u = new URL(r.headers.location, u); continue; }
      if (r.code === 401 || r.code === 403) throw new sub.DeviceRejected(r.code);
      if (r.code < 200 || r.code >= 300) {
        throw new sub.SubException(r.code === 404 ? 'Подписка не найдена. Возможно, ссылка была перевыпущена'
          : r.code === 429 ? 'Слишком много запросов, попробуйте через минуту'
            : `Ошибка сервера подписки (HTTP ${r.code})`);
      }
      return { text: r.text, headers: r.headers };
    }
    throw new sub.SubException('Слишком много перенаправлений');
  }

  /** Свежий список серверов; без сети — последняя сохранённая копия. */
  async loadServers(url) {
    try {
      const { text: raw, headers } = await this.downloadSubFull(url);
      const list = sub.parse(raw);
      this.store.set({ subRaw: raw, subAt: Date.now() });
      return { list, fromCache: false, meta: sub.parseMeta(headers) };
    } catch (e) {
      const net = e && (e.code === 'ENOTFOUND' || e.code === 'ECONNREFUSED' || e.code === 'ECONNRESET' || e.code === 'ETIMEDOUT' || /время ожидания/.test(e.message));
      const cached = this.store.get('subRaw');
      if (net && cached) return { list: sub.parse(cached), fromCache: true, meta: null };
      throw e;
    }
  }
}

// ---------- капча ----------

/** Вырезает объект по ключу «как есть», чтобы не менять порядок полей: подпись капчи считается по ним. */
function rawObject(text, key) {
  const k = text.indexOf(`"${key}"`);
  if (k < 0) throw new Error(`Капча: в ответе нет поля ${key}`);
  const start = text.indexOf('{', k);
  if (start < 0) throw new Error('Капча: не удалось разобрать ответ');
  let depth = 0, inStr = false, esc = false;
  for (let i = start; i < text.length; i++) {
    const ch = text[i];
    if (inStr) { if (esc) esc = false; else if (ch === '\\') esc = true; else if (ch === '"') inStr = false; }
    else if (ch === '"') inStr = true;
    else if (ch === '{') depth++;
    else if (ch === '}') { depth--; if (depth === 0) return text.slice(start, i + 1); }
  }
  throw new Error('Капча: не удалось разобрать ответ');
}

function pbkdf2(pwd, salt, iters, len, digest) {
  return new Promise((res, rej) => crypto.pbkdf2(pwd, salt, iters, len, digest, (e, k) => (e ? rej(e) : res(k))));
}

/** Решает ALTCHA-задачу из текста ответа /api/captcha/challenge. Возвращает base64-строку для поля "captcha" ('' — капча выключена). */
async function solveChallengeText(text, maxMs = 90000) {
  const j = JSON.parse(text);
  if (Object.prototype.hasOwnProperty.call(j, 'enabled') && j.enabled === false) return '';
  const p = j.parameters;
  if (!p) throw new Error('Капча: в ответе нет поля parameters');
  const sig = j.signature;
  const rawParams = rawObject(text, 'parameters');
  const algo = p.algorithm || 'PBKDF2/SHA-256';
  const digest = { 'PBKDF2/SHA-256': 'sha256', 'PBKDF2/SHA-384': 'sha384', 'PBKDF2/SHA-512': 'sha512' }[algo];
  if (!digest) throw new Error(`Капча: неизвестный алгоритм ${algo}`);
  const cost = p.cost, keyLen = p.keyLength || 32;
  const prefix = String(p.keyPrefix).toLowerCase();
  const nonce = Buffer.from(p.nonce, 'hex'), salt = Buffer.from(p.salt, 'hex');
  const t0 = Date.now();
  const batch = Math.max(4, Math.min(16, os.cpus().length * 2));
  let counter = 0;
  while (Date.now() - t0 < maxMs) {
    const jobs = [];
    for (let i = 0; i < batch; i++) {
      const c = counter + i;
      const pwd = Buffer.alloc(nonce.length + 4);
      nonce.copy(pwd);
      pwd.writeUInt32BE(c >>> 0, nonce.length);   // счётчик дописывается к nonce четырьмя байтами, старший первым
      jobs.push(pbkdf2(pwd, salt, cost, keyLen, digest).then(k => [c, k.toString('hex')]));
    }
    const res = await Promise.all(jobs);
    const hit = res.find(([, hex]) => hex.startsWith(prefix));
    if (hit) {
      const solution = `{"counter":${hit[0]},"derivedKey":"${hit[1]}","time":${Date.now() - t0}}`;
      const payload = `{"challenge":{"parameters":${rawParams},"signature":${JSON.stringify(sig)}},"solution":${solution}}`;
      return Buffer.from(payload, 'utf8').toString('base64');
    }
    counter += batch;
  }
  throw new Error('Не удалось пройти проверку за 90 секунд');
}

module.exports = { VpnApi, AuthException, ApiFail, solveChallengeText, rawObject, SUB_UA };
