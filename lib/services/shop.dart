// Покупка и продление подписки: порт src/core/shop.js (тарифы, способы оплаты, статус платежа).
// Здесь только чистые функции без сети. Суммы сервер отдаёт в копейках.
import 'package:pharmshop_vpn/services/models.dart';

final RegExp idRe = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

/// Названия способов оплаты, как в vpnProviderName (BuyVpn.kt). Незнакомый id показывается как есть.
const Map<String, String> kProviders = {
  'platega': 'СБП',
  'aurapay': 'СБП 2',
  'antilopay': 'СБП 3',
  'cryptobot': 'CryptoBot (через Telegram)',
  'xrocket': 'xRocket (через Telegram)',
  'lzt': 'LZT Market',
};
String providerName(String id) => kProviders[id] ?? id;

/// Название тарифа для показа: тарифы приходят с VPN-сервера, поэтому переименование делаем здесь.
String planName(dynamic name) {
  final n = (name == null ? '' : name.toString()).trim();
  if (RegExp('пиздат', caseSensitive: false).hasMatch(n)) return 'Лучший';
  if (n.isEmpty) return n;
  return n.substring(0, 1).toUpperCase() + n.substring(1);
}

int toInt(dynamic v) {
  if (v is num) return v.isFinite ? v.truncate() : 0;
  if (v is String) {
    final n = num.tryParse(v.trim());
    return n != null && n.isFinite ? n.truncate() : 0;
  }
  return 0;
}

String _s(dynamic v, [int n = 80]) => v is String ? (v.length > n ? v.substring(0, n) : v) : '';

/// Каталог для экрана покупки. Бессрочные тарифы не берём; порядок: по сроку, потом по цене.
Catalog catalogOf(dynamic plans, dynamic prov) {
  final list = <Plan>[];
  for (final p in plans is List ? plans : const []) {
    if (p is! Map || p['is_lifetime'] == true) continue;
    final uuid = (p['uuid'] ?? '').toString();
    if (!idRe.hasMatch(uuid)) continue;
    list.add(Plan(
      uuid: uuid,
      name: planName(p['name']),
      days: toInt(p['days']),
      devices: toInt(p['devices']),
      price: toInt(p['total_price_display']),
      popular: p['is_popular'] == true,
      special: p['is_special'] == true,
    ));
  }
  list.sort((a, b) => a.days != b.days ? a.days - b.days : a.price - b.price);
  final methods = <PayMethod>[];
  final arr = prov is Map && prov['providers'] is List ? prov['providers'] as List : const [];
  for (final id in arr) {
    if (id is String && idRe.hasMatch(id) && !methods.any((m) => m.id == id)) methods.add(PayMethod(id: id, name: providerName(id)));
  }
  return Catalog(plans: list, methods: methods);
}

/// Итоги по способам оплаты. base — сумма без выбора способа, -1 если сервер её не дал.
Totals totalsOf(dynamic q) {
  final by = <String, int>{};
  final pt = q is Map ? q['provider_totals'] : null;
  if (pt is Map) {
    for (final e in pt.entries) {
      final v = e.value;
      if (v is num && v.isFinite && v >= 0) by[e.key.toString()] = v.truncate();
    }
  }
  final t = q is Map ? q['total_display_minor'] : null;
  final b = t is num && t.isFinite ? t.truncate() : -1;
  return Totals(base: b, byProvider: by);
}

Totals renewTotals(dynamic q) {
  final t = totalsOf(q);
  final end = q is Map && q['new_end_date'] is String ? _s(q['new_end_date'], 40) : '';
  return Totals(base: t.base, byProvider: t.byProvider, newEnd: end);
}

/// Тип состояния заказа/платежа (statusKind в OrderStatus.kt): 0 ждём, 1 в работе, 2 готово, 3 отмена/ошибка, 4 неизвестно, 5 проверка.
int statusKind(dynamic raw) {
  final s = (raw == null ? '' : raw.toString()).toLowerCase().trim();
  bool has(List<String> l) => l.any((x) => s.contains(x));
  if (s.isEmpty) return 4;
  if (['completed', 'complete', 'done', 'delivered', 'success', 'succeeded', 'fulfilled', 'finished', 'sent'].contains(s)) return 2;
  if (has(['cancel', 'fail', 'expire', 'refund', 'reject', 'error'])) return 3;
  if (has(['complet', 'success', 'fulfil', 'finish'])) return 2;
  if (has(['review', 'moderat', 'verif', 'on_hold', 'onhold'])) return 5;
  if (has(['paid', 'process', 'progress', 'deliver', 'confirm', 'send', 'queue', 'work'])) return 1;
  if (has(['pend', 'wait', 'new', 'creat', 'unpaid', 'await'])) return 0;
  return 4;
}

