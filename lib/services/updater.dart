// Обновления из GitHub Releases (TheSoulsKT/pharmshop-app-win).
// electron-updater в Flutter нет, поэтому: проверка → скачивание установщика (sha256 из релиза, если GitHub его отдаёт) → запуск тихой установки.
// Если в релизе нет установщика (.exe) или это запуск из исходников/отладки, остаётся режим «вручную»: проверка и ссылка на релиз.
import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'package:pharmshop_vpn/services/http_util.dart';
import 'package:pharmshop_vpn/services/models.dart';

const String kRepo = 'TheSoulsKT/pharmshop-app-win';
final RegExp _releaseUrlRe = RegExp(r'^https://github\.com/TheSoulsKT/pharmshop-app-win/');

/// Аргументы тихой установки. NSIS — /S, Inno Setup — /VERYSILENT (используется Inno Setup, см. installer/setup.iss).
const List<String> kInstallerArgs = ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS'];

const bool _isRelease = bool.fromEnvironment('dart.vm.product');

/// Сравнение версий вида 1.2.3 / v1.2.3-beta: >0, если a новее b. Суффикс после «-» считается более ранним релизом.
int cmpVersion(String a, String b) {
  ({List<int> n, bool pre}) parse(String v) {
    final parts = v.trim().replaceFirst(RegExp(r'^v', caseSensitive: false), '').split('-');
    return (n: parts.first.split('.').map((x) => int.tryParse(x) ?? 0).toList(), pre: parts.length > 1 && parts[1].isNotEmpty);
  }

  final x = parse(a), y = parse(b);
  final len = x.n.length > y.n.length ? x.n.length : y.n.length;
  for (var i = 0; i < len; i++) {
    final d = (i < x.n.length ? x.n[i] : 0) - (i < y.n.length ? y.n[i] : 0);
    if (d != 0) return d;
  }
  return x.pre == y.pre ? 0 : (x.pre ? -1 : 1);
}

/// Описание релиза → короткий обычный текст (разметку и ссылки не показываем).
String plainNotes(dynamic n) {
  var s = (n ?? '').toString();
  s = s.replaceAll(RegExp(r'<[^>]*>'), '').replaceAll(RegExp(r'[#*`>_]'), '').replaceAll('\r', '').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  return s.length > 700 ? s.substring(0, 700) : s;
}

class _Asset {
  _Asset(this.name, this.url, this.sha256hex);
  final String name, url;
  final String? sha256hex;
}

class Updater {
  Updater({required String version, this.log, this.onChange}) : state = UpdateState(current: version);

  final void Function(String, String)? log;
  final void Function()? onChange;
  UpdateState state;
  _Asset? _asset;
  File? _file;
  Timer? _timer, _first;

  void _set(UpdateState s) {
    state = s;
    onChange?.call();
  }

  bool get busy => state.status == UpdateStatus.checking || state.status == UpdateStatus.downloading;

  String _short(Object e) {
    final s = (e is AppError ? e.message : e.toString()).split('\n').first;
    return s.length > 200 ? s.substring(0, 200) : s;
  }

  _Asset? _pickAsset(List assets) {
    final exes = <Map>[];
    for (final a in assets) {
      if (a is Map && RegExp(r'\.exe$', caseSensitive: false).hasMatch((a['name'] ?? '').toString())) exes.add(a);
    }
    if (exes.isEmpty) return null;
    Map? best;
    for (final a in exes) {
      final n = a['name'].toString().toLowerCase();
      if (n.contains('portable')) continue;
      if (n.contains('setup') || n.contains('install') || n.contains('nsis')) {
        best = a;
        break;
      }
      best ??= a;
    }
    if (best == null) return null;
    final digest = (best['digest'] ?? '').toString();
    return _Asset(best['name'].toString(), best['browser_download_url'].toString(), digest.startsWith('sha256:') ? digest.substring(7).toLowerCase() : null);
  }

  Future<void> check() async {
    if (busy || state.status == UpdateStatus.ready) return;
    _set(state.copyWith(status: UpdateStatus.checking, error: ''));
    try {
      final rel = await httpGetJson('https://api.github.com/repos/$kRepo/releases/latest',
          headers: const {'Accept': 'application/vnd.github+json', 'User-Agent': 'PharmShopVPN'}) as Map;
      final ver = (rel['tag_name'] ?? '').toString().replaceFirst(RegExp(r'^v', caseSensitive: false), '');
      if (ver.isNotEmpty && cmpVersion(ver, state.current) > 0) {
        final html = (rel['html_url'] ?? '').toString();
        _asset = Platform.isWindows && _isRelease ? _pickAsset(rel['assets'] is List ? rel['assets'] as List : const []) : null;
        _set(state.copyWith(
          status: UpdateStatus.available,
          version: ver,
          notes: plainNotes(rel['body']),
          url: _releaseUrlRe.hasMatch(html) ? html : 'https://github.com/$kRepo/releases/latest',
          mode: _asset != null ? 'auto' : 'manual',
          progress: 0,
        ));
      } else {
        _set(state.copyWith(status: UpdateStatus.none, version: ''));
      }
    } catch (e) {
      _set(state.copyWith(status: UpdateStatus.error, error: _short(e)));
    }
  }

  Future<void> download() async {
    final a = _asset;
    if (a == null || state.status != UpdateStatus.available) return;
    _set(state.copyWith(status: UpdateStatus.downloading, progress: 0, error: ''));
    try {
      final dest = File(p.join(Directory.systemTemp.path, 'PharmShopVPN-update', a.name));
      await httpDownload(a.url, dest, headers: const {'User-Agent': 'PharmShopVPN'}, onProgress: (f) {
        final pr = (f * 100).round();
        if (pr != state.progress) _set(state.copyWith(progress: pr));
      });
      if (a.sha256hex != null) {
        final sum = (await sha256.bind(dest.openRead()).first).toString();
        if (sum != a.sha256hex) {
          try {
            dest.deleteSync();
          } catch (_) {}
          throw AppError('Контрольная сумма обновления не совпала. Загрузка отменена.');
        }
      } else {
        log?.call('update', 'в релизе нет контрольной суммы файла, проверка пропущена');
      }
      _file = dest;
      _set(state.copyWith(status: UpdateStatus.ready, progress: 100));
    } catch (e) {
      _set(state.copyWith(status: UpdateStatus.error, error: _short(e)));
    }
  }

  /// Запускает установщик отдельным процессом. После true приложение должно закрыться само.
  Future<bool> install() async {
    final f = _file;
    if (f == null || state.status != UpdateStatus.ready || !f.existsSync()) return false;
    await Process.start(f.path, kInstallerArgs, mode: ProcessStartMode.detached);
    return true;
  }

  /// Ссылка на страницу релиза (только наш репозиторий).
  String pageUrl() => _releaseUrlRe.hasMatch(state.url) ? state.url : 'https://github.com/$kRepo/releases/latest';

  /// Периодическая проверка: через 8 с после старта и далее каждые 6 часов.
  void schedule(bool Function() enabled) {
    void run() {
      if (enabled()) check();
    }

    _first = Timer(const Duration(seconds: 8), run);
    _timer = Timer.periodic(const Duration(hours: 6), (_) => run());
  }

  void dispose() {
    _first?.cancel();
    _timer?.cancel();
  }
}
