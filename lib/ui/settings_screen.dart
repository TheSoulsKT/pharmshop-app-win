// Настройки приложения: оформление, обновления, запуск, защита, журнал, выход.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/services/vpn_controller.dart';
import 'package:pharmshop_vpn/theme/app_theme.dart';
import 'package:pharmshop_vpn/theme/cats.dart';
import 'package:pharmshop_vpn/ui/speed_sheet.dart';
import 'package:pharmshop_vpn/ui/widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.onBack, this.onSplash});
  final VoidCallback onBack;

  /// Показать стартовую заставку ещё раз.
  final VoidCallback? onSplash;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool logsOpen = false;
  String err = '';

  Future<void> _set(Future<void> Function() f) async {
    try {
      await f();
      if (mounted) setState(() => err = '');
    } catch (e) {
      if (mounted) setState(() => err = errText(e));
    }
  }

  Widget _seg(AppTheme t, List<String> items, int cur, ValueChanged<int> on) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: t.card.withOpacity(.6), borderRadius: BorderRadius.circular(14 * kCorner), border: Border.all(color: t.line)),
        child: Row(children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => on(i),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(color: cur == i ? t.accent : Colors.transparent, borderRadius: BorderRadius.circular(10 * kCorner)),
                  child: Center(child: Text(items[i], style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: cur == i ? t.onAccent : t.text))),
                ),
              ),
            ),
        ]),
      );

  Widget _tile(AppTheme t, IconData icon, String label, Color color, VoidCallback on) => Expanded(
        child: Glass(
          radius: 18,
          margin: const EdgeInsets.all(4),
          padding: const EdgeInsets.symmetric(vertical: 14),
          onTap: on,
          child: Column(children: [
            Icon(icon, color: color),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.watch<VpnController>();
    final t = context.watch<AppTheme>();
    final s = c.settings;
    final u = c.update;
    final auto = u.mode == 'auto';
    final updLine = {
      UpdateStatus.idle: '',
      UpdateStatus.checking: 'Проверяем…',
      UpdateStatus.none: 'Установлена последняя версия',
      UpdateStatus.available: 'Доступна версия ${u.version}${auto ? '' : ' · автоустановка недоступна'}',
      UpdateStatus.downloading: 'Загрузка ${u.progress}%',
      UpdateStatus.ready: 'Версия ${u.version} скачана',
      UpdateStatus.error: u.error,
    }[u.status]!;
    String? actLabel;
    Future<void> Function()? act;
    if (u.status == UpdateStatus.available) {
      actLabel = auto ? 'Скачать' : 'Открыть страницу';
      act = auto ? c.updDownload : c.updOpen;
    } else if (u.status == UpdateStatus.ready) {
      actLabel = 'Установить и перезапустить';
      act = c.updInstall;
    }
    Widget sw(String title, String? sub, bool v, Future<void> Function(bool) f) => SwitchRow(title: title, sub: sub, value: v, onChanged: (x) => _set(() => f(x)));

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(padding: const EdgeInsets.fromLTRB(22, 6, 22, 28), children: [
          ScreenHead('Настройки', onBack: widget.onBack),
          if (c.status == VpnStatus.connected) const WarnBox(child: Text('Изменения применятся при следующем подключении.')),
          const SectionTitle('Оформление'),
          _seg(t, const ['Тёмная', 'Светлая', 'Как в системе'], const [1, 2, 0].indexOf(t.themeMode), (i) => t.setThemeMode(const [1, 2, 0][i])),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in kSkins)
              GestureDetector(
                onTap: () => t.setSkin(k.id),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: t.skinId == k.id ? t.accent.withOpacity(.18) : t.card.withOpacity(.6),
                    borderRadius: BorderRadius.circular(20 * kCorner),
                    border: Border.all(color: t.skinId == k.id ? t.accent : t.line),
                  ),
                  child: Text('${k.emoji}  ${k.title}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ),
          ]),
          const SectionTitle('Акцентный цвет'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            GestureDetector(
              onTap: () => t.setAccent(0),
              child: Container(
                width: 34, height: 34,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: SweepGradient(colors: [for (final a in kAccents) a.dark]), border: Border.all(color: t.accentId == 0 ? t.text : Colors.transparent, width: 2.5)),
              ),
            ),
            for (final a in kAccents)
              Tooltip(
                message: a.title,
                child: GestureDetector(
                  onTap: () => t.setAccent(a.id),
                  child: Container(width: 34, height: 34, decoration: BoxDecoration(shape: BoxShape.circle, color: a.dark, border: Border.all(color: t.accentId == a.id ? t.text : Colors.transparent, width: 2.5))),
                ),
              ),
          ]),
          const SectionTitle('Кот-аватарка'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < kCats.length; i++)
              GestureDetector(
                onTap: () => t.setCat(i),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
                  decoration: BoxDecoration(
                    color: t.cat == i ? t.accent.withOpacity(.18) : t.card.withOpacity(.6),
                    borderRadius: BorderRadius.circular(24 * kCorner),
                    border: Border.all(color: t.cat == i ? t.accent : t.line),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 36,
                      height: 36,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: kCats[i].bg),
                      child: OverflowBox(maxWidth: 46, maxHeight: 46, child: CatImage(i, size: 46)),
                    ),
                    const SizedBox(width: 8),
                    Text(kCats[i].title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
          ]),
          const SectionTitle('Размер текста'),
          _seg(t, const ['Мелкий', 'Обычный', 'Крупный'], t.textScale < 1 ? 0 : (t.textScale > 1 ? 2 : 1), (i) => t.setTextScale(const [.92, 1.0, 1.12][i])),
          const SectionTitle('Скругление углов'),
          _seg(t, const ['Острые', 'Обычные', 'Круглые'], t.corner.clamp(0, 2), (i) => t.setCorner(i)),
          const SizedBox(height: 4),
          SwitchRow(title: 'Сезонная плашка', sub: 'Поздравление на главном экране', value: !t.hideBanner, onChanged: (v) => t.setHideBanner(!v)),
          SwitchRow(title: 'Анимации', value: t.anim, onChanged: (v) => t.setAnim(v)),
          SwitchRow(title: 'Анимированный фон', sub: 'Снег, листья, звёзды и т. д. по теме', value: t.fx, onChanged: (v) => t.setFx(v)),
          Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 6), child: Text('Плотность фона', style: TextStyle(fontSize: 12, color: t.mute))),
          _seg(t, const ['Редкий', 'Обычный', 'Густой'], t.fxDensity.clamp(0, 2), (i) => t.setFxDensity(i)),
          if (widget.onSplash != null) Align(alignment: Alignment.centerLeft, child: Btn('Показать заставку', small: true, onTap: widget.onSplash)),
          const SectionTitle('Обновления'),
          Glass(
            radius: 18,
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Версия ${c.version}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (updLine.isNotEmpty) Text(updLine, style: TextStyle(fontSize: 12.5, color: u.status == UpdateStatus.error ? t.red : t.mute)),
                ]),
              ),
              if (actLabel != null)
                Btn(actLabel, small: true, primary: true, onTap: () => guard(context, act!))
              else
                Btn('Проверить', small: true, onTap: u.status == UpdateStatus.checking ? null : () => guard(context, c.updCheck)),
            ]),
          ),
          const SizedBox(height: 8),
          sw('Проверять обновления автоматически', 'Раз в 6 часов, из GitHub', s.autoUpdate, (v) => c.setSettings(autoUpdate: v)),
          const SectionTitle('Запуск'),
          sw('Запускать вместе с Windows', null, s.autostart, (v) => c.setSettings(autostart: v)),
          sw('Запускать свёрнутым в трей', null, s.startHidden, (v) => c.setSettings(startHidden: v)),
          sw('Подключаться при запуске', null, s.autoConnect, (v) => c.setSettings(autoConnect: v)),
          sw('Крестик сворачивает в трей', null, s.closeToTray, (v) => c.setSettings(closeToTray: v)),
          const SectionTitle('Защита'),
          sw('Прятать ссылку подписки', 'Показывается только после нажатия на неё', s.maskLink, (v) => c.setSettings(maskLink: v)),
          sw('Очищать буфер обмена после копирования ссылки', 'Через минуту', s.clipClear, (v) => c.setSettings(clipClear: v)),
          ErrBox(err),
          const SizedBox(height: 10),
          Row(children: [
            _tile(t, Icons.schedule, 'Журнал', const Color(0xFF22C1DC), () => setState(() => logsOpen = !logsOpen)),
            _tile(t, Icons.speed, 'Скорость', t.green, () => showSpeedSheet(context)),
            if (!c.guest) _tile(t, Icons.person_outline, 'Кабинет', const Color(0xFF8B7CFF), () => guard(context, c.openCabinet)),
            _tile(t, Icons.logout, c.guest ? 'Убрать ключ' : 'Выйти', t.red, () async {
              final ask = c.guest ? ('Убрать ключ?', 'Ключ подписки будет удалён с этого устройства.', 'Убрать') : ('Выйти из аккаунта?', 'Сохранённая подписка будет удалена.', 'Выйти');
              if (await confirmSheet(context, ask.$1, ask.$2, ok: ask.$3, danger: true) && context.mounted) {
                await guard(context, c.guest ? c.forgetKey : c.logout);
                widget.onBack();
              }
            }),
          ]),
          if (logsOpen) ...[
            Glass(
              radius: 16,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                height: 240,
                child: SingleChildScrollView(
                  reverse: true,
                  child: SelectableText(c.logs.isEmpty ? 'Журнал пуст' : c.logs.join('\n'), style: const TextStyle(fontFamily: 'Consolas', fontSize: 11.5, height: 1.35)),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerLeft, child: Btn('Скопировать журнал', small: true, onTap: () async {
              if (await guard(context, c.copyLogs) && context.mounted) toast(context, 'Журнал скопирован');
            })),
          ],
          Padding(padding: const EdgeInsets.only(top: 16), child: Text('Версия ${c.version}', style: TextStyle(color: t.mute, fontSize: 12))),
        ]),
      ),
    );
  }
}
