// Сборка конфига Xray для выбранного сервера (порт src/core/config.js).
// На Windows вместо TUN-входа поднимаются локальные SOCKS и HTTP, а системный прокси указывает на них.
import 'dart:convert';

import 'package:pharmshop_vpn/services/sub.dart';

class DnsPreset {
  const DnsPreset(this.title, this.servers, this.note);
  final String title, note;
  final List<String> servers;
}

const List<DnsPreset> kDnsPresets = [
  DnsPreset('Cloudflare', ['1.1.1.1', '1.0.0.1'], 'Быстрый, без фильтрации'),
  DnsPreset('Google', ['8.8.8.8', '8.8.4.4'], 'Быстрый, без фильтрации'),
  DnsPreset('Quad9', ['9.9.9.9', '149.112.112.112'], 'Блокирует известные вредоносные домены'),
  DnsPreset('AdGuard', ['94.140.14.14', '94.140.15.15'], 'Блокирует рекламу и трекеры на уровне DNS'),
  DnsPreset('Яндекс', ['77.88.8.8', '77.88.8.1'], 'Быстрый отклик из России'),
  DnsPreset('Mullvad', ['194.242.2.2', '194.242.2.3'], 'Без журналов, приватный'),
];

const List<String> kLogLevels = ['none', 'error', 'warning', 'info'];

// Локальные сети идут напрямую. Списком адресов, а не «geoip:private» (не зависим от geoip.dat).
const List<String> kPrivate = [
  '10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '127.0.0.0/8', '169.254.0.0/16', '100.64.0.0/10',
  'fc00::/7', 'fe80::/10', '::1/128',
];
const _nonProxy = ['freedom', 'blackhole', 'dns', 'loopback'];
const _fragTag = 'pharm-frag';
final _ipv4Re = RegExp(r'^(\d{1,3}\.){3}\d{1,3}(/\d{1,2})?$');
final _domainRe = RegExp(r'^[a-z0-9_-]+(\.[a-z0-9_-]+)+$', caseSensitive: false);

class DirectList {
  DirectList(this.domains, this.ips, this.bad);
  final List<String> domains, ips, bad;
}

/// Список «всегда напрямую»: домены и IPv4/подсети через пробел, запятую или с новой строки.
DirectList parseDirect(String? text) {
  final domains = <String>[], ips = <String>[], bad = <String>[];
  for (var t in (text ?? '').split(RegExp(r'[\s,;]+'))) {
    t = t.trim().toLowerCase().replaceFirst(RegExp(r'^https?://'), '').replaceFirst(RegExp(r'^\*\.'), '');
    if (!_ipv4Re.hasMatch(t)) t = t.replaceFirst(RegExp(r'/.*$'), '');
    if (t.isEmpty) continue;
    if (_ipv4Re.hasMatch(t)) {
      final parts = t.split('/');
      final okA = parts[0].split('.').every((x) => (int.tryParse(x) ?? 999) <= 255);
      final okM = parts.length < 2 || (int.tryParse(parts[1]) ?? 99) <= 32;
      if (okA && okM) {
        ips.add(t);
      } else {
        bad.add(t);
      }
    } else if (_domainRe.hasMatch(t) && t.length <= 253) {
      domains.add(t);
    } else {
      bad.add(t);
    }
  }
  List<String> uniq(List<String> l) => l.toSet().toList();
  return DirectList(uniq(domains), uniq(ips), bad);
}

Map<String, dynamic> _clone(Map<String, dynamic> o) => jsonDecode(jsonEncode(o)) as Map<String, dynamic>;

bool _isGeo(dynamic v) => v is String && (v.startsWith('geoip:') || v.startsWith('geosite:') || v.startsWith('ext:'));

List<dynamic> _stripList(List<dynamic> arr) {
  final out = <dynamic>[];
  for (final v in arr) {
    if (v == 'geoip:private') {
      out.addAll(kPrivate);
    } else if (!_isGeo(v)) {
      out.add(v);
    }
  }
  return out;
}

