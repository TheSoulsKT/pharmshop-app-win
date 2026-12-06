// Проверка пинга и скорости (порт src/core/speed.js).
// Пинг — время ответа на пустой запрос (6 замеров, медиана; дрожание — средняя разница соседних замеров).
// Скорость — скачивание и отдача через speed.cloudflare.com (публичный сервис Cloudflare для таких тестов).
// Электрон брал системный прокси Windows; здесь прокси задаётся явно ([proxyPort] > 0 — через локальный HTTP-вход Xray).
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:pharmshop_vpn/services/models.dart';

const _vpnUrl = 'https://pvpn.vitrinka.net/';
const _netUrl = 'https://speed.cloudflare.com/__down?bytes=0';
const _downUrl = 'https://speed.cloudflare.com/__down?bytes=25000000';
const _upUrl = 'https://speed.cloudflare.com/__up';
const kDownSeconds = 8;
const kUpSeconds = 6;

double mbps(num bytes, num ms) => ms <= 0 ? 0 : bytes * 8 / 1e6 / (ms / 1000);

class PingSummary {
  PingSummary(this.ping, this.jitter);
  final int ping, jitter;
}

/// Медиана и дрожание по списку замеров (мс). null, если удачных замеров меньше трёх.
PingSummary? summarize(List<double> times) {
  if (times.length < 3) return null;
  final sorted = List<double>.of(times)..sort();
  var j = 0.0;
  for (var i = 1; i < times.length; i++) {
    j += (times[i] - times[i - 1]).abs();
  }
  return PingSummary(sorted[sorted.length ~/ 2].round(), (j / (times.length - 1)).round());
}

/// Остановка теста.
class SpeedCtl {
  bool aborted = false;
  final List<void Function()> _listeners = [];
  void abort() {
    if (aborted) return;
    aborted = true;
    for (final l in List.of(_listeners)) {
      l();
    }
  }

  void onAbort(void Function() f) => _listeners.add(f);
  void removeAbort(void Function() f) => _listeners.remove(f);
}

HttpClient _client(int proxyPort) {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  c.findProxy = (_) => proxyPort > 0 ? 'PROXY 127.0.0.1:$proxyPort' : 'DIRECT';
  return c;
}

Future<PingSummary?> _pingUrl(int proxyPort, String url, SpeedCtl ctl) async {
  final times = <double>[];
  final client = _client(proxyPort);
  try {
    for (var i = 0; i < 6; i++) {
      if (ctl.aborted) return null;
      final sw = Stopwatch()..start();
      try {
        final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 4));
        req.headers.set('cache-control', 'no-store');
        final res = await req.close().timeout(const Duration(seconds: 4));
        await res.drain<void>().timeout(const Duration(seconds: 4));
        times.add(sw.elapsedMicroseconds / 1000);
      } catch (_) {/* этот замер не удался — пропускаем */}
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  } finally {
    client.close(force: true);
  }
  return summarize(times);
}

/// Несколько потоков качают или отдают данные, пока не выйдет время. Возвращает Мбит/с (-1 — не вышло).
Future<double> _transfer(
  int seconds,
  int threads,
  SpeedCtl ctl,
  void Function(double) report,
  Future<void> Function(bool Function() stopped, void Function(int) add, HttpClient client) work,
  int proxyPort,
) async {
  var total = 0;
  var stop = ctl.aborted;
  final sw = Stopwatch()..start();
  final client = _client(proxyPort);
  void abort() {
    stop = true;
    client.close(force: true);
  }

  ctl.onAbort(abort);
  final timer = Timer(Duration(seconds: seconds), abort);
  final tick = Timer.periodic(const Duration(milliseconds: 300), (_) => report(mbps(total, sw.elapsedMilliseconds)));
  try {
    await Future.wait(List.generate(threads, (_) => work(() => stop, (n) => total += n, client).catchError((_) {})));
  } finally {
    timer.cancel();
    tick.cancel();
    ctl.removeAbort(abort);
    client.close(force: true);
  }
  if (ctl.aborted) return -1;
  final v = mbps(total, sw.elapsedMilliseconds);
  return total > 0 ? v : -1;
}

/// Запуск теста. onUpdate(result, stage) вызывается по мере готовности. Результат: -1 — не удалось.
Future<SpeedResult> runSpeedTest(SpeedCtl ctl, void Function(SpeedResult, String) onUpdate, {int proxyPort = 0}) async {
  var vpnPing = -1, vpnJitter = -1, netPing = -1, netJitter = -1;
  var down = -1.0, up = -1.0;
  SpeedResult cur() => SpeedResult(vpnPing: vpnPing, vpnJitter: vpnJitter, netPing: netPing, netJitter: netJitter, down: down, up: up);
  void upd(String stage) => onUpdate(cur(), stage);

  upd('Пинг до сайта VPN…');
  final a = await _pingUrl(proxyPort, _vpnUrl, ctl);
  if (a != null) {
    vpnPing = a.ping;
    vpnJitter = a.jitter;
  }
  upd('Пинг до интернета…');
  final b = await _pingUrl(proxyPort, _netUrl, ctl);
  if (b != null) {
    netPing = b.ping;
    netJitter = b.jitter;
  }

  upd('Скачивание…');
  down = await _transfer(kDownSeconds, 4, ctl, (v) {
    down = v;
    upd('Скачивание…');
  }, (stopped, add, client) async {
    while (!stopped()) {
      final req = await client.getUrl(Uri.parse(_downUrl));
      req.headers.set('cache-control', 'no-store');
      final res = await req.close();
      await for (final c in res) {
        add(c.length);
        if (stopped()) break;
      }
    }
  }, proxyPort);
  upd('Отдача…');
  final chunk = Uint8List.fromList(List.filled(1024 * 1024, 0x61));
  up = await _transfer(kUpSeconds, 3, ctl, (v) {
    up = v;
    upd('Отдача…');
  }, (stopped, add, client) async {
    while (!stopped()) {
      final req = await client.postUrl(Uri.parse(_upUrl));
      req.headers.set('content-type', 'application/octet-stream');
      req.headers.set('cache-control', 'no-store');
      req.contentLength = chunk.length;
      req.add(chunk);
      final res = await req.close();
      await res.drain<void>();
      add(chunk.length);
    }
  }, proxyPort);
  upd('');
  return cur();
}
