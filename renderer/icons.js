'use strict';
// Иконки раздела VPN (VIc в VpnHero.kt): линейные, сетка 24×24, штрих 1,9, скруглённые концы.
// Каждая иконка — тот же набор линий и дуг, что рисуется на Canvas в Android.

(function () {
  const L = (x1, y1, x2, y2) => `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}"/>`;
  const C = (cx, cy, r) => `<circle cx="${cx}" cy="${cy}" r="${r}"/>`;
  const R = (x, y, w, h, r) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}"/>`;
  const Pth = d => `<path d="${d}"/>`;

  const rays = (r1, r2) => {
    let s = '';
    for (let i = 0; i < 8; i++) {
      const a = Math.PI / 4 * i;
      s += L((12 + r1 * Math.cos(a)).toFixed(2), (12 + r1 * Math.sin(a)).toFixed(2), (12 + r2 * Math.cos(a)).toFixed(2), (12 + r2 * Math.sin(a)).toFixed(2));
    }
    return s;
  };

  const star = (() => {
    let d = '';
    for (let i = 0; i < 10; i++) {
      const r = i % 2 === 0 ? 9.5 : 4.2, a = Math.PI / 5 * i - Math.PI / 2;
      d += (i ? 'L' : 'M') + (12 + r * Math.cos(a)).toFixed(2) + ' ' + (12.6 + r * Math.sin(a)).toFixed(2);
    }
    return Pth(d + 'Z');
  })();

  const BODY = {
    PAW: `<ellipse cx="12" cy="16.4" rx="5" ry="4.2"/>${C(4.9, 10.4, 2)}${C(9.1, 6.1, 2.1)}${C(14.9, 6.1, 2.1)}${C(19.1, 10.4, 2)}`,
    CHECK: Pth('M5 12.5L9.5 17L19 7.5'),
    SNOW: L(12, 2.5, 12, 21.5) + L(3.8, 7.2, 20.2, 16.8) + L(20.2, 7.2, 3.8, 16.8) +
      L(9.5, 4.5, 12, 6.5) + L(12, 6.5, 14.5, 4.5) + L(9.5, 19.5, 12, 17.5) + L(12, 17.5, 14.5, 19.5),
    SUN: C(12, 12, 4) + rays(6.8, 9.5),
    RENEW: Pth('M20 12A8 8 0 1 1 17.35 6.06') + L(20, 4, 20, 9) + L(20, 9, 15, 9),
    USERS: C(9, 8, 3.5) + Pth('M2.5 20A6.5 6.5 0 0 1 15.5 20') + L(19, 8, 19, 14) + L(16, 11, 22, 11),
    CHART: R(4.5, 11, 4, 9, 1.2) + R(10, 4.5, 4, 15.5, 1.2) + R(15.5, 14, 4, 6, 1.2),
    PHONE: R(7, 2.5, 10, 19, 3) + L(11, 18, 13, 18),
    LINK: `<g transform="rotate(-45 12 12)">${R(2.2, 8.6, 10.6, 6.8, 3.4)}${R(11.2, 8.6, 10.6, 6.8, 3.4)}</g>`,
    WALLET: R(3, 6, 18, 14, 3.5) + L(3, 10.5, 21, 10.5) + L(16, 15.5, 18, 15.5),
    BAG: Pth('M5 8L19 8L18 20.5L6 20.5Z') + L(9, 8, 9, 6.5) + L(15, 8, 15, 6.5) + Pth('M9 6.5A3 3 0 0 1 15 6.5'),
    LOGOUT: Pth('M9.5 4L6.5 4Q4.5 4 4.5 6L4.5 18Q4.5 20 6.5 20L9.5 20') + L(15.5, 8, 19.5, 12) + L(19.5, 12, 15.5, 16) + L(19.5, 12, 9.5, 12),
    COPY: R(9, 9, 11, 11, 3) + Pth('M5 15L5 6Q5 4 7 4L16 4'),
    SHIELD: Pth('M12 3L5 6V12C5 16.5 8 19.5 12 21C16 19.5 19 16.5 19 12V6Z') + Pth('M9 12L11.2 14.2L15 10'),
    GLOBE: C(12, 12, 9) + L(3, 12, 21, 12) + Pth('M12 3C8.5 7.5 8.5 16.5 12 21') + Pth('M12 3C15.5 7.5 15.5 16.5 12 21'),
    SLIDERS: L(4, 7, 20, 7) + C(9, 7, 2.3) + L(4, 17, 20, 17) + C(15, 17, 2.3),
    CROWN: Pth('M4 8.5L8 12.2L12 5L16 12.2L20 8.5L18.4 18.5H5.6Z') + L(6, 21, 18, 21),
    PLUS: L(12, 5, 12, 19) + L(5, 12, 19, 12),
    BOLT: Pth('M13 2.5L4.5 13.5L11 13.5L10 21.5L18.5 10.5L12 10.5Z'),
    SPEED: Pth('M3 14A9 9 0 0 1 21 14') + L(12, 14, 16.5, 9.5) + C(12, 14, 1.2),
    CLOCK: C(12, 12, 9) + L(12, 7, 12, 12.5) + L(12, 12.5, 15.5, 14.5),
    STAR: star,
    GEAR: C(12, 12, 3) + C(12, 12, 6.6) + rays(6.6, 9.6),
    POWER: Pth('M12 3v9M6.4 6.6a8 8 0 1 0 11.2 0'),
    BACK: Pth('M15 5L8 12L15 19'),
    PALETTE: Pth('M12 3.5A8.5 8.5 0 1 0 12 20.5C13.4 20.5 14 19.6 13.5 18.4C13 17.2 13.8 16 15.2 16L17 16A3.5 3.5 0 0 0 20.5 12.5C20.5 7.5 16.7 3.5 12 3.5Z') +
      C(7.8, 11.2, 1) + C(10.2, 7.6, 1) + C(14.4, 7.6, 1) + C(16.6, 11, 1)
  };

  // у этих иконок первый контур замкнутый: заливаем его полупрозрачным цветом, получается двухтонная иконка
  const DUO = new Set(['SHIELD', 'GLOBE', 'BOLT', 'WALLET', 'BAG', 'STAR', 'PHONE', 'USERS', 'CLOCK', 'CROWN', 'SLIDERS']);

  const tpl = document.createElement('template');

  /** SVG-иконка размером size px; цвет берётся из currentColor (или color). */
  function icon(kind, size, color) {
    tpl.innerHTML = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="${size}" height="${size}" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><g transform="translate(12 12) scale(.9) translate(-12 -12)">${BODY[kind]}</g></svg>`;
    const el = tpl.content.firstChild;
    if (color) el.style.color = color;
    el.classList.add('ic');
    if (DUO.has(kind)) el.classList.add('duo');
    return el;
  }

  /** Кот-аватарка: SVG выбранного значка. */
  function cat(index, size) {
    const c = (window.CATS || [])[index] || (window.CATS || [])[0] || { vb: '0 0 108 108', body: '' };
    tpl.innerHTML = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${c.vb}" width="${size}" height="${size}" aria-hidden="true">${c.body}</svg>`;
    return tpl.content.firstChild;
  }

  window.Ic = { icon, cat, names: Object.keys(BODY) };
})();