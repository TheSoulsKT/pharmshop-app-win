// Разбор подписки: Xray-JSON или список ссылок (vless/trojan/vmess/ss). Порт src/core/sub.js.
import 'dart:convert';

import 'package:pharmshop_vpn/services/models.dart';

class SubException extends AppError {
  SubException(super.message);
}

class DeviceRejected extends SubException {
  DeviceRejected(this.code) : super('Сервер не пустил это устройство (HTTP $code). Проверьте лимит устройств');
  final int code;
}

class DeviceLimit extends SubException {
  DeviceLimit() : super('Превышен лимит устройств');
}

/// Один сервер из подписки: либо готовый outbound (ссылка), либо целый Xray-конфиг (full).
class Srv {
  Srv({required this.name, this.outbound, this.full});
  final String name;
  final Map<String, dynamic>? outbound;
  final Map<String, dynamic>? full;
}

bool isLimitStub(String name) {
  final n = name.toLowerCase();
  return (n.contains('лимит') && n.contains('устройств')) ||
      (n.contains('превышен') && n.contains('устройств')) ||
      n.contains('device limit') ||
      n.contains('devices limit') ||
      n.contains('max devices') ||
      (n.contains('hwid') && (n.contains('limit') || n.contains('лимит')));
}

String _dec(String s) {
  try {
    return Uri.decodeComponent(s); // «+» остаётся плюсом
  } catch (_) {
    return s;
  }
}

List<int> _b64(String s) {
  var t = s.trim().replaceAll('-', '+').replaceAll('_', '/').replaceAll(RegExp(r'[^A-Za-z0-9+/=]'), '');
  t = t.replaceAll('=', '');
  while (t.length % 4 != 0) {
    t += '=';
  }
  return base64.decode(t);
}

String _b64s(String s) => utf8.decode(_b64(s), allowMalformed: true);

String _decodeIfBase64(String t) {
  if (t.contains('://')) return t;
  final out = _b64s(t);
  if (out.isEmpty) throw SubException('Неизвестный формат подписки');
  return out;
}

Map<String, String> _params(String q) {
  final m = <String, String>{};
  for (final part in q.split('&')) {
    final i = part.indexOf('=');
    if (i < 0) continue;
    m[part.substring(0, i)] = _dec(part.substring(i + 1));
  }
  return m;
}

(String, int) _hostPort(String hp) {
  String host;
  if (hp.startsWith('[')) {
    host = hp.substring(1, hp.indexOf(']'));
  } else {
    host = hp.substring(0, hp.lastIndexOf(':'));
  }
  final port = int.tryParse(hp.substring(hp.lastIndexOf(':') + 1).trim()) ?? 0;
  if (host.isEmpty || !(port > 0 && port < 65536)) throw const FormatException('bad host:port');
  return (host, port);
}

class _Split {
  _Split(this.user, this.host, this.port, this.q, this.name);
  final String user, host, name;
  final int port;
  final Map<String, String> q;
}

_Split _split(String l) {
  final body = l.substring(l.indexOf('://') + 3);
  final hashAt = body.indexOf('#');
  final name = hashAt >= 0 ? _dec(body.substring(hashAt + 1)) : '';
  final main = hashAt >= 0 ? body.substring(0, hashAt) : body;
  final qAt = main.indexOf('?');
  final q = qAt >= 0 ? _params(main.substring(qAt + 1)) : <String, String>{};
  final auth = (qAt >= 0 ? main.substring(0, qAt) : main).replaceAll(RegExp(r'/+$'), '');
  final at = auth.lastIndexOf('@');
  final user = at >= 0 ? _dec(auth.substring(0, at)) : '';
  final (host, port) = _hostPort(at >= 0 ? auth.substring(at + 1) : auth);
  return _Split(user, host, port, q, name.isEmpty ? '$host:$port' : name);
}

