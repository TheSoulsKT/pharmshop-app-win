// Режим TUN для Windows: tun2socks создаёт виртуальный адаптер (wintun) и отдаёт весь трафик в локальный SOCKS Xray.
// Нужны права администратора (адаптер и маршруты). Порт src/core/tun.js.
//
// Порядок запуска:
//   1. узнаём основной маршрут (шлюз и интерфейс);
//   2. до всяких изменений добавляем маршруты к IP серверов VPN через прежний шлюз, иначе трафик самого ядра уйдёт в туннель (петля);
//   3. запускаем tun2socks, ждём появления адаптера, задаём адрес, DNS и низкую метрику;
//   4. перенаправляем весь трафик двумя маршрутами 0.0.0.0/1 и 128.0.0.0/1 (основной маршрут не трогаем, поэтому откат простой);
//   5. то же для IPv6 — пакеты уходят в туннель, где ядро их блокирует (утечек мимо VPN нет).
// Все маршруты непостоянные: исчезают при перезагрузке, а маршруты через адаптер удаляются вместе с ним.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:pharmshop_vpn/services/models.dart';

const String kTunName = 'PharmVPN';
const String kTunAddr = '198.18.0.2'; // диапазон 198.18.0.0/15 зарезервирован для тестов и не встречается в обычных сетях
const String kTunMask = '255.254.0.0';
const String kTunGw = '198.18.0.1';
const String _metric = '5';

Future<String> _defaultRun(String file, List<String> args) async {
  final r = await Process.run(file, args).timeout(const Duration(seconds: 20));
  if (r.exitCode != 0) {
    final t = '${r.stderr}${r.stdout}'.trim().split(RegExp(r'\r?\n'));
    throw AppError(t.length > 3 ? t.sublist(t.length - 3).join(' ') : t.join(' '));
  }
  return '${r.stdout}';
}

void _defaultRunSync(String file, List<String> args) {
  try {
    Process.runSync(file, args);
  } catch (_) {/* уже удалено */}
}

List<String> _ps(String script) => ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', script];

// основной IPv4-маршрут с наименьшей суммарной метрикой (адаптер самого VPN не учитываем)
const _psRoute =
    r"$r = Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceAlias -ne '$kTunName' } | ForEach-Object { $m = (Get-NetIPInterface -InterfaceIndex $_.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).InterfaceMetric; [pscustomobject]@{ NextHop = $_.NextHop; InterfaceIndex = $_.InterfaceIndex; M = $_.RouteMetric + $m } } | Sort-Object M | Select-Object -First 1 NextHop, InterfaceIndex; if ($r) { $r | ConvertTo-Json -Compress }";
const _psAdapter = r"$a = Get-NetAdapter -Name '$kTunName' -ErrorAction SilentlyContinue; if ($a) { $a.ifIndex }";

String _psRouteScript() => _psRoute.replaceAll(r'$kTunName', kTunName);
String _psAdapterScript() => _psAdapter.replaceAll(r'$kTunName', kTunName);

/// Есть ли права администратора (fltmc выполняется только в таком случае).
Future<bool> isProcessAdmin() async {
  if (!Platform.isWindows) return false;
  try {
    await _defaultRun('fltmc.exe', const []);
    return true;
  } catch (_) {
    return false;
  }
}

class _Route {
  _Route.v4(this.dest, this.mask)
      : v = 4,
        prefix = '',
        idx = 0;
  _Route.v6(this.prefix, this.idx)
      : v = 6,
        dest = '',
        mask = '';
  final int v;
  final String dest, mask, prefix;
  final int idx;
}

class Tun {
  Tun({required this.dirs, void Function(String, String)? log, this.adapterWaitMs = 10000}) : log = log ?? ((_, __) {});

  final List<String> dirs;
  final void Function(String tag, String msg) log;
  final int adapterWaitMs;
  Process? _proc;
  bool _stopping = false;
  final List<_Route> _routes = [];
  final List<String> tail = [];

  /// Вызывается при завершении tun2socks.
  void Function(int code, bool expected)? onExit;

