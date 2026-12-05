'use strict';
// Сборка конфига Xray для выбранного сервера (порт VpnSub.buildConfig).
// На Windows вместо TUN-входа поднимаются локальные SOCKS и HTTP, а системный прокси указывает на них.

const DNS_PRESETS = [
  { title: 'Cloudflare', servers: ['1.1.1.1', '1.0.0.1'], note: 'Быстрый, без фильтрации' },
  { title: 'Google', servers: ['8.8.8.8', '8.8.4.4'], note: 'Быстрый, без фильтрации' },
  { title: 'Quad9', servers: ['9.9.9.9', '149.112.112.112'], note: 'Блокирует известные вредоносные домены' },
  { title: 'AdGuard', servers: ['94.140.14.14', '94.140.15.15'], note: 'Блокирует рекламу и трекеры на уровне DNS' },
  { title: 'Яндекс', servers: ['77.88.8.8', '77.88.8.1'], note: 'Быстрый отклик из России' },
  { title: 'Mullvad', servers: ['194.242.2.2', '194.242.2.3'], note: 'Без журналов, приватный' }
];
const LOG_LEVELS = ['none', 'error', 'warning', 'info'];

// Локальные сети идут напрямую. Списком адресов, а не «geoip:private» (не зависим от geoip.dat).
const PRIVATE = [
  '10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '127.0.0.0/8', '169.254.0.0/16', '100.64.0.0/10',
  'fc00::/7', 'fe80::/10', '::1/128'
];
const NON_PROXY = ['freedom', 'blackhole', 'dns', 'loopback'];
const FRAG_TAG = 'pharm-frag';
const IPV4_RE = /^(\d{1,3}\.){3}\d{1,3}(\/\d{1,2})?$/;
const DOMAIN_RE = /^[a-z0-9_-]+(\.[a-z0-9_-]+)+$/i;

