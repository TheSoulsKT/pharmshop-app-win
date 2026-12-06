'use strict';
// Разбор подписки: Xray-JSON или список ссылок (vless/trojan/vmess/ss), как в VpnSub.kt.

class SubException extends Error {}
class DeviceRejected extends SubException {
  constructor(code) { super(`Сервер не пустил это устройство (HTTP ${code}). Проверьте лимит устройств`); this.code = code; }
}
class DeviceLimit extends SubException {
  constructor() { super('Превышен лимит устройств'); }
}

function isLimitStub(name) {
  const n = String(name).toLowerCase();
  return (n.includes('лимит') && n.includes('устройств')) ||
    (n.includes('превышен') && n.includes('устройств')) ||
    n.includes('device limit') || n.includes('devices limit') || n.includes('max devices') ||
    (n.includes('hwid') && (n.includes('limit') || n.includes('лимит')));
}

function dec(s) { try { return decodeURIComponent(s); } catch (e) { return s; } } // «+» остаётся плюсом

function b64(s) {
  let t = String(s).trim().replace(/-/g, '+').replace(/_/g, '/').replace(/[\r\n]/g, '');
  while (t.length % 4 !== 0) t += '=';
  return Buffer.from(t, 'base64');
}

function decodeIfBase64(t) {
  if (t.includes('://')) return t;
  const out = b64(t).toString('utf8');
  if (!out) throw new SubException('Неизвестный формат подписки');
  return out;
}

function params(q) {
  const m = {};
  for (const part of q.split('&')) {
    const i = part.indexOf('=');
    if (i < 0) continue;
    m[part.slice(0, i)] = dec(part.slice(i + 1));
  }
  return m;
}

function hostPort(hp) {
  let host;
  if (hp.startsWith('[')) host = hp.slice(1, hp.indexOf(']'));
  else host = hp.slice(0, hp.lastIndexOf(':'));
  const port = parseInt(hp.slice(hp.lastIndexOf(':') + 1).trim(), 10);
  if (!host || !(port > 0 && port < 65536)) throw new Error('bad host:port');
  return [host, port];
}

function split(l) {
  const body = l.slice(l.indexOf('://') + 3);
  const hashAt = body.indexOf('#');
  const name = hashAt >= 0 ? dec(body.slice(hashAt + 1)) : '';
  const main = hashAt >= 0 ? body.slice(0, hashAt) : body;
  const qAt = main.indexOf('?');
  const q = qAt >= 0 ? params(main.slice(qAt + 1)) : {};
  const auth = (qAt >= 0 ? main.slice(0, qAt) : main).replace(/\/+$/, '');
  const at = auth.lastIndexOf('@');
  const user = at >= 0 ? dec(auth.slice(0, at)) : '';
  const [host, port] = hostPort(at >= 0 ? auth.slice(at + 1) : auth);
  return { user, host, port, q, name: name || `${host}:${port}` };
}

function stream(q, defSec) {
  let net = q.type || 'tcp';
  if (net === 'splithttp') net = 'xhttp';
  const sec = q.security || defSec;
  const s = { network: net, security: sec };
  const sni = q.sni || '', host = q.host || '', path = q.path || '';
  if (sec === 'tls') {
    const t = {};
    if (sni) t.serverName = sni;
    if (q.fp) t.fingerprint = q.fp;
    if (q.alpn) t.alpn = q.alpn.split(',');
    if (q.allowInsecure === '1') t.allowInsecure = true;
    s.tlsSettings = t;
  } else if (sec === 'reality') {
    s.realitySettings = {
      serverName: sni, fingerprint: q.fp || 'chrome', publicKey: q.pbk || '',
      shortId: q.sid || '', spiderX: q.spx || ''
    };
  }
  switch (net) {
    case 'ws':
      s.wsSettings = { path: path || '/' };
      if (host) s.wsSettings.headers = { Host: host };
      break;
    case 'grpc':
      s.grpcSettings = { serviceName: q.serviceName || path, multiMode: q.mode === 'multi' };
      break;
    case 'httpupgrade':
      s.httpupgradeSettings = { path: path || '/', host };
      break;
    case 'xhttp': {
      const x = { path: path || '/', host, mode: q.mode || 'auto' };
      if (q.extra && q.extra.startsWith('{')) { try { x.extra = JSON.parse(q.extra); } catch (e) { /* игнорируем */ } }
      s.xhttpSettings = x;
      break;
    }
    case 'tcp':
      if (q.headerType === 'http') {
        s.tcpSettings = { header: { type: 'http',
          request: { path: [path || '/'], headers: { Host: [host] } } } };
      }
      break;
    default: break;
  }
  return s;
}

