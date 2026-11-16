// Procedural canvas textures (no external assets needed)
import * as THREE from 'three';

export let MAX_ANISO = 4;
export function setAniso(a) { MAX_ANISO = a; }

export function rng(seed) {
  let s = seed >>> 0;
  return function () {
    s += 0x6D2B79F5;
    let t = s;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function cv(w, h) {
  const c = document.createElement('canvas');
  c.width = w; c.height = h;
  return [c, c.getContext('2d')];
}

export function toTex(c, { srgb = true, repeat = true } = {}) {
  const t = new THREE.CanvasTexture(c);
  if (repeat) t.wrapS = t.wrapT = THREE.RepeatWrapping;
  if (srgb) t.colorSpace = THREE.SRGBColorSpace;
  t.anisotropy = MAX_ANISO;
  t.needsUpdate = true;
  return t;
}

function noise(ctx, w, h, amount, alpha, r) {
  const img = ctx.getImageData(0, 0, w, h);
  const d = img.data;
  for (let i = 0; i < d.length; i += 4) {
    const n = (r() - 0.5) * amount;
    d[i] = Math.max(0, Math.min(255, d[i] + n));
    d[i + 1] = Math.max(0, Math.min(255, d[i + 1] + n));
    d[i + 2] = Math.max(0, Math.min(255, d[i + 2] + n));
    if (alpha !== undefined) d[i + 3] = alpha;
  }
  ctx.putImageData(img, 0, 0);
}

export function asphalt() {
  const r = rng(11);
  const [c, x] = cv(512, 512);
  x.fillStyle = '#46474a'; x.fillRect(0, 0, 512, 512);
  // patches
  for (let i = 0; i < 26; i++) {
    x.fillStyle = r() > 0.5 ? 'rgba(30,30,32,0.18)' : 'rgba(110,110,112,0.10)';
    x.beginPath();
    x.ellipse(r() * 512, r() * 512, 20 + r() * 70, 10 + r() * 40, r() * 3, 0, Math.PI * 2);
    x.fill();
  }
  noise(x, 512, 512, 46, undefined, r);
  // aggregate speckles
  for (let i = 0; i < 5000; i++) {
    const v = 90 + r() * 90;
    x.fillStyle = `rgba(${v},${v},${v},${0.25 + r() * 0.3})`;
    x.fillRect(r() * 512, r() * 512, 1 + r() * 1.5, 1 + r() * 1.5);
  }
  // cracks
  x.strokeStyle = 'rgba(20,20,20,0.45)'; x.lineWidth = 1;
  for (let i = 0; i < 9; i++) {
    let px = r() * 512, py = r() * 512;
    x.beginPath(); x.moveTo(px, py);
    for (let k = 0; k < 8; k++) { px += (r() - 0.5) * 40; py += (r() - 0.5) * 40; x.lineTo(px, py); }
    x.stroke();
  }
  return toTex(c);
}

export function concrete(tile = 128, base = '#b8b4ab') {
  const r = rng(22);
  const [c, x] = cv(512, 512);
  x.fillStyle = base; x.fillRect(0, 0, 512, 512);
  for (let i = 0; i < 40; i++) {
    x.fillStyle = `rgba(${r() > 0.5 ? '60,55,50' : '255,250,240'},${0.04 + r() * 0.05})`;
    x.fillRect(Math.floor(r() * 4) * tile, Math.floor(r() * 4) * tile, tile, tile);
  }
  noise(x, 512, 512, 22, undefined, r);
  x.strokeStyle = 'rgba(70,66,60,0.55)'; x.lineWidth = 2;
  for (let i = 0; i <= 512; i += tile) {
    x.beginPath(); x.moveTo(i, 0); x.lineTo(i, 512); x.stroke();
    x.beginPath(); x.moveTo(0, i); x.lineTo(512, i); x.stroke();
  }
  // stains
  for (let i = 0; i < 18; i++) {
    x.fillStyle = 'rgba(40,40,35,0.07)';
    x.beginPath(); x.arc(r() * 512, r() * 512, 4 + r() * 18, 0, 7); x.fill();
  }
  return toTex(c);
}

export function grass() {
  const r = rng(33);
  const [c, x] = cv(512, 512);
  x.fillStyle = '#5d7a37'; x.fillRect(0, 0, 512, 512);
  for (let i = 0; i < 60; i++) {
    x.fillStyle = `rgba(${r() > 0.5 ? '120,150,60' : '50,75,30'},0.18)`;
    x.beginPath(); x.ellipse(r() * 512, r() * 512, 20 + r() * 60, 15 + r() * 40, r() * 3, 0, 7); x.fill();
  }
  for (let i = 0; i < 9000; i++) {
    const g = 90 + r() * 90;
    x.strokeStyle = `rgba(${g * 0.6},${g},${g * 0.35},0.5)`;
    const px = r() * 512, py = r() * 512;
    x.beginPath(); x.moveTo(px, py); x.lineTo(px + (r() - 0.5) * 3, py - 2 - r() * 4); x.stroke();
  }
  return toTex(c);
}

export function sand() {
  const r = rng(44);
  const [c, x] = cv(512, 512);
  x.fillStyle = '#e2cfa3'; x.fillRect(0, 0, 512, 512);
  for (let i = 0; i < 40; i++) {
    x.fillStyle = `rgba(${r() > 0.5 ? '255,245,220' : '180,150,100'},0.12)`;
    x.beginPath(); x.ellipse(r() * 512, r() * 512, 30 + r() * 80, 8 + r() * 20, r() * 3, 0, 7); x.fill();
  }
  noise(x, 512, 512, 30, undefined, r);
  return toTex(c);
}

export function gravelRoof() {
  const r = rng(55);
  const [c, x] = cv(256, 256);
  x.fillStyle = '#8a8884'; x.fillRect(0, 0, 256, 256);
  noise(x, 256, 256, 60, undefined, r);
  return toTex(c);
}

export function terracotta() {
  const r = rng(66);
  const [c, x] = cv(256, 256);
  x.fillStyle = '#9c4a2c'; x.fillRect(0, 0, 256, 256);
  const rows = 8, cols = 8, rh = 256 / rows, cw = 256 / cols;
  for (let j = 0; j < rows; j++) {
    for (let i = 0; i < cols + 1; i++) {
      const ox = (j % 2) * cw / 2;
      const v = 0.85 + r() * 0.3;
      const g = x.createLinearGradient(i * cw + ox - cw / 2, 0, i * cw + ox + cw / 2, 0);
      g.addColorStop(0, `rgb(${120 * v},${50 * v},${30 * v})`);
      g.addColorStop(0.5, `rgb(${200 * v},${105 * v},${65 * v})`);
      g.addColorStop(1, `rgb(${120 * v},${50 * v},${30 * v})`);
      x.fillStyle = g;
      x.beginPath();
      x.ellipse(i * cw + ox, j * rh + rh * 0.55, cw * 0.48, rh * 0.6, 0, 0, Math.PI * 2);
      x.fill();
    }
  }
  noise(x, 256, 256, 18, undefined, r);
  return toTex(c);
}

export function wood() {
  const r = rng(77);
  const [c, x] = cv(256, 256);
  for (let i = 0; i < 16; i++) {
    const v = 0.8 + r() * 0.3;
    x.fillStyle = `rgb(${140 * v},${100 * v},${65 * v})`;
    x.fillRect(0, i * 16, 256, 15);
    x.fillStyle = 'rgba(40,25,10,0.6)'; x.fillRect(0, i * 16 + 15, 256, 1);
  }
  noise(x, 256, 256, 25, undefined, r);
  return toTex(c);
}

// Facade textures: 8 bays x 8 floors per tile
export function facade(type, seed) {
  const r = rng(seed);
  const S = 512, B = 8, cw = S / B;
  const [c, x] = cv(S, S);
  const [ec, ex] = cv(S, S);
  ex.fillStyle = '#000'; ex.fillRect(0, 0, S, S);
  const lit = (px, py, w, h, p = 0.28) => {
    if (r() < p) {
      const warm = r();
      ex.fillStyle = warm > 0.3 ? `rgba(255,${200 + r() * 40},${130 + r() * 60},${0.55 + r() * 0.45})` : `rgba(190,220,255,${0.5 + r() * 0.4})`;
      ex.fillRect(px, py, w, h);
    }
  };
  if (type === 'glass') {
    for (let j = 0; j < B; j++) for (let i = 0; i < B; i++) {
      const v = r() * 25;
      const g = x.createLinearGradient(0, j * cw, 0, j * cw + cw);
      g.addColorStop(0, `rgb(${50 + v},${85 + v},${100 + v})`);
      g.addColorStop(1, `rgb(${30 + v},${60 + v},${78 + v})`);
      x.fillStyle = g; x.fillRect(i * cw, j * cw, cw, cw);
      lit(i * cw + 3, j * cw + 8, cw - 6, cw - 12);
    }
    x.fillStyle = '#9aa3a8';
    for (let i = 0; i <= B; i++) x.fillRect(i * cw - 2, 0, 4, S);
    x.fillStyle = '#5d676c';
    for (let j = 0; j <= B; j++) x.fillRect(0, j * cw - 4, S, 8);
  } else if (type === 'office') {
    x.fillStyle = '#d9d1c2'; x.fillRect(0, 0, S, S);
    noise(x, S, S, 14, undefined, r);
    for (let j = 0; j < B; j++) {
      x.fillStyle = '#34495a';
      x.fillRect(0, j * cw + 14, S, cw - 26);
      for (let i = 0; i < B; i++) {
        lit(i * cw + 2, j * cw + 14, cw - 4, cw - 26, 0.3);
        x.fillStyle = 'rgba(255,255,255,0.08)';
        x.fillRect(i * cw + 4, j * cw + 16, cw * 0.4, cw - 30);
      }
      x.fillStyle = '#b8b0a2';
      for (let i = 0; i <= B; i++) x.fillRect(i * cw - 2, j * cw + 14, 4, cw - 26);
    }
  } else if (type === 'hotel') {
    x.fillStyle = '#f2f0ea'; x.fillRect(0, 0, S, S);
    noise(x, S, S, 10, undefined, r);
    for (let j = 0; j < B; j++) for (let i = 0; i < B; i++) {
      const px = i * cw, py = j * cw;
      x.fillStyle = '#3b5f78'; x.fillRect(px + 8, py + 10, cw - 16, cw - 22);
      x.fillStyle = 'rgba(255,255,255,0.12)'; x.fillRect(px + 10, py + 12, (cw - 20) / 2, cw - 26);
      lit(px + 8, py + 10, cw - 16, cw - 22, 0.3);
      // balcony
      x.fillStyle = '#ffffff'; x.fillRect(px + 2, py + cw - 16, cw - 4, 6);
      x.fillStyle = 'rgba(200,220,230,0.65)'; x.fillRect(px + 4, py + cw - 26, cw - 8, 10);
      x.fillStyle = '#dcd8cf'; x.fillRect(px, py + cw - 10, cw, 10);
    }
  } else if (type === 'deco') {
    x.fillStyle = '#ffffff'; x.fillRect(0, 0, S, S);
    noise(x, S, S, 12, undefined, r);
    for (let j = 0; j < B; j++) for (let i = 0; i < B; i++) {
      const px = i * cw, py = j * cw;
      x.fillStyle = '#e6e6e6'; x.fillRect(px + 10, py + 12, cw - 20, cw - 24);
      x.fillStyle = '#2f4a5c'; x.fillRect(px + 14, py + 16, cw - 28, cw - 32);
      x.fillStyle = 'rgba(255,255,255,0.15)'; x.fillRect(px + 15, py + 17, 10, cw - 34);
      lit(px + 14, py + 16, cw - 28, cw - 32, 0.35);
      // eyebrow ledge
      x.fillStyle = 'rgba(0,0,0,0.18)'; x.fillRect(px + 6, py + 10, cw - 12, 4);
    }
    // vertical fins
    x.fillStyle = 'rgba(255,255,255,0.9)';
    for (let i = 0; i < B; i += 2) x.fillRect(i * cw - 3, 0, 6, S);
    x.fillStyle = 'rgba(0,0,0,0.12)';
    for (let i = 0; i < B; i += 2) x.fillRect(i * cw + 3, 0, 2, S);
  } else if (type === 'house') {
    x.fillStyle = '#f1ece0'; x.fillRect(0, 0, S, S);
    noise(x, S, S, 16, undefined, r);
    for (let j = 0; j < B; j++) for (let i = 0; i < B; i++) {
      const px = i * cw, py = j * cw;
      if ((i + j * 3) % 3 === 1) continue;
      x.fillStyle = '#ffffff'; x.fillRect(px + 14, py + 12, cw - 28, cw - 22);
      x.fillStyle = '#2c3b45'; x.fillRect(px + 17, py + 15, cw - 34, cw - 28);
      x.fillStyle = '#ffffff'; x.fillRect(px + cw / 2 - 1, py + 15, 2, cw - 28);
      lit(px + 17, py + 15, cw - 34, cw - 28, 0.45);
      x.fillStyle = 'rgba(0,0,0,0.15)'; x.fillRect(px + 12, py + cw - 11, cw - 24, 3);
    }
  } else if (type === 'brick') {
    x.fillStyle = '#8e3f30'; x.fillRect(0, 0, S, S);
    for (let y = 0; y < S; y += 8) for (let xx = ((y / 8) % 2) * 8; xx < S; xx += 16) {
      const v = 0.8 + r() * 0.35;
      x.fillStyle = `rgb(${150 * v},${62 * v},${45 * v})`;
      x.fillRect(xx, y, 15, 7);
    }
    for (let j = 0; j < B; j++) for (let i = 0; i < B; i++) {
      const px = i * cw, py = j * cw;
      x.fillStyle = '#e8e2d6'; x.fillRect(px + 13, py + cw - 14, cw - 26, 5);
      x.fillStyle = '#26323a'; x.fillRect(px + 16, py + 12, cw - 32, cw - 26);
      x.fillStyle = '#d0cabd'; x.fillRect(px + 16, py + 28, cw - 32, 2);
      lit(px + 16, py + 12, cw - 32, cw - 26, 0.3);
    }
  } else if (type === 'warehouse') {
    for (let i = 0; i < S; i += 8) {
      const v = 0.9 + r() * 0.12;
      x.fillStyle = `rgb(${150 * v},${158 * v},${162 * v})`; x.fillRect(i, 0, 5, S);
      x.fillStyle = `rgb(${110 * v},${118 * v},${122 * v})`; x.fillRect(i + 5, 0, 3, S);
    }
    noise(x, S, S, 14, undefined, r);
    for (let j = 0; j < B; j += 2) {
      x.fillStyle = 'rgba(90,60,40,0.18)'; x.fillRect(0, j * cw, S, 6);
      for (let i = 0; i < B; i += 2) {
        x.fillStyle = '#3d4d55'; x.fillRect(i * cw + 20, j * cw + 18, cw * 1.5, 22);
        lit(i * cw + 20, j * cw + 18, cw * 1.5, 22, 0.2);
      }
    }
  }
  return { map: toTex(c), emissive: toTex(ec) };
}

export function palmLeaf() {
  const [c, x] = cv(256, 512);
  x.clearRect(0, 0, 256, 512);
  // rib along vertical center, leaflets to both sides
  const cxp = 128;
  for (let i = 0; i < 46; i++) {
    const t = i / 46;
    const y = 20 + t * 480;
    const len = Math.sin(Math.min(1, t * 1.15) * Math.PI) * 118 + 6;
    for (const s of [-1, 1]) {
      const g = 80 + Math.random() * 50;
      x.strokeStyle = `rgb(${g * 0.55},${g + 20},${g * 0.32})`;
      x.lineWidth = 7;
      x.lineCap = 'round';
      x.beginPath();
      x.moveTo(cxp, y);
      x.quadraticCurveTo(cxp + s * len * 0.5, y + 6, cxp + s * len, y + 30 + t * 20);
      x.stroke();
    }
  }
  x.strokeStyle = '#6b6a32'; x.lineWidth = 6;
  x.beginPath(); x.moveTo(cxp, 0); x.lineTo(cxp, 512); x.stroke();
  const t = toTex(c, { repeat: false });
  return t;
}

export function leafCluster() {
  const r = rng(88);
  const [c, x] = cv(256, 256);
  x.clearRect(0, 0, 256, 256);
  for (let i = 0; i < 260; i++) {
    const a = r() * Math.PI * 2, d = Math.sqrt(r()) * 110;
    const px = 128 + Math.cos(a) * d, py = 128 + Math.sin(a) * d;
    const g = 70 + r() * 70;
    x.fillStyle = `rgb(${g * 0.55},${g},${g * 0.35})`;
    x.beginPath(); x.ellipse(px, py, 8 + r() * 6, 4 + r() * 4, r() * 3, 0, 7); x.fill();
  }
  return toTex(c, { repeat: false });
}

export function plate(text) {
  const [c, x] = cv(256, 128);
  x.fillStyle = '#f4f4f0'; x.fillRect(0, 0, 256, 128);
  x.strokeStyle = '#1b3a6b'; x.lineWidth = 6; x.strokeRect(4, 4, 248, 120);
  x.fillStyle = '#c8442f'; x.font = 'bold 22px sans-serif'; x.textAlign = 'center';
  x.fillText('PALM HARBOR', 128, 32);
  x.fillStyle = '#1b2433'; x.font = 'bold 60px monospace';
  x.fillText(text, 128, 100);
  return toTex(c, { repeat: false });
}

export function decalText(text, bg = '#ffffff', fg = '#10233f') {
  const [c, x] = cv(512, 128);
  x.fillStyle = bg; x.fillRect(0, 0, 512, 128);
  x.fillStyle = fg; x.font = 'bold 76px sans-serif'; x.textAlign = 'center'; x.textBaseline = 'middle';
  x.fillText(text, 256, 68);
  return toTex(c, { repeat: false });
}

export function helipad() {
  const [c, x] = cv(512, 512);
  x.fillStyle = '#5a5d60'; x.fillRect(0, 0, 512, 512);
  noise(x, 512, 512, 20, undefined, rng(5));
  x.strokeStyle = '#f2d23c'; x.lineWidth = 16; x.beginPath(); x.arc(256, 256, 200, 0, 7); x.stroke();
  x.fillStyle = '#ffffff'; x.font = 'bold 300px sans-serif'; x.textAlign = 'center'; x.textBaseline = 'middle';
  x.fillText('H', 256, 270);
  return toTex(c, { repeat: false });
}

export function waterNormal() {
  const S = 256;
  const h = new Float32Array(S * S);
  const r = rng(99);
  const waves = [];
  for (let i = 0; i < 14; i++) {
    waves.push({ kx: Math.round((r() - 0.5) * 16), ky: Math.round((r() - 0.5) * 16), a: 0.4 + r(), p: r() * 6.28 });
  }
  for (let y = 0; y < S; y++) for (let x = 0; x < S; x++) {
    let v = 0;
    for (const w of waves) v += Math.sin((w.kx * x + w.ky * y) / S * Math.PI * 2 + w.p) * w.a / (1 + Math.hypot(w.kx, w.ky) * 0.15);
    h[y * S + x] = v;
  }
  const [c, x] = cv(S, S);
  const img = x.createImageData(S, S);
  for (let y = 0; y < S; y++) for (let xx = 0; xx < S; xx++) {
    const l = h[y * S + ((xx - 1 + S) % S)], rr = h[y * S + ((xx + 1) % S)];
    const u = h[((y - 1 + S) % S) * S + xx], d = h[((y + 1) % S) * S + xx];
    let nx = (l - rr) * 0.9, ny = (u - d) * 0.9, nz = 1;
    const len = Math.hypot(nx, ny, nz); nx /= len; ny /= len; nz /= len;
    const i = (y * S + xx) * 4;
    img.data[i] = (nx * 0.5 + 0.5) * 255; img.data[i + 1] = (ny * 0.5 + 0.5) * 255; img.data[i + 2] = (nz * 0.5 + 0.5) * 255; img.data[i + 3] = 255;
  }
  x.putImageData(img, 0, 0);
  return toTex(c, { srgb: false });
}

export function radialGlow() {
  const [c, x] = cv(128, 128);
  const g = x.createRadialGradient(64, 64, 0, 64, 64, 64);
  g.addColorStop(0, 'rgba(255,255,255,1)');
  g.addColorStop(0.25, 'rgba(255,255,255,0.6)');
  g.addColorStop(1, 'rgba(255,255,255,0)');
  x.fillStyle = g; x.fillRect(0, 0, 128, 128);
  return toTex(c, { repeat: false });
}

export function smokePuff() {
  const [c, x] = cv(128, 128);
  const r = rng(4);
  for (let i = 0; i < 18; i++) {
    const g = x.createRadialGradient(0, 0, 0, 0, 0, 30);
    g.addColorStop(0, 'rgba(255,255,255,0.35)'); g.addColorStop(1, 'rgba(255,255,255,0)');
    x.save(); x.translate(64 + (r() - 0.5) * 50, 64 + (r() - 0.5) * 50); x.fillStyle = g;
    x.beginPath(); x.arc(0, 0, 30, 0, 7); x.fill(); x.restore();
  }
  return toTex(c, { repeat: false });
}

export function skidMark() {
  const [c, x] = cv(64, 64);
  x.clearRect(0, 0, 64, 64);
  for (let i = 0; i < 64; i++) {
    x.fillStyle = `rgba(20,20,20,${0.5 + Math.random() * 0.3})`;
    x.fillRect(8, i, 48, 1);
  }
  return toTex(c, { repeat: false });
}
