// Vehicles: procedural car models + arcade physics
import * as THREE from 'three';
import { GeoBatch, mat4 } from './geo.js';
import { plate, decalText } from './textures.js';

export const TYPES = {
  sedan: {
    name: 'Limousine', L: 4.9, W: 1.86, wr: 0.34, cb: 0.24, fw: 1.42, rw: -1.48,
    top: [[2.45, 0.62], [2.41, 0.74], [2.2, 0.8], [0.95, 0.93], [-1.4, 0.98], [-2.2, 0.96], [-2.42, 0.9], [-2.45, 0.72]],
    cabin: [[0.95, 0.93], [0.1, 1.41], [-0.5, 1.45], [-1.0, 1.42], [-1.6, 0.98]],
    seatU: -0.25, seatY: 0.55, driverX: 0.38,
    maxV: 52, accel: 8.5, mass: 1500, grip: 9, steer: 0.6,
  },
  sports: {
    name: 'Sportwagen', L: 4.5, W: 1.96, wr: 0.35, cb: 0.13, fw: 1.38, rw: -1.32,
    top: [[2.25, 0.5], [2.21, 0.6], [1.95, 0.67], [0.72, 0.82], [-1.15, 0.92], [-2.1, 0.92], [-2.24, 0.85], [-2.25, 0.55]],
    cabin: [[0.72, 0.82], [-0.12, 1.18], [-0.45, 1.2], [-0.8, 1.17], [-1.95, 0.92]],
    seatU: -0.45, seatY: 0.32, driverX: 0.4,
    maxV: 74, accel: 13.5, mass: 1350, grip: 10.5, steer: 0.55,
  },
  convertible: {
    name: 'Cabrio', L: 4.35, W: 1.72, wr: 0.32, cb: 0.22, fw: 1.3, rw: -1.27, open: true,
    top: [[2.17, 0.62], [2.15, 0.77], [2.0, 0.8], [0.75, 0.86], [-1.0, 0.88], [-2.08, 0.88], [-2.16, 0.82], [-2.17, 0.6]],
    seatU: -0.15, seatY: 0.95, driverX: 0.36,
    maxV: 47, accel: 7.8, mass: 1250, grip: 8.8, steer: 0.62,
  },
  pickup: {
    name: 'Pickup', L: 5.6, W: 2.0, wr: 0.42, cb: 0.36, fw: 1.85, rw: -1.75, bed: true,
    top: [[2.8, 0.86], [2.77, 1.04], [2.55, 1.1], [1.35, 1.19], [-0.32, 1.21], [-0.4, 0.97], [-2.72, 0.97], [-2.8, 0.92]],
    cabin: [[1.35, 1.19], [0.6, 1.88], [0.1, 1.9], [-0.28, 1.88], [-0.34, 1.21]],
    seatU: 0.05, seatY: 0.85, driverX: 0.42,
    maxV: 46, accel: 7.2, mass: 2200, grip: 7.6, steer: 0.55,
  },
  suv: {
    name: 'SUV', L: 5.0, W: 1.98, wr: 0.4, cb: 0.32, fw: 1.5, rw: -1.45,
    top: [[2.5, 0.8], [2.47, 0.98], [2.25, 1.04], [1.2, 1.13], [-2.3, 1.16], [-2.48, 1.1], [-2.5, 0.9]],
    cabin: [[1.2, 1.13], [0.42, 1.76], [-0.8, 1.8], [-2.25, 1.76], [-2.44, 1.16]],
    seatU: 0.1, seatY: 0.85, driverX: 0.42,
    maxV: 49, accel: 7.8, mass: 2000, grip: 8.2, steer: 0.56,
  },
};
TYPES.police = { ...TYPES.sedan, name: 'Polizei', police: true, maxV: 62, accel: 11.5, mass: 1700, grip: 10.5 };

export const PAINTS = [0xf2f2f0, 0xc9ccd0, 0x18191b, 0x3c3f44, 0x9e1b1b, 0x1d2f55, 0xb8a888, 0x23402f, 0x5a1a24, 0x7fa8c9, 0xd9661f, 0x8a8f94, 0xe8e2d0, 0x2b2b30];

