// Экран входа: Telegram, почта (с регистрацией и сбросом пароля) или ключ подписки без регистрации.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/services/vpn_controller.dart';
import 'package:pharmshop_vpn/theme/app_theme.dart';
import 'package:pharmshop_vpn/ui/cat_hero.dart';
import 'package:pharmshop_vpn/ui/widgets.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  int tab = 0;
  String err = '';
  bool busy = false;

  // Telegram
  TgStartInfo? tg;
  Timer? _timer;
  bool _polling = false;

  final email = TextEditingController(), pass = TextEditingController(), url = TextEditingController();

  @override
  void dispose() {
    _timer?.cancel();
    email.dispose();
    pass.dispose();
    url.dispose();
    super.dispose();
  }

  void _stopTg() {
    _timer?.cancel();
    _timer = null;
    if (mounted) setState(() => tg = null);
  }

  Future<void> _startTg() async {
    final c = context.read<VpnController>();
    setState(() {
      err = '';
      busy = true;
    });
    try {
      final info = await c.tgStart();
      if (!mounted) return;
      setState(() {
        tg = info;
        busy = false;
      });
      final until = DateTime.now().add(Duration(seconds: info.expiresIn));
      _timer = Timer.periodic(const Duration(seconds: 2), (_) async {
        if (_polling) return;
        if (DateTime.now().isAfter(until)) {
          _stopTg();
          setState(() => err = 'Время входа истекло. Попробуйте ещё раз.');
          return;
        }
        _polling = true;
        try {
          final s = await c.tgPoll(info.pollId);
          if (s == 'confirmed') {
            _stopTg();
          } else if (s != 'pending') {
            _stopTg();
            if (mounted) setState(() => err = 'Вход не подтверждён или срок истёк. Попробуйте ещё раз.');
          }
        } catch (e) {
          _stopTg();
          if (mounted) setState(() => err = errText(e));
        }
        _polling = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          err = errText(e);
          busy = false;
        });
      }
    }
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      err = '';
      busy = true;
    });
    try {
      await f();
    } catch (e) {
      if (mounted) setState(() => err = errText(e));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.read<VpnController>();
    final t = th(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: ListView(padding: const EdgeInsets.fromLTRB(22, 10, 22, 28), children: [
          const HeroHolder(spec: HeroSpec(cs: 2, title: 'Войдите в VPN', sub: 'Через Telegram, по почте или просто по ключу подписки')),
          if (tab != 2) _keyCard(t),
          if (tab != 2) const SizedBox(height: 14),
          Glass(
            radius: 16,
            padding: const EdgeInsets.all(4),
            child: Row(children: [
              for (final e in const [(0, 'Telegram'), (1, 'Почта'), (2, 'По ключу')])
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      _stopTg();
                      setState(() {
                        tab = e.$1;
                        err = '';
                      });
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(color: tab == e.$1 ? t.accent : Colors.transparent, borderRadius: BorderRadius.circular(12 * kCorner)),
                      child: Center(child: Text(e.$2, style: TextStyle(fontWeight: FontWeight.w700, color: tab == e.$1 ? t.onAccent : t.text))),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 16),
          if (tab == 0) _tgPane(c, t),
          if (tab == 1) _mailPane(c),
          if (tab == 2) _urlPane(c, t),
          ErrBox(err),
          const SizedBox(height: 8),
          Center(child: LinkBtn('Открыть личный кабинет на сайте', onTap: () => guard(context, c.openCabinet))),
        ]),
      ),
    );
  }

  /// Крупная карточка: войти без регистрации, просто вставив ключ подписки.
  Widget _keyCard(AppTheme t) {
    final r = BorderRadius.circular(18 * kCorner);
    return GestureDetector(
      onTap: () {
        _stopTg();
        setState(() {
          tab = 2;
          err = '';
        });
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          decoration: BoxDecoration(
            borderRadius: r,
            gradient: LinearGradient(colors: [t.accent.withOpacity(.22), t.accent.withOpacity(.08)]),
            border: Border.all(color: t.accent, width: 1.5),
          ),
          child: Row(children: [
            Container(width: 42, height: 42, decoration: BoxDecoration(color: t.accent, borderRadius: BorderRadius.circular(13 * kCorner)), child: Icon(Icons.vpn_key_rounded, color: t.onAccent)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Есть ключ подписки?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: t.text)),
                const SizedBox(height: 2),
                Text('Войти без регистрации: вставьте свой ключ или ключ PharmShop', style: TextStyle(fontSize: 12.5, height: 1.3, color: t.mute)),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: t.accent),
          ]),
        ),
      ),
    );
  }

  Widget _tgPane(VpnController c, AppTheme t) {
    if (tg == null) return Btn('Войти через Telegram', primary: true, wide: true, busy: busy, onTap: _startTg);
    return Glass(
      child: Column(children: [
        const Text('Откройте бота в Telegram и подтвердите вход.'),
        if (tg!.number != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text('Код: ${tg!.number}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 2))),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Btn('Открыть бота снова', onTap: () => guard(context, c.tgReopen)),
          const SizedBox(width: 10),
          Btn('Отмена', ghost: true, onTap: _stopTg),
        ]),
      ]),
    );
  }

  Widget _mailPane(VpnController c) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.username], decoration: fieldDeco(context, 'Почта')),
      const SizedBox(height: 10),
      TextField(controller: pass, obscureText: true, autofillHints: const [AutofillHints.password], onSubmitted: (_) => _mailGo(c), decoration: fieldDeco(context, 'Пароль')),
      const SizedBox(height: 12),
      Btn('Войти', primary: true, wide: true, busy: busy, onTap: () => _mailGo(c)),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        LinkBtn('Регистрация', onTap: () => _authSheet(c, register: true)),
        LinkBtn('Забыли пароль?', onTap: () => _authSheet(c, register: false)),
      ]),
    ]);
  }

  void _mailGo(VpnController c) => _run(() => c.loginEmail(email.text, pass.text));

  Widget _urlPane(VpnController c, AppTheme t) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: url, minLines: 1, maxLines: 3, decoration: fieldDeco(context, 'https://… или vless://…', label: 'Ключ подписки')),
      const SizedBox(height: 12),
      Btn('Продолжить без регистрации', primary: true, wide: true, busy: busy, onTap: () => _run(() => c.keyLogin(url.text))),
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(
          'Подойдёт ключ PharmShop или любой другой подписки. Без аккаунта нет личного кабинета: нельзя покупать, продлевать и замораживать подписки. Это появится после входа через Telegram или почту. Настройки VPN доступны и так.',
          style: TextStyle(color: t.mute, fontSize: 12.5, height: 1.4),
        ),
      ),
    ]);
  }

  /// Регистрация и сброс пароля: почта → код из письма → пароль.
  Future<void> _authSheet(VpnController c, {required bool register}) async {
    final em = TextEditingController(text: email.text), pw = TextEditingController(), code = TextEditingController();
    var step = 0, loading = false, msg = '';
    await sheet<void>(context, (ctx) => StatefulBuilder(builder: (ctx, set) {
          Future<void> go() async {
            set(() {
              loading = true;
              msg = '';
            });
            try {
              if (step == 0) {
                if (register) {
                  await c.regRequest(em.text, pw.text);
                } else {
                  await c.resetRequest(em.text);
                }
                set(() => step = 1);
              } else if (register) {
                await c.regConfirm(em.text, code.text, pw.text);
                if (ctx.mounted) Navigator.pop(ctx);
              } else {
                final signed = await c.resetConfirm(em.text, code.text, pw.text);
                if (ctx.mounted) Navigator.pop(ctx);
                if (!signed && mounted) toast(context, 'Пароль изменён. Теперь войдите.');
              }
            } catch (e) {
              set(() => msg = errText(e));
            }
            set(() => loading = false);
          }

          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(register ? 'Регистрация' : 'Сброс пароля', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(controller: em, enabled: step == 0, keyboardType: TextInputType.emailAddress, decoration: fieldDeco(ctx, 'Почта')),
            const SizedBox(height: 10),
            if (step == 0 && register) TextField(controller: pw, obscureText: true, decoration: fieldDeco(ctx, 'Пароль (от 6 символов)')),
            if (step == 1) ...[
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Мы отправили код на почту.', style: TextStyle(color: th(ctx).mute))),
              TextField(controller: code, decoration: fieldDeco(ctx, 'Код из письма')),
              const SizedBox(height: 10),
              if (!register) TextField(controller: pw, obscureText: true, decoration: fieldDeco(ctx, 'Новый пароль (от 6 символов)')),
            ],
            ErrBox(msg),
            const SizedBox(height: 14),
            Btn(step == 0 ? 'Получить код' : (register ? 'Подтвердить' : 'Сменить пароль'), primary: true, wide: true, busy: loading, onTap: go),
          ]);
        }));
    em.dispose();
    pw.dispose();
    code.dispose();
  }
}
