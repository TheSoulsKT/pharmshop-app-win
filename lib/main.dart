// Точка входа: окно, трей, единственный экземпляр, запуск контроллера.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/services/vpn_controller.dart';
import 'package:pharmshop_vpn/theme/app_theme.dart';
import 'package:pharmshop_vpn/ui/app_shell.dart';

const _lockPort = 47213; // локальный порт-«замок»: второй запуск только показывает окно первого

ServerSocket? _lock;
Future<void> Function()? _showWindow;

/// true — мы единственный экземпляр. Копия с правами администратора ждёт, пока выйдет прежняя.
Future<bool> _acquireLock(bool relaunched) async {
  final tries = relaunched ? 25 : 1;
  for (var i = 0; i < tries; i++) {
    try {
      _lock = await ServerSocket.bind(InternetAddress.loopbackIPv4, _lockPort);
      _lock!.listen((s) {
        s.destroy();
        _showWindow?.call();
      });
      return true;
    } catch (_) {
      if (i == tries - 1) break;
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
  }
  try {
    final s = await Socket.connect(InternetAddress.loopbackIPv4, _lockPort, timeout: const Duration(seconds: 1));
    s.destroy();
  } catch (_) {/* первый экземпляр не отвечает */}
  return false;
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final relaunched = args.contains('--relaunched');
  final connectArg = args.contains('--connect');
  final hiddenArg = args.contains('--hidden');

  if (!await _acquireLock(relaunched)) exit(0);

  final isDesktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  if (isDesktop) await windowManager.ensureInitialized();

  final ctl = await VpnController.create(relaunched: relaunched);
  final theme = AppTheme(ctl.store, () => WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark);
  WidgetsBinding.instance.platformDispatcher.onPlatformBrightnessChanged = () => theme.platformChanged();

  var quitting = false;
  Future<void> quit() async {
    if (quitting) return;
    quitting = true;
    ctl.shutdownSync();
    try {
      await trayManager.destroy();
    } catch (_) {/* не критично */}
    await _lock?.close();
    if (isDesktop) await windowManager.destroy();
    exit(0);
  }

  ctl.requestQuit = quit;

  final app = _App(ctl: ctl, theme: theme, quit: quit, startHidden: hiddenArg || ctl.store.flag('startHidden'));
  runApp(MultiProvider(providers: [
    ChangeNotifierProvider<VpnController>.value(value: ctl),
    ChangeNotifierProvider<AppTheme>.value(value: theme),
  ], child: app));

  unawaited(ctl.init(connectArg: connectArg));
}

class _App extends StatefulWidget {
  const _App({required this.ctl, required this.theme, required this.quit, required this.startHidden});
  final VpnController ctl;
  final AppTheme theme;
  final Future<void> Function() quit;
  final bool startHidden;
  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> with WindowListener, TrayListener {
  String _trayKey = '';
  bool get _desktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    if (!_desktop) return;
    windowManager.addListener(this);
    trayManager.addListener(this);
    _showWindow = _show;
    widget.ctl.addListener(_updateTray);
    _setup();
  }

  Future<void> _setup() async {
    await windowManager.setPreventClose(true);
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(size: Size(440, 760), minimumSize: Size(380, 560), center: true, title: 'PharmShop VPN'),
      () async {
        if (!widget.startHidden) {
          await windowManager.show();
          await windowManager.focus();
        }
      },
    );
    try {
      await trayManager.setIcon(Platform.isWindows ? 'assets/icon.ico' : 'assets/tray.png');
    } catch (_) {/* без значка в трее приложение работает */}
    await _updateTray(force: true);
  }

  Future<void> _show() async {
    await windowManager.show();
    await windowManager.restore();
    await windowManager.focus();
  }

  Future<void> _updateTray({bool force = false}) async {
    final c = widget.ctl;
    final on = c.status == VpnStatus.connected;
    final key = '${c.status}|${c.busy}|${c.servers.isNotEmpty}|${c.activeServer}';
    if (!force && key == _trayKey) return;
    _trayKey = key;
    try {
      await trayManager.setToolTip(on ? 'PharmShop VPN: подключено (${c.activeServer})' : 'PharmShop VPN: отключено');
      await trayManager.setContextMenu(Menu(items: [
        MenuItem(key: 'open', label: 'Открыть'),
        MenuItem(key: 'toggle', label: on ? 'Отключить' : 'Подключить', disabled: c.busy || (!on && c.servers.isEmpty)),
        MenuItem.separator(),
        MenuItem(key: 'exit', label: 'Выход'),
      ]));
    } catch (_) {/* трей недоступен */}
  }

  @override
  void onTrayIconMouseDown() => _show();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem item) {
    switch (item.key) {
      case 'open':
        _show();
        break;
      case 'toggle':
        (widget.ctl.status == VpnStatus.connected ? widget.ctl.disconnect() : widget.ctl.connect()).catchError((_) {});
        break;
      case 'exit':
        widget.quit();
        break;
    }
  }

  @override
  void onWindowClose() async {
    if (widget.ctl.store.flag('closeToTray')) {
      await windowManager.hide();
    } else {
      await widget.quit();
    }
  }

  @override
  void dispose() {
    if (_desktop) {
      windowManager.removeListener(this);
      trayManager.removeListener(this);
      widget.ctl.removeListener(_updateTray);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppTheme>();
    return MaterialApp(
      title: 'PharmShop VPN',
      debugShowCheckedModeBanner: false,
      theme: t.material(),
      builder: (ctx, child) => MediaQuery(data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(t.textScale)), child: child!),
      home: const AppShell(),
    );
  }
}