// ---------- shared materials ----------
let SH = null;
function shared(quality) {
  if (SH) return SH;
  const phys = quality.physical;
  SH = {
    glass: new THREE.MeshPhysicalMaterial({ color: 0x0d1418, roughness: 0.05, metalness: 0.2, transparent: true, opacity: 0.78, envMapIntensity: 1.4 }),
    trim: new THREE.MeshStandardMaterial({ color: 0x141516, roughness: 0.55, metalness: 0.2 }),
    head: new THREE.MeshStandardMaterial({ color: 0xf6f8ff, emissive: 0xfff4dd, emissiveIntensity: 0.3, roughness: 0.1, metalness: 0.5 }),
    interior: new THREE.MeshStandardMaterial({ color: 0xc8a886, roughness: 0.8 }),
    dash: new THREE.MeshStandardMaterial({ color: 0x2a2624, roughness: 0.7 }),
    tire: new THREE.MeshStandardMaterial({ color: 0x1a1a1a, roughness: 0.92 }),
    rim: new THREE.MeshStandardMaterial({ color: 0xc8ccd2, roughness: 0.25, metalness: 0.9 }),
    red: new THREE.MeshStandardMaterial({ color: 0x400000, emissive: 0xff0010, emissiveIntensity: 0.2 }),
    blue: new THREE.MeshStandardMaterial({ color: 0x000040, emissive: 0x1030ff, emissiveIntensity: 0.2 }),
    decal: new THREE.MeshStandardMaterial({ map: decalText('POLICE', '#ffffff', '#0f2a55'), roughness: 0.4, polygonOffset: true, polygonOffsetFactor: -2 }),
    phys,
  };
  return SH;
}

// ---------- geometry per type (cached) ----------
const GEO = {};
function profileShape(def, pts, closeBottom) {
  const s = new THREE.Shape();
  const { L, wr, cb, fw, rw } = def;
  const ar = wr + 0.1;
  s.moveTo(-L / 2 + 0.14, cb + 0.06);
  s.lineTo(rw - ar, cb);
  s.absarc(rw, wr, ar, Math.PI, 0, true);
  s.lineTo(fw - ar, cb);
  s.absarc(fw, wr, ar, Math.PI, 0, true);
  s.lineTo(L / 2 - 0.2, cb);
  s.quadraticCurveTo(L / 2, cb + 0.02, L / 2, cb + 0.22);
  for (let i = 0; i < pts.length; i++) {
    const [u, y] = pts[i];
    if (i === 1) s.quadraticCurveTo(pts[0][0], pts[1][1], pts[1][0], pts[1][1]);
    else s.lineTo(u, y);
  }
  s.lineTo(-L / 2, cb + 0.25);
  s.quadraticCurveTo(-L / 2, cb + 0.06, -L / 2 + 0.14, cb + 0.06);
  return s;
}

function extrudeSide(shape, width, bevel, taper) {
  const bt = bevel;
  const g = new THREE.ExtrudeGeometry(shape, { depth: width - 2 * bt, bevelEnabled: true, bevelThickness: bt, bevelSize: bt * 0.8, bevelSegments: 3, curveSegments: 14 });
  g.translate(0, 0, -(width - 2 * bt) / 2);
  const p = g.attributes.position;
  for (let i = 0; i < p.count; i++) {
    const y = p.getY(i);
    p.setZ(i, p.getZ(i) * taper(y));
  }
  g.rotateY(-Math.PI / 2);
  g.computeVertexNormals();
  return g;
}

