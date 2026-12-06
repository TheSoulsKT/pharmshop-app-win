// Оформление: 14 тем, тёмный/светлый режим, акцентный цвет (порт renderer/theme.js).
// Настройки хранятся в settings.json под ключами ui*.
import 'package:flutter/material.dart';
import 'package:pharmshop_vpn/services/store.dart';

class Pal {
  const Pal(this.bg, this.card, this.line, this.accent);
  final Color bg, card, line, accent;
}

Color _c(String h) => Color(int.parse('FF${h.substring(1)}', radix: 16));
Pal _p(String bg, String card, String line, String accent) => Pal(_c(bg), _c(card), _c(line), _c(accent));

class Skin {
  const Skin(this.id, this.emoji, this.title, this.fx, this.dark, this.light);
  final int id;

  /// [emoji], [title] — как в списке тем; [fx] — вид анимированного фона (см. fx_background.dart), 'none' — без него.
  final String emoji, title, fx;
  final Pal dark, light;
}

final List<Skin> kSkins = [
  Skin(0, '💊', 'Стандарт', 'none', _p('#121214', '#1D1C21', '#2B2A31', '#3B8EF3'), _p('#F4F4F7', '#FFFFFF', '#E1E1E8', '#3B8EF3')),
  Skin(1, '🍂', 'Осень', 'leaves', _p('#17120E', '#231A13', '#3A2B1F', '#FF9A3D'), _p('#FBF3EA', '#FFFFFF', '#EBD9C6', '#F28A2E')),
  Skin(2, '🎄', 'Новый год', 'snow', _p('#0E1613', '#16231D', '#27392F', '#FF5A5F'), _p('#F1F8F3', '#FFFFFF', '#D3E5D9', '#EF4B52')),
  Skin(3, '☀️', 'Лето', 'sun', _p('#0C1A1E', '#132A30', '#1F4048', '#FFC233'), _p('#FFF8E6', '#FFFFFF', '#F5E3B3', '#FFB300')),
  Skin(4, '🌸', 'Весна', 'petals', _p('#1A1218', '#271A24', '#3E2A39', '#F472B6'), _p('#FFF4F8', '#FFFFFF', '#F4D3E2', '#F06AA8')),
  Skin(5, '🚀', 'Космос', 'stars', _p('#06071A', '#0F1130', '#222550', '#8B7CFF'), _p('#EEF0FF', '#FFFFFF', '#D6D9F5', '#7C6CF5')),
  Skin(6, '🎤', 'Rap', 'rap', _p('#0A0A0A', '#161616', '#2C2C2C', '#D4FF00'), _p('#F0F0F0', '#FFFFFF', '#DADADA', '#FF2E93')),
  Skin(7, '⚔️', 'Dota 2', 'runes', _p('#0D0A0A', '#1A1212', '#32201E', '#E8553A'), _p('#F7F1EE', '#FFFFFF', '#E6D5CF', '#D8432A')),
  Skin(8, '🔫', 'CS:GO', 'tracers', _p('#0E1115', '#181D24', '#2A323D', '#F2A33A'), _p('#F2F4F7', '#FFFFFF', '#DDE2E9', '#E08A12')),
  Skin(9, '🌴', 'GTA 6', 'neon', _p('#14081F', '#20102F', '#3A1F52', '#FF4FA3'), _p('#FFF2F0', '#FFFFFF', '#F5D2DE', '#F0388E')),
  Skin(10, '🔥', 'Ад (Hell)', 'embers', _p('#120504', '#200B08', '#3D1710', '#FF4A1C'), _p('#FFF1EA', '#FFFFFF', '#F2CDBF', '#E5380B')),
  Skin(11, '🟩', 'Матрица', 'matrix', _p('#020B05', '#08170C', '#12301B', '#00FF66'), _p('#EDF7F0', '#FFFFFF', '#C9E4D1', '#0FA84A')),
  Skin(12, '🌆', 'Киберпанк', 'glitch', _p('#0B0A14', '#15132B', '#2B2850', '#FCEE0A'), _p('#F7F6E8', '#FFFFFF', '#E6E3B8', '#D9A800')),
  Skin(13, '🌊', 'Океан', 'bubbles', _p('#04141F', '#0A2333', '#123A52', '#2BD4E0'), _p('#EAF6FA', '#FFFFFF', '#C5E2EC', '#0E9CB8')),
];

class AccentOpt {
  const AccentOpt(this.id, this.title, this.dark, this.light);
  final int id;
  final String title;
  final Color dark, light;
}

