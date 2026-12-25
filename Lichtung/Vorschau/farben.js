// Farbe eines Monats aus seinen Fotos: Farbton-Histogramm im OKLCH-Raum, gewichtet nach Buntheit.
const Farben = (() => {
  const lin = v => (v /= 255) <= .04045 ? v / 12.92 : ((v + .055) / 1.055) ** 2.4;
  const gam = v => Math.round(255 * Math.min(1, Math.max(0, v <= .0031308 ? v * 12.92 : 1.055 * v ** (1 / 2.4) - .055)));
  function oklch(r, g, b) {
    r = lin(r); g = lin(g); b = lin(b);
    const l = Math.cbrt(.4122214708 * r + .5363325363 * g + .0514459929 * b), m = Math.cbrt(.2119034982 * r + .6806995451 * g + .1073969566 * b), s = Math.cbrt(.0883024619 * r + .2817188376 * g + .6299787005 * b);
    const L = .2104542553 * l + .793617785 * m - .0040720468 * s, A = 1.9779984951 * l - 2.428592205 * m + .4505937099 * s, B = .0259040371 * l + .7827717662 * m - .808675766 * s;
    return [L, Math.hypot(A, B), (Math.atan2(B, A) * 180 / Math.PI + 360) % 360];
  }
  function rgb(L, C, h) {
    for (; ;) {
      const A = C * Math.cos(h * Math.PI / 180), B = C * Math.sin(h * Math.PI / 180);
      const l = (L + .3963377774 * A + .2158037573 * B) ** 3, m = (L - .1055613458 * A - .0638541728 * B) ** 3, s = (L - .0894841775 * A - 1.291485548 * B) ** 3;
      const R = 4.0767416621 * l - 3.3077115913 * m + .2309699292 * s, G = -1.2684380046 * l + 2.6097574011 * m - .3413193965 * s, Bl = -.0041960863 * l - .7034186147 * m + 1.707614701 * s;
      if (C < .005 || Math.min(R, G, Bl) > -.004 && Math.max(R, G, Bl) < 1.004) return [gam(R), gam(G), gam(Bl)];
      C *= .96;
    }
  }
  const hex = c => '#' + c.map(v => v.toString(16).padStart(2, '0')).join('');
  // pixel: Uint8ClampedArray (RGBA) mehrerer Fotos -> sortierte Farbton-Gipfel
  function gipfel(pixel) {
    const bin = new Float64Array(36), sL = new Float64Array(36), sC = new Float64Array(36); let grau = 0, n = 0, gL = 0;
    for (let i = 0; i < pixel.length; i += 4) {
      const [L, C, h] = oklch(pixel[i], pixel[i + 1], pixel[i + 2]); n++;
      if (L < .12) continue;
      gL += L; const w = Math.max(0, C - .025) ** 1.15 * (L > .2 && L < .97 ? 1 : .3); if (C < .035) grau++;
      const b = Math.floor(h / 10) % 36; bin[b] += w; sL[b] += L * w; sC[b] += C * w;
    }
    const out = [], g = k => bin[(k + 36) % 36];
    for (let k = 0; k < 36; k++) {
      const v = g(k) + .7 * (g(k - 1) + g(k + 1)) + .25 * (g(k - 2) + g(k + 2));
      out.push({ k, v });
    }
    const max = Math.max(...out.map(o => o.v)) || 1;
    const top = out.filter(o => { const v = q => out[(q + 36) % 36].v; return o.v >= v(o.k - 1) && o.v > v(o.k + 1) && o.v > max * .12; }).sort((a, b) => b.v - a.v)
      .map(o => { let w = 0, x = 0, y = 0, L = 0, C = 0; for (let d = -2; d <= 2; d++) { const q = (o.k + d + 36) % 36, a = (q * 10 + 5) * Math.PI / 180; w += bin[q]; x += bin[q] * Math.cos(a); y += bin[q] * Math.sin(a); L += sL[q]; C += sC[q]; } return { h: (Math.atan2(y, x) * 180 / Math.PI + 360) % 360, L: L / w, C: C / w, v: o.v / max }; });
    return { top, buntheit: max / Math.max(1, n), grau: grau / Math.max(1, n) };
  }
  // Helligkeit, bei der ein Farbton am kräftigsten wirkt (Spitze des sRGB-Farbraums), gestützt an 13 Farbtönen
  const SPITZE = [[0, .67], [29, .64], [60, .77], [85, .85], [110, .92], [142, .85], [165, .83], [195, .86], [230, .76], [264, .64], [300, .66], [328, .70], [360, .67]];
  const spitze = h => { let i = 1; while (SPITZE[i][0] < h) i++; const [a, x] = SPITZE[i - 1], [b, y] = SPITZE[i]; return x + (y - x) * (h - a) / (b - a); };
  const lab = c => [c.L, c.C * Math.cos(c.h * Math.PI / 180), c.C * Math.sin(c.h * Math.PI / 180)];
  const fern = (p, q) => { const a = lab(p), b = lab(q); return Math.hypot((a[0] - b[0]) * 1.1, a[1] - b[1], a[2] - b[2]); };
  // Wählt für jeden Monat eine Farbe aus seinen Gipfeln, sodass benachbarte Schichten klar verschieden bleiben (dynamische Programmierung)
  function schichten(liste) {
    const wahl = liste.map(g => {
      if (!g.top.length || g.buntheit < .0006) return [.80, .70].map((L, i) => ({ L, C: .018, h: 80, p: -i * .1 }));
      return g.top.slice(0, 5).flatMap(t => {
        const L = Math.min(.89, Math.max(.65, (t.L * .45 + .42) * .5 + spitze(t.h) * .5)), C = Math.min(.19, Math.max(.095, .055 + 1.1 * t.C)), p = t.v * (.35 + 5 * t.C);
        return [[0, 0], [.08, .10], [-.07, .14]].map(([d, k]) => ({ L: Math.min(.90, Math.max(.62, L + d)), C: d > 0 ? C * .82 : C, h: t.h, p: p - k }));
      });
    });
    const nah = (a, b, w) => { const d = fern(a, b); return d < .20 ? w * (1 - d / .20) : 0; };
    let bis = null; const zurueck = [];
    wahl.forEach((k, i) => { // Zustand: (Farbe i, Farbe i-1)
      const jetzt = k.map(() => []), spur = k.map(() => []);
      k.forEach((c, a) => {
        if (!i) { jetzt[a][0] = c.p; return; }
        wahl[i - 1].forEach((v, b) => { let gut = -1e9, von = 0; bis[b].forEach((s, e) => { const w = s + c.p - nah(c, v, 1.7) - (i > 1 ? nah(c, wahl[i - 2][e], .55) : 0); if (w > gut) { gut = w; von = e; } }); jetzt[a][b] = gut; spur[a][b] = von; });
      }); bis = jetzt; zurueck.push(spur);
    });
    if (!wahl.length) return []; let a = 0, b = 0, gut = -1e9; bis.forEach((z, i) => z.forEach((s, j) => { if (s > gut) { gut = s; a = i; b = j; } })); const o = [];
    for (let i = wahl.length - 1; i >= 0; i--) { const c = wahl[i][a]; o[i] = hex(rgb(c.L, c.C, c.h)); if (i) { const e = zurueck[i][a][b]; a = b; b = i > 1 ? e : 0; } }
    return o;
  }
  return { oklch, rgb, hex, gipfel, schichten };
})();
