'use strict';
// Сборка конфига Xray для выбранного сервера (порт VpnSub.buildConfig).
// На Windows вместо TUN-входа поднимаются локальные SOCKS и HTTP, а системный прокси указывает на них.

const DNS_PRESETS = [
  { title: 'Cloudflare', servers: ['1.1.1.1', '1.0.0.1'], note: 'Быстрый, без фильтрации' },
  { title: 'Google', servers: ['8.8.8.8', '8.8.4.4'], note: 'Быстрый, без фильтрации' },
  { title: 'Quad9', servers: ['9.9.9.9', '149.112.112.112'], note: 'Блокирует известные вредоносные домены' },
  { title: 'AdGuard', servers: ['94.140.14.14', '94.140.15.15'], note: 'Блокирует рекламу и трекеры на уровне DNS' }
];

// Локальные сети идут напрямую. Списком адресов, а не «geoip:private» (не зависим от geoip.dat).
const PRIVATE = [
  '10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '127.0.0.0/8', '169.254.0.0/16', '100.64.0.0/10',
  'fc00::/7', 'fe80::/10', '::1/128'
];
const NON_PROXY = ['freedom', 'blackhole', 'dns', 'loopback'];
const FRAG_TAG = 'pharm-frag';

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
function applyFragment(cfg) {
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
    obs.push({ tag: FRAG_TAG, protocol: 'freedom', settings: { fragment: { packets: 'tlshello', length: '100-200', interval: '10-20' } } });
  }
}

/**
 * opts: { dns:0..3, ipv6:bool, fragment:bool, bypassRu:bool, geoAvailable:bool, socksPort, httpPort }
 * bypassRu работает только если рядом с xray.exe лежат geoip.dat (geoAvailable).
 */
function buildConfig(server, opts) {
  const o = Object.assign({ dns: 0, ipv6: false, fragment: false, bypassRu: false, geoAvailable: false, socksPort: 10808, httpPort: 10809 }, opts);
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
  if (o.fragment) applyFragment(cfg);

  // правила приложения ставим перед правилами подписки
  cfg.outbounds = cfg.outbounds || [];
  cfg.routing = cfg.routing || {};
  const add = [];
  const proxy = proxyTag(cfg);
  if (!o.ipv6) {
    ensureOutbound(cfg.outbounds, 'pharm-block', 'blackhole');
    add.push({ type: 'field', ip: ['2000::/3'], outboundTag: 'pharm-block' });
  }
  if (o.bypassRu && o.geoAvailable && proxy) {
    ensureOutbound(cfg.outbounds, 'pharm-direct', 'freedom');
    add.push({ type: 'field', domain: ['regexp:\\.ru$', 'regexp:\\.su$', 'regexp:\\.xn--p1ai$'], outboundTag: 'pharm-direct' });
    add.push({ type: 'field', ip: ['geoip:ru'], outboundTag: 'pharm-direct' });
    if ((cfg.routing.domainStrategy || 'AsIs') === 'AsIs') cfg.routing.domainStrategy = 'IPIfNonMatch';
  }
  cfg.routing.rules = add.concat(cfg.routing.rules || []);

  cfg.log = { loglevel: 'warning' };
  const sniff = { enabled: true, routeOnly: true, destOverride: ['http', 'tls', 'quic'] };
  cfg.inbounds = [
    { tag: 'socks-in', listen: '127.0.0.1', port: o.socksPort, protocol: 'socks', settings: { auth: 'noauth', udp: true }, sniffing: sniff },
    { tag: 'http-in', listen: '127.0.0.1', port: o.httpPort, protocol: 'http', settings: {}, sniffing: sniff }
  ];
  return JSON.stringify(cfg);
}

module.exports = { buildConfig, DNS_PRESETS, PRIVATE };
