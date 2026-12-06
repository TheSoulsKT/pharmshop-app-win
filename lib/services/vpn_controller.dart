// Контроллер приложения: состояние для интерфейса и вся логика подключения. Порт main.js (Electron).
// Интерфейс подписывается через Provider; методы бросают AppError, текст которого можно показывать как есть.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'package:pharmshop_vpn/services/config.dart';
import 'package:pharmshop_vpn/services/fetchcore.dart';
import 'package:pharmshop_vpn/services/http_util.dart';
import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/services/ping.dart';
import 'package:pharmshop_vpn/services/shop.dart' as shop;
import 'package:pharmshop_vpn/services/speed.dart';
import 'package:pharmshop_vpn/services/store.dart';
import 'package:pharmshop_vpn/services/sub.dart';
import 'package:pharmshop_vpn/services/sysproxy.dart';
import 'package:pharmshop_vpn/services/tun.dart';
import 'package:pharmshop_vpn/services/updater.dart';
import 'package:pharmshop_vpn/services/vpn_api.dart';
import 'package:pharmshop_vpn/services/xray.dart';

const String kCabinetUrl = 'https://pvpn.vitrinka.net/app/plans';
const _catalogTtl = Duration(minutes: 3); // тарифы и способы оплаты почти не меняются: держим в памяти несколько минут

class _CatalogCache {
  _CatalogCache(this.key, this.at, this.data);
  final String key;
  final DateTime at;
  final Catalog data;
}

class VpnController extends ChangeNotifier {
  VpnController._(this.store, this.api, this.xray, this.sysproxy, this.tun, this.coreDir, this.version, {required this.relaunched}) {
    upd = Updater(version: version, log: _log, onChange: _push);
  }

  final Store store;
  final VpnApi api;
  final Xray xray;
  final SysProxy sysproxy;
  final Tun tun;
  final Directory coreDir;
  final String version;

  /// Запущены с ключом --relaunched (копия с правами администратора для режима TUN).
  final bool relaunched;
  late final Updater upd;

  /// Закрыть приложение (задаётся в main.dart: окно, трей, выход процесса).
  Future<void> Function()? requestQuit;

  /// Создаёт контроллер и всё, что ему нужно. Затем вызовите [init].
  static Future<VpnController> create({bool relaunched = false}) async {
    final store = await Store.open();
    late final VpnController c;
    void lg(String t, String m) => c._log(t, m);
    final api = VpnApi(store, lg);
    final exeDir = p.dirname(Platform.resolvedExecutable);
    final coreDir = Directory(p.join(store.dir.path, 'core')); // сюда докачиваются компоненты, которых нет в сборке
    final dirs = <String>[
      p.join(exeDir, 'xray'),
      p.join(exeDir, 'resources', 'xray'),
      Platform.environment['XRAY_DIR'] ?? '',
      coreDir.path,
    ];
    final xray = Xray(dirs, p.join(store.dir.path, 'run'));
    final sp = SysProxy(store.dir.path);
    final tun = Tun(dirs: dirs, log: lg);
    var ver = '1.0.0';
    try {
      ver = (await PackageInfo.fromPlatform()).version;
    } catch (_) {/* оставляем по умолчанию */}
    c = VpnController._(store, api, xray, sp, tun, coreDir, ver, relaunched: relaunched);
    return c;
  }

  // ---------- состояние ----------

  VpnStatus _status = VpnStatus.disconnected;
  String _error = '';
  bool _busy = false;
  bool _loading = false;
  bool _fromCache = false;
  List<ServerView> _servers = [];
  List<Srv> _list = [];
  SubInfo? _subInfo;
  String _activeServer = '';
  VpnMode? _activeMode;
  bool _isAdmin = false;
  CoreState _core = const CoreState();
  SpeedState _speed = const SpeedState();
  SpeedCtl? _speedCtl;
  List<Map<String, dynamic>> _subsAll = []; // все подписки кабинета (с ссылками, наружу не уходят)
  _CatalogCache? _catalogCache;
  bool _payLock = false;
  String _lastBotUrl = '';
  final List<String> _logBuf = [];
  bool _disposed = false;

  VpnStatus get status => _status;
  String get error => _error;
  bool get busy => _busy;
  bool get loading => _loading;
  bool get fromCache => _fromCache;
  List<ServerView> get servers => List.unmodifiable(_servers);
  String get selected => store.str('server');
  String get activeServer => _activeServer;
  bool get loggedIn => api.loggedIn();
  bool get hasSub => store.str('subUrl').isNotEmpty || store.str('customSub').isNotEmpty;
  bool get custom => store.str('customSub').isNotEmpty;

  /// Вход по ключу без аккаунта: подписка есть, личного кабинета нет. Покупка, управление подписками и настройки VPN недоступны.
  bool get guest => hasSub && !loggedIn;
  SubInfo? get subInfo => _subInfo;
  List<SubView> get subs => _subsView();
  bool get payPending => store.str('vpnPay').isNotEmpty;
  VpnMode get mode => _modeOf(store.str('mode')) ?? VpnMode.system;
  VpnMode? get activeMode => _activeMode;
  bool get isAdmin => _isAdmin;
  bool get tunAvailable => tun.available();
  SpeedState get speed => _speed;
  UpdateState get update => upd.state;
  CoreState get core => _core;
  bool get xrayAvailable => xray.available();
  bool get geoAvailable => xray.geoAvailable();
  bool get isWindows => Platform.isWindows;
  List<String> get logs => List.unmodifiable(_logBuf);
  List<DnsPresetView> get dnsPresets => [for (final d in kDnsPresets) DnsPresetView(title: d.title, note: d.note)];

  AppSettings get settings => AppSettings(
        dns: store.integer('dns'),
        fragment: store.flag('fragment'),
        ipv6: store.flag('ipv6'),
        bypassRu: store.flag('bypassRu'),
        socksPort: store.integer('socksPort'),
        httpPort: store.integer('httpPort'),
        adBlock: store.flag('adBlock'),
        mux: store.flag('mux'),
        allowLan: store.flag('allowLan'),
        fragStrong: store.flag('fragStrong'),
        autoBest: store.flag('autoBest'),
        logLevel: store.str('logLevel'),
        customDirect: store.str('customDirect'),
        autostart: store.flag('autostart'),
        startHidden: store.flag('startHidden'),
        autoConnect: store.flag('autoConnect'),
        closeToTray: store.flag('closeToTray'),
        autoUpdate: store.flag('autoUpdate'),
        maskLink: store.flag('maskLink'),
        clipClear: store.flag('clipClear'),
      );

