// Модели состояния, которые контроллер отдаёт интерфейсу.
// Аналог publicState() и ответов IPC из main.js Electron-версии.

enum VpnStatus { disconnected, connecting, connected, error }

enum VpnMode { system, tun, proxy }

/// Ошибка, текст которой можно показывать пользователю как есть.
class AppError implements Exception {
  AppError(this.message);
  final String message;
  @override
  String toString() => message;
}

class ServerView {
  ServerView({required this.name, this.ping, this.kind = ''});
  final String name;

  /// null — не мерили, отрицательное — сервер не ответил.
  int? ping;

  /// Подпись под названием: «VLESS · Reality».
  final String kind;
}

/// Срок и трафик подписки (наша из кабинета или чужая из заголовков).
class SubInfo {
  const SubInfo({
    this.name = '',
    this.endDate = '',
    this.daysLeft,
    this.active = false,
    this.frozen = false,
    this.lifetime = false,
    this.used,
    this.limit,
  });
  final String name;
  final String endDate; // ISO-строка или ''
  final int? daysLeft;
  final bool active;
  final bool frozen;
  final bool lifetime;
  final int? used;
  final int? limit;

  bool get hasLimit => limit != null && limit! > 0 && used != null;
}

/// Подписка из кабинета в списке «Мои подписки».
class SubView {
  const SubView({
    required this.id,
    required this.info,
    this.selectable = false,
    this.current = false,
    this.renewable = false,
    this.manageable = false,
    this.hasLink = false,
    this.linkHost = '',
    this.devices = 0,
    this.totalDays = 0,
    this.trial = false,
    this.rotateAt = '',
  });
  final int id; // индекс в списке
  final SubInfo info;
  final bool selectable;
  final bool current;
  final bool renewable;
  final bool manageable;
  final bool hasLink;
  final String linkHost;
  final int devices;
  final int totalDays;
  final bool trial;

  /// Время, с которого можно обновить ссылку (если ещё рано), иначе ''.
  final String rotateAt;
}

class AppSettings {
  const AppSettings({
    this.dns = 0,
    this.fragment = false,
    this.ipv6 = false,
    this.bypassRu = false,
    this.socksPort = 10808,
    this.httpPort = 10809,
    this.adBlock = false,
    this.mux = false,
    this.allowLan = false,
    this.fragStrong = false,
    this.autoBest = false,
    this.logLevel = 'warning',
    this.customDirect = '',
    this.autostart = false,
    this.startHidden = false,
    this.autoConnect = false,
    this.closeToTray = true,
    this.autoUpdate = true,
    this.maskLink = false,
    this.clipClear = false,
  });
  final int dns;
  final bool fragment, ipv6, bypassRu, adBlock, mux, allowLan, fragStrong, autoBest;
  final int socksPort, httpPort;
  final String logLevel, customDirect;
  final bool autostart, startHidden, autoConnect, closeToTray, autoUpdate, maskLink, clipClear;
}

/// Пресет DNS в настройках VPN (id — позиция в списке).
class DnsPresetView {
  const DnsPresetView({required this.title, this.note = ''});
  final String title, note;
}

/// Итог проверки скорости; -1 — не удалось.
class SpeedResult {
  const SpeedResult({this.vpnPing = -1, this.vpnJitter = -1, this.netPing = -1, this.netJitter = -1, this.down = -1, this.up = -1});
  final int vpnPing, vpnJitter, netPing, netJitter;
  final double down, up; // Мбит/с
}

/// Состояние проверки скорости (speed в publicState).
class SpeedState {
  const SpeedState({this.running = false, this.stage = '', this.result, this.error = ''});
  final bool running;
  final String stage;
  final SpeedResult? result;
  final String error;
}

/// Обновление приложения. mode: 'auto' — приложение обновится само, 'manual' — только ссылка на релиз.
enum UpdateStatus { idle, checking, none, available, downloading, ready, error }

