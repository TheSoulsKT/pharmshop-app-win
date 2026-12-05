'use strict';
// Карточка-шапка с котом-аватаркой (vpnHero в VpnHero.kt) и сезонная плашка (Home.kt).
// cs — состояние кота: 0 включён, 1 подписка заморожена, 2 нет подписки, 3 выключен, 4 подключается.

(function () {
  const { h } = UI;

  /** Карточка: градиентный фон по состоянию, кот, заголовок, подпись и до трёх «таблеток» статистики. */
  function make(o) {
    const C = Theme.c, cs = o.cs;
    const sc = cs === 0 ? C.green : cs === 1 ? C.cyan : cs === 4 ? C.accent : C.mute;
    const quiet = cs === 2 || cs === 3;
    const cat = (window.CATS || [])[Theme.prefs().cat] || (window.CATS || [])[0] || { bg: C.accent };
    const base = cat.bg;
    const badgeBg = cs === 0 || cs === 4 ? base : cs === 1 ? Theme.mixHex(base, C.cyan, 0.45) : cs === 3 ? Theme.mixHex(base, C.mute, 0.6) : Theme.mixHex(base, C.mute, 0.75);
    const cutout = quiet ? C.card : Theme.mix(sc, 0.11);

    const root = h('div', { class: 'vhero' });
    root.style.background = quiet ? C.card : `linear-gradient(135deg, ${Theme.mix(sc, 0.22)}, ${C.card})`;
    root.style.borderColor = quiet ? C.line : Theme.mixHex(C.line, sc, 0.4);

    const catEl = UI.catHero(sc, cs, badgeBg, Theme.prefs().cat, cutout, o.react || 0);
    catEl.setAttribute('aria-label', o.title);
    root.append(catEl, h('div', { class: 'vhero-title', text: o.title }), h('div', { class: 'vhero-sub', text: o.sub }));
    if (o.stats && o.stats.length) {
      root.append(h('div', { class: 'vhero-stats' }, o.stats.map(([k, v]) =>
        h('div', { class: 'vstat' }, h('small', { text: k }), h('b', { text: v })))));
    }
    root.destroy = () => catEl.destroy && catEl.destroy();
    return root;
  }

  /** Контейнер, который при смене карточки плавно подменяет старую новой (260 мс). */
  function holder() {
    const box = h('div', { class: 'vhero-box' });
    let cur = null, key = '';
    box.show = (k, build) => {
      if (k === key) return;
      key = k;
      const el = build(), old = cur;
      cur = el;
      box.appendChild(el);
      if (old) {
        if (Theme.animOn() && el.animate) {
          el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 260 });
          old.style.position = 'absolute'; old.style.inset = '0 0 auto 0';
          old.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 260 }).onfinish = () => { old.destroy && old.destroy(); old.remove(); };
        } else { old.destroy && old.destroy(); old.remove(); }
      }
    };
    return box;
  }

  /** Плашка текущего оформления или null. */
  function banner() {
    const b = Theme.banner();
    if (!b) return null;
    const el = h('div', { class: 'season-banner' }, h('b', { text: b.title }), h('span', { text: b.sub }));
    el.style.background = `linear-gradient(135deg, ${b.c1}, ${b.c2})`;
    el.firstChild.style.color = b.on; el.lastChild.style.color = b.onSub;
    return el;
  }

  window.Hero = { make, holder, banner };
})();
