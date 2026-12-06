// Каркас окна: шапка, фон с «сиянием» по состоянию VPN и переключение экранов.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/services/vpn_controller.dart';
import 'package:pharmshop_vpn/theme/app_theme.dart';
import 'package:pharmshop_vpn/ui/fx_background.dart';
import 'package:pharmshop_vpn/ui/home_screen.dart';
import 'package:pharmshop_vpn/ui/login_screen.dart';
import 'package:pharmshop_vpn/ui/plans_screen.dart';
import 'package:pharmshop_vpn/ui/settings_screen.dart';
import 'package:pharmshop_vpn/ui/splash.dart';
import 'package:pharmshop_vpn/ui/vpn_settings_screen.dart';
import 'package:pharmshop_vpn/ui/widgets.dart';

enum Screen { main, plans, vpn, settings }

class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  Screen screen = Screen.main;
  late bool _splash;

  @override
  void initState() {
    super.initState();
    _splash = !context.read<VpnController>().store.flag('introSeen'); // заставка — один раз при первом запуске
  }

  void _splashDone() {
    context.read<VpnController>().store.set({'introSeen': true});
    if (mounted) setState(() => _splash = false);
  }

  void _go(Screen s) => setState(() => screen = s);

  @override
  Widget build(BuildContext context) {
    final c = context.watch<VpnController>();
    final t = th(context);
    final needLogin = !c.hasSub && !c.loggedIn;
    if (needLogin && screen != Screen.main) screen = Screen.main;
    if (c.guest && screen == Screen.plans) screen = Screen.main; // покупка, заморозка и продление — только из кабинета
    final glow = c.status == VpnStatus.connected ? t.green : (c.status == VpnStatus.error ? t.red : t.accent);

    Widget body;
    if (needLogin) {
      body = const LoginScreen();
    } else {
      switch (screen) {
        case Screen.main:
          body = HomeScreen(onPlans: () => _go(Screen.plans), onVpnSettings: () => _go(Screen.vpn));
          break;
        case Screen.plans:
          body = PlansScreen(onBack: () => _go(Screen.main));
          break;
        case Screen.vpn:
          body = VpnSettingsScreen(onBack: () => _go(Screen.main));
          break;
        case Screen.settings:
          body = SettingsScreen(onBack: () => _go(Screen.main), onSplash: () => setState(() => _splash = true));
          break;
      }
    }

    final scaffold = Scaffold(
      backgroundColor: t.bg,
      body: AuroraBg(
        glow: glow,
        child: Stack(children: [
          const Positioned.fill(child: FxBackground()),
          SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 14, 6),
              child: Row(children: [
                ClipRRect(borderRadius: BorderRadius.circular(9 * kCorner), child: Image.asset('assets/logo.png', width: 28, height: 28)),
                const SizedBox(width: 10),
                const Text('PharmShop VPN', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -.3)),
                const Spacer(),
                if (!needLogin)
                  IconButton(
                    tooltip: 'Настройки',
                    icon: Icon(Icons.settings_outlined, color: t.text),
                    style: IconButton.styleFrom(backgroundColor: t.card.withOpacity(.7), side: BorderSide(color: t.line)),
                    onPressed: () => _go(screen == Screen.settings ? Screen.main : Screen.settings),
                  ),
              ]),
            ),
            Expanded(child: AnimatedSwitcher(duration: const Duration(milliseconds: 180), child: KeyedSubtree(key: ValueKey('$needLogin-$screen'), child: body))),
          ]),
          ),
        ]),
      ),
    );
    if (!_splash) return scaffold;
    return Stack(children: [scaffold, Positioned.fill(child: SplashOverlay(onDone: _splashDone))]);
  }
}
