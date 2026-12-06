// Строка сервера: флаг, название, тип подключения, шкала пинга.
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/theme/app_theme.dart';
import 'package:pharmshop_vpn/ui/widgets.dart';

bool _ri(int c) => c >= 0x1F1E6 && c <= 0x1F1FF;

/// (код страны или '', название без флага).
(String, String) splitName(String name) {
  final t = name.trim();
  final cps = t.runes.toList();
  if (cps.length >= 2 && _ri(cps[0]) && _ri(cps[1])) {
    final code = String.fromCharCodes([cps[0] - 0x1F1E6 + 65, cps[1] - 0x1F1E6 + 65]);
    final rest = String.fromCharCodes(cps.sublist(2)).trim().replaceFirst(RegExp(r'^[-|·—\s]+'), '').trim();
    return (code, rest.isEmpty ? t : rest);
  }
  final m = RegExp(r'(?:^|[\s\[(|_-])([A-Z]{2})(?:[\s\])|_-]|\d|$)').firstMatch(t);
  return (m?.group(1) ?? '', t);
}

class FlagIcon extends StatelessWidget {
  const FlagIcon(this.code, {super.key, this.size = 44});
  final String code;
  final double size;
  @override
  Widget build(BuildContext context) {
    final t = th(context);
    final globe = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: t.accent.withOpacity(.15)),
      child: Icon(Icons.public, size: size * .56, color: t.accent),
    );
    if (code.isEmpty) return globe;
    // Круглый флаг с тонким кольцом и мягкой тенью; файлы лежат в assets/flags/xx.svg (имена строчными).
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: t.text.withOpacity(.14), width: 1.5),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(.28), blurRadius: 10, offset: const Offset(0, 3))],
      ),
      child: ClipOval(
        child: SvgPicture.asset('assets/flags/${code.toLowerCase()}.svg', width: size, height: size, fit: BoxFit.cover, placeholderBuilder: (_) => globe,
            errorBuilder: (_, __, ___) => globe),
      ),
    );
  }
}

class PingMeter extends StatelessWidget {
  const PingMeter(this.ping, {super.key});
  final int? ping;
  @override
  Widget build(BuildContext context) {
    final t = th(context);
    final p = ping;
    final lvl = p == null ? -1 : (p < 0 ? 0 : (p < 120 ? 3 : (p < 300 ? 2 : 1)));
    final col = p == null ? t.mute : (p < 0 ? t.red : (p < 120 ? t.green : (p < 300 ? t.amber : t.red)));
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(p == null ? '' : (p < 0 ? 'нет ответа' : '$p мс'), style: TextStyle(fontSize: 12, color: col)),
      const SizedBox(width: 6),
      for (var i = 1; i <= 3; i++)
        Container(
          width: 4,
          height: 6.0 + i * 4,
          margin: const EdgeInsets.only(left: 2),
          decoration: BoxDecoration(color: i <= lvl ? col : t.text.withOpacity(.15), borderRadius: BorderRadius.circular(2 * kCorner)),
        ),
    ]);
  }
}

class ServerTile extends StatelessWidget {
  const ServerTile({super.key, required this.s, required this.selected, required this.onTap});
  final ServerView s;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = th(context);
    final (code, title) = splitName(s.name);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Glass(
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        glow: selected ? t.accent : null,
        onTap: onTap,
        child: Row(children: [
          FlagIcon(code),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              if (s.kind.isNotEmpty) Text(s.kind, style: TextStyle(fontSize: 12, color: t.mute)),
            ]),
          ),
          PingMeter(s.ping),
          SizedBox(width: 24, child: selected ? Icon(Icons.check_circle, size: 18, color: t.accent) : null),
        ]),
      ),
    );
  }
}
