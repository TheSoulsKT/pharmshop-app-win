// Логика установки и удаления PharmShop VPN без интерфейса.
// Установка: распаковка payload.zip → копия программы удаления → ярлыки → запись в «Приложения» (HKCU, права администратора не нужны).
// Удаление: закрыть приложение → ярлыки и реестр → файлы (и по желанию данные).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

const String kAppName = 'PharmShop VPN';
const String kAppExe = 'pharmshop_vpn.exe';
const String kSetupExe = 'pharmshop_setup.exe';
const String kVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');

const String _uninstKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\PharmShopVPN';
const String _runKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
const String _inetKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';

typedef Report = void Function(double fraction, String text);

class Args {
  Args(this.raw) {
    for (var i = 0; i < raw.length; i++) {
      final s = raw[i];
      final l = s.toLowerCase();
      if (l == '--uninstall' || l == '/uninstall') {
        uninstall = true;
      } else if (l == '--relaunched') {
        relaunched = true;
      } else if (l == '/verysilent' || l == '/silent' || l == '--silent') {
        silent = true;
      } else if (l == '--dir' && i + 1 < raw.length) {
        dir = raw[++i];
      } else if (l.startsWith('/dir=')) {
        dir = s.substring(5).replaceAll('"', '');
      }
    }
  }

  final List<String> raw;
  bool uninstall = false, relaunched = false, silent = false;
  String? dir;
}

class InstallOpts {
  InstallOpts({required this.dir, this.desktop = true, this.autostart = false});
  final String dir;
  final bool desktop, autostart;
}

String selfDir() => p.dirname(Platform.resolvedExecutable);

String defaultInstallDir() => p.join(Platform.environment['LOCALAPPDATA'] ?? r'C:\Users\Public', kAppName);

File payloadFile() => File(p.join(selfDir(), 'data', 'flutter_assets', 'assets', 'payload.zip'));

// ---------- вспомогательное ----------

Future<ProcessResult> _run(String exe, List<String> args) =>
    Process.run(exe, args, stdoutEncoding: systemEncoding, stderrEncoding: systemEncoding).timeout(const Duration(seconds: 90));

String psq(String s) => "'${s.replaceAll("'", "''")}'";

Future<String> _ps(String script) async {
  final r = await Process.run(
    'powershell.exe',
    ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', '[Console]::OutputEncoding = [Text.Encoding]::UTF8; $script'],
    stdoutEncoding: const Utf8Codec(allowMalformed: true),
    stderrEncoding: const Utf8Codec(allowMalformed: true),
  ).timeout(const Duration(seconds: 90));
  return '${r.stdout}'.trim();
}

Future<String> _readReg(String key, String name) async {
  try {
    return await _ps("(Get-ItemProperty -LiteralPath ${psq('Registry::$key')} -Name ${psq(name)} -ErrorAction SilentlyContinue).${psq(name)}");
  } catch (_) {
    return '';
  }
}

Future<String?> installedDir() async {
  final d = await _readReg(_uninstKey, 'InstallLocation');
  return d.isNotEmpty && Directory(d).existsSync() ? d : null;
}

Future<bool> hasAutostart() async => (await _readReg(_runKey, kAppName)).isNotEmpty;

Future<bool> hasDesktopShortcut() async {
  try {
    return (await _ps("Test-Path -LiteralPath (Join-Path ([Environment]::GetFolderPath('Desktop')) ${psq('$kAppName.lnk')})")).toLowerCase() == 'true';
  } catch (_) {
    return false;
  }
}

/// Окно выбора папки (системный диалог через PowerShell). null — отмена.
Future<String?> pickFolder(String start) async {
  try {
    final out = await _ps(
      'Add-Type -AssemblyName System.Windows.Forms; '
      r'$d = New-Object System.Windows.Forms.FolderBrowserDialog; '
      "\$d.Description = ${psq('Выберите папку для установки')}; "
      "\$d.SelectedPath = ${psq(start)}; "
      r"if ($d.ShowDialog() -eq 'OK') { $d.SelectedPath }",
    );
    return out.isEmpty ? null : out;
  } catch (_) {
    return null;
  }
}