/// Убирает условия geoip:/geosite:/ext: из правил подписки: теги панели (ru-blocked и др.) нет в стандартных .dat, ядро с ними не стартует.
void _stripGeo(Map<String, dynamic> cfg, List<String> dnsServers) {
  final routing = cfg['routing'];
  if (routing is Map && routing['rules'] is List) {
    final keep = <dynamic>[];
    for (final r in routing['rules'] as List) {
      if (r is! Map) continue;
      var has = false;
      for (final k in ['ip', 'source', 'domain']) {
        if (r[k] is! List) continue;
        final clean = _stripList(r[k] as List);
        if (clean.isEmpty) {
          r.remove(k);
        } else {
          r[k] = clean;
          has = true;
        }
      }
      for (final k in ['port', 'sourcePort', 'network', 'user', 'inboundTag', 'protocol', 'attrs', 'process']) {
        if (r.containsKey(k)) has = true;
      }
      if (has) keep.add(r);
    }
    routing['rules'] = keep;
  }
  final dns = cfg['dns'];
  if (dns is Map && dns['servers'] is List) {
    final keep = <dynamic>[];
    for (final sv in dns['servers'] as List) {
      if (sv is! Map) {
        keep.add(sv);
        continue;
      }
      var drop = false;
      for (final k in ['domains', 'expectIPs', 'expectedIPs', 'unexpectedIPs']) {
        if (sv[k] is! List) continue;
        final clean = _stripList(sv[k] as List);
        if (clean.isEmpty && (sv[k] as List).isNotEmpty) {
          drop = true;
        } else {
          sv[k] = clean;
        }
      }
      if (!drop) keep.add(sv);
    }
    dns['servers'] = keep.isNotEmpty ? keep : List<String>.of(dnsServers);
  }
}

String? _proxyTag(Map<String, dynamic> cfg) {
  final obs = cfg['outbounds'];
  if (obs is! List) return null;
  for (final o in obs) {
    if (o is! Map) continue;
    if (_nonProxy.contains(o['protocol'])) continue;
    final t = o['tag'];
    if (t is String && t.isNotEmpty) return t;
  }
  return null;
}

void _ensureOutbound(List<dynamic> obs, String tag, String protocol) {
  if (!obs.any((o) => o is Map && o['tag'] == tag)) obs.add({'tag': tag, 'protocol': protocol});
}

/// Обход DPI: ClientHello режется на куски через отдельный freedom-исходящий с fragment.
void _applyFragment(Map<String, dynamic> cfg, bool strong) {
  final obs = (cfg['outbounds'] as List?) ?? [];
  var used = false;
  for (final o in obs) {
    if (o is! Map || _nonProxy.contains(o['protocol'])) continue;
    final st = o['streamSettings'];
    if (st is! Map) continue;
    if (st['security'] != 'tls' && st['security'] != 'reality') continue;
    if (['kcp', 'mkcp', 'quic'].contains(st['network'] ?? 'tcp')) continue;
    final so = st['sockopt'] is Map ? st['sockopt'] as Map : (st['sockopt'] = <String, dynamic>{}) as Map;
    if (so['dialerProxy'] != null && so['dialerProxy'] != '') continue;
    so['dialerProxy'] = _fragTag;
    used = true;
  }
  if (used && !obs.any((o) => o is Map && o['tag'] == _fragTag)) {
    obs.add({
      'tag': _fragTag,
      'protocol': 'freedom',
      'settings': {
        'fragment': strong
            ? {'packets': 'tlshello', 'length': '10-30', 'interval': '5-10'}
            : {'packets': 'tlshello', 'length': '100-200', 'interval': '10-20'},
      },
    });
  }
}