Map<String, dynamic> _stream(Map<String, String> q, String defSec) {
  var net = q['type'] ?? 'tcp';
  if (net.isEmpty) net = 'tcp';
  if (net == 'splithttp') net = 'xhttp';
  final sec = (q['security'] ?? '').isNotEmpty ? q['security']! : defSec;
  final s = <String, dynamic>{'network': net, 'security': sec};
  final sni = q['sni'] ?? '', host = q['host'] ?? '', path = q['path'] ?? '';
  if (sec == 'tls') {
    final t = <String, dynamic>{};
    if (sni.isNotEmpty) t['serverName'] = sni;
    if ((q['fp'] ?? '').isNotEmpty) t['fingerprint'] = q['fp'];
    if ((q['alpn'] ?? '').isNotEmpty) t['alpn'] = q['alpn']!.split(',');
    if (q['allowInsecure'] == '1') t['allowInsecure'] = true;
    s['tlsSettings'] = t;
  } else if (sec == 'reality') {
    s['realitySettings'] = {
      'serverName': sni,
      'fingerprint': (q['fp'] ?? '').isNotEmpty ? q['fp'] : 'chrome',
      'publicKey': q['pbk'] ?? '',
      'shortId': q['sid'] ?? '',
      'spiderX': q['spx'] ?? '',
    };
  }
  switch (net) {
    case 'ws':
      final ws = <String, dynamic>{'path': path.isEmpty ? '/' : path};
      if (host.isNotEmpty) ws['headers'] = {'Host': host};
      s['wsSettings'] = ws;
      break;
    case 'grpc':
      s['grpcSettings'] = {
        'serviceName': (q['serviceName'] ?? '').isNotEmpty ? q['serviceName'] : path,
        'multiMode': q['mode'] == 'multi',
      };
      break;
    case 'httpupgrade':
      s['httpupgradeSettings'] = {'path': path.isEmpty ? '/' : path, 'host': host};
      break;
    case 'xhttp':
      final x = <String, dynamic>{
        'path': path.isEmpty ? '/' : path,
        'host': host,
        'mode': (q['mode'] ?? '').isNotEmpty ? q['mode'] : 'auto',
      };
      final extra = q['extra'] ?? '';
      if (extra.startsWith('{')) {
        try {
          x['extra'] = jsonDecode(extra);
        } catch (_) {/* игнорируем */}
      }
      s['xhttpSettings'] = x;
      break;
    case 'tcp':
      if (q['headerType'] == 'http') {
        s['tcpSettings'] = {
          'header': {
            'type': 'http',
            'request': {
              'path': [path.isEmpty ? '/' : path],
              'headers': {
                'Host': [host]
              },
            },
          },
        };
      }
      break;
    default:
      break;
  }
  return s;
}

Srv _vless(String l) {
  final p = _split(l);
  final user = <String, dynamic>{
    'id': p.user,
    'encryption': (p.q['encryption'] ?? '').isNotEmpty ? p.q['encryption'] : 'none',
  };
  if ((p.q['flow'] ?? '').isNotEmpty) user['flow'] = p.q['flow'];
  return Srv(name: p.name, outbound: {
    'protocol': 'vless',
    'settings': {
      'vnext': [
        {
          'address': p.host,
          'port': p.port,
          'users': [user]
        }
      ]
    },
    'streamSettings': _stream(p.q, 'none'),
  });
}

Srv _trojan(String l) {
  final p = _split(l);
  return Srv(name: p.name, outbound: {
    'protocol': 'trojan',
    'settings': {
      'servers': [
        {'address': p.host, 'port': p.port, 'password': p.user}
      ]
    },
    'streamSettings': _stream(p.q, 'tls'),
  });
}

String _str(dynamic v) => v == null ? '' : v.toString();

Srv _vmess(String l) {
  final j = jsonDecode(_b64s(l.replaceFirst(RegExp(r'^vmess://'), '').split('#')[0])) as Map<String, dynamic>;
  final host = _str(j['add']);
  final port = int.tryParse(_str(j['port'])) ?? 0;
  String or(dynamic v, String d) => _str(v).isEmpty ? d : _str(v);
  final q = <String, String>{
    'type': or(j['net'], 'tcp'),
    'security': or(j['tls'], 'none'),
    'sni': _str(j['sni']),
    'host': _str(j['host']),
    'path': _str(j['path']),
    'alpn': _str(j['alpn']),
    'fp': _str(j['fp']),
    'headerType': _str(j['type']),
  };
  final user = {
    'id': _str(j['id']),
    'alterId': int.tryParse(_str(j['aid'])) ?? 0,
    'security': or(j['scy'], 'auto'),
  };
  return Srv(name: or(j['ps'], '$host:$port'), outbound: {
    'protocol': 'vmess',
    'settings': {
      'vnext': [
        {
          'address': host,
          'port': port,
          'users': [user]
        }
      ]
    },
    'streamSettings': _stream(q, 'none'),
  });
}

