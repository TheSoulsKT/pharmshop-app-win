// Общие элементы интерфейса: стеклянные карточки, кнопки, переключатели, всплывающие окна.
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/theme/app_theme.dart';

AppTheme th(BuildContext c, {bool listen = true}) => Provider.of<AppTheme>(c, listen: listen);

/// Стеклянная поверхность.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 22, this.glow, this.onTap, this.margin});
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets? margin;
  final double radius;
  final Color? glow;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = th(context);
    final edge = glow == null ? t.text.withOpacity(.11) : Color.alphaBlend(glow!.withOpacity(.38), t.text.withOpacity(.05));
    final body = ClipRRect(
      borderRadius: BorderRadius.circular(radius * kCorner),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: t.card.withOpacity(t.light ? .85 : .62),
            borderRadius: BorderRadius.circular(radius * kCorner),
            border: Border.all(color: edge),
            gradient: glow == null ? null : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [glow!.withOpacity(.18), Colors.transparent], stops: const [0, .62]),
          ),
          child: child,
        ),
      ),
    );
    final w = onTap == null ? body : GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: body);
    return Padding(padding: margin ?? EdgeInsets.zero, child: w);
  }
}

/// Кнопка: обычная, главная (primary) или «призрачная».
class Btn extends StatelessWidget {
  const Btn(this.label, {super.key, this.onTap, this.primary = false, this.ghost = false, this.small = false, this.wide = false, this.icon, this.busy = false, this.danger = false});
  final String label;
  final VoidCallback? onTap;
  final bool primary, ghost, small, wide, busy, danger;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = th(context);
    final bg = primary ? t.accent : (ghost ? Colors.transparent : t.card.withOpacity(.7));
    final fg = primary ? t.onAccent : (danger ? t.red : t.text);
    final child = Row(mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (busy)
        SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
      else if (icon != null)
        Icon(icon, size: small ? 16 : 18, color: fg),
      if (busy || icon != null) const SizedBox(width: 8),
      Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: small ? 13 : 15))),
    ]);
    return Opacity(
      opacity: onTap == null && !busy ? .5 : 1,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14 * kCorner), side: BorderSide(color: primary ? Colors.transparent : t.text.withOpacity(.11))),
        child: InkWell(
          borderRadius: BorderRadius.circular(14 * kCorner),
          onTap: busy ? null : onTap,
          child: Padding(padding: EdgeInsets.symmetric(horizontal: small ? 12 : 18, vertical: small ? 8 : 13), child: child),
        ),
      ),
    );
  }
}

class LinkBtn extends StatelessWidget {
  const LinkBtn(this.label, {super.key, this.onTap});
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => TextButton(onPressed: onTap, child: Text(label, style: TextStyle(color: th(context).accent, fontSize: 13)));
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
        child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: th(context).mute)),
      );
}

class SwitchRow extends StatelessWidget {
  const SwitchRow({super.key, required this.title, this.sub, required this.value, required this.onChanged});
  final String title;
  final String? sub;
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) {
    final t = th(context);
    return Glass(
      radius: 16,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
            if (sub != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub!, style: TextStyle(fontSize: 12, color: t.mute))),
          ]),
        ),
        Switch(value: value, onChanged: onChanged, activeColor: t.onAccent, activeTrackColor: t.accent),
      ]),
    );
  }
}

class ErrBox extends StatelessWidget {
  const ErrBox(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    final t = th(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: t.red.withOpacity(.12), borderRadius: BorderRadius.circular(14 * kCorner), border: Border.all(color: t.red.withOpacity(.4))),
      child: Text(text, style: TextStyle(color: t.red, fontSize: 13)),
    );
  }
}

class WarnBox extends StatelessWidget {
  const WarnBox({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final t = th(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: t.amber.withOpacity(.12), borderRadius: BorderRadius.circular(14 * kCorner), border: Border.all(color: t.amber.withOpacity(.4))),
      child: DefaultTextStyle.merge(style: TextStyle(fontSize: 13, color: t.text), child: child),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = color ?? th(context).accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: c.withOpacity(.16), borderRadius: BorderRadius.circular(20 * kCorner)),
      child: Text(text, style: TextStyle(color: c, fontSize: 11.5, fontWeight: FontWeight.w700)),
    );
  }
}

/// Тонкая полоса прогресса.
class Bar extends StatelessWidget {
  const Bar(this.value, {super.key, this.color});
  final double value;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final t = th(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(6 * kCorner),
      child: LinearProgressIndicator(value: value.clamp(0, 1), minHeight: 6, backgroundColor: t.text.withOpacity(.1), color: color ?? t.accent),
    );
  }
}