function buildTypeGeo(key) {
  if (GEO[key]) return GEO[key];
  const def = TYPES[key];
  const { L, W } = def;
  const paint = new GeoBatch(), glass = new GeoBatch(), trim = new GeoBatch(), head = new GeoBatch(), tail = new GeoBatch(), inter = new GeoBatch(), dash = new GeoBatch();
  // lower body
  const lower = extrudeSide(profileShape(def, def.top), W, 0.09, (y) => 1 - 0.07 * Math.pow((y - 0.62) / 0.5, 2));
  paint.add(lower);
  const frontTop = def.top[0][1];
  const rearTopY = def.top[def.top.length - 2][1];
  const beltY = def.top[3][1];
  // cabin
  if (def.cabin) {
    const c = def.cabin;
    const s = new THREE.Shape();
    s.moveTo(c[0][0] - 0.02, c[0][1] - 0.03);
    s.lineTo(c[1][0], c[1][1]);
    s.quadraticCurveTo(c[2][0], c[2][1] + 0.02, c[3][0], c[3][1]);
    s.lineTo(c[4][0] + 0.02, c[4][1] - 0.03);
    s.lineTo(c[0][0] - 0.02, c[0][1] - 0.03);
    const y0 = c[0][1], y1 = c[2][1];
    const cw = W * 0.9;
    const cab = extrudeSide(s, cw, 0.05, (y) => 1 - 0.13 * Math.max(0, Math.min(1, (y - y0) / (y1 - y0))));
    glass.add(cab);
    // roof panel
    const r = new THREE.Shape();
    const rf = c[1][0] - 0.06, rr = c[3][0] + 0.06;
    r.moveTo(rf, c[1][1] - 0.05);
    r.quadraticCurveTo(c[2][0], c[2][1] + 0.06, rr, c[3][1] - 0.04);
    r.lineTo(rr, c[3][1] - 0.08);
    r.quadraticCurveTo(c[2][0], c[2][1] - 0.02, rf, c[1][1] - 0.1);
    r.lineTo(rf, c[1][1] - 0.05);
    paint.add(extrudeSide(r, cw * 0.9, 0.03, () => 1));
    // pillars between door windows (B pillar)
    const bu = (c[1][0] + c[3][0]) / 2 + 0.1;
    for (const sx of [-1, 1]) {
      const hgt = (c[2][1] - c[0][1]);
      trim.add(new THREE.BoxGeometry(0.03, hgt * 0.92, 0.1), mat4(sx * (cw / 2 - hgt * 0.065 - 0.005), c[0][1] + hgt * 0.46 + 0.02, bu, 0, 0, sx * 0.13));
    }
    // mirrors
    for (const sx of [-1, 1]) {
      paint.add(new THREE.BoxGeometry(0.2, 0.12, 0.1), mat4(sx * (W / 2 + 0.06), c[0][1] + 0.08, c[0][0] - 0.25));
      trim.add(new THREE.BoxGeometry(0.12, 0.04, 0.06), mat4(sx * (W / 2 - 0.02), c[0][1] + 0.04, c[0][0] - 0.22));
    }
  }
  if (def.open) {
    // windshield frame + glass
    const wu = def.top[3][0], wy = def.top[3][1];
    const ws = new THREE.BoxGeometry(W - 0.25, 0.42, 0.02);
    glass.add(ws, mat4(0, wy + 0.2, wu - 0.12, -0.55, 0, 0));
    trim.add(new THREE.BoxGeometry(W - 0.2, 0.04, 0.05), mat4(0, wy + 0.39, wu - 0.24, -0.55, 0, 0));
    for (const sx of [-1, 1]) trim.add(new THREE.BoxGeometry(0.04, 0.45, 0.05), mat4(sx * (W / 2 - 0.12), wy + 0.2, wu - 0.12, -0.55, 0, 0));
    // interior tub
    const tubF = wu - 0.1, tubR = -1.1;
    dash.add(new THREE.BoxGeometry(W - 0.24, 0.04, tubF - tubR), mat4(0, def.top[4][1] + 0.005, (tubF + tubR) / 2));
    // seats
    for (const sx of [-1, 1]) {
      inter.add(new THREE.BoxGeometry(0.5, 0.12, 0.5), mat4(sx * 0.36, 0.93, -0.15));
      inter.add(new THREE.BoxGeometry(0.5, 0.6, 0.14), mat4(sx * 0.36, 1.2, -0.45, -0.18, 0, 0));
      inter.add(new THREE.BoxGeometry(0.28, 0.2, 0.12), mat4(sx * 0.36, 1.58, -0.52, -0.18, 0, 0));
      paint.add(new THREE.BoxGeometry(0.2, 0.1, 0.1), mat4(sx * (W / 2 + 0.05), wy + 0.07, wu - 0.35));
    }
    inter.add(new THREE.BoxGeometry(W - 0.4, 0.4, 0.22), mat4(0, 1.08, -1.05, -0.1, 0, 0));
    dash.add(new THREE.BoxGeometry(W - 0.3, 0.16, 0.35), mat4(0, wy + 0.06, wu - 0.32));
    const sw = new THREE.TorusGeometry(0.17, 0.025, 6, 16);
    dash.add(sw, mat4(def.driverX, 1.12, 0.3, -1.0, 0, 0));
    dash.add(new THREE.CylinderGeometry(0.03, 0.03, 0.3, 5), mat4(def.driverX, 1.05, 0.4, -1.0 + Math.PI / 2, 0, 0));
  }
  if (def.bed) {
    const bf = -0.42, br = -L / 2 + 0.06, by = 0.97;
    dash.add(new THREE.BoxGeometry(W - 0.26, 0.02, bf - br - 0.1), mat4(0, by + 0.01, (bf + br) / 2));
    for (const sx of [-1, 1]) paint.add(new THREE.BoxGeometry(0.1, 0.3, bf - br), mat4(sx * (W / 2 - 0.08), by + 0.15, (bf + br) / 2));
    paint.add(new THREE.BoxGeometry(W - 0.1, 0.3, 0.1), mat4(0, by + 0.15, br + 0.03));
    trim.add(new THREE.BoxGeometry(W - 0.1, 0.03, 0.12), mat4(0, by + 0.31, br + 0.03));
    for (const sx of [-1, 1]) trim.add(new THREE.BoxGeometry(0.12, 0.03, bf - br), mat4(sx * (W / 2 - 0.08), by + 0.31, (bf + br) / 2));
  }
  // lights
  const fu = L / 2;
  for (const sx of [-1, 1]) {
    head.add(new THREE.BoxGeometry(0.42, 0.11, 0.12), mat4(sx * (W / 2 - 0.32), frontTop + 0.04, fu - 0.07, 0.25, sx * 0.25, 0));
    tail.add(new THREE.BoxGeometry(0.42, 0.11, 0.08), mat4(sx * (W / 2 - 0.3), rearTopY - 0.12, -fu + 0.02));
  }
  tail.add(new THREE.BoxGeometry(W * 0.4, 0.04, 0.05), mat4(0, rearTopY - 0.1, -fu + 0.01));
  // grille, bumpers, skirts
  trim.add(new THREE.BoxGeometry(W * 0.48, 0.17, 0.06), mat4(0, frontTop - 0.08, fu + 0.0));
  trim.add(new THREE.BoxGeometry(W * 0.75, 0.1, 0.06), mat4(0, def.cb + 0.2, fu + 0.0));
  trim.add(new THREE.BoxGeometry(W * 0.85, 0.12, 0.06), mat4(0, def.cb + 0.18, -fu - 0.0));
  for (const sx of [-1, 1]) trim.add(new THREE.BoxGeometry(0.05, 0.1, (def.fw - def.rw) - 2 * def.wr - 0.2), mat4(sx * (W / 2 - 0.02), def.cb + 0.08, (def.fw + def.rw) / 2));
  for (const sx of [-1, 1]) trim.add(new THREE.CylinderGeometry(0.04, 0.04, 0.15, 6), mat4(sx * 0.45, def.cb + 0.1, -fu - 0.02, Math.PI / 2, 0, 0));
  // door seams (thin dark lines on sides)
  if (!def.open) for (const sx of [-1, 1]) {
    const du = def.cabin ? (def.cabin[1][0] + def.cabin[3][0]) / 2 + 0.1 : 0;
    trim.add(new THREE.BoxGeometry(0.012, beltY - def.cb - 0.25, 0.015), mat4(sx * (W / 2 - 0.035), (beltY + def.cb) / 2 + 0.08, du));
    trim.add(new THREE.BoxGeometry(0.03, 0.025, 0.14), mat4(sx * (W / 2 - 0.02), beltY - 0.12, du - 0.25));
  }
  const res = { paint: paint.build(), glass: glass.count ? glass.build() : null, trim: trim.build(), head: head.build(), tail: tail.build(), inter: inter.count ? inter.build() : null, dash: dash.count ? dash.build() : null, plateY: def.cb + 0.42, rearTopY, beltY };
  GEO[key] = res;
  return res;
}

