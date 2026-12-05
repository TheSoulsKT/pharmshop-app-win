'use strict';
// Оформление из Android-приложения (Theme.kt): 14 тем, тёмный/светлый режим, свой акцентный цвет,
// размер текста и скругление. Палитра превращается в CSS-переменные, остальное делает style.css.

(function () {
  const P = (bg, card, line, accent) => ({ bg, card, line, accent });

  // id, эмодзи, название, эффект фона, тёмная палитра, светлая палитра
  const SKINS = [
    [0, '💊', 'Стандарт', 'none', P('#121214', '#1D1C21', '#2B2A31', '#3B8EF3'), P('#F4F4F7', '#FFFFFF', '#E1E1E8', '#3B8EF3')],
    [1, '🍂', 'Осень', 'leaves', P('#17120E', '#231A13', '#3A2B1F', '#FF9A3D'), P('#FBF3EA', '#FFFFFF', '#EBD9C6', '#F28A2E')],
    [2, '🎄', 'Новый год', 'snow', P('#0E1613', '#16231D', '#27392F', '#FF5A5F'), P('#F1F8F3', '#FFFFFF', '#D3E5D9', '#EF4B52')],
    [3, '☀️', 'Лето', 'sun', P('#0C1A1E', '#132A30', '#1F4048', '#FFC233'), P('#FFF8E6', '#FFFFFF', '#F5E3B3', '#FFB300')],
    [4, '🌸', 'Весна', 'petals', P('#1A1218', '#271A24', '#3E2A39', '#F472B6'), P('#FFF4F8', '#FFFFFF', '#F4D3E2', '#F06AA8')],
    [5, '🚀', 'Космос', 'stars', P('#06071A', '#0F1130', '#222550', '#8B7CFF'), P('#EEF0FF', '#FFFFFF', '#D6D9F5', '#7C6CF5')],
    [6, '🎤', 'Rap', 'rap', P('#0A0A0A', '#161616', '#2C2C2C', '#D4FF00'), P('#F0F0F0', '#FFFFFF', '#DADADA', '#FF2E93')],
    [7, '⚔️', 'Dota 2', 'runes', P('#0D0A0A', '#1A1212', '#32201E', '#E8553A'), P('#F7F1EE', '#FFFFFF', '#E6D5CF', '#D8432A')],
    [8, '🔫', 'CS:GO', 'tracers', P('#0E1115', '#181D24', '#2A323D', '#F2A33A'), P('#F2F4F7', '#FFFFFF', '#DDE2E9', '#E08A12')],
    [9, '🌴', 'GTA 6', 'neon', P('#14081F', '#20102F', '#3A1F52', '#FF4FA3'), P('#FFF2F0', '#FFFFFF', '#F5D2DE', '#F0388E')],
    [10, '🔥', 'Ад (Hell)', 'embers', P('#120504', '#200B08', '#3D1710', '#FF4A1C'), P('#FFF1EA', '#FFFFFF', '#F2CDBF', '#E5380B')],
    [11, '🟩', 'Матрица', 'matrix', P('#020B05', '#08170C', '#12301B', '#00FF66'), P('#EDF7F0', '#FFFFFF', '#C9E4D1', '#0FA84A')],
    [12, '🌆', 'Киберпанк', 'glitch', P('#0B0A14', '#15132B', '#2B2850', '#FCEE0A'), P('#F7F6E8', '#FFFFFF', '#E6E3B8', '#D9A800')],
    [13, '🌊', 'Океан', 'bubbles', P('#04141F', '#0A2333', '#123A52', '#2BD4E0'), P('#EAF6FA', '#FFFFFF', '#C5E2EC', '#0E9CB8')]
  ].map(a => ({ id: a[0], emoji: a[1], title: a[2], fx: a[3], dark: a[4], light: a[5] }));

  const ACCENTS = [
    { id: 1, title: 'Синий', dark: '#3B8EF3', light: '#2F7DE0' },
    { id: 2, title: 'Бирюзовый', dark: '#22C1DC', light: '#0C93AB' },
    { id: 3, title: 'Зелёный', dark: '#34C759', light: '#1E9E45' },
    { id: 4, title: 'Жёлтый', dark: '#FFC233', light: '#E0A000' },
    { id: 5, title: 'Оранжевый', dark: '#FF9A3D', light: '#E0700C' },
    { id: 6, title: 'Красный', dark: '#FF5A5F', light: '#E0352C' },
    { id: 7, title: 'Розовый', dark: '#F472B6', light: '#E0489A' },
    { id: 8, title: 'Фиолетовый', dark: '#8B7CFF', light: '#7C6CF5' }
  ];

  const DEFAULTS = {
    theme: 1,        // 1 — тёмная, 2 — светлая, 0 — как в системе
    skin: 0, accent: 0, textSize: 1, corner: 1,
    anim: true, fx: true, fxDensity: 1,
    cat: 0, maskLink: false, hideBanner: false
  };


  // ---- сезонная плашка на главном экране (Theme.banner() в Android) ----
  const B = (title, sub, c1, c2, on, onSub) => ({ title, sub, c1, c2, on, onSub });
  const newYearWindow = () => {
    const d = new Date(), m = d.getMonth(), day = d.getDate();
    return m === 11 || (m === 0 && day <= 20) || (m === 10 && day >= 15);
  };
  const NEW_YEAR = B('🎄 С наступающим Новым годом!', 'Пусть в новом году интернет будет быстрым и свободным ⭐', '#C62F3E', '#1F7A4D', '#FFFFFF', '#E8F5EC');
  const BANNERS = {
    1: B('🍂 Золотая осень', 'Тёплые вечера и стабильное соединение', '#B5541C', '#7A2E12', '#FFFFFF', '#FFE8D2'),
    2: NEW_YEAR,
    3: B('☀️ Лето в PharmShop', 'Скорость — как солнечные лучи', '#FF9A1F', '#E5533D', '#FFFFFF', '#FFF1D6'),
    4: B('🌸 Весна пришла', 'Пусть всё расцветает — и соединение тоже', '#E0579B', '#8E4FD6', '#FFFFFF', '#FDE7F2'),
    5: B('🚀 Полёт нормальный', 'Пинг ближе, чем кажется', '#3A2C9E', '#12154A', '#FFFFFF', '#D9DBFF'),
    6: B('🎤 VPN on the beat', 'Быстрое соединение — без лишних слов', '#D4FF00', '#7CFF3A', '#000000', '#1E2A00'),
    7: B('⚔️ Да начнётся бой', 'Низкий пинг — для тех, кто в игре', '#A3231A', '#2A0B0A', '#FFFFFF', '#FFD9D2'),
    8: B('🔫 Раунд за нами', 'Пинг как у лучших: чем ниже, тем лучше', '#B86A00', '#1E2530', '#FFFFFF', '#FFE2B8'),
    9: B('🌴 Закат, неон и VPN', 'Вайб большого города — без пробок', '#FF4FA3', '#6B3DFF', '#FFFFFF', '#FFE3F1'),
    10: B('🔥 Добро пожаловать в Ад', 'Здесь жарко, а соединение стабильное', '#D62E0F', '#4A0C06', '#FFFFFF', '#FFD9CC'),
    11: B('🟩 Проснись…', 'Трафик ближе, чем кажется', '#00843A', '#021A0B', '#FFFFFF', '#B8FFD0'),
    12: B('🌆 Ночной город', 'Неон, хром и защищённый трафик', '#FCEE0A', '#FF2E93', '#000000', '#2A2400'),
    13: B('🌊 Спокойно, как на дне', 'Соединение держится само', '#0E7FA6', '#06223F', '#FFFFFF', '#CFF3FA')
  };

  const KEY = 'pv.ui';
  let prefs = Object.assign({}, DEFAULTS);
  try { Object.assign(prefs, JSON.parse(localStorage.getItem(KEY) || '{}')); } catch (e) { /* пустое хранилище */ }

  const T = {
    SKINS, ACCENTS, DEFAULTS,
    prefs: () => prefs,
    light: false,
    skin: SKINS[0],
    c: {},                      // текущая палитра (hex)
    reduced: !!(window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches),
    animOn() { return prefs.anim && !T.reduced; },
    fxOn() { return prefs.fx && !T.reduced; },

    set(patch) {
      Object.assign(prefs, patch);
      try { localStorage.setItem(KEY, JSON.stringify(prefs)); } catch (e) { /* не критично */ }
      T.apply();
    },

    apply() {
      T.light = prefs.theme === 2 || (prefs.theme === 0 && !!(window.matchMedia && matchMedia('(prefers-color-scheme: light)').matches));
      T.skin = SKINS.find(s => s.id === prefs.skin) || SKINS[0];
      const p = T.light ? T.skin.light : T.skin.dark;
      let accent = p.accent;
      const own = ACCENTS.find(a => a.id === prefs.accent);
      if (own) accent = T.light ? own.light : own.dark;
      const L = T.light;
      T.c = {
        bg: p.bg, card: p.card, line: p.line, accent,
        text: L ? '#17171A' : '#F2F2F4', mute: L ? '#6B6F76' : '#9A9DA3',
        green: L ? '#1E9E45' : '#34C759', amber: L ? '#B7791F' : '#E0A030', red: L ? '#E0352C' : '#FF5A52',
        gold: L ? '#C98200' : '#FFB020', orange: L ? '#E0560C' : '#FF7A3D', pink: L ? '#E0489A' : '#F472B6',
        violet: L ? '#7C4DEB' : '#8B5CF6', violetL: L ? '#6D3FE0' : '#B794F6', cyan: L ? '#0C93AB' : '#22C1DC'
      };
      const r = document.documentElement;
      for (const [k, v] of Object.entries(T.c)) r.style.setProperty('--' + k, v);
      r.style.setProperty('--accent2', T.violetMix(accent));
      r.style.setProperty('--accent-text', L ? T.mixHex(accent, '#000000', 0.38) : accent);
      r.style.setProperty('--ts', { 0: 0.9, 1: 1, 2: 1.15 }[prefs.textSize] || 1);
      r.style.setProperty('--k', { 0: 0.5, 1: 1, 2: 1.5 }[prefs.corner] || 1);
      r.style.setProperty('--ripple', L ? 'rgba(0,0,0,.13)' : 'rgba(255,255,255,.2)');
      r.style.colorScheme = L ? 'light' : 'dark';
      r.dataset.anim = T.animOn() ? '1' : '0';
      document.dispatchEvent(new CustomEvent('themechange'));
    },

    // ---- цвет ----
    rgb(h) { const n = parseInt(h.slice(1), 16); return [(n >> 16) & 255, (n >> 8) & 255, n & 255]; },
    hex(a) { return '#' + a.map(v => Math.round(Math.max(0, Math.min(255, v))).toString(16).padStart(2, '0')).join(''); },
    /** Как ColorUtils.blendARGB(a, b, ratio) в Android. */
    mixHex(a, b, ratio) {
      const x = T.rgb(a), y = T.rgb(b);
      return T.hex(x.map((v, i) => v * (1 - ratio) + y[i] * ratio));
    },
    /** Цвет, подмешанный к фону карточки (mix в Ui.kt). */
    mix(c, amount) { return T.mixHex(T.c.card, c, amount); },
    edge(c) { return T.mixHex(T.c.line, c, 0.55); },
    /** Плашка текущего оформления; у «Стандарта» — новогодняя в сезон; null — без плашки. */
    banner() {
      if (prefs.hideBanner) return null;
      if (T.skin.id === 0) return newYearWindow() ? NEW_YEAR : null;
      return BANNERS[T.skin.id] || null;
    },
    /** Второй цвет градиента главных кнопок: акцент, смешанный с фиолетовым. */
    violetMix(base) { return T.mixHex(base, '#8B7CFF', 0.4); }
  };

  window.Theme = T;
  T.apply();
  if (window.matchMedia) {
    try { matchMedia('(prefers-color-scheme: light)').addEventListener('change', () => { if (prefs.theme === 0) T.apply(); }); } catch (e) { /* старый движок */ }
  }
})();