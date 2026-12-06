// Установщик и программа удаления PharmShop VPN в одном приложении.
// Режим выбирается аргументом: без аргументов — установка, --uninstall — удаление, /VERYSILENT — без окна.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'engine.dart';

const _bg = Color(0xFF131316);
const _card = Color(0xFF1D1C21);
const _line = Color(0xFF2B2A31);
const _blue = Color(0xFF3B8EF3);
const _violet = Color(0xFF8B7CFF);
const _muted = Color(0xFF8E8E98);

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final a = Args(args);
  if (a.uninstall && await relaunchFromTemp(a)) exit(0);
  if (a.silent) exit(await runSilent(a));

  await windowManager.ensureInitialized();
  const size = Size(760, 470);
  await windowManager.waitUntilReadyToShow(
    WindowOptions(
      size: size,
      center: true,
      backgroundColor: Colors.transparent,
      skipTaskbar: false,
      title: a.uninstall ? 'Удаление $kAppName' : 'Установка $kAppName',
      titleBarStyle: TitleBarStyle.hidden,
    ),
    () async {
      await windowManager.setAsFrameless();
      await windowManager.setResizable(false);
      await windowManager.setSize(size);
      await windowManager.center();
      await windowManager.show();
      await windowManager.focus();
    },
  );
  runApp(SetupApp(args: a));
}

class SetupApp extends StatelessWidget {
  const SetupApp({super.key, required this.args});
  final Args args;

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          useMaterial3: true,
          fontFamily: 'Segoe UI',
          scaffoldBackgroundColor: Colors.transparent,
          colorScheme: const ColorScheme.dark(primary: _blue),
        ),
        home: SetupPage(args: args),
      );
}

enum Stage { welcome, working, done, failed }