Srv _ss(String l) {
  final body = l.replaceFirst(RegExp(r'^ss://'), '');
  final hashAt = body.indexOf('#');
  final name = hashAt >= 0 ? _dec(body.substring(hashAt + 1)) : '';
  final main = (hashAt >= 0 ? body.substring(0, hashAt) : body).split('?')[0].replaceAll(RegExp(r'/+$'), '');
  String method, pass, hp;
  if (main.contains('@')) {
    final at = main.lastIndexOf('@');
    final ui = main.substring(0, at);
    final d = ui.contains(':') ? _dec(ui) : _b64s(ui);
    method = d.substring(0, d.indexOf(':'));
    pass = d.substring(d.indexOf(':') + 1);
    hp = main.substring(at + 1);
  } else {
    final d = _b64s(main);
    method = d.substring(0, d.indexOf(':'));
    final rest = d.substring(d.indexOf(':') + 1);
    pass = rest.substring(0, rest.lastIndexOf('@'));
    hp = d.substring(d.lastIndexOf('@') + 1);
  }
  final (host, port) = _hostPort(hp);
  return Srv(name: name.isEmpty ? '$host:$port' : name, outbound: {
    'protocol': 'shadowsocks',
    'settings': {
      'servers': [
        {'address': host, 'port': port, 'method': method, 'password': pass}
      ]
    },
  });
}

List<Srv> _parseLinks(String text) {
  final out = <Srv>[];
  for (final line in text.split(RegExp(r'\r?\n'))) {
    final l = line.trim();
    if (l.isEmpty) continue;
    try {
      Srv? s;
      if (l.startsWith('vless://')) {
        s = _vless(l);
      } else if (l.startsWith('trojan://')) {
        s = _trojan(l);
      } else if (l.startsWith('vmess://')) {
        s = _vmess(l);
      } else if (l.startsWith('ss://')) {
        s = _ss(l);
      }
      if (s != null) out.add(s);
    } catch (_) {/* битую строку пропускаем */}
  }
  return out;
}

Srv? _parseJsonConfig(dynamic o, String def) {
  if (o is! Map || o['outbounds'] is! List) return null;
  final r = _str(o['remarks']);
  return Srv(name: r.isEmpty ? def : r, full: Map<String, dynamic>.from(o));
}

List<Srv> parseSub(String raw) {
  final t = raw.trim().replaceFirst(RegExp(r'^\uFEFF'), '');
  if (t.isEmpty) throw SubException('Подписка вернула пустой ответ');
  if (t.startsWith('<')) throw SubException('Сервер вернул веб-страницу вместо конфига (проверьте User-Agent в vpn_api.dart)');
  List<Srv> list;
  try {
    if (t.startsWith('[')) {
      final arr = jsonDecode(t) as List;
      list = <Srv>[];
      for (var i = 0; i < arr.length; i++) {
        final c = _parseJsonConfig(arr[i], 'Сервер ${i + 1}');
        if (c != null) list.add(c);
      }
    } else if (t.startsWith('{')) {
      final c = _parseJsonConfig(jsonDecode(t), 'Сервер');
      list = c == null ? [] : [c];
    } else {
      list = _parseLinks(_decodeIfBase64(t));
    }
  } on SubException {
    rethrow;
  } catch (_) {
    throw SubException('Не удалось разобрать подписку');
  }
  if (list.isEmpty) throw SubException('В подписке нет поддерживаемых серверов');
  final real = list.where((s) => !isLimitStub(s.name)).toList();
  if (real.isEmpty) throw DeviceLimit();
  return real;
}

const _skip = {'freedom', 'blackhole', 'dns', 'loopback'};

Iterable<Map<String, dynamic>> _outbounds(Srv s) {
  if (s.outbound != null) return [s.outbound!];
  final o = s.full?['outbounds'];
  if (o is List) return o.whereType<Map>().map((e) => Map<String, dynamic>.from(e));
  return const [];
}

