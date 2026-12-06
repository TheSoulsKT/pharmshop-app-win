// Личный кабинет VPN (pvpn.vitrinka.net): вход, подписки, оплата. Порт src/core/api.js.
// Короткий токен живёт только в памяти, долгий ключ входа лежит в Store.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'package:pharmshop_vpn/services/http_util.dart';
import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/services/store.dart';
import 'package:pharmshop_vpn/services/sub.dart';

const String kBase = 'https://pvpn.vitrinka.net';
const String kAuth = '/api/client/web';

/// Панель выбирает формат ответа по User-Agent; браузерный даёт веб-страницу, поэтому у нас свой.
const String kSubUa = 'PharmShopVPN/1.0 (Windows; Xray-core)';
const String _apiUa = 'PharmShopApp/1.0';

class AuthException extends AppError {
  AuthException(super.message);
}

class ApiFail extends AppError {
  ApiFail(super.message, {this.captcha = false});
  final bool captcha;
}

class SubDownload {
  SubDownload(this.text, this.headers);
  final String text;
  final Map<String, String> headers;
}

class LoadedServers {
  LoadedServers(this.list, this.fromCache, this.meta);
  final List<Srv> list;
  final bool fromCache;
  final SubMeta? meta;
}

String _enc(Object v) => Uri.encodeComponent(v.toString());

class VpnApi {
  VpnApi(this.store, [void Function(String, String)? log]) : log = log ?? ((_, __) {});

  final Store store;
  final void Function(String tag, String msg) log;
  String token = '';
  int tokenExp = 0;
  Future<void>? _refreshing;

  int get _now => DateTime.now().millisecondsSinceEpoch;

  Future<HttpResp> raw(String method, String path, String? body, String? bearer, String? cookie, [String? referer]) {
    final headers = <String, String>{
      'Accept': 'application/json',
      'User-Agent': _apiUa,
      'Origin': kBase,
      'Referer': referer ?? '$kBase/app/plans',
    };
    if (bearer != null && bearer.isNotEmpty) headers['Authorization'] = 'Bearer $bearer';
    if (cookie != null && cookie.isNotEmpty) headers['Cookie'] = 'client_refresh=$cookie';
    if (body != null) headers['Content-Type'] = 'application/json';
    return httpRequest(method: method, url: kBase + path, headers: headers, body: body);
  }

  static String errOf(HttpResp r) {
    final t = r.text.trim();
    if (t.startsWith('{')) {
      try {
        final j = jsonDecode(t) as Map;
        for (final k in ['detail', 'error', 'message']) {
          if (j[k] != null) {
            final s = j[k] is String ? j[k] as String : jsonEncode(j[k]);
            return 'HTTP ${r.code}: ${s.length > 200 ? s.substring(0, 200) : s}';
          }
        }
      } catch (_) {/* не JSON */}
    }
    return 'HTTP ${r.code}';
  }

  static ApiFail failOf(HttpResp r, String path) {
    if (r.code == 429) return ApiFail('Слишком много попыток. Подождите немного.');
    var code = '', reason = '', msg = '';
    try {
      final j = jsonDecode(r.text.trim()) as Map;
      code = (j['code'] ?? '').toString();
      final ctx = j['context'];
      reason = ctx is Map ? (ctx['reason'] ?? '').toString() : '';
      for (final k in ['message', 'detail', 'error']) {
        if (j[k] is String && (j[k] as String).isNotEmpty) {
          msg = j[k] as String;
          break;
        }
      }
    } catch (_) {/* не JSON */}
    if (code == 'app.captcha') {
      final t = reason == 'captcha_replay'
          ? 'Проверка устарела. Попробуйте ещё раз.'
          : reason == 'captcha_missing'
              ? 'Проверка ещё не завершилась. Подождите секунду и повторите.'
              : 'Проверка не пройдена. Попробуйте ещё раз.';
      return ApiFail(t, captcha: true);
    }
    if (r.code == 404 || r.code == 405) return ApiFail('Сервер не знает адрес $path (HTTP ${r.code})');
    return ApiFail(msg.isNotEmpty ? '${msg.length > 200 ? msg.substring(0, 200) : msg} (HTTP ${r.code})' : 'Ошибка сервера (HTTP ${r.code})');
  }

