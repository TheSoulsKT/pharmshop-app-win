// Карточка-шапка с котом-аватаркой (порт renderer/hero.js и catHero из ui.js) и сезонная плашка.
// cs — состояние кота: 0 включён, 1 подписка заморожена, 2 нет подписки, 3 выключен, 4 подключается.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:pharmshop_vpn/services/models.dart';
import 'package:pharmshop_vpn/theme/cats.dart';
import 'package:pharmshop_vpn/theme/app_theme.dart';
import 'package:pharmshop_vpn/ui/widgets.dart';

class HeroSpec {
  const HeroSpec({required this.cs, required this.title, required this.sub, this.stats = const []});
  final int cs;
  final String title, sub;

  /// До трёх «таблеток»: (подпись, значение).
  final List<(String, String)> stats;

  String get key => '$cs|$title|$sub|${stats.map((e) => '${e.$1}=${e.$2}').join(';')}';
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

/// Значение между ключевыми кадрами: offsets/values одной длины, на каждом отрезке своя кривая.
double _keyframes(List<double> offsets, List<double> values, double t, Curve curve) {
  for (var i = 1; i < offsets.length; i++) {
    if (t <= offsets[i]) {
      final span = offsets[i] - offsets[i - 1];
      final p = span <= 0 ? 1.0 : (t - offsets[i - 1]) / span;
      return _lerp(values[i - 1], values[i], curve.transform(p.clamp(0.0, 1.0)));
    }
  }
  return values.last;
}

ColorFilter _saturate(double s) {
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  return ColorFilter.matrix(<double>[
    lr + (1 - lr) * s, lg - lg * s, lb - lb * s, 0, 0,
    lr - lr * s, lg + (1 - lg) * s, lb - lb * s, 0, 0,
    lr - lr * s, lg - lg * s, lb + (1 - lb) * s, 0, 0,
    0, 0, 0, 1, 0,
  ]);
}

/// Кот в круглой рамке, свечение и кольца. [react]: разовая реакция на смену —
/// 1 проснулся, 2 уснул, 3 ошибка (мотает головой), 4 начал просыпаться.
class CatHero extends StatefulWidget {
  const CatHero({super.key, required this.accent, required this.state, required this.badgeBg, required this.catIndex, required this.cutout, this.react = 0});
  final Color accent, badgeBg, cutout;
  final int state, catIndex, react;

  @override
  State<CatHero> createState() => _CatHeroState();
}

class _CatHeroState extends State<CatHero> with TickerProviderStateMixin {
  late final AnimationController _rings, _zs, _motion, _react, _tap;
  late final bool _on;

  int get _st => widget.state;