final List<AccentOpt> kAccents = [
  AccentOpt(1, 'Синий', _c('#3B8EF3'), _c('#2F7DE0')),
  AccentOpt(2, 'Бирюзовый', _c('#22C1DC'), _c('#0C93AB')),
  AccentOpt(3, 'Зелёный', _c('#34C759'), _c('#1E9E45')),
  AccentOpt(4, 'Жёлтый', _c('#FFC233'), _c('#E0A000')),
  AccentOpt(5, 'Оранжевый', _c('#FF9A3D'), _c('#E0700C')),
  AccentOpt(6, 'Красный', _c('#FF5A5F'), _c('#E0352C')),
  AccentOpt(7, 'Розовый', _c('#F472B6'), _c('#E0489A')),
  AccentOpt(8, 'Фиолетовый', _c('#8B7CFF'), _c('#7C6CF5')),
];

/// Сезонная плашка на главном экране (Theme.banner() в Android).
class SeasonBannerData {
  const SeasonBannerData(this.title, this.sub, this.c1, this.c2, this.on, this.onSub);
  final String title, sub;
  final Color c1, c2, on, onSub;
}

SeasonBannerData _b(String title, String sub, String c1, String c2, String on, String onSub) => SeasonBannerData(title, sub, _c(c1), _c(c2), _c(on), _c(onSub));

bool _newYearWindow() {
  final d = DateTime.now();
  return d.month == 12 || (d.month == 1 && d.day <= 20) || (d.month == 11 && d.day >= 15);
}

final SeasonBannerData _newYear = _b('🎄 С наступающим Новым годом!', 'Пусть в новом году интернет будет быстрым и свободным ⭐', '#C62F3E', '#1F7A4D', '#FFFFFF', '#E8F5EC');

final Map<int, SeasonBannerData> _banners = {
  1: _b('🍂 Золотая осень', 'Тёплые вечера и стабильное соединение', '#B5541C', '#7A2E12', '#FFFFFF', '#FFE8D2'),
  2: _newYear,
  3: _b('☀️ Лето в PharmShop', 'Скорость — как солнечные лучи', '#FF9A1F', '#E5533D', '#FFFFFF', '#FFF1D6'),
  4: _b('🌸 Весна пришла', 'Пусть всё расцветает — и соединение тоже', '#E0579B', '#8E4FD6', '#FFFFFF', '#FDE7F2'),
  5: _b('🚀 Полёт нормальный', 'Пинг ближе, чем кажется', '#3A2C9E', '#12154A', '#FFFFFF', '#D9DBFF'),
  6: _b('🎤 VPN on the beat', 'Быстрое соединение — без лишних слов', '#D4FF00', '#7CFF3A', '#000000', '#1E2A00'),
  7: _b('⚔️ Да начнётся бой', 'Низкий пинг — для тех, кто в игре', '#A3231A', '#2A0B0A', '#FFFFFF', '#FFD9D2'),
  8: _b('🔫 Раунд за нами', 'Пинг как у лучших: чем ниже, тем лучше', '#B86A00', '#1E2530', '#FFFFFF', '#FFE2B8'),
  9: _b('🌴 Закат, неон и VPN', 'Вайб большого города — без пробок', '#FF4FA3', '#6B3DFF', '#FFFFFF', '#FFE3F1'),
  10: _b('🔥 Добро пожаловать в Ад', 'Здесь жарко, а соединение стабильное', '#D62E0F', '#4A0C06', '#FFFFFF', '#FFD9CC'),
  11: _b('🟩 Проснись…', 'Трафик ближе, чем кажется', '#00843A', '#021A0B', '#FFFFFF', '#B8FFD0'),
  12: _b('🌆 Ночной город', 'Неон, хром и защищённый трафик', '#FCEE0A', '#FF2E93', '#000000', '#2A2400'),
  13: _b('🌊 Спокойно, как на дне', 'Соединение держится само', '#0E7FA6', '#06223F', '#FFFFFF', '#CFF3FA'),
};

/// Коэффициент скругления углов (0.5 острые, 1 обычные, 1.5 круглые): все радиусы в интерфейсе умножаются на него.
double kCorner = 1.0;

/// Настройки оформления + готовые цвета для текущей темы.
class AppTheme extends ChangeNotifier {
  AppTheme(this._store, this._platformDark) {
    themeMode = _store.get('uiTheme') == null ? 1 : _store.integer('uiTheme');
    skinId = _store.integer('uiSkin');
    accentId = _store.integer('uiAccent');
    textScale = _store.get('uiTextSize') == null ? 1.0 : (_store.get('uiTextSize') as num).toDouble();
    anim = _store.get('uiAnim') != false;
    fx = _store.get('uiFx') != false;
    fxDensity = _store.get('uiFxDensity') == null ? 1 : _store.integer('uiFxDensity');
    cat = _store.integer('uiCat');
    hideBanner = _store.flag('uiHideBanner');
    corner = _store.get('uiCorner') == null ? 1 : _store.integer('uiCorner');
    kCorner = _cornerK;
  }