/** Список «всегда напрямую»: домены и IPv4/подсети через пробел, запятую или с новой строки. */
function parseDirect(text) {
  const domains = [], ips = [], bad = [];
  for (let t of String(text || '').split(/[\s,;]+/)) {
    t = t.trim().toLowerCase().replace(/^https?:\/\//, '').replace(/^\*\./, '').replace(/\/.*$/, (m, off, str) => (IPV4_RE.test(str) ? m : ''));
    if (!t) continue;
    if (IPV4_RE.test(t)) {
      const [a, m] = t.split('/');
      if (a.split('.').every(x => +x <= 255) && (m === undefined || +m <= 32)) ips.push(t); else bad.push(t);
    } else if (DOMAIN_RE.test(t) && t.length <= 253) domains.push(t);
    else bad.push(t);
  }
  return { domains: [...new Set(domains)], ips: [...new Set(ips)], bad };
}

const clone = o => JSON.parse(JSON.stringify(o));
const isGeo = v => typeof v === 'string' && (v.startsWith('geoip:') || v.startsWith('geosite:') || v.startsWith('ext:'));

function stripList(arr) {
  const out = [];
  for (const v of arr) {
    if (v === 'geoip:private') out.push(...PRIVATE);
    else if (!isGeo(v)) out.push(v);
  }
  return out;
}

/** Убирает условия geoip:/geosite:/ext: из правил подписки: теги панели (ru-blocked и др.) нет в стандартных .dat, ядро с ними не стартует. */
function stripGeo(cfg, dnsServers) {
  const routing = cfg.routing;
  if (routing && Array.isArray(routing.rules)) {
    const keep = [];
    for (const r of routing.rules) {
      if (!r || typeof r !== 'object') continue;
      let has = false;
      for (const k of ['ip', 'source', 'domain']) {
        if (!Array.isArray(r[k])) continue;
        const clean = stripList(r[k]);
        if (!clean.length) delete r[k]; else { r[k] = clean; has = true; }
      }
      for (const k of ['port', 'sourcePort', 'network', 'user', 'inboundTag', 'protocol', 'attrs', 'process']) {
        if (r[k] !== undefined) has = true;
      }
      if (has) keep.push(r);
    }
    routing.rules = keep;
  }
  const dns = cfg.dns;
  if (dns && Array.isArray(dns.servers)) {
    const keep = [];
    for (const sv of dns.servers) {
      if (!sv || typeof sv !== 'object') { keep.push(sv); continue; }
      let drop = false;
      for (const k of ['domains', 'expectIPs', 'expectedIPs', 'unexpectedIPs']) {
        if (!Array.isArray(sv[k])) continue;
        const clean = stripList(sv[k]);
        if (!clean.length && sv[k].length > 0) drop = true; else sv[k] = clean;
      }
      if (!drop) keep.push(sv);
    }
    dns.servers = keep.length ? keep : dnsServers.slice();
  }
}

function proxyTag(cfg) {
  for (const o of cfg.outbounds || []) {
    if (NON_PROXY.includes(o.protocol)) continue;
    if (o.tag) return o.tag;
  }
  return null;
}

function ensureOutbound(obs, tag, protocol) {
  if (!obs.some(o => o.tag === tag)) obs.push({ tag, protocol });
}

/** Обход DPI: ClientHello режется на куски через отдельный freedom-исходящий с fragment. */
function applyFragment(cfg, strong) {
  const obs = cfg.outbounds || [];
  let used = false;
  for (const o of obs) {
    if (NON_PROXY.includes(o.protocol)) continue;
    const st = o.streamSettings;
    if (!st) continue;
    if (st.security !== 'tls' && st.security !== 'reality') continue;
    if (['kcp', 'mkcp', 'quic'].includes(st.network || 'tcp')) continue;
    st.sockopt = st.sockopt || {};
    if (st.sockopt.dialerProxy) continue;
    st.sockopt.dialerProxy = FRAG_TAG;
    used = true;
  }
  if (used && !obs.some(o => o.tag === FRAG_TAG)) {
    obs.push({ tag: FRAG_TAG, protocol: 'freedom', settings: { fragment: strong ? { packets: 'tlshello', length: '10-30', interval: '5-10' } : { packets: 'tlshello', length: '100-200', interval: '10-20' } } });
  }
}

/** Mux: несколько потоков в одном соединении. Не трогаем Vision, grpc, xhttp и UDP-транспорты, там он не нужен или ломает. */
function applyMux(cfg) {
  for (const o of cfg.outbounds || []) {
    if (!['vless', 'vmess', 'trojan', 'shadowsocks'].includes(o.protocol) || o.mux) continue;
    const net = (o.streamSettings && o.streamSettings.network) || 'tcp';
    if (['grpc', 'xhttp', 'kcp', 'mkcp', 'quic'].includes(net)) continue;
    const users = o.settings && o.settings.vnext ? o.settings.vnext.flatMap(v => v.users || []) : [];
    if (users.some(u => u && /vision/i.test(u.flow || ''))) continue;
    o.mux = { enabled: true, concurrency: 8 };
  }
}

/**
 * В режиме TUN имя сервера нельзя резолвить уже внутри туннеля (петля), поэтому адрес заменяется на заранее
 * найденный IP. Чтобы не сломать TLS и Host, прежнее имя переносится в serverName и заголовки.
 */
function pinAddresses(cfg, pins) {
  for (const o of cfg.outbounds || []) {
    if (NON_PROXY.includes(o.protocol) || !o.settings) continue;
    const list = o.settings.vnext || o.settings.servers || [o.settings];
    for (const e of list) {
      if (!e || !e.address || !pins[e.address] || pins[e.address] === e.address) continue;
      const host = e.address;
      e.address = pins[host];
      const st = o.streamSettings;
      if (!st) continue;
      if (st.security === 'tls') { st.tlsSettings = st.tlsSettings || {}; if (!st.tlsSettings.serverName) st.tlsSettings.serverName = host; }
      if (st.security === 'reality' && st.realitySettings && !st.realitySettings.serverName) st.realitySettings.serverName = host;
      if (st.wsSettings) { st.wsSettings.headers = st.wsSettings.headers || {}; if (!st.wsSettings.headers.Host) st.wsSettings.headers.Host = host; }
      for (const k of ['httpupgradeSettings', 'xhttpSettings']) if (st[k] && !st[k].host) st[k].host = host;
    }
  }
}

/**
 * opts: { dns:0..3, ipv6:bool, fragment:bool, bypassRu:bool, geoAvailable:bool, socksPort, httpPort }
 * bypassRu работает только если рядом с xray.exe лежит geoip.dat (geoAvailable) и не в режиме TUN:
 * прямое исходящее ядра попало бы обратно в туннель.
 * tun: true — режим TUN; pins: { 'host.name': '1.2.3.4' } — подмена адресов серверов на IP.
 */
function buildConfig(server, opts) {
  const o = Object.assign({ dns: 0, ipv6: false, fragment: false, bypassRu: false, geoAvailable: false, socksPort: 10808, httpPort: 10809, tun: false, pins: {}, adBlock: false, mux: false, allowLan: false, fragStrong: false, logLevel: 'warning', customDirect: '' }, opts);
  const dnsServers = (DNS_PRESETS[o.dns] || DNS_PRESETS[0]).servers;
  let cfg;
  if (server.full) {
    cfg = clone(server.full);
    delete cfg.remarks;
  } else {
    cfg = {
      outbounds: [
        Object.assign(clone(server.outbound), { tag: 'proxy' }),
        { tag: 'direct', protocol: 'freedom' },
        { tag: 'block', protocol: 'blackhole' }
      ],
      routing: { domainStrategy: 'AsIs', rules: [{ type: 'field', ip: PRIVATE.slice(), outboundTag: 'direct' }] }
    };
  }
  stripGeo(cfg, dnsServers);
  if (!cfg.dns) cfg.dns = { servers: dnsServers.slice(), queryStrategy: o.ipv6 ? 'UseIP' : 'UseIPv4' };
  if (o.tun) pinAddresses(cfg, o.pins);
  if (o.fragment) applyFragment(cfg, o.fragStrong);
  if (o.mux) applyMux(cfg);

  // правила приложения ставим перед правилами подписки
  cfg.outbounds = cfg.outbounds || [];
  cfg.routing = cfg.routing || {};
  const add = [];
  const proxy = proxyTag(cfg);
  if (!o.ipv6) {
    ensureOutbound(cfg.outbounds, 'pharm-block', 'blackhole');
    add.push({ type: 'field', ip: ['2000::/3'], outboundTag: 'pharm-block' });
  }
  if (o.adBlock && o.geoAvailable && proxy) {
    ensureOutbound(cfg.outbounds, 'pharm-block', 'blackhole');
    add.push({ type: 'field', domain: ['geosite:category-ads-all'], outboundTag: 'pharm-block' });
  }
  const direct = parseDirect(o.customDirect);
  if ((direct.domains.length || direct.ips.length) && !o.tun && proxy) {
    ensureOutbound(cfg.outbounds, 'pharm-direct', 'freedom');
    if (direct.domains.length) add.push({ type: 'field', domain: direct.domains.map(d => 'domain:' + d), outboundTag: 'pharm-direct' });
    if (direct.ips.length) add.push({ type: 'field', ip: direct.ips, outboundTag: 'pharm-direct' });
  }
  if (o.bypassRu && o.geoAvailable && !o.tun && proxy) {
    ensureOutbound(cfg.outbounds, 'pharm-direct', 'freedom');
    add.push({ type: 'field', domain: ['regexp:\\.ru$', 'regexp:\\.su$', 'regexp:\\.xn--p1ai$'], outboundTag: 'pharm-direct' });
    add.push({ type: 'field', ip: ['geoip:ru'], outboundTag: 'pharm-direct' });
    if ((cfg.routing.domainStrategy || 'AsIs') === 'AsIs') cfg.routing.domainStrategy = 'IPIfNonMatch';
  }
  cfg.routing.rules = add.concat(cfg.routing.rules || []);

  cfg.log = { loglevel: LOG_LEVELS.includes(o.logLevel) ? o.logLevel : 'warning' };
  const lan = o.allowLan ? '0.0.0.0' : '127.0.0.1';
  const sniff = { enabled: true, routeOnly: true, destOverride: ['http', 'tls', 'quic'] };
  cfg.inbounds = [
    { tag: 'socks-in', listen: lan, port: o.socksPort, protocol: 'socks', settings: { auth: 'noauth', udp: true }, sniffing: sniff },
    { tag: 'http-in', listen: lan, port: o.httpPort, protocol: 'http', settings: {}, sniffing: sniff }
  ];
  return JSON.stringify(cfg);
}

module.exports = { buildConfig, DNS_PRESETS, PRIVATE, LOG_LEVELS, parseDirect };