// ---------- wheels (instanced across all vehicles) ----------
export class WheelSystem {
  constructor(scene, capacity, quality) {
    const S = shared(quality);
    const prof = [[0.6, -0.5], [0.86, -0.5], [0.97, -0.42], [1.0, -0.22], [1.0, 0.22], [0.97, 0.42], [0.86, 0.5], [0.6, 0.5]].map(([x, y]) => new THREE.Vector2(x, y));
    const tire = new THREE.LatheGeometry(prof, 20);
    tire.rotateZ(Math.PI / 2);
    const rb = new GeoBatch();
    rb.add(new THREE.CylinderGeometry(0.66, 0.66, 0.5, 20, 1), mat4(0.1, 0, 0, 0, 0, Math.PI / 2));
    for (let i = 0; i < 6; i++) rb.add(new THREE.BoxGeometry(0.12, 1.15, 0.18), mat4(0.38, 0, 0, i / 6 * Math.PI, 0, 0));
    rb.add(new THREE.CylinderGeometry(0.2, 0.22, 0.2, 10), mat4(0.42, 0, 0, 0, 0, Math.PI / 2));
    const rim = rb.build();
    this.tire = new THREE.InstancedMesh(tire, S.tire, capacity);
    this.rim = new THREE.InstancedMesh(rim, S.rim, capacity);
    for (const m of [this.tire, this.rim]) { m.frustumCulled = false; m.castShadow = quality.shadows; m.count = 0; m.instanceMatrix.setUsage(THREE.DynamicDrawUsage); scene.add(m); }
    this.n = 0;
    this._m = new THREE.Matrix4(); this._l = new THREE.Matrix4();
  }
  begin() { this.n = 0; }
  push(world, x, y, z, steer, spin, flip, wr, ww) {
    const l = this._l.compose(_p.set(x, y, z), _q.setFromEuler(_e.set(flip ? -spin : spin, steer + (flip ? Math.PI : 0), 0, 'YXZ')), _s.set(ww, wr, wr));
    this._m.multiplyMatrices(world, l);
    this.tire.setMatrixAt(this.n, this._m);
    this.rim.setMatrixAt(this.n, this._m);
    this.n++;
  }
  end() {
    this.tire.count = this.rim.count = this.n;
    this.tire.instanceMatrix.needsUpdate = this.rim.instanceMatrix.needsUpdate = true;
  }
}
const _p = new THREE.Vector3(), _q = new THREE.Quaternion(), _s = new THREE.Vector3(), _e = new THREE.Euler();

