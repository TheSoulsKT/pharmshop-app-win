// Стартовая заставка (порт renderer/splash.js, Splash.kt): один раз при первом запуске.
// Дрейфующие пятна света, расходящиеся кольца, мерцающие точки, логотип «выпрыгивает»,
// фразы по буквам с бликом. Клик, Esc, Enter или пробел — пропустить.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:pharmshop_vpn/theme/app_theme.dart';
import 'package:pharmshop_vpn/ui/widgets.dart';

class _Step {
  const _Step(this.text, this.accent, this.size, this.hold);
  final String text;
  final String? accent;
  final double size;
  final int hold;
}

const _steps = [
  _Step('Привет!', null, 40, 700),
  _Step('Это PharmShop VPN для Windows', 'PharmShop VPN', 24, 1100),
  _Step('Разработка и дизайн - starboy', 'starboy', 24, 1100),
  _Step('Выпущено Pharm', 'Pharm', 28, 1000),
];

String _logoSvg(Color accent) {
  final h = accent.value.toRadixString(16).padLeft(8, '0').substring(2);
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
      '<rect width="100" height="100" rx="24" fill="#$h"/>'
      '<path d="M20 55L20 20L38 34Q50 30 62 34L80 20L80 55Q80 82 50 82Q20 82 20 55Z" fill="#0B0B0D"/>'
      '<path d="M30 58L36 50L42 58M58 58L64 50L70 58" fill="none" stroke="#fff" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round"/></svg>';
}

class SplashOverlay extends StatefulWidget {
  const SplashOverlay({super.key, required this.onDone});

  /// Вызывается один раз, когда заставка закончилась или её пропустили.
  final VoidCallback onDone;

  @override
  State<SplashOverlay> createState() => _SplashOverlayState();
}

class _SplashOverlayState extends State<SplashOverlay> with TickerProviderStateMixin {
  late final AnimationController _intro, _float, _fade, _line, _shine;
  final List<Timer> _timers = [];
  bool _done = false;
  bool _on = true;
  int _idx = -1;
  bool _out = false;
  _Step? _step;

