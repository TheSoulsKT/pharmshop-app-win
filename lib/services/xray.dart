// Запуск и остановка xray.exe. Конфиг пишется во временный файл (в нём ключи сервера) и удаляется при остановке.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/services/ping.dart';

class Xray {
  /// [dirs] — каталоги, где ищем xray.exe; [runDir] — каталог для временных файлов.
  Xray(this.dirs, this.runDir);

  final List<String> dirs;
  final String runDir;
  Process? _proc;
  final List<String> tail = [];
  bool _stopping = false;
  File? _cfgFile;

  void Function(String line)? onLine;

  /// Вызывается при завершении процесса; expected — остановка была нашей.
  void Function(int code, bool expected)? onExit;

  static String get _exeName => Platform.isWindows ? 'xray.exe' : 'xray';

  String? binDir() {
    for (final d in dirs) {
      if (d.isNotEmpty && File(p.join(d, _exeName)).existsSync()) return d;
    }
    return null;
  }

  bool available() => binDir() != null;
  bool geoAvailable() {
    final d = binDir();
    return d != null && File(p.join(d, 'geoip.dat')).existsSync();
  }

  bool get running => _proc != null;
  String lastLines() => tail.length > 12 ? tail.sublist(tail.length - 12).join('\n') : tail.join('\n');

  void _push(String chunk) {
    for (final l in chunk.split(RegExp(r'\r?\n'))) {
      final t = l.trim();
      if (t.isEmpty) continue;
      tail.add(t);
      if (tail.length > 200) tail.removeAt(0);
      onLine?.call(t);
    }
  }

  /// Проверяет конфиг командой `xray run -test`.
  Future<void> _test(String exe, String cwd, String cfgFile, Map<String, String> env) async {
    try {
      final r = await Process.run(exe, ['run', '-test', '-config', cfgFile], workingDirectory: cwd, environment: env)
          .timeout(const Duration(seconds: 20));
      if (r.exitCode != 0) {
        final out = '${r.stdout}${r.stderr}'.trim().split(RegExp(r'\r?\n'));
        throw AppError(out.length > 6 ? out.sublist(out.length - 6).join('\n') : out.join('\n'));
      }
    } on TimeoutException {
      throw AppError('Проверка конфига не завершилась за 20 секунд');
    }
  }

  Future<void> start(String configJson, int probePort) async {
    if (_proc != null) await stop();
    final dir = binDir();
    if (dir == null) {
      throw AppError('Не найден xray.exe. Скачайте ядро в Настройках или положите его в папку resources/xray');
    }
    final exe = p.join(dir, _exeName);
    await Directory(runDir).create(recursive: true);
    final cfg = File(p.join(runDir, 'config.json'));
    _cfgFile = cfg;
    await cfg.writeAsString(configJson);
    final env = {'XRAY_LOCATION_ASSET': dir};
    tail.clear();
    try {
      await _test(exe, dir, cfg.path, env);
    } catch (e) {
      _cleanup();
      throw AppError('Ядро отклонило конфиг:\n${e is AppError ? e.message : e}');
    }
    _stopping = false;
    final proc = await Process.start(exe, ['run', '-config', cfg.path], workingDirectory: dir, environment: env);
    _proc = proc;
    proc.stdout.transform(utf8.decoder).listen(_push, onError: (_) {});
    proc.stderr.transform(utf8.decoder).listen(_push, onError: (_) {});
    unawaited(proc.exitCode.then((code) {
      final was = _stopping;
      if (identical(_proc, proc)) _proc = null;
      _cleanup();
      onExit?.call(code, was);
    }));
    // ждём, пока ядро откроет локальный порт (до 6 с)
    final sw = Stopwatch()..start();
    while (sw.elapsedMilliseconds < 6000) {
      if (!identical(_proc, proc)) {
        throw AppError('Ядро завершилось сразу после запуска:\n${lastLines().isEmpty ? 'без вывода' : lastLines()}');
      }
      if (await tcpOnce('127.0.0.1', probePort, 300) >= 0) return;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    await stop();
    throw AppError('Ядро не открыло локальный порт за 6 секунд:\n${lastLines().isEmpty ? 'без вывода' : lastLines()}');
  }

  void _cleanup() {
    try {
      _cfgFile?.deleteSync();
    } catch (_) {/* уже удалён */}
  }

  Future<void> stop() async {
    final pr = _proc;
    if (pr == null) {
      _cleanup();
      return;
    }
    _stopping = true;
    try {
      if (Platform.isWindows) {
        await Process.run('taskkill', ['/PID', '${pr.pid}', '/T', '/F']);
      } else {
        pr.kill(ProcessSignal.sigterm);
      }
    } catch (_) {/* уже завершён */}
    try {
      await pr.exitCode.timeout(const Duration(seconds: 3));
    } on TimeoutException {
      pr.kill(ProcessSignal.sigkill);
    }
  }

  /// Остановка на выходе из приложения (без ожидания).
  void stopSync() {
    final pr = _proc;
    if (pr != null) {
      _stopping = true;
      try {
        if (Platform.isWindows) {
          Process.runSync('taskkill', ['/PID', '${pr.pid}', '/T', '/F']);
        } else {
          pr.kill(ProcessSignal.sigkill);
        }
      } catch (_) {/* уже завершён */}
    }
    _cleanup();
  }
}