function vless(l) {
  const p = split(l);
  const user = { id: p.user, encryption: p.q.encryption || 'none' };
  if (p.q.flow) user.flow = p.q.flow;
  return { name: p.name, full: null, outbound: {
    protocol: 'vless',
    settings: { vnext: [{ address: p.host, port: p.port, users: [user] }] },
    streamSettings: stream(p.q, 'none')
  } };
}

function trojan(l) {
  const p = split(l);
  return { name: p.name, full: null, outbound: {
    protocol: 'trojan',
    settings: { servers: [{ address: p.host, port: p.port, password: p.user }] },
    streamSettings: stream(p.q, 'tls')
  } };
}

function vmess(l) {
  const j = JSON.parse(b64(l.replace(/^vmess:\/\//, '').split('#')[0]).toString('utf8'));
  const host = String(j.add || ''), port = parseInt(j.port, 10);
  const q = {
    type: j.net || 'tcp', security: j.tls || 'none', sni: j.sni || '', host: j.host || '',
    path: j.path || '', alpn: j.alpn || '', fp: j.fp || '', headerType: j.type || ''
  };
  const user = { id: j.id || '', alterId: parseInt(j.aid, 10) || 0, security: j.scy || 'auto' };
  return { name: j.ps || `${host}:${port}`, full: null, outbound: {
    protocol: 'vmess',
    settings: { vnext: [{ address: host, port, users: [user] }] },
    streamSettings: stream(q, 'none')
  } };
}

function ss(l) {
  const body = l.replace(/^ss:\/\//, '');
  const hashAt = body.indexOf('#');
  const name = hashAt >= 0 ? dec(body.slice(hashAt + 1)) : '';
  const main = (hashAt >= 0 ? body.slice(0, hashAt) : body).split('?')[0].replace(/\/+$/, '');
  let method, pass, hp;
  if (main.includes('@')) {
    const at = main.lastIndexOf('@');
    const ui = main.slice(0, at);
    const d = ui.includes(':') ? dec(ui) : b64(ui).toString('utf8');
    method = d.slice(0, d.indexOf(':'));
    pass = d.slice(d.indexOf(':') + 1);
    hp = main.slice(at + 1);
  } else {
    const d = b64(main).toString('utf8');
    method = d.slice(0, d.indexOf(':'));
    const rest = d.slice(d.indexOf(':') + 1);
    pass = rest.slice(0, rest.lastIndexOf('@'));
    hp = d.slice(d.lastIndexOf('@') + 1);
  }
  const [host, port] = hostPort(hp);
  return { name: name || `${host}:${port}`, full: null, outbound: {
    protocol: 'shadowsocks',
    settings: { servers: [{ address: host, port, method, password: pass }] }
  } };
}

function parseLinks(text) {
  const out = [];
  for (const line of text.split(/\r?\n/)) {
    const l = line.trim();
    if (!l) continue;
    try {
      let s = null;
      if (l.startsWith('vless://')) s = vless(l);
      else if (l.startsWith('trojan://')) s = trojan(l);
      else if (l.startsWith('vmess://')) s = vmess(l);
      else if (l.startsWith('ss://')) s = ss(l);
      if (s) out.push(s);
    } catch (e) { /* битую строку пропускаем */ }
  }
  return out;
}

function parseJsonConfig(o, def) {
  if (!o || !Array.isArray(o.outbounds)) return null;
  return { name: o.remarks || def, outbound: null, full: o };
}

function parse(raw) {
  const t = String(raw).trim().replace(/^\uFEFF/, '');
  if (!t) throw new SubException('Подписка вернула пустой ответ');
  if (t.startsWith('<')) throw new SubException('Сервер вернул веб-страницу вместо конфига (проверьте User-Agent в src/core/api.js)');
  let list;
  try {
    if (t.startsWith('[')) {
      list = JSON.parse(t).map((o, i) => parseJsonConfig(o, `Сервер ${i + 1}`)).filter(Boolean);
    } else if (t.startsWith('{')) {
      const c = parseJsonConfig(JSON.parse(t), 'Сервер');
      list = c ? [c] : [];
    } else {
      list = parseLinks(decodeIfBase64(t));
    }
  } catch (e) {
    if (e instanceof SubException) throw e;
    throw new SubException('Не удалось разобрать подписку');
  }
  if (!list.length) throw new SubException('В подписке нет поддерживаемых серверов');
  const real = list.filter(s => !isLimitStub(s.name));
  if (!real.length) throw new DeviceLimit();
  return real;
}

/** Адрес и порт сервера (для пинга). */
function endpoint(s) {
  try {
    const obs = s.outbound ? [s.outbound] : (s.full && s.full.outbounds) || [];
    for (const o of obs) {
      if (['freedom', 'blackhole', 'dns', 'loopback'].includes(o.protocol)) continue;
      const st = o.settings; if (!st) continue;
      const e = (st.vnext && st.vnext[0]) || (st.servers && st.servers[0]) || st;
      if (e.address && e.port > 0) return [e.address, e.port];
    }
  } catch (e) { /* нестандартный конфиг */ }
  return null;
}

/** Все адреса серверов конфига (для TUN: к ним нужен маршрут в обход туннеля). */
function allEndpoints(s) {
  const out = [];
  try {
    const obs = s.outbound ? [s.outbound] : (s.full && s.full.outbounds) || [];
    for (const o of obs) {
      if (['freedom', 'blackhole', 'dns', 'loopback'].includes(o.protocol)) continue;
      const st = o.settings; if (!st) continue;
      const list = st.vnext || st.servers || [st];
      for (const e of list) if (e && e.address && e.port > 0) out.push([String(e.address), e.port]);
    }
  } catch (e) { /* нестандартный конфиг */ }
  return out;
}

/**
 * Данные подписки из заголовков ответа (так делают v2rayN, Hiddify и др.):
 * subscription-userinfo: upload=…; download=…; total=…; expire=… (байты и unix-время в секундах), profile-title (можно в base64).
 * Возвращает { name, used, limit, expire } (null — неизвестно) или null, если заголовков нет.
 */
function parseMeta(headers, now = Date.now()) {
  const h = headers || {};
  const get = k => { const v = h[k]; return Array.isArray(v) ? v[0] : v; };
  const ui = String(get('subscription-userinfo') || '');
  let name = String(get('profile-title') || '').trim();
  if (/^base64:/i.test(name)) { try { name = Buffer.from(name.slice(7), 'base64').toString('utf8'); } catch (e) { name = ''; } }
  else { try { name = decodeURIComponent(name); } catch (e) { /* оставляем как есть */ } }
  name = name.replace(/[\u0000-\u001f]/g, '').slice(0, 80);
  const m = {};
  for (const part of ui.split(';')) {
    const i = part.indexOf('=');
    if (i > 0) { const v = Number(part.slice(i + 1).trim()); if (isFinite(v) && v >= 0) m[part.slice(0, i).trim().toLowerCase()] = v; }
  }
  const has = 'upload' in m || 'download' in m || 'total' in m || 'expire' in m;
  if (!has && !name) return null;
  const used = 'upload' in m || 'download' in m ? (m.upload || 0) + (m.download || 0) : null;
  const limit = m.total > 0 ? m.total : null;     // total=0 — без лимита
  const expire = m.expire > 0 ? m.expire : null;  // expire=0 — бессрочно или неизвестно
  const out = { name, used, limit, expire, endDate: '', daysLeft: null };
  if (expire) { out.endDate = new Date(expire * 1000).toISOString(); out.daysLeft = Math.max(0, Math.ceil((expire * 1000 - now) / 86400000)); }
  return out;
}

module.exports = { parseMeta, parse, endpoint, allEndpoints, SubException, DeviceRejected, DeviceLimit };
