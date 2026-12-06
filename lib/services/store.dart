// Хранилище настроек в JSON (settings.json). Ключ входа (refresh) лежит в flutter_secure_storage (Windows: DPAPI).
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const Map<String, dynamic> kDefaults = {
  'mode': 'system', 'dns': 0, 'fragment': false, 'ipv6': false, 'bypassRu': false,
  'socksPort': 10808, 'httpPort': 10809,
  'adBlock': false, 'mux': false, 'allowLan': false, 'fragStrong': false, 'autoBest': false,
  'logLevel': 'warning', 'customDirect': '',
  'autostart': false, 'startHidden': false, 'autoConnect': false, 'closeToTray': true, 'autoUpdate': true,
  'maskLink': false, 'clipClear': false, 'customSub': '',
  'server': '', 'subUrl': '', 'subRaw': '', 'subAt': 0, 'hwid': '', 'vpnPay': '',
};

class Store {
  Store._(this.dir, this._file, this._secure);

  final Directory dir;
  final File _file;
  final FlutterSecureStorage _secure;
  final Map<String, dynamic> data = Map<String, dynamic>.of(kDefaults);
  String _refresh = '';

  static const _refreshKey = 'pv.refresh';

  /// Папка данных приложения (settings.json, ядро Xray, geo-файлы, обновления).
  static Future<Store> open() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'PharmShopVPN'));
    await dir.create(recursive: true);
    final s = Store._(dir, File(p.join(dir.path, 'settings.json')), const FlutterSecureStorage());
    await s._load();
    return s;
  }

  Future<void> _load() async {
    try {
      final t = jsonDecode(await _file.readAsString());
      if (t is Map) {
        for (final e in t.entries) {
          if (e.key is String) data[e.key as String] = e.value;
        }
      }
    } catch (_) {/* первый запуск */}
    if ((data['hwid'] as String?)?.isEmpty ?? true) {
      final r = Random.secure();
      data['hwid'] = List.generate(8, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      await save();
    }
    try {
      _refresh = await _secure.read(key: _refreshKey) ?? '';
    } catch (_) {
      _refresh = ''; // ключ не расшифровался — придётся войти заново
    }
  }

  dynamic get(String k) => data[k];
  String str(String k) => (data[k] ?? '').toString();
  int integer(String k) => (data[k] is num) ? (data[k] as num).toInt() : (int.tryParse(str(k)) ?? 0);
  bool flag(String k) => data[k] == true;

  Future<void> set(Map<String, dynamic> obj) async {
    data.addAll(obj);
    await save();
  }

  Future<void> save() async {
    try {
      await dir.create(recursive: true);
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
      await tmp.rename(_file.path);
    } catch (_) {/* диск недоступен — не роняем приложение */}
  }

  String get refresh => _refresh;

  Future<void> setRefresh(String v) async {
    _refresh = v;
    try {
      if (v.isEmpty) {
        await _secure.delete(key: _refreshKey);
      } else {
        await _secure.write(key: _refreshKey, value: v);
      }
    } catch (_) {/* хранилище недоступно: ключ живёт до закрытия приложения */}
  }
}
