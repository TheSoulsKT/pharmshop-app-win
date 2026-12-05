'use strict';
// Стартовая заставка (Splash.kt): один раз при первом запуске. Дрейфующие пятна света, расходящиеся кольца,
// мерцающие точки, логотип «выпрыгивает», фразы по буквам с бликом. Клик или Esc — пропустить.

(function () {
  const KEY = 'pv.intro';
  const STEPS = [
    { text: 'Привет!', accent: null, size: 40, hold: 700 },
    { text: 'Это PharmShop VPN для Windows', accent: 'PharmShop VPN', size: 24, hold: 1100 },
    { text: 'Разработка и дизайн - starboy', accent: 'starboy', size: 24, hold: 1100 },
    { text: 'Выпущено Pharm', accent: 'Pharm', size: 28, hold: 1000 }
  ];
  const seen = () => { try { return localStorage.getItem(KEY) === '1'; } catch (e) { return false; } };
  const mark = () => { try { localStorage.setItem(KEY, '1'); } catch (e) { /* не критично */ } };

  function logoSvg(size) {
    const t = document.createElement('template');
    t.innerHTML = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="${size}" height="${size}" aria-hidden="true">` +
      `<rect width="100" height="100" rx="24" fill="${Theme.c.accent}"/>` +
      '<path d="M20 55L20 20L38 34Q50 30 62 34L80 20L80 55Q80 82 50 82Q20 82 20 55Z" fill="#0B0B0D"/>' +
      '<path d="M30 58L36 50L42 58M58 58L64 50L70 58" fill="none" stroke="#fff" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round"/></svg>';
    return t.content.firstChild;
  }

  function background(cv) {
    const ctx = cv.getContext('2d');
    const rnd = (() => { let s = 7; return () => (s = (s * 16807) % 2147483647) / 2147483647; })();
    const dots = Array.from({ length: 36 }, () => ({ x: rnd(), y: rnd(), sp: 0.4 + rnd() * 1.2, r: 1 + rnd() * 1.6, ph: rnd() * 6.28 }));
    const t0 = performance.now(), start = t0;
    let raf = 0, W = 0, H = 0, appear = 0;
    const rgba = (hex, a) => { const [r, g, b] = Theme.rgb(hex); return `rgba(${r},${g},${b},${Math.max(0, Math.min(1, a))})`; };
    const blob = (cx, cy, r, col, a) => {
      const g = ctx.createRadialGradient(cx, cy, 0, cx, cy, r);
      g.addColorStop(0, rgba(col, a)); g.addColorStop(1, rgba(col, 0));
      ctx.fillStyle = g; ctx.beginPath(); ctx.arc(cx, cy, r, 0, 6.2832); ctx.fill();
    };
    const fit = () => { const d = window.devicePixelRatio || 1; W = cv.clientWidth; H = cv.clientHeight; cv.width = W * d; cv.height = H * d; ctx.setTransform(d, 0, 0, d, 0, 0); };
    fit(); window.addEventListener('resize', fit);
    const frame = now => {
      const t = (now - t0) / 1000; appear = Math.min(1, (now - start) / 900);
      const acc = Theme.c.accent, k = Theme.light ? 0.55 : 1, a = appear;
      ctx.fillStyle = Theme.c.bg; ctx.fillRect(0, 0, W, H);
      blob(W * (0.25 + 0.10 * Math.sin(t * 0.6)), H * (0.30 + 0.06 * Math.cos(t * 0.5)), Math.max(W, H) * 0.7, acc, 0.32 * a * k);
      blob(W * (0.80 + 0.08 * Math.cos(t * 0.45)), H * (0.72 + 0.07 * Math.sin(t * 0.7)), Math.max(W, H) * 0.65, Theme.mixHex(acc, '#8B5CF6', 0.6), 0.26 * a * k);
      const cx = W / 2, cy = H * 0.40;
      for (let i = 0; i < 3; i++) {
        const p = (t * 0.32 + i / 3) % 1;
        ctx.strokeStyle = rgba(acc, (1 - p) * 90 / 255 * a * k); ctx.lineWidth = 1.5;
        ctx.beginPath(); ctx.arc(cx, cy, 50 + p * 190, 0, 6.2832); ctx.stroke();
      }
      for (const d of dots) {
        const y = (((d.y - t * 0.015 * d.sp) % 1) + 1) % 1, tw = 0.5 + 0.5 * Math.sin(t * d.sp * 2 + d.ph);
        ctx.fillStyle = Theme.light ? rgba(acc, tw * 150 / 255 * a * k) : `rgba(255,255,255,${tw * 150 / 255 * a * k})`;
        ctx.beginPath(); ctx.arc(d.x * W, y * H, d.r, 0, 6.2832); ctx.fill();
      }
      raf = requestAnimationFrame(frame);
    };
    raf = requestAnimationFrame(frame);
    return () => { cancelAnimationFrame(raf); window.removeEventListener('resize', fit); };
  }

  /** Строка из букв: каждая «выпрыгивает» снизу волной, потом по строке бежит блик; уход — буквы взлетают. */
  function waveLine(box, step) {
    box.textContent = '';
    const row = document.createElement('div'); row.className = 'wave-line'; row.style.fontSize = step.size + 'px';
    const ai = step.accent ? step.text.indexOf(step.accent) : -1, al = step.accent ? step.accent.length : 0;
    const chars = [];
    step.text.split(' ').reduce((pos, word, wi) => {
      const w = document.createElement('span'); w.className = 'wave-word';
      for (let i = 0; i < word.length; i++) {
        const c = document.createElement('span'); c.className = 'wave-ch'; c.textContent = word[i];
        if (ai >= 0 && pos + i >= ai && pos + i < ai + al) c.classList.add('acc');
        c.style.opacity = '0'; w.appendChild(c); chars.push(c);
      }
      row.appendChild(w);
      return pos + word.length + 1;
    }, 0);
    box.appendChild(row);
    const n = Math.max(1, chars.length - 1), on = Theme.animOn();
    return {
      in(done) {
        if (!on) { chars.forEach(c => { c.style.opacity = '1'; }); setTimeout(done, 0); return; }
        const dur = 900;
        chars.forEach((c, i) => {
          const f = i / n, sgn = i % 2 === 0 ? -16 : 16;
          c.animate([
            { opacity: 0, transform: `translateY(30px) rotate(${sgn}deg) scale(.5)` },
            { opacity: 1, transform: 'translateY(0) rotate(0) scale(1)' }
          ], { duration: dur * 0.45, delay: dur * 0.55 * f, easing: 'cubic-bezier(.2,1.9,.4,1)', fill: 'both' });
        });
        setTimeout(() => {
          chars.forEach((c, i) => { if (!c.classList.contains('acc')) c.animate([{ color: 'var(--text)' }, { color: Theme.light ? Theme.c.accent : '#fff', offset: .5 }, { color: 'var(--text)' }], { duration: 520, delay: i * 28 }); });
        }, dur);
        setTimeout(done, dur + 80);
      },
      out(done) {
        if (!on) { done(); return; }
        const dur = 450;
        chars.forEach((c, i) => c.animate([
          { opacity: 1, transform: 'translateY(0) scale(1)' }, { opacity: 0, transform: 'translateY(-28px) scale(1.08)' }
        ], { duration: dur * 0.5, delay: dur * 0.5 * (i / n), easing: 'ease-in', fill: 'both' }));
        setTimeout(done, dur + 30);
      }
    };
  }

  function show(force) {
    if (!force && seen()) return;
    const root = document.createElement('div'); root.className = 'splash'; root.tabIndex = -1;
    const cv = document.createElement('canvas'); cv.className = 'splash-bg';
    const col = document.createElement('div'); col.className = 'splash-col';
    const logo = logoSvg(104); logo.classList.add('splash-logo');
    const lineBox = document.createElement('div'); lineBox.className = 'splash-line';
    col.append(logo, lineBox);
    const tag = document.createElement('div'); tag.className = 'splash-tag'; tag.textContent = 'STABLE';
    const hint = document.createElement('div'); hint.className = 'splash-hint'; hint.textContent = 'Нажмите, чтобы пропустить';
    root.append(cv, col, tag, hint);
    document.body.appendChild(root);
    const stopBg = background(cv);
    const on = Theme.animOn();
    let done = false, idx = -1; const timers = [];
    const later = (fn, ms) => timers.push(setTimeout(fn, ms));

    function finish() {
      if (done) return; done = true; mark();
      timers.forEach(clearTimeout);
      document.removeEventListener('keydown', onKey);
      const end = () => { stopBg(); root.remove(); };
      if (on && root.animate) root.animate([{ opacity: 1, transform: 'scale(1)' }, { opacity: 0, transform: 'scale(1.06)' }], { duration: 450, easing: 'ease-in', fill: 'forwards' }).onfinish = end;
      else end();
    }
    const onKey = e => { if (e.key === 'Escape' || e.key === 'Enter' || e.key === ' ') finish(); };
    document.addEventListener('keydown', onKey);
    root.addEventListener('click', finish);

    function next() {
      if (done) return;
      idx++;
      if (idx >= STEPS.length) { finish(); return; }
      const s = STEPS[idx], line = waveLine(lineBox, s), last = idx === STEPS.length - 1;
      line.in(() => later(() => { if (done) return; if (last) finish(); else line.out(next); }, s.hold));
    }

    if (on && logo.animate) {
      logo.style.opacity = '0';
      logo.animate([{ opacity: 0, transform: 'scale(.2) rotate(-25deg)' }, { opacity: 1, transform: 'scale(1) rotate(0)' }],
        { duration: 850, delay: 150, easing: 'cubic-bezier(.3,1.8,.5,1)', fill: 'forwards' }).onfinish = () => {
        logo.style.opacity = '1';
        logo.animate([{ transform: 'translateY(0)' }, { transform: 'translateY(-6px)' }], { duration: 1900, direction: 'alternate', iterations: Infinity, easing: 'ease-in-out' });
      };
      tag.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 600, delay: 700, fill: 'both' });
      hint.animate([{ opacity: 0 }, { opacity: .8 }], { duration: 700, delay: 1800, fill: 'both' });
    }
    later(next, on ? 950 : 0);
    root.focus();
  }

  window.Splash = { showIfFirstRun: () => show(false), show: () => show(true) };
})();
