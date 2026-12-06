// Сценарии покупки и управления подпиской (порт функций renewFlow, trafficFlow, upgradeFlow и др. из app.js).
import 'package:flutter/material.dart';

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/services/vpn_controller.dart';
import 'package:pharmshop_vpn/ui/format.dart';
import 'package:pharmshop_vpn/ui/widgets.dart';

class ShopFlows {
  ShopFlows(this.ctx, this.c, {required this.onPayStarted, required this.getCatalog});

  final BuildContext Function() ctx;
  final VpnController c;

  /// Платёж создан: экран начинает ждать подтверждение.
  final void Function() onPayStarted;
  final Future<Catalog?> Function() getCatalog;
  bool busy = false;

  Future<List<PayMethod>> askMethods() async {
    final cat = await getCatalog();
    if (cat == null || cat.methods.isEmpty) throw AppError('Оплата сейчас недоступна');
    return cat.methods;
  }

  Future<void> _pickMethod(List<PayMethod> methods, void Function(PayMethod) on) async {
    final i = await pickSheet(ctx(), 'Способ оплаты', [for (final m in methods) m.name]);
    if (i != null) on(methods[i]);
  }

  Future<void> startPay(Future<PayResult> Function() f) async {
    try {
      final r = await f();
      toast(ctx(), r.opened ? 'Платёж создан. Оплатите в браузере' : 'Браузер не открылся, ссылка на оплату скопирована');
      onPayStarted();
    } catch (e) {
      toast(ctx(), errText(e));
    }
  }

  Future<void> _confirmPay(String text, Future<void> Function() go) async {
    if (await confirmSheet(ctx(), 'Перейти к оплате?', text)) await go();
  }

  // ----- продление -----
  Future<void> renew(SubView x) async {
    const opts = ['1 месяц', '7 дней', '14 дней', '60 дней', '90 дней', 'Свой срок…'];
    const vals = <int?>[null, 7, 14, 60, 90, -1];
    final i = await pickSheet(ctx(), 'На сколько продлить?', opts);
    if (i == null) return;
    if (vals[i] == -1) {
      final s = await inputSheet(ctx(), 'Свой срок, дней', hint: 'от 3 до 365', ok: 'Продолжить', type: TextInputType.number);
      final n = int.tryParse((s ?? '').trim());
      if (n == null) return;
      if (n < 3 || n > 365) {
        toast(ctx(), 'Введите число от 3 до 365');
        return;
      }
      await _renewQuote(x, n);
    } else {
      await _renewQuote(x, vals[i]);
    }
  }

  Future<void> _renewQuote(SubView x, int? days) async {
    toast(ctx(), 'Считаем цену…');
    Catalog? cat;
    Totals q;
    try {
      cat = await getCatalog();
      q = await c.shopRenewQuote(x.id, days);
    } catch (e) {
      toast(ctx(), errText(e));
      return;
    }
    if (cat == null || cat.methods.isEmpty) {
      toast(ctx(), 'Оплата сейчас недоступна');
      return;
    }
    final items = [for (final m in cat.methods) (q.byProvider[m.id] ?? -1) >= 0 ? '${m.name} — ${rub(q.byProvider[m.id]!)}' : m.name];
    final title = q.newEnd.length >= 10 ? 'Продлить до ${fmtDate(q.newEnd)}' : 'Продлить подписку';
    final i = await pickSheet(ctx(), title, items);
    if (i == null) return;
    await startPay(() => c.shopRenew(x.id, cat!.methods[i].id, days));
  }

  // ----- трафик -----
  Future<void> traffic(SubView x) async {
    toast(ctx(), 'Загружаем пакеты…');
    List<PayMethod> methods;
    List<TrafficPack> packs;
    try {
      methods = await askMethods();
      packs = await c.packs(x.id);
    } catch (e) {
      toast(ctx(), errText(e));
      return;
    }
    if (packs.isEmpty) {
      toast(ctx(), 'Пакетов трафика сейчас нет');
      return;
    }
    final items = [for (final p in packs) '${p.gb} ГБ — ${rub(p.price)}'];
    final i = await pickSheet(ctx(), 'Докупить трафик', items);
    if (i == null) return;
    await _pickMethod(methods, (m) => _confirmPay('Докупить трафик: ${items[i]}', () => startPay(() => c.packPay(x.id, packs[i].gb, m.id))));
  }

