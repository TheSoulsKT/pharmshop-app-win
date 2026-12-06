// Общий HTTP-клиент на dart:io: ответ целиком, заголовки в нижнем регистре, без автоматических редиректов.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pharmshop_vpn/services/models.dart';

/// Сбой сети (таймаут, обрыв, нет связи). Ответы сервера с кодом ошибки сюда не попадают.
class NetError extends AppError {
  NetError(super.message, {this.timeout = false});
  final bool timeout;
}

class HttpResp {
  HttpResp(this.code, this.text, this.cookies, this.headers);
  final int code;
  final String text;
  final List<String> cookies;

  /// Имена заголовков в нижнем регистре; повторяющиеся значения склеены через «, ».
  final Map<String, String> headers;
}

Future<HttpResp> httpRequest({
  String method = 'GET',
  required String url,
  Map<String, String> headers = const {},
  Object? body, // String или List<int>
  Duration timeout = const Duration(seconds: 20),
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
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
    throw NetError('Ошибка защищённого соединения: ${e.message}');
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