/// Фон-«сияние»: цвет следует за состоянием VPN.
class AuroraBg extends StatelessWidget {
  const AuroraBg({super.key, required this.glow, required this.child});
  final Color glow;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final t = th(context);
    return Stack(children: [
      Positioned.fill(child: ColoredBox(color: t.bg)),
      Positioned.fill(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 900),
          decoration: BoxDecoration(
            gradient: RadialGradient(center: const Alignment(-.8, -1.0), radius: 1.1, colors: [glow.withOpacity(t.light ? .22 : .30), Colors.transparent]),
          ),
        ),
      ),
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(.2, 1.3), radius: 1.0, colors: [glow.withOpacity(t.light ? .14 : .20), Colors.transparent])),
        ),
      ),
      child,
    ]);
  }
}

// ---------- сообщения и окна ----------

void toast(BuildContext c, String msg) {
  final t = th(c, listen: false);
  final m = ScaffoldMessenger.maybeOf(c);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(SnackBar(
    content: Text(msg, style: TextStyle(color: t.text)),
    backgroundColor: t.card,
    behavior: SnackBarBehavior.floating,
    duration: const Duration(seconds: 4),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14 * kCorner), side: BorderSide(color: t.line)),
  ));
}

/// Выполняет действие и показывает ошибку тостом. Возвращает true, если всё прошло.
Future<bool> guard(BuildContext c, Future<dynamic> Function() f) async {
  try {
    await f();
    return true;
  } catch (e) {
    if (c.mounted) toast(c, errText(e));
    return false;
  }
}

Future<T?> sheet<T>(BuildContext c, Widget Function(BuildContext) b) {
  final t = th(c, listen: false);
  return showModalBottomSheet<T>(
    context: c,
    isScrollControlled: true,
    backgroundColor: t.card,
    constraints: const BoxConstraints(maxWidth: 520),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
      child: SingleChildScrollView(child: b(ctx)),
    ),
  );
}

Future<bool> confirmSheet(BuildContext c, String title, String text, {String ok = 'Продолжить', bool danger = false}) async {
  final r = await sheet<bool>(c, (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text(text, style: TextStyle(color: th(ctx).mute)),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: Btn('Отмена', onTap: () => Navigator.pop(ctx, false))),
          const SizedBox(width: 10),
          Expanded(child: Btn(ok, primary: !danger, danger: danger, onTap: () => Navigator.pop(ctx, true))),
        ]),
      ]));
  return r == true;
}

/// Выбор из списка. Возвращает индекс.
Future<int?> pickSheet(BuildContext c, String title, List<String> items, {int? current}) {
  return sheet<int>(c, (ctx) {
    final t = th(ctx);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      for (var i = 0; i < items.length; i++)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(items[i]),
          trailing: i == current ? Icon(Icons.check, color: t.accent) : null,
          onTap: () => Navigator.pop(ctx, i),
        ),
    ]);
  });
}

Future<String?> inputSheet(BuildContext c, String title, {String hint = '', String ok = 'Готово', String initial = '', int lines = 1, TextInputType? type, String? note}) {
  final ctl = TextEditingController(text: initial);
  return sheet<String>(c, (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
        if (note != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(note, style: TextStyle(color: th(ctx).mute, fontSize: 13))),
        const SizedBox(height: 12),
        TextField(controller: ctl, autofocus: true, minLines: lines, maxLines: lines == 1 ? 1 : lines + 3, keyboardType: type, decoration: fieldDeco(ctx, hint)),
        const SizedBox(height: 14),
        Btn(ok, primary: true, wide: true, onTap: () => Navigator.pop(ctx, ctl.text)),
      ]));
}

InputDecoration fieldDeco(BuildContext c, String hint, {String? label}) {
  final t = th(c, listen: false);
  OutlineInputBorder b(Color col) => OutlineInputBorder(borderRadius: BorderRadius.circular(14 * kCorner), borderSide: BorderSide(color: col));
  return InputDecoration(
    hintText: hint,
    labelText: label,
    filled: true,
    fillColor: t.bg.withOpacity(.5),
    border: b(t.line),
    enabledBorder: b(t.line),
    focusedBorder: b(t.accent),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
  );
}

/// Заголовок экрана с кнопкой «Назад».
class ScreenHead extends StatelessWidget {
  const ScreenHead(this.title, {super.key, required this.onBack});
  final String title;
  final VoidCallback onBack;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.6))),
          Btn('Назад', small: true, onTap: onBack),
        ]),
      );
}