  // ---------- сессия ----------

  bool loggedIn() => store.refresh.isNotEmpty || (token.isNotEmpty && _now < tokenExp);

  Future<void> logout() async {
    token = '';
    tokenExp = 0;
    await store.setRefresh('');
    await store.set({'subUrl': '', 'subRaw': '', 'subAt': 0, 'server': '', 'vpnPay': ''});
  }

  Future<void> saveSession(dynamic j, List<String> cookies) async {
    final s = (j is Map && j['session'] is Map) ? j['session'] as Map : j as Map;
    if (s['access_token'] == null || s['access_token'].toString().isEmpty) throw AppError('Сервер не вернул токен');
    token = s['access_token'].toString();
    final ex = num.tryParse((s['expires_in'] ?? '').toString())?.toInt() ?? 0;
    tokenExp = _now + (ex > 0 ? ex : 3600) * 1000;
    for (final ck in cookies) {
      if (ck.startsWith('client_refresh=')) {
        final v = ck.substring('client_refresh='.length).split(';')[0].trim();
        if (v.isNotEmpty) await store.setRefresh(v);
      }
    }
  }

  /// Продлевает токен по ключу входа. Метод запроса у сайта не известен — пробуем по очереди, как в Android-версии.
  Future<void> refreshToken() async {
    final rc = store.refresh;
    if (rc.isEmpty) throw AuthException('Нужно войти заново');
    var last = 0, denied = 0, other = 0;
    for (final (m, b) in <(String, String?)>[('POST', null), ('POST', '{}'), ('GET', null)]) {
      final r = await raw(m, '$kAuth/auth/refresh', b, null, rc);
      if (r.code >= 200 && r.code < 300) {
        await saveSession(jsonDecode(r.text), r.cookies);
        return;
      }
      last = r.code;
      final panelDenied = r.code == 401 || (r.code == 403 && r.text.trimLeft().startsWith('{'));
      if (panelDenied) {
        denied++;
      } else if (r.code != 404 && r.code != 405) {
        other++;
      }
    }
    if (denied > 0 && other == 0) {
      await logout();
      throw AuthException('Сессия истекла, войдите заново');
    }
    throw AppError(last == 403
        ? 'Доступ к серверу VPN временно закрыт (код 403). Попробуйте позже'
        : 'Не удалось продлить сессию (код $last)');
  }

  Future<String> ensureToken() async {
    if (token.isNotEmpty && _now < tokenExp - 60000) return token;
    _refreshing ??= refreshToken().whenComplete(() => _refreshing = null);
    await _refreshing;
    return token;
  }

  Future<String> authed(String method, String path, [String? body]) async {
    var r = await raw(method, path, body, await ensureToken(), null);
    if (r.code == 401) {
      tokenExp = 0;
      r = await raw(method, path, body, await ensureToken(), null);
      if (r.code == 401) {
        await logout();
        throw AuthException('Сессия истекла, войдите заново');
      }
    }
    if (r.code < 200 || r.code >= 300) throw AppError(errOf(r));
    return r.text;
  }

  Future<dynamic> _j(String method, String path, [String? body]) async => jsonDecode(await authed(method, path, body));

  // ---------- вход через Telegram ----------

  /// { poll_id, bot_url, number, expires_in }
  Future<Map<String, dynamic>> startTelegramLogin() async {
    final r = await raw('POST', '$kAuth/telegram-login', jsonEncode({'slug': null}), null, null);
    if (r.code < 200 || r.code >= 300) throw AppError(errOf(r));
    return Map<String, dynamic>.from(jsonDecode(r.text) as Map);
  }

