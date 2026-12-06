// Докачка недостающих компонентов в папку данных приложения: ядро Xray (+ geoip/geosite), tun2socks и wintun.dll.
// Источники: официальные релизы XTLS/Xray-core, xjasonlyu/tun2socks и wintun.net.
// Целостность: sha256 архива Xray сверяется с .dgst релиза; wintun.dll принимается только с цифровой подписью WireGuard.
// Порт src/core/fetchcore.js. Zip распаковывается пакетом archive (tar.exe не нужен).
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'package:pharmshop_vpn/services/http_util.dart';
import 'package:pharmshop_vpn/services/models.dart';

const _wintunUrl = 'https://www.wintun.net/builds/wintun-0.14.1.zip';
const _ghHeaders = {'User-Agent': 'PharmShopVPN', 'Accept': 'application/vnd.github+json'};

/// Проверка подписи wintun.dll через PowerShell: нужна подпись WireGuard.
Future<bool> _defaultVerifySig(String dll) async {
  final esc = dll.replaceAll("'", "''");
  final r = await Process.run('powershell.exe', [
    '-NoProfile',
    '-Command',
    "\$s = Get-AuthenticodeSignature -LiteralPath '$esc'; \"\$(\$s.Status)|\$(\$s.SignerCertificate.Subject)\"",
  ]).timeout(const Duration(seconds: 120));
  if (r.exitCode != 0) throw AppError('${r.stderr}'.trim().split('\n').first);
  final parts = '${r.stdout}'.trim().split('|');
  return parts.first == 'Valid' && RegExp('WireGuard', caseSensitive: false).hasMatch(parts.length > 1 ? parts[1] : '');
}

Archive _unzip(List<int> bytes) => ZipDecoder().decodeBytes(bytes);

ArchiveFile? _find(Archive a, bool Function(String name) test) {
  for (final f in a) {
    if (f.isFile && test(f.name.replaceAll('\\', '/'))) return f;
  }
  return null;
}

Future<void> _writeFile(File dest, ArchiveFile f) async {
  await dest.parent.create(recursive: true);
  await dest.writeAsBytes(f.content as List<int>);
}

/// Скачивает только то, чего нет. Ошибка Xray фатальна, ошибка TUN-компонентов — нет (вернётся в notes).
Future<List<String>> ensureCore({
  required Directory dir,
  required bool needXray,
  required bool needTun,
  void Function(String)? onStep,
  void Function(String, String)? log,
  Future<List<int>> Function(String url)? get,
  Future<dynamic> Function(String url)? getJson,
  Future<bool> Function(String dll)? verifySig,
}) async {
  void step(String t) => onStep?.call(t);
  void lg(String m) => log?.call('core', m);
  final getB = get ?? (String u) => httpGetBytes(u, headers: _ghHeaders);
  final getJ = getJson ?? (String u) => httpGetJson(u, headers: _ghHeaders);
  final verify = verifySig ?? _defaultVerifySig;
  bool has(String f) => File(p.join(dir.path, f)).existsSync();
  final notes = <String>[];
  await dir.create(recursive: true);

  // ---- Xray ----
  if (needXray && !(has('xray.exe') && has('geoip.dat') && has('geosite.dat'))) {
    step('Ядро Xray: поиск последней версии…');
    final rel = await getJ('https://api.github.com/repos/XTLS/Xray-core/releases/latest') as Map;
    final tag = rel['tag_name'].toString();
    final base = 'https://github.com/XTLS/Xray-core/releases/download/$tag';
    step('Ядро Xray $tag: загрузка…');
    final zip = await getB('$base/Xray-windows-64.zip');
    final sum = sha256.convert(zip).toString();
    RegExpMatch? dgst;
    try {
      dgst = RegExp(r'^\s*SHA2?-?256\s*=\s*([0-9a-f]{64})', caseSensitive: false, multiLine: true)
          .firstMatch(utf8.decode(await getB('$base/Xray-windows-64.zip.dgst')));
    } catch (_) {
      lg('.dgst недоступен, проверка по нему пропущена');
    }
    if (dgst != null && dgst.group(1)!.toLowerCase() != sum) {
      throw AppError('Контрольная сумма ядра не совпала с релизом. Загрузка отменена.');
    }
    step('Ядро Xray: распаковка…');
    final arc = _unzip(zip);
    for (final name in ['xray.exe', 'geoip.dat', 'geosite.dat']) {
      final f = _find(arc, (n) => n == name);
      if (f == null) throw AppError('В архиве ядра нет $name');
      await _writeFile(File(p.join(dir.path, name)), f);
    }
    lg('Xray $tag установлен');
  }

  // ---- TUN: tun2socks и wintun ----
  if (needTun) {
    try {
      if (!has('tun2socks.exe')) {
        step('tun2socks: загрузка…');
        final rel = await getJ('https://api.github.com/repos/xjasonlyu/tun2socks/releases/latest') as Map;
        final assets = rel['assets'] is List ? rel['assets'] as List : const [];
        Map? a;
        for (final x in assets) {
          if (x is Map && x['name'] == 'tun2socks-windows-amd64.zip') a = x;
        }
        if (a == null) throw AppError('в релизе нет tun2socks-windows-amd64.zip');
        final arc = _unzip(await getB(a['browser_download_url'].toString()));
        final exe = _find(arc, (n) => RegExp(r'\.exe$', caseSensitive: false).hasMatch(n));
        if (exe == null) throw AppError('в архиве нет exe');
        await _writeFile(File(p.join(dir.path, 'tun2socks.exe')), exe);
        lg('tun2socks ${rel['tag_name']} установлен');
      }
      if (!has('wintun.dll')) {
        step('wintun: загрузка…');
        final arc = _unzip(await getB(_wintunUrl));
        final dll = _find(arc, (n) => n.endsWith('wintun/bin/amd64/wintun.dll'));
        if (dll == null) throw AppError('в архиве нет wintun.dll');
        final tmp = File(p.join(dir.path, 'wintun.dll.tmp'));
        await _writeFile(tmp, dll);
        bool ok;
        try {
          ok = await verify(tmp.path);
        } catch (_) {
          ok = false;
        }
        if (!ok) {
          try {
            tmp.deleteSync();
          } catch (_) {}
          throw AppError('подпись wintun.dll не прошла проверку');
        }
        await tmp.rename(p.join(dir.path, 'wintun.dll'));
        lg('wintun.dll установлен (подпись WireGuard проверена)');
      }
    } catch (e) {
      final m = e is AppError ? e.message : e.toString();
      notes.add('TUN: $m');
      lg('TUN-компоненты: $m');
    }
  }
  return notes;
}
