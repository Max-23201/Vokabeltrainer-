'use strict';
{
// ───────────────────────── Grundlagen ─────────────────────────
const $ = s => document.querySelector(s);
const INK = '#0B0B0C', PAPIER = '#FBFAF7', WEG = '#FF4B2B', LICHT = '#FFF1B8';
const SCHRIFT = '-apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif';
const ruhig = matchMedia('(prefers-reduced-motion:reduce)').matches;
const klemm = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v)), misch = (a, b, t) => a + (b - a) * t;
const glatt = t => (t = klemm(t), t * t * (3 - 2 * t)), jetzt = () => performance.now();

class Feder { // gedämpfte Feder, unterbrechbar
  constructor(x = 0, k = 210, d = 25) { this.x = this.z = x; this.v = 0; this.k = k; this.d = d; }
  setz(x) { this.x = this.z = x; this.v = 0; return this; }
  tick(dt) {
    if (this.ruht) return this.x;
    const n = Math.max(1, Math.ceil(dt / .006)), h = dt / n;
    for (let i = 0; i < n; i++) { this.v += (-this.k * (this.x - this.z) - this.d * this.v) * h; this.x += this.v * h; }
    if (Math.abs(this.x - this.z) < .0006 && Math.abs(this.v) < .004) { this.x = this.z; this.v = 0; }
    return this.x;
  }
  get ruht() { return this.x === this.z && this.v === 0; }
}

const app = $('#app'), cT = $('#type'), x = cT.getContext('2d'), scroll = $('#scroll'), inhalt = $('#inhalt');
const schrift = new Dehnschrift(GLYPHEN);
let staub; try { staub = new Staub($('#gl')); } catch (e) { console.warn(e.message); staub = { ok: false }; }

let W = 393, H = 852, DPR = 2, sT = 0, sB = 0;
const probe = document.createElement('i'); probe.style.cssText = 'position:absolute;visibility:hidden;padding:var(--st) 0 var(--sb)'; app.append(probe);
function messen() {
  W = app.clientWidth; H = app.clientHeight; DPR = Math.min(3, window.devicePixelRatio || 1);
  const c = getComputedStyle(probe); sT = parseFloat(c.paddingTop) || 0; sB = parseFloat(c.paddingBottom) || 0;
  cT.width = Math.round(W * DPR); cT.height = Math.round(H * DPR);
  if (staub.ok) staub.groesse(W, H, Math.min(DPR, 3));
  const hb = balken(); for (const b of ['#bWeg', '#bBleibt', '#bLoeschen', '#bWeiter', '#bPruef']) $(b).style.height = hb + 'px';
  zeilenBauen(false); wecken();
}
const balken = () => Math.round(klemm(H * .128, 88, 112)) + sB;