class SetupPage extends StatefulWidget {
  const SetupPage({super.key, required this.args});
  final Args args;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  late final bool un = widget.args.uninstall;
  Stage stage = Stage.welcome;
  String dir = defaultInstallDir();
  bool desktop = true, autostart = false, launch = true, wipeData = false;
  double progress = 0;
  String status = '';
  String error = '';
  int sizeMb = 90;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final prev = await installedDir();
    if (un) {
      final d = widget.args.dir ?? prev;
      if (d != null && mounted) setState(() => dir = d);
    } else {
      final auto = await hasAutostart();
      if (!mounted) return;
      setState(() {
        if (prev != null) dir = prev;
        autostart = auto;
      });
      final bytes = await payloadSizeBytes();
      if (mounted) setState(() => sizeMb = (bytes / 1048576).ceil());
    }
  }

  Future<void> _pick() async {
    final r = await pickFolder(dir);
    if (r != null && mounted) setState(() => dir = normalizeDir(r));
  }

  Future<void> _start() async {
    setState(() {
      stage = Stage.working;
      progress = 0;
      status = '';
    });
    void report(double f, String t) {
      if (mounted) {
        setState(() {
          progress = f;
          status = t;
        });
      }
    }

    try {
      if (un) {
        await uninstallApp(dir, wipeData: wipeData, report: report);
      } else {
        await installApp(InstallOpts(dir: dir, desktop: desktop, autostart: autostart), report);
      }
      if (mounted) setState(() => stage = Stage.done);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString().replaceFirst('Exception: ', '');
          stage = Stage.failed;
        });
      }
    }
  }

  Future<void> _finish() async {
    if (stage == Stage.working) return;
    if (!un && stage == Stage.done && launch) {
      try {
        await launchApp(dir);
      } catch (_) {/* не критично */}
    }
    if (un) await scheduleSelfCleanup();
    exit(0);
  }

  int get _stepIndex => switch (stage) {
        Stage.welcome => 0,
        Stage.working => 1,
        Stage.done => 3,
        Stage.failed => 1,
      };

  @override
  Widget build(BuildContext context) {
    // Material нужен как предок всего текста: без него Flutter рисует жёлтое двойное подчёркивание (стиль «нет Material»).
    return Material(
      type: MaterialType.transparency,
      textStyle: const TextStyle(fontFamily: 'Segoe UI', color: Colors.white, decoration: TextDecoration.none),
      child: Container(
        decoration: BoxDecoration(
          color: _bg,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: _line),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(21),
          child: Row(children: [_left(), Expanded(child: _right())]),
        ),
      ),
    );
  }

  // ---------- левая панель ----------

  Widget _left() {
    final heading = un ? 'Жаль, что вы\nуходите' : 'Быстрый и безопасный\nVPN в один клик';
    final sub = un ? 'Будем рады видеть вас снова.' : 'Обход блокировок, защита трафика и быстрые серверы.';
    final steps = un ? const ['Подтверждение', 'Удаление', 'Готово'] : const ['Приветствие', 'Установка', 'Готово'];
    return SizedBox(
      width: 250,
      child: DragToMoveArea(
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3B8EF3), Color(0xFF7479F6), Color(0xFF9B8CFF)]),
          ),
          child: Stack(children: [
            Positioned(left: -70, top: 108, child: _circle(180, 28)),
            Positioned(left: 80, top: 275, child: _circle(300, 36)),
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 30, 22, 28),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.asset('assets/logo.png', width: 64, height: 64, filterQuality: FilterQuality.medium)),
                const SizedBox(height: 26),
                Text(heading, style: const TextStyle(fontSize: 21, height: 1.18, fontWeight: FontWeight.w800, color: Colors.white)),
                const SizedBox(height: 10),
                Text(sub, style: TextStyle(fontSize: 13, height: 1.35, color: Colors.white.withAlpha(215))),
                const Spacer(),
                for (var i = 0; i < 3; i++) _step(i, steps[i]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _circle(double d, int alpha) => Container(width: d, height: d, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withAlpha(alpha)));

  Widget _step(int i, String label) {
    final active = i == _stepIndex, done = i < _stepIndex;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? Colors.white : (done ? Colors.white.withAlpha(70) : Colors.transparent),
            border: Border.all(color: Colors.white.withAlpha(active ? 255 : 120), width: 1.4),
          ),
          child: done
              ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
              : Text('${i + 1}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: active ? const Color(0xFF3B6FE0) : Colors.white.withAlpha(170))),
        ),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(fontSize: 14, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: Colors.white.withAlpha(active ? 255 : 175))),
      ]),
    );
  }

  // ---------- правая панель ----------

  Widget _right() {
    return Container(
      color: _bg,
      child: Stack(children: [
        const Positioned(top: 0, left: 0, right: 0, height: 40, child: DragToMoveArea(child: SizedBox.expand())),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(36, 40, 36, 28),
            child: switch (stage) {
              Stage.welcome => _welcome(),
              Stage.working => _working(),
              Stage.done => _finished(),
              Stage.failed => _failed(),
            },
          ),
        ),
        Positioned(top: 12, right: 12, child: _CloseButton(onTap: stage == Stage.working ? null : _finish)),
      ]),
    );
  }

  Widget _title(String t) => Text(t, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: Colors.white));

  Widget _desc(String t) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(t, style: const TextStyle(fontSize: 14, height: 1.4, color: _muted)),
      );

  Widget _pathBox({required bool editable}) => Container(
        height: 42,
        padding: const EdgeInsets.only(left: 16, right: 6),
        decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(21), border: Border.all(color: _line)),
        child: Row(children: [
          Expanded(child: Text(dir, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, color: Colors.white))),
          if (editable)
            TextButton(
              onPressed: _pick,
              style: TextButton.styleFrom(foregroundColor: _blue, padding: const EdgeInsets.symmetric(horizontal: 12), minimumSize: const Size(0, 30)),
              child: const Text('Изменить', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
            ),
        ]),
      );

  Widget _welcome() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title(un ? 'Удаление $kAppName' : 'Установка $kAppName'),
      _desc(un ? 'Приложение, ярлыки и автозапуск будут удалены с этого компьютера.' : 'Приложение установится за минуту. Папку и параметры можно изменить.'),
      const SizedBox(height: 26),
      const Text('ПАПКА УСТАНОВКИ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: _muted)),
      const SizedBox(height: 9),
      _pathBox(editable: !un),
      const SizedBox(height: 18),
      if (un)
        _Check('Удалить настройки и данные', wipeData, (v) => setState(() => wipeData = v))
      else ...[
        _Check('Ярлык на рабочем столе', desktop, (v) => setState(() => desktop = v)),
        const SizedBox(height: 12),
        _Check('Запускать вместе с Windows', autostart, (v) => setState(() => autostart = v)),
      ],
      const Spacer(),
      Row(children: [
        Text(un ? 'Версия $kVersion' : 'Потребуется $sizeMb МБ', style: const TextStyle(fontSize: 13.5, color: _muted)),
        const Spacer(),
        _Btn('Отмена', _finish),
        const SizedBox(width: 10),
        _Btn(un ? 'Удалить' : 'Установить', _start, primary: true, danger: un),
      ]),
    ]);
  }

  Widget _working() {
    final pc = (progress * 100).round();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title(un ? 'Удаляем…' : 'Устанавливаем…'),
      _desc(status.isEmpty ? 'Подождите немного.' : status),
      const Spacer(),
      Row(children: [
        Text('$pc%', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: Colors.white)),
        const Spacer(),
        Text(dir, style: const TextStyle(fontSize: 12, color: _muted)),
      ]),
      const SizedBox(height: 12),
      ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: LinearProgressIndicator(value: progress, minHeight: 9, backgroundColor: _card, valueColor: AlwaysStoppedAnimation(un ? const Color(0xFFFF5A5F) : _blue)),
      ),
      const Spacer(),
    ]);
  }

  Widget _finished() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: 52,
        height: 52,
        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [_blue, _violet])),
        child: const Icon(Icons.check_rounded, color: Colors.white, size: 30),
      ),
      const SizedBox(height: 18),
      _title(un ? '$kAppName удалён' : 'Всё готово!'),
      _desc(un ? 'Программа и ярлыки удалены. Спасибо, что были с нами.' : '$kAppName установлен. Можно подключаться.'),
      const SizedBox(height: 22),
      if (!un) _Check('Запустить $kAppName', launch, (v) => setState(() => launch = v)),
      const Spacer(),
      Row(children: [const Spacer(), _Btn(un ? 'Закрыть' : 'Готово', _finish, primary: true)]),
    ]);
  }

  Widget _failed() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title('Что-то пошло не так'),
      _desc(un ? 'Удаление не завершено.' : 'Установка не завершена.'),
      const SizedBox(height: 18),
      Expanded(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
          child: SingleChildScrollView(child: SelectableText(error, style: const TextStyle(fontSize: 12.5, height: 1.4, color: Color(0xFFFF8A8E)))),
        ),
      ),
      const SizedBox(height: 16),
      Row(children: [const Spacer(), _Btn('Закрыть', _finish), const SizedBox(width: 10), _Btn('Повторить', _start, primary: true)]),
    ]);
  }
}