class UpdateState {
  const UpdateState({
    this.status = UpdateStatus.idle,
    this.current = '',
    this.version = '',
    this.notes = '',
    this.progress = 0,
    this.error = '',
    this.url = '',
    this.mode = 'manual',
  });
  final UpdateStatus status;
  final String current, version, notes, error, url, mode;
  final int progress; // 0..100

  UpdateState copyWith({UpdateStatus? status, String? version, String? notes, int? progress, String? error, String? url, String? mode}) =>
      UpdateState(
        status: status ?? this.status,
        current: current,
        version: version ?? this.version,
        notes: notes ?? this.notes,
        progress: progress ?? this.progress,
        error: error ?? this.error,
        url: url ?? this.url,
        mode: mode ?? this.mode,
      );
}

/// Докачка ядра и TUN-компонентов: idle | working | done | error.
enum CoreStatus { idle, working, done, error }

class CoreState {
  const CoreState({this.status = CoreStatus.idle, this.text = '', this.error = ''});
  final CoreStatus status;
  final String text, error;
}

/// Вход через Telegram: ссылка на бота и время жизни.
class TgStartInfo {
  const TgStartInfo({required this.pollId, this.botUrl = '', this.number, this.expiresIn = 300});
  final String pollId, botUrl;
  final int? number;
  final int expiresIn; // секунды
}

// ---------- магазин ----------

/// Тариф. Цена в копейках.
class Plan {
  const Plan({
    required this.uuid,
    required this.name,
    this.days = 0,
    this.devices = 0,
    this.price = 0,
    this.popular = false,
    this.special = false,
  });
  final String uuid, name;
  final int days, devices, price;
  final bool popular, special;
}

/// Способ оплаты.
class PayMethod {
  const PayMethod({required this.id, required this.name});
  final String id, name;
}

class Catalog {
  const Catalog({this.plans = const [], this.methods = const []});
  final List<Plan> plans;
  final List<PayMethod> methods;
}

/// Итоги по способам оплаты (с комиссией, копейки). base — сумма без выбора способа, -1 если сервер её не дал.
/// newEnd — новая дата окончания (для продления).
class Totals {
  const Totals({this.base = -1, this.byProvider = const {}, this.newEnd = ''});
  final int base;
  final Map<String, int> byProvider;
  final String newEnd;
}

/// Результат создания платежа: страница оплаты открыта в браузере или её адрес скопирован.
class PayResult {
  const PayResult({this.opened = false, this.copied = false});
  final bool opened, copied;
}

class DeviceView {
  const DeviceView({this.id, this.hwid = '', this.name = 'Устройство', this.os = '', this.ip = '', this.lastSeen = ''});
  final int? id;
  final String hwid, name, os, ip, lastSeen;
}

class BlockView {
  const BlockView({this.hwid = '', this.name = 'Устройство', this.blockedAt = ''});
  final String hwid, name, blockedAt;
}

class DevicesResult {
  const DevicesResult({this.devices = const [], this.blocks = const []});
  final List<DeviceView> devices;
  final List<BlockView> blocks;
}

class CopyLinkResult {
  const CopyLinkResult({this.clears = false});

  /// Включена очистка буфера: ссылка будет удалена из него через минуту.
  final bool clears;
}

class TrafficPack {
  const TrafficPack({required this.gb, required this.price});
  final int gb, price; // price в копейках
}

class UpgradeOption {
  const UpgradeOption({required this.uuid, required this.name, this.devices = 0, this.charge = 0, this.enough = true});
  final String uuid, name;
  final int devices, charge; // charge — доплата, копейки
  final bool enough; // хватает ли баланса
}

class UpgradeOptions {
  const UpgradeOptions({this.total = 0, this.options = const [], this.balance = -1, this.lastErr = ''});
  final int total;
  final List<UpgradeOption> options;
  final int balance; // копейки, -1 — неизвестно
  final String lastErr;
}

/// Текст ошибки для показа пользователю (toast, красная плашка).
String errText(Object e) {
  if (e is AppError) return e.message;
  if (e is FormatException) return e.message;
  final s = e.toString();
  return s.startsWith('Exception: ') ? s.substring(11) : s;
}