/// Mux: несколько потоков в одном соединении. Не трогаем Vision, grpc, xhttp и UDP-транспорты, там он не нужен или ломает.
void _applyMux(Map<String, dynamic> cfg) {
  for (final o in (cfg['outbounds'] as List?) ?? const []) {
    if (o is! Map) continue;
    if (!['vless', 'vmess', 'trojan', 'shadowsocks'].contains(o['protocol']) || o['mux'] != null) continue;
    final st = o['streamSettings'];
    final net = (st is Map ? st['network'] : null) ?? 'tcp';
    if (['grpc', 'xhttp', 'kcp', 'mkcp', 'quic'].contains(net)) continue;
    final settings = o['settings'];
    var vision = false;
    if (settings is Map && settings['vnext'] is List) {
      for (final v in settings['vnext'] as List) {
        if (v is Map && v['users'] is List) {
          for (final u in v['users'] as List) {
            if (u is Map && RegExp('vision', caseSensitive: false).hasMatch((u['flow'] ?? '').toString())) vision = true;
          }
        }
      }
    }
    if (vision) continue;
    o['mux'] = {'enabled': true, 'concurrency': 8};
  }
}

/// В режиме TUN имя сервера нельзя резолвить уже внутри туннеля (петля), поэтому адрес заменяется на заранее
/// найденный IP. Чтобы не сломать TLS и Host, прежнее имя переносится в serverName и заголовки.
void _pinAddresses(Map<String, dynamic> cfg, Map<String, String> pins) {
  for (final o in (cfg['outbounds'] as List?) ?? const []) {
    if (o is! Map || _nonProxy.contains(o['protocol']) || o['settings'] is! Map) continue;
    final settings = o['settings'] as Map;
    final list = settings['vnext'] is List ? settings['vnext'] as List : (settings['servers'] is List ? settings['servers'] as List : [settings]);
    for (final e in list) {
      if (e is! Map || e['address'] == null) continue;
      final host = e['address'].toString();
      final pin = pins[host];
      if (host.isEmpty || pin == null || pin == host) continue;
      e['address'] = pin;
      final st = o['streamSettings'];
      if (st is! Map) continue;
      if (st['security'] == 'tls') {
        final t = st['tlsSettings'] is Map ? st['tlsSettings'] as Map : (st['tlsSettings'] = <String, dynamic>{}) as Map;
        if ((t['serverName'] ?? '') == '') t['serverName'] = host;
      }
      if (st['security'] == 'reality' && st['realitySettings'] is Map) {
        final rs = st['realitySettings'] as Map;
        if ((rs['serverName'] ?? '') == '') rs['serverName'] = host;
      }
      if (st['wsSettings'] is Map) {
        final ws = st['wsSettings'] as Map;
        final h = ws['headers'] is Map ? ws['headers'] as Map : (ws['headers'] = <String, dynamic>{}) as Map;
        if ((h['Host'] ?? '') == '') h['Host'] = host;
      }
      for (final k in ['httpupgradeSettings', 'xhttpSettings']) {
        if (st[k] is Map && ((st[k] as Map)['host'] ?? '') == '') (st[k] as Map)['host'] = host;
      }
    }
  }
}

class CfgOpts {
  const CfgOpts({
    this.dns = 0,
    this.ipv6 = false,
    this.fragment = false,
    this.bypassRu = false,
    this.geoAvailable = false,
    this.socksPort = 10808,
    this.httpPort = 10809,
    this.tun = false,
    this.pins = const {},
    this.adBlock = false,
    this.mux = false,
    this.allowLan = false,
    this.fragStrong = false,
    this.logLevel = 'warning',
    this.customDirect = '',
  });
  final int dns, socksPort, httpPort;
  final bool ipv6, fragment, bypassRu, geoAvailable, tun, adBlock, mux, allowLan, fragStrong;
  final Map<String, String> pins;
  final String logLevel, customDirect;
}