let plateN = 0;
function randomPlate() {
  const A = 'ABCDEFGHJKLMNPRSTUVWXYZ';
  let s = '';
  for (let i = 0; i < 3; i++) s += A[Math.floor(Math.random() * A.length)];
  return s + ' ' + String(1000 + Math.floor(Math.random() * 9000)).slice(0, 3 + (plateN++ % 2));
}

// ---------- Vehicle ----------
export class Vehicle {
  constructor(scene, type, color, quality) {
    this.type = type;
    this.def = TYPES[type];
    const def = this.def;
    const S = shared(quality);
    const G = buildTypeGeo(type);
    this.root = new THREE.Group();
    this.body = new THREE.Group();
    this.root.add(this.body);
    const paintMat = S.phys
      ? new THREE.MeshPhysicalMaterial({ color, metalness: 0.55, roughness: 0.32, clearcoat: 1, clearcoatRoughness: 0.06 })
      : new THREE.MeshStandardMaterial({ color, metalness: 0.55, roughness: 0.25 });
    this.paint = paintMat;
    this.baseColor = new THREE.Color(color);
    this.tailMat = new THREE.MeshStandardMaterial({ color: 0x5a0606, emissive: 0xff1010, emissiveIntensity: 0.25, roughness: 0.2 });
    const add = (geo, mat, cast) => { if (!geo) return null; const m = new THREE.Mesh(geo, mat); m.castShadow = cast && quality.shadows; this.body.add(m); return m; };
    add(G.paint, paintMat, true);
    add(G.glass, S.glass, false);
    add(G.trim, S.trim, false);
    add(G.head, S.head, false);
    add(G.tail, this.tailMat, false);
    add(G.inter, S.interior, false);
    add(G.dash, S.dash, false);
    // license plate
    const pl = new THREE.Mesh(new THREE.PlaneGeometry(0.52, 0.12 * 2.2), new THREE.MeshStandardMaterial({ map: plate(randomPlate()), roughness: 0.5 }));
    pl.position.set(0, G.plateY, -def.L / 2 - 0.035); pl.rotation.y = Math.PI;
    this.body.add(pl);
    if (def.police) {
      const bar = new THREE.Group();
      const base = new THREE.Mesh(new THREE.BoxGeometry(1.2, 0.08, 0.3), S.trim); bar.add(base);
      this.redM = S.red.clone(); this.blueM = S.blue.clone();
      const r = new THREE.Mesh(new THREE.BoxGeometry(0.55, 0.12, 0.26), this.redM); r.position.set(0.3, 0.08, 0); bar.add(r);
      const b = new THREE.Mesh(new THREE.BoxGeometry(0.55, 0.12, 0.26), this.blueM); b.position.set(-0.3, 0.08, 0); bar.add(b);
      bar.position.set(0, def.cabin[2][1] + 0.08, -0.5);
      this.body.add(bar);
      for (const sx of [-1, 1]) {
        const d = new THREE.Mesh(new THREE.PlaneGeometry(1.3, 0.32), S.decal);
        d.position.set(sx * (def.W / 2 - 0.02), 0.68, -0.1); d.rotation.y = sx * Math.PI / 2;
        this.body.add(d);
      }
    }
    scene.add(this.root);
    // physics state
    this.pos = new THREE.Vector3();
    this.heading = 0; this.vx = 0; this.vz = 0; this.angVel = 0;
    this.throttle = 0; this.steerIn = 0; this.handbrake = false;
    this.steer = 0; this.spin = 0; this.rpm = 0; this.slip = 0;
    this.roll = 0; this.pitch = 0; this.bounce = 0; this.vy = 0;
    this.health = 100; this.wrecked = false;
    this.driver = null; // 'player' | 'ai' | null
    this.ai = null;
    this.npc = null; // seated human mesh
    this.lastImpact = 0;
    this.r = def.W / 2;
    this.mass = def.mass;
    this.active = true;
    this.lastUsed = -1e9;
  }

