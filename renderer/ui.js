'use strict';
// Компоненты оформления раздела VPN: те же элементы, что строятся в VpnHero.kt, Ui.kt, Sheets.kt и Settings.kt.
// Всё, что пришло с сервера, вставляется как текст (textContent), а не как разметка.

(function () {
  const $ = id => document.getElementById(id);

  /** Мини-конструктор DOM: h('div', {class:'x', onclick:fn}, 'текст', child). */
  function h(tag, props, ...kids) {
    const el = document.createElement(tag);
    if (props) for (const [k, v] of Object.entries(props)) {
      if (v == null || v === false) continue;
      if (k === 'class') el.className = v;
      else if (k === 'text') el.textContent = v;
      else if (k === 'style') Object.assign(el.style, v);
      else if (k === 'vars') for (const [n, val] of Object.entries(v)) el.style.setProperty(n, val);
      else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
      else if (k === 'dataset') Object.assign(el.dataset, v);
      else el.setAttribute(k, v === true ? '' : v);
    }
    const add = x => {
      if (x == null || x === false) return;
      if (Array.isArray(x)) x.forEach(add);
      else el.appendChild(x instanceof Node ? x : document.createTextNode(String(x)));
    };
    kids.forEach(add);
    return el;
  }

  const anim = () => Theme.animOn();

  // ---------- русские числа ----------
  const plural = (n, a, b, c) => { const m100 = n % 100, m10 = n % 10; return m100 >= 11 && m100 <= 14 ? c : m10 === 1 ? a : m10 >= 2 && m10 <= 4 ? b : c; };
  const daysWord = n => plural(n, 'день', 'дня', 'дней');
  const days = n => `${n} ${daysWord(n)}`;
  const devices = n => `${n} ${plural(n, 'устройство', 'устройства', 'устройств')}`;
  const date = s => { const d = String(s || '').slice(0, 10).split('-'); return d.length === 3 ? `${d[2]}.${d[1]}.${d[0]}` : (s || ''); };
  const dateTime = s => { s = String(s || ''); if (s.length < 16) return s; const d = s.slice(0, 10).split('-'); return d.length === 3 ? `${d[2]}.${d[1]} ${s.slice(11, 16)}` : s; };
  const gb = b => { const v = b / 1073741824; return (v >= 10 ? v.toFixed(0) : v.toFixed(1)).replace(/\.0$/, '') + ' ГБ'; };
  /** Копейки → «118 ₽» (с округлением вверх, как на сайте). */
  const rub = minor => `${Math.floor((Number(minor) + 99) / 100)} ₽`;
  // тарифы приходят с VPN-сервера, поэтому переименование делаем здесь (как vpnPlanName в BuyVpn.kt)
  const planName = n => { const t = String(n || '').trim(); if (/пиздат/i.test(t)) return 'Лучший'; return t.slice(0, 1).toUpperCase() + t.slice(1); };

  // ---------- уведомление ----------
  let toastEl = null, toastT = 0;
  function toast(msg) {
    const root = $('toast-root');
    if (toastEl) toastEl.remove();
    clearTimeout(toastT);
    const el = h('div', { class: 'toast', role: 'status' }, h('span', { class: 'toast-dot' }), h('span', { text: msg }));
    root.appendChild(el);
    toastEl = el;
    toastT = setTimeout(() => {
      el.classList.add('out');
      setTimeout(() => { if (toastEl === el) toastEl = null; el.remove(); }, 230);
    }, msg.length > 60 ? 3600 : 2300);
  }

  // ---------- шторка ----------
  let sheetCount = 0;
  /** Шторка снизу: ручка, заголовок, содержимое. build(box, close) наполняет её. */
  function sheet(title, build, opts = {}) {
    const root = $('sheet-root');
    const prevFocus = document.activeElement;
    const box = h('div', { class: 'sheet-body' });
    const scroller = h('div', { class: 'sheet-scroll' }, box);
    const panel = h('div', { class: 'sheet', role: 'dialog', 'aria-modal': 'true', 'aria-label': title, tabindex: '-1' },
      h('div', { class: 'sheet-handle' }),
      h('div', { class: 'sheet-title', text: title }),
      scroller);
    const scrim = h('div', { class: 'scrim' }, panel);
    let closed = false;
    const close = () => {
      if (closed) return;
      closed = true; sheetCount--;
      document.removeEventListener('keydown', onKey, true);
      scrim.classList.add('out');
      setTimeout(() => scrim.remove(), anim() ? 200 : 0);
      if (opts.onClose) opts.onClose();
      if (prevFocus && prevFocus.focus) try { prevFocus.focus(); } catch (e) { /* элемента уже нет */ }
    };
    const onKey = e => {
      if (e.key === 'Escape') { e.stopPropagation(); close(); }
      else if (e.key === 'Tab') {   // фокус остаётся внутри шторки
        const f = panel.querySelectorAll('button, input, select, [tabindex="0"]');
        if (!f.length) return;
        const first = f[0], lastEl = f[f.length - 1];
        if (e.shiftKey && document.activeElement === first) { e.preventDefault(); lastEl.focus(); }
        else if (!e.shiftKey && document.activeElement === lastEl) { e.preventDefault(); first.focus(); }
      }
    };
    scrim.addEventListener('mousedown', e => { if (e.target === scrim) close(); });
    document.addEventListener('keydown', onKey, true);
    sheetCount++;
    build(box, close);
    root.appendChild(scrim);
    (panel.querySelector('input') || panel).focus({ preventScroll: true });
    return { close, box, panel };
  }
  const sheetOpen = () => sheetCount > 0;

  function confirmSheet(title, message, positive, onPositive, o = {}) {
    sheet(title, (box, close) => {
      if (message) box.appendChild(h('p', { class: 'sheet-msg', text: message }));
      box.appendChild(btnGrid([
        gbtn(o.negative || 'Отмена', false, close),
        gbtn(positive, true, () => { close(); onPositive(); }, o.danger)
      ]));
    });
  }

  // ---------- кнопки ----------
  function gbtn(text, primary, onClick, danger) {
    return h('button', { type: 'button', class: 'gbtn rip press' + (primary ? ' primary' : '') + (danger && primary ? ' danger' : ''), onclick: onClick, text });
  }
  function btnGrid(btns) { return h('div', { class: 'btn-grid' }, btns); }
  function chip(text, primary, onClick) {
    return h('button', { type: 'button', class: 'chip rip press' + (primary ? ' primary' : ''), onclick: onClick, text });
  }
  /** Широкая кнопка (btn в Ui.kt). */
  function btn(text, primary, onClick) {
    return h('button', { type: 'button', class: 'btn rip press' + (primary ? ' primary' : ''), onclick: onClick, text });
  }
  /** Главная кнопка: градиент и бегущий блик. */
  function primary(label, iconKind, onClick) {
    const text = h('span', { class: 'pb-text', text: label });
    const el = h('button', { type: 'button', class: 'pbtn rip press', onclick: onClick }, iconKind ? Ic.icon(iconKind, 20) : null, text, h('i', { class: 'shine', 'aria-hidden': 'true' }));
    el.setLabel = t => { text.textContent = t; };
    return el;
  }

  // ---------- выключатель и переключатель ----------
  function switchRow(title, sub, checked, onChange, enabled = true) {
    let on = !!checked;
    const sw = h('button', { type: 'button', class: 'switch' + (on ? ' on' : ''), role: 'switch', 'aria-checked': String(on), 'aria-label': title, disabled: enabled ? null : true }, h('i', { class: 'thumb' }));
    const row = h('div', { class: 'switch-row' + (enabled ? '' : ' off') },
      h('div', { class: 'sr-text' }, h('div', { class: 'sr-title', text: title }), sub ? h('div', { class: 'sr-sub', text: sub }) : null), sw);
    const toggle = () => {
      if (!enabled) return;
      on = !on;
      sw.classList.toggle('on', on);
      sw.setAttribute('aria-checked', String(on));
      onChange(on);
    };
    sw.addEventListener('click', e => { e.stopPropagation(); toggle(); });
    if (enabled) row.addEventListener('click', toggle);
    return row;
  }

  function segmented(options, selected, onSelect) {
    return h('div', { class: 'seg', role: 'radiogroup' }, options.map((label, i) =>
      h('button', { type: 'button', class: 'seg-item rip' + (i === selected ? ' on' : ''), role: 'radio', 'aria-checked': String(i === selected), text: label, onclick: () => { if (i !== selected) onSelect(i); } })));
  }

  /** Табы раздела со скользящей капсулой (vpnSegment). */
  function tabs(names, icons, start, onPick) {
    let cur = start;
    const ind = h('div', { class: 'tabs-ind' });
    const cells = names.map((n, i) => h('button', { type: 'button', class: 'tabs-cell press', role: 'tab', 'aria-selected': String(i === start), onclick: () => select(i, true, true) }, Ic.icon(icons[i], 18), h('span', { text: n })));
    const root = h('div', { class: 'tabs', role: 'tablist' }, ind, h('div', { class: 'tabs-row' }, cells));
    function paint() {
      cells.forEach((c, k) => { c.classList.toggle('on', k === cur); c.setAttribute('aria-selected', String(k === cur)); });
      ind.style.width = `calc((100% - 8px) / ${names.length})`;
      const move = `translateX(${cur * 100}%)`;
      return move;
    }
    function select(i, animate, notify) {
      if (animate && cur === i) return;
      const from = ind.style.transform || `translateX(${cur * 100}%)`;
      cur = i;
      const to = paint();
      if (animate && anim() && ind.animate) ind.animate([{ transform: from }, { transform: to }], { duration: 340, easing: 'cubic-bezier(.34,1.2,.5,1)' });
      ind.style.transform = to;
      if (notify) onPick(i);
    }
    root.addEventListener('keydown', e => {
      if (e.key === 'ArrowRight' || e.key === 'ArrowLeft') {
        const n = (cur + (e.key === 'ArrowRight' ? 1 : -1) + names.length) % names.length;
        select(n, true, true); cells[n].focus();
      }
    });
    select(start, false, false);
    return { root, select: (i, a) => select(i, a, false) };
  }

  function label(iconKind, text) {
    return h('div', { class: 'vlabel' }, Ic.icon(iconKind, 16), h('span', { text }));
  }

  /** Плитка действия: круглая цветная иконка и подпись. */
  function tile(iconKind, text, color, onClick) {
    return h('button', { type: 'button', class: 'tile rip press', onclick: onClick, 'aria-label': text, vars: { '--c': color } },
      h('span', { class: 'tile-ic' }, Ic.icon(iconKind, 22)), h('span', { class: 'tile-t', text }));
  }
  function grid(tiles, cols = 3) {
    return h('div', { class: 'tile-grid', vars: { '--cols': cols } }, tiles);
  }

  function emptyCard(title, text, btnText, onClick) {
    return h('div', { class: 'card empty-card' },
      h('div', { class: 'ec-ic' }, Ic.icon('BAG', 30)),
      h('div', { class: 'ec-title', text: title }),
      h('div', { class: 'ec-text', text }),
      btnText ? primary(btnText, null, onClick) : null);
  }

  // ---------- флаги ----------
  const RI = c => c >= 0x1F1E6 && c <= 0x1F1FF;
  /** Флаг страны. В Windows нет эмодзи-флагов, поэтому берём SVG из папки flags; нет файла — значок с кодом страны. */
  function flag(emoji, size = 22) {
    const cps = Array.from(String(emoji));
    const wrap = h('span', { class: 'flag', style: { width: `${size * 1.5}px`, height: `${size}px` } });
    if (cps.length >= 2 && RI(cps[0].codePointAt(0)) && RI(cps[1].codePointAt(0))) {
      const code = String.fromCharCode(cps[0].codePointAt(0) - 0x1F1E6 + 65, cps[1].codePointAt(0) - 0x1F1E6 + 65);
      const fallback = () => { wrap.textContent = ''; wrap.classList.add('code'); wrap.textContent = code; };
      const img = h('img', { src: `flags/${code}.svg`, alt: code, draggable: 'false' });
      img.addEventListener('error', fallback);
      wrap.appendChild(img);
    } else {
      wrap.classList.add('globe');
      wrap.textContent = cps[0] || '🌐';
    }
    return wrap;
  }
  /** «🇩🇪 Германия» → ['🇩🇪', 'Германия']; без флага — глобус. */
  function splitName(name) {
    const t = String(name || '').trim();
    const cps = Array.from(t);
    if (cps.length >= 2 && RI(cps[0].codePointAt(0)) && RI(cps[1].codePointAt(0))) {
      const rest = cps.slice(2).join('').trim().replace(/^[-|·—\s]+/, '').trim();
      return [cps[0] + cps[1], rest || t];
    }
    return ['🌐', t];
  }


  // ---------- иконки серверов ----------
  // Страна определяется по эмодзи-флагу в названии, по коду («DE», «NL-2») или по названию страны и города.
  const COUNTRY_WORDS = [
    ['DE', /герман|german|франкфурт|frankfurt|берлин|berlin|мюнхен|munich|nuremberg|нюрнберг|дюссельдорф/i],
    ['NL', /нидерланд|netherland|голланд|holland|амстердам|amsterdam|роттердам/i],
    ['FI', /финлянд|finland|хельсинки|helsinki/i],
    ['SE', /швеци|sweden|стокгольм|stockholm/i],
    ['NO', /норвеги|norway|осло|oslo/i],
    ['DK', /дани[яи]|denmark|копенгаген|copenhagen/i],
    ['US', /сша|\busa\b|united states|америк|america|нью-?йорк|new york|лос-?анджелес|los angeles|майами|miami|чикаго|chicago|даллас|dallas|ashburn|эшберн|сиэтл|seattle|сан-?хосе|san jose|атланта|atlanta/i],
    ['GB', /великобритан|британи|united kingdom|англи|england|лондон|london|\buk\b|манчестер/i],
    ['FR', /франци|france|париж|paris|марсель|marseille/i],
    ['PL', /польш|poland|варшав|warsaw/i],
    ['RU', /росси|russia|москв|moscow|санкт|петербург|\bспб\b|новосибирск|екатеринбург/i],
    ['TR', /турци|turkey|türkiye|стамбул|istanbul|анкара/i],
    ['KZ', /казахстан|kazakhstan|алматы|almaty|астана|astana/i],
    ['UA', /украин|ukraine|киев|kyiv|kiev/i],
    ['BY', /беларус|белорус|belarus|минск|minsk/i],
    ['LV', /латви|latvia|рига|riga/i],
    ['LT', /литв|lithuania|вильнюс|vilnius/i],
    ['EE', /эстони|estonia|таллин|tallinn/i],
    ['CH', /швейцар|switzerland|цюрих|zurich|женева|geneva/i],
    ['AT', /австри|austria|вена|vienna/i],
    ['CZ', /чехи|czech|прага|prague/i],
    ['ES', /испани|spain|мадрид|madrid|барселона|barcelona/i],
    ['IT', /итали|italy|милан|milan|рим\b|rome/i],
    ['PT', /португал|portugal|лиссабон|lisbon/i],
    ['RO', /румын|romania|бухарест|bucharest/i],
    ['BG', /болгар|bulgaria|софия|sofia/i],
    ['RS', /серби|serbia|белград|belgrade/i],
    ['HU', /венгр|hungary|будапешт|budapest/i],
    ['GR', /греци|greece|афины|athens/i],
    ['IL', /израил|israel|тель-?авив|tel aviv/i],
    ['AE', /оаэ|эмират|\buae\b|emirates|дубай|dubai/i],
    ['GE', /грузи|georgia|тбилиси|tbilisi/i],
    ['AM', /армени|armenia|ереван|yerevan/i],
    ['AZ', /азербайджан|azerbaijan|баку|baku/i],
    ['MD', /молдов|moldova|кишин/i],
    ['JP', /япони|japan|токио|tokyo|осака|osaka/i],
    ['KR', /коре[яи]|korea|сеул|seoul/i],
    ['CN', /китай|china/i],
    ['HK', /гонконг|hong ?kong/i],
    ['TW', /тайван|taiwan/i],
    ['SG', /сингапур|singapore/i],
    ['IN', /инди[яи]|india|мумбаи|mumbai|дели\b|delhi/i],
    ['CA', /канад|canada|торонто|toronto|монреаль|montreal/i],
    ['BR', /бразили|brazil|сан-?паулу|sao paulo/i],
    ['AR', /аргентин|argentina/i],
    ['MX', /мексик|mexico/i],
    ['AU', /австрали|australia|сидней|sydney|мельбурн|melbourne/i],
    ['ID', /индонези|indonesia|джакарта|jakarta/i],
    ['VN', /вьетнам|vietnam/i],
    ['TH', /таиланд|thailand|бангкок|bangkok/i],
    ['MY', /малайзи|malaysia/i],
    ['UZ', /узбекистан|uzbekistan|ташкент|tashkent/i],
    ['KG', /киргиз|kyrgyz|бишкек|bishkek/i],
    ['IS', /исланди|iceland/i],
    ['IE', /ирланди|ireland|дублин|dublin/i],
    ['BE', /бельги|belgium|брюссель|brussels/i],
    ['LU', /люксембург|luxembourg/i],
    ['HR', /хорвати|croatia|загреб/i],
    ['SK', /словаки|slovakia|братислава/i],
    ['SI', /словени|slovenia|любляна/i],
    ['CY', /кипр|cyprus/i],
    ['MT', /мальт|malta/i],
    ['ZA', /юар|south africa|йоханнесбург/i],
    ['EG', /египет|egypt|каир/i]
  ];
  const CODES = new Set(COUNTRY_WORDS.map(x => x[0]));
  /** Код страны («DE») по названию сервера или null. */
  function countryOf(name) {
    const t = String(name || '');
    const cps = Array.from(t);
    if (cps.length >= 2 && RI(cps[0].codePointAt(0)) && RI(cps[1].codePointAt(0))) {
      return String.fromCharCode(cps[0].codePointAt(0) - 0x1F1E6 + 65, cps[1].codePointAt(0) - 0x1F1E6 + 65);
    }
    const m = t.match(/(?:^|[^A-Za-z])([A-Z]{2})(?=$|[^A-Za-z])/g);   // отдельное слово из двух заглавных букв: DE, NL-2, [FI] (строчное «in» страной не считаем)
    if (m) {
      for (const raw of m) {
        let c = raw.replace(/[^A-Z]/g, '');
        if (c === 'UK') c = 'GB';
        if (CODES.has(c)) return c;
      }
    }
    for (const [code, re] of COUNTRY_WORDS) if (re.test(t)) return code;
    return null;
  }
  /** Круглая иконка сервера: флаг страны в кольце со свечением; для незнакомой страны — глобус. */
  function serverIcon(name, size = 40) {
    const code = countryOf(name);
    const wrap = h('span', { class: 'sv-ic', style: { width: `${size}px`, height: `${size}px` } });
    const globe = () => { wrap.textContent = ''; wrap.classList.add('globe'); wrap.appendChild(Ic.icon('GLOBE', Math.round(size * 0.56))); };
    if (code) {
      const img = h('img', { src: `flags/${code}.svg`, alt: '', draggable: 'false' });
      img.addEventListener('error', globe);
      wrap.appendChild(img);
    } else globe();
    return wrap;
  }
  /** Шкала качества связи по пингу: три полоски и число. ping: null — не мерили, <0 — нет ответа. */
  function pingMeter(ping) {
    const lvl = ping == null ? -1 : ping < 0 ? 0 : ping < 120 ? 3 : ping < 300 ? 2 : 1;
    const cls = ping == null ? '' : ping < 0 ? 'bad' : ping < 120 ? 'good' : ping < 300 ? 'mid' : 'bad';
    const bars = h('span', { class: 'sv-bars' }, [1, 2, 3].map(i => h('i', { class: i <= lvl ? 'on' : '' })));
    const txt = h('span', { class: 'sv-ms', text: ping == null ? '' : ping < 0 ? 'нет ответа' : `${ping} мс` });
    return h('span', { class: 'sv-ping ' + cls, title: ping == null ? 'Пинг ещё не проверен' : '' }, bars, txt);
  }

  // ---------- кольцо дней ----------
  function daysRing(color, left, total, word) {
    const frac = total <= 0 ? 0 : Math.max(0, Math.min(1, left / total));
    const r = 32, C = 2 * Math.PI * r;
    const tpl = document.createElement('template');
    tpl.innerHTML = `<svg viewBox="0 0 78 78" width="78" height="78" role="img" aria-label="Осталось ${left} ${word}">
      <circle cx="39" cy="39" r="${r}" fill="none" stroke-width="7" class="ring-track"/>
      <circle cx="39" cy="39" r="${r}" fill="none" stroke-width="7" stroke-linecap="round" class="ring-arc" transform="rotate(-90 39 39)" stroke-dasharray="${C}" stroke-dashoffset="${C}"/>
      <text x="39" y="41" text-anchor="middle" class="ring-num"></text>
      <text x="39" y="54" text-anchor="middle" class="ring-word"></text></svg>`;
    const svg = tpl.content.firstChild;
    const arc = svg.querySelector('.ring-arc');
    arc.style.stroke = color;
    svg.querySelector('.ring-num').textContent = String(left);
    svg.querySelector('.ring-word').textContent = word;
    const to = C * (1 - frac);
    if (anim() && frac > 0 && arc.animate) {
      arc.style.strokeDashoffset = to;
      arc.animate([{ strokeDashoffset: C }, { strokeDashoffset: to }], { duration: 1300, easing: 'cubic-bezier(.25,1,.5,1)' });
    } else arc.style.strokeDashoffset = to;
    return svg;
  }

  // ---------- шкала ----------
  function gradBar(c1, c2, frac) {
    const f = Math.max(0, Math.min(1, frac));
    const fill = h('i', { class: 'gb-fill' });
    fill.style.background = `linear-gradient(90deg, ${c1}, ${c2})`;
    fill.style.backgroundSize = f > 0 ? `${100 / f}% 100%` : '100% 100%';
    const w = `max(9px, ${f * 100}%)`;
    fill.style.width = f > 0 ? w : '0';
    if (anim() && f > 0 && fill.animate) fill.animate([{ width: '0px' }, { width: w }], { duration: 1200, easing: 'cubic-bezier(.25,1,.5,1)' });
    return h('div', { class: 'gradbar', role: 'progressbar', 'aria-valuenow': String(Math.round(f * 100)), 'aria-valuemin': '0', 'aria-valuemax': '100' }, fill);
  }

  // ---------- кот-аватарка ----------
  /**
   * state: 0 — VPN включён (парит, расходятся кольца, галочка); 1 — подписка заморожена (кот в инее, снежинка);
   * 2 — подписки нет (серый, спит); 3 — подписка есть, VPN выключен (дремлет, молния); 4 — подключается (ёрзает, кольца быстрее).
   * react: разовая реакция на смену: 1 — проснулся, 2 — уснул, 3 — ошибка (мотает головой), 4 — начал просыпаться.
   */
  function catHero(accent, state, badgeBg, catIndex, cutout, react) {
    const live = state === 0 || state === 1 || state === 4;
    const on = anim();
    const anims = [];
    const loop = (el, frames, opts) => { if (on && el.animate) anims.push(el.animate(frames, Object.assign({ iterations: Infinity }, opts))); };
    const alpha = (hex, a) => { const [r, g, b] = Theme.rgb(hex); return `rgba(${r},${g},${b},${a})`; };

    const root = h('div', { class: 'cat-hero' });
    const glow = h('div', { class: 'cat-glow' });
    glow.style.background = `radial-gradient(circle closest-side, ${alpha(accent, live ? 0.35 : 0.11)}, ${alpha(accent, 0)})`;
    root.appendChild(glow);

    const rings = state === 0 || state === 4 ? 3 : state === 1 ? 1 : 0;
    for (let i = 0; i < rings; i++) {
      const ring = h('div', { class: 'cat-ring' });
      ring.style.borderColor = accent;
      root.appendChild(ring);
      if ((state === 0 || state === 4) && on) {
        const fast = state === 4;
        ring.style.opacity = '0';
        loop(ring, [{ transform: 'scale(1)', opacity: 0.5 }, { transform: 'scale(1.7)', opacity: 0 }], {
          duration: fast ? 1500 : 3000, delay: i * (fast ? 500 : 1000), easing: 'cubic-bezier(.2,.8,.4,1)', fill: 'backwards'
        });
      } else {
        const sc = 1.2 + 0.25 * i;
        ring.style.transform = `scale(${sc})`;
        ring.style.opacity = String(0.34 - 0.1 * i);
      }
    }

    const burst = react === 1 && on ? h('div', { class: 'cat-ring burst' }) : null;
    if (burst) { burst.style.borderColor = accent; burst.style.opacity = '0'; root.appendChild(burst); }

    const catBox = h('div', { class: 'cat-box', role: 'img' });
    const badge = h('div', { class: 'cat-badge' });
    badge.style.background = badgeBg;
    badge.style.border = `${live ? 3 : 2}px solid ${live ? accent : alpha(accent, 90 / 255)}`;
    const cat = Ic.cat(catIndex, 112);
    cat.classList.add('cat-img');
    if (state === 1) {   // кот в инее: поверх рисунка полупрозрачный цвет акцента
      const id = 'frost' + Math.random().toString(36).slice(2, 7);
      const f = document.createElementNS('http://www.w3.org/2000/svg', 'filter');
      f.setAttribute('id', id);
      f.innerHTML = `<feFlood flood-color="${accent}" flood-opacity="${80 / 255}" result="f"/><feComposite in="f" in2="SourceGraphic" operator="atop"/>`;
      cat.insertBefore(f, cat.firstChild);
      cat.style.filter = `url(#${id})`;
    } else if (state === 2) { cat.style.filter = 'saturate(.1)'; cat.style.opacity = String(190 / 255); }
    else if (state === 3) { cat.style.filter = 'saturate(.3)'; cat.style.opacity = String(215 / 255); }
    badge.appendChild(cat);
    catBox.appendChild(badge);

    if (state !== 2) {
      const st = h('div', { class: 'cat-state' }, Ic.icon(state === 0 ? 'CHECK' : state === 1 ? 'SNOW' : 'BOLT', 18, '#fff'));
      st.style.background = accent;
      st.style.borderColor = cutout;
      catBox.appendChild(st);
    }
    root.appendChild(catBox);

    if (state === 2 || state === 3) {
      [['z', 13], ['Z', 16], ['Z', 20]].forEach(([ch, size], k) => {
        const z = h('span', { class: 'cat-z', text: ch });
        z.style.fontSize = size + 'px';
        z.style.color = accent;
        const baseY = -26 - k * 13, baseX = 40 + k * 11;
        z.style.transform = `translate(${baseX}px, ${baseY}px)`;
        z.style.opacity = on ? '0' : '.75';
        root.appendChild(z);
        loop(z, [
          { transform: `translate(${baseX}px, ${baseY}px)`, opacity: 0 },
          { transform: `translate(${baseX}px, ${baseY - 5}px)`, opacity: 0.85, offset: 0.5 },
          { transform: `translate(${baseX}px, ${baseY - 10}px)`, opacity: 0 }
        ], { duration: 2400, delay: k * 600, easing: 'linear', fill: 'backwards' });
      });
      loop(cat, [{ transform: 'scale(1)' }, { transform: 'scale(1.035)' }], { duration: 2600, direction: 'alternate', easing: 'ease-in-out' });
    }
    if (state === 0) loop(catBox, [{ transform: 'translateY(0)' }, { transform: 'translateY(-4px)' }], { duration: 2000, direction: 'alternate', easing: 'ease-in-out' });
    if (state === 4) loop(catBox, [{ transform: 'rotate(-7deg)' }, { transform: 'rotate(7deg)' }], { duration: 320, direction: 'alternate', easing: 'ease-in-out' });

    if (on && react) {
      requestAnimationFrame(() => {
        if (react === 1) {
          catBox.animate([{ transform: 'scale(.78) rotate(-12deg)' }, { transform: 'scale(1) rotate(0)' }], { duration: 620, easing: 'cubic-bezier(.3,1.9,.5,1)' });
          glow.animate([{ opacity: 0.15 }, { opacity: 1 }], { duration: 800 });
          if (burst) burst.animate([{ opacity: 0.8, transform: 'scale(1)' }, { opacity: 0, transform: 'scale(2.5)' }], { duration: 750, easing: 'cubic-bezier(.1,.7,.3,1)' });
        } else if (react === 2) {
          catBox.animate([{ transform: 'translateY(-8px)' }, { transform: 'translateY(0)', offset: 0.36 }, { transform: 'translateY(-2.5px)', offset: 0.6 }, { transform: 'translateY(0)', offset: 0.8 }, { transform: 'translateY(-.7px)', offset: 0.9 }, { transform: 'translateY(0)' }], { duration: 650, easing: 'ease-in' });
        } else if (react === 3) {
          catBox.animate([0, -10, 10, -8, 8, -4, 4, 0].map(x => ({ transform: `translateX(${x}px)` })), { duration: 460 });
        } else if (react === 4) {
          catBox.animate([{ transform: 'scale(.88)' }, { transform: 'scale(1)' }], { duration: 420, easing: 'cubic-bezier(.3,1.7,.5,1)' });
        }
      });
    }

    catBox.tabIndex = 0;
    catBox.addEventListener('click', () => {
      if (on && catBox.animate) catBox.animate([{ transform: 'scale(1)' }, { transform: 'scale(1.12)', offset: 0.3 }, { transform: 'scale(1)' }], { duration: 400, easing: 'cubic-bezier(.3,1.5,.5,1)' });
    });
    catBox.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); catBox.click(); } });

    const vis = () => anims.forEach(a => (document.hidden ? a.pause() : a.play()));
    document.addEventListener('visibilitychange', vis);
    root.destroy = () => { document.removeEventListener('visibilitychange', vis); anims.forEach(a => a.cancel()); };
    return root;
  }

  window.UI = {
    h, $, toast, sheet, sheetOpen, confirmSheet, gbtn, btnGrid, chip, btn, primary, switchRow, segmented, tabs, label, tile, grid,
    emptyCard, flag, splitName, countryOf, serverIcon, pingMeter, daysRing, gradBar, catHero,
    fmt: { plural, days, daysWord, devices, date, dateTime, gb, planName, rub }
  };
})();