// ---------- элементы ----------

class _Check extends StatelessWidget {
  const _Check(this.label, this.value, this.onChanged);
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onChanged(!value),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: value ? _blue : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: value ? _blue : const Color(0xFF3A3A42), width: 1.5),
              ),
              child: value ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
            ),
            const SizedBox(width: 12),
            Text(label, style: const TextStyle(fontSize: 15, color: Colors.white)),
          ]),
        ),
      );
}

class _Btn extends StatelessWidget {
  const _Btn(this.label, this.onTap, {this.primary = false, this.danger = false});
  final String label;
  final VoidCallback? onTap;
  final bool primary, danger;

  @override
  Widget build(BuildContext context) {
    final c1 = danger ? const Color(0xFFFF6B6F) : _blue;
    final c2 = danger ? const Color(0xFFE5484D) : const Color(0xFF4F9BFF);
    final r = BorderRadius.circular(14);
    return Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: Container(
        decoration: BoxDecoration(
          color: primary ? null : _card,
          gradient: primary ? LinearGradient(colors: [c2, c1], begin: Alignment.topCenter, end: Alignment.bottomCenter) : null,
          borderRadius: r,
          border: primary ? null : Border.all(color: _line),
          boxShadow: primary ? [BoxShadow(color: c1.withAlpha(90), blurRadius: 22, offset: const Offset(0, 8))] : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: r,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
          ),
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onTap == null ? 0.3 : 1,
        child: IconButton(onPressed: onTap, icon: const Icon(Icons.close_rounded, size: 20), color: _muted, splashRadius: 18, tooltip: 'Закрыть'),
      );
}