  place(x, z, h) {
    this.pos.set(x, 0, z); this.heading = h; this.vx = this.vz = 0; this.angVel = 0;
    this.health = 100; this.wrecked = false;
    this.paint.color.copy(this.baseColor);
    this.syncRoot();
  }
  setColor(c) { this.baseColor.set(c); this.paint.color.set(c); }
  get speed() { return Math.hypot(this.vx, this.vz); }
  get fwdSpeed() { return this.vx * Math.sin(this.heading) + this.vz * Math.cos(this.heading); }

  update(dt, world) {
    const def = this.def;
    const sh = Math.sin(this.heading), ch = Math.cos(this.heading);
    let vF = this.vx * sh + this.vz * ch;
    let vR = this.vx * -ch + this.vz * sh; // right vector = (-cos, sin)
    const thr = this.wrecked ? 0 : this.throttle;
    // engine / brakes
    if (thr > 0) {
      if (vF < -0.5) vF += 18 * thr * dt;
      else vF += def.accel * thr * Math.max(0, 1 - Math.pow(Math.max(0, vF) / def.maxV, 2)) * dt;
    } else if (thr < 0) {
      if (vF > 0.5) vF += 20 * thr * dt;
      else vF = Math.max(-12, vF + 6 * thr * dt);
    } else {
      vF -= Math.sign(vF) * Math.min(Math.abs(vF), 1.6 * dt);
    }
    if (this.handbrake) vF -= Math.sign(vF) * Math.min(Math.abs(vF), 7 * dt);
    vF -= vF * Math.abs(vF) * 0.0012 * dt;
    // lateral grip
    const grip = this.handbrake ? 1.4 : def.grip * (Math.abs(vR) > 6 ? 0.55 : 1);
    const vRn = vR * Math.exp(-grip * dt);
    this.slip = Math.abs(vR) > 2.5 || (this.handbrake && Math.abs(vF) > 6) ? Math.min(1, Math.abs(vR) / 8 + (this.handbrake ? 0.4 : 0)) : 0;
    vR = vRn;
    // steering
    const target = this.steerIn * def.steer / (1 + Math.abs(vF) * 0.035);
    this.steer += (target - this.steer) * Math.min(1, dt * 8);
    const wb = def.fw - def.rw;
    let yawT = vF * Math.tan(this.steer) / wb;
    if (this.handbrake) yawT *= 1.35;
    this.angVel += (yawT - this.angVel) * Math.min(1, dt * (this.handbrake ? 4 : 9));
    this.heading += this.angVel * dt;
    const sh2 = Math.sin(this.heading), ch2 = Math.cos(this.heading);
    this.vx = sh2 * vF + -ch2 * vR;
    this.vz = ch2 * vF + sh2 * vR;
    this.pos.x += this.vx * dt; this.pos.z += this.vz * dt;
    // ground
    const gy = world.groundY(this.pos.x, this.pos.z);
    const gyMax = Math.max(gy, world.groundY(this.pos.x + sh2 * 1.5, this.pos.z + ch2 * 1.5), world.groundY(this.pos.x - sh2 * 1.5, this.pos.z - ch2 * 1.5));
    const ty = (gy + gyMax) / 2;
    if (this.pos.y > ty + 0.05) { this.vy -= 18 * dt; this.pos.y += this.vy * dt; if (this.pos.y < ty) { this.pos.y = ty; this.bounce += Math.min(0.12, -this.vy * 0.02); this.vy = 0; } }
    else { if (ty - this.pos.y > 0.03) this.bounce += (ty - this.pos.y) * 0.6; this.pos.y = ty; this.vy = 0; }
    // visuals
    const accF = (vF - (this._lastVF ?? vF)) / Math.max(dt, 1e-3);
    this._lastVF = vF;
    this.pitch += ((-accF * 0.004) - this.pitch) * Math.min(1, dt * 5);
    const latA = this.angVel * vF;
    this.roll += ((latA * 0.006) - this.roll) * Math.min(1, dt * 5);
    this.roll = Math.max(-0.09, Math.min(0.09, this.roll));
    this.pitch = Math.max(-0.05, Math.min(0.05, this.pitch));
    this.bounce *= Math.exp(-dt * 6);
    this.spin += vF / def.wr * dt;
    this.rpm = Math.abs(vF) / def.maxV;
    this.syncRoot();
  }

