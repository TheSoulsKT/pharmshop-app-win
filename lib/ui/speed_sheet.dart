// Окно «Скорость и пинг».
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/services/vpn_controller.dart';
import 'package:pharmshop_vpn/ui/widgets.dart';

Future<void> showSpeedSheet(BuildContext context) async {
  final c = context.read<VpnController>();
  await sheet<void>(context, (ctx) => ChangeNotifierProvider<VpnController>.value(value: c, child: const _SpeedBody()));
  if (c.speed.running) await c.speedStop();
}

class _SpeedBody extends StatelessWidget {
  const _SpeedBody();
  @override
  Widget build(BuildContext context) {
    final c = context.watch<VpnController>();
    final t = th(context);
    final s = c.speed, r = s.result;
    String fm(double v) => v < 0 ? '—' : (v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1));
    Widget cell(String cap, String v, String unit, String sub) => Expanded(
          child: Glass(
            radius: 16,
            margin: const EdgeInsets.all(4),
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cap, style: TextStyle(fontSize: 12, color: t.mute)),
              Text(v, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
              Text('$unit ${sub.isEmpty ? '' : sub}', style: TextStyle(fontSize: 12, color: t.mute)),
            ]),
          ),
        );
    final stage = s.running
        ? s.stage
        : s.error.isNotEmpty
            ? 'Ошибка: ${s.error}'
            : r != null
                ? 'Готово'
                : c.status == VpnStatus.connected
                    ? 'VPN включён: тест покажет скорость через него.'
                    : 'VPN выключен: тест покажет скорость напрямую.';
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Скорость и пинг', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      Row(children: [
        cell('Сайт VPN', r != null && r.vpnPing >= 0 ? '${r.vpnPing}' : '—', 'мс', r != null && r.vpnJitter >= 0 ? '±${r.vpnJitter}' : ''),
        cell('Интернет', r != null && r.netPing >= 0 ? '${r.netPing}' : '—', 'мс', r != null && r.netJitter >= 0 ? '±${r.netJitter}' : ''),
      ]),
      Row(children: [
        cell('Скачивание', r == null ? '—' : fm(r.down), 'Мбит/с', ''),
        cell('Отдача', r == null ? '—' : fm(r.up), 'Мбит/с', ''),
      ]),
      Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(stage, style: TextStyle(color: t.mute, fontSize: 13))),
      Btn(s.running ? 'Остановить' : (r != null ? 'Проверить ещё раз' : 'Проверить'), primary: true, wide: true, onTap: () => guard(context, s.running ? c.speedStop : c.speedStart)),
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text('Пинг — время ответа, скорость измеряется через speed.cloudflare.com. Тест занимает около 20 секунд и расходует немного трафика.', style: TextStyle(color: t.mute, fontSize: 12)),
      ),
    ]);
  }
}
