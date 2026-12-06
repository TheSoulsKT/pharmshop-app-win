// Настройки VPN: обход DPI, скорость, DNS, исключения, порты, журнал ядра.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/services/vpn_controller.dart';
import 'package:pharmshop_vpn/theme/app_theme.dart';
import 'package:pharmshop_vpn/ui/widgets.dart';

class VpnSettingsScreen extends StatefulWidget {
  const VpnSettingsScreen({super.key, required this.onBack});
  final VoidCallback onBack;
  @override
  State<VpnSettingsScreen> createState() => _VpnSettingsScreenState();
}

class _VpnSettingsScreenState extends State<VpnSettingsScreen> {
  final direct = TextEditingController(), socks = TextEditingController(), http = TextEditingController();
  String err = '';

  @override
  void initState() {
    super.initState();
    final s = context.read<VpnController>().settings;
    direct.text = s.customDirect;
    socks.text = '${s.socksPort}';
    http.text = '${s.httpPort}';
  }

  @override
  void dispose() {
    direct.dispose();
    socks.dispose();
    http.dispose();
    super.dispose();
  }

  Future<bool> _save(Future<void> Function() f, [String? ok]) async {
    try {
      await f();
      if (mounted) {
        setState(() => err = '');
        if (ok != null) toast(context, ok);
      }
      return true;
    } catch (e) {
      if (mounted) setState(() => err = errText(e));
      return false;
    }
  }