  final Store _store;
  bool Function() _platformDark;
  set platformDark(bool Function() f) => _platformDark = f;

  /// 0 — как в системе, 1 — тёмная, 2 — светлая.
  late int themeMode;
  late int skinId;

  /// 0 — цвет темы, иначе id из [kAccents].
  late int accentId;
  late double textScale;
  late bool anim;

  /// Анимированный фон (снег, листья и т. д.), его плотность: 0 — редкий, 1 — обычный, 2 — густой.
  late bool fx;
  late int fxDensity;

  /// Номер кота-аватарки из [kCats].
  late int cat;
  late bool hideBanner;

  /// Скругление углов: 0 — острые, 1 — обычные, 2 — круглые.
  late int corner;
  double get _cornerK => const {0: 0.5, 1: 1.0, 2: 1.5}[corner] ?? 1.0;

  Skin get skin => kSkins.firstWhere((s) => s.id == skinId, orElse: () => kSkins.first);
  bool get light => themeMode == 2 || (themeMode == 0 && !_platformDark());
  Pal get pal => light ? skin.light : skin.dark;
  Color get bg => pal.bg;
  Color get card => pal.card;
  Color get line => pal.line;
  Color get accent {
    if (accentId > 0) {
      final a = kAccents.where((x) => x.id == accentId);
      if (a.isNotEmpty) return light ? a.first.light : a.first.dark;
    }
    return pal.accent;
  }

  Color get text => light ? const Color(0xFF16161A) : const Color(0xFFF2F2F5);
  Color get mute => light ? const Color(0xFF6B6B76) : const Color(0xFF9A9AA6);
  Color get green => light ? const Color(0xFF1E9E45) : const Color(0xFF34C759);
  Color get red => light ? const Color(0xFFE0352C) : const Color(0xFFFF5A5F);
  Color get amber => light ? const Color(0xFFE0A000) : const Color(0xFFFFC233);
  Color get cyan => light ? const Color(0xFF0C93AB) : const Color(0xFF22C1DC);
  Color get onAccent => ThemeData.estimateBrightnessForColor(accent) == Brightness.dark ? Colors.white : Colors.black;

  /// Цвет [c], подмешанный к фону карточки (mix в Ui.kt).
  Color mix(Color c, double amount) => Color.lerp(card, c, amount)!;

  /// Плашка текущего оформления; у «Стандарта» — новогодняя в сезон; null — без плашки.
  SeasonBannerData? get banner {
    if (hideBanner) return null;
    if (skin.id == 0) return _newYearWindow() ? _newYear : null;
    return _banners[skin.id];
  }

  /// Системная тема сменилась: перерисовать, если выбран режим «как в системе».
  void platformChanged() => notifyListeners();

  Future<void> _save(Map<String, dynamic> m) async {
    await _store.set(m);
    notifyListeners();
  }

  Future<void> setThemeMode(int v) async {
    themeMode = v;
    await _save({'uiTheme': v});
  }

  Future<void> setSkin(int v) async {
    skinId = v;
    await _save({'uiSkin': v});
  }

  Future<void> setAccent(int v) async {
    accentId = v;
    await _save({'uiAccent': v});
  }

  Future<void> setTextScale(double v) async {
    textScale = v;
    await _save({'uiTextSize': v});
  }

  Future<void> setAnim(bool v) async {
    anim = v;
    await _save({'uiAnim': v});
  }

  Future<void> setFx(bool v) async {
    fx = v;
    await _save({'uiFx': v});
  }

  Future<void> setFxDensity(int v) async {
    fxDensity = v;
    await _save({'uiFxDensity': v});
  }

  Future<void> setCat(int v) async {
    cat = v;
    await _save({'uiCat': v});
  }

  Future<void> setCorner(int v) async {
    corner = v;
    kCorner = _cornerK;
    await _save({'uiCorner': v});
  }

  Future<void> setHideBanner(bool v) async {
    hideBanner = v;
    await _save({'uiHideBanner': v});
  }

  ThemeData material() {
    final base = light ? ThemeData.light(useMaterial3: true) : ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      colorScheme: base.colorScheme.copyWith(primary: accent, onPrimary: onAccent, surface: card, error: red),
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text, fontFamily: 'Segoe UI'),
      dividerColor: line,
      splashFactory: InkRipple.splashFactory,
    );
  }
}