  static VpnMode? _modeOf(String s) {
    switch (s) {
      case 'system':
        return VpnMode.system;
      case 'tun':
        return VpnMode.tun;
      case 'proxy':
        return VpnMode.proxy;
    }
    return null;
  }

  static String _modeName(VpnMode m) => m == VpnMode.system ? 'system' : (m == VpnMode.tun ? 'tun' : 'proxy');

  void _push() {
    if (!_disposed) notifyListeners();
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  void _log(String tag, Object msg) {
    final t = DateTime.now();
    var m = msg.toString();
    if (m.length > 500) m = m.substring(0, 500);
    _logBuf.add('${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)} [$tag] $m');
    if (_logBuf.length > 300) _logBuf.removeAt(0);
    _push();
  }

  @override
  void dispose() {
    _disposed = true;
    upd.dispose();
    super.dispose();
  }

  /// Синхронная остановка на выходе из приложения.
  void shutdownSync() {
    tun.stopSync();
    xray.stopSync();
    sysproxy.restoreSync();
  }

  // ---------- запуск ----------

  Future<void> init({bool connectArg = false}) async {
    unawaited(isProcessAdmin().then((v) {
      _isAdmin = v;
      _push();
    }));
    httpProxyProvider = () => _status == VpnStatus.connected && _activeMode == VpnMode.system ? 'PROXY 127.0.0.1:${store.integer('httpPort')}' : '';
    xray.onLine = (l) => _log('xray', l);
    xray.onExit = (code, expected) async {
      if (expected) return;
      _log('xray', 'ядро завершилось (код $code)');
      try {
        await tun.stop();
        await sysproxy.restore();
      } catch (_) {/* ничего */}
      if (_status == VpnStatus.connected || _status == VpnStatus.connecting) _fail('Ядро Xray неожиданно остановилось.\n${xray.lastLines()}');
    };
    tun.onExit = (code, expected) async {
      if (expected) return;
      _log('tun', 'tun2socks завершился (код $code)');
      try {
        await tun.stop();
        await xray.stop();
      } catch (_) {/* ничего */}
      if (_status == VpnStatus.connected || _status == VpnStatus.connecting) _fail('Туннель TUN неожиданно остановился.\n${tun.lastLines()}');
    };

    // прошлый запуск мог завершиться аварийно с включённым прокси
    if (sysproxy.hasBackup()) {
      await sysproxy.restore().catchError((_) => false);
      _log('proxy', 'восстановлены настройки прокси после аварийного завершения');
    }

    if (Platform.isWindows) {
      try {
        launchAtStartup.setup(appName: 'PharmShop VPN', appPath: Platform.resolvedExecutable, args: const ['--hidden']);
      } catch (_) {/* не критично */}
    }

    upd.schedule(() => kReleaseMode && store.flag('autoUpdate'));
    if (!xray.available()) _log('xray', 'xray.exe не найден в сборке — докачиваем');
    unawaited(_downloadCore().catchError((_) {}));

    if (hasSub) {
      // сразу показываем сохранённый список, свежий подтягиваем в фоне
      try {
        final customRaw = store.str('customSub');
        final cached = customRaw.isNotEmpty && !_isHttpUrl(customRaw) ? customRaw : store.str('subRaw');
        if (cached.isNotEmpty) {
          _list = parseSub(cached);
          _fromCache = true;
          _servers = _list.map((x) => _srvView(x, null)).toList();
          _push();
        }
      } catch (_) {/* копия повреждена */}
      try {
        await (api.loggedIn() ? _syncAccount() : _loadServers());
      } catch (e) {
        _log('sub', errText(e));
      }
      if ((store.flag('autoConnect') || connectArg) && _list.isNotEmpty) unawaited(_connect(false));
    }
    _push();
  }

  // ---------- докачка ядра ----------

  void _setCore(CoreState c) {
    _core = c;
    _push();
  }

  Future<void> _downloadCore() async {
    if (!Platform.isWindows || _core.status == CoreStatus.working) return;
    final needXray = !xray.available(), needTun = !tun.available();
    if (!needXray && !needTun) return;
    _setCore(const CoreState(status: CoreStatus.working, text: 'Подготовка…'));
    try {
      final notes = await ensureCore(
        dir: coreDir,
        needXray: needXray,
        needTun: needTun,
        log: _log,
        onStep: (t) => _setCore(CoreState(status: CoreStatus.working, text: t)),
      );
      _log('core', notes.isNotEmpty ? 'докачка завершена с замечаниями: ${notes.join('; ')}' : 'докачка завершена');
      _setCore(CoreState(status: CoreStatus.done, error: notes.join('\n')));
    } catch (e) {
      _log('core', 'докачка не удалась: ${errText(e)}');
      _setCore(CoreState(status: CoreStatus.error, error: errText(e)));
    }
  }

  Future<void> coreDownload() async {
    unawaited(_downloadCore());
  }

  // ---------- подписка и серверы ----------

  Map<String, dynamic>? _pickSubscription(List<Map<String, dynamic>> subs) {
    bool usable(Map<String, dynamic> s) => (s['subscription_url'] ?? '').toString().isNotEmpty && s['is_active'] == true && s['is_frozen'] != true;
    for (final s in subs) {
      if (usable(s)) return s;
    }
    for (final s in subs) {
      if ((s['subscription_url'] ?? '').toString().isNotEmpty) return s;
    }
    return null;
  }

  SubInfo? _infoOf(Map<String, dynamic>? s) {
    if (s == null) return null;
    int? num0(dynamic v) => v is num && v.isFinite ? v.toInt() : null;
    String str(dynamic v) => v is String ? (v.length > 80 ? v.substring(0, 80) : v) : '';
    final name = str(s['plan_name']).isNotEmpty ? str(s['plan_name']) : str(s['name']);
    return SubInfo(
      name: name,
      endDate: str(s['end_date']),
      daysLeft: num0(s['days_left']),
      active: s['is_active'] == true,
      frozen: s['is_frozen'] == true || s['frozen'] == true,
      lifetime: s['is_lifetime'] == true,
      used: num0(s['used_traffic_bytes']),
      limit: num0(s['traffic_limit_bytes']),
    );
  }

  String _linkHost(dynamic u) {
    try {
      return Uri.parse((u ?? '').toString()).host;
    } catch (_) {
      return '';
    }
  }

  List<SubView> _subsView() {
    final out = <SubView>[];
    final cur = store.str('subUrl');
    final isCustom = store.str('customSub').isNotEmpty;
    for (var i = 0; i < _subsAll.length; i++) {
      final x = _subsAll[i];
      final url = (x['subscription_url'] ?? '').toString();
      final okId = shop.idRe.hasMatch(VpnApi.subId(x));
      out.add(SubView(
        id: i,
        info: _infoOf(x) ?? const SubInfo(),
        selectable: url.isNotEmpty,
        current: !isCustom && url.isNotEmpty && url == cur,
        renewable: okId,
        manageable: okId,
        hasLink: url.startsWith('https://'),
        linkHost: _linkHost(url),
        devices: x['devices'] is num && (x['devices'] as num).isFinite ? (x['devices'] as num).toInt() : 0,
        totalDays: x['days'] is num && (x['days'] as num).isFinite ? (x['days'] as num).toInt() : 0,
        trial: x['is_trial'] == true,
        rotateAt: shop.rotateWait(x['link_rotation_available_at']),
      ));
    }
    return out;
  }

  /// Короткая подпись сервера: протокол, защита, транспорт («VLESS · Reality»). Показывается под названием.
  String _kindOf(Srv x) {
    Map? o = x.outbound;
    if (o == null && x.full != null && x.full!['outbounds'] is List) {
      for (final b in x.full!['outbounds'] as List) {
        if (b is Map && !['freedom', 'blackhole', 'dns', 'loopback'].contains(b['protocol'])) {
          o = b;
          break;
        }
      }
    }
    if (o == null) return 'Xray';
    const names = {'vless': 'VLESS', 'vmess': 'VMess', 'trojan': 'Trojan', 'shadowsocks': 'Shadowsocks'};
    final pr = (o['protocol'] ?? '').toString();
    final proto = names[pr] ?? (pr.length > 16 ? pr.substring(0, 16) : pr);
    final ss = o['streamSettings'] is Map ? o['streamSettings'] as Map : const {};
    final sec = ss['security'] == 'reality' ? 'Reality' : (ss['security'] == 'tls' ? 'TLS' : '');
    var net = '';
    if (ss['network'] != null && ss['network'] != 'tcp') {
      net = ss['network'].toString().toUpperCase();
      if (net.length > 12) net = net.substring(0, 12);
    }
    return [proto, sec, net].where((e) => e.isNotEmpty).join(' · ');
  }

  ServerView _srvView(Srv x, int? ping) => ServerView(name: x.name, ping: ping, kind: _kindOf(x));

  /// Срок и трафик из заголовков чужой подписки в том же виде, что и у нашей. null — панель ничего не прислала.
  SubInfo? _metaInfo(SubMeta? m) {
    if (m == null || (m.used == null && m.limit == null && m.endDate.isEmpty)) return null;
    return SubInfo(
      name: m.name.isNotEmpty ? m.name : 'Своя подписка',
      endDate: m.endDate,
      daysLeft: m.daysLeft,
      active: m.daysLeft == null || m.daysLeft! > 0,
      used: m.used,
      limit: m.limit,
    );
  }

  bool _isHttpUrl(String t) => RegExp(r'^https?://\S+$', caseSensitive: false).hasMatch(t.trim());

  void _applyList(List<Srv> list, bool fromCache) {
    _list = list;
    _fromCache = fromCache;
    final old = {for (final x in _servers) x.name: x.ping};
    _servers = [for (final x in list) _srvView(x, old[x.name])];
    if (!list.any((x) => x.name == store.str('server'))) store.set({'server': list.first.name});
    _log('sub', 'серверов: ${list.length}${fromCache ? ' (из сохранённой копии)' : ''}');
  }

  Future<void> _loadServers() async {
    final custom = store.str('customSub').trim();
    if (custom.isNotEmpty && !_isHttpUrl(custom)) {
      // своя подписка из ссылок или конфига: сети не нужно
      _subInfo = null;
      _applyList(parseSub(custom), false);
      _push();
      return;
    }
    final url = custom.isNotEmpty ? custom : store.str('subUrl');
    if (url.isEmpty) {
      _list = [];
      _servers = [];
      _subInfo = null;
      _push();
      return;
    }
    _loading = true;
    _push();
    try {
      final r = await api.loadServers(url);
      _applyList(r.list, r.fromCache);
      if ((custom.isNotEmpty || !api.loggedIn()) && !r.fromCache) _subInfo = _metaInfo(r.meta); // чужая подписка: срок и трафик из заголовков
    } finally {
      _loading = false;
      _push();
    }
  }

  Future<void> _syncAccount() async {
    final subs = await api.subscriptions();
    _subsAll = subs;
    if (store.str('customSub').isNotEmpty) {
      _push();
      await _loadServers(); // выбрана своя подписка: аккаунт её не подменяет
      return;
    }
    // выбранную пользователем подписку не трогаем, пока она есть в кабинете
    final cur = store.str('subUrl');
    Map<String, dynamic>? s;
    for (final x in _subsAll) {
      final u = (x['subscription_url'] ?? '').toString();
      if (u.isNotEmpty && u == cur) {
        s = x;
        break;
      }
    }
    s ??= _pickSubscription(_subsAll);
    _subInfo = _infoOf(s);
    if (s != null && (s['subscription_url'] ?? '').toString() != cur) {
      await store.set({'subUrl': s['subscription_url'], 'subRaw': '', 'subAt': 0});
    }
    if (s == null) {
      _list = [];
      _servers = [];
      _log('sub', 'в кабинете нет подписок');
      _push();
      return;
    }
    if (_subInfo != null && _subInfo!.frozen) {
      _list = [];
      _servers = [];
      _log('sub', 'подписка заморожена'); // у замороженной подписки серверов нет
      _push();
      return;
    }
    await _loadServers();
  }

  Future<void> _pingAll() async {
    final items = [for (var i = 0; i < _list.length; i++) (i: i, s: _list[i], ep: endpointOf(_list[i]))];
    var next = 0;
    Future<void> worker() async {
      while (next < items.length) {
        final it = items[next++];
        final v = it.ep != null ? await pingHost(it.ep!.$1, it.ep!.$2) : -1;
        if (it.i < _servers.length && _servers[it.i].name == it.s.name) {
          _servers[it.i].ping = v;
          _push();
        }
      }
    }

    await Future.wait([worker(), worker(), worker(), worker()]);
  }

  Future<void> pingAll() async {
    unawaited(_pingAll().catchError((_) {}));
  }

  // ---------- вспомогательное ----------

  /// Обёртка команд интерфейса: ошибка пишется в журнал и уходит наверх как AppError.
  Future<T> _h<T>(String ch, Future<T> Function() fn) async {
    try {
      return await fn();
    } catch (e) {
      final m = errText(e);
      _log('err', '$ch: $m');
      if (e is AppError) rethrow;
      throw AppError(m);
    }
  }

  /// Вызовы кабинета: если сессия кончилась, окно узнаёт об этом сразу (экран входа), а не по следующему событию.
  Future<T> _acct<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } on AuthException {
      _catalogCache = null;
      _subsAll = [];
      _push();
      rethrow;
    }
  }

  String _needId(String? v, String what) {
    if (v == null || !shop.idRe.hasMatch(v)) throw AppError('Неверный $what');
    return v;
  }

  String _subFor(int idx) {
    final x = idx >= 0 && idx < _subsAll.length ? _subsAll[idx] : null;
    final id = x != null ? VpnApi.subId(x) : '';
    if (x == null || !shop.idRe.hasMatch(id)) {
      throw AppError('У этой подписки нет номера: управлять ею здесь нельзя. Откройте личный кабинет');
    }
    return id;
  }

  Map<String, dynamic>? _subAt(int idx) => idx >= 0 && idx < _subsAll.length ? _subsAll[idx] : null;

  Future<void> _openUrl(String url) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok) throw AppError('Не удалось открыть ссылку');
  }

  // ---------- вход ----------

  String _needEmail(String v) {
    final e = v.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(e) || e.length > 200) throw AppError('Проверьте адрес почты');
    return e;
  }

  String _needPass(String v, [int min = 6]) {
    if (v.length < min || v.length > 200) throw AppError('Пароль слишком короткий');
    return v;
  }

  String _needCode(String v) {
    final c = v.trim();
    if (c.isEmpty || c.length > 32) throw AppError('Введите код из письма');
    return c;
  }

  Future<void> loginEmail(String email, String password) => _h('auth:email', () async {
        if (email.trim().isEmpty || password.isEmpty) throw AppError('Введите почту и пароль');
        await api.loginEmail(email.trim(), password);
        _log('auth', 'вход выполнен');
        try {
          await _syncAccount();
        } finally {
          _push();
        }
      });

  Future<TgStartInfo> tgStart() => _h('auth:tgStart', () async {
        final j = await api.startTelegramLogin();
        final url = (j['bot_url'] ?? '').toString();
        final okUrl = RegExp(r'^https://(t\.me|telegram\.me)/').hasMatch(url) || url.startsWith('tg://');
        _lastBotUrl = okUrl ? url : '';
        if (okUrl) unawaited(_openUrl(url).catchError((_) {}));
        return TgStartInfo(
          pollId: (j['poll_id'] ?? '').toString(),
          number: j['number'] == null ? null : int.tryParse(j['number'].toString()),
          expiresIn: int.tryParse((j['expires_in'] ?? '').toString()) ?? 300,
          botUrl: okUrl ? url : '',
        );
      });

  Future<void> tgReopen() => _h('auth:tgReopen', () async {
        if (_lastBotUrl.isNotEmpty) await _openUrl(_lastBotUrl);
      });

  Future<String> tgPoll(String pollId) => _h('auth:tgPoll', () async {
        final st = await api.pollTelegramLogin(pollId);
        if (st == 'confirmed') {
          _log('auth', 'вход через Telegram выполнен');
          try {
            await _syncAccount();
          } finally {
            _push();
          }
        }
        return st;
      });

  Future<void> manualUrl(String url) => _h('auth:manual', () async {
        final u = url.trim();
        Uri p0;
        try {
          p0 = Uri.parse(u);
          if (!p0.hasScheme) throw const FormatException();
        } catch (_) {
          throw AppError('Это не похоже на ссылку');
        }
        if (p0.scheme != 'https' && p0.scheme != 'http') throw AppError('Ссылка должна начинаться с https://');
        await store.set({'subUrl': u, 'subRaw': '', 'subAt': 0, 'server': '', 'customSub': ''});
        _subInfo = null;
        _subsAll = [];
        try {
          await _loadServers();
        } catch (e) {
          await store.set({'subUrl': ''});
          _list = [];
          _servers = [];
          _push();
          rethrow;
        }
      });

  /// Вход по ключу без регистрации: ссылка подписки PharmShop или чужой подписки (https://…), либо список серверов (vless://, vmess://, trojan://, ss://).
  Future<void> keyLogin(String text) async {
    final t = text.trim().replaceAll(RegExp('^[\'"“”«]+|[\'"“”«»]+\$'), '').trim();
    if (t.isEmpty) throw AppError('Вставьте ключ подписки');
    if (_isHttpUrl(t)) return manualUrl(t);
    return customSub(t);
  }

  /// Убрать ключ с этого устройства (выход из режима без аккаунта).
  Future<void> forgetKey() => _h('auth:forgetKey', () async {
        await _disconnect(true);
        await store.set({'subUrl': '', 'customSub': '', 'subRaw': '', 'subAt': 0, 'server': ''});
        _list = [];
        _servers = [];
        _subInfo = null;
        _subsAll = [];
        _status = VpnStatus.disconnected;
        _error = '';
        _push();
      });

  Future<void> logout() => _h('auth:logout', () async {
        await _disconnect(true);
        await api.logout();
        await store.set({'customSub': ''});
        _catalogCache = null;
        _list = [];
        _servers = [];
        _subInfo = null;
        _subsAll = [];
        _status = VpnStatus.disconnected;
        _error = '';
        _push();
      });

  Future<void> refresh() => _h('sub:refresh', () async {
        if (api.loggedIn()) {
          await _syncAccount();
        } else {
          await _loadServers();
        }
      });

  Future<void> customSub(String text) => _h('sub:custom', () async {
        final t = text.trim();
        if (t.isEmpty) throw AppError('Вставьте ссылку подписки или код сервера');
        if (t.length > 200000) throw AppError('Слишком длинный текст');
        if (_busy || _status == VpnStatus.connected) throw AppError('Чтобы сменить подписку, сначала отключите VPN');
        final prev = store.str('customSub');
        // сначала проверяем, что из этого получаются серверы, и только потом сохраняем
        if (_isHttpUrl(t)) {
          if (t.contains('\n')) throw AppError('Ссылка должна быть одна');
          parseSub(await api.downloadSub(t));
        } else {
          parseSub(t);
        }
        await store.set({'customSub': t, 'subRaw': '', 'subAt': 0, 'server': ''});
        try {
          await _loadServers();
        } catch (e) {
          await store.set({'customSub': prev});
          rethrow;
        }
        _log('sub', 'добавлена своя подписка');
      });

  Future<void> customOff() => _h('sub:customOff', () async {
        if (_busy || _status == VpnStatus.connected) throw AppError('Сначала отключите VPN');
        await store.set({'customSub': '', 'server': ''});
        _list = [];
        _servers = [];
        _subInfo = null;
        if (api.loggedIn()) {
          await _syncAccount();
        } else {
          await _loadServers();
        }
        _push();
      });

  Future<void> useSub(int id) => _h('sub:use', () async {
        final x = _subAt(id);
        if (x == null || (x['subscription_url'] ?? '').toString().isEmpty) throw AppError('У этой подписки нет ссылки: её нельзя выбрать');
        if (_busy || _status == VpnStatus.connected) throw AppError('Чтобы сменить подписку, сначала отключите VPN');
        await store.set({'subUrl': x['subscription_url'], 'subRaw': '', 'subAt': 0, 'server': '', 'customSub': ''});
        _subInfo = _infoOf(x);
        _push();
        await _loadServers();
      });

  Future<void> select(String name) => _h('servers:select', () async {
        if (!_list.any((x) => x.name == name)) throw AppError('Такого сервера нет');
        await store.set({'server': name});
        _push();
        // VPN уже включён: переключаемся на выбранный сервер, иначе туннель так и останется на прежнем
        if (_status == VpnStatus.connected && !_busy && _activeServer != name) {
          _log('vpn', 'смена сервера: $_activeServer → $name');
          unawaited(() async {
            await _disconnect(true);
            await _connect(true);
          }().catchError((Object e) => _log('vpn', 'смена сервера: ${errText(e)}')));
        }
      });

  // ---------- покупка и продление ----------

  Future<Catalog> _catalogGet(bool force) async {
    final key = store.refresh;
    final c = _catalogCache;
    if (!force && c != null && c.key == key && DateTime.now().difference(c.at) < _catalogTtl) return c.data;
    final res = await Future.wait([api.plans(), api.providers()]);
    final data = shop.catalogOf(res[0], res[1]);
    _catalogCache = _CatalogCache(key, DateTime.now(), data);
    return data;
  }

  String _needProvider(String? p0) {
    _needId(p0, 'способ оплаты');
    final c = _catalogCache;
    if (c != null && !c.data.methods.any((m) => m.id == p0)) throw AppError('Такого способа оплаты нет');
    return p0!;
  }

  /// Платёж создан: запоминаем его номер (чтобы узнать об оплате) и открываем страницу оплаты в браузере.
  Future<PayResult> _openInvoice(dynamic r) async {
    final id = r is Map && r['payment_id'] != null ? r['payment_id'].toString() : '';
    final url = shop.safeUrl(r is Map ? r['invoice_url'] : null);
    if (shop.idRe.hasMatch(id)) {
      await store.set({'vpnPay': id});
      _push();
    }
    if (url.isEmpty) throw AppError('Сайт не вернул ссылку на оплату');
    _log('shop', 'платёж создан, открываю страницу оплаты');
    try {
      await _openUrl(url);
      return const PayResult(opened: true, copied: false);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: url)); // браузер не открылся: ссылка в буфере обмена
      return const PayResult(opened: false, copied: true);
    }
  }

  Future<PayResult> _createPayment(Future<dynamic> Function() make) async {
    if (_payLock) throw AppError('Платёж уже создаётся, подождите секунду');
    _payLock = true;
    try {
      return await _openInvoice(await _acct(make));
    } finally {
      _payLock = false;
    }
  }

  Future<Catalog> shopCatalog(bool force) => _h('shop:catalog', () => _acct(() => _catalogGet(force)));

  Future<Totals> shopQuote(String planUuid) =>
      _h('shop:quote', () async => shop.totalsOf(await _acct(() => api.quote(_needId(planUuid, 'тариф')))));

  Future<PayResult> shopPay(String planUuid, String provider) => _h('shop:pay', () {
        _needId(planUuid, 'тариф');
        _needProvider(provider);
        return _createPayment(() => api.intent(planUuid, provider));
      });

  Future<Totals> shopRenewQuote(int subId, int? days) => _h('shop:renewQuote', () async {
        final sid = _subFor(subId);
        final d = shop.validDays(days);
        try {
          return shop.renewTotals(await _acct(() => api.renewQuote(sid, d)));
        } on AuthException {
          rethrow;
        } catch (_) {
          return shop.renewTotals(null); // цену узнать не вышло: продлить всё равно можно
        }
      });

  Future<PayResult> shopRenew(int subId, String provider, int? days) => _h('shop:renew', () {
        final sid = _subFor(subId);
        final d = shop.validDays(days);
        _needProvider(provider);
        return _createPayment(() => api.renew(sid, provider, d));
      });

  Future<void> regRequest(String email, String password) =>
      _h('auth:regRequest', () => api.registerRequest(_needEmail(email), _needPass(password)));

  Future<void> regConfirm(String email, String code, String password) => _h('auth:regConfirm', () async {
        await api.registerConfirm(_needEmail(email), _needCode(code), _needPass(password));
        _log('auth', 'регистрация выполнена');
        try {
          await _syncAccount();
        } finally {
          _push();
        }
      });

  Future<void> resetRequest(String email) => _h('auth:resetRequest', () => api.resetRequest(_needEmail(email)));

  Future<bool> resetConfirm(String email, String code, String password) => _h('auth:resetConfirm', () async {
        final signed = await api.resetConfirm(_needEmail(email), _needCode(code), _needPass(password));
        _log('auth', signed ? 'пароль изменён, вход выполнен' : 'пароль изменён');
        if (signed) {
          try {
            await _syncAccount();
          } finally {
            _push();
          }
        }
        return signed;
      });

  /// 'done' | 'failed' | 'wait' | 'none'. Сбой сети — просто «ждём дальше»; оплачено — обновляем подписки.
  Future<String> payStatus() => _h('shop:status', () async {
        final id = store.str('vpnPay');
        if (id.isEmpty) return 'none';
        var res = 'wait';
        try {
          res = shop.payState(await _acct(() => api.paymentStatus(id)));
        } on AuthException {
          rethrow;
        } catch (_) {/* сеть — ждём дальше */}
        if (res == 'done' || res == 'failed') {
          await store.set({'vpnPay': ''});
          _log('shop', res == 'done' ? 'оплата подтверждена' : 'платёж отменён или истёк');
          if (res == 'done') {
            try {
              await _syncAccount();
            } catch (e) {
              _log('sub', errText(e));
            }
          }
          _push();
        }
        return res;
      });

  Future<void> payCancel() async {
    await store.set({'vpnPay': ''});
    _push();
  }

  // ---------- управление подпиской ----------

  /// Обновляет подписки после действия (заморозка, новая ссылка, смена тарифа). Сбой загрузки серверов не отменяет сделанное.
  Future<void> _refreshAccount() async {
    try {
      await _syncAccount();
    } on AuthException {
      rethrow;
    } catch (e) {
      _log('sub', errText(e));
    } finally {
      _push();
    }
  }

  String _fmtWhen(String s) => '${s.substring(8, 10)}.${s.substring(5, 7)} ${s.substring(11, 16)}';

  Future<void> freeze(int subId, bool on) => _h('acct:freeze', () async {
        final sid = _subFor(subId);
        final x = _subAt(subId)!;
        final url = (x['subscription_url'] ?? '').toString();
        if (on && url.isNotEmpty && url == store.str('subUrl') && (_status == VpnStatus.connected || _busy)) {
          if (_busy) throw AppError('Подождите, идёт подключение');
          await _disconnect(true); // замороженная подписка не работает: VPN отключаем
        }
        await _acct(() => on ? api.freeze(sid) : api.unfreeze(sid));
        _log('shop', on ? 'подписка заморожена' : 'подписка разморожена');
        await _refreshAccount();
      });

  Future<void> rotate(int subId) => _h('acct:rotate', () async {
        final sid = _subFor(subId);
        final x = _subAt(subId)!;
        final wait = shop.rotateWait(x['link_rotation_available_at']);
        if (wait.isNotEmpty) throw AppError('Ссылку можно обновить с ${_fmtWhen(wait)}');
        final url = (x['subscription_url'] ?? '').toString();
        final cur = url.isNotEmpty && url == store.str('subUrl');
        if (cur && (_busy || _status == VpnStatus.connected)) throw AppError('Чтобы обновить ссылку, сначала отключите VPN');
        final r = await _acct(() => api.rotateLink(sid));
        if (cur && r is Map && (r['subscription_url'] ?? '').toString().startsWith('https://')) {
          await store.set({'subUrl': r['subscription_url'], 'subRaw': '', 'subAt': 0});
        }
        _log('shop', 'ссылка подписки обновлена');
        await _refreshAccount();
      });

  Future<DevicesResult> devices(int subId) => _h('acct:devices', () async {
        final sid = _subFor(subId);
        final raw = await _acct(() => api.devices(sid));
        final devices = [for (final d in raw is List ? raw : const []) shop.deviceView(d)];
        var blocks = <BlockView>[];
        try {
          final b = await _acct(() => api.deviceBlocks(sid));
          blocks = [for (final x in b is List ? b : const []) shop.blockView(x)];
        } on AuthException {
          rethrow;
        } catch (_) {/* список отключённых не загрузился — остальное показываем */}
        return DevicesResult(devices: devices, blocks: blocks);
      });

  Future<void> deviceOff(int subId, int deviceId) => _h('acct:deviceOff', () async {
        final sid = _subFor(subId);
        await _acct(() => api.disconnectDevice(sid, deviceId));
        _log('shop', 'устройство отключено');
      });

  Future<void> deviceOn(int subId, String hwid) => _h('acct:deviceOn', () async {
        final sid = _subFor(subId);
        if (hwid.isEmpty || hwid.length > 128) throw AppError('Неверный идентификатор устройства');
        await _acct(() => api.unblockDevice(sid, hwid));
        _log('shop', 'устройство возвращено');
      });

  /// Ссылка подписки: наружу уходит только по запросу (показать или скопировать).
  String link(int subId) {
    final x = _subAt(subId);
    final u = x == null ? '' : (x['subscription_url'] ?? '').toString();
    if (!u.startsWith('https://')) throw AppError('У этой подписки нет ссылки');
    return u;
  }

  Future<CopyLinkResult> copyLink(int subId) => _h('acct:copyLink', () async {
        final u = link(subId);
        await Clipboard.setData(ClipboardData(text: u));
        final clear = store.flag('clipClear');
        if (clear) {
          Timer(const Duration(seconds: 60), () async {
            try {
              final cur = await Clipboard.getData(Clipboard.kTextPlain);
              if (cur?.text == u) await Clipboard.setData(const ClipboardData(text: '')); // чистим, только если там всё ещё наша ссылка
            } catch (_) {/* буфер занят */}
          });
        }
        return CopyLinkResult(clears: clear);
      });

  Future<List<TrafficPack>> packs(int subId) =>
      _h('acct:packs', () async => shop.packsView(await _acct(() => api.trafficPacks(_subFor(subId)))));

  Future<PayResult> packPay(int subId, int gb, String provider) => _h('acct:packPay', () {
        final sid = _subFor(subId);
        shop.validGb(gb);
        _needProvider(provider);
        return _createPayment(() => api.trafficIntent(sid, gb, provider));
      });

  Future<int> balance() => _h('acct:balance', () async => shop.balanceOf(await _acct(() => api.profile())));

  Future<PayResult> topup(int rub, String provider) => _h('acct:topup', () {
        final minor = shop.topupMinor(rub);
        _needProvider(provider);
        return _createPayment(() => api.topup(minor, provider));
      });

  Future<UpgradeOptions> upgradeOptions(int subId) => _h('acct:upgradeOptions', () async {
        final sid = _subFor(subId);
        final x = _subAt(subId);
        final cands = shop.upgradeCandidates(await _acct(() => api.plans()), x);
        final options = <UpgradeOption>[];
        var lastErr = '';
        for (final pl in cands) {
          try {
            options.add(shop.upgradeView(pl, await _acct(() => api.upgradeQuote(sid, pl.uuid))));
          } on AuthException {
            rethrow;
          } catch (e) {
            lastErr = errText(e);
          }
        }
        var balance = -1;
        try {
          balance = shop.balanceOf(await _acct(() => api.profile()));
        } on AuthException {
          rethrow;
        } catch (_) {/* баланс не узнали */}
        return UpgradeOptions(total: cands.length, options: options, balance: balance, lastErr: lastErr);
      });

  Future<void> upgrade(int subId, String planUuid) => _h('acct:upgrade', () async {
        final sid = _subFor(subId);
        _needId(planUuid, 'тариф');
        await _acct(() => api.upgrade(sid, planUuid));
        _log('shop', 'тариф изменён');
        await _refreshAccount();
      });

  // ---------- проверка скорости ----------

  Future<void> speedStart() async {
    if (_speed.running) return;
    final ctl = _speedCtl = SpeedCtl();
    _speed = const SpeedState(running: true, stage: 'Запуск…');
    _push();
    // Электрон брал системный прокси Windows: он включён только в режиме «системный прокси»
    final proxyPort = _status == VpnStatus.connected && _activeMode == VpnMode.system ? store.integer('httpPort') : 0;
    unawaited(runSpeedTest(ctl, (r, stage) {
      _speed = SpeedState(running: true, stage: stage, result: r);
      _push();
    }, proxyPort: proxyPort).then((r) {
      _speed = SpeedState(result: ctl.aborted ? null : r);
    }).catchError((Object e) {
      _log('speed', errText(e));
      _speed = SpeedState(error: errText(e));
    }).whenComplete(() {
      _speedCtl = null;
      _push();
    }));
  }

  Future<void> speedStop() async {
    _speedCtl?.abort();
  }

  // ---------- подключение ----------

  void _fail(String msg) {
    _status = VpnStatus.error;
    _error = msg;
    _activeServer = '';
    _activeMode = null;
    _log('vpn', msg.split('\n').first);
    _push();
  }

  /// Запускает копию приложения с правами администратора (окно UAC). true — копия запущена, эту можно закрывать.
  Future<bool> _relaunchElevated() async {
    try {
      final exe = Platform.resolvedExecutable;
      const args = ['--relaunched', '--connect'];
      String q(String x) => "'${x.replaceAll("'", "''")}'";
      final script = "\$ErrorActionPreference = 'Stop'; Start-Process -FilePath ${q(exe)} -ArgumentList ${args.map(q).join(',')} -Verb RunAs";
      final r = await Process.run('powershell.exe', ['-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-Command', script]);
      return r.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<void> _elevate() async {
    _busy = true;
    _error = '';
    _status = VpnStatus.connecting;
    _push();
    _log('tun', 'для режима TUN нужны права администратора, запрашиваю у Windows');
    final ok = await _relaunchElevated();
    if (ok) {
      await requestQuit?.call(); // новая копия сама подключится (--connect)
      return;
    }
    _busy = false;
    _fail('Для режима TUN нужны права администратора. Запрос Windows отклонён.');
  }

  Future<void> _stopAll() async {
    await tun.stop(); // сначала маршруты: трафик снова идёт напрямую
    await xray.stop();
    await sysproxy.restore();
  }

  Future<void> connect() => _connect(false);

  Future<void> _connect(bool manual) async {
    if (_busy || _status == VpnStatus.connected) return;
    final mode = this.mode;
    if (mode == VpnMode.tun && Platform.isWindows && !(await isProcessAdmin())) return _elevate();
    _busy = true;
    _error = '';
    _status = VpnStatus.connecting;
    _push();
    try {
      if (!sysproxy.supported()) throw AppError('Подключение работает только в Windows');
      if (_list.isEmpty) await _loadServers();
      if (_list.isEmpty) throw AppError('Нет серверов: добавьте подписку');
      var server = _list.firstWhere((x) => x.name == store.str('server'), orElse: () => _list.first);
      if (store.flag('autoBest') && _list.length > 1 && !manual) {
        // «сразу лучший сервер»: берём с минимальным пингом (при ручной смене сервера берём именно выбранный)
        if (!_servers.any((x) => (x.ping ?? 0) > 0)) {
          try {
            await _pingAll();
          } catch (_) {/* без пинга остаётся выбранный */}
        }
        final good = _servers.where((x) => (x.ping ?? 0) > 0).toList()..sort((a, b) => a.ping!.compareTo(b.ping!));
        if (good.isNotEmpty) {
          final bs = _list.where((x) => x.name == good.first.name);
          if (bs.isNotEmpty) server = bs.first;
        }
      }
      final socks = store.integer('socksPort'), http = store.integer('httpPort');
      var pins = <String, String>{};
      if (mode == VpnMode.tun) {
        if (!tun.available()) {
          throw AppError('Для режима TUN не найдены tun2socks.exe и wintun.dll. Переустановите приложение или выберите другой режим');
        }
        final hosts = allEndpoints(server).map((e) => e.$1).toList();
        if (hosts.isEmpty) throw AppError('Не удалось определить адрес сервера для режима TUN');
        pins = await tun.resolveHosts(hosts); // имя сервера нельзя резолвить уже внутри туннеля
      }
      final dnsIdx = store.integer('dns');
      final opts = CfgOpts(
        dns: dnsIdx,
        ipv6: store.flag('ipv6'),
        fragment: store.flag('fragment'),
        bypassRu: store.flag('bypassRu'),
        geoAvailable: xray.geoAvailable(),
        socksPort: socks,
        httpPort: http,
        tun: mode == VpnMode.tun,
        pins: pins,
        adBlock: store.flag('adBlock'),
        mux: store.flag('mux'),
        allowLan: store.flag('allowLan'),
        fragStrong: store.flag('fragStrong'),
        logLevel: store.str('logLevel'),
        customDirect: store.str('customDirect'),
      );
      await xray.start(buildConfig(server, opts), socks);
      if (mode == VpnMode.system) {
        try {
          await sysproxy.enable(http);
        } catch (e) {
          throw AppError('Не удалось включить системный прокси: ${errText(e)}');
        }
      } else if (mode == VpnMode.tun) {
        final di = dnsIdx >= 0 && dnsIdx < kDnsPresets.length ? dnsIdx : 0;
        await tun.start(socksPort: socks, ips: pins.values.toList(), dns: kDnsPresets[di].servers.first);
      }
      _status = VpnStatus.connected;
      _activeServer = server.name;
      _activeMode = mode;
      _log('vpn', 'подключено: ${server.name} (${_modeName(mode)})');
    } catch (e) {
      try {
        await _stopAll();
      } catch (_) {/* уже остановлено */}
      _fail(errText(e));
    } finally {
      _busy = false;
      _push();
    }
  }

  Future<void> disconnect() => _disconnect(false);

  Future<void> _disconnect(bool silent) async {
    if (_busy && !silent) return;
    _busy = true;
    _push();
    try {
      await _stopAll();
    } catch (e) {
      _log('vpn', 'ошибка при отключении: ${errText(e)}');
    }
    _status = VpnStatus.disconnected;
    _activeServer = '';
    _activeMode = null;
    _busy = false;
    if (!silent) _log('vpn', 'отключено');
    _push();
  }

  // ---------- настройки ----------

  Future<void> setSettings({
    VpnMode? mode,
    int? dns,
    bool? fragment,
    bool? ipv6,
    bool? bypassRu,
    bool? adBlock,
    bool? mux,
    bool? allowLan,
    bool? fragStrong,
    bool? autoBest,
    bool? autostart,
    bool? startHidden,
    bool? autoConnect,
    bool? closeToTray,
    bool? autoUpdate,
    bool? maskLink,
    bool? clipClear,
    String? logLevel,
    String? customDirect,
    int? socksPort,
    int? httpPort,
  }) =>
      _h('settings:set', () async {
        final next = <String, dynamic>{};
        if (mode != null) {
          if (_busy || _status == VpnStatus.connected) throw AppError('Режим можно менять только при отключённом VPN');
          next['mode'] = _modeName(mode);
        }
        if (dns != null && dns >= 0 && dns < kDnsPresets.length) next['dns'] = dns;
        final bools = <String, bool?>{
          'fragment': fragment, 'ipv6': ipv6, 'bypassRu': bypassRu, 'adBlock': adBlock, 'mux': mux, 'allowLan': allowLan,
          'fragStrong': fragStrong, 'autoBest': autoBest, 'autostart': autostart, 'startHidden': startHidden,
          'autoConnect': autoConnect, 'closeToTray': closeToTray, 'autoUpdate': autoUpdate, 'maskLink': maskLink, 'clipClear': clipClear,
        };
        bools.forEach((k, v) {
          if (v != null) next[k] = v;
        });
        if (logLevel != null) {
          if (!kLogLevels.contains(logLevel)) throw AppError('Неизвестный уровень журнала');
          next['logLevel'] = logLevel;
        }
        if (customDirect != null) {
          if (customDirect.length > 6000) throw AppError('Список слишком длинный');
          final d = parseDirect(customDirect);
          if (d.bad.isNotEmpty) {
            throw AppError('Не получилось разобрать: ${d.bad.take(3).join(', ')}. Нужны домены (example.com) или IPv4 (1.2.3.4, 10.0.0.0/8)');
          }
          if (d.domains.length + d.ips.length > 300) throw AppError('Не больше 300 записей');
          next['customDirect'] = [...d.domains, ...d.ips].join('\n');
        }
        bool validPort(int v) => v >= 1024 && v <= 65535;
        final sp = socksPort ?? store.integer('socksPort');
        final hp = httpPort ?? store.integer('httpPort');
        if (socksPort != null || httpPort != null) {
          if (!validPort(sp) || !validPort(hp)) throw AppError('Порт должен быть числом от 1024 до 65535');
          if (sp == hp) throw AppError('Порты SOCKS и HTTP должны отличаться');
          next['socksPort'] = sp;
          next['httpPort'] = hp;
        }
        await store.set(next);
        if (next.containsKey('autostart') && kReleaseMode && Platform.isWindows) {
          try {
            if (next['autostart'] == true) {
              await launchAtStartup.enable();
            } else {
              await launchAtStartup.disable();
            }
          } catch (e) {
            _log('autostart', errText(e));
          }
        }
        _push();
      });

  // ---------- прочее ----------

  Future<void> openCabinet() => _h('external:cabinet', () => _openUrl(kCabinetUrl));

  Future<void> copyLogs() => _h('log:copy', () => Clipboard.setData(ClipboardData(text: _logBuf.join('\n'))));

  Future<void> updCheck() async {
    unawaited(upd.check());
  }

  Future<void> updDownload() async {
    unawaited(upd.download());
  }

  Future<void> updInstall() => _h('update:install', () async {
        if (!await upd.install()) throw AppError('Обновление ещё не скачано');
        shutdownSync();
        await requestQuit?.call();
      });

  Future<void> updOpen() => _h('update:open', () => _openUrl(upd.pageUrl()));
}
