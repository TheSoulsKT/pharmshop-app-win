// Анимированный фон оформления (порт renderer/fx.js, FxView.kt): снег, листья, лепестки, блики, звёзды,
// «рэп-символы», искры, руны, трассеры, неон, дождь из символов, цифровые полосы, пузырьки.
// Лежит под содержимым, касаний не перехватывает; в свёрнутом окне не рисует.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';

import 'package:pharmshop_vpn/theme/app_theme.dart';

const _count = <String, int>{
  'snow': 45, 'leaves': 26, 'petals': 30, 'sun': 22, 'stars': 70, 'rap': 22, 'embers': 46,
  'runes': 20, 'tracers': 12, 'neon': 24, 'matrix': 36, 'glitch': 18, 'bubbles': 26,
};

Color _hex(String h) => Color(int.parse('FF${h.substring(1)}', radix: 16));

class _P {
  _P(this.x, this.y, this.s, this.v, this.sway, this.ph, this.a, this.rot, this.vr, this.col, this.ch);
  double x, y, s, v, sway, ph, a, rot, vr;
  final Color col;
  final String ch;
  TextPainter? tp;
}

/// Частицы и их отрисовка. Не зависит от виджетов: [configure] вызывают при смене темы или размера.
class _Engine extends ChangeNotifier {
  final _rnd = math.Random();
  String kind = 'none';
  bool light = false;
  Color accent = Colors.white;
  int density = 1;
  double w = 0, h = 0, t = 0;
  List<_P> ps = [];

  // падающая звезда
  double _shoot = -1, _shootIn = 2.5, _sx = 0, _sy = 0;

  String _key = '';

  double get _r => _rnd.nextDouble();
  String _pick(List<String> a) => a[_rnd.nextInt(a.length)];

  void configure(String kind, bool light, Color accent, int density, double w, double h) {
    final key = '$kind|$light|${accent.value}|$density|${w.round()}x${h.round()}';
    if (key == _key) return;
    _key = key;
    this.kind = kind;
    this.light = light;
    this.accent = accent;
    this.density = density;
    this.w = w;
    this.h = h;
    _populate();
  }

  void _populate() {
    ps = [];
    if (w <= 0 || h <= 0) return;
    final k = const {0: 0.5, 1: 1.0, 2: 1.7}[density] ?? 1.0;
    final n = _count[kind] ?? 0;
    final total = n == 0 ? 0 : math.max(1, (n * k).floor());
    for (var i = 0; i < total; i++) {
      ps.add(_make(true));
    }
  }