  Widget _group(AppTheme t, IconData icon, Color color, String title, String sub, List<Widget> rows) => Glass(
        margin: const EdgeInsets.only(top: 14),
        radius: 24,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(width: 38, height: 38, decoration: BoxDecoration(color: color.withOpacity(.16), borderRadius: BorderRadius.circular(12 * kCorner)), child: Icon(icon, color: color, size: 20)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              Text(sub, style: TextStyle(color: t.mute, fontSize: 12)),
            ])),
          ]),
          const SizedBox(height: 12),
          ...rows,
        ]),
      );

  Widget _seg(AppTheme t, List<String> items, int cur, ValueChanged<int> on) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: t.bg.withOpacity(.4), borderRadius: BorderRadius.circular(12 * kCorner), border: Border.all(color: t.line)),
        child: Row(children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => on(i),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(color: cur == i ? t.accent : Colors.transparent, borderRadius: BorderRadius.circular(10 * kCorner)),
                  child: Center(child: Text(items[i], style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: cur == i ? t.onAccent : t.text))),
                ),
              ),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.watch<VpnController>();
    final t = th(context);
    final s = c.settings;
    final tun = c.mode == VpnMode.tun;
    final geo = c.geoAvailable;
    final active = <String>[
      if (s.fragment) 'Обход DPI',
      if (s.ipv6) 'IPv6',
      if (s.bypassRu && geo && !tun) 'РФ напрямую',
      if (s.adBlock && geo) 'Без рекламы',
      if (s.mux) 'Mux',
      if (s.autoBest) 'Лучший сервер',
      if (s.allowLan) 'Доступ из сети',
    ];
    Widget sw(String title, String sub, bool v, Future<void> Function(bool) f, {bool on = true}) =>
        SwitchRow(title: title, sub: sub, value: v, onChanged: on ? (x) => _save(() => f(x)) : null);
    const lvl = ['none', 'error', 'warning', 'info'];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(padding: const EdgeInsets.fromLTRB(22, 6, 22, 28), children: [
          ScreenHead('Настройки VPN', onBack: widget.onBack),
          if (c.status == VpnStatus.connected) const WarnBox(child: Text('Изменения применятся при следующем подключении.')),
          Glass(
            margin: const EdgeInsets.only(top: 12),
            child: Row(children: [
              Text('${active.length}', style: TextStyle(fontSize: 38, fontWeight: FontWeight.w800, color: t.accent)),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(active.isEmpty ? 'Всё по умолчанию' : 'Включено опций', style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                if (active.isEmpty)
                  Text('Для большинства людей достаточно настроек по умолчанию.', style: TextStyle(color: t.mute, fontSize: 12.5))
                else
                  Wrap(spacing: 6, runSpacing: 6, children: [for (final a in active) Pill(a)]),
              ])),
            ]),
          ),
          _group(t, Icons.shield_outlined, t.accent, 'Обход блокировок', 'Защита от слежки и фильтрации', [
            sw('Обход DPI', 'Дробит начало TLS-рукопожатия. Помогает там, где VPN режут по сигнатуре', s.fragment, (v) => c.setSettings(fragment: v)),
            if (s.fragment) _seg(t, const ['Мягкий обход', 'Сильный обход'], s.fragStrong ? 1 : 0, (i) => _save(() => c.setSettings(fragStrong: i == 1))),
            sw('Разрешить IPv6', 'По умолчанию закрыт, чтобы адрес не утекал мимо VPN', s.ipv6, (v) => c.setSettings(ipv6: v)),
            sw('Блокировать рекламу', geo ? 'Домены рекламы и трекеров отсекаются прямо в ядре' : 'Недоступно: рядом с ядром нет geosite.dat', s.adBlock, (v) => c.setSettings(adBlock: v), on: geo),
          ]),
          _group(t, Icons.bolt, t.green, 'Скорость', 'Как быстрее открывать сайты', [
            sw(
              'Российские сайты напрямую',
              !geo ? 'Недоступно: рядом с ядром нет geoip.dat' : (tun ? 'В режиме TUN не работает: прямой трафик ушёл бы обратно в туннель' : 'Домены .ru, .su, .рф и IP России идут мимо VPN'),
              s.bypassRu,
              (v) => c.setSettings(bypassRu: v),
              on: geo && !tun,
            ),
            sw('Мультиплексирование (Mux)', 'Несколько запросов в одном соединении. Быстрее на слабых каналах', s.mux, (v) => c.setSettings(mux: v)),
            sw('Сразу лучший сервер', 'При подключении выбирается сервер с наименьшим пингом', s.autoBest, (v) => c.setSettings(autoBest: v)),
          ]),
          _group(t, Icons.public, const Color(0xFF22C1DC), 'DNS', 'Кто отвечает на запросы имён, если подписка не задаёт свой', [
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (var i = 0; i < c.dnsPresets.length; i++)
                GestureDetector(
                  onTap: () => _save(() => c.setSettings(dns: i)),
                  child: Container(
                    width: 210,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: s.dns == i ? t.accent.withOpacity(.16) : t.bg.withOpacity(.35),
                      borderRadius: BorderRadius.circular(14 * kCorner),
                      border: Border.all(color: s.dns == i ? t.accent : t.line),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.dnsPresets[i].title, style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(c.dnsPresets[i].note, style: TextStyle(color: t.mute, fontSize: 11.5)),
                    ]),
                  ),
                ),
            ]),
          ]),
          _group(t, Icons.link, const Color(0xFF8B7CFF), 'Свои исключения', tun ? 'В режиме TUN не работает' : 'Эти сайты и адреса всегда идут напрямую, мимо VPN', [
            TextField(controller: direct, minLines: 4, maxLines: 8, decoration: fieldDeco(context, 'example.com\nbank.ru\n192.168.1.0/24')),
            const SizedBox(height: 8),
            Row(children: [
              Btn('Сохранить список', small: true, onTap: () => _save(() => c.setSettings(customDirect: direct.text), 'Список сохранён')),
              const SizedBox(width: 10),
              Expanded(child: Text('Домены или IPv4, через пробел, запятую или с новой строки', style: TextStyle(color: t.mute, fontSize: 11.5))),
            ]),
          ]),
          _group(t, Icons.tune, t.amber, 'Сеть и порты', 'Куда подключаются другие программы', [
            Row(children: [
              Expanded(child: TextField(controller: socks, keyboardType: TextInputType.number, decoration: fieldDeco(context, '10808', label: 'SOCKS-порт'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: http, keyboardType: TextInputType.number, decoration: fieldDeco(context, '10809', label: 'HTTP-порт'))),
            ]),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Btn('Сохранить порты', small: true, onTap: () => _save(() => c.setSettings(socksPort: int.tryParse(socks.text.trim()) ?? 0, httpPort: int.tryParse(http.text.trim()) ?? 0), 'Порты сохранены')),
            ),
            const SizedBox(height: 10),
            sw('Доступ из локальной сети', 'Прокси увидят телефон и другие устройства дома. Включайте только в доверенной сети', s.allowLan, (v) => c.setSettings(allowLan: v)),
          ]),
          _group(t, Icons.schedule, t.red, 'Журнал ядра', 'Сколько подробностей писать, когда что-то не работает', [
            _seg(t, const ['Тихо', 'Ошибки', 'Обычный', 'Подробный'], lvl.indexOf(s.logLevel).clamp(0, 3).toInt(), (i) => _save(() => c.setSettings(logLevel: lvl[i]))),
          ]),
          ErrBox(err),
        ]),
      ),
    );
  }
}