/// Ответ /payments/{id}/status → 'done' | 'failed' | 'wait'.
String payState(dynamic j) {
  final o = j is Map ? j : const {};
  final k = statusKind(o['status']);
  if (o['fulfillment'] == 'done' || k == 2) return 'done';
  if (k == 3) return 'failed';
  return 'wait';
}

/// Срок продления: null — «1 месяц», иначе целое от 3 до 365.
int? validDays(int? v) {
  if (v == null) return null;
  if (v < 3 || v > 365) throw AppError('Срок продления: от 3 до 365 дней');
  return v;
}

/// Ссылка на страницу оплаты: только https. Пустая строка — ссылки нет или она небезопасна.
String safeUrl(dynamic u) {
  try {
    final p = Uri.parse((u ?? '').toString());
    return p.scheme == 'https' && p.host.isNotEmpty ? p.toString() : '';
  } catch (_) {
    return '';
  }
}

/// Тарифы для «Больше устройств»: тот же срок, устройств больше, не текущий и не бессрочный; по числу устройств.
List<Plan> upgradeCandidates(dynamic plans, Map<String, dynamic>? subscription) {
  final s = subscription ?? const {};
  final days = toInt(s['days']), devices = toInt(s['devices']);
  final cur = (s['plan_uuid'] ?? '').toString();
  final out = <Plan>[];
  for (final p in plans is List ? plans : const []) {
    if (p is! Map || p['is_lifetime'] == true) continue;
    final uuid = (p['uuid'] ?? '').toString();
    if (!idRe.hasMatch(uuid) || uuid == cur) continue;
    if (toInt(p['days']) == days && toInt(p['devices']) > devices) {
      out.add(Plan(uuid: uuid, name: planName(p['name']), devices: toInt(p['devices']), days: days));
    }
  }
  out.sort((a, b) => a.devices - b.devices);
  return out;
}

/// Расчёт доплаты по тарифу: charge в копейках, enough — хватает ли баланса.
UpgradeOption upgradeView(Plan plan, dynamic q) {
  final o = q is Map ? q : const {};
  return UpgradeOption(
    uuid: plan.uuid,
    name: plan.name,
    devices: plan.devices,
    charge: toInt(o['charged_display_minor']),
    enough: o['enough_balance'] != false,
  );
}

/// Пакеты докупки трафика: только с понятным размером и ценой.
List<TrafficPack> packsView(dynamic packs) {
  final out = <TrafficPack>[];
  for (final p in packs is List ? packs : const []) {
    final gb = toInt(p is Map ? p['gb'] : null);
    if (gb > 0 && gb <= 100000) out.add(TrafficPack(gb: gb, price: toInt((p as Map)['total_display'])));
  }
  return out;
}

/// Баланс аккаунта в копейках; -1, если сервер его не дал.
int balanceOf(dynamic profile) {
  final v = profile is Map ? profile['balance_display_minor'] : null;
  return v is num && v.isFinite ? v.truncate() : -1;
}

/// Сумма пополнения в рублях: целое от 1 до 100000. Возвращает копейки.
int topupMinor(int rub) {
  if (rub < 1 || rub > 100000) throw AppError('Сумма пополнения: от 1 до 100000 ₽');
  return rub * 100;
}

/// Размер пакета трафика: целое число ГБ от 1 до 100000.
int validGb(int v) {
  if (v < 1 || v > 100000) throw AppError('Неверный размер пакета');
  return v;
}

/// Устройство из ответа сервера для показа (без лишних полей).
DeviceView deviceView(dynamic d) {
  final o = d is Map ? d : const {};
  int? id;
  final raw = o['id'];
  if (raw is int) {
    id = raw;
  } else if (raw != null && raw.toString().trim().isNotEmpty) {
    final n = num.tryParse(raw.toString());
    if (n != null && n.isFinite) id = n.truncate();
  }
  final name = _s(o['name']).isNotEmpty ? _s(o['name']) : (_s(o['model']).isNotEmpty ? _s(o['model']) : 'Устройство');
  return DeviceView(id: id, hwid: _s(o['hwid'], 128), name: name, os: _s(o['os']), ip: _s(o['ip'], 64), lastSeen: _s(o['last_seen'], 40));
}

BlockView blockView(dynamic b) {
  final o = b is Map ? b : const {};
  return BlockView(hwid: _s(o['hwid'], 128), name: _s(o['name']).isNotEmpty ? _s(o['name']) : 'Устройство', blockedAt: _s(o['blocked_at'], 40));
}

/// Можно ли сейчас обновить ссылку. Если рано — возвращает строку со временем, когда станет можно, иначе ''.
String rotateWait(dynamic availableAt, {DateTime? now}) {
  final a = availableAt is String ? availableAt : '';
  if (a.length < 19 || a == 'null') return '';
  final cur = (now ?? DateTime.now()).toUtc().toIso8601String().substring(0, 19);
  return a.substring(0, 19).compareTo(cur) > 0 ? a : '';
}