  _P _make(bool anywhere) {
    double s = 1, v = 0, sway = 0, a = 0, vr = 0;
    String col = '#000000', ch = '';
    switch (kind) {
      case 'snow':
        s = 1.5 + _r * 2.5; v = 28 + s * 9; sway = 6 + _r * 14; a = 110 + _r * 110;
        col = light ? '#8FA6C4' : '#FFFFFF';
        break;
      case 'leaves':
        s = 5 + _r * 4; v = 32 + _r * 30; sway = 16 + _r * 26; a = 190 + _r * 60;
        col = _pick(['#E8833A', '#C2410C', '#F2B33D', '#9A3412', '#D97706']); vr = (_r - 0.5) * 140;
        break;
      case 'petals':
        s = 3.5 + _r * 3; v = 24 + _r * 26; sway = 18 + _r * 28; a = 170 + _r * 70;
        col = _pick(['#F9A8D4', '#F472B6', '#FBCFE8', '#FFFFFF']); vr = (_r - 0.5) * 100;
        break;
      case 'sun':
        s = 3 + _r * 9; v = -(14 + _r * 22); sway = 8 + _r * 14; a = (light ? 70 : 50) + _r * 70;
        col = _pick(['#FFD54F', '#FFB300', '#FF8A3D', '#FFFFFF']);
        break;
      case 'stars':
        s = 0.6 + _r * 1.6; a = 120 + _r * 135;
        col = light ? _pick(['#7C6CF5', '#9A8CFF']) : _pick(['#FFFFFF', '#CFD3FF', '#B9A8FF']);
        break;
      case 'rap':
        s = 9 + _r * 9; v = 34 + _r * 36; sway = 8 + _r * 14; a = 90 + _r * 110;
        col = _r < 0.33 ? '' : _pick(['#FFD700', '#FFFFFF', '#FFD700']); vr = (_r - 0.5) * 40;
        ch = _pick([r'$', '◆', r'$', '✦']);
        break;
      case 'embers':
        s = 1.2 + _r * 2.2; v = -(40 + _r * 60); sway = 10 + _r * 18; a = 130 + _r * 120;
        col = _pick(['#FF5A1F', '#FF9A1F', '#FFD23F', '#FF3B0F']);
        break;
      case 'runes':
        s = 9 + _r * 8; v = 18 + _r * 24; sway = 6 + _r * 16; a = 90 + _r * 100;
        col = light ? _pick(['#D8432A', '#B8860B', '#8C2A1B']) : _pick(['#E8553A', '#FFD27A', '#FFFFFF', '#C23C2A']);
        vr = (_r - 0.5) * 50; ch = _pick(['◆', '✦', '◇', '▲']);
        break;
      case 'tracers':
        s = 20 + _r * 28; v = 420 + _r * 380; a = 70 + _r * 110;
        col = light ? _pick(['#E08A12', '#B86A00']) : _pick(['#FFB347', '#FFE08A', '#FFFFFF']);
        break;
      case 'neon':
        s = 4 + _r * 12; v = -(10 + _r * 20); sway = 10 + _r * 14; a = (light ? 70 : 45) + _r * 70;
        col = _pick(['#FF4FA3', '#00E5FF', '#FFB35C', '#B66DFF']);
        break;
      case 'matrix':
        s = 11 + _r * 5; v = 60 + _r * 90; a = 70 + _r * 150;
        col = light ? _pick(['#0FA84A', '#0B7A36']) : _pick(['#00FF66', '#2EFF8B', '#00C853']);
        ch = _pick(['0', '1', '2', '3', '5', '7', '9', 'A', 'X', 'Z']);
        break;
      case 'glitch':
        s = 6 + _r * 28; a = 80 + _r * 150;
        col = light ? _pick(['#D9A800', '#0891B2', '#DB2777']) : _pick(['#FCEE0A', '#00F0FF', '#FF2E93']);
        break;
      case 'bubbles':
        s = 2 + _r * 7; v = -(24 + _r * 34); sway = 8 + _r * 12; a = 70 + _r * 90;
        col = light ? _pick(['#0E9CB8', '#38BDF8']) : _pick(['#7FE9F2', '#FFFFFF', '#38BDF8']);
        break;
    }
    final y = anywhere ? _r * h : (v < 0 ? h + s * 2 : -s * 2);
    final color = col.isEmpty ? accent : _hex(col);
    final p = _P(_r * w, y, s, v, sway, _r * 6.28, a / 255, kind == 'matrix' ? 0 : _r * 360, vr, color, ch);
    if (ch.isNotEmpty) {
      p.tp = TextPainter(
        text: TextSpan(text: ch, style: TextStyle(fontSize: s, fontWeight: FontWeight.w700, fontFamily: 'Segoe UI', color: color.withOpacity(p.a.clamp(0.0, 1.0)))),
        textDirection: TextDirection.ltr,
      )..layout();
    }
    return p;
  }

  void update(double dt) {
    t += dt;
    if (kind != 'stars' && kind != 'glitch') {
      for (final p in ps) {
        p.y += p.v * dt;
        p.rot += p.vr * dt;
        if ((p.v > 0 && p.y > h + p.s * 2) || (p.v < 0 && p.y < -p.s * 2)) {
          final n = _make(false);
          p.x = n.x;
          p.y = n.y;
        }
      }
    }
    if (kind == 'stars') _shootingStarStep(dt);
    notifyListeners();
  }

  void _shootingStarStep(double dt) {
    if (_shoot < 0) {
      _shootIn -= dt;
      if (_shootIn <= 0) {
        _shoot = 0;
        _sx = _r * w * 0.6;
        _sy = _r * h * 0.3;
        _shootIn = 5 + _r * 6;
      }
      return;
    }
    _shoot += dt / 0.9;
    if (_shoot >= 1) _shoot = -1;
  }

  Color _a(Color c, double a) => c.withOpacity(a.clamp(0.0, 1.0));

