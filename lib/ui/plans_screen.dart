// Экран «Подписки»: вкладки «Мои подписки» и «Купить», ожидание оплаты (порт блока plans из app.js).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/services/vpn_controller.dart';
import 'package:pharmshop_vpn/theme/app_theme.dart';
import 'package:pharmshop_vpn/ui/format.dart';
import 'package:pharmshop_vpn/ui/shop_flows.dart';
import 'package:pharmshop_vpn/ui/speed_sheet.dart';
import 'package:pharmshop_vpn/ui/widgets.dart';

class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key, required this.onBack});
  final VoidCallback onBack;
  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  late final VpnController c;
  late final ShopFlows flows;
  int tab = -1;

  // каталог
  Catalog? cat;
  bool catLoading = false;
  String catErr = '';
  Plan? plan;
  String method = '';
  Totals? quote;
  int qTok = 0;
  bool payBusy = false;
  String payInfo = '';
  Future<Catalog?>? _catFuture;

  // ожидание оплаты
  Timer? _payTimer;
  int _payGen = 0, _payTries = 0;
  bool _payActive = false, _payGaveUp = false;
  String _payNote = '';

  // аккаунт
  int balance = -1;
  DateTime _balAt = DateTime.fromMillisecondsSinceEpoch(0);
  final Map<int, DevicesResult?> _dev = {};
  final Map<int, String> _devErr = {};
  final Set<int> _devOpen = {};
  final Set<int> _shown = {};

  @override
  void initState() {
    super.initState();
    c = context.read<VpnController>();
    flows = ShopFlows(() => context, c, onPayStarted: () => _pollPay(true), getCatalog: () async => cat ?? await _loadCatalog(false));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (c.loggedIn) _loadCatalog(false);
      _loadBalance(false);
      if (c.payPending) _pollPay(true);
    });
  }

  @override
  void dispose() {
    _payTimer?.cancel();
    super.dispose();
  }

  void _s(VoidCallback f) {
    if (mounted) setState(f);
  }

  // ---------- каталог ----------
  Future<Catalog?> _loadCatalog(bool force) {
    return _catFuture ??= _fetchCatalog(force).whenComplete(() => _catFuture = null);
  }

  Future<Catalog?> _fetchCatalog(bool force) async {
    _s(() {
      catLoading = true;
      catErr = '';
    });
    try {
      final r = await c.shopCatalog(force);
      cat = r;
      final keep = plan == null ? null : r.plans.where((p) => p.uuid == plan!.uuid);
      plan = (keep != null && keep.isNotEmpty) ? keep.first : (r.plans.where((p) => p.popular).isNotEmpty ? r.plans.firstWhere((p) => p.popular) : (r.plans.isEmpty ? null : r.plans.first));
      if (!r.methods.any((m) => m.id == method)) method = r.methods.isEmpty ? '' : r.methods.first.id;
      _s(() => catLoading = false);
      _requestQuote();
    } catch (e) {
      _s(() {
        catErr = errText(e);
        catLoading = false;
      });
    }
    return cat;
  }

  void _requestQuote() {
    final p = plan;
    if (p == null) return;
    final my = ++qTok;
    _s(() => quote = null);
    c.shopQuote(p.uuid).then((q) {
      if (my == qTok) _s(() => quote = q);
    }).catchError((_) {
      if (my == qTok) _s(() => quote = const Totals());
    });
  }

  int get _totalMinor {
    final q = quote;
    if (q == null) return -1;
    final v = q.byProvider[method];
    return v != null && v >= 0 ? v : q.base;
  }

  Future<void> _payNow() async {
    if (payBusy || plan == null || method.isEmpty) return;
    _s(() {
      payBusy = true;
      payInfo = 'Создаём платёж…';
    });
    try {
      final r = await c.shopPay(plan!.uuid, method);
      _s(() => payInfo = r.opened ? 'Платёж создан. Оплатите в браузере и вернитесь сюда.' : 'Не удалось открыть браузер. Ссылка на оплату скопирована: вставьте её в адресную строку.');
      _payGaveUp = false;
      _pollPay(true);
    } catch (e) {
      _s(() => payInfo = 'Ошибка: ${errText(e)}');
    }
    _s(() => payBusy = false);
  }

  // ---------- ожидание оплаты: раз в 4 секунды, до 4 минут ----------
  void _pollPay(bool reset) {
    _payTimer?.cancel();
    _payTimer = null;
    final my = ++_payGen;
    if (reset) {
      _payTries = 0;
      _payGaveUp = false;
    }
    if (!c.payPending) {
      _payActive = false;
      return;
    }
    _payActive = true;
    _s(() => _payNote = reset ? '⏳ Проверяем оплату…' : '⏳ Ждём подтверждение оплаты…');
    c.payStatus().then((res) {
      if (res == 'done') {
        _payActive = false;
        _balAt = DateTime.fromMillisecondsSinceEpoch(0);
        _s(() {
          _payNote = '';
          tab = 0;
        });
        if (mounted) toast(context, 'Оплата прошла — подписка готова');
        _loadBalance(true);
        return;
      }
      if (res == 'failed') {
        _payActive = false;
        _s(() => _payNote = '');
        if (mounted) toast(context, 'Платёж отменён или истёк');
        return;
      }
      if (my != _payGen) return;
      if (res == 'none') {
        _payActive = false;
        return;
      }
      if (++_payTries >= 60) {
        _payActive = false;
        _payGaveUp = true;
        _s(() => _payNote = 'Оплата пока не подтвердилась. Нажмите «Проверить сейчас» после оплаты.');
        return;
      }
      _payTimer = Timer(const Duration(seconds: 4), () => _pollPay(false));
    }).catchError((e) {
      if (my != _payGen) return;
      _payActive = false;
      _payGaveUp = true;
      _s(() => _payNote = errText(e));
    });
  }

  void _loadBalance(bool force) {
    if (!c.loggedIn) return;
    if (!force && DateTime.now().difference(_balAt) < const Duration(seconds: 30)) return;
    _balAt = DateTime.now();
    c.balance().then((v) => _s(() => balance = v)).catchError((_) {
      _balAt = DateTime.fromMillisecondsSinceEpoch(0);
    });
  }

  Future<void> _loadDevices(SubView x) async {
    _s(() {
      _dev[x.id] = null;
      _devErr.remove(x.id);
    });
    try {
      final d = await c.devices(x.id);
      _s(() => _dev[x.id] = d);
    } catch (e) {
      _s(() => _devErr[x.id] = errText(e));
    }
  }

  // ---------- сборка ----------
  @override
  Widget build(BuildContext context) {
    final c = context.watch<VpnController>();
    final t = th(context);
    if (!c.loggedIn && cat != null) {
      cat = null;
      plan = null;
    }
    if (tab < 0) tab = c.subs.isNotEmpty ? 0 : 1;
    if (c.payPending && !_payActive && !_payGaveUp) WidgetsBinding.instance.addPostFrameCallback((_) => _pollPay(true));
    final canPay = tab == 1 && c.loggedIn && cat != null && cat!.plans.isNotEmpty && cat!.methods.isNotEmpty;

    return Column(children: [
      Expanded(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(padding: const EdgeInsets.fromLTRB(22, 6, 22, 20), children: [
              ScreenHead('Подписки', onBack: widget.onBack),
              if (c.payPending)
                Glass(
                  radius: 18,
                  margin: const EdgeInsets.only(top: 8),
                  glow: t.amber,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_payNote.isEmpty ? '⏳ Ждём подтверждение оплаты…' : _payNote),
                    const SizedBox(height: 10),
                    Row(children: [
                      Btn('Проверить сейчас', small: true, primary: true, onTap: () => _pollPay(true)),
                      const SizedBox(width: 8),
                      Btn('Не жду', small: true, onTap: () async {
                        _payTimer?.cancel();
                        _payGen++;
                        _payActive = false;
                        _s(() => _payNote = '');
                        await guard(context, c.payCancel);
                      }),
                    ]),
                  ]),
                ),
              const SizedBox(height: 10),
              Glass(
                radius: 16,
                padding: const EdgeInsets.all(4),
                child: Row(children: [
                  for (final e in const [(0, 'Подписки'), (1, 'Купить')])
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          setState(() => tab = e.$1);
                          if (e.$1 == 1 && c.loggedIn && cat == null && !catLoading) _loadCatalog(false);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(color: tab == e.$1 ? t.accent : Colors.transparent, borderRadius: BorderRadius.circular(12 * kCorner)),
                          child: Center(child: Text(e.$2, style: TextStyle(fontWeight: FontWeight.w700, color: tab == e.$1 ? t.onAccent : t.text))),
                        ),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 14),
              if (tab == 0) ..._mine(c, t) else ..._buy(c, t),
            ]),
          ),
        ),
      ),
      if (canPay) _payBar(t),
    ]);
  }

  // ---------- вкладка «Подписки» ----------
  List<Widget> _mine(VpnController c, AppTheme t) {
    final subs = c.subs;
    _loadBalance(false);
    return [
      if (subs.isEmpty)
        _empty(t, 'Подписок пока нет', 'Выберите тариф — ключ появится здесь сразу после оплаты.', 'Выбрать тариф', () => setState(() => tab = 1))
      else ...[
        SectionTitle(subs.length > 1 ? 'Мои подписки (${subs.length})' : 'Моя подписка'),
        for (final x in subs) _subCard(c, t, x),
      ],
      const SectionTitle('Аккаунт'),
      Glass(
        child: Column(children: [
          if (c.loggedIn)
            Row(children: [
              Icon(Icons.account_balance_wallet_outlined, color: t.green),
              const SizedBox(width: 10),
              Text('Баланс', style: TextStyle(color: t.mute)),
              const Spacer(),
              Text(balance >= 0 ? rub(balance) : '…', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ]),
          if (c.loggedIn) const SizedBox(height: 10),
          Row(children: [
            if (c.loggedIn) Expanded(child: Btn('Пополнить баланс', icon: Icons.add_card, onTap: () => flows.topup(0))),
            if (c.loggedIn) const SizedBox(width: 8),
            Expanded(child: Btn('Скорость и пинг', icon: Icons.speed, onTap: () => showSpeedSheet(context))),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Btn(c.loading ? 'Обновляем…' : 'Обновить список', onTap: () async {
          if (await guard(context, c.refresh)) {
            _loadBalance(true);
            if (mounted) toast(context, 'Список обновлён');
          }
        }),
        const SizedBox(width: 8),
        Btn('Личный кабинет', onTap: () => guard(context, c.openCabinet)),
      ]),
    ];
  }

  Widget _empty(AppTheme t, String title, String sub, String? btn, VoidCallback? on) => Glass(
        child: Column(children: [
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(sub, textAlign: TextAlign.center, style: TextStyle(color: t.mute)),
          if (btn != null) ...[const SizedBox(height: 12), Btn(btn, primary: true, onTap: on)],
        ]),
      );

  Widget _subCard(VpnController c, AppTheme t, SubView x) {
    final i = x.info;
    final ok = i.active && !i.frozen;
    final tone = i.frozen ? const Color(0xFF22C1DC) : (ok ? t.green : t.red);
    final left = i.lifetime ? 'Бессрочная' : (i.daysLeft != null ? 'Осталось ${daysText(i.daysLeft!)}' : '');
    final until = !i.lifetime && i.endDate.isNotEmpty ? 'до ${fmtDate(i.endDate)}' : '';
    final f = i.hasLimit ? i.used! / i.limit! : 0.0;
    final manage = c.loggedIn && x.manageable;
    Widget tile(IconData ic, String label, Color col, VoidCallback on) => SizedBox(
          width: 150,
          child: Glass(radius: 16, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12), onTap: on, child: Row(children: [
            Icon(ic, size: 19, color: col),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))),
          ])),
        );
    return Glass(
      margin: const EdgeInsets.only(bottom: 12),
      glow: x.current ? t.accent : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 46, height: 46, decoration: BoxDecoration(color: tone.withOpacity(.16), borderRadius: BorderRadius.circular(14 * kCorner)), child: Icon(i.frozen ? Icons.ac_unit : (i.lifetime ? Icons.star : Icons.workspace_premium), color: tone)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(i.name.isEmpty ? 'Подписка' : i.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                const SizedBox(width: 8),
                Pill(i.frozen ? 'Заморожена' : (i.active ? 'Активна' : 'Не активна'), color: ok ? t.green : t.red),
              ]),
              Text([left, until].where((e) => e.isNotEmpty).join(' · '), style: TextStyle(color: t.mute, fontSize: 12.5)),
              if (x.devices > 0) Padding(padding: const EdgeInsets.only(top: 4), child: Text('📱 ${devicesText(x.devices)}', style: TextStyle(color: t.mute, fontSize: 12.5))),
              if (i.hasLimit) ...[
                const SizedBox(height: 8),
                Bar(f, color: f > .9 ? t.red : t.accent),
                Text('${fmtBytes(i.used)} из ${fmtBytes(i.limit)}', style: TextStyle(color: t.mute, fontSize: 12)),
              ] else if (i.used != null)
                Text('Израсходовано ${fmtBytes(i.used)}', style: TextStyle(color: t.mute, fontSize: 12)),
            ]),
          ),
          const SizedBox(width: 8),
          if (x.current)
            const Pill('Выбрана')
          else if (x.selectable)
            Btn('Использовать', small: true, onTap: () async {
              if (await guard(context, () => c.useSub(x.id)) && mounted) toast(context, 'Подписка выбрана');
            })
          else
            Text('Нет ссылки', style: TextStyle(color: t.mute, fontSize: 12)),
        ]),
        if (x.hasLink) _linkRow(c, t, x),
        if (manage) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (x.renewable && !i.lifetime) tile(Icons.autorenew, 'Продлить', t.green, () => flows.renew(x)),
            if (!x.trial && !i.lifetime) tile(Icons.group_add_outlined, 'Больше устройств', const Color(0xFF8B7CFF), () => flows.upgrade(x)),
            if (i.hasLimit) tile(Icons.bar_chart, 'Докупить трафик', const Color(0xFFFB923C), () => flows.traffic(x)),
            tile(Icons.smartphone, 'Мои устройства', t.accent, () {
              setState(() => _devOpen.contains(x.id) ? _devOpen.remove(x.id) : _devOpen.add(x.id));
              if (_devOpen.contains(x.id) && !_dev.containsKey(x.id)) _loadDevices(x);
            }),
            tile(i.frozen ? Icons.wb_sunny_outlined : Icons.ac_unit, i.frozen ? 'Разморозить' : 'Заморозить', i.frozen ? t.amber : const Color(0xFF22C1DC), () => flows.freeze(x).then((_) => _s(() {}))),
            if (x.hasLink) tile(Icons.link, 'Новая ссылка', const Color(0xFFF472B6), () => flows.rotate(x)),
          ]),
          if (_devOpen.contains(x.id)) _devices(t, x),
        ],
      ]),
    );
  }

  Widget _linkRow(VpnController c, AppTheme t, SubView x) {
    final masked = c.settings.maskLink;
    final hidden = 'https://${x.linkHost.isEmpty ? '…' : x.linkHost}/••••••••••••';
    final shown = _shown.contains(x.id);
    String text = hidden;
    if (!masked || shown) {
      try {
        text = c.link(x.id);
        if (text.isEmpty) text = hidden;
      } catch (_) {}
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.only(left: 12),
        decoration: BoxDecoration(color: t.bg.withOpacity(.45), borderRadius: BorderRadius.circular(12 * kCorner), border: Border.all(color: t.line)),
        child: Row(children: [
          Expanded(
            child: GestureDetector(
              onTap: masked ? () => setState(() => shown ? _shown.remove(x.id) : _shown.add(x.id)) : null,
              child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Consolas', fontSize: 12.5)),
            ),
          ),
          IconButton(
            tooltip: 'Скопировать ссылку',
            icon: const Icon(Icons.copy, size: 19),
            onPressed: () async {
              try {
                final r = await c.copyLink(x.id);
                if (mounted) toast(context, r.clears ? 'Ссылка скопирована. Буфер очистится через минуту' : 'Ссылка подписки скопирована');
              } catch (e) {
                if (mounted) toast(context, errText(e));
              }
            },
          ),
        ]),
      ),
    );
  }

  Widget _devices(AppTheme t, SubView x) {
    final d = _dev[x.id];
    final err = _devErr[x.id];
    Widget body;
    if (err != null) {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Не удалось загрузить: $err', style: TextStyle(color: t.red, fontSize: 12.5)),
        const SizedBox(height: 6),
        Btn('Повторить', small: true, onTap: () => _loadDevices(x)),
      ]);
    } else if (d == null) {
      body = Text('Загружаем устройства…', style: TextStyle(color: t.mute, fontSize: 12.5));
    } else {
      Future<void> act(Future<void> Function() f, String ok) async {
        if (await guard(context, f) && mounted) toast(context, ok);
        _loadDevices(x);
      }

      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Устройства: ${d.devices.length}', style: const TextStyle(fontWeight: FontWeight.w800)),
        if (d.devices.isEmpty) Text('Пока ни одно устройство не подключено', style: TextStyle(color: t.mute, fontSize: 12.5)),
        for (final v in d.devices)
          _devRow(t, v.name, [v.os, v.ip, if (v.lastSeen.isNotEmpty) 'был ${fmtDateTime(v.lastSeen)}'].where((e) => e.isNotEmpty).join(' · '), v.id == null ? null : 'Отключить', () async {
            if (await confirmSheet(context, 'Отключить «${v.name}»?', 'Устройство потеряет доступ. Вернуть его можно в списке отключённых.', ok: 'Отключить', danger: true)) {
              await act(() => c.deviceOff(x.id, v.id!), 'Устройство отключено');
            }
          }),
        if (d.blocks.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.only(top: 10), child: Text('Отключённые', style: TextStyle(color: t.mute, fontSize: 12.5))),
          for (final b in d.blocks) _devRow(t, b.name, b.blockedAt.isEmpty ? '' : 'отключено ${fmtDateTime(b.blockedAt)}', 'Вернуть', () => act(() => c.deviceOn(x.id, b.hwid), 'Устройство возвращено')),
        ],
      ]);
    }
    return Padding(padding: const EdgeInsets.only(top: 12), child: body);
  }

  Widget _devRow(AppTheme t, String name, String sub, String? btn, VoidCallback on) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (sub.isNotEmpty) Text(sub, style: TextStyle(color: t.mute, fontSize: 12)),
          ])),
          if (btn != null) Btn(btn, small: true, onTap: on),
        ]),
      );

  // ---------- вкладка «Купить» ----------
  List<Widget> _buy(VpnController c, AppTheme t) {
    if (!c.loggedIn) {
      return [_empty(t, 'Нужен вход в аккаунт', 'Покупка работает после входа через Telegram или по почте. Сейчас приложение использует ссылку подписки.', 'Открыть личный кабинет', () => guard(context, c.openCabinet))];
    }
    if (catLoading && cat == null) return [Padding(padding: const EdgeInsets.all(20), child: Text('Загружаем тарифы…', style: TextStyle(color: t.mute)))];
    if (catErr.isNotEmpty && cat == null) return [ErrBox('Не удалось загрузить тарифы: $catErr'), const SizedBox(height: 10), Btn('Повторить', primary: true, onTap: () => _loadCatalog(true))];
    final k = cat;
    if (k == null || k.plans.isEmpty || k.methods.isEmpty || plan == null) return [_empty(t, 'Покупка сейчас недоступна', 'Загляните позже.', null, null)];
    final days = <int>{...k.plans.map((p) => p.days)}.toList();
    void pickPlan(Plan p) {
      setState(() => plan = p);
      _requestQuote();
    }

    return [
      const SectionTitle('На какой срок'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final d in days)
          GestureDetector(
            onTap: () {
              final inDays = k.plans.where((p) => p.days == d).toList();
              pickPlan(inDays.firstWhere((p) => p.name == plan!.name, orElse: () => inDays.firstWhere((p) => p.popular, orElse: () => inDays.first)));
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(color: d == plan!.days ? t.accent : t.card.withOpacity(.6), borderRadius: BorderRadius.circular(20 * kCorner), border: Border.all(color: d == plan!.days ? t.accent : t.line)),
              child: Text(daysText(d), style: TextStyle(fontWeight: FontWeight.w700, color: d == plan!.days ? t.onAccent : t.text)),
            ),
          ),
      ]),
      const SectionTitle('Тариф'),
      for (final p in k.plans.where((x) => x.days == plan!.days))
        Glass(
          radius: 18,
          margin: const EdgeInsets.only(bottom: 8),
          glow: p.uuid == plan!.uuid ? t.accent : null,
          onTap: () => pickPlan(p),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Container(width: 38, height: 38, decoration: BoxDecoration(color: t.accent.withOpacity(.16), borderRadius: BorderRadius.circular(12 * kCorner)), child: Center(child: Text('${p.devices}', style: TextStyle(fontWeight: FontWeight.w800, color: t.accent, fontSize: 16)))),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(p.name.isEmpty ? 'Тариф' : p.name, style: const TextStyle(fontWeight: FontWeight.w800))),
                if (p.special || p.popular) ...[const SizedBox(width: 6), Pill(p.special ? 'Особый' : 'Популярный')],
              ]),
              Text(devicesText(p.devices), style: TextStyle(color: t.mute, fontSize: 12.5)),
            ])),
            Text(rub(p.price), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            SizedBox(width: 22, child: p.uuid == plan!.uuid ? Icon(Icons.check_circle, size: 18, color: t.accent) : null),
          ]),
        ),
      const SectionTitle('Способ оплаты'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final m in k.methods)
          GestureDetector(
            onTap: () => setState(() => method = m.id),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: m.id == method ? t.accent.withOpacity(.18) : t.card.withOpacity(.6), borderRadius: BorderRadius.circular(14 * kCorner), border: Border.all(color: m.id == method ? t.accent : t.line)),
              child: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
            ),
          ),
      ]),
      Padding(padding: const EdgeInsets.only(top: 10), child: Text('Комиссия способа оплаты уже учтена в сумме внизу. Оплата откроется в браузере.', style: TextStyle(color: t.mute, fontSize: 12.5))),
    ];
  }

  Widget _payBar(AppTheme t) {
    final m = _totalMinor;
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
      decoration: BoxDecoration(color: t.card, border: Border(top: BorderSide(color: t.line))),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (payInfo.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(payInfo, style: TextStyle(color: t.mute, fontSize: 12.5))),
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('К оплате · ${daysText(plan!.days)}', style: TextStyle(color: t.mute, fontSize: 12)),
                Text(m >= 0 ? rub(m) : (quote != null ? '—' : '…'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              ])),
              Btn('Оплатить', primary: true, busy: payBusy, onTap: method.isEmpty ? null : _payNow),
            ]),
          ]),
        ),
      ),
    );
  }
}