/// bypassRu работает только если рядом с xray.exe лежит geoip.dat (geoAvailable) и не в режиме TUN:
/// прямое исходящее ядра попало бы обратно в туннель.
String buildConfig(Srv server, CfgOpts o) {
  final preset = (o.dns >= 0 && o.dns < kDnsPresets.length) ? kDnsPresets[o.dns] : kDnsPresets[0];
  final dnsServers = preset.servers;
  Map<String, dynamic> cfg;
  if (server.full != null) {
    cfg = _clone(server.full!);
    cfg.remove('remarks');
  } else {
    final ob = _clone(server.outbound!)..['tag'] = 'proxy';
    cfg = {
      'outbounds': [
        ob,
        {'tag': 'direct', 'protocol': 'freedom'},
        {'tag': 'block', 'protocol': 'blackhole'},
      ],
      'routing': {
        'domainStrategy': 'AsIs',
        'rules': [
          {'type': 'field', 'ip': List<String>.of(kPrivate), 'outboundTag': 'direct'}
        ],
      },
    };
  }
  _stripGeo(cfg, dnsServers);
  if (cfg['dns'] == null) cfg['dns'] = {'servers': List<String>.of(dnsServers), 'queryStrategy': o.ipv6 ? 'UseIP' : 'UseIPv4'};
  if (o.tun) _pinAddresses(cfg, o.pins);
  if (o.fragment) _applyFragment(cfg, o.fragStrong);
  if (o.mux) _applyMux(cfg);

  // правила приложения ставим перед правилами подписки
  final obs = (cfg['outbounds'] is List) ? cfg['outbounds'] as List : (cfg['outbounds'] = <dynamic>[]) as List;
  final routing = (cfg['routing'] is Map) ? cfg['routing'] as Map : (cfg['routing'] = <String, dynamic>{}) as Map;
  final add = <Map<String, dynamic>>[];
  final proxy = _proxyTag(cfg);
  if (!o.ipv6) {
    _ensureOutbound(obs, 'pharm-block', 'blackhole');
    add.add({'type': 'field', 'ip': ['2000::/3'], 'outboundTag': 'pharm-block'});
  }
  if (o.adBlock && o.geoAvailable && proxy != null) {
    _ensureOutbound(obs, 'pharm-block', 'blackhole');
    add.add({'type': 'field', 'domain': ['geosite:category-ads-all'], 'outboundTag': 'pharm-block'});
  }
  final direct = parseDirect(o.customDirect);
  if ((direct.domains.isNotEmpty || direct.ips.isNotEmpty) && !o.tun && proxy != null) {
    _ensureOutbound(obs, 'pharm-direct', 'freedom');
    if (direct.domains.isNotEmpty) {
      add.add({'type': 'field', 'domain': direct.domains.map((d) => 'domain:$d').toList(), 'outboundTag': 'pharm-direct'});
    }
    if (direct.ips.isNotEmpty) add.add({'type': 'field', 'ip': direct.ips, 'outboundTag': 'pharm-direct'});
  }
  if (o.bypassRu && o.geoAvailable && !o.tun && proxy != null) {
    _ensureOutbound(obs, 'pharm-direct', 'freedom');
    add.add({
      'type': 'field',
      'domain': [r'regexp:\.ru$', r'regexp:\.su$', r'regexp:\.xn--p1ai$'],
      'outboundTag': 'pharm-direct',
    });
    add.add({'type': 'field', 'ip': ['geoip:ru'], 'outboundTag': 'pharm-direct'});
    if ((routing['domainStrategy'] ?? 'AsIs') == 'AsIs') routing['domainStrategy'] = 'IPIfNonMatch';
  }
  routing['rules'] = [...add, ...((routing['rules'] is List) ? routing['rules'] as List : const [])];

  cfg['log'] = {'loglevel': kLogLevels.contains(o.logLevel) ? o.logLevel : 'warning'};
  final lan = o.allowLan ? '0.0.0.0' : '127.0.0.1';
  Map<String, dynamic> sniff() => {'enabled': true, 'routeOnly': true, 'destOverride': ['http', 'tls', 'quic']};
  cfg['inbounds'] = [
    {'tag': 'socks-in', 'listen': lan, 'port': o.socksPort, 'protocol': 'socks', 'settings': {'auth': 'noauth', 'udp': true}, 'sniffing': sniff()},
    {'tag': 'http-in', 'listen': lan, 'port': o.httpPort, 'protocol': 'http', 'settings': <String, dynamic>{}, 'sniffing': sniff()},
  ];
  return jsonEncode(cfg);
}