const mbText = mb => mb < .95 ? (mb ? Math.max(1, Math.round(mb * 1000)) : 0) + ' KB' : mb >= 1000 ? (mb / 1000).toLocaleString('de-DE', { maximumFractionDigits: 1 }) + ' GB' : mb.toLocaleString('de-DE', { maximumFractionDigits: mb < 100 ? 1 : 0 }) + ' MB';
const anzahl = n => n + (n === 1 ? ' Foto' : ' Fotos');
const MON = ['JAN', 'FEB', 'MÄR', 'APR', 'MAI', 'JUN', 'JUL', 'AUG', 'SEP', 'OKT', 'NOV', 'DEZ'];
const datum = new Intl.DateTimeFormat('de-DE', { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' }), uhr = new Intl.DateTimeFormat('de-DE', { hour: '2-digit', minute: '2-digit' }), monatLang = new Intl.DateTimeFormat('de-DE', { month: 'long', year: 'numeric' });

// ───────────────────────── Mediathek ─────────────────────────
let fotos = [], atlas = null, atlasPix = null, stapel = {}, monate = [];
const weg = new Set(), bleibt = new Set(); let gesamtWeg = 0, gesamtMB = 0;
const offen = f => !weg.has(f) && !bleibt.has(f), mbVon = l => [...l].reduce((s, f) => s + f.mb, 0);

function atlasLesen() { // Pixel für Farben, Staub und Umgebungslicht
  const c = document.createElement('canvas'); c.width = atlas.width; c.height = atlas.height;
  const k = c.getContext('2d', { willReadFrequently: true }); k.drawImage(atlas, 0, 0); atlasPix = k.getImageData(0, 0, c.width, c.height);
  if (staub.ok) staub.textur('atlas', atlas);
}
const pixel = (f, u, v) => { const i = ((f.a[1] + Math.min(f.a[3] - 1, v * f.a[3] | 0)) * atlasPix.width + f.a[0] + Math.min(f.a[2] - 1, u * f.a[2] | 0)) * 4, d = atlasPix.data; return [d[i], d[i + 1], d[i + 2]]; };
function probePixel(f) { const o = new Uint8ClampedArray(16 * 20 * 4); let i = 0; for (let v = 0; v < 20; v++) for (let u = 0; u < 16; u++) { const p = pixel(f, (u + .5) / 16, (v + .5) / 20); o[i++] = p[0]; o[i++] = p[1]; o[i++] = p[2]; o[i++] = 255; } return o; }

function ordnen() {
  fotos.sort((a, b) => b.t - a.t);
  const heute = new Date(), gruppen = new Map();
  for (const f of fotos) { const k = f.t.getFullYear() * 12 + f.t.getMonth(); (gruppen.get(k) || gruppen.set(k, []).get(k)).push(f); }
  const gipfel = [...gruppen.values()].map(l => { const p = l.map(probePixel), a = new Uint8ClampedArray(p.length * p[0].length); p.forEach((q, i) => a.set(q, i * q.length)); return Farben.gipfel(a); });
  const farben = Farben.schichten(gipfel);
  monate = [...gruppen.entries()].map(([k, l], i) => ({ key: 'm' + k, label: MON[k % 12] + ' ' + String(Math.floor(k / 12)).slice(2), name: monatLang.format(l[0].t), fotos: l, farbe: farben[i] }));
  const misch = [...fotos]; for (let i = misch.length - 1; i > 0; i--) { const j = Math.random() * (i + 1) | 0; [misch[i], misch[j]] = [misch[j], misch[i]]; }
  const an = fotos.filter(f => f.t.getMonth() === heute.getMonth() && f.t.getDate() === heute.getDate() && f.t.getFullYear() < heute.getFullYear());
  stapel = {
    heute: { key: 'heute', label: 'HEUTE', name: 'An diesem Tag', fotos: an, farbe: INK, invers: true },
    neu: { key: 'neu', label: 'NEU', name: 'Zuletzt', fotos: fotos.slice(0, 6), farbe: INK, invers: true },
    zufall: { key: 'zufall', label: 'ZUFALL', name: 'Zufällige Auswahl', fotos: misch.slice(0, 10), farbe: INK, invers: true },
    screens: { key: 'screens', label: 'SCREENS', name: 'Screenshots', fotos: fotos.filter(f => f.h / f.w > 1.9), farbe: INK, invers: true },
  };
}

// ───────────────────────── Startseite: Schichten ─────────────────────────
let zeilen = [], auf = null, schirm = 'start', wabbel = new Feder(0, 120, 11), wabbelZiel = 0, scrollAlt = 0, druck = null, pruefBand = new Feder(0, 190, 23);
const wippe = new Feder(0, 260, 19), wippeAuf = new Feder(0, 170, 22);

function zeilenBauen(animiert = true, verzug = 0) {
  const alt = new Map(zeilen.map(z => [z.key, z.hf])), leer = !fotos.length, max = Math.max(1, ...monate.map(m => mbVon(m.fotos)));
  const neu = [{ key: 'marke', h: sT + klemm(H * .135, 96, 124), zellen: [{ art: 'marke', label: 'LICHTUNG', farbe: PAPIER }] }];
  if (leer) { // Start: noch keine Fotos ausgewählt
    const h = Math.max(110, (H - neu[0].h) / 3);
    for (const [label, farbe, links, rechts] of [['DEINE', '#FFC53D', 'Fotos aus deiner Mediathek auswählen', ''], ['FOTOS', '#FF4B2B', 'Sie bleiben auf deinem Gerät', ''], ['WÄHLEN', '#4AA8FF', 'Vorschau im Browser', 'löscht nichts']]) neu.push({ key: 'wahl' + label, h, zellen: [{ art: 'eigene', name: 'Eigene Fotos auswählen', label, farbe, links, rechts }] });
  }
  const k = [stapel.heute, stapel.neu].filter(s => s?.fotos.length), k2 = [stapel.zufall, stapel.screens].filter(s => s?.fotos.length);
  for (const g of [k, k2]) if (g.length) neu.push({ key: g[0].key, h: klemm(H * .105, 84, 96), zellen: g });
  for (const m of monate) neu.push({ key: m.key, h: m.fotos.every(f => !offen(f)) ? 58 : 72 + 128 * Math.sqrt(mbVon(m.fotos) / max), zellen: [m] });
  if (!leer) neu.push({ key: 'eigene', h: 118, zellen: [{ art: 'eigene', name: 'Andere Fotos auswählen', label: 'ANDERE', farbe: PAPIER, links: 'Andere Fotos auswählen', rechts: 'löscht nichts' }] });
  for (const z of neu) { z.hf = alt.get(z.key) || new Feder(animiert ? 0 : z.h, 150, 17); z.ziel = z.h; if (!animiert) z.hf.setz(z.h); }
  if (animiert) neu.forEach((z, i) => { if (verzug) { z.hf.setz(0); z.los = jetzt() + 80 + i * verzug; } else z.hf.z = z.h; });
  zeilen = neu; hoeheSetzen(); knoepfe();
}
function hoeheSetzen() { inhalt.style.height = zeilen.reduce((s, z) => s + z.ziel, 0) + (weg.size ? balken() - sB * .4 : sB) + 'px'; }
function knoepfe() { // unsichtbare, aber fokussier- und vorlesbare Knöpfe
  inhalt.textContent = ''; let y = 0;
  for (const z of zeilen) { z.zellen.forEach((c, i) => { if (c.art === 'marke') return; const b = document.createElement('button'), n = c.fotos?.filter(offen).length; b.textContent = c.art === 'eigene' ? c.name : c.fotos ? `${c.name}: ${anzahl(c.fotos.length)}, ${mbText(mbVon(c.fotos))}, ${n ? n + ' offen' : 'sortiert'}` : c.label; b.style.cssText = `top:${y}px;left:${i / z.zellen.length * 100}%;width:${100 / z.zellen.length}%;height:${z.ziel}px`; b.onclick = e => { e.stopPropagation(); oeffnen(c); }; inhalt.append(b); }); y += z.ziel; }
}

// Linse: Inhalt liegt wie auf einer Trommel, zum Rand hin werden Bänder flacher und Buchstaben breiter
function linse(y, kO, kU) {
  const R = H * .60, k = ruhig ? 0 : y < 0 ? kO : kU; let v = y + (R * Math.sin(klemm(y / R, -1.5708, 1.5708)) - y) * k;
  if (Math.abs(v) < H / 2) v += wabbel.x * Math.cos(Math.PI * v / H); return v + H / 2;
}
function rechtecke() {
  const st = scroll.scrollTop, s = Math.max(0, st), zug = Math.max(0, -st), rest = Math.max(0, scroll.scrollHeight - scroll.clientHeight - s), kO = glatt(s / 170), kU = glatt(rest / 170), r = []; let c = 0;
  for (const z of zeilen) { let h = z.hf.x; if (z.key === 'marke') h += zug; if (druck?.zeile === z) h += druck.f.x * 16; const a = linse(c - s - H / 2, kO, kU); c += h; r.push([a, linse(c - s - H / 2, kO, kU)]); }
  return r;
}

const krumen = document.createElement('canvas'); { // Staubkante für sortierte Anteile
  krumen.width = 40; krumen.height = 170; const k = krumen.getContext('2d'); k.fillStyle = PAPIER;
  for (let j = 0; j < 170; j++) for (let i = 0; i < 40; i++) { const g = 1 - i / 39 + .16 * Math.sin(j * .21) + .1 * Math.sin(j * .067 + 1); if (Math.random() < g * g * 1.02) k.fillRect(i, j, 1, 1); }
}
const infoText = (t, px, y, rechts, farbe, a, gr = 13) => { if (a <= .01) return; x.globalAlpha = a; x.fillStyle = farbe; x.font = `650 ${gr}px ${SCHRIFT}`; x.textAlign = rechts ? 'right' : 'left'; x.textBaseline = 'alphabetic'; x.fillText(t, px, y); x.globalAlpha = 1; };

function zelle(c, x0, y0, x1, y1, o = {}) {
  const w = x1 - x0, h = y1 - y0; if (h < .4 || w < .4 || y1 < -2 || y0 > H + 2) return;
  x.fillStyle = c.farbe; x.fillRect(x0, y0, w + .6, h + .6);
  const ink = c.invers ? PAPIER : INK, n = c.fotos?.length || 0, off = c.fotos ? c.fotos.filter(offen).length : 0, fort = n ? 1 - off / n : 0, zu = glatt((o.k || 0) * 2.2);
  if (fort > 0 && !c.invers) { // Lichtung: sortierter Anteil wird hell
    x.globalAlpha = 1 - zu; const b = 46, xe = x0 + fort * (w + (fort < 1 ? 0 : b)); x.fillStyle = PAPIER; x.fillRect(x0, y0, Math.max(0, xe - x0 - (fort < 1 ? b * .5 : 0)), h + .6);
    if (fort < 1) { x.save(); x.beginPath(); x.rect(x0, y0, w, h + .6); x.clip(); x.imageSmoothingEnabled = false; const hh = Math.max(h, 1), skal = b / 40; for (let yy = 0; yy < hh; yy += 170 * skal) x.drawImage(krumen, xe - b * .5, y0 + yy, b, 170 * skal); x.imageSmoothingEnabled = true; x.restore(); }
    x.globalAlpha = 1;
  }
  const padX = Math.min(14, w * .06), padY = misch(2, 11, glatt((h - 14) / 60)), fertig = n && !off, mitInfo = glatt((h - 60) / 20) * (1 - zu), infoA = glatt((mitInfo - .62) / .38);
  const ih = mitInfo * 19, ty = y0 + padY + ih, th = h - 2 * padY - ih;
  if (infoA > .01) {
    const y = y0 + padY + 10.5; let l = '', r = '';
    if (c.art === 'marke') { if (fotos.length) { l = anzahl(fotos.length); r = mbText(mbVon(fotos)); } }
    else if (c.art === 'eigene') { l = c.links; r = c.rechts; }
    else { l = fertig ? 'Sortiert' : off < n ? `${off} von ${n} offen` : anzahl(n); r = w > 220 ? mbText(mbVon(c.fotos)) : ''; }
    const yy = c.art === 'marke' ? y + sT * (1 - klemm((o.st || 0) / 60)) : y; infoText(l, x0 + padX + 1, yy, false, ink, infoA * (fertig ? .6 : 1)); infoText(r, x1 - padX - 1, yy, true, ink, infoA * (fertig ? .6 : 1));
  }
  const extra = c.art === 'marke' ? sT * mitInfo * (1 - klemm((o.st || 0) / 60)) : 0;
  if (th - extra > 1) {
    x.beginPath(); schrift.pfad(x, c.label, x0 + padX, ty + extra, w - 2 * padX, th - extra);
    x.fillStyle = ink; x.globalAlpha = c.invers ? 1 - (o.flut || 0) : fertig && !o.k ? .22 : 1; x.fill(); x.globalAlpha = 1;
    if (o.flut > 0 && !c.invers) { x.save(); x.beginPath(); x.rect(x0, y0, w, h); x.clip(); x.beginPath(); schrift.pfad(x, c.label, x0 + padX, ty, w - 2 * padX, th); x.strokeStyle = INK; x.lineJoin = 'round'; x.lineWidth = o.flut * o.flut * W * .62; x.stroke(); x.restore(); if (o.flut >= .995) { x.fillStyle = INK; x.fillRect(x0, y0, w, h); } }
  }
}

function startMalen() {
  const st = scroll.scrollTop, R = rechtecke(); let iA = -1; if (auf) iA = zeilen.indexOf(auf.zeile);
  let oben = 0, unten = 0, a0, a1; if (iA >= 0) { const [y0, y1] = R[iA], k = auf.k.x; a0 = misch(y0, 0, k); a1 = misch(y1, H, k); oben = a0 - y0; unten = a1 - y1; }
  zeilen.forEach((z, i) => {
    if (i === iA) return; const [y0, y1] = R[i], d = iA < 0 ? 0 : i < iA ? oben : unten, n = z.zellen.length;
    z.zellen.forEach((c, j) => zelle(c, W * j / n, y0 + d, W * (j + 1) / n, y1 + d, { st }));
    if (n > 1) { x.fillStyle = PAPIER; for (let j = 1; j < n; j++) x.fillRect(W * j / n - .75, y0 + d, 1.5, y1 - y0); }
    if (z.zellen[0].farbe === INK && y1 + d > 0) { x.fillStyle = PAPIER; x.fillRect(0, y1 + d - .75, W, 1.5); }
    else if (z.zellen[0].fotos && z.zellen[0].fotos.every(f => !offen(f))) { x.fillStyle = 'rgba(11,11,12,.14)'; x.fillRect(0, y1 + d - 1, W, 1); }
  });
  const letzte = R[R.length - 1][1] + unten; if (letzte < H) { x.fillStyle = PAPIER; x.fillRect(0, letzte, W, H - letzte + 1); }
  if (iA >= 0) { const z = auf.zeile, n = z.zellen.length, k = auf.k.x; z.zellen.forEach((c, j) => { const x0 = W * j / n, x1 = W * (j + 1) / n, jA = auf.j, q0 = W * jA / n, q1 = W * (jA + 1) / n, o0 = misch(q0, 0, k), o1 = misch(q1, W, k); if (j === jA) return; const d = j < jA ? o0 - q0 : o1 - q1; zelle(c, x0 + d, a0, x1 + d, a1, { k }); }); const j = auf.j; zelle(auf.c, misch(W * j / n, 0, k), a0, misch(W * (j + 1) / n, W, k), a1, { k, flut: auf.flut }); }
}

function bandUnten(y, text, farbe, links, rechts, ink = INK) { // vollflächiger Knopf am unteren Rand
  const hb = balken(); x.fillStyle = farbe; x.fillRect(0, y, W, hb + 40); infoText(links, 15, y + 21, false, ink, 1); infoText(rechts, W - 15, y + 21, true, ink, 1);
  x.beginPath(); schrift.pfad(x, text, 14, y + 30, W - 28, hb - sB - 30 - 11); x.fillStyle = ink; x.fill();
}
function wippeMalen() { // WEG | BLEIBT – die Trennung folgt dem Finger
  if (wippeAuf.x < .002) return; const hb = balken(), y = H - hb * wippeAuf.x, d = klemm(wippe.x, -1.2, 1.2), xm = W * klemm(.5 - d * .42, 0, 1), h = hb + 60;
  x.fillStyle = WEG; x.fillRect(0, y, xm, h); x.fillStyle = LICHT; x.fillRect(xm, y, W - xm, h);
  const th = hb - sB - 30 - 11, a = glatt((xm - 74) / 40), b = glatt((W - xm - 74) / 40); x.fillStyle = INK;
  x.save(); x.beginPath(); x.rect(0, y, xm, h); x.clip(); infoText(weg.size ? `${weg.size}, ${mbText(mbVon(weg))}` : 'Links', 15, y + 21, false, INK, a); x.restore();
  infoText(sitzung ? (sitzung.bleibt || 'Rechts') + '' : '', W - 15, y + 21, true, INK, b);
  const p = Math.min(14, xm * .1), q = Math.min(14, (W - xm) * .1); x.beginPath(); schrift.pfad(x, 'WEG', p, y + 30, xm - 2 * p, th); schrift.pfad(x, 'BLEIBT', xm + q, y + 30, W - xm - 2 * q, th); x.fillStyle = INK; x.fill();
}

// ───────────────────────── Bühne: Wischen ─────────────────────────
let sitzung = null, karten = [], flug = [], ein = new Feder(0, 120, 17), lichtR = new Feder(0, 90, 13), lichtL = new Feder(0, 90, 14), motten = [], zieh = null, vorfuehrung = null, gesehen = false;

function mass(f) { const o = sT + 66, u = H - balken() - 16, mw = W - 28, mh = u - o, s = Math.min(mw / f.w, mh / f.h); return { w: f.w * s, h: f.h * s, x: W / 2, y: o + mh / 2 }; }
function laden(f) {
  if (f.tex || !staub.ok) return; f.tex = 'lädt';
  f.quelle().then(b => { staub.textur(f.id, b); b.close?.(); f.tex = 'da'; wecken(); }).catch(() => { f.tex = null; });
}
const karteNeu = f => ({ f, auf: new Feder(0, 170, 19), x: new Feder(0, 230, 24), y: new Feder(0, 230, 24), P: 0, saat: Math.random() * 40, griff: 1 });
function nachladen() {
  const s = sitzung; if (!s) return;
  while (karten.length < 3 && s.i + karten.length < s.liste.length) karten.push(karteNeu(s.liste[s.i + karten.length]));
  for (let i = s.i - 2; i < s.i + 5; i++) if (s.liste[i]) laden(s.liste[i]);
  s.liste.forEach((f, i) => { if (f.tex === 'da' && (i < s.i - 4 || i > s.i + 6)) { staub.vergiss(f.id); f.tex = null; } });
  if (karten[0]) karten[0].auf.z = 1; kopfzeile(); umgebung(karten[0]?.f);
}
function kopfzeile() {
  const s = sitzung, k = karten[0]; $('#undo').disabled = !s?.verlauf.length; if (!s) return;
  $('#titel b').textContent = k ? `${datum.format(k.f.t)}, ${uhr.format(k.f.t)}` : s.c.name;
  $('#titel span').textContent = k ? `${mbText(k.f.mb)}, Foto ${s.i + 1} von ${s.liste.length}` : 'Alles sortiert';
}
let umgI = 0; function umgebung(f) {
  const cs = document.querySelectorAll('#umgebung canvas'); if (!f) { cs.forEach(c => c.classList.remove('an')); return; }
  umgI ^= 1; const c = cs[umgI]; c.width = 18; c.height = 32; c.getContext('2d').drawImage(atlas, ...f.a, 0, 0, 18, 32); c.classList.add('an'); cs[umgI ^ 1].classList.remove('an');
}

function oeffnen(c, zeile) {
  if (schirm !== 'start' || auf || !c) return;
  if (c.art === 'marke') return; if (c.art === 'eigene') { $('#datei').click(); return; }
  const liste = c.fotos.filter(offen); if (!liste.length) { const w = c.fotos.filter(f => weg.has(f)); if (w.length) return pruefen(); return melden(`${c.name} ist sortiert`); }
  zeile ||= zeilen.find(z => z.zellen.includes(c)); auf = { zeile, c, j: zeile.zellen.indexOf(c), k: new Feder(0, 150, 21), flut: 0, t0: jetzt(), richtung: 1 }; auf.k.z = 1;
  sitzung = { c, liste, i: 0, verlauf: [], bleibt: 0 }; liste.slice(0, 3).forEach(laden); wecken(3000);
}
function buehneAuf() {
  schirm = 'buehne'; scroll.style.display = 'none'; $('#sicht').hidden = false; requestAnimationFrame(() => $('#sicht').classList.add('an'));
  karten = []; flug = []; nachladen(); karten.forEach((k, i) => k.auf.setz(i ? 0 : 1)); ein.setz(0); ein.z = 1; wippeAuf.z = 1; wippe.setz(0);
  if (!gesehen && !ruhig) setTimeout(() => { if (schirm === 'buehne' && !zieh && karten[0] && !sitzung.verlauf.length) vorfuehrung = jetzt(); }, 950); gesehen = true; wecken(2000);
}
function buehneZu(nach) {
  if (schirm !== 'buehne') return; schirm = 'zurueck'; $('#sicht').classList.remove('an'); wippeAuf.z = 0; vorfuehrung = null; zieh = null; ein.z = 0; ein.v = -3; umgebung(null); wecken(2500);
  setTimeout(() => { $('#sicht').hidden = true; karten = []; flug = []; if (nach === 'pruefen') { auf = null; pruefen(); return; }
    for (const z of zeilen) z.h = 0; const alt = auf; zeilenBauen(true); if (alt) { alt.zeile = zeilen.find(z => z.key === alt.zeile.key) || alt.zeile; alt.zeile.hf.setz(alt.zeile.ziel); alt.richtung = -1; alt.t0 = jetzt(); auf = alt; } else schirm = 'start'; }, 300);
}

function entscheiden(r, vx = 0) { // r: -1 weg, +1 bleibt
  const k = karten.shift(); if (!k) return; const f = k.f, s = sitzung; vorfuehrung = null;
  (r < 0 ? weg : bleibt).add(f); if (r > 0) s.bleibt++; s.verlauf.push({ f, r }); s.i++;
  k.r = r; k.v = vx; k.t0 = jetzt(); flug.push(k); wippe.z = r * 1.2; setTimeout(() => { if (!zieh) wippe.z = 0; }, 150);
  if (r > 0) { lichtR.v += 5.5; k.x.z = W * 1.5; k.x.k = 60; k.x.d = 13; k.x.v = Math.max(vx, 700); } else { lichtL.v += 3; motteNeu(k); }
  navigator.vibrate?.(r < 0 ? 14 : 8); nachladen(); wecken(2500);
  if (!karten.length) { const ss = s; setTimeout(() => { if (schirm === 'buehne' && sitzung === ss && !karten.length) fertig(); }, r < 0 ? 1050 : 650); }
}
function fertig() { if (weg.size) buehneZu('pruefen'); else { const n = sitzung.c.name; buehneZu(); setTimeout(() => melden(`${n} ist sortiert`), 700); } }
function undo() {
  const s = sitzung, h = s?.verlauf.pop(); if (!h || schirm !== 'buehne') return; vorfuehrung = null;
  flug = flug.filter(k => k.f !== h.f); (h.r < 0 ? weg : bleibt).delete(h.f); if (h.r > 0) s.bleibt--; s.i--; motten = motten.filter(m => m.f !== h.f); mottenSenden();
  karten.forEach(k => { k.auf.z = 0; k.x.z = 0; }); const k = karteNeu(h.f); k.auf.setz(1); laden(h.f);
  if (h.r < 0) { k.heil = jetzt(); k.P = 1; k.x.setz(-70); k.x.z = 0; k.x.k = 60; k.x.d = 15; } else { k.x.setz(W * 1.4); k.x.z = 0; k.x.k = 120; k.x.d = 18; }
  karten.unshift(k); if (karten.length > 3) karten.pop(); wippe.v = h.r * -5; kopfzeile(); umgebung(h.f); wecken(2000);
}
function motteNeu(k) { const m = mass(k.f), t = jetzt() / 1000; for (let i = 0; i < 9; i++) { const u = Math.random(), v = Math.random(), p = pixel(k.f, u, v).map(c => (c / 255) ** .9); motten.push({ k: k.f, f: p, x: m.x + (u - .5) * m.w * .9, y: m.y + (v - .5) * m.h, s: Math.random(), t }); } if (motten.length > 420) motten.splice(0, motten.length - 420); mottenSenden(); }
function mottenSenden() { if (staub.ok) staub.mottenSetzen(motten.map(m => ({ ...m, f: m.f }))); }

const wisch = $('#wisch');
wisch.addEventListener('pointerdown', e => {
  const k = karten[0]; if (schirm !== 'buehne' || !k || zieh || (k.heil && k.P > .2)) return; vorfuehrung = null; try { wisch.setPointerCapture(e.pointerId); } catch { }
  const m = mass(k.f); k.griff = e.offsetY > m.y + m.h * .18 ? -1 : 1; k.heil = null; zieh = { id: e.pointerId, x: e.clientX - k.x.x, y: e.clientY - k.y.x, k, s: [[e.timeStamp, e.clientX]] }; wecken(900);
});
wisch.addEventListener('pointermove', e => { if (!zieh || e.pointerId !== zieh.id) return; const k = zieh.k; k.x.setz(e.clientX - zieh.x); k.y.setz((e.clientY - zieh.y) * .55); zieh.s.push([e.timeStamp, e.clientX]); if (zieh.s.length > 6) zieh.s.shift(); wecken(900); });
const los = e => {
  if (!zieh || e.pointerId !== zieh.id) return; const k = zieh.k, a = zieh.s[0], b = zieh.s[zieh.s.length - 1], v = (b[1] - a[1]) / Math.max(8, b[0] - a[0]) * 1000, dx = k.x.x; zieh = null;
  const r = Math.abs(dx) > W * .27 && dx * v > -200 * Math.abs(dx) / W ? Math.sign(dx) : Math.abs(v) > 520 && dx * v > 0 && Math.abs(dx) > 18 ? Math.sign(v) : 0;
  if (r && e.type !== 'pointercancel') entscheiden(r, v); else { k.x.k = 230; k.x.d = 21; k.x.z = 0; k.x.v = v * .4; k.y.z = 0; } wecken(1500);
};
wisch.addEventListener('pointerup', los); wisch.addEventListener('pointercancel', los);
function tippen(r) { // Knopf: kurz anziehen, dann entscheiden
  const k = karten[0]; if (schirm !== 'buehne' || !k || k.tipp || zieh || (k.heil && k.P > .2)) return; vorfuehrung = null; k.heil = null; k.tipp = { r, t0: jetzt() }; wecken(2500);
}

const zugP = d => d >= 0 ? 0 : glatt((-d - .10) / 1.15) * .50;
function buehneTick(dt, t) {
  let zR = 0, zL = 0; const k = karten[0], nn = jetzt(); ein.tick(dt);
  if (k?.tipp) { const q = klemm((nn - k.tipp.t0) / 230); k.x.setz(k.tipp.r * W * .30 * (q * q * (3 - 2 * q))); if (q >= 1) { const r = k.tipp.r; k.tipp = null; entscheiden(r, r * 500); } }
  if (vorfuehrung && k) { const q = (nn - vorfuehrung) / 1000; const w = q < 1.35 ? -.29 * Math.pow(Math.sin(klemm(q / 1.35) * Math.PI), 1.3) : q < 2.6 ? .27 * Math.pow(Math.sin(klemm((q - 1.35) / 1.25) * Math.PI), 1.3) : 0; k.x.setz(w * W); if (q > 2.6) vorfuehrung = null; }
  for (const c of karten) { c.auf.tick(dt); c.x.tick(dt); c.y.tick(dt); if (c.heil) { const q = klemm((nn - c.heil) / 950); c.P = 1 - (q < .5 ? 2 * q * q : 1 - (-2 * q + 2) ** 2 / 2); if (q >= 1) { c.heil = null; c.P = 0; } } }
  if (k && !k.heil) { const d = k.x.x / (W * .32); k.P = ruhig ? 0 : zugP(d); if (zieh || vorfuehrung || k.tipp) { wippe.x = misch(wippe.x, klemm(d, -1, 1), 1 - Math.exp(-dt * 26)); wippe.v = 0; wippe.z = wippe.x; } else if (wippe.z !== 0 && Math.abs(wippe.z) < 1.15) wippe.z = 0; zR = klemm(d, 0, 1); zL = klemm(-d, 0, 1); }
  lichtR.z = zR; lichtL.z = zL; lichtR.tick(dt); lichtL.tick(dt); if (lichtR.x < 0) lichtR.x = 0; if (lichtL.x < 0) lichtL.x = 0;
  flug = flug.filter(c => { const q = (nn - c.t0) / 1000; if (c.r > 0) { c.x.tick(dt); return c.x.x < W * 1.38; } c.v *= Math.exp(-dt * 7); c.x.x += klemm(c.v, -900, 0) * dt * .35; c.y.tick(dt); c.P = Math.max(c.P, 0) + dt * (.62 + .5 * q); return c.P < 1; });
}
function karteMalen(k, t, o = {}) {
  const m = mass(k.f), a = klemm(k.auf.x, 0, 1.06), dx = k.x.x, d = dx / W, da = k.f.tex === 'da', dreh = d * .24 * k.griff, e = 1 - ein.x, unten = e * H * .42 * (flug.includes(k) ? 0 : 1);
  staub.karte({ bild: da ? k.f.id : 'atlas', uv: da ? undefined : [k.f.a[0] / atlas.width, k.f.a[1] / atlas.height, k.f.a[2] / atlas.width, k.f.a[3] / atlas.height], x: m.x, y: m.y + (1 - a) * 16 + unten, w: m.w, h: m.h, r: 26, s: (.925 + .075 * a) * (1 - .18 * e), dx, dy: k.y.x, rz: dreh - e * .10, ry: d * .5, rx: -k.y.x / H * .5 - e * .5, P: ruhig ? 0 : k.P, a: (ruhig && k.r < 0 ? 1 - k.P : 1) * glatt(ein.x * 2.2), t, saat: k.saat, hell: misch(.34, 1, klemm(a)), licht: klemm(d * 3.1), glanz: 1.35 - d * 2.1, ...o });
}
function buehneMalen(t) {
  staub.beginn(); staub.licht(lichtR.x * .95, lichtL.x, t); staub.mottenMalen(t, lichtR.x);
  const k = karten[0], vor = k ? klemm(Math.abs(k.x.x) / (W * .5)) * .55 : 0;
  for (let i = karten.length - 1; i >= 0; i--) { const c = karten[i]; if (i > 1 && !flug.length) continue; const m = c.auf.x; if (i === 1 && !karten[0].heil) c.auf.x = Math.max(c.auf.x, vor); karteMalen(c, t); c.auf.x = i === 1 ? Math.min(c.auf.x, Math.max(m, vor)) : m; }
  for (const c of flug) karteMalen(c, t);
  staub.licht(lichtR.x * .16, 0, t);
}

// ───────────────────────── Prüfen ─────────────────────────
const KZ = 26, krumOrd = new Float32Array(KZ * KZ); for (let j = 0; j < KZ; j++) for (let i = 0; i < KZ; i++) { const u = (i + .5) / KZ, v = (j + .5) / KZ, r = Math.min(1 - u, (1 - v) * 1.3); krumOrd[j * KZ + i] = r * 1.15 + .16 * Math.sin(i * .9 + j * .5) * .5 + Math.random() * .34; }
function thumb(c, f, p) {
  const g = c.width, k = c.getContext('2d'), s = Math.min(f.a[2], f.a[3]); k.globalCompositeOperation = 'source-over'; k.clearRect(0, 0, g, g); k.imageSmoothingQuality = 'high'; k.drawImage(atlas, f.a[0] + (f.a[2] - s) / 2, f.a[1] + (f.a[3] - s) * .42, s, s, 0, 0, g, g);
  if (p > 0) { k.globalCompositeOperation = 'destination-out'; const z = g / KZ; for (let j = 0; j < KZ; j++) for (let i = 0; i < KZ; i++) if (krumOrd[j * KZ + i] < p) k.fillRect(i * z, j * z, z + .6, z + .6); }
}
let pListe = [];
function pruefen() {
  schirm = 'pruefen'; scroll.style.display = 'none'; auf = null; pruefBand.setz(0); pListe = [...weg].sort((a, b) => b.t - a.t).map(f => ({ f, weg: true })); $('#pruefen').hidden = false; const r = $('#raster'); r.textContent = ''; r.scrollTop = 0;
  pListe.forEach((e, i) => {
    const b = document.createElement('button'), c = document.createElement('canvas'), s = document.createElement('span'); c.width = c.height = 264; s.textContent = 'Bleibt'; b.className = 'weg'; b.style.animationDelay = Math.min(i, 24) * 26 + 'ms'; b.setAttribute('aria-pressed', 'true'); b.setAttribute('aria-label', 'Foto vom ' + datum.format(e.f.t) + ' löschen'); thumb(c, e.f, .30); b.append(c, s); e.b = b;
    b.onclick = () => { e.weg = !e.weg; b.classList.toggle('weg', e.weg); b.setAttribute('aria-pressed', e.weg); (e.weg ? weg : bleibt).add(e.f); (e.weg ? bleibt : weg).delete(e.f); c.style.transform = 'scale(.94)'; setTimeout(() => c.style.transform = '', 90); const t0 = jetzt(), von = e.weg ? 0 : .30, nach = e.weg ? .30 : 0; (function a() { const q = klemm((jetzt() - t0) / 380); thumb(c, e.f, misch(von, nach, glatt(q))); if (q < 1) requestAnimationFrame(a); })(); pKopf(); };
    r.append(b);
  }); pKopf(); wecken(1200);
}
function pKopf() { $('#pTitel b').textContent = weg.size ? `${anzahl(weg.size)}, ${mbText(mbVon(weg))}` : 'Nichts markiert'; $('#bLoeschen').disabled = !weg.size; wecken(500); }
function pruefenZu() { $('#pruefen').hidden = true; schirm = 'start'; auf = null; sitzung = null; scroll.style.display = ''; zeilenBauen(true, 26); wecken(2500); }

// ───────────────────────── Finale: Staub wird Platz ─────────────────────────
let fin = null; const finger = new Float32Array(18), fingerF = Array.from({ length: 6 }, () => new Feder(0, 26, 7)); let fingerI = 0, fingerP = [0, 0];
function fragen() {
  if (!weg.size) return; $('#fT').textContent = `${anzahl(weg.size)} löschen?`; $('#fB').textContent = 'Im Browser passiert deinen Fotos nichts, das darf nur die iPhone-App. Dort fragt hier iOS nach, danach liegen sie 30 Tage in „Zuletzt gelöscht“.'; $('#frage').hidden = false; $('#fNein').focus({ preventScroll: true });
}
function zahlPunkte(oben, unten, n) { // zufällige Punkte innerhalb der Ziffern
  const c = document.createElement('canvas'); c.width = Math.ceil(W); c.height = Math.ceil(H); const k = c.getContext('2d', { willReadFrequently: true }); k.beginPath(); const [a, b] = oben;
  schrift.pfad(k, a, 18, unten.y0, W - 36, unten.h1); schrift.pfad(k, b, 18, unten.y0 + unten.h1 + unten.luft, W - 36, unten.h2); k.fill();
  const d = k.getImageData(0, 0, c.width, c.height).data, l = []; for (let i = 3, q = 0; i < d.length; i += 4, q++) if (d[i] > 120) l.push(q); const o = new Float32Array(n * 2); for (let i = 0; i < n; i++) { const q = l[(i * 7919 + (Math.random() * 13 | 0)) % l.length]; o[i * 2] = q % c.width + Math.random(); o[i * 2 + 1] = (q / c.width | 0) + Math.random(); } return o;
}
function finale() {
  $('#frage').hidden = true; const mb = mbVon(weg), n = weg.size, N = staub.ok ? Math.round(klemm(W * H * .125, 26000, 46000)) : 0, R = app.getBoundingClientRect(), sk = R.width / W, sicht = pListe.filter(e => e.weg).map(e => { const r = e.b.getBoundingClientRect(); return { f: e.f, x: (r.left - R.left) / sk, y: (r.top - R.top) / sk, w: r.width / sk }; }), an = sicht.filter(r => r.y > -r.w && r.y < H), quelle = an.length ? an : sicht;
  const text = mbText(mb).split(' '), hoch = { y0: Math.round(sT + H * .10), h1: Math.round(H * .27), h2: Math.round(H * .125), luft: text[0].includes(',') ? Math.round(H * .27 * .215) : 12 };
  if (staub.ok) {
    const ziel = zahlPunkte(text, hoch, N), D = new Float32Array(N * 11);
    for (let i = 0; i < N; i++) { const q = quelle[i % quelle.length], u = Math.random(), v = Math.random(), a = q.f.a, s = Math.min(a[2], a[3]); let p = pixel(q.f, ((a[2] - s) / 2 + u * s) / a[2], ((a[3] - s) * .42 + v * s) / a[3]).map(c => c / 255); const L = .3 * p[0] + .59 * p[1] + .11 * p[2], g = L > .62 ? .62 / L : 1; p = p.map(c => klemm((L + (c - L) * 1.35) * g)); D.set([q.x + u * q.w, q.y + v * q.w, ziel[i * 2], ziel[i * 2 + 1], ...p, Math.random(), Math.random(), Math.random(), Math.random()], i * 11); }
    staub.punkteSetzen(D, N);
  }
  gesamtWeg += n; gesamtMB += mb; fin = { t0: jetzt(), hoch, text, band: new Feder(0, 150, 20), korn: Math.sqrt(W * H / 335000) * 2.5 }; schirm = 'finale'; motten = []; mottenSenden();
  $('#pruefen').hidden = true; $('#finale').hidden = false; const ft = $('#fText'); ft.classList.remove('an'); ft.style.top = hoch.y0 + hoch.h1 + hoch.h2 + hoch.luft + 22 + 'px';
  ft.children[1].textContent = `${anzahl(n)} losgelassen. ${gesamtWeg > n ? `Insgesamt sind es jetzt ${gesamtWeg} mit ${mbText(gesamtMB)}.` : ruhig ? '' : 'Fahr mit dem Finger durch die Zahl.'}`; ft.children[2].textContent = 'Das war nur die Vorschau: Deine Fotos sind alle noch da. Wirklich löschen kann die iPhone-App.';
  navigator.vibrate?.([12, 40, 12, 40, 30]); setTimeout(() => ft.classList.add('an'), ruhig ? 100 : 2500); setTimeout(() => { if (fin) fin.band.z = 1; }, ruhig ? 200 : 3100); wecken(5000);
}
function finaleMalen(t) {
  const q = (jetzt() - fin.t0) / 1000, g = ruhig ? 1 : glatt((q - .25) / 1.5), r = Math.hypot(W, H) * 1.15 * g * g; x.fillStyle = INK; x.fillRect(0, 0, W, H);
  if (r > 0) { const v = x.createRadialGradient(W * .5, H * .36, r * .45, W * .5, H * .36, r); v.addColorStop(0, PAPIER); v.addColorStop(.55, '#FFF6D2'); v.addColorStop(1, 'rgba(255,241,184,0)'); x.fillStyle = v; x.fillRect(0, 0, W, H); if (g >= 1) { x.fillStyle = PAPIER; x.fillRect(0, 0, W, H); } }
  if (!staub.ok || ruhig) { const h = fin.hoch; x.beginPath(); schrift.pfad(x, fin.text[0], 18, h.y0, W - 36, h.h1); schrift.pfad(x, fin.text[1], 18, h.y0 + h.h1 + h.luft, W - 36, h.h2); x.fillStyle = INK; x.fill(); }
  if (fin.band.x > .002) bandUnten(H - balken() * fin.band.x, 'WEITER', LICHT, '', '');
  if (staub.ok) { staub.beginn(); if (!ruhig) { fingerF.forEach((f, i) => finger[i * 3 + 2] = f.x); staub.punkte(q, fin.korn, 1.15, finger); } }
}
function finaleZu() {
  if (schirm !== 'finale') return; weg.forEach(f => { fotos = fotos.filter(q => q !== f); if (f.tex === 'da') staub.vergiss(f.id); }); weg.clear(); sitzung = null; $('#gl').style.cssText = 'transition:opacity .35s;opacity:0'; $('#fText').classList.remove('an'); fin.band.z = 0; wecken(3000);
  setTimeout(() => { fin = null; $('#finale').hidden = true; staub.ok && staub.beginn(); $('#gl').style.cssText = ''; schirm = 'start'; scroll.style.display = ''; scroll.scrollTop = 0; const l = new Map(monate.map(m => [m.key, m.farbe])); ordnen(); monate.forEach(m => m.farbe = l.get(m.key) || m.farbe); zeilenBauen(true, 34); wecken(3000); }, 380);
}
const fz = $('#finale'); const wirbeln = e => { if (e.target.closest('button')) return; const r = app.getBoundingClientRect(), k = r.width / W, a = (e.clientX - r.left) / k, b = (e.clientY - r.top) / k; if (e.type === 'pointerdown' || Math.hypot(a - fingerP[0], b - fingerP[1]) > 14) { fingerI = (fingerI + 1) % 6; finger[fingerI * 3] = a; finger[fingerI * 3 + 1] = b; fingerF[fingerI].x = Math.max(fingerF[fingerI].x, .2); fingerF[fingerI].v = 9; fingerP = [a, b]; wecken(1800); } };
fz.addEventListener('pointerdown', wirbeln); fz.addEventListener('pointermove', e => { if (e.pointerType === 'mouse' || e.buttons) wirbeln(e); });

// ───────────────────────── Takt ─────────────────────────
let wachBis = 0, letzt = 0, meldT = 0; function wecken(ms = 700) { wachBis = Math.max(wachBis, jetzt() + ms); }
function melden(t) { const m = $('#meldung'); m.textContent = t; m.classList.add('an'); clearTimeout(meldT); meldT = setTimeout(() => m.classList.remove('an'), 2200); }
function takt(n) {
  requestAnimationFrame(takt); const dt = Math.min(.034, (n - letzt) / 1000 || .016); letzt = n; const t = n / 1000 % 1000;
  if (schirm === 'start' && !auf) { const s = scroll.scrollTop, v = (s - scrollAlt) / Math.max(dt, .008); scrollAlt = s; const z = ruhig ? 0 : klemm(-v * .020, -44, 44); if (Math.abs(z) > .5 || !wabbel.ruht) { wabbel.z = z; wecken(200); } }
  const mottenAn = schirm === 'buehne' && motten.length; if (n > wachBis && !(mottenAn && Math.round(n / 16) % 2 === 0) && !(schirm === 'finale' && fin)) return;
  wabbel.tick(dt); pruefBand.z = schirm === 'start' && !auf && weg.size ? 1 : 0; pruefBand.tick(dt); wippe.tick(dt); wippeAuf.tick(dt); fingerF.forEach(f => f.tick(dt)); if (druck) { druck.f.tick(dt); if (!druck.an && druck.f.ruht) druck = null; }
  for (const z of zeilen) { if (z.los && n >= z.los) { z.hf.z = z.ziel; z.los = 0; } if (z.los) wecken(200); z.hf.tick(dt); if (z.hf.x < 0) z.hf.x = 0; }
  if (fin) fin.band.tick(dt);
  if (auf) {
    const q = (n - auf.t0) / 1000;
    if (auf.richtung > 0) { auf.k.tick(dt); auf.flut = klemm((q - .24) / .36); if (auf.flut >= 1 && schirm === 'start') buehneAuf(); }
    else { auf.flut = 1 - klemm(q / .30); if (q > .12) { auf.k.z = 0; auf.k.k = 130; auf.k.d = 19; auf.k.tick(dt); } if (auf.k.ruht && auf.flut <= 0 || q > 1.6) { auf = null; sitzung = null; schirm = 'start'; scroll.style.display = ''; } }
    wecken(300);
  }
  x.setTransform(DPR, 0, 0, DPR, 0, 0);
  const homeSicht = schirm === 'start' || (auf && (auf.richtung < 0 || schirm === 'start'));
  if (homeSicht) { startMalen(); if (pruefBand.x > .002) bandUnten(H - balken() * pruefBand.x, `${weg.size} WEG`, WEG, 'Prüfen und löschen', mbText(mbVon(weg))); }
  else if (schirm === 'finale') finaleMalen(t);
  else { x.clearRect(0, 0, W, H); if (schirm === 'pruefen') return void pruefMalen(); }
  if (schirm === 'buehne' || schirm === 'zurueck') { buehneTick(dt, t); if (staub.ok) buehneMalen(t); else ersatzMalen(); if (flug.length || !ein.ruht || karten.some(k => !k.x.ruht || !k.auf.ruht || k.heil) || !lichtR.ruht || !lichtL.ruht || vorfuehrung) wecken(200); }
  if (wippeAuf.x > .002) wippeMalen();
  $('#bPruef').hidden = !(schirm === 'start' && !auf && weg.size);
}
const cP = document.createElement('canvas'); cP.style.cssText = 'position:absolute;left:0;bottom:0;width:100%;pointer-events:none;z-index:3'; $('#pruefen').append(cP); let pB = new Feder(0, 170, 19), pAlt = '';
function pruefMalen() { // eigener Streifen, liegt über dem Raster
  pB.z = weg.size ? 1 : 0; pB.tick(.016); if (!pB.ruht) wecken(200); const hb = balken(), key = [pB.x.toFixed(4), weg.size, W, DPR].join(); if (key === pAlt) return; pAlt = key; cP.width = W * DPR; cP.height = hb * DPR; cP.style.height = hb + 'px'; const k = cP.getContext('2d'); k.setTransform(DPR, 0, 0, DPR, 0, 0); const y = hb * (1 - pB.x); k.fillStyle = WEG; k.fillRect(0, y, W, hb); k.fillStyle = INK; k.font = `650 13px ${SCHRIFT}`; k.fillText('Endgültig entscheiden', 15, y + 21); k.textAlign = 'right'; k.fillText(mbText(mbVon(weg)), W - 15, y + 21); k.beginPath(); schrift.pfad(k, `${weg.size || 1} LÖSCHEN`, 14, y + 30, W - 28, hb - sB - 41); k.fill();
}
function ersatzMalen() { const k = karten[0]; if (!k) return; const m = mass(k.f); x.save(); x.translate(m.x + k.x.x, m.y + k.y.x); x.rotate(k.x.x / W * .24); x.drawImage(atlas, ...k.f.a, -m.w / 2, -m.h / 2, m.w, m.h); x.restore(); wecken(100); }

// ───────────────────────── Eingaben ─────────────────────────
function treffer(e) { const r = app.getBoundingClientRect(), k = r.width / W, a = (e.clientX - r.left) / k, b = (e.clientY - r.top) / k, i = rechtecke().findIndex(([y0, y1]) => b >= y0 && b < y1), z = zeilen[i]; return z && { z, c: z.zellen[Math.min(z.zellen.length - 1, a / W * z.zellen.length | 0)] }; }
scroll.addEventListener('scroll', () => wecken(400), { passive: true });
scroll.addEventListener('pointerdown', e => { const t = treffer(e); if (t && t.c.art !== 'marke') { druck = { zeile: t.z, f: new Feder(0, 320, 20), an: true }; druck.f.z = 1; wecken(600); } });
const ab = () => { if (druck) { druck.an = false; druck.f.z = 0; wecken(600); } }; for (const n of ['pointerup', 'pointercancel', 'pointerleave']) scroll.addEventListener(n, ab);
scroll.addEventListener('click', e => { const t = treffer(e); if (t) oeffnen(t.c, t.z); });
$('#zurueck').onclick = () => buehneZu(); $('#undo').onclick = undo; $('#bWeg').onclick = () => tippen(-1); $('#bBleibt').onclick = () => tippen(1); $('#bPruef').onclick = pruefen; $('#pZurueck').onclick = pruefenZu; $('#bLoeschen').onclick = fragen; $('#fNein').onclick = () => { $('#frage').hidden = true; }; $('#fJa').onclick = finale; $('#bWeiter').onclick = finaleZu;
addEventListener('keydown', e => { if (e.key === 'Escape') { if (!$('#frage').hidden) $('#frage').hidden = true; else if (schirm === 'buehne') buehneZu(); else if (schirm === 'pruefen') pruefenZu(); } if (schirm !== 'buehne') return; if (e.key === 'ArrowLeft') tippen(-1); else if (e.key === 'ArrowRight') tippen(1); else if (e.key === 'Backspace' || (e.key === 'z' && (e.metaKey || e.ctrlKey))) { e.preventDefault(); undo(); } });
new ResizeObserver(() => messen()).observe(app);

// ───────────────────────── Laden ─────────────────────────
function zuruecksetzen() { weg.clear(); bleibt.clear(); fotos.forEach(f => f.tex === 'da' && staub.vergiss(f.id)); zeilen = []; scroll.scrollTop = 0; }
const aufnahme = async f => { // Datum aus den Exif-Daten, sonst das der Datei
  const m = new TextDecoder('latin1').decode(await f.slice(0, 131072).arrayBuffer()).match(/((?:19|20)\d\d):([01]\d):([0-3]\d) ([0-2]\d):([0-5]\d):([0-5]\d)/);
  return m ? new Date(+m[1], m[2] - 1, +m[3], +m[4], +m[5], +m[6]) : new Date(f.lastModified || Date.now());
};
$('#datei').onchange = async e => { // eigene Bilder: bleiben im Browser
  const l = [...e.target.files].filter(f => /^image\//.test(f.type) || /\.(heic|jpe?g|png|webp)$/i.test(f.name)).slice(0, 300); e.target.value = ''; if (!l.length) return; const cw = 150, ch = 200, sp = 12, c = document.createElement('canvas'); c.width = cw * sp; c.height = ch * Math.ceil(l.length / sp); const k = c.getContext('2d'), neu = []; k.imageSmoothingQuality = 'high'; const la = $('#lade'); la.classList.remove('weg');
  for (let i = 0; i < l.length; i++) { try { const b = await createImageBitmap(l[i]), s = Math.min(cw / b.width, ch / b.height), a = [(neu.length % sp) * cw, (neu.length / sp | 0) * ch, Math.max(1, b.width * s | 0), Math.max(1, b.height * s | 0)]; k.drawImage(b, ...a); neu.push({ id: 'e' + i + '_' + l[i].size, t: await aufnahme(l[i]), mb: l[i].size / 1e6, w: b.width, h: b.height, a, quelle: async () => { const q = await createImageBitmap(l[i]), m = 1600 / Math.max(q.width, q.height); if (m >= 1) return q; const o = document.createElement('canvas'); o.width = q.width * m; o.height = q.height * m; o.getContext('2d').drawImage(q, 0, 0, o.width, o.height); q.close(); return o; } }); b.close(); } catch { } $('#lade u').style.width = (i + 1) / l.length * 100 + '%'; }
  la.classList.add('weg'); if (!neu.length) return melden('Diese Bilder lassen sich hier nicht öffnen'); zuruecksetzen(); fotos = neu; atlas = c; atlasLesen(); ordnen(); zeilenBauen(true, 42); wecken(4000);
};
(async () => { try { $('#lade u').style.width = '60%'; messen(); ordnen(); zeilenBauen(true, 42); $('#lade').classList.add('weg'); wecken(4000); requestAnimationFrame(takt); } catch (e) { console.error(e); $('#lade b').textContent = 'Laden hat nicht geklappt'; } })();
window.LICHTUNG = { get schirm() { return schirm; }, get karten() { return karten; }, weg, bleibt, tippen, undo, wecken, oeffne: k => { const c = [...Object.values(stapel), ...monate].find(q => q.key === k || q.label === k); oeffnen(c); } };
}
