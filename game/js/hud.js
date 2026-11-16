// HUD: minimap, money, wanted stars, speedometer, messages
import { P, N, EXT, HALF } from './world.js';

export class HUD {
  constructor(world) {
    this.world = world;
    this.mm = document.getElementById('minimap');
    this.mctx = this.mm.getContext('2d');
    this.money = document.getElementById('money');
    this.stars = document.getElementById('stars');
    this.clock = document.getElementById('clock');
    this.speedo = document.getElementById('speedo');
    this.speedV = document.getElementById('speedVal');
    this.hp = document.getElementById('hpFill');
    this.zone = document.getElementById('zone');
    this.msg = document.getElementById('msg');
    this.big = document.getElementById('big');
    this.mission = document.getElementById('mission');
    this.dpr = Math.min(2, window.devicePixelRatio || 1);
    this.resize();
    this._money = -1; this._stars = -1;
    this.msgT = 0; this.bigT = 0;
    window.addEventListener('resize', () => this.resize());
  }
  resize() {
    const r = this.mm.getBoundingClientRect();
    this.mm.width = Math.round(r.width * this.dpr); this.mm.height = Math.round(r.height * this.dpr);
  }
  setMoney(v) {
    if (v === this._money) return;
    this._money = v;
    this.money.textContent = '$' + Math.floor(v).toLocaleString('de-DE');
  }
  setStars(n, flash) {
    const key = n + (flash ? 'f' : '');
    if (key === this._stars) return;
    this._stars = key;
    let h = '';
    for (let i = 0; i < 5; i++) h += `<span class="${i < n ? 'on' : ''}${i < n && flash ? ' fl' : ''}">★</span>`;
    this.stars.innerHTML = h;
    this.stars.style.opacity = n > 0 ? 1 : 0.35;
  }
  setClock(h) {
    const hh = Math.floor(h) % 24, mm = Math.floor((h % 1) * 60);
    this.clock.textContent = String(hh).padStart(2, '0') + ':' + String(mm).padStart(2, '0');
  }
  setSpeed(kmh, show) {
    this.speedo.style.display = show ? 'block' : 'none';
    if (show) this.speedV.textContent = Math.round(kmh);
  }
  setHealth(v) { this.hp.style.width = Math.max(0, v) + '%'; this.hp.style.background = v < 30 ? '#e5484d' : '#5fd068'; }
  setZone(t) { if (this.zone.textContent !== t) this.zone.textContent = t; }
  toast(t, dur = 3) { this.msg.innerHTML = t; this.msg.style.opacity = 1; this.msgT = dur; }
  bigText(t, sub = '', dur = 3, cls = '') {
    this.big.innerHTML = `<div class="bt ${cls}">${t}</div><div class="bs">${sub}</div>`;
    this.big.style.opacity = 1; this.bigT = dur;
  }
  setMission(t) { this.mission.innerHTML = t || ''; this.mission.style.display = t ? 'block' : 'none'; }

  update(dt) {
    if (this.msgT > 0) { this.msgT -= dt; if (this.msgT <= 0) this.msg.style.opacity = 0; }
    if (this.bigT > 0) { this.bigT -= dt; if (this.bigT <= 0) this.big.style.opacity = 0; }
  }

  drawMap(px, pz, yaw, blips, route, t) {
    if (this.mm.width < 20) this.resize();
    const c = this.mctx, W = this.mm.width, H = this.mm.height;
    const mm = this.world.minimap;
    const zoom = this.dpr * 1.05 * (this.zoomF || 1);
    c.save();
    c.clearRect(0, 0, W, H);
    c.fillStyle = '#4a7fa6'; c.fillRect(0, 0, W, H);
    c.translate(W / 2, H * 0.62);
    c.rotate(yaw - Math.PI);
    c.scale(zoom / mm.scale, zoom / mm.scale);
    const S = mm.scale;
    c.drawImage(mm.canvas, -(px + mm.ext) * S, -(pz + mm.ext) * S);
    c.setTransform(1, 0, 0, 1, 0, 0);
    // route + blips in world coords
    const toScr = (x, z) => {
      const dx = (x - px) * zoom, dz = (z - pz) * zoom;
      const a = yaw - Math.PI, ca = Math.cos(a), sa = Math.sin(a);
      return [W / 2 + dx * ca - dz * sa, H * 0.62 + dx * sa + dz * ca];
    };
    if (route && route.length) {
      c.strokeStyle = '#ff4fa3'; c.lineWidth = 4 * this.dpr; c.lineJoin = 'round'; c.lineCap = 'round';
      c.beginPath();
      route.forEach(([x, z], i) => { const [sx, sy] = toScr(x, z); if (i) c.lineTo(sx, sy); else c.moveTo(sx, sy); });
      c.stroke();
    }
    for (const b of blips) {
      let [sx, sy] = toScr(b.x, b.z);
      const m = 8 * this.dpr;
      const out = sx < m || sx > W - m || sy < m || sy > H - m;
      if (out && !b.edge) continue;
      sx = Math.max(m, Math.min(W - m, sx)); sy = Math.max(m, Math.min(H - m, sy));
      c.fillStyle = b.color;
      c.strokeStyle = 'rgba(0,0,0,0.6)'; c.lineWidth = 1.5 * this.dpr;
      c.beginPath(); c.arc(sx, sy, (b.r || 4) * this.dpr, 0, 7); c.fill(); c.stroke();
      if (b.label) { c.fillStyle = '#000'; c.font = `bold ${9 * this.dpr}px sans-serif`; c.textAlign = 'center'; c.textBaseline = 'middle'; c.fillText(b.label, sx, sy + 0.5); }
    }
    // player arrow
    c.translate(W / 2, H * 0.62);
    c.fillStyle = '#fff'; c.strokeStyle = '#111'; c.lineWidth = 1.5 * this.dpr;
    const s = this.dpr;
    c.beginPath(); c.moveTo(0, -9 * s); c.lineTo(6 * s, 7 * s); c.lineTo(0, 4 * s); c.lineTo(-6 * s, 7 * s); c.closePath(); c.fill(); c.stroke();
    c.restore();
    // north marker
    const na = yaw - Math.PI;
    const nx = W / 2 + Math.sin(-na) * 0 , ny = 0;
    void nx; void ny; void t;
  }

  // simple grid route (L-shaped through intersections)
  route(ax, az, bx, bz) {
    const snap = (v) => Math.max(-N, Math.min(N, Math.round(v / P))) * P;
    const a1 = [snap(ax), snap(az)];
    const pts = [[ax, az]];
    const onX = Math.abs(az - Math.round(az / P) * P) < HALF + 2; // on horizontal road
    const onZ = Math.abs(ax - Math.round(ax / P) * P) < HALF + 2;
    let cur;
    if (onX && !onZ) cur = [a1[0], Math.round(az / P) * P];
    else if (onZ && !onX) cur = [Math.round(ax / P) * P, a1[1]];
    else cur = a1;
    pts.push(cur);
    const t = [snap(bx), snap(bz)];
    pts.push([t[0], cur[1]]);
    pts.push(t);
    pts.push([bx, bz]);
    void EXT;
    return pts;
  }
}