  String? binDir() {
    for (final d in dirs) {
      if (d.isNotEmpty && File(p.join(d, 'tun2socks.exe')).existsSync() && File(p.join(d, 'wintun.dll')).existsSync()) return d;
    }
    return null;
  }

  bool available() => binDir() != null;
  bool get running => _proc != null;
  String lastLines() => tail.length > 8 ? tail.sublist(tail.length - 8).join('\n') : tail.join('\n');

  /// host → IPv4. Имя нельзя резолвить внутри туннеля, поэтому находим адреса заранее.
  Future<Map<String, String>> resolveHosts(Iterable<String> hosts) async {
    final pins = <String, String>{};
    for (final h in hosts.toSet()) {
      final ip = InternetAddress.tryParse(h);
      if (ip != null && ip.type == InternetAddressType.IPv4) {
        pins[h] = h;
        continue;
      }
      if (ip != null && ip.type == InternetAddressType.IPv6) {
        throw AppError('Сервер $h имеет только IPv6-адрес: в режиме TUN такие серверы не поддерживаются');
      }
      var ips = <InternetAddress>[];
      try {
        ips = await InternetAddress.lookup(h, type: InternetAddressType.IPv4);
      } catch (_) {/* ниже понятная ошибка */}
      if (ips.isEmpty) throw AppError('Не удалось определить IPv4-адрес сервера $h. Проверьте интернет');
      pins[h] = ips.first.address;
    }
    return pins;
  }

  Future<({String gateway, int ifIndex})> _defaultRoute() async {
    final out = (await _defaultRun('powershell.exe', _ps(_psRouteScript()))).trim();
    Map? j;
    try {
      j = jsonDecode(out) as Map?;
    } catch (_) {/* пусто */}
    final idx = j?['InterfaceIndex'];
    if (j == null || idx is! int) throw AppError('Не найден основной сетевой маршрут. Проверьте подключение к интернету');
    final hop = (j['NextHop'] ?? '').toString();
    return (gateway: hop.isNotEmpty && hop != '::' ? hop : '0.0.0.0', ifIndex: idx);
  }