/// Выбранная папка всегда оканчивается на «PharmShop VPN», чтобы удаление не затронуло чужие файлы.
String normalizeDir(String chosen) => p.basename(chosen).toLowerCase() == kAppName.toLowerCase() ? chosen : p.join(chosen, kAppName);

Future<void> killApp() async {
  try {
    await _run('taskkill.exe', ['/F', '/T', '/IM', kAppExe]); // /T заодно закроет Xray и tun2socks, запущенные приложением
  } catch (_) {/* не запущено */}
  await Future<void>.delayed(const Duration(milliseconds: 800));
}

Future<void> launchApp(String dir) async {
  await Process.start(p.join(dir, kAppExe), const [], workingDirectory: dir, mode: ProcessStartMode.detached);
}

Future<void> _rm(FileSystemEntity e) async {
  for (var i = 0; i < 6; i++) {
    try {
      if (e.existsSync()) await e.delete(recursive: true);
      return;
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
  }
}

/// Копия папки (без payload.zip): нужна для программы удаления.
Future<void> copyBundle(String from, String to) async {
  await Directory(to).create(recursive: true);
  await for (final e in Directory(from).list(recursive: true, followLinks: false)) {
    final rel = p.relative(e.path, from: from);
    if (p.basename(rel).toLowerCase() == 'payload.zip') continue;
    final dest = p.join(to, rel);
    if (e is Directory) {
      await Directory(dest).create(recursive: true);
    } else if (e is File) {
      await Directory(p.dirname(dest)).create(recursive: true);
      await e.copy(dest);
    }
  }
}

// ---------- распаковка ----------

Future<int> payloadSizeBytes() async {
  try {
    final input = InputFileStream(payloadFile().path);
    final arc = ZipDecoder().decodeBuffer(input);
    var total = 0;
    for (final f in arc.files) {
      if (f.isFile) total += f.size;
    }
    input.close();
    return total;
  } catch (_) {
    return 90 * 1024 * 1024;
  }
}

void _extractMain(List<Object> a) {
  final port = a[0] as SendPort;
  final zip = a[1] as String;
  final dest = p.normalize(a[2] as String);
  try {
    final input = InputFileStream(zip);
    final arc = ZipDecoder().decodeBuffer(input);
    final files = arc.files.where((f) => f.isFile).toList();
    var last = -1;
    for (var i = 0; i < files.length; i++) {
      final f = files[i];
      final out = p.normalize(p.join(dest, f.name.replaceAll('\\', '/')));
      if (!p.isWithin(dest, out)) continue;
      final file = File(out);
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(f.content as List<int>);
      final pc = ((i + 1) * 100) ~/ files.length;
      if (pc != last) {
        last = pc;
        port.send(pc / 100);
      }
    }
    input.close();
    port.send('ok');
  } catch (e) {
    port.send('err:$e');
  }
}

Future<void> _extract(String zip, String dest, void Function(double) onProgress) async {
  final rp = ReceivePort();
  await Isolate.spawn(_extractMain, <Object>[rp.sendPort, zip, dest]);
  await for (final m in rp) {
    if (m is double) {
      onProgress(m);
    } else if (m == 'ok') {
      rp.close();
      return;
    } else if (m is String && m.startsWith('err:')) {
      rp.close();
      throw Exception(m.substring(4));
    }
  }
}

// ---------- ярлыки и реестр ----------

Future<void> _shortcuts(String dir, {required bool desktop}) async {
  final exe = p.join(dir, kAppExe);
  final lnk = psq('$kAppName.lnk');
  var script = r'''
$w = New-Object -ComObject WScript.Shell
function mk($f) { $s = $w.CreateShortcut($f); $s.TargetPath = @EXE@; $s.WorkingDirectory = @DIR@; $s.IconLocation = @EXE@; $s.Description = @NAME@; $s.Save() }
mk (Join-Path ([Environment]::GetFolderPath('Programs')) @LNK@)
'''
      .replaceAll('@EXE@', psq(exe))
      .replaceAll('@DIR@', psq(dir))
      .replaceAll('@NAME@', psq(kAppName))
      .replaceAll('@LNK@', lnk);
  if (desktop) script += "\nmk (Join-Path ([Environment]::GetFolderPath('Desktop')) $lnk)";
  await _ps(script);
}

Future<void> _removeShortcuts() async {
  final lnk = psq('$kAppName.lnk');
  await _ps("foreach (\$k in 'Programs','Desktop') { Remove-Item -LiteralPath (Join-Path ([Environment]::GetFolderPath(\$k)) $lnk) -Force -ErrorAction SilentlyContinue }");
}

Future<void> _regAdd(String key, String name, String value, [String type = 'REG_SZ']) =>
    _run('reg.exe', ['add', key, '/v', name, '/t', type, '/d', value, '/f']);

Future<void> _setAutostart(String dir, bool on) async {
  if (on) {
    await _regAdd(_runKey, kAppName, '"${p.join(dir, kAppExe)}" --hidden'); // как у launch_at_startup в самом приложении
  } else {
    await _run('reg.exe', ['delete', _runKey, '/v', kAppName, '/f']);
  }
}

Future<void> _registerUninstall(String dir, int sizeKb) async {
  final un = p.join(dir, 'uninstall', kSetupExe);
  await _regAdd(_uninstKey, 'DisplayName', kAppName);
  await _regAdd(_uninstKey, 'DisplayVersion', kVersion);
  await _regAdd(_uninstKey, 'Publisher', 'PharmShop');
  await _regAdd(_uninstKey, 'InstallLocation', dir);
  await _regAdd(_uninstKey, 'DisplayIcon', p.join(dir, kAppExe));
  await _regAdd(_uninstKey, 'UninstallString', '"$un" --uninstall');
  await _regAdd(_uninstKey, 'NoModify', '1', 'REG_DWORD');
  await _regAdd(_uninstKey, 'NoRepair', '1', 'REG_DWORD');
  await _regAdd(_uninstKey, 'EstimatedSize', '$sizeKb', 'REG_DWORD');
}

/// Если приложение закрыли принудительно, системный прокси мог остаться на 127.0.0.1 — выключаем его.
Future<void> _resetLocalProxy() async {
  try {
    final srv = await _readReg(_inetKey, 'ProxyServer');
    if (srv.contains('127.0.0.1') || srv.contains('localhost')) {
      await _regAdd(_inetKey, 'ProxyEnable', '0', 'REG_DWORD');
    }
  } catch (_) {/* не критично */}
}

// ---------- установка и удаление ----------

Future<void> installApp(InstallOpts o, Report report) async {
  final payload = payloadFile();
  if (!payload.existsSync()) throw Exception('Не найден пакет установки. Скачайте установщик заново.');
  report(0.02, 'Закрываем приложение…');
  await killApp();
  report(0.05, 'Готовим папку…');
  await Directory(o.dir).create(recursive: true);
  await _extract(payload.path, o.dir, (f) => report(0.05 + f * 0.80, 'Копируем файлы…'));
  report(0.87, 'Добавляем программу удаления…');
  await copyBundle(selfDir(), p.join(o.dir, 'uninstall'));
  report(0.91, 'Создаём ярлыки…');
  if (o.desktop) {
    await _shortcuts(o.dir, desktop: true);
  } else {
    await _shortcuts(o.dir, desktop: false);
    await _ps("Remove-Item -LiteralPath (Join-Path ([Environment]::GetFolderPath('Desktop')) ${psq('$kAppName.lnk')}) -Force -ErrorAction SilentlyContinue");
  }
  report(0.95, 'Записываем в список приложений…');
  final size = (await payloadSizeBytes()) ~/ 1024;
  await _registerUninstall(o.dir, size);
  await _setAutostart(o.dir, o.autostart);
  report(1, 'Готово');
}

Future<void> uninstallApp(String dir, {required bool wipeData, required Report report}) async {
  report(0.03, 'Закрываем приложение…');
  await killApp();
  await _resetLocalProxy();
  report(0.08, 'Удаляем ярлыки…');
  await _removeShortcuts();
  report(0.12, 'Чистим реестр…');
  await _run('reg.exe', ['delete', _runKey, '/v', kAppName, '/f']);
  await _run('reg.exe', ['delete', _uninstKey, '/f']);

  final d = Directory(dir);
  // Папку удаляем целиком только если это точно наша установка.
  final ours = File(p.join(dir, kAppExe)).existsSync() || Directory(p.join(dir, 'uninstall')).existsSync();
  if (d.existsSync() && ours) {
    final files = d.listSync(recursive: true, followLinks: false).whereType<File>().toList();
    for (var i = 0; i < files.length; i++) {
      await _rm(files[i]);
      if (i % 8 == 0) report(0.15 + 0.7 * (i / files.length), 'Удаляем файлы…');
    }
    await _rm(d);
  }

  if (wipeData) {
    report(0.9, 'Удаляем настройки…');
    final appData = Platform.environment['APPDATA'];
    if (appData != null) {
      final company = Directory(p.join(appData, 'ru.pharmshop'));
      await _rm(Directory(p.join(company.path, 'pharmshop_vpn')));
      try {
        if (company.existsSync() && company.listSync().isEmpty) company.deleteSync();
      } catch (_) {/* не критично */}
    }
  }
  report(1, 'Готово');
}

/// Программа удаления работает из временной копии: после выхода стираем и её.
Future<void> scheduleSelfCleanup() async {
  final dir = selfDir();
  if (!p.basename(dir).startsWith('pharmshop_unins_')) return;
  try {
    await Process.start(
      'powershell.exe',
      ['-NoProfile', '-WindowStyle', 'Hidden', '-Command', "Start-Sleep -Seconds 2; Remove-Item -LiteralPath ${psq(dir)} -Recurse -Force -ErrorAction SilentlyContinue"],
      mode: ProcessStartMode.detached,
    );
  } catch (_) {/* не критично */}
}

/// Запуск из папки установки → копируем себя во временную папку и запускаемся оттуда (иначе не удалить собственные файлы).
Future<bool> relaunchFromTemp(Args a) async {
  final self = Platform.resolvedExecutable;
  final inst = a.dir ?? p.dirname(p.dirname(self));
  if (a.relaunched || !p.isWithin(inst, self)) return false;
  final tmp = Directory.systemTemp.createTempSync('pharmshop_unins_');
  await copyBundle(selfDir(), tmp.path);
  await Process.start(
    p.join(tmp.path, p.basename(self)),
    ['--uninstall', '--relaunched', '--dir', inst, if (a.silent) '/VERYSILENT'],
    mode: ProcessStartMode.detached,
  );
  return true;
}

/// Тихий режим (обновление из приложения: /VERYSILENT) — без окна.
Future<int> runSilent(Args a) async {
  try {
    final dir = a.dir ?? await installedDir() ?? defaultInstallDir();
    if (a.uninstall) {
      await uninstallApp(dir, wipeData: false, report: (_, __) {});
      await scheduleSelfCleanup();
      return 0;
    }
    final auto = await hasAutostart();
    final desk = await hasDesktopShortcut();
    await Future<void>.delayed(const Duration(seconds: 2)); // приложение, запустившее обновление, успевает выйти само
    await installApp(InstallOpts(dir: dir, desktop: desk, autostart: auto), (_, __) {});
    await launchApp(dir);
    return 0;
  } catch (_) {
    return 1;
  }
}