  syncRoot() {
    this.root.position.copy(this.pos);
    this.root.rotation.y = this.heading;
    this.body.rotation.set(this.pitch, 0, this.roll);
    this.body.position.y = this.bounce * Math.sin(performance.now() * 0.03) * 0.5;
    this.root.updateMatrixWorld(true);
  }

  pushWheels(ws) {
    const d = this.def;
    const ww = 0.24 + (d.wr - 0.32) * 0.5;
    const x = d.W / 2 - 0.2;
    const m = this.root.matrixWorld;
    ws.push(m, x, d.wr, d.fw, this.steer, this.spin, false, d.wr, ww);
    ws.push(m, -x, d.wr, d.fw, this.steer, this.spin, true, d.wr, ww);
    ws.push(m, x, d.wr, d.rw, 0, this.spin, false, d.wr, ww);
    ws.push(m, -x, d.wr, d.rw, 0, this.spin, true, d.wr, ww);
  }

  // three sample circles along the car
  circles(out) {
    const sh = Math.sin(this.heading), ch = Math.cos(this.heading);
    const o = this.def.L / 2 - this.r;
    out[0].set(this.pos.x + sh * o, this.pos.z + ch * o);
    out[1].set(this.pos.x, this.pos.z);
    out[2].set(this.pos.x - sh * o, this.pos.z - ch * o);
    return out;
  }

  damage(amount) {
    if (this.wrecked) return;
    this.health -= amount;
    if (this.health <= 0) {
      this.health = 0; this.wrecked = true;
      this.paint.color.copy(this.baseColor).multiplyScalar(0.18);
    }
  }

  setLights(night, braking) {
    this.tailMat.emissiveIntensity = braking ? 2.5 : 0.25 + night * 1.0;
  }

  setVisible(v) { this.root.visible = v; this.active = v; }
}

export function randomType(r = Math.random) {
  const x = r();
  if (x < 0.3) return 'sedan';
  if (x < 0.55) return 'suv';
  if (x < 0.72) return 'pickup';
  if (x < 0.86) return 'sports';
  return 'convertible';
}
export function randomPaint(r = Math.random) { return PAINTS[Math.floor(r() * PAINTS.length)]; }