  Future<int> _waitAdapter(Process proc) async {
    final sw = Stopwatch()..start();
    while (sw.elapsedMilliseconds < adapterWaitMs) {
      if (!identical(_proc, proc)) {
        throw AppError('tun2socks завершился при запуске:\n${lastLines().isEmpty ? 'без вывода' : lastLines()}');
      }
      var out = '';
      try {
        out = (await _defaultRun('powershell.exe', _ps(_psAdapterScript()))).trim();
      } catch (_) {/* ещё нет */}
      final idx = int.tryParse(out) ?? 0;
      if (idx > 0) return idx;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    throw AppError('Адаптер TUN не появился за 10 секунд.\n${lastLines().isEmpty ? 'tun2socks ничего не вывел' : lastLines()}');
  }

  Future<void> _addRoute4(String dest, String mask, String gateway, String metric, int ifIndex) async {
    await _defaultRun('route.exe', ['add', dest, 'mask', mask, gateway, 'metric', metric, 'if', '$ifIndex']);
    _routes.add(_Route.v4(dest, mask));
  }

  /// [ips] — IPv4 серверов VPN, [dns] — адрес DNS для адаптера.
  Future<void> start({required int socksPort, required List<String> ips, required String dns}) async {
    if (_proc != null) await stop();
    final dir = binDir();
    if (dir == null) throw AppError('Не найдены tun2socks.exe и wintun.dll для режима TUN. Переустановите приложение');
    tail.clear();
    _routes.clear();
    _stopping = false;
    try {
      final gw = await _defaultRoute();
      log('tun', 'основной маршрут: шлюз ${gw.gateway}, интерфейс ${gw.ifIndex}');

      // 1. серверы VPN — мимо туннеля
      for (final ip in ips.toSet()) {
        await _addRoute4(ip, '255.255.255.255', gw.gateway, '1', gw.ifIndex);
      }

      // 2. адаптер
      final proc = await Process.start(
        p.join(dir, 'tun2socks.exe'),
        ['--device', 'tun://$kTunName', '--proxy', 'socks5://127.0.0.1:$socksPort', '--loglevel', 'warn'],
        workingDirectory: dir,
      );
      _proc = proc;
      void push(String d) {
        for (final l in d.split(RegExp(r'\r?\n'))) {
          if (l.trim().isEmpty) continue;
          tail.add(l.trim());
          if (tail.length > 100) tail.removeAt(0);
          log('tun2socks', l.trim());
        }
      }

      proc.stdout.transform(utf8.decoder).listen(push, onError: (_) {});
      proc.stderr.transform(utf8.decoder).listen(push, onError: (_) {});
      unawaited(proc.exitCode.then((code) {
        final expected = _stopping;
        if (identical(_proc, proc)) _proc = null;
        onExit?.call(code, expected);
      }));
      final idx = await _waitAdapter(proc);

      // 3. адрес, DNS, метрика
      await _defaultRun('netsh.exe', ['interface', 'ipv4', 'set', 'address', 'name=$kTunName', 'source=static', 'address=$kTunAddr', 'mask=$kTunMask']);
      await _defaultRun('netsh.exe', ['interface', 'ipv4', 'set', 'dnsservers', 'name=$kTunName', 'source=static', 'address=$dns', 'register=none', 'validate=no']);
      await _defaultRun('netsh.exe', ['interface', 'ipv4', 'set', 'interface', 'interface=$kTunName', 'metric=1']);

      // 4. весь IPv4-трафик в туннель
      await _addRoute4('0.0.0.0', '128.0.0.0', kTunGw, _metric, idx);
      await _addRoute4('128.0.0.0', '128.0.0.0', kTunGw, _metric, idx);

      // 5. IPv6 уходит в туннель и блокируется ядром; если система не даёт добавить маршрут, остаётся предупреждение
      for (final prefix in ['::/1', '8000::/1']) {
        try {
          await _defaultRun('netsh.exe', ['interface', 'ipv6', 'add', 'route', 'prefix=$prefix', 'interface=$idx', 'metric=$_metric', 'store=active']);
          _routes.add(_Route.v6(prefix, idx));
        } catch (e) {
          log('tun', 'IPv6-маршрут $prefix не добавлен: $e');
        }
      }
      log('tun', 'туннель поднят');
    } catch (e) {
      await stop();
      rethrow;
    }
  }

  Future<void> stop() async {
    _stopping = true;
    final routes = _routes.reversed.toList();
    _routes.clear();
    for (final r in routes) {
      try {
        if (r.v == 4) {
          await _defaultRun('route.exe', ['delete', r.dest, 'mask', r.mask]);
        } else {
          await _defaultRun('netsh.exe', ['interface', 'ipv6', 'delete', 'route', 'prefix=${r.prefix}', 'interface=${r.idx}']);
        }
      } catch (_) {/* маршрут уже исчез вместе с адаптером */}
    }
    final pr = _proc;
    if (pr != null) {
      try {
        unawaited(_defaultRun('taskkill.exe', ['/PID', '${pr.pid}', '/T', '/F']).catchError((_) => ''));
        await pr.exitCode.timeout(const Duration(seconds: 3));
      } on TimeoutException {/* добьём ниже */}
      if (identical(_proc, pr)) _proc = null;
    }
  }

  /// Синхронная очистка при выходе из приложения.
  void stopSync() {
    _stopping = true;
    final routes = _routes.reversed.toList();
    _routes.clear();
    for (final r in routes) {
      if (r.v == 4) {
        _defaultRunSync('route.exe', ['delete', r.dest, 'mask', r.mask]);
      } else {
        _defaultRunSync('netsh.exe', ['interface', 'ipv6', 'delete', 'route', 'prefix=${r.prefix}', 'interface=${r.idx}']);
      }
    }
    final pr = _proc;
    if (pr != null) _defaultRunSync('taskkill.exe', ['/PID', '${pr.pid}', '/T', '/F']);
    _proc = null;
  }
}