  /// "pending" | "confirmed" | другое состояние (например, истёк срок).
  Future<String> pollTelegramLogin(String pollId) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(pollId)) throw AppError('Неверный идентификатор входа');
    final r = await raw('GET', '$kAuth/telegram-login/$pollId', null, null, null);
    if (r.code < 200 || r.code >= 300) throw AppError(errOf(r));
    final j = jsonDecode(r.text) as Map;
    if (j['state'] == 'confirmed') await saveSession(j, r.cookies);
    return (j['state'] ?? '').toString();
  }

  // ---------- вход по почте ----------

  Future<HttpResp> _authPost(String path, Map<String, dynamic> bodyObj, String referer, bool withCaptcha) async {
    if (withCaptcha) {
      final cap = await solveCaptcha(referer);
      if (cap.isNotEmpty) bodyObj['captcha'] = cap;
    }
    final r = await raw('POST', path, jsonEncode(bodyObj), null, null, referer);
    if (r.code < 200 || r.code >= 300) {
      log('vpn', '$path → HTTP ${r.code}');
      throw failOf(r, path);
    }
    return r;
  }

  Future<void> loginEmail(String email, String password) async {
    const ref = '$kBase/login';
    HttpResp r;
    try {
      r = await _authPost('$kAuth/auth/login', {'email': email, 'password': password}, ref, false);
    } on ApiFail catch (e) {
      if (!e.captcha) rethrow;
      r = await _authPost('$kAuth/auth/login', {'email': email, 'password': password}, ref, true);
    }
    await saveSession(jsonDecode(r.text), r.cookies);
  }

  // Адреса регистрации и сброса пароля выведены по адресам входа (как в VpnApi.kt). Если сервер ответит 404/405, ошибка покажет путь.
  Future<void> registerRequest(String email, String password) async {
    await _authPost('$kAuth/auth/register/request', {'email': email, 'password': password, 'slug': null}, '$kBase/register', true);
  }

  Future<void> registerConfirm(String email, String code, String password) async {
    final r = await _authPost(
        '$kAuth/auth/register/confirm', {'email': email, 'code': code, 'password': password, 'slug': null}, '$kBase/register', false);
    await saveSession(jsonDecode(r.text), r.cookies);
  }

  Future<void> resetRequest(String email) async {
    await _authPost('$kAuth/auth/password/reset/request', {'email': email}, '$kBase/reset', true);
  }

  /// true — сайт сразу вошёл в аккаунт (токен сохранён), false — нужно войти с новым паролем.
  Future<bool> resetConfirm(String email, String code, String newPassword) async {
    final r = await _authPost(
        '$kAuth/auth/password/reset/confirm', {'email': email, 'code': code, 'new_password': newPassword}, '$kBase/reset', false);
    dynamic j;
    try {
      j = jsonDecode(r.text);
    } catch (_) {
      return false;
    }
    if (j is! Map) return false;
    final s = j['session'] is Map ? j['session'] as Map : j;
    if (s['access_token'] == null || s['access_token'].toString().isEmpty) return false;
    await saveSession(j, r.cookies);
    return true;
  }

  /// Капча сайта (ALTCHA, подбор по PBKDF2). Пустая строка — капча выключена. Каждая капча одноразовая.
  Future<String> solveCaptcha(String referer) async {
    final r = await raw('GET', '/api/captcha/challenge', null, null, null, referer);
    if (r.code < 200 || r.code >= 300) throw failOf(r, '/api/captcha/challenge');
    return solveChallengeText(r.text);
  }

  // ---------- подписки ----------

  Future<List<Map<String, dynamic>>> subscriptions() async {
    final j = await _j('GET', '/api/client/me/subscriptions');
    if (j is! List) return [];
    final subs = j.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    await syncUrl(subs);
    return subs;
  }

  /// id подписки в адресах API. Поле в ответе называется по-разному — берём первое найденное.
  static String subId(Map<String, dynamic>? s) {
    if (s == null) return '';
    for (final k in ['id', 'uuid', 'subscription_id', 'subscription_uuid']) {
      final v = s[k];
      if (v != null && v.toString().isNotEmpty && v.toString() != 'null') return v.toString();
    }
    return '';
  }

  Future<dynamic> plans() => _j('GET', '/api/client/plans');

  /// { providers: [id…], provider_fee_percent: { id: % } }
  Future<dynamic> providers() => _j('GET', '/api/client/payments/providers');

  /// Цена тарифа; provider_totals — итог по каждому способу оплаты (с комиссией), в копейках.
  Future<dynamic> quote(String planUuid) => _j('GET', '/api/client/payments/quote?plan_uuid=${_enc(planUuid)}');

  /// Создаёт платёж. В ответе: payment_id и invoice_url. Один ключ на оба захода: при повторе сервер не создаст дубль.
  Future<dynamic> intent(String planUuid, String provider) async {
    final r = Random.secure();
    final key = List.generate(12, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final body = jsonEncode({'plan_uuid': planUuid, 'provider': provider, 'idempotency_key': key});
    Object? last;
    for (var i = 0; i < 2; i++) {
      try {
        return jsonDecode(await authed('POST', '/api/client/payments/intent', body));
      } on NetError catch (e) {
        last = e; // повторяем только таймаут и обрыв связи
      }
    }
    throw last ?? AppError('Не удалось создать платёж');
  }

  /// { status: "paid", fulfillment: "done", subscription_id … }
  Future<dynamic> paymentStatus(String id) => _j('GET', '/api/client/payments/${_enc(id)}/status');

  /// Цена продления: provider_totals по способам оплаты (копейки), new_end_date. days = null — «1 месяц».
  Future<dynamic> renewQuote(String subId, int? days) =>
      _j('GET', '/api/client/subscriptions/${_enc(subId)}/renew-quote${days != null ? '?days=${_enc(days)}' : ''}');

  /// Платёж на продление. В ответе: payment_id, invoice_url.
  Future<dynamic> renew(String subId, String provider, int? days) {
    final b = <String, dynamic>{'provider': provider};
    if (days != null) b['days'] = days;
    return _j('POST', '/api/client/subscriptions/${_enc(subId)}/renew', jsonEncode(b));
  }

  // ---------- устройства, заморозка, ссылка, трафик, баланс, смена тарифа ----------

  Future<dynamic> devices(String subId) => _j('GET', '/api/client/subscriptions/${_enc(subId)}/devices');

  Future<dynamic> deviceBlocks(String subId) => _j('GET', '/api/client/subscriptions/${_enc(subId)}/device-blocks');

  Future<void> disconnectDevice(String subId, int deviceId) async {
    await authed('DELETE', '/api/client/subscriptions/${_enc(subId)}/devices/${_enc(deviceId)}');
  }

  Future<void> unblockDevice(String subId, String hwid) async {
    await authed('POST', '/api/client/subscriptions/${_enc(subId)}/device-blocks/unblock', jsonEncode({'hwid': hwid}));
  }

  /// Новая ссылка подписки; старая перестаёт работать. В ответе: id, subscription_url, rotated_at.
  Future<dynamic> rotateLink(String subId) => _j('POST', '/api/client/subscriptions/${_enc(subId)}/rotate-link', '{}');

  Future<dynamic> freeze(String subId) => _j('POST', '/api/client/subscriptions/${_enc(subId)}/freeze', '{}');

  Future<dynamic> unfreeze(String subId) => _j('POST', '/api/client/subscriptions/${_enc(subId)}/unfreeze', '{}');

  /// Пакеты докупки трафика: gb, total_display (копейки, с комиссией), currency.
  Future<List<dynamic>> trafficPacks(String subId) async {
    final j = await _j('GET', '/api/client/subscriptions/${_enc(subId)}/traffic/packs');
    return j is Map && j['packs'] is List ? j['packs'] as List : const [];
  }

  Future<dynamic> trafficIntent(String subId, int gb, String provider) =>
      _j('POST', '/api/client/subscriptions/${_enc(subId)}/traffic-intent', jsonEncode({'gb_amount': gb, 'provider': provider}));

  /// Пополнение баланса; сумма в копейках.
  Future<dynamic> topup(int amountMinor, String provider) =>
      _j('POST', '/api/client/payments/topup', jsonEncode({'amount_display_minor': amountMinor, 'provider': provider}));

  /// Профиль: balance_display_minor — баланс в копейках.
  Future<dynamic> profile() => _j('GET', '/api/client/me/profile');

  Future<dynamic> upgradeQuote(String subId, String newPlanUuid) =>
      _j('POST', '/api/client/subscriptions/${_enc(subId)}/upgrade/quote', jsonEncode({'new_plan_uuid': newPlanUuid}));

  Future<dynamic> upgrade(String subId, String newPlanUuid) =>
      _j('POST', '/api/client/subscriptions/${_enc(subId)}/upgrade', jsonEncode({'new_plan_uuid': newPlanUuid}));

  /// Если сохранённая ссылка подписки больше не числится в кабинете (перевыпуск), берём ссылку действующей подписки.
  Future<void> syncUrl(List<Map<String, dynamic>> subs) async {
    final cur = store.str('subUrl');
    if (cur.isEmpty) return;
    String? fresh;
    for (final s in subs) {
      final u = (s['subscription_url'] ?? '').toString();
      if (u.isEmpty) continue;
      if (u == cur) return;
      if (fresh == null && s['is_active'] == true && s['is_frozen'] != true) fresh = u;
    }
    if (fresh != null) await store.set({'subUrl': fresh, 'subRaw': '', 'subAt': 0});
  }

  // ---------- скачивание подписки ----------

  Future<String> downloadSub(String url) async => (await downloadSubFull(url)).text;

  /// Скачивает подписку (до 5 редиректов). HWID уходит только на исходный хост. Заголовки ответа — в нижнем регистре.
  Future<SubDownload> downloadSubFull(String url) async {
    Uri u;
    try {
      u = Uri.parse(url);
      if (!u.hasScheme) throw const FormatException();
    } catch (_) {
      throw SubException('Некорректная ссылка подписки');
    }
    if (u.scheme != 'https' && u.scheme != 'http') throw SubException('Ссылка подписки должна начинаться с https://');
    final origin = u.authority;
    for (var i = 0; i <= 5; i++) {
      final headers = <String, String>{'User-Agent': kSubUa, 'Accept': '*/*'};
      if (u.authority == origin) {
        headers['x-hwid'] = store.str('hwid');
        headers['x-device-os'] = 'Windows';
        final ver = Platform.operatingSystemVersion.replaceAll(RegExp(r'[^\x20-\x7e]'), '');
        headers['x-ver-os'] = ver.length > 64 ? ver.substring(0, 64) : ver;
        headers['x-device-model'] = 'Windows PC';
      }
      final r = await httpRequest(url: u.toString(), headers: headers);
      final loc = r.headers['location'];
      if ([301, 302, 303, 307, 308].contains(r.code) && loc != null && loc.isNotEmpty) {
        u = u.resolve(loc);
        continue;
      }
      if (r.code == 401 || r.code == 403) throw DeviceRejected(r.code);
      if (r.code < 200 || r.code >= 300) {
        throw SubException(r.code == 404
            ? 'Подписка не найдена. Возможно, ссылка была перевыпущена'
            : r.code == 429
                ? 'Слишком много запросов, попробуйте через минуту'
                : 'Ошибка сервера подписки (HTTP ${r.code})');
      }
      return SubDownload(r.text, r.headers);
    }
    throw SubException('Слишком много перенаправлений');
  }

  /// Свежий список серверов; без сети — последняя сохранённая копия.
  Future<LoadedServers> loadServers(String url) async {
    try {
      final d = await downloadSubFull(url);
      final list = parseSub(d.text);
      await store.set({'subRaw': d.text, 'subAt': _now});
      return LoadedServers(list, false, parseMeta(d.headers));
    } on NetError {
      final cached = store.str('subRaw');
      if (cached.isNotEmpty) return LoadedServers(parseSub(cached), true, null);
      rethrow;
    }
  }
}