  // ----- пополнение -----
  Future<void> topup(int prefillMinor) async {
    List<PayMethod> methods;
    try {
      methods = await askMethods();
    } catch (e) {
      toast(ctx(), errText(e));
      return;
    }
    final s = await inputSheet(ctx(), 'Пополнить баланс', hint: 'сумма, ₽', initial: prefillMinor > 0 ? '${(prefillMinor + 99) ~/ 100}' : '', ok: 'Продолжить', type: TextInputType.number);
    final n = int.tryParse((s ?? '').trim());
    if (n == null) return;
    if (n < 1 || n > 100000) {
      toast(ctx(), 'Введите сумму в рублях: от 1 до 100000');
      return;
    }
    await _pickMethod(methods, (m) => _confirmPay('Пополнение баланса: $n ₽', () => startPay(() => c.topup(n, m.id))));
  }

  // ----- больше устройств -----
  Future<void> upgrade(SubView x) async {
    toast(ctx(), 'Считаем доплату…');
    UpgradeOptions r;
    try {
      r = await c.upgradeOptions(x.id);
    } catch (e) {
      toast(ctx(), 'Не удалось загрузить тарифы: ${errText(e)}');
      return;
    }
    if (r.total == 0) {
      toast(ctx(), 'Тарифов с большим числом устройств нет');
      return;
    }
    if (r.options.isEmpty) {
      toast(ctx(), 'Не удалось посчитать доплату: ${r.lastErr}');
      return;
    }
    final items = [for (final o in r.options) '${o.name} · ${devicesText(o.devices)} — доплата ${rub(o.charge)}'];
    final i = await pickSheet(ctx(), 'Больше устройств', items);
    if (i == null) return;
    final o = r.options[i];
    final name = '${o.name} · ${devicesText(o.devices)}';
    if (!o.enough) {
      final have = r.balance >= 0 ? 'На балансе ${rub(r.balance)}.' : '';
      if (await confirmSheet(ctx(), 'Не хватает баланса', 'Нужно ${rub(o.charge)}. $have Пополните баланс и повторите.', ok: 'Пополнить')) {
        final need = r.balance >= 0 ? o.charge - r.balance : o.charge;
        await topup(need > 0 ? need : o.charge);
      }
    } else if (await confirmSheet(ctx(), 'Перейти на «$name»?', 'С баланса спишется ${rub(o.charge)}. Срок подписки не изменится.', ok: 'Перейти')) {
      if (busy) return;
      busy = true;
      try {
        await c.upgrade(x.id, o.uuid);
        toast(ctx(), 'Тариф изменён');
      } catch (e) {
        toast(ctx(), 'Ошибка: ${errText(e)}');
      }
      busy = false;
    }
  }

  // ----- заморозка и ссылка -----
  Future<void> freeze(SubView x) async {
    if (!x.info.frozen && !await confirmSheet(ctx(), 'Заморозить подписку?', 'Подписка будет приостановлена, VPN отключится. Разморозить её можно в любой момент.', ok: 'Заморозить')) return;
    if (busy) return;
    busy = true;
    try {
      await c.freeze(x.id, !x.info.frozen);
      toast(ctx(), x.info.frozen ? 'Подписка разморожена' : 'Подписка заморожена');
    } catch (e) {
      toast(ctx(), 'Ошибка: ${errText(e)}');
    }
    busy = false;
  }

  Future<void> rotate(SubView x) async {
    if (x.rotateAt.isNotEmpty) {
      toast(ctx(), 'Ссылку можно обновить с ${fmtDateTime(x.rotateAt)}');
      return;
    }
    if (!await confirmSheet(ctx(), 'Обновить ссылку?', 'Старая ссылка перестанет работать, и по ней больше никто не подключится. Кто уже подключился по ней, останется до конца срока подписки.', ok: 'Обновить')) return;
    if (busy) return;
    busy = true;
    try {
      await c.rotate(x.id);
      toast(ctx(), 'Ссылка обновлена');
    } catch (e) {
      toast(ctx(), 'Ошибка: ${errText(e)}');
    }
    busy = false;
  }
}
