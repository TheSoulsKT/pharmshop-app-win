import 'dart:io';

/// Одно TCP-соединение, мс. -1 — не ответил.
Future<int> tcpOnce(String host, int port, int timeoutMs) async {
  final sw = Stopwatch()..start();
  try {
    final s = await Socket.connect(host, port, timeout: Duration(milliseconds: timeoutMs));
    final ms = sw.elapsedMilliseconds;
    s.destroy();
    return ms;
  } catch (_) {
    return -1;
  }
}

/// Лучшее из трёх TCP-соединений, мс. -1 — сервер не ответил.
Future<int> pingHost(String host, int port) async {
  var best = -1;
  for (var i = 0; i < 3; i++) {
    final v = await tcpOnce(host, port, 2000);
    if (v < 0) {
      if (best < 0) return -1;
      continue;
    }
    best = best < 0 ? v : (v < best ? v : best);
  }
  return best;
}