  @override
  void initState() {
    super.initState();
    _on = th(context, listen: false).anim;
    _rings = AnimationController(vsync: this, duration: Duration(milliseconds: _st == 4 ? 1500 : 3000));
    _zs = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
    _motion = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _st == 0 ? 2000 : (_st == 4 ? 320 : 2600)),
    );
    _react = AnimationController(vsync: this, duration: Duration(milliseconds: const {1: 800, 2: 650, 3: 460, 4: 420}[widget.react] ?? 1));
    _tap = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));
    if (_on) {
      if (_st == 0 || _st == 4) _rings.repeat();
      if (_st == 2 || _st == 3) {
        _zs.repeat();
        _motion.repeat(reverse: true);
      }
      if (_st == 0 || _st == 4) _motion.repeat(reverse: true);
      if (widget.react != 0) _react.forward();
    }
  }

  @override
  void dispose() {
    _rings.dispose();
    _zs.dispose();
    _motion.dispose();
    _react.dispose();
    _tap.dispose();
    super.dispose();
  }

  void _onTap() {
    if (_on) _tap.forward(from: 0);
  }

  Widget _ring(double scale, double opacity, {double width = 2}) => Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: Transform.scale(
          scale: scale,
          child: Container(width: 92, height: 92, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: widget.accent, width: width))),
        ),
      );

  List<Widget> _ringWidgets() {
    final out = <Widget>[];
    final n = (_st == 0 || _st == 4) ? 3 : (_st == 1 ? 1 : 0);
    for (var i = 0; i < n; i++) {
      if ((_st == 0 || _st == 4) && _on) {
        out.add(AnimatedBuilder(
          animation: _rings,
          builder: (_, __) {
            final p = ((_rings.value - i / 3) % 1 + 1) % 1;
            final e = const Cubic(.2, .8, .4, 1).transform(p);
            return _ring(_lerp(1, 1.7, e), _lerp(.5, 0, e));
          },
        ));
      } else {
        out.add(_ring(1.2 + .25 * i, .34 - .1 * i));
      }
    }
    if (widget.react == 1 && _on) {
      out.add(AnimatedBuilder(
        animation: _react,
        builder: (_, __) {
          final p = (_react.value * 800 / 750).clamp(0.0, 1.0);
          final e = const Cubic(.1, .7, .3, 1).transform(p);
          return _ring(_lerp(1, 2.5, e), _lerp(.8, 0, e), width: 3);
        },
      ));
    }
    return out;
  }

  Widget _catImage() {
    Widget img = CatImage(widget.catIndex, size: 112);
    if (_st == 1) {
      img = ColorFiltered(colorFilter: ColorFilter.mode(widget.accent.withOpacity(80 / 255), BlendMode.srcATop), child: img);
    } else if (_st == 2) {
      img = Opacity(opacity: 190 / 255, child: ColorFiltered(colorFilter: _saturate(.1), child: img));
    } else if (_st == 3) {
      img = Opacity(opacity: 215 / 255, child: ColorFiltered(colorFilter: _saturate(.3), child: img));
    }
    if ((_st == 2 || _st == 3) && _on) {
      img = AnimatedBuilder(
        animation: _motion,
        builder: (_, child) => Transform.scale(scale: 1 + .035 * Curves.easeInOut.transform(_motion.value), child: child),
        child: img,
      );
    }
    return img;
  }

  Widget _catBox() {
    final a = widget.accent;
    final live = _st == 0 || _st == 1 || _st == 4;
    final icon = _st == 0 ? Icons.check : (_st == 1 ? Icons.ac_unit : Icons.bolt);
    final box = SizedBox(
      width: 88,
      height: 88,
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(shape: BoxShape.circle, color: widget.badgeBg, border: Border.all(color: live ? a : a.withOpacity(90 / 255), width: live ? 3 : 2)),
        ),
        Positioned(left: -12, top: -12, width: 112, height: 112, child: _catImage()),
        if (_st != 2)
          Positioned(
            left: 60,
            top: 60,
            width: 30,
            height: 30,
            child: Container(
              decoration: BoxDecoration(shape: BoxShape.circle, color: a, border: Border.all(color: widget.cutout, width: 3)),
              child: Icon(icon, size: 18, color: Colors.white),
            ),
          ),
      ]),
    );
    return GestureDetector(
      onTap: _onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedBuilder(
          animation: Listenable.merge([_motion, _react, _tap]),
          builder: (_, child) {
            var dx = 0.0, dy = 0.0, sc = 1.0, rot = 0.0;
            if (_on) {
              final m = Curves.easeInOut.transform(_motion.value);
              if (_st == 0) dy += -4 * m;
              if (_st == 4) rot += _lerp(-7, 7, m) * math.pi / 180;
              final r = _react.value;
              switch (widget.react) {
                case 1:
                  final e = const Cubic(.3, 1.9, .5, 1).transform((r * 800 / 620).clamp(0.0, 1.0));
                  sc *= _lerp(.78, 1, e);
                  rot += _lerp(-12, 0, e) * math.pi / 180;
                  break;
                case 2:
                  dy += _keyframes(const [0, .36, .6, .8, .9, 1], const [-8, 0, -2.5, 0, -.7, 0], r, Curves.easeIn);
                  break;
                case 3:
                  const xs = <double>[0, -10, 10, -8, 8, -4, 4, 0];
                  final f = r * (xs.length - 1);
                  final i = f.floor().clamp(0, xs.length - 2);
                  dx += _lerp(xs[i], xs[i + 1], f - i);
                  break;
                case 4:
                  sc *= _lerp(.88, 1, const Cubic(.3, 1.7, .5, 1).transform(r));
                  break;
              }
              final tp = _tap.value;
              if (tp > 0) sc *= tp < .3 ? 1 + .12 * Curves.easeOut.transform(tp / .3) : 1 + .12 * (1 - Curves.easeInOut.transform((tp - .3) / .7));
            }
            return Transform.translate(offset: Offset(dx, dy), child: Transform.rotate(angle: rot, child: Transform.scale(scale: sc, child: child)));
          },
          child: box,
        ),
      ),
    );
  }

  List<Widget> _zWidgets() {
    const chars = [('z', 13.0), ('Z', 16.0), ('Z', 20.0)];
    return [
      for (var k = 0; k < 3; k++)
        Positioned.fill(
          child: IgnorePointer(
            child: Center(
              child: AnimatedBuilder(
                animation: _zs,
                builder: (_, __) {
                  final baseX = 40.0 + k * 11, baseY = -26.0 - k * 13;
                  double op = .75, dy = 0;
                  if (_on) {
                    final p = ((_zs.value - k * 600 / 2400) % 1 + 1) % 1;
                    op = p < .5 ? .85 * (p / .5) : .85 * (1 - (p - .5) / .5);
                    dy = -10 * p;
                  }
                  final size = chars[k].$2;
                  return Opacity(
                    opacity: op.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(baseX + size * .3, baseY + dy + size * .6),
                      child: Text(chars[k].$1, style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: widget.accent, height: 1)),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.accent;
    final live = _st == 0 || _st == 1 || _st == 4;
    Widget glow = Container(
      width: 152,
      height: 152,
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [a.withOpacity(live ? .35 : .11), a.withOpacity(0)])),
    );
    if (widget.react == 1 && _on) {
      glow = AnimatedBuilder(animation: _react, builder: (_, child) => Opacity(opacity: _lerp(.15, 1, _react.value), child: child), child: glow);
    }
    return SizedBox(
      height: 172,
      width: double.infinity,
      child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
        glow,
        ..._ringWidgets(),
        _catBox(),
        if (_st == 2 || _st == 3) ..._zWidgets(),
      ]),
    );
  }
}

/// Карточка: градиентный фон по состоянию, кот, заголовок, подпись и до трёх «таблеток» статистики.
class HeroCard extends StatelessWidget {
  const HeroCard({super.key, required this.spec, this.react = 0});
  final HeroSpec spec;
  final int react;

  @override
  Widget build(BuildContext context) {
    final t = th(context);
    final cs = spec.cs;
    final sc = cs == 0 ? t.green : (cs == 1 ? t.cyan : (cs == 4 ? t.accent : t.mute));
    final quiet = cs == 2 || cs == 3;
    final base = catAt(t.cat).bg;
    final badgeBg = cs == 0 || cs == 4
        ? base
        : (cs == 1 ? Color.lerp(base, t.cyan, .45)! : (cs == 3 ? Color.lerp(base, t.mute, .6)! : Color.lerp(base, t.mute, .75)!));
    final cutout = quiet ? t.card : t.mix(sc, .11);

    return Semantics(
      label: spec.title,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        decoration: BoxDecoration(
          color: quiet ? t.card : null,
          gradient: quiet ? null : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [t.mix(sc, .22), t.card]),
          borderRadius: BorderRadius.circular(32 * kCorner),
          border: Border.all(color: quiet ? t.line : Color.lerp(t.line, sc, .4)!),
        ),
        child: Column(children: [
          CatHero(accent: sc, state: cs, badgeBg: badgeBg, catIndex: t.cat, cutout: cutout, react: react),
          Text(spec.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.8, height: 1.1)),
          const SizedBox(height: 6),
          Text(spec.sub, textAlign: TextAlign.center, style: TextStyle(color: t.mute, fontSize: 14)),
          if (spec.stats.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 18),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: t.bg.withOpacity(.46), borderRadius: BorderRadius.circular(18 * kCorner), border: Border.all(color: t.line)),
              child: Row(children: [
                for (final s in spec.stats)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                      child: Column(children: [
                        Text(s.$1, style: TextStyle(color: t.mute, fontSize: 11.5)),
                        const SizedBox(height: 2),
                        Text(s.$2, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      ]),
                    ),
                  ),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// Держит карточку и плавно (260 мс) подменяет старую новой при смене состояния или оформления.
/// [status] нужен, чтобы коту показать разовую реакцию на смену состояния VPN; на экране входа его не передают.
class HeroHolder extends StatefulWidget {
  const HeroHolder({super.key, required this.spec, this.status});
  final HeroSpec spec;
  final VpnStatus? status;

  @override
  State<HeroHolder> createState() => _HeroHolderState();
}

class _HeroHolderState extends State<HeroHolder> {
  int _react = 0;

  @override
  void didUpdateWidget(HeroHolder old) {
    super.didUpdateWidget(old);
    final prev = old.status, s = widget.status;
    // как в app.js: реакция только при смене состояния, при обычной перерисовке сбрасывается
    if (prev != null && s != null && prev != s) {
      _react = s == VpnStatus.connected ? 1 : (s == VpnStatus.error ? 3 : (s == VpnStatus.connecting ? 4 : (prev == VpnStatus.connected ? 2 : 0)));
    } else {
      _react = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = th(context);
    final themeKey = '${t.skin.id},${t.light},${t.accent.value},${t.cat},${t.anim}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 16),
      child: AnimatedSwitcher(
        duration: Duration(milliseconds: t.anim ? 260 : 0),
        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topCenter, children: [...prev, if (cur != null) cur]),
        child: HeroCard(key: ValueKey('${widget.spec.key}|$themeKey'), spec: widget.spec, react: _react),
      ),
    );
  }
}

/// Плашка текущего оформления; пустое место, если плашки нет или она выключена.
class SeasonBanner extends StatelessWidget {
  const SeasonBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final t = th(context);
    final b = t.banner;
    if (b == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(0, 4, 0, 14),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [b.c1, b.c2]),
        borderRadius: BorderRadius.circular(22 * kCorner),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(.3), blurRadius: 40, spreadRadius: -22, offset: const Offset(0, 18))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(b.title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: b.on)),
        const SizedBox(height: 2),
        Text(b.sub, style: TextStyle(fontSize: 13, color: b.onSub)),
      ]),
    );
  }
}