  @override
  void initState() {
    super.initState();
    _on = th(context, listen: false).anim;
    _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
    _float = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900));
    _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
    _line = AnimationController(vsync: this);
    _shine = AnimationController(vsync: this);
    if (_on) {
      _intro.forward();
      _later(() => _float.repeat(reverse: true), 1000);
    }
    _later(_next, _on ? 950 : 0);
  }

  void _later(VoidCallback fn, int ms) {
    _timers.add(Timer(Duration(milliseconds: ms), () {
      if (mounted && !_done) fn();
    }));
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    _intro.dispose();
    _float.dispose();
    _fade.dispose();
    _line.dispose();
    _shine.dispose();
    super.dispose();
  }

  void _finish() {
    if (_done) return;
    _done = true;
    for (final t in _timers) {
      t.cancel();
    }
    if (_on) {
      _fade.forward().whenComplete(() {
        if (mounted) widget.onDone();
      });
    } else {
      widget.onDone();
    }
  }

  void _next() {
    _idx++;
    if (_idx >= _steps.length) {
      _finish();
      return;
    }
    final s = _steps[_idx];
    final last = _idx == _steps.length - 1;
    setState(() {
      _step = s;
      _out = false;
    });
    if (!_on) {
      _line.value = 1;
      _later(() => last ? _finish() : _next(), s.hold);
      return;
    }
    // «въезд»: 900 мс, затем блик по строке
    _line.duration = const Duration(milliseconds: 900);
    _line.forward(from: 0);
    final n = s.text.replaceAll(' ', '').length;
    _shine.duration = Duration(milliseconds: 520 + 28 * n);
    _later(() => _shine.forward(from: 0), 900);
    _later(() {
      _later(() {
        if (last) {
          _finish();
          return;
        }
        // уход: буквы взлетают, 450 мс
        setState(() => _out = true);
        _line.duration = const Duration(milliseconds: 450);
        _line.forward(from: 0);
        _later(_next, 480);
      }, s.hold);
    }, 980);
  }

  @override
  Widget build(BuildContext context) {
    final t = th(context);
    return AnimatedBuilder(
      animation: _fade,
      builder: (_, child) {
        final f = Curves.easeIn.transform(_fade.value);
        return Opacity(opacity: 1 - f, child: Transform.scale(scale: 1 + .06 * f, child: child));
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent && (e.logicalKey == LogicalKeyboardKey.escape || e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.space)) {
            _finish();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _finish,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Material(
              color: t.bg,
              child: Stack(children: [
                Positioned.fill(child: _SplashBg(accent: t.accent, bg: t.bg, light: t.light)),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: Align(
                    alignment: const Alignment(0, -.14),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      _logo(t.accent),
                      const SizedBox(height: 30),
                      SizedBox(
                        height: 110,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Center(child: _step == null ? const SizedBox.shrink() : _waveLine(t, _step!)),
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
                Positioned(
                  top: 64,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: _fadeIn(
                      delay: 700,
                      dur: 600,
                      to: 1,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(14, 5, 12, 5),
                        decoration: BoxDecoration(color: t.accent.withOpacity(.14), borderRadius: BorderRadius.circular(12 * kCorner), border: Border.all(color: t.accent.withOpacity(.47))),
                        child: Text('STABLE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 2.75, color: t.accent)),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 40,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: _fadeIn(delay: 1800, dur: 700, to: .8, child: Text('Нажмите, чтобы пропустить', style: TextStyle(fontSize: 12, color: t.mute))),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// Плавное появление по времени [_intro] (1800 мс): с задержкой [delay], длительностью [dur] до прозрачности [to].
  Widget _fadeIn({required int delay, required int dur, required double to, required Widget child}) {
    if (!_on) return Opacity(opacity: to, child: child);
    return AnimatedBuilder(
      animation: _intro,
      builder: (_, c) {
        final ms = _intro.value * 1800;
        return Opacity(opacity: to * ((ms - delay) / dur).clamp(0.0, 1.0), child: c);
      },
      child: child,
    );
  }

  Widget _logo(Color accent) {
    final svg = SvgPicture.string(_logoSvg(accent), width: 104, height: 104);
    if (!_on) return svg;
    return AnimatedBuilder(
      animation: Listenable.merge([_intro, _float]),
      builder: (_, c) {
        final ms = _intro.value * 1800;
        final p = ((ms - 150) / 850).clamp(0.0, 1.0);
        final e = const Cubic(.3, 1.8, .5, 1).transform(p);
        final dy = -6 * Curves.easeInOut.transform(_float.value);
        return Opacity(
          opacity: p <= 0 ? 0 : 1,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.rotate(angle: _lerp(-25, 0, e) * math.pi / 180, child: Transform.scale(scale: _lerp(.2, 1, e), child: c)),
          ),
        );
      },
      child: svg,
    );
  }

  double _lerp(double a, double b, double t) => a + (b - a) * t;

  /// Строка из букв: каждая «выпрыгивает» снизу волной, потом по строке бежит блик; уход — буквы взлетают.
  Widget _waveLine(AppTheme t, _Step step) {
    final text = step.text;
    final ai = step.accent == null ? -1 : text.indexOf(step.accent!);
    final al = step.accent?.length ?? 0;
    final words = text.split(' ');
    final total = words.fold<int>(0, (a, w) => a + w.length);
    final n = math.max(1, total - 1);
    var pos = 0, ci = 0;
    final wordWidgets = <Widget>[];
    for (final word in words) {
      final chars = <Widget>[];
      for (var i = 0; i < word.length; i++) {
        final acc = ai >= 0 && pos + i >= ai && pos + i < ai + al;
        chars.add(_wave(word[i], ci, n, acc, step.size, t));
        ci++;
      }
      pos += word.length + 1;
      wordWidgets.add(Row(mainAxisSize: MainAxisSize.min, children: chars));
    }
    return AnimatedBuilder(
      animation: Listenable.merge([_line, _shine]),
      builder: (_, __) => Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: step.size * .28, children: wordWidgets),
    );
  }

  Widget _wave(String ch, int i, int n, bool acc, double size, AppTheme t) {
    return AnimatedBuilder(
      animation: Listenable.merge([_line, _shine]),
      builder: (_, __) {
        double op = 1, dy = 0, rot = 0, sc = 1;
        if (_on) {
          final f = i / n;
          if (!_out) {
            // 900 мс: у буквы своя задержка 0.55·f и длительность 0.45 общего времени
            final p = ((_line.value - .55 * f) / .45).clamp(0.0, 1.0);
            final e = const Cubic(.2, 1.9, .4, 1).transform(p);
            op = p <= 0 ? 0 : (p >= 1 ? 1 : e.clamp(0.0, 1.0));
            final sgn = i % 2 == 0 ? -16.0 : 16.0;
            dy = _lerp(30, 0, e);
            rot = _lerp(sgn, 0, e) * math.pi / 180;
            sc = _lerp(.5, 1, e);
          } else {
            final p = ((_line.value - .5 * f) / .5).clamp(0.0, 1.0);
            final e = Curves.easeIn.transform(p);
            op = 1 - e;
            dy = _lerp(0, -28, e);
            sc = _lerp(1, 1.08, e);
          }
        }
        final base = t.text;
        Color col = acc ? t.accent : base;
        if (_on && !acc && !_out && _shine.isAnimating) {
          final total = _shine.duration!.inMilliseconds;
          final q = ((_shine.value * total - i * 28) / 520).clamp(0.0, 1.0);
          final peak = t.light ? t.accent : Colors.white;
          col = q < .5 ? Color.lerp(base, peak, q / .5)! : Color.lerp(peak, base, (q - .5) / .5)!;
        }
        return Opacity(
          opacity: op.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.rotate(angle: rot, child: Transform.scale(scale: sc, child: Text(ch, style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, height: 1.12, color: col)))),
          ),
        );
      },
    );
  }
}

/// Фон заставки: дрейфующие пятна света, расходящиеся кольца, мерцающие точки.
class _SplashBg extends StatefulWidget {
  const _SplashBg({required this.accent, required this.bg, required this.light});
  final Color accent, bg;
  final bool light;
  @override
  State<_SplashBg> createState() => _SplashBgState();
}

class _SplashBgState extends State<_SplashBg> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _clock = ValueNotifier<double>(0);
  late final List<List<double>> _dots; // x, y, sp, r, ph

  @override
  void initState() {
    super.initState();
    var s = 7;
    double rnd() {
      s = (s * 16807) % 2147483647;
      return s / 2147483647;
    }

    _dots = List.generate(36, (_) => [rnd(), rnd(), 0.4 + rnd() * 1.2, 1 + rnd() * 1.6, rnd() * 6.28]);
    _ticker = createTicker((d) => _clock.value = d.inMicroseconds / 1e6)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          painter: _BgPainter(_clock, widget.accent, widget.bg, widget.light, _dots),
          size: Size.infinite,
        ),
      );
}

class _BgPainter extends CustomPainter {
  _BgPainter(this.clock, this.accent, this.bg, this.light, this.dots) : super(repaint: clock);
  final ValueNotifier<double> clock;
  final Color accent, bg;
  final bool light;
  final List<List<double>> dots;

  void _blob(Canvas c, Offset o, double r, Color col, double a) {
    final shader = RadialGradient(colors: [col.withOpacity(a.clamp(0.0, 1.0)), col.withOpacity(0)]).createShader(Rect.fromCircle(center: o, radius: r));
    c.drawCircle(o, r, Paint()..shader = shader);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value, w = size.width, h = size.height;
    final appear = (t / 0.9).clamp(0.0, 1.0);
    final k = light ? 0.55 : 1.0, a = appear;
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    final big = math.max(w, h);
    _blob(canvas, Offset(w * (0.25 + 0.10 * math.sin(t * 0.6)), h * (0.30 + 0.06 * math.cos(t * 0.5))), big * 0.7, accent, 0.32 * a * k);
    _blob(canvas, Offset(w * (0.80 + 0.08 * math.cos(t * 0.45)), h * (0.72 + 0.07 * math.sin(t * 0.7))), big * 0.65, Color.lerp(accent, const Color(0xFF8B5CF6), 0.6)!, 0.26 * a * k);
    final cx = w / 2, cy = h * 0.40;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (var i = 0; i < 3; i++) {
      final p = (t * 0.32 + i / 3) % 1;
      ring.color = accent.withOpacity(((1 - p) * 90 / 255 * a * k).clamp(0.0, 1.0));
      canvas.drawCircle(Offset(cx, cy), 50 + p * 190, ring);
    }
    final dot = Paint();
    for (final d in dots) {
      final y = (((d[1] - t * 0.015 * d[2]) % 1) + 1) % 1;
      final tw = 0.5 + 0.5 * math.sin(t * d[2] * 2 + d[4]);
      final al = (tw * 150 / 255 * a * k).clamp(0.0, 1.0);
      dot.color = light ? accent.withOpacity(al) : Colors.white.withOpacity(al);
      canvas.drawCircle(Offset(d[0] * w, y * h), d[3], dot);
    }
  }

  @override
  bool shouldRepaint(covariant _BgPainter old) => old.accent != accent || old.bg != bg || old.light != light;
}