/// Адрес и порт сервера (для пинга).
(String, int)? endpointOf(Srv s) {
  try {
    for (final o in _outbounds(s)) {
      if (_skip.contains(o['protocol'])) continue;
      final st = o['settings'];
      if (st is! Map) continue;
      dynamic e;
      if (st['vnext'] is List && (st['vnext'] as List).isNotEmpty) {
        e = (st['vnext'] as List).first;
      } else if (st['servers'] is List && (st['servers'] as List).isNotEmpty) {
        e = (st['servers'] as List).first;
      } else {
        e = st;
      }
      if (e is Map && e['address'] != null && e['address'].toString().isNotEmpty) {
        final port = int.tryParse(_str(e['port'])) ?? 0;
        if (port > 0) return (e['address'].toString(), port);
      }
    }
  } catch (_) {/* нестандартный конфиг */}
  return null;
}

/// Все адреса серверов конфига (для TUN: к ним нужен маршрут в обход туннеля).
List<(String, int)> allEndpoints(Srv s) {
  final out = <(String, int)>[];
  try {
    for (final o in _outbounds(s)) {
      if (_skip.contains(o['protocol'])) continue;
      final st = o['settings'];
      if (st is! Map) continue;
      final list = st['vnext'] is List ? st['vnext'] as List : (st['servers'] is List ? st['servers'] as List : [st]);
      for (final e in list) {
        if (e is Map && e['address'] != null && e['address'].toString().isNotEmpty) {
          final port = int.tryParse(_str(e['port'])) ?? 0;
          if (port > 0) out.add((e['address'].toString(), port));
        }
      }
    }
  } catch (_) {/* нестандартный конфиг */}
  return out;
}

/// Данные подписки из заголовков ответа (subscription-userinfo, profile-title).
class SubMeta {
  SubMeta({this.name = '', this.used, this.limit, this.expire, this.endDate = '', this.daysLeft});
  final String name;
  final int? used, limit, expire;
  final String endDate;
  final int? daysLeft;
}

/// [headers] — заголовки ответа в нижнем регистре.
SubMeta? parseMeta(Map<String, String>? headers, {DateTime? now}) {
  final h = headers ?? const {};
  final ui = h['subscription-userinfo'] ?? '';
  var name = (h['profile-title'] ?? '').trim();
  if (RegExp(r'^base64:', caseSensitive: false).hasMatch(name)) {
    try {
      name = utf8.decode(_b64(name.substring(7)), allowMalformed: true);
    } catch (_) {
      name = '';
    }
  } else {
    try {
      name = Uri.decodeComponent(name);
    } catch (_) {/* оставляем как есть */}
  }
  name = name.replaceAll(RegExp(r'[\u0000-\u001f]'), '');
  if (name.length > 80) name = name.substring(0, 80);
  final m = <String, double>{};
  for (final part in ui.split(';')) {
    final i = part.indexOf('=');
    if (i > 0) {
      final v = double.tryParse(part.substring(i + 1).trim());
      if (v != null && v.isFinite && v >= 0) m[part.substring(0, i).trim().toLowerCase()] = v;
    }
  }
  final has = m.containsKey('upload') || m.containsKey('download') || m.containsKey('total') || m.containsKey('expire');
  if (!has && name.isEmpty) return null;
  int? used;
  if (m.containsKey('upload') || m.containsKey('download')) {
    used = ((m['upload'] ?? 0) + (m['download'] ?? 0)).round();
  }
  final total = m['total'] ?? 0;
  final exp = m['expire'] ?? 0;
  final limit = total > 0 ? total.round() : null; // total=0 — без лимита
  final expire = exp > 0 ? exp.round() : null; // expire=0 — бессрочно или неизвестно
  var endDate = '';
  int? daysLeft;
  if (expire != null) {
    final end = DateTime.fromMillisecondsSinceEpoch(expire * 1000, isUtc: true);
    endDate = end.toIso8601String();
    final ms = end.millisecondsSinceEpoch - (now ?? DateTime.now()).millisecondsSinceEpoch;
    daysLeft = (ms / 86400000).ceil();
    if (daysLeft < 0) daysLeft = 0;
  }
  return SubMeta(name: name, used: used, limit: limit, expire: expire, endDate: endDate, daysLeft: daysLeft);
}