// ---------- капча ----------

/// Вырезает объект по ключу «как есть», чтобы не менять порядок полей: подпись капчи считается по ним.
String rawObject(String text, String key) {
  final k = text.indexOf('"$key"');
  if (k < 0) throw AppError('Капча: в ответе нет поля $key');
  final start = text.indexOf('{', k);
  if (start < 0) throw AppError('Капча: не удалось разобрать ответ');
  var depth = 0;
  var inStr = false, esc = false;
  for (var i = start; i < text.length; i++) {
    final ch = text[i];
    if (inStr) {
      if (esc) {
        esc = false;
      } else if (ch == '\\') {
        esc = true;
      } else if (ch == '"') {
        inStr = false;
      }
    } else if (ch == '"') {
      inStr = true;
    } else if (ch == '{') {
      depth++;
    } else if (ch == '}') {
      depth--;
      if (depth == 0) return text.substring(start, i + 1);
    }
  }
  throw AppError('Капча: не удалось разобрать ответ');
}

Uint8List _pbkdf2(List<int> pwd, List<int> salt, int iters, int len, Hash hash) {
  final hmac = Hmac(hash, pwd);
  final hLen = hmac.convert(const <int>[]).bytes.length;
  final blocks = (len + hLen - 1) ~/ hLen;
  final out = BytesBuilder();
  for (var b = 1; b <= blocks; b++) {
    var u = Uint8List.fromList(hmac.convert([...salt, (b >> 24) & 255, (b >> 16) & 255, (b >> 8) & 255, b & 255]).bytes);
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iters; i++) {
      u = Uint8List.fromList(hmac.convert(u).bytes);
      for (var k = 0; k < t.length; k++) {
        t[k] ^= u[k];
      }
    }
    out.add(t);
  }
  return Uint8List.fromList(out.toBytes().sublist(0, len));
}