  void paint(Canvas canvas, Size size) {
    if (kind == 'none') return;
    final fill = Paint()..style = PaintingStyle.fill;
    final stroke = Paint()..style = PaintingStyle.stroke;
    for (final p in ps) {
      final x = p.x + math.sin(t * 0.8 + p.ph) * p.sway;
      fill.color = _a(p.col, p.a);
      switch (kind) {
        case 'snow':
          canvas.drawCircle(Offset(x, p.y), p.s, fill);
          break;
        case 'leaves':
        case 'petals':
          final k = kind == 'petals' ? 0.6 : 0.85;
          canvas.save();
          canvas.translate(x, p.y);
          canvas.rotate(p.rot * math.pi / 180);
          final path = Path()
            ..moveTo(-p.s, 0)
            ..quadraticBezierTo(0, -p.s * k, p.s, 0)
            ..quadraticBezierTo(0, p.s * k, -p.s, 0);
          canvas.drawPath(path, fill);
          canvas.restore();
          break;
        case 'sun':
        case 'neon':
        case 'bubbles':
          fill.color = _a(p.col, p.a / 2);
          canvas.drawCircle(Offset(x, p.y), p.s, fill);
          stroke
            ..color = _a(p.col, p.a)
            ..strokeWidth = 1;
          canvas.drawCircle(Offset(x, p.y), p.s, stroke);
          break;
        case 'stars':
          final tw = 0.5 + 0.5 * math.sin(t * 1.5 + p.ph);
          fill.color = _a(p.col, p.a * (0.25 + 0.75 * tw));
          canvas.drawCircle(Offset(p.x, p.y), p.s, fill);
          break;
        case 'embers':
          final fl = 0.55 + 0.45 * math.sin(t * 7 + p.ph);
          fill.color = _a(p.col, p.a * fl);
          canvas.drawCircle(Offset(x, p.y), p.s, fill);
          break;
        case 'tracers':
          stroke
            ..color = _a(p.col, p.a)
            ..strokeWidth = 1.4
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(Offset(x + p.s * 0.18, p.y - p.s), Offset(x, p.y), stroke);
          break;
        case 'glitch':
          final k = 0.5 + 0.5 * math.sin(t * (2 + (p.ph % 3)) + p.ph);
          fill.color = _a(p.col, p.a * k * k * k);
          canvas.drawRect(Rect.fromLTWH(p.x - p.s, p.y - 1.5, p.s * 2, 3), fill);
          break;
        case 'rap':
        case 'runes':
        case 'matrix':
          final tp = p.tp;
          if (tp == null) break;
          canvas.save();
          canvas.translate(x, p.y);
          canvas.rotate(p.rot * math.pi / 180);
          final base = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
          tp.paint(canvas, Offset(-tp.width / 2, p.s * 0.35 - base));
          canvas.restore();
          break;
      }
    }
    if (kind == 'stars' && _shoot >= 0) {
      const dx = 0.85, dy = 0.52, tail = 90.0;
      final run = w * 0.55 * _shoot;
      final hx = _sx + dx * run, hy = _sy + dy * run;
      stroke
        ..color = _a(light ? const Color(0xFF7C6CF5) : Colors.white, (1 - _shoot) * 0.86)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(hx - dx * tail, hy - dy * tail), Offset(hx, hy), stroke);
    }
  }
}

class _FxPainter extends CustomPainter {
  _FxPainter(this.e) : super(repaint: e);
  final _Engine e;
  @override
  void paint(Canvas canvas, Size size) => e.paint(canvas, size);
  @override
  bool shouldRepaint(covariant _FxPainter old) => false;
}

class FxBackground extends StatefulWidget {
  const FxBackground({super.key});
  @override
  State<FxBackground> createState() => _FxBackgroundState();
}

class _FxBackgroundState extends State<FxBackground> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _engine = _Engine();
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  bool _visible = true;
  bool _want = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_onTick);
  }

  void _onTick(Duration d) {
    final dt = _last == Duration.zero ? 0.016 : math.min(0.05, (d - _last).inMicroseconds / 1e6);
    _last = d;
    _engine.update(dt);
  }

  void _sync() {
    final run = _want && _visible;
    if (run && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // в свёрнутом окне не рисуем
    _visible = s != AppLifecycleState.hidden && s != AppLifecycleState.paused && s != AppLifecycleState.detached;
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _engine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppTheme>();
    final kind = t.fx ? t.skin.fx : 'none';
    _want = kind != 'none';
    if (!_want) {
      _sync();
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(builder: (context, c) {
          final size = c.biggest;
          _engine.configure(kind, t.light, t.accent, t.fxDensity, size.width.isFinite ? size.width : 0, size.height.isFinite ? size.height : 0);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _sync();
          });
          return CustomPaint(painter: _FxPainter(_engine), size: Size.infinite);
        }),
      ),
    );
  }
}
