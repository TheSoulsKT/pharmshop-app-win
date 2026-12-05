'use strict';
// Анимированный фон оформления (FxView.kt): снег, листья, лепестки, блики, звёзды, «рэп-символы», искры, руны,
// трассеры, неон, дождь из символов, цифровые полосы, пузырьки. Лежит под содержимым, касаний не перехватывает.

(function () {
  const COUNT = { snow: 45, leaves: 26, petals: 30, sun: 22, stars: 70, rap: 22, embers: 46, runes: 20, tracers: 12, neon: 24, matrix: 36, glitch: 18, bubbles: 26, none: 0 };

  let canvas, ctx, W = 0, H = 0, dpr = 1;
  let kind = 'none', ps = [], raf = 0, last = 0, t = 0;
  let shoot = -1, shootIn = 2.5, sx = 0, sy = 0;

  const rnd = Math.random;
  const pick = (...a) => a[Math.floor(rnd() * a.length)];
  const rgba = (hex, a) => { const n = parseInt(hex.slice(1), 16); return `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${Math.max(0, Math.min(1, a))})`; };

  function make(anywhere) {
    const light = Theme.light;
    let s, v, sway, a, col, vr = 0, ch = '';
    switch (kind) {
      case 'snow': s = 1.5 + rnd() * 2.5; v = 28 + s * 9; sway = 6 + rnd() * 14; a = 110 + rnd() * 110; col = light ? '#8FA6C4' : '#FFFFFF'; break;
      case 'leaves': s = 5 + rnd() * 4; v = 32 + rnd() * 30; sway = 16 + rnd() * 26; a = 190 + rnd() * 60; col = pick('#E8833A', '#C2410C', '#F2B33D', '#9A3412', '#D97706'); vr = (rnd() - 0.5) * 140; break;
      case 'petals': s = 3.5 + rnd() * 3; v = 24 + rnd() * 26; sway = 18 + rnd() * 28; a = 170 + rnd() * 70; col = pick('#F9A8D4', '#F472B6', '#FBCFE8', '#FFFFFF'); vr = (rnd() - 0.5) * 100; break;
      case 'sun': s = 3 + rnd() * 9; v = -(14 + rnd() * 22); sway = 8 + rnd() * 14; a = (light ? 70 : 50) + rnd() * 70; col = pick('#FFD54F', '#FFB300', '#FF8A3D', '#FFFFFF'); break;
      case 'stars': s = 0.6 + rnd() * 1.6; v = 0; sway = 0; a = 120 + rnd() * 135; col = light ? pick('#7C6CF5', '#9A8CFF') : pick('#FFFFFF', '#CFD3FF', '#B9A8FF'); break;
      case 'rap': s = 9 + rnd() * 9; v = 34 + rnd() * 36; sway = 8 + rnd() * 14; a = 90 + rnd() * 110; col = rnd() < 0.33 ? Theme.c.accent : pick('#FFD700', '#FFFFFF', '#FFD700'); vr = (rnd() - 0.5) * 40; ch = pick('$', '◆', '$', '✦'); break;
      case 'embers': s = 1.2 + rnd() * 2.2; v = -(40 + rnd() * 60); sway = 10 + rnd() * 18; a = 130 + rnd() * 120; col = pick('#FF5A1F', '#FF9A1F', '#FFD23F', '#FF3B0F'); break;
      case 'runes': s = 9 + rnd() * 8; v = 18 + rnd() * 24; sway = 6 + rnd() * 16; a = 90 + rnd() * 100; col = light ? pick('#D8432A', '#B8860B', '#8C2A1B') : pick('#E8553A', '#FFD27A', '#FFFFFF', '#C23C2A'); vr = (rnd() - 0.5) * 50; ch = pick('◆', '✦', '◇', '▲'); break;
      case 'tracers': s = 20 + rnd() * 28; v = 420 + rnd() * 380; sway = 0; a = 70 + rnd() * 110; col = light ? pick('#E08A12', '#B86A00') : pick('#FFB347', '#FFE08A', '#FFFFFF'); break;
      case 'neon': s = 4 + rnd() * 12; v = -(10 + rnd() * 20); sway = 10 + rnd() * 14; a = (light ? 70 : 45) + rnd() * 70; col = pick('#FF4FA3', '#00E5FF', '#FFB35C', '#B66DFF'); break;
      case 'matrix': s = 11 + rnd() * 5; v = 60 + rnd() * 90; sway = 0; a = 70 + rnd() * 150; col = light ? pick('#0FA84A', '#0B7A36') : pick('#00FF66', '#2EFF8B', '#00C853'); ch = pick('0', '1', '2', '3', '5', '7', '9', 'A', 'X', 'Z'); break;
      case 'glitch': s = 6 + rnd() * 28; v = 0; sway = 0; a = 80 + rnd() * 150; col = light ? pick('#D9A800', '#0891B2', '#DB2777') : pick('#FCEE0A', '#00F0FF', '#FF2E93'); break;
      case 'bubbles': s = 2 + rnd() * 7; v = -(24 + rnd() * 34); sway = 8 + rnd() * 12; a = 70 + rnd() * 90; col = light ? pick('#0E9CB8', '#38BDF8') : pick('#7FE9F2', '#FFFFFF', '#38BDF8'); break;
      default: s = 1; v = 0; sway = 0; a = 0; col = '#000';
    }
    const y = anywhere ? rnd() * H : v < 0 ? H + s * 2 : -s * 2;
    return { x: rnd() * W, y, s, v, sway, ph: rnd() * 6.28, a: a / 255, rot: kind === 'matrix' ? 0 : rnd() * 360, vr, col, ch };
  }

  function populate() {
    ps = [];
    if (!W || !H) return;
    const k = { 0: 0.5, 1: 1, 2: 1.7 }[Theme.prefs().fxDensity] || 1;
    const n = COUNT[kind] || 0;
    for (let i = 0; i < (n ? Math.max(1, Math.floor(n * k)) : 0); i++) ps.push(make(true));
  }

  function resize() {
    if (!canvas) return;
    dpr = window.devicePixelRatio || 1;
    W = window.innerWidth; H = window.innerHeight;
    canvas.width = Math.round(W * dpr); canvas.height = Math.round(H * dpr);
    canvas.style.width = W + 'px'; canvas.style.height = H + 'px';
    populate();
  }

  function frame(now) {
    raf = requestAnimationFrame(frame);
    const dt = last ? Math.min(0.05, (now - last) / 1000) : 0.016;
    last = now;
    t += dt;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, W, H);
    for (const p of ps) {
      if (kind !== 'stars' && kind !== 'glitch') {
        p.y += p.v * dt; p.rot += p.vr * dt;
        if ((p.v > 0 && p.y > H + p.s * 2) || (p.v < 0 && p.y < -p.s * 2)) { const n = make(false); p.x = n.x; p.y = n.y; }
      }
      const x = p.x + Math.sin(t * 0.8 + p.ph) * p.sway;
      ctx.fillStyle = rgba(p.col, p.a);
      switch (kind) {
        case 'snow': ctx.beginPath(); ctx.arc(x, p.y, p.s, 0, 6.2832); ctx.fill(); break;
        case 'leaves': case 'petals': {
          const k = kind === 'petals' ? 0.6 : 0.85;
          ctx.save(); ctx.translate(x, p.y); ctx.rotate(p.rot * Math.PI / 180);
          ctx.beginPath(); ctx.moveTo(-p.s, 0); ctx.quadraticCurveTo(0, -p.s * k, p.s, 0); ctx.quadraticCurveTo(0, p.s * k, -p.s, 0);
          ctx.fill(); ctx.restore(); break;
        }
        case 'sun': case 'neon': case 'bubbles':
          ctx.fillStyle = rgba(p.col, p.a / 2); ctx.beginPath(); ctx.arc(x, p.y, p.s, 0, 6.2832); ctx.fill();
          ctx.strokeStyle = rgba(p.col, p.a); ctx.lineWidth = 1; ctx.stroke(); break;
        case 'stars': {
          const tw = 0.5 + 0.5 * Math.sin(t * 1.5 + p.ph);
          ctx.fillStyle = rgba(p.col, p.a * (0.25 + 0.75 * tw));
          ctx.beginPath(); ctx.arc(p.x, p.y, p.s, 0, 6.2832); ctx.fill(); break;
        }
        case 'embers': {
          const fl = 0.55 + 0.45 * Math.sin(t * 7 + p.ph);
          ctx.fillStyle = rgba(p.col, p.a * fl);
          ctx.beginPath(); ctx.arc(x, p.y, p.s, 0, 6.2832); ctx.fill(); break;
        }
        case 'tracers':
          ctx.strokeStyle = rgba(p.col, p.a); ctx.lineWidth = 1.4; ctx.lineCap = 'round';
          ctx.beginPath(); ctx.moveTo(x + p.s * 0.18, p.y - p.s); ctx.lineTo(x, p.y); ctx.stroke(); break;
        case 'glitch': {
          const k = 0.5 + 0.5 * Math.sin(t * (2 + (p.ph % 3)) + p.ph);
          ctx.fillStyle = rgba(p.col, p.a * k * k * k);
          ctx.fillRect(p.x - p.s, p.y - 1.5, p.s * 2, 3); break;
        }
        case 'rap': case 'runes': case 'matrix':
          ctx.save(); ctx.translate(x, p.y); ctx.rotate(p.rot * Math.PI / 180);
          ctx.font = `bold ${p.s}px "Segoe UI", sans-serif`; ctx.textAlign = 'center';
          ctx.fillText(p.ch, 0, p.s * 0.35); ctx.restore(); break;
        default: break;
      }
    }
    if (kind === 'stars') shootingStar(dt);
  }

  function shootingStar(dt) {
    if (shoot < 0) {
      shootIn -= dt;
      if (shootIn <= 0) { shoot = 0; sx = rnd() * W * 0.6; sy = rnd() * H * 0.3; shootIn = 5 + rnd() * 6; }
      return;
    }
    shoot += dt / 0.9;
    if (shoot >= 1) { shoot = -1; return; }
    const dx = 0.85, dy = 0.52, run = W * 0.55 * shoot, hx = sx + dx * run, hy = sy + dy * run, tail = 90;
    ctx.strokeStyle = rgba(Theme.light ? '#7C6CF5' : '#FFFFFF', (1 - shoot) * 0.86);
    ctx.lineWidth = 1.6; ctx.lineCap = 'round';
    ctx.beginPath(); ctx.moveTo(hx - dx * tail, hy - dy * tail); ctx.lineTo(hx, hy); ctx.stroke();
  }

  function stop() { if (raf) cancelAnimationFrame(raf); raf = 0; last = 0; if (ctx) ctx.clearRect(0, 0, canvas.width, canvas.height); }

  function sync() {
    const want = Theme.fxOn() ? Theme.skin.fx : 'none';
    if (want !== kind) { kind = want; populate(); }
    if (kind === 'none' || document.hidden) { stop(); return; }
    if (!raf) raf = requestAnimationFrame(frame);
  }

  window.Fx = {
    init(c) {
      canvas = c; ctx = c.getContext('2d');
      resize();
      window.addEventListener('resize', resize);
      document.addEventListener('visibilitychange', sync);   // в свёрнутом окне не рисуем
      document.addEventListener('themechange', () => { populate(); sync(); });
      sync();
    },
    density() { populate(); }
  };
})();