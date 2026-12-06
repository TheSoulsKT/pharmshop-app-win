// Главный экран: состояние VPN, кнопка подключения, режимы, подписка, список серверов.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/services/vpn_controller.dart';
import 'package:pharmshop_vpn/theme/app_theme.dart';
import 'package:pharmshop_vpn/services/shop.dart' show planName;
import 'package:pharmshop_vpn/ui/cat_hero.dart';
import 'package:pharmshop_vpn/ui/format.dart';
import 'package:pharmshop_vpn/ui/server_tile.dart';
import 'package:pharmshop_vpn/ui/speed_sheet.dart';
import 'package:pharmshop_vpn/ui/widgets.dart';

const _modeLabel = {VpnMode.system: 'системный прокси', VpnMode.tun: 'TUN', VpnMode.proxy: 'только прокси'};

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onPlans, required this.onVpnSettings});
  final VoidCallback onPlans, onVpnSettings;

  String _modeHint(VpnController c) {
    switch (c.mode) {
      case VpnMode.system:
        return 'Браузеры и большинство программ. Права администратора не нужны.';
      case VpnMode.tun:
        return 'Весь трафик компьютера, включая игры и программы без поддержки прокси. Нужны права администратора.';
      case VpnMode.proxy:
        return 'Системные настройки не меняются. В нужной программе укажите SOCKS5 127.0.0.1:${c.settings.socksPort} или HTTP 127.0.0.1:${c.settings.httpPort}.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<VpnController>();
    final t = th(context);
    final s = c.status;
    final connected = s == VpnStatus.connected;
    final canConnect = !(c.busy || (!connected && (c.servers.isEmpty || !c.xrayAvailable || !c.isWindows || (c.mode == VpnMode.tun && !c.tunAvailable))));
    final si = c.subInfo;
    final noSub = c.servers.isEmpty && !c.loading;

    HeroSpec hero;
    if (noSub) {
      hero = si != null && si.frozen
          ? const HeroSpec(cs: 1, title: 'Подписка заморожена', sub: 'Разморозьте её в разделе «Подписки», чтобы снова пользоваться VPN')
          : const HeroSpec(cs: 2, title: 'Нет активной подписки', sub: 'Оформите тариф в разделе «Подписки» — ключ появится здесь сразу после оплаты');
    } else {
      final plan = si != null && si.name.isNotEmpty ? planName(si.name) : '';
      if (connected) {
        hero = HeroSpec(cs: 0, title: 'Защита включена', sub: [plan, c.activeServer, _modeLabel[c.activeMode] ?? ''].where((x) => x.isNotEmpty).join(' · '));
      } else if (s == VpnStatus.connecting) {
        hero = const HeroSpec(cs: 4, title: 'Подключаемся…', sub: 'Кот просыпается, секунду');
      } else if (s == VpnStatus.error) {
        final e = c.error.split('\n').first;
        hero = HeroSpec(cs: 3, title: 'Не удалось подключиться', sub: e.isEmpty ? 'Попробуйте ещё раз' : (e.length > 90 ? e.substring(0, 90) : e));
      } else {
        hero = const HeroSpec(cs: 3, title: 'VPN выключен', sub: 'Нажмите «Подключить» — и кот проснётся');
      }
    }
    if (si != null && !noSub && hero.cs != 1 && hero.cs != 2) {
      hero = HeroSpec(cs: hero.cs, title: hero.title, sub: hero.sub, stats: [
        ('Осталось', si.lifetime ? 'Бессрочно' : (si.daysLeft != null ? '${si.daysLeft} ${daysWord(si.daysLeft!)}' : '—')),
        ('Действует до', si.lifetime ? '∞' : (fmtDate(si.endDate).isEmpty ? '—' : fmtDate(si.endDate))),
        ('Серверов', '${c.servers.length}'),
      ]);
    }

    return ListView(padding: const EdgeInsets.fromLTRB(22, 6, 22, 28), children: [
      _UpdateBanner(c),
      const SeasonBanner(),
      HeroHolder(spec: hero, status: s),
      const SizedBox(height: 14),
      // кнопка
      SizedBox(
        height: 58,
        child: Opacity(
          opacity: canConnect || s == VpnStatus.connecting ? 1 : .5,
          child: Material(
            color: connected ? t.red : t.accent,
            borderRadius: BorderRadius.circular(20 * kCorner),
            child: InkWell(
              borderRadius: BorderRadius.circular(20 * kCorner),
              onTap: !canConnect || s == VpnStatus.connecting ? null : () => guard(context, connected ? c.disconnect : c.connect),
              child: Center(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (s == VpnStatus.connecting) SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5, color: connected ? Colors.white : t.onAccent)) else Icon(Icons.power_settings_new, color: connected ? Colors.white : t.onAccent),
                  const SizedBox(width: 10),
                  Text(connected ? 'Отключить' : (s == VpnStatus.connecting ? 'Подключаемся…' : 'Подключить'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: connected ? Colors.white : t.onAccent)),
                ]),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      _modes(context, c, t),
      Padding(padding: const EdgeInsets.fromLTRB(6, 8, 6, 0), child: Text(_modeHint(c), textAlign: TextAlign.center, style: TextStyle(color: t.mute, fontSize: 12.5))),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: Btn('Настройки VPN', icon: Icons.tune, onTap: onVpnSettings)),
        const SizedBox(width: 10),
        Expanded(
          child: c.guest
              ? Btn('Сменить ключ', icon: Icons.vpn_key_outlined, onTap: () => _changeKey(context, c))
              : Btn('Подписки', icon: Icons.workspace_premium_outlined, onTap: onPlans),
        ),
      ]),
      const SizedBox(height: 8),
      Btn('Скорость и пинг', icon: Icons.speed, wide: true, onTap: () => showSpeedSheet(context)),
      if (c.mode == VpnMode.tun && c.isWindows && !c.isAdmin && !connected)
        const WarnBox(child: Text('При подключении Windows запросит права администратора, приложение перезапустится и подключится само.')),
      if (s == VpnStatus.error) ErrBox(c.error),
      _coreWarn(context, c),
      if (!c.isWindows) const WarnBox(child: Text('Подключение работает только в Windows. Здесь доступен просмотр серверов.')),
      if (si != null) _subCard(context, c, si, t),
      if (c.custom && !c.guest)
        Glass(
          margin: const EdgeInsets.only(top: 12),
          radius: 18,
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(children: [
            Expanded(child: Text('Используется своя подписка. Лучше пользоваться нашей.', style: TextStyle(color: t.mute, fontSize: 13))),
            Btn('Убрать', small: true, onTap: () => guard(context, c.customOff)),
          ]),
        ),
      // серверы
      Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 10),
        child: Row(children: [
          Text('Серверы', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: t.text)),
          const SizedBox(width: 8),
          Text(c.loading ? '· обновление…' : (c.fromCache ? '· из сохранённой копии' : ''), style: TextStyle(color: t.mute, fontSize: 12)),
          const Spacer(),
          if (!c.guest)
          IconButton(
            tooltip: 'Добавить свою подписку',
            icon: Icon(Icons.add_link, color: t.text),
            onPressed: () async {
              final v = await inputSheet(context, 'Своя подписка', hint: 'https://… или список ссылок vless:// …', lines: 3, ok: 'Добавить', note: 'Ссылка подписки или список серверов (vless, vmess, trojan, ss).');
              if (v != null && v.trim().isNotEmpty && context.mounted) guard(context, () => c.customSub(v));
            },
          ),
          Btn('Пинг', small: true, onTap: () => guard(context, c.pingAll)),
          const SizedBox(width: 6),
          Btn('Обновить', small: true, onTap: () => guard(context, c.refresh)),
        ]),
      ),
      for (final sv in c.servers) ServerTile(s: sv, selected: sv.name == c.selected, onTap: () => guard(context, () => c.select(sv.name))),
      if (c.servers.isEmpty && !c.loading)
        Glass(child: Column(children: [
          Text('Серверов пока нет', style: TextStyle(color: t.mute)),
          const SizedBox(height: 10),
          if (c.guest) Btn('Сменить ключ', primary: true, onTap: () => _changeKey(context, c)) else Btn('Открыть «Подписки»', primary: true, onTap: onPlans),
        ])),
    ]);
  }

  Future<void> _changeKey(BuildContext context, VpnController c) async {
    final v = await inputSheet(context, 'Ключ подписки', hint: 'https://… или vless://…', lines: 3, ok: 'Сохранить', note: 'Ссылка подписки PharmShop или другой подписки.');
    if (v != null && v.trim().isNotEmpty && context.mounted) guard(context, () => c.keyLogin(v));
  }

  Widget _modes(BuildContext context, VpnController c, AppTheme t) {
    final locked = c.busy || c.status == VpnStatus.connected;
    return Opacity(
      opacity: locked ? .55 : 1,
      child: Glass(
        radius: 16,
        padding: const EdgeInsets.all(4),
        child: Row(children: [
          for (final e in const [(VpnMode.system, 'Системный'), (VpnMode.tun, 'TUN'), (VpnMode.proxy, 'Прокси')])
            Expanded(
              child: GestureDetector(
                onTap: locked ? null : () => guard(context, () => c.setSettings(mode: e.$1)),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(color: c.mode == e.$1 ? t.accent : Colors.transparent, borderRadius: BorderRadius.circular(12 * kCorner)),
                  child: Center(child: Text(e.$2, style: TextStyle(fontWeight: FontWeight.w700, color: c.mode == e.$1 ? t.onAccent : t.text))),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _coreWarn(BuildContext context, VpnController c) {
    final needTun = c.mode == VpnMode.tun && c.isWindows && !c.tunAvailable;
    final core = c.core;
    final show = c.isWindows && (!c.xrayAvailable || needTun) && !(core.status == CoreStatus.done && core.error.isEmpty);
    if (!show) return const SizedBox.shrink();
    final what = !c.xrayAvailable ? 'ядро Xray' : 'компоненты TUN (tun2socks, wintun)';
    final text = core.status == CoreStatus.working
        ? 'Скачиваем компоненты… ${core.text}'
        : core.status == CoreStatus.error
            ? 'Не удалось скачать $what: ${core.error}'
            : core.error.isNotEmpty
                ? core.error
                : 'Не найдено: $what. Их можно скачать с GitHub.';
    return WarnBox(
      child: Row(children: [
        Expanded(child: Text(text)),
        if (core.status != CoreStatus.working) Btn(core.status == CoreStatus.error ? 'Повторить' : 'Скачать', small: true, onTap: () => guard(context, c.coreDownload)),
      ]),
    );
  }

  Widget _subCard(BuildContext context, VpnController c, SubInfo si, AppTheme t) {
    final line = si.lifetime ? 'Бессрочная' : (si.endDate.isNotEmpty ? 'Действует до ${fmtDate(si.endDate)}' : '');
    final ok = si.active && !si.frozen;
    final frac = si.hasLimit ? si.used! / si.limit! : 0.0;
    return Glass(
      margin: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(si.name.isEmpty ? 'Подписка' : si.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          Pill(si.frozen ? 'заморожена' : (si.active ? 'активна' : 'не активна'), color: ok ? t.green : t.red),
        ]),
        if (line.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(line, style: TextStyle(color: t.mute))),
        if (si.hasLimit) Padding(padding: const EdgeInsets.only(top: 10), child: Bar(frac, color: frac > .9 ? t.red : t.accent)),
        if (si.used != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(si.hasLimit ? '${fmtBytes(si.used)} из ${fmtBytes(si.limit)}' : 'Израсходовано ${fmtBytes(si.used)}', style: TextStyle(color: t.mute, fontSize: 12.5)),
          ),
      ]),
    );
  }
}

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner(this.c);
  final VpnController c;
  @override
  Widget build(BuildContext context) {
    final u = c.update;
    if (u.status != UpdateStatus.available && u.status != UpdateStatus.downloading && u.status != UpdateStatus.ready) return const SizedBox.shrink();
    final t = th(context);
    final auto = u.mode == 'auto';
    final title = u.status == UpdateStatus.downloading ? 'Загрузка обновления… ${u.progress}%' : (u.status == UpdateStatus.ready ? 'Версия ${u.version} скачана' : 'Доступна версия ${u.version}');
    String? label;
    Future<void> Function()? act;
    if (u.status == UpdateStatus.available) {
      label = auto ? 'Скачать' : 'Открыть страницу';
      act = auto ? c.updDownload : c.updOpen;
    } else if (u.status == UpdateStatus.ready) {
      label = 'Установить и перезапустить';
      act = c.updInstall;
    }
    return Glass(
      margin: const EdgeInsets.only(bottom: 12),
      glow: t.accent,
      child: Row(children: [
        Icon(Icons.bolt, color: t.accent, size: 28),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            if (u.notes.isNotEmpty && u.status == UpdateStatus.available) Text(u.notes, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: t.mute, fontSize: 12)),
            if (u.status == UpdateStatus.downloading) Padding(padding: const EdgeInsets.only(top: 6), child: Bar(u.progress / 100)),
          ]),
        ),
        if (label != null) Btn(label, small: true, primary: true, onTap: () => guard(context, act!)),
      ]),
    );
  }
}
