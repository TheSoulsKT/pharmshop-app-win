// Общий HTTP-клиент на dart:io: ответ целиком, заголовки в нижнем регистре, без автоматических редиректов.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pharmshop_vpn/services/models.dart';

/// Сбой сети (таймаут, обрыв, нет связи). Ответы сервера с кодом ошибки сюда не попадают.
class NetError extends AppError {
  NetError(super.message, {this.timeout = false, this.handshake = false});
  final bool timeout;

  /// Не удалось установить TLS-соединение (обрыв при рукопожатии: чаще всего блокировка провайдером).
  final bool handshake;
}

/// Прокси для запросов к нашему API в формате findProxy («PROXY 127.0.0.1:10809») или пустая строка — напрямую.
/// Контроллер отдаёт прокси, когда VPN включён в режиме системного прокси: так кабинет и тарифы доступны, даже если провайдер режет прямое соединение.
String Function()? httpProxyProvider;

class HttpResp {
  HttpResp(this.code, this.text, this.cookies, this.headers);
  final int code;
  final String text;
  final List<String> cookies;

  /// Имена заголовков в нижнем регистре; повторяющиеся значения склеены через «, ».
  final Map<String, String> headers;
}

/// Запрос с повторами: обрыв TLS-рукопожатия чаще всего временный. Через прокси VPN (если включён) пробуем в первую очередь.
/// POST повторяем только при обрыве рукопожатия: запрос тогда ещё не отправлен, дубля не будет.
Future<HttpResp> httpRequest({
  String method = 'GET',
  required String url,
  Map<String, String> headers = const {},
  Object? body,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final proxy = httpProxyProvider?.call() ?? '';
  final plan = <String>[if (proxy.isNotEmpty) proxy, '', ''];
  NetError? last;
  for (var i = 0; i < plan.length; i++) {
    try {
      return await _requestOnce(method: method, url: url, headers: headers, body: body, timeout: timeout, proxy: plan[i]);
    } on NetError catch (e) {
      last = e;
      final retry = e.handshake || (method == 'GET' && !e.timeout);
      if (!retry || i == plan.length - 1) rethrow;
      await Future<void>.delayed(Duration(milliseconds: 500 * (i + 1)));
    }
  }
  throw last!;
}

Future<HttpResp> _requestOnce({
  String method = 'GET',
  String proxy = '',
  required String url,
  Map<String, String> headers = const {},
  Object? body, // String или List<int>
  Duration timeout = const Duration(seconds: 20),
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  if (proxy.isNotEmpty) client.findProxy = (_) => proxy;
  try {
    final req = await client.openUrl(method, Uri.parse(url)).timeout(timeout);
    req.followRedirects = false;
    headers.forEach((k, v) => req.headers.set(k, v));
    List<int>? bytes;
    if (body is String) {
      bytes = utf8.encode(body);
    } else if (body is List<int>) {
      bytes = body;
    }
    if (bytes != null) {
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final res = await req.close().timeout(timeout);
    final bb = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(timeout)) {
      bb.add(chunk);
    }
    final hs = <String, String>{};
    res.headers.forEach((name, values) => hs[name.toLowerCase()] = values.join(', '));
    final cookies = List<String>.from(res.headers[HttpHeaders.setCookieHeader] ?? const <String>[]);
    return HttpResp(res.statusCode, utf8.decode(bb.takeBytes(), allowMalformed: true), cookies, hs);
  } on TimeoutException {
    throw NetError('Превышено время ожидания ответа', timeout: true);
  } on SocketException catch (e) {
    throw NetError('Нет связи с сервером: ${e.message}');
  } on HandshakeException catch (e) {
    throw NetError('Не удалось установить защищённое соединение (${e.message}). Похоже, провайдер блокирует адрес сервиса: включите VPN по ключу или смените сеть и повторите.', handshake: true);
  } on HttpException catch (e) {
    throw NetError('Ошибка соединения: ${e.message}');
  } finally {
    client.close(force: true);
  }
}

/// Скачивает файл в [dest] с отчётом о прогрессе (0..1). Редиректы — до 6.
Future<void> httpDownload(
  String url,
  File dest, {
  Map<String, String> headers = const {},
  void Function(double)? onProgress,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    var u = Uri.parse(url);
    for (var i = 0; i < 6; i++) {
      final req = await client.getUrl(u).timeout(timeout);
      req.followRedirects = false;
      headers.forEach((k, v) => req.headers.set(k, v));
      final res = await req.close().timeout(timeout);
      if ([301, 302, 303, 307, 308].contains(res.statusCode) && res.headers.value('location') != null) {
        await res.drain<void>();
        u = u.resolve(res.headers.value('location')!);
        continue;
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        await res.drain<void>();
        throw AppError('Не удалось скачать файл (HTTP ${res.statusCode})');
      }
      await dest.parent.create(recursive: true);
      final sink = dest.openWrite();
      final total = res.contentLength;
      var got = 0;
      try {
        await for (final chunk in res.timeout(timeout)) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) onProgress?.call(got / total);
        }
      } finally {
        await sink.close();
      }
      return;
    }
    throw AppError('Слишком много перенаправлений');
  } on TimeoutException {
    throw NetError('Превышено время ожидания ответа', timeout: true);
  } on SocketException catch (e) {
    throw NetError('Нет связи с сервером: ${e.message}');
  } on HandshakeException catch (e) {
    throw NetError('Ошибка защищённого соединения: ${e.message}');
  } finally {
    client.close(force: true);
  }
}

/// GET с ручными редиректами (до 6): тело ответа как байты. Для загрузки архивов.
Future<List<int>> httpGetBytes(
  String url, {
  Map<String, String> headers = const {},
  Duration timeout = const Duration(seconds: 120),
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    var u = Uri.parse(url);
    for (var i = 0; i < 6; i++) {
      final req = await client.getUrl(u).timeout(const Duration(seconds: 30));
      req.followRedirects = false;
      headers.forEach((k, v) => req.headers.set(k, v));
      final res = await req.close().timeout(const Duration(seconds: 30));
      final loc = res.headers.value('location');
      if ([301, 302, 303, 307, 308].contains(res.statusCode) && loc != null) {
        await res.drain<void>();
        u = u.resolve(loc);
        continue;
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        await res.drain<void>();
        throw AppError('${u.host}: ответ ${res.statusCode}');
      }
      final bb = BytesBuilder(copy: false);
      await for (final c in res.timeout(timeout)) {
        bb.add(c);
      }
      return bb.takeBytes();
    }
    throw AppError('Слишком много перенаправлений');
  } on TimeoutException {
    throw NetError('Превышено время ожидания ответа', timeout: true);
  } on SocketException catch (e) {
    throw NetError('Нет связи с сервером: ${e.message}');
  } on HandshakeException catch (e) {
    throw NetError('Ошибка защищённого соединения: ${e.message}');
  } finally {
    client.close(force: true);
  }
}

/// GET JSON (GitHub API и т. п.).
Future<dynamic> httpGetJson(String url, {Map<String, String> headers = const {}}) async {
  final b = await httpGetBytes(url, headers: headers, timeout: const Duration(seconds: 30));
  return jsonDecode(utf8.decode(b));
}
