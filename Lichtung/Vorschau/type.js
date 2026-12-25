// Dehnschrift – füllt jedes Rechteck vollständig mit Text.
// Umrisse der variablen Schrift „Anybody“ (SIL OFL 1.1) an drei Breiten, dazwischen wird linear interpoliert.
class Dehnschrift {
  constructor(data) { this.g = data.glyphs; }

  // Gesamtbreite je Schriftbreite (Versalhöhe = 1000), ohne äußere Vor-/Nachbreite
  masse(text) {
    const c = (this._m ||= new Map());
    if (c.has(text)) return c.get(text);
    const w = [0, 0, 0], ab = [];
    for (const ch of text) {
      const g = this.g[ch] || this.g[' '];
      ab.push([...w]);
      for (let k = 0; k < 3; k++) w[k] += g.a[k] * (ch === ' ' ? 1 : 0.985);
    }
    // optische Kante links/rechts
    const lo = [1e9, 1e9, 1e9], hi = [-1e9, -1e9, -1e9];
    [...text].forEach((ch, i) => {
      for (const p of (this.g[ch] || this.g[' ']).p) for (let k = 0; k < 3; k++) {
        const x = ab[i][k] + p[2 * k]; if (x < lo[k]) lo[k] = x; if (x > hi[k]) hi[k] = x;
      }
    });
    const r = { ab, lo, w: hi.map((h, k) => h - lo[k]) };
    c.set(text, r); return r;
  }

  // zeichnet text exakt in das Rechteck x,y,W,H (y = Oberkante)
  pfad(ctx, text, x, y, W, H) {
    if (W <= 0.5 || H <= 0.5 || !text) return;
    const m = this.masse(text), r = (W / H) * 1000;
    let t, s;
    if (r <= m.w[0]) { t = 0; s = W / m.w[0]; }
    else if (r >= m.w[2]) { t = 2; s = W / m.w[2]; }
    else {
      t = r < m.w[1] ? (r - m.w[0]) / (m.w[1] - m.w[0]) : 1 + (r - m.w[1]) / (m.w[2] - m.w[1]);
      s = H / 1000;
    }
    const k = t < 1 ? 0 : 1, f = t - k, a = 2 * k, b = a + 2, sy = H / 1000;
    const lerp = (p, q) => p + (q - p) * f;
    const ox = lerp(m.lo[k], m.lo[k + 1]);
    let i = 0;
    for (const ch of text) {
      const g = this.g[ch] || this.g[' '], off = lerp(m.ab[i][k], m.ab[i][k + 1]) - ox; i++;
      let n = 0; const P = g.p;
      const X = p => x + (off + lerp(p[a], p[b])) * s, Y = p => y + H - lerp(p[a + 1], p[b + 1]) * sy;
      for (const op of g.o) {
        if (op === 'M') { const p = P[n++]; ctx.moveTo(X(p), Y(p)); }
        else if (op === 'L') { const p = P[n++]; ctx.lineTo(X(p), Y(p)); }
        else if (op === 'Q') { const c = P[n++], p = P[n++]; ctx.quadraticCurveTo(X(c), Y(c), X(p), Y(p)); }
        else ctx.closePath();
      }
    }
  }
}