String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

List<int> _unhex(String h) => [for (var i = 0; i + 1 < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)];

class _Job {
  _Job(this.port, this.start, this.step, this.nonce, this.salt, this.cost, this.keyLen, this.digest, this.prefix, this.deadlineMs);
  final SendPort port;
  final int start, step, cost, keyLen, deadlineMs;
  final List<int> nonce, salt;
  final String digest, prefix;
}

void _worker(_Job j) {
  final hash = j.digest == 'sha384' ? sha384 : (j.digest == 'sha512' ? sha512 : sha256);
  var c = j.start;
  while (DateTime.now().millisecondsSinceEpoch < j.deadlineMs) {
    final pwd = <int>[...j.nonce, (c >> 24) & 255, (c >> 16) & 255, (c >> 8) & 255, c & 255];
    final hex = _hex(_pbkdf2(pwd, j.salt, j.cost, j.keyLen, hash));
    if (hex.startsWith(j.prefix)) {
      j.port.send([c, hex]);
      return;
    }
    c += j.step;
  }
  j.port.send(null);
}

/// Решает ALTCHA-задачу из текста ответа /api/captcha/challenge. Возвращает base64-строку для поля "captcha" ('' — капча выключена).
Future<String> solveChallengeText(String text, {int maxMs = 90000}) async {
  final j = jsonDecode(text) as Map;
  if (j.containsKey('enabled') && j['enabled'] == false) return '';
  final p = j['parameters'];
  if (p is! Map) throw AppError('Капча: в ответе нет поля parameters');
  final sig = j['signature'];
  final rawParams = rawObject(text, 'parameters');
  final algo = (p['algorithm'] ?? 'PBKDF2/SHA-256').toString();
  final digest = {'PBKDF2/SHA-256': 'sha256', 'PBKDF2/SHA-384': 'sha384', 'PBKDF2/SHA-512': 'sha512'}[algo];
  if (digest == null) throw AppError('Капча: неизвестный алгоритм $algo');
  final cost = (p['cost'] as num).toInt();
  final keyLen = (p['keyLength'] as num?)?.toInt() ?? 32;
  final prefix = p['keyPrefix'].toString().toLowerCase();
  final nonce = _unhex(p['nonce'].toString());
  final salt = _unhex(p['salt'].toString());
  final t0 = DateTime.now().millisecondsSinceEpoch;
  final deadline = t0 + maxMs;
  final n = max(1, min(4, Platform.numberOfProcessors - 1));
  final rp = ReceivePort();
  final isolates = <Isolate>[];
  try {
    for (var i = 0; i < n; i++) {
      isolates.add(await Isolate.spawn(_worker, _Job(rp.sendPort, i, n, nonce, salt, cost, keyLen, digest, prefix, deadline)));
    }
    var finished = 0;
    await for (final m in rp) {
      if (m is List) {
        final counter = m[0] as int, hex = m[1] as String;
        final solution = '{"counter":$counter,"derivedKey":"$hex","time":${DateTime.now().millisecondsSinceEpoch - t0}}';
        final payload = '{"challenge":{"parameters":$rawParams,"signature":${jsonEncode(sig)}},"solution":$solution}';
        return base64.encode(utf8.encode(payload));
      }
      if (++finished >= n) break;
    }
    throw AppError('Не удалось пройти проверку за 90 секунд');
  } finally {
    for (final i in isolates) {
      i.kill(priority: Isolate.immediate);
    }
    rp.close();
  }
}
