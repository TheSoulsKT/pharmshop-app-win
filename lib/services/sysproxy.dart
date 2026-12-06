// Системный прокси Windows (WinINET): HKCU\...\Internet Settings. Права администратора не нужны.
// Перед включением снимается копия прежних значений; она хранится на диске, чтобы вернуть настройки,
// даже если приложение завершилось аварийно. Порт src/core/sysproxy.js.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:pharmshop_vpn/services/models.dart';

const _key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
const _names = ['ProxyEnable', 'ProxyServer', 'ProxyOverride', 'AutoConfigURL'];
const _override = 'localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;172.20.*;172.21.*;172.22.*;172.23.*;'
    '172.24.*;172.25.*;172.26.*;172.27.*;172.28.*;172.29.*;172.30.*;172.31.*;192.168.*;<local>';

class RegVal {
  const RegVal(this.type, this.data);
  final String type, data;
  Map<String, String> toJson() => {'type': type, 'data': data};
}

Future<String> _run(String file, List<String> args) async {
  final r = await Process.run(file, args, runInShell: false).timeout(const Duration(seconds: 15));
  if (r.exitCode != 0) {
    final t = '${r.stderr}'.trim();
    throw AppError(t.isEmpty ? '${r.stdout}'.trim() : t);
  }
  return '${r.stdout}';
}

Future<RegVal?> _readValue(String name) async {
  String out;
  try {
    out = await _run('reg.exe', ['query', _key, '/v', name]);
  } catch (_) {
    return null;
  }
  final m = RegExp(r'^\s*\S+\s+(REG_\w+)\s+(.*)$', multiLine: true).firstMatch(out);
  if (m == null) return null;
  return RegVal(m.group(1)!, m.group(2)!.trim());
}

String _dataFor(RegVal v) => v.type == 'REG_DWORD' ? '${int.tryParse(v.data.replaceFirst(RegExp(r'^0x', caseSensitive: false), ''), radix: 16) ?? 0}' : v.data;

Future<void> _writeValue(String name, RegVal? v) async {
  if (v == null) {
    try {
      await _run('reg.exe', ['delete', _key, '/v', name, '/f']);
    } catch (_) {/* значения не было */}
    return;
  }
  await _run('reg.exe', ['add', _key, '/v', name, '/t', v.type, '/d', _dataFor(v), '/f']);
}

const _psRefresh = '''
Add-Type -Namespace W -Name N -MemberDefinition '[DllImport("wininet.dll", SetLastError=true)] public static extern bool InternetSetOption(IntPtr h, int o, IntPtr b, int l);'
[void][W.N]::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)
[void][W.N]::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)
''';

/// Просит WinINET перечитать настройки, чтобы браузеры подхватили прокси без перезапуска.
Future<void> _notify() async {
  try {
    await _run('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', _psRefresh]);
  } catch (_) {/* не критично */}
}

class SysProxy {
  SysProxy(String dir) : backupFile = File(p.join(dir, 'sysproxy-backup.json'));

  final File backupFile;

  bool supported() => Platform.isWindows;
  bool hasBackup() => backupFile.existsSync();

  Future<void> enable(int httpPort) async {
    if (!supported()) throw AppError('Системный прокси поддерживается только в Windows');
    if (!hasBackup()) {
      final snap = <String, dynamic>{};
      for (final n in _names) {
        snap[n] = (await _readValue(n))?.toJson();
      }
      await backupFile.parent.create(recursive: true);
      await backupFile.writeAsString(jsonEncode(snap));
    }
    // PAC-скрипт имел бы приоритет над ручным прокси, поэтому на время подключения его убираем (вернём при отключении)
    await _writeValue('AutoConfigURL', null);
    await _writeValue('ProxyServer', RegVal('REG_SZ', '127.0.0.1:$httpPort'));
    await _writeValue('ProxyOverride', const RegVal('REG_SZ', _override));
    await _writeValue('ProxyEnable', const RegVal('REG_DWORD', '0x1'));
    await _notify();
  }

  RegVal? _fromSnap(Map? snap, String n) {
    final v = snap?[n];
    if (v is Map && v['type'] != null && v['data'] != null) return RegVal(v['type'].toString(), v['data'].toString());
    return null;
  }

  Map? _readSnap() {
    try {
      final j = jsonDecode(backupFile.readAsStringSync());
      return j is Map ? j : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> restore() async {
    if (!supported() || !hasBackup()) return false;
    final snap = _readSnap();
    if (snap != null) {
      for (final n in ['ProxyServer', 'ProxyOverride', 'AutoConfigURL', 'ProxyEnable']) {
        await _writeValue(n, _fromSnap(snap, n));
      }
      if (_fromSnap(snap, 'ProxyEnable') == null) await _writeValue('ProxyEnable', const RegVal('REG_DWORD', '0x0'));
    }
    try {
      backupFile.deleteSync();
    } catch (_) {/* уже удалён */}
    await _notify();
    return true;
  }

  /// Синхронное восстановление при выходе (асинхронный код на закрытии уже не выполнится).
  void restoreSync() {
    if (!supported() || !hasBackup()) return;
    final snap = _readSnap();
    void w(String n, RegVal? v) {
      try {
        if (v == null) {
          Process.runSync('reg.exe', ['delete', _key, '/v', n, '/f']);
        } else {
          Process.runSync('reg.exe', ['add', _key, '/v', n, '/t', v.type, '/d', _dataFor(v), '/f']);
        }
      } catch (_) {/* значения не было */}
    }

    if (snap != null) {
      for (final n in ['ProxyServer', 'ProxyOverride', 'AutoConfigURL', 'ProxyEnable']) {
        w(n, _fromSnap(snap, n));
      }
    }
    if (snap == null || _fromSnap(snap, 'ProxyEnable') == null) w('ProxyEnable', const RegVal('REG_DWORD', '0x0'));
    try {
      backupFile.deleteSync();
    } catch (_) {/* уже удалён */}
  }
}
