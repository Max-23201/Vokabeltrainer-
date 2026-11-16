// City generation: roads, blocks, buildings, beach, canals, props, collision
import * as THREE from 'three';
import { GeoBatch, ChunkedBatches, mat4 } from './geo.js';
import * as T from './textures.js';
import { buildPalm, buildTree, PlantSet } from './vegetation.js';

export const P = 72;          // grid pitch
export const HALF = 8;        // half road width
export const N = 5;           // nodes from -N..N
export const EXT = N * P;     // 360
export const SIDE = 3.5;      // sidewalk width
export const BLOCK = P - 2 * HALF; // 56
export const LANES = [1.75, 5.25];
export const BEACH_X = EXT + HALF; // 368
export const SHORE_X = 421;
export const PIER = { x0: 404, x1: 520, z0: -5, z1: 5, y: 0.6 };

const BAY = 3.2, FLOOR = 3.4, US = BAY * 8, VS = FLOOR * 8;

export function lightState(axis, t) {
  const c = t % 23;
  if (axis === 0) return c < 9 ? 'G' : c < 11 ? 'Y' : 'R';
  return c < 11.5 ? 'R' : c < 20.5 ? 'G' : c < 22.5 ? 'Y' : 'R';
}

export const DIRS = [[1, 0], [0, 1], [-1, 0], [0, -1]]; // E,S,W,N  (x,z)
export function rightOf(d) { const [fx, fz] = DIRS[d]; return [-fz, fx]; }

function districtOf(bx, bz) {
  const k = bx + ',' + bz;
  if (k === '9,5') return 'lot';
  if (['7,6', '1,2', '8,1', '4,4'].includes(k)) return 'park';
  if (bx === 9) return 'beach';
  if (bx >= 3 && bx <= 6 && bz >= 1 && bz <= 4) return 'downtown';
  if (bz >= 7 && bx <= 6) return 'canal';
  if (bx === 0 && bz <= 6) return 'industrial';
  if ((bx >= 2 && bx <= 7 && bz >= 0 && bz <= 6) || bx === 8) return 'midrise';
  return 'residential';
}

export const DISTRICT_NAMES = {
  lot: 'Ocean Drive', park: 'Palmenpark', beach: 'Hotelmeile', downtown: 'Downtown', canal: 'Kanalviertel',
  industrial: 'Hafen', midrise: 'Little Havana', residential: 'Coral Heights',
};

export class World {
  constructor(scene, quality) {
    this.scene = scene;
    this.q = quality;
    this.boxes = [];
    this.grid = new Map();
    this.cell = 24;
    this.stamp = 0;
    this.blocks = [];
    this.parkingSpots = [];
    this.destinations = [];
    this.nightMats = [];
    this.time = 0;
    this.r = T.rng(1234);
    this.makeMaterials();
    this.build();
  }

  // ---------- materials ----------
  makeMaterials() {
    const M = {};
    const std = (o) => new THREE.MeshStandardMaterial(o);
    const asphalt = T.asphalt(); asphalt.repeat.set(1, 1);
    M.asphalt = std({ map: asphalt, roughness: 0.92, color: 0xffffff });
    M.sidewalk = std({ map: T.concrete(128), roughness: 0.9 });
    M.plaza = std({ map: T.concrete(64, '#cfc6b4'), roughness: 0.85 });
    M.curb = std({ color: 0xa9a59c, roughness: 0.9 });
    M.grass = std({ map: T.grass(), roughness: 1 });
    M.sand = std({ map: T.sand(), roughness: 1 });
    M.roof = std({ map: T.gravelRoof(), roughness: 1 });
    M.terracotta = std({ map: T.terracotta(), roughness: 0.8 });
    M.wood = std({ map: T.wood(), roughness: 0.85 });
    M.metal = std({ color: 0x55595e, roughness: 0.5, metalness: 0.7 });
    M.lightMetal = std({ color: 0xb8bcc0, roughness: 0.45, metalness: 0.6 });
    M.white = std({ color: 0xf3f1ec, roughness: 0.7 });
    M.hedge = std({ color: 0x3d5e2a, roughness: 1 });
    M.pool = std({ color: 0x3fc3d8, roughness: 0.08, metalness: 0.1 });
    M.laneY = std({ color: 0xe0b52a, roughness: 0.7, polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -2 });
    M.laneW = std({ color: 0xe8e8e4, roughness: 0.7, polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -2 });
    M.lotLines = M.laneW;
    M.lamp = std({ color: 0xfff1d0, emissive: 0xffd9a0, emissiveIntensity: 0, roughness: 0.4 });
    M.helipad = std({ map: T.helipad(), roughness: 0.85 });
    M.glassRail = std({ color: 0xa8c8d8, roughness: 0.1, metalness: 0.3, transparent: true, opacity: 0.45 });
    M.ferris = std({ color: 0xf5f5f5, roughness: 0.4, metalness: 0.5 });
    M.cabin = std({ color: 0xd83a3a, roughness: 0.5 });
    M.boat = std({ color: 0xf8f8f8, roughness: 0.35 });
    M.boatBlue = std({ color: 0x1d4d7a, roughness: 0.4 });
    M.container = [0xb5402c, 0x2b5d8a, 0x3e7a43, 0xc9902c, 0x6b6e72].map(c => std({ color: c, roughness: 0.7, metalness: 0.3 }));
    M.crane = std({ color: 0xd9a422, roughness: 0.6, metalness: 0.4 });
    M.umbrella = [0xe94f37, 0xf6f1e9, 0x2a9d8f, 0xf4a261].map(c => std({ color: c, roughness: 0.8, side: THREE.DoubleSide }));
    M.sign = std({ map: T.decalText('HOSPITAL', '#ffffff', '#c62828'), roughness: 0.6 });
    M.signPD = std({ map: T.decalText('POLICE', '#14315c', '#ffffff'), roughness: 0.6 });

    // traffic light bulbs per axis/color
    M.tl = {};
    const tlCol = { R: 0xff2a1a, Y: 0xffb000, G: 0x22ff66 };
    for (const ax of [0, 1]) for (const k of ['R', 'Y', 'G']) {
      M.tl[ax + k] = std({ color: 0x222222, emissive: tlCol[k], emissiveIntensity: 0.05 });
    }

    // facades
    const fac = (type, seed, opts = {}) => {
      const f = T.facade(type, seed);
      const m = std({ map: f.map, emissiveMap: f.emissive, emissive: 0xffffff, emissiveIntensity: 0, roughness: opts.rough ?? 0.85, metalness: opts.metal ?? 0, color: opts.color ?? 0xffffff });
      this.nightMats.push(m);
      return m;
    };
    M.f_glass = fac('glass', 1, { rough: 0.12, metal: 0.65 });
    M.f_glass2 = fac('glass', 2, { rough: 0.15, metal: 0.6, color: 0xc8e0e8 });
    M.f_office = fac('office', 3);
    M.f_hotel = fac('hotel', 4, { rough: 0.6 });
    M.f_brick = fac('brick', 5);
    M.f_warehouse = fac('warehouse', 6, { rough: 0.6, metal: 0.3 });
    M.f_house = fac('house', 7);
    const decoTex = T.facade('deco', 8);
    M.deco = [0xf7b6c2, 0xa8e6cf, 0xfff1a8, 0xa6d8f2, 0xffd0a8, 0xffffff, 0xd9c2f0].map(c => {
      const m = std({ map: decoTex.map, emissiveMap: decoTex.emissive, emissive: 0xffffff, emissiveIntensity: 0, color: c, roughness: 0.75 });
      this.nightMats.push(m); return m;
    });
    M.houseTint = [0xfff5e6, 0xf6e0c8, 0xe8f0f8, 0xf8e8e8, 0xeef6e8, 0xfff8d8].map(c => {
      const m = std({ map: M.f_house.map, emissiveMap: M.f_house.emissiveMap, emissive: 0xffffff, emissiveIntensity: 0, color: c, roughness: 0.85 });
      this.nightMats.push(m); return m;
    });
    M.water = std({ color: 0x1f6f86, roughness: 0.06, metalness: 0.0, normalMap: T.waterNormal(), normalScale: new THREE.Vector2(0.45, 0.45) });
    M.water.normalMap.repeat.set(60, 60);
    M.foam = new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.35, depthWrite: false });
    this.M = M;

    // flatten material registry for chunk builder
    this.matReg = {};
    for (const k in M) {
      if (Array.isArray(M[k])) M[k].forEach((m, i) => this.matReg[k + i] = m);
      else if (M[k] instanceof THREE.Material) this.matReg[k] = M[k];
    }
    for (const k in M.tl) this.matReg['tl' + k] = M.tl[k];
  }

  // ---------- collision ----------
  addBox(x0, z0, x1, z1, h = 20, kind = 'wall') {
    const b = { x0: Math.min(x0, x1), z0: Math.min(z0, z1), x1: Math.max(x0, x1), z1: Math.max(z0, z1), h, kind, s: 0 };
    this.boxes.push(b);
    const c = this.cell;
    for (let i = Math.floor(b.x0 / c); i <= Math.floor(b.x1 / c); i++)
      for (let j = Math.floor(b.z0 / c); j <= Math.floor(b.z1 / c); j++) {
        const k = i + ',' + j;
        if (!this.grid.has(k)) this.grid.set(k, []);
        this.grid.get(k).push(b);
      }
    return b;
  }
  query(x, z, r, out = []) {
    out.length = 0;
    const c = this.cell; this.stamp++;
    for (let i = Math.floor((x - r) / c); i <= Math.floor((x + r) / c); i++)
      for (let j = Math.floor((z - r) / c); j <= Math.floor((z + r) / c); j++) {
        const l = this.grid.get(i + ',' + j);
        if (!l) continue;
        for (const b of l) if (b.s !== this.stamp) { b.s = this.stamp; out.push(b); }
      }
    return out;
  }
  // resolve circle against boxes. returns {nx,nz,pen} of strongest hit or null; mutates p
  collideCircle(p, r, y = 0, out) {
    const list = this.query(p.x, p.z, r + 1, this._q || (this._q = []));
    let hit = null;
    for (const b of list) {
      if (y > b.h) continue;
      const qx = Math.max(b.x0, Math.min(p.x, b.x1)), qz = Math.max(b.z0, Math.min(p.z, b.z1));
      let dx = p.x - qx, dz = p.z - qz;
      let d2 = dx * dx + dz * dz;
      if (d2 >= r * r) continue;
      let nx, nz, pen;
      if (d2 > 1e-8) {
        const d = Math.sqrt(d2); nx = dx / d; nz = dz / d; pen = r - d;
      } else {
        // inside: push along min axis
        const l = p.x - b.x0, rr = b.x1 - p.x, t = p.z - b.z0, bt = b.z1 - p.z;
        const m = Math.min(l, rr, t, bt);
        if (m === l) { nx = -1; nz = 0; pen = l + r; } else if (m === rr) { nx = 1; nz = 0; pen = rr + r; }
        else if (m === t) { nx = 0; nz = -1; pen = t + r; } else { nx = 0; nz = 1; pen = bt + r; }
      }
      p.x += nx * pen; p.z += nz * pen;
      if (!hit || pen > hit.pen) hit = { nx, nz, pen, box: b };
    }
    return hit;
  }
  lineBlocked(ax, az, bx, bz, minH = 4) {
    const dx = bx - ax, dz = bz - az, len = Math.hypot(dx, dz);
    const steps = Math.ceil(len / 8);
    this.stamp++;
    const st = this.stamp;
    for (let s = 0; s <= steps; s++) {
      const t = s / steps;
      const x = ax + dx * t, z = az + dz * t;
      const l = this.grid.get(Math.floor(x / this.cell) + ',' + Math.floor(z / this.cell));
      if (!l) continue;
      for (const b of l) {
        if (b.s === st || b.h < minH) continue;
        b.s = st;
        // slab test
        let t0 = 0, t1 = 1;
        if (Math.abs(dx) < 1e-6) { if (ax < b.x0 || ax > b.x1) continue; }
        else { let a = (b.x0 - ax) / dx, c = (b.x1 - ax) / dx; if (a > c) [a, c] = [c, a]; t0 = Math.max(t0, a); t1 = Math.min(t1, c); }
        if (Math.abs(dz) < 1e-6) { if (az < b.z0 || az > b.z1) continue; }
        else { let a = (b.z0 - az) / dz, c = (b.z1 - az) / dz; if (a > c) [a, c] = [c, a]; t0 = Math.max(t0, a); t1 = Math.min(t1, c); }
        if (t0 <= t1) return true;
      }
    }
    return false;
  }

  groundY(x, z) {
    if (x >= PIER.x0 && x <= PIER.x1 && z >= PIER.z0 && z <= PIER.z1) return PIER.y;
    const L = EXT + HALF;
    if (Math.abs(x) <= L && Math.abs(z) <= L) {
      const mx = ((x + EXT) % P + P) % P, mz = ((z + EXT) % P + P) % P;
      if (mx > HALF && mx < P - HALF && mz > HALF && mz < P - HALF) return 0.15;
      return 0;
    }
    if (x > L) return this.sandY(x);
    return 0.15;
  }
  sandY(x) {
    if (x < 376) return 0.15;
    if (x < 405) return 0.12;
    return 0.12 - (x - 405) / 35 * 2.6;
  }
  isRoad(x, z) {
    const L = EXT + HALF;
    if (Math.abs(x) > L || Math.abs(z) > L) return false;
    const mx = ((x + EXT) % P + P) % P, mz = ((z + EXT) % P + P) % P;
    return mx <= HALF || mx >= P - HALF || mz <= HALF || mz >= P - HALF;
  }
  districtAt(x, z) {
    if (x > BEACH_X) return 'Strand';
    const bx = Math.floor((x + EXT) / P), bz = Math.floor((z + EXT) / P);
    if (bx < 0 || bz < 0 || bx > 9 || bz > 9) return 'Küste';
    return DISTRICT_NAMES[districtOf(bx, bz)];
  }

  // ---------- build ----------
  build() {
    const cb = this.cb = new ChunkedBatches(144);
    const r = this.r;
    this.palms = new PlantSet(this.scene, buildPalm());
    this.trees = new PlantSet(this.scene, buildTree());
    const density = this.q.plants;

    this.buildRoads(cb);
    for (let bx = 0; bx < 10; bx++) for (let bz = 0; bz < 10; bz++) {
      const x0 = -EXT + bx * P + HALF, z0 = -EXT + bz * P + HALF;
      const blk = { bx, bz, x0, z0, x1: x0 + BLOCK, z1: z0 + BLOCK, cx: x0 + BLOCK / 2, cz: z0 + BLOCK / 2, d: districtOf(bx, bz) };
      this.blocks.push(blk);
      this.buildBlock(cb, blk, density);
    }
    this.buildCoast(cb, density);
    this.buildStreetFurniture(cb);

    const shadowCfg = {};
    for (const k in this.matReg) shadowCfg[k] = { cast: false, receive: true };
    for (const k of Object.keys(this.matReg)) {
      if (k.startsWith('f_') || k.startsWith('deco') || k.startsWith('houseTint') || ['roof', 'terracotta', 'white', 'metal', 'lightMetal', 'hedge', 'container0', 'container1', 'container2', 'container3', 'container4', 'crane', 'ferris', 'boat', 'wood'].includes(k)) shadowCfg[k].cast = true;
    }
    shadowCfg.laneY = shadowCfg.laneW = { cast: false, receive: true };
    cb.buildInto(this.scene, this.matReg, this.q.shadows ? shadowCfg : {});
    this.palms.build(this.q.shadows);
    this.trees.build(this.q.shadows);

    // water
    const water = new THREE.Mesh(new THREE.PlaneGeometry(6000, 6000), this.M.water);
    water.rotation.x = -Math.PI / 2; water.position.y = -1.0;
    water.receiveShadow = false;
    this.scene.add(water);
    this.water = water;
    // foam strip along shore
    const foam = new THREE.Mesh(new THREE.PlaneGeometry(3, 2 * (EXT + 20), 1, 1), this.M.foam);
    foam.rotation.x = -Math.PI / 2; foam.position.set(SHORE_X + 1, -0.97, 0);
    this.scene.add(foam); this.foam = foam;

    this.buildFerris();
    this.buildMinimap();
    // fake light pools under street lamps (visible at night)
    const glow = T.radialGlow();
    this.poolMat = new THREE.MeshBasicMaterial({ map: glow, color: 0xffc27a, transparent: true, opacity: 0, depthWrite: false, blending: THREE.AdditiveBlending, polygonOffset: true, polygonOffsetFactor: -6 });
    const pg = new THREE.PlaneGeometry(11, 11); pg.rotateX(-Math.PI / 2);
    const pools = new THREE.InstancedMesh(pg, this.poolMat, this.lampHeads.length);
    this.lampHeads.forEach(([x, z], i) => pools.setMatrixAt(i, mat4(x, 0.05, z)));
    pools.computeBoundingSphere();
    pools.visible = false;
    this.scene.add(pools); this.pools = pools;
  }

  buildRoads(cb) {
    // asphalt pieces: intersections and segments
    for (let i = -N; i <= N; i++) for (let j = -N; j <= N; j++) {
      const x = i * P, z = j * P;
      cb.get('asphalt', x, z).top(x, z, 2 * HALF, 2 * HALF, 0, 8);
      if (i < N) {
        cb.get('asphalt', x + P / 2, z).top(x + P / 2, z, P - 2 * HALF, 2 * HALF, 0, 8);
        this.laneMarks(cb, x + HALF, z, x + P - HALF, z, 0);
      }
      if (j < N) {
        cb.get('asphalt', x, z + P / 2).top(x, z + P / 2, 2 * HALF, P - 2 * HALF, 0, 8);
        this.laneMarks(cb, x, z + HALF, x, z + P - HALF, 1);
      }
      // crosswalks on each approach
      for (let d = 0; d < 4; d++) {
        const [fx, fz] = DIRS[d];
        const ni = i + fx, nj = j + fz;
        if (Math.abs(ni) > N || Math.abs(nj) > N) continue;
        const wb = cb.get('laneW', x, z);
        for (let s = -6.5; s <= 6.5; s += 1.3) {
          const cx = x + fx * (HALF + 1.8) + (-fz) * s, cz = z + fz * (HALF + 1.8) + fx * s;
          const w = fx !== 0 ? 2.6 : 0.6, dd = fx !== 0 ? 0.6 : 2.6;
          wb.top(cx, cz, w, dd, 0.02, 4);
        }
      }
    }
  }

  laneMarks(cb, ax, az, bx, bz, axis) {
    const y = 0.02;
    const len = Math.hypot(bx - ax, bz - az);
    const mx = (ax + bx) / 2, mz = (az + bz) / 2;
    const yb = cb.get('laneY', mx, mz), wb = cb.get('laneW', mx, mz);
    const inner = 4.2; // keep crosswalk & stop line clear
    const L = len - 2 * inner;
    if (axis === 0) {
      yb.top(mx, mz - 0.18, L, 0.12, y); yb.top(mx, mz + 0.18, L, 0.12, y);
      for (const o of [-7.2, 7.2]) wb.top(mx, mz + o, L, 0.14, y);
      for (let s = ax + inner + 1; s < bx - inner - 2; s += 9) for (const o of [-3.5, 3.5]) wb.top(s + 1.5, mz + o, 3, 0.12, y);
      // stop lines (incoming lanes): at the end (bx) for +x traffic (right side z>0) and at start for -x traffic (z<0)
      wb.top(bx - inner + 0.3, mz + 3.6, 0.45, 7, y);
      wb.top(ax + inner - 0.3, mz - 3.6, 0.45, 7, y);
    } else {
      yb.top(mx - 0.18, mz, 0.12, L, y); yb.top(mx + 0.18, mz, 0.12, L, y);
      for (const o of [-7.2, 7.2]) wb.top(mx + o, mz, 0.14, L, y);
      for (let s = az + inner + 1; s < bz - inner - 2; s += 9) for (const o of [-3.5, 3.5]) wb.top(mx + o, s + 1.5, 0.12, 3, y);
      // +z traffic drives on x<0 side (right of +z is -x)
      wb.top(mx - 3.6, bz - inner + 0.3, 7, 0.45, y);
      wb.top(mx + 3.6, az + inner - 0.3, 7, 0.45, y);
    }
  }

  sidewalkBox(cb, x0, z0, x1, z1) {
    const cx = (x0 + x1) / 2, cz = (z0 + z1) / 2, w = x1 - x0, d = z1 - z0;
    cb.get('curb', cx, cz).walls(cx, cz, w, d, -2.2, 2.35, 4, 4);
    cb.get('sidewalk', cx, cz).top(cx, cz, w, d, 0.15, 6);
  }

  buildBlock(cb, b, density) {
    const r = this.r;
    const { x0, z0, x1, z1, cx, cz } = b;
    const lx0 = x0 + SIDE, lz0 = z0 + SIDE, lx1 = x1 - SIDE, lz1 = z1 - SIDE, lw = lx1 - lx0;
    if (b.d === 'canal') {
      const cw = 12;
      this.sidewalkBox(cb, x0, z0, x1, cz - cw / 2);
      this.sidewalkBox(cb, x0, cz + cw / 2, x1, z1);
      // bridges on east and west sidewalks
      for (const bx of [x0 + SIDE / 2, x1 - SIDE / 2]) {
        cb.get('sidewalk', bx, cz).top(bx, cz, SIDE, cw, 0.15, 6);
        cb.get('white', bx, cz).walls(bx, cz, SIDE, cw, -0.5, 0.65, 4, 4);
        for (const o of [-SIDE / 2 + 0.1, SIDE / 2 - 0.1]) cb.get('white', bx, cz).box(bx + o, 0.6, cz, 0.15, 0.9, cw, 2);
      }
      this.addBox(lx0, cz - cw / 2, lx1, cz + cw / 2, 0.8, 'water');
      for (const o of [-SIDE / 2 + 0.1, SIDE / 2 - 0.1]) for (const bx of [x0 + SIDE / 2, x1 - SIDE / 2]) this.addBox(bx + o - 0.1, cz - cw / 2, bx + o + 0.1, cz + cw / 2, 1);
      // lots
      cb.get('grass', cx, cz).top(cx, (lz0 + cz - cw / 2) / 2, lw, cz - cw / 2 - lz0, 0.16, 6);
      cb.get('grass', cx, cz).top(cx, (cz + cw / 2 + lz1) / 2, lw, lz1 - cz - cw / 2, 0.16, 6);
      // houses along both sides, docks and boats in canal
      const n = 3, pw = lw / n;
      for (let i = 0; i < n; i++) {
        const px = lx0 + pw * (i + 0.5);
        this.house(cb, px, (lz0 + cz - cw / 2) / 2 - 1.5, pw - 3, 13, -1);
        this.house(cb, px, (cz + cw / 2 + lz1) / 2 + 1.5, pw - 3, 13, 1);
        // docks
        for (const s of [-1, 1]) {
          const dz = cz + s * (cw / 2 - 1.2);
          cb.get('wood', px, dz).box(px, 0.1, dz, 6, 0.15, 2.4, 2);
          if (r() < 0.7) this.boat(cb, px + (r() - 0.5) * 3, cz + s * (cw / 2 - 3.8), r() > 0.5);
        }
        if (r() < 0.8 * density) this.palms.add(px + pw * 0.35, 0.15, cz - cw / 2 - 2, r() * 6, 0.7 + r() * 0.4);
        if (r() < 0.8 * density) this.palms.add(px - pw * 0.35, 0.15, cz + cw / 2 + 2, r() * 6, 0.7 + r() * 0.4);
      }
      this.streetPalms(b, density * 0.5);
      return;
    }
    this.sidewalkBox(cb, x0, z0, x1, z1);

    switch (b.d) {
      case 'downtown': {
        cb.get('plaza', cx, cz).top(cx, cz, lw, lw, 0.16, 4);
        const split = r() < 0.35 ? 1 : 2;
        const pw = lw / split;
        for (let i = 0; i < split; i++) for (let j = 0; j < split; j++) {
          const px = lx0 + pw * (i + 0.5), pz = lz0 + pw * (j + 0.5);
          const centerF = 1 - Math.min(1, Math.hypot(px + 0, pz + 110) / 260);
          const h = 30 + r() * 70 + centerF * 110 * r();
          const fw = pw - 3 - r() * 5, fd = pw - 3 - r() * 5;
          const facs = ['f_glass', 'f_glass', 'f_glass2', 'f_office', 'f_hotel'];
          const f = facs[Math.floor(r() * facs.length)];
          if (h > 60 && r() < 0.6) {
            this.building(cb, px, pz, pw - 2, pw - 2, 0.15, 12, 'f_office', true);
            this.building(cb, px, pz, fw * 0.8, fd * 0.8, 12.15, h - 12, f, true);
          } else this.building(cb, px, pz, fw, fd, 0.15, h, f, true);
          this.addBox(px - (pw - 2) / 2, pz - (pw - 2) / 2, px + (pw - 2) / 2, pz + (pw - 2) / 2, h + 1, 'building');
        }
        this.streetPalms(b, density);
        break;
      }
      case 'beach': {
        cb.get('plaza', cx, cz).top(cx, cz, lw, lw, 0.16, 4);
        const tall = (b.bz % 3 === 1);
        if (tall) {
          const h = 55 + r() * 45;
          this.building(cb, lx1 - 14, cz, 24, 30, 0.15, h, 'f_hotel', true);
          this.addBox(lx1 - 26, cz - 15, lx1 - 2, cz + 15, h, 'building');
          // pool deck
          cb.get('pool', lx0 + 10, cz).top(lx0 + 10, cz, 10, 18, 0.2, 4);
          cb.get('white', lx0 + 10, cz).walls(lx0 + 10, cz, 11, 19, 0.15, 0.1, 4, 4);
        } else {
          const n = 3, pd = lw / n;
          for (let i = 0; i < n; i++) {
            const pz = lz0 + pd * (i + 0.5);
            const w = 22 + r() * 12, d = pd - 2;
            const h = FLOOR * (3 + Math.floor(r() * 4)) + 1;
            const m = 'deco' + Math.floor(r() * 7);
            this.decoHotel(cb, lx1 - w / 2 - 1, pz, w, d, h, m);
            this.addBox(lx1 - w - 1, pz - d / 2, lx1 - 1, pz + d / 2, h + 3, 'building');
          }
        }
        this.streetPalms(b, density * 1.3);
        break;
      }
      case 'midrise': {
        cb.get('plaza', cx, cz).top(cx, cz, lw, lw, 0.16, 4);
        const isHospital = b.bx === 6 && b.bz === 6, isPD = b.bx === 2 && b.bz === 5;
        const facs = ['f_brick', 'f_office', 'f_house', 'deco1', 'deco2', 'deco3', 'deco0', 'deco4', 'f_brick'];
        const n = 2;
        const pw = lw / n;
        for (let i = 0; i < n; i++) for (let j = 0; j < n; j++) {
          const px = lx0 + pw * (i + 0.5), pz = lz0 + pw * (j + 0.5);
          const fw = pw - 2 - r() * 4, fd = pw - 2 - r() * 6;
          let h = FLOOR * (2 + Math.floor(r() * 5)) + 0.6;
          let f = facs[Math.floor(r() * facs.length)];
          if (isHospital || isPD) { h = FLOOR * 5; f = isHospital ? 'f_hotel' : 'f_office'; }
          this.building(cb, px, pz, fw, fd, 0.15, h, f, false);
          this.addBox(px - fw / 2, pz - fd / 2, px + fw / 2, pz + fd / 2, h + 2, 'building');
        }
        if (isHospital || isPD) {
          const m = isHospital ? 'sign' : 'signPD';
          cb.get(m, cx, cz).quad([cx - 6, 12, lz1 - 1.6], [cx + 6, 12, lz1 - 1.6], [cx + 6, 15, lz1 - 1.6], [cx - 6, 15, lz1 - 1.6], [0, 0, 1], [0, 0], [1, 0], [1, 1], [0, 1]);
          if (isHospital) this.hospital = { x: cx, z: z1 - 1.5 }; else this.policeStation = { x: cx, z: z1 - 1.5 };
        }
        this.streetPalms(b, density * 0.8);
        break;
      }
      case 'industrial': {
        cb.get('asphalt', cx, cz).top(cx, cz, lw, lw, 0.16, 8);
        const w = 30, d = 22, h = 10 + r() * 4;
        this.building(cb, lx1 - w / 2 - 2, cz - 8, w, d, 0.15, h, 'f_warehouse', false);
        this.addBox(lx1 - w - 2, cz - 8 - d / 2, lx1 - 2, cz - 8 + d / 2, h, 'building');
        // containers
        for (let i = 0; i < 6; i++) for (let s = 0; s < 1 + Math.floor(r() * 3); s++) {
          const x = lx0 + 3 + i * 2.6, z = lz1 - 8;
          const m = 'container' + Math.floor(r() * 5);
          cb.get(m, x, z).box(x, 0.15 + 1.3 + s * 2.6, z, 2.4, 2.6, 6, 3);
        }
        this.addBox(lx0 + 1.5, lz1 - 11.2, lx0 + 3 + 5 * 2.6 + 1.3, lz1 - 4.8, 8, 'building');
        if (b.bz % 2 === 0) this.crane(cb, -EXT - HALF - 4, cz);
        break;
      }
      case 'park': {
        cb.get('grass', cx, cz).top(cx, cz, lw, lw, 0.16, 6);
        cb.get('plaza', cx, cz).top(cx, cz, lw, 3.5, 0.17, 4);
        cb.get('plaza', cx, cz).top(cx, cz, 3.5, lw, 0.17, 4);
        if (b.bx === 7 && b.bz === 6) {
          cb.get('helipad', cx, cz).top(cx + 11, cz - 11, 18, 18, 0.2, 18);
          this.helipad = { x: cx + 11, z: cz - 11 };
        } else {
          // fountain
          cb.get('white', cx, cz).walls(cx, cz, 8, 8, 0.15, 0.6, 4, 4);
          cb.get('pool', cx, cz).top(cx, cz, 7.6, 7.6, 0.6, 4);
          cb.get('white', cx, cz).box(cx, 1.2, cz, 0.8, 1.6, 0.8, 1);
          this.addBox(cx - 4, cz - 4, cx + 4, cz + 4, 0.8);
        }
        for (let i = 0; i < 12 * density; i++) {
          const x = lx0 + 3 + r() * (lw - 6), z = lz0 + 3 + r() * (lw - 6);
          if (Math.abs(x - cx) < 4 || Math.abs(z - cz) < 4) continue;
          if (this.helipad && Math.abs(x - this.helipad.x) < 12 && Math.abs(z - this.helipad.z) < 12) continue;
          if (r() < 0.5) this.trees.add(x, 0.15, z, r() * 6, 0.8 + r() * 0.5);
          else this.palms.add(x, 0.15, z, r() * 6, 0.7 + r() * 0.5);
          this.addBox(x - 0.3, z - 0.3, x + 0.3, z + 0.3, 6, 'tree');
        }
        // benches
        for (let i = 0; i < 4; i++) {
          const bx = cx + (i < 2 ? -8 : 8), bz = cz + (i % 2 ? 3 : -3);
          cb.get('wood', bx, bz).box(bx, 0.6, bz, 2, 0.1, 0.5, 1);
        }
        this.streetPalms(b, density * 0.6);
        break;
      }
      case 'lot': {
        cb.get('asphalt', cx, cz).top(cx, cz, lw, lw, 0.16, 8);
        for (let row = 0; row < 3; row++) {
          const rx = lx0 + 8 + row * 15;
          for (let k = 0; k < 14; k++) {
            const z = lz0 + 2 + k * 3.2;
            cb.get('laneW', rx, z).top(rx, z, 5.5, 0.12, 0.18, 4);
            if (k < 13 && (row + k) % 3 !== 0) this.parkingSpots.push({ x: rx + (row === 1 ? 0 : 0), z: z + 1.6, h: row % 2 ? -Math.PI / 2 : Math.PI / 2, lot: true });
          }
        }
        // palms in planters along the edge
        for (let k = 0; k < 6; k++) this.palms.add(lx1 - 1, 0.15, lz0 + 4 + k * 8.5, r() * 6, 0.9 + r() * 0.3);
        this.spawn = { x: lx1 - 5.5, z: cz - 9 };
        this.streetPalms(b, density);
        break;
      }
      default: { // residential
        cb.get('grass', cx, cz).top(cx, cz, lw, lw, 0.16, 6);
        const pw = lw / 2;
        for (let i = 0; i < 2; i++) for (let j = 0; j < 2; j++) {
          const px = lx0 + pw * (i + 0.5), pz = lz0 + pw * (j + 0.5);
          const face = j === 0 ? -1 : 1; // front toward street
          const hz = pz + face * 2;
          this.house(cb, px, hz, 11 + r() * 4, 9 + r() * 3, face);
          // pool behind
          if (r() < 0.5) {
            const qz = pz - face * 7.5;
            cb.get('white', px, qz).walls(px + 1, qz, 7, 4, 0.15, 0.08, 4, 4);
            cb.get('white', px, qz).top(px + 1, qz, 7, 4, 0.2, 4);
            cb.get('pool', px, qz).top(px + 1, qz, 6, 3, 0.22, 4);
          }
          // driveway + parking spot
          const dz = pz + face * (pw / 2 - 3);
          cb.get('plaza', px, dz).top(px - pw / 2 + 4, dz, 3.4, 6, 0.17, 4);
          if (r() < 0.6) this.parkingSpots.push({ x: px - pw / 2 + 4, z: dz, h: face > 0 ? 0 : Math.PI });
          // hedge along back side
          const hz2 = pz - face * (pw / 2 - 0.4);
          cb.get('hedge', px, hz2).box(px, 0.75, hz2, pw - 1, 1.2, 0.8, 2);
          if (r() < 0.7 * density) { const tx = px + pw / 2 - 2, tz = pz - face * 6; this.palms.add(tx, 0.15, tz, r() * 6, 0.6 + r() * 0.5); this.addBox(tx - 0.3, tz - 0.3, tx + 0.3, tz + 0.3, 6, 'tree'); }
          if (r() < 0.4 * density) { const tx = px - pw / 2 + 2, tz = pz - face * 5; this.trees.add(tx, 0.15, tz, r() * 6, 0.6 + r() * 0.4); this.addBox(tx - 0.3, tz - 0.3, tx + 0.3, tz + 0.3, 6, 'tree'); }
        }
        this.streetPalms(b, density * 0.7);
      }
    }
  }

  streetPalms(b, density) {
    const r = this.r;
    const o = 1.2;
    for (const [ax, az, bx, bz] of [[b.x0 + o, b.z0 + o, b.x1 - o, b.z0 + o], [b.x0 + o, b.z1 - o, b.x1 - o, b.z1 - o], [b.x0 + o, b.z0 + o, b.x0 + o, b.z1 - o], [b.x1 - o, b.z0 + o, b.x1 - o, b.z1 - o]]) {
      const len = Math.hypot(bx - ax, bz - az);
      for (let s = 7; s < len - 4; s += 13) {
        if (r() > density) continue;
        const t = s / len;
        const x = ax + (bx - ax) * t, z = az + (bz - az) * t;
        this.palms.add(x, 0.15, z, r() * 6.28, 0.85 + r() * 0.45);
        this.addBox(x - 0.28, z - 0.28, x + 0.28, z + 0.28, 9, 'tree');
      }
    }
  }

  building(cb, cx, cz, w, d, y0, h, fac, details) {
    cb.get(fac, cx, cz).walls(cx, cz, w, d, y0, h, US, VS);
    cb.get('roof', cx, cz).top(cx, cz, w, d, y0 + h, 4);
    // parapet
    const pb = cb.get('white', cx, cz);
    pb.walls(cx, cz, w + 0.3, d + 0.3, y0 + h - 0.1, 0.9, 4, 4);
    pb.top(cx, cz - d / 2, w + 0.3, 0.3, y0 + h + 0.8, 1); pb.top(cx, cz + d / 2, w + 0.3, 0.3, y0 + h + 0.8, 1);
    pb.top(cx - w / 2, cz, 0.3, d + 0.3, y0 + h + 0.8, 1); pb.top(cx + w / 2, cz, 0.3, d + 0.3, y0 + h + 0.8, 1);
    if (details) {
      const r = this.r;
      const mb = cb.get('lightMetal', cx, cz);
      for (let i = 0; i < 2 + Math.floor(r() * 3); i++) {
        const bw = 2 + r() * 4, bd = 2 + r() * 4, bh = 1.2 + r() * 2.5;
        mb.box(cx + (r() - 0.5) * (w - bw - 2), y0 + h + bh / 2, cz + (r() - 0.5) * (d - bd - 2), bw, bh, bd, 2);
      }
      if (h > 80 && r() < 0.5) mb.box(cx, y0 + h + 8, cz, 0.4, 16, 0.4, 2); // antenna
    }
  }

  decoHotel(cb, cx, cz, w, d, h, m) {
    cb.get(m, cx, cz).walls(cx, cz, w, d, 0.15, h, US, VS);
    cb.get('roof', cx, cz).top(cx, cz, w, d, h + 0.15, 4);
    const wb = cb.get('white', cx, cz);
    // stepped top and vertical fin facing the ocean (east)
    wb.box(cx + w / 2 - 4, h + 1.6, cz, 6, 3, d * 0.5, 2);
    wb.box(cx + w / 2 + 0.25, h / 2 + 2.5, cz, 0.5, h + 5, 1.6, 2);
    // horizontal eyebrows
    for (let y = FLOOR + 0.2; y < h; y += FLOOR) wb.box(cx + w / 2 + 0.35, y, cz, 0.7, 0.18, d - 1, 2);
    // awning ground floor
    const umb = cb.get('umbrella' + Math.floor(this.r() * 4), cx, cz);
    umb.face([[cx + w / 2, 3.2, cz + d / 2 - 1], [cx + w / 2, 3.2, cz - d / 2 + 1], [cx + w / 2 + 2.2, 2.6, cz - d / 2 + 1], [cx + w / 2 + 2.2, 2.6, cz + d / 2 - 1]], (p) => [p[2] / 2, p[0] / 2]);
  }

  house(cb, cx, cz, w, d, face) {
    const r = this.r;
    const floors = r() < 0.45 ? 2 : 1;
    const h = floors * 3.2;
    const m = 'houseTint' + Math.floor(r() * 6);
    cb.get(m, cx, cz).walls(cx, cz, w, d, 0.15, h, US * 0.75, VS * 0.94);
    this.addBox(cx - w / 2, cz - d / 2, cx + w / 2, cz + d / 2, h + 2, 'building');
    if (r() < 0.65) this.hipRoof(cb.get('terracotta', cx, cz), cx, cz, w, d, h + 0.15, 1.6 + r() * 0.8, 0.6);
    else {
      cb.get('roof', cx, cz).top(cx, cz, w, d, h + 0.15, 4);
      const wb = cb.get('white', cx, cz);
      wb.walls(cx, cz, w + 0.3, d + 0.3, h, 0.6, 4, 4);
    }
    // porch / door
    const wb = cb.get('white', cx, cz);
    const fz = cz + face * (d / 2 + 0.05);
    wb.box(cx - w * 0.2, 1.2, fz, 1.2, 2.2, 0.12, 1);
  }

  hipRoof(b, cx, cz, w, d, y, h, o) {
    const W = w / 2 + o, D = d / 2 + o;
    const p1 = [cx - W, y, cz - D], p2 = [cx + W, y, cz - D], p3 = [cx + W, y, cz + D], p4 = [cx - W, y, cz + D];
    const s = 2.2;
    if (W >= D) {
      const r1 = [cx - W + D, y + h, cz], r2 = [cx + W - D, y + h, cz];
      b.face([p4, p3, r2, r1], p => [p[0] / s, -p[2] / s]);
      b.face([p2, p1, r1, r2], p => [p[0] / s, p[2] / s]);
      b.face([p3, p2, r2], p => [p[2] / s, -p[0] / s]);
      b.face([p1, p4, r1], p => [p[2] / s, p[0] / s]);
    } else {
      const r1 = [cx, y + h, cz - D + W], r2 = [cx, y + h, cz + D - W];
      b.face([p3, p2, r1, r2], p => [p[2] / s, -p[0] / s]);
      b.face([p1, p4, r2, r1], p => [p[2] / s, p[0] / s]);
      b.face([p4, p3, r2], p => [p[0] / s, -p[2] / s]);
      b.face([p2, p1, r1], p => [p[0] / s, p[2] / s]);
    }
    // underside (soffit)
    b.quad(p1, p2, p3, p4, [0, -1, 0], [0, 0], [1, 0], [1, 1], [0, 1]);
  }

  boat(cb, x, z, big) {
    const L = big ? 9 : 6.5, W = big ? 3 : 2.4;
    const hull = new THREE.CylinderGeometry(W / 2, W / 2 * 0.7, L, 10, 1);
    const bb = cb.get('boat', x, z);
    bb.add(hull, mat4(x, -0.65, z, 0, 0, Math.PI / 2, 1, 1, 0.55));
    bb.box(x - L * 0.08, -0.1, z, L * 0.4, 0.9, W * 0.7, 2);
    cb.get('boatBlue', x, z).box(x - L * 0.08, 0.4, z, L * 0.42, 0.12, W * 0.72, 2);
    cb.get('glassRail', x, z).box(x + L * 0.1, 0.05, z, 0.1, 0.6, W * 0.6, 1);
  }

  crane(cb, x, z) {
    const cr = cb.get('crane', x, z);
    for (const dz of [-6, 6]) for (const dx of [-5, 5]) cr.box(x + dx, 17, z + dz, 1, 34, 1, 4);
    cr.box(x, 34, z, 2, 2, 14, 4);
    cr.box(x - 12, 35.5, z, 50, 1.6, 2.4, 4);
    cr.box(x + 8, 31, z, 6, 4, 4, 4);
  }

  buildCoast(cb, density) {
    const r = this.r;
    const L = EXT + HALF;
    // seawall promenade on north, south, west
    const prom = 8;
    for (const [x0, z0, x1, z1] of [[-L - prom, -L - prom, L, -L], [-L - prom, L, L, L + prom], [-L - prom, -L, -L, L]]) {
      this.sidewalkBox(cb, x0, z0, x1, z1);
    }
    // railings / walls
    const wb = cb.get('white', 0, 0);
    wb.box(0, 0.6, -L - prom + 0.2, 2 * L + prom, 0.9, 0.4, 2);
    wb.box(0, 0.6, L + prom - 0.2, 2 * L + prom, 0.9, 0.4, 2);
    wb.box(-L - prom + 0.2, 0.6, 0, 0.4, 0.9, 2 * L + 2 * prom, 2);
    this.addBox(-L - prom - 2, -L - prom - 2, L + 80, -L - prom + 0.4, 1.5);
    this.addBox(-L - prom - 2, L + prom - 0.4, L + 80, L + prom + 2, 1.5);
    this.addBox(-L - prom - 2, -L - prom, -L - prom + 0.4, L + prom, 1.5);
    // palms along north/south promenade
    for (let x = -L; x < L; x += 16) {
      if (r() < density) this.palms.add(x, 0.15, -L - prom + 2, r() * 6, 0.9 + r() * 0.3);
      if (r() < density) this.palms.add(x + 8, 0.15, L + prom - 2, r() * 6, 0.9 + r() * 0.3);
    }
    // east beach: promenade + sand
    this.sidewalkBox(cb, L, -L - prom, 376, L + prom);
    const sandGeo = new THREE.PlaneGeometry(80, 2 * (L + prom), 16, 1);
    sandGeo.rotateX(-Math.PI / 2);
    const pa = sandGeo.attributes.position;
    for (let i = 0; i < pa.count; i++) {
      const x = pa.getX(i) + 416;
      pa.setXYZ(i, x, this.sandY(x) + 0.01, pa.getZ(i));
      sandGeo.attributes.uv.setXY(i, x / 6, pa.getZ(i) / 6);
    }
    sandGeo.computeVertexNormals();
    const sb = cb.get('sand', 400, 0);
    sb.add(sandGeo, null);
    // sand ends
    this.addBox(L, -L - prom - 2, SHORE_X + 40, -L - prom + 0.4, 1.5);
    this.addBox(L, L + prom - 0.4, SHORE_X + 40, L + prom + 2, 1.5);
    // shore line (walls into the water), leaving the pier open
    this.addBox(SHORE_X, -L - prom, SHORE_X + 40, PIER.z0 - 0.5, 0.3, 'water');
    this.addBox(SHORE_X, PIER.z1 + 0.5, SHORE_X + 40, L + prom, 0.3, 'water');
    // beach palms, umbrellas, lifeguard tower
    for (let z = -L; z < L; z += 11) {
      if (r() < density) { const x = 371 + r() * 3; this.palms.add(x, 0.15, z + r() * 4, r() * 6, 0.9 + r() * 0.4); this.addBox(x - 0.3, z - 0.3, x + 0.3, z + 0.3, 9, 'tree'); }
      if (r() < 0.45) {
        const ux = 385 + r() * 18, uz = z + r() * 6;
        const pole = new THREE.CylinderGeometry(0.04, 0.04, 2.4, 4);
        cb.get('lightMetal', ux, uz).add(pole, mat4(ux, 1.3, uz));
        const top = new THREE.ConeGeometry(1.4, 0.5, 8, 1, true);
        cb.get('umbrella' + Math.floor(r() * 4), ux, uz).add(top, mat4(ux, 2.4, uz));
        cb.get('white', ux, uz).box(ux + 1.2, 0.25, uz, 0.7, 0.12, 1.9, 1);
      }
    }
    for (const z of [-200, 120, 280]) {
      const x = 398;
      const tw = cb.get('wood', x, z);
      for (const dx of [-1, 1]) for (const dz of [-1, 1]) tw.box(x + dx, 1.2, z + dz, 0.15, 2.4, 0.15, 1);
      tw.box(x, 2.5, z, 2.6, 0.2, 2.6, 2);
      cb.get('umbrella0', x, z).box(x, 3.4, z, 2.4, 1.6, 2.4, 2);
      cb.get('umbrella1', x, z).box(x, 4.4, z, 3, 0.25, 3, 2);
    }
    // pier
    const pc = (PIER.x0 + PIER.x1) / 2, pw = PIER.z1 - PIER.z0;
    const pb = cb.get('wood', pc, 0);
    pb.box(pc, PIER.y - 0.15, 0, PIER.x1 - PIER.x0, 0.3, pw, 3);
    for (let x = PIER.x0 + 4; x < PIER.x1; x += 6) for (const z of [PIER.z0 + 0.3, PIER.z1 - 0.3]) pb.box(x, -0.6, z, 0.4, 2.2, 0.4, 1);
    const rb = cb.get('white', pc, 0);
    for (const z of [PIER.z0 + 0.1, PIER.z1 - 0.1]) rb.box(pc, PIER.y + 0.55, z, PIER.x1 - PIER.x0, 0.1, 0.1, 2);
    this.addBox(PIER.x0, PIER.z0 - 0.6, PIER.x1, PIER.z0 + 0.15, 3);
    this.addBox(PIER.x0, PIER.z1 - 0.15, PIER.x1, PIER.z1 + 0.6, 3);
    this.addBox(PIER.x1 - 0.3, PIER.z0, PIER.x1 + 1, PIER.z1, 3);
    this.pierEnd = { x: PIER.x1 - 10, z: 0 };
  }

  buildStreetFurniture(cb) {
    // street lamps along block edges
    const poleGeo = new THREE.CylinderGeometry(0.08, 0.12, 8, 6);
    const armGeo = new THREE.BoxGeometry(0.1, 0.1, 2.2);
    const headGeo = new THREE.BoxGeometry(0.35, 0.12, 0.7);
    this.lampHeads = [];
    for (const b of this.blocks) {
      const edges = [[b.x0, b.z0, b.x1, b.z0, 0, -1], [b.x0, b.z1, b.x1, b.z1, 0, 1], [b.x0, b.z0, b.x0, b.z1, -1, 0], [b.x1, b.z0, b.x1, b.z1, 1, 0]];
      for (const [ax, az, bx, bz, nx, nz] of edges) {
        for (let t = 0.25; t < 1; t += 0.5) {
          const x = ax + (bx - ax) * t - nx * 0.6, z = az + (bz - az) * t - nz * 0.6;
          const mb = cb.get('metal', x, z);
          mb.add(poleGeo, mat4(x, 4.15, z));
          const ry = Math.atan2(nx, nz);
          mb.add(armGeo, mat4(x + nx * 1, 8.1, z + nz * 1, 0, ry, 0));
          cb.get('lamp', x, z).add(headGeo, mat4(x + nx * 2, 8.0, z + nz * 2, 0, ry, 0));
          this.lampHeads.push([x + nx * 2.5, z + nz * 2.5]);
          this.addBox(x - 0.15, z - 0.15, x + 0.15, z + 0.15, 8, 'pole');
        }
      }
    }
    // traffic lights: for every approach to an intersection, pole on far-right corner
    const tPole = new THREE.CylinderGeometry(0.12, 0.14, 6, 6);
    const tArm = new THREE.BoxGeometry(0.12, 0.12, 6.5);
    const tBox = new THREE.BoxGeometry(0.4, 1.15, 0.35);
    const bulb = new THREE.CircleGeometry(0.13, 10);
    for (let i = -N; i <= N; i++) for (let j = -N; j <= N; j++) {
      for (let d = 0; d < 4; d++) {
        const [fx, fz] = DIRS[d];
        // approach from node behind (i-fx, j-fz)
        if (Math.abs(i - fx) > N || Math.abs(j - fz) > N) continue;
        const [rx, rz] = rightOf(d);
        const x = i * P, z = j * P;
        const px = x + fx * (HALF + 1.2) + rx * (HALF + 1.2), pz = z + fz * (HALF + 1.2) + rz * (HALF + 1.2);
        const mb = cb.get('metal', px, pz);
        mb.add(tPole, mat4(px, 3.15, pz));
        const ax = px - rx * 3.3, az = pz - rz * 3.3;
        const ry = Math.atan2(rx, rz);
        mb.add(tArm, mat4(ax, 6.0, az, 0, ry, 0));
        const lx = px - rx * 5.2, lz = pz - rz * 5.2;
        mb.add(tBox, mat4(lx, 5.3, lz));
        this.addBox(px - 0.2, pz - 0.2, px + 0.2, pz + 0.2, 6, 'pole');
        const axis = d % 2;
        const fy = Math.atan2(-fx, -fz); // face oncoming traffic
        const k = ['R', 'Y', 'G'];
        for (let n = 0; n < 3; n++) {
          cb.get('tl' + axis + k[n], lx, lz).add(bulb, mat4(lx - fx * 0.18, 5.68 - n * 0.37, lz - fz * 0.18, 0, fy, 0));
        }
      }
    }
  }

  buildFerris() {
    const g = new THREE.Group();
    const R = 22;
    const ring = new THREE.TorusGeometry(R, 0.35, 6, 48);
    const wheel = new THREE.Group();
    for (const zz of [-1.2, 1.2]) { const m = new THREE.Mesh(ring, this.M.ferris); m.position.z = zz; wheel.add(m); }
    const spokeGeo = new THREE.CylinderGeometry(0.12, 0.12, R * 2, 4);
    const spokes = new GeoBatch();
    for (let i = 0; i < 12; i++) spokes.add(spokeGeo, mat4(0, 0, 0, 0, 0, i / 12 * Math.PI));
    const sm = new THREE.Mesh(spokes.build(), this.M.ferris); wheel.add(sm);
    this.cabins = [];
    const cabGeo = new THREE.BoxGeometry(2, 2, 2);
    for (let i = 0; i < 16; i++) {
      const a = i / 16 * Math.PI * 2;
      const c = new THREE.Mesh(cabGeo, this.M.umbrella[i % 4]);
      c.position.set(Math.cos(a) * R, Math.sin(a) * R - 1.3, 0);
      wheel.add(c); this.cabins.push(c);
    }
    wheel.position.y = R + 3;
    g.add(wheel);
    const legGeo = new THREE.CylinderGeometry(0.35, 0.5, R + 4, 6);
    for (const s of [-1, 1]) for (const zz of [-3, 3]) {
      const l = new THREE.Mesh(legGeo, this.M.ferris);
      l.position.set(s * 7, (R + 3) / 2, zz); l.rotation.z = s * 0.3; l.rotation.x = -zz * 0.03;
      g.add(l);
    }
    g.position.set(PIER.x1 - 18, PIER.y, 0);
    g.rotation.y = Math.PI / 2;
    g.traverse(o => { if (o.isMesh) { o.castShadow = this.q.shadows; } });
    this.scene.add(g);
    this.ferris = wheel;
    this.addBox(PIER.x1 - 21, -4, PIER.x1 - 15, 4, 50);
  }

  buildMinimap() {
    const S = 1.4; // px per meter
    const ext = 470;
    const W = Math.round(ext * 2 * S);
    const c = document.createElement('canvas'); c.width = c.height = W;
    const x = c.getContext('2d');
    const tx = (v) => (v + ext) * S;
    x.fillStyle = '#4a7fa6'; x.fillRect(0, 0, W, W);
    const L = EXT + HALF;
    x.fillStyle = '#7d8a80'; x.fillRect(tx(-L - 8), tx(-L - 8), (2 * L + 16) * S, (2 * L + 16) * S);
    x.fillStyle = '#e0cf9a'; x.fillRect(tx(L), tx(-L - 8), (SHORE_X - L) * S, (2 * L + 16) * S);
    x.fillStyle = '#9a7b55'; x.fillRect(tx(PIER.x0), tx(PIER.z0), (PIER.x1 - PIER.x0) * S, (PIER.z1 - PIER.z0) * S);
    x.fillStyle = '#b9bcbf'; // roads
    for (let i = -N; i <= N; i++) {
      x.fillRect(tx(i * P - HALF), tx(-L), 2 * HALF * S, 2 * L * S);
      x.fillRect(tx(-L), tx(i * P - HALF), 2 * L * S, 2 * HALF * S);
    }
    for (const b of this.blocks) {
      const col = { park: '#6f9a58', canal: '#8f9a8a', downtown: '#6e7378', beach: '#8a9690', industrial: '#7a7870', lot: '#8c9095', midrise: '#85908a', residential: '#8b9a86' }[b.d];
      x.fillStyle = col;
      x.fillRect(tx(b.x0 + 1), tx(b.z0 + 1), (BLOCK - 2) * S, (BLOCK - 2) * S);
      if (b.d === 'canal') { x.fillStyle = '#4a7fa6'; x.fillRect(tx(b.x0 + SIDE), tx(b.cz - 6), (BLOCK - 2 * SIDE) * S, 12 * S); }
    }
    x.fillStyle = 'rgba(40,44,48,0.45)';
    for (const b of this.boxes) if (b.kind === 'building') x.fillRect(tx(b.x0), tx(b.z0), (b.x1 - b.x0) * S, (b.z1 - b.z0) * S);
    if (this.hospital) { x.fillStyle = '#fff'; x.fillRect(tx(this.hospital.x) - 6, tx(this.hospital.z) - 16, 12, 12); x.fillStyle = '#d22'; x.fillRect(tx(this.hospital.x) - 1.5, tx(this.hospital.z) - 14, 3, 8); x.fillRect(tx(this.hospital.x) - 4, tx(this.hospital.z) - 11.5, 8, 3); }
    if (this.helipad) { x.fillStyle = '#ffd23c'; x.font = 'bold 14px sans-serif'; x.fillText('H', tx(this.helipad.x) - 5, tx(this.helipad.z) + 5); }
    this.minimap = { canvas: c, scale: S, ext };
  }

  // ---------- per frame ----------
  update(dt, t, night) {
    this.time = t;
    if (this.M.water.normalMap) { this.M.water.normalMap.offset.x += dt * 0.004; this.M.water.normalMap.offset.y += dt * 0.0025; }
    if (this.foam) { this.foam.position.x = SHORE_X + 1 + Math.sin(t * 0.6) * 1.2; this.foam.material.opacity = 0.25 + Math.sin(t * 0.6 + 1) * 0.12; }
    if (this.ferris) { this.ferris.rotation.z += dt * 0.05; for (const c of this.cabins) c.rotation.z = -this.ferris.rotation.z; }
    for (const ax of [0, 1]) {
      const s = lightState(ax, t);
      for (const k of ['R', 'Y', 'G']) this.M.tl[ax + k].emissiveIntensity = s === k ? 3 : 0.04;
    }
    const ni = night;
    if (Math.abs(ni - (this._lastNight ?? -1)) > 0.01) {
      this._lastNight = ni;
      for (const m of this.nightMats) m.emissiveIntensity = ni * 1.25;
      this.M.lamp.emissiveIntensity = ni * 2.5;
      this.poolMat.opacity = ni * 0.55; this.pools.visible = ni > 0.02;
    }
  }

  // random road point (outer lane) with heading for missions/spawns
  randomRoadPoint(r = Math.random) {
    const i = Math.floor(r() * (2 * N)) - N, j = Math.floor(r() * (2 * N + 1)) - N;
    const horiz = r() < 0.5;
    const t = 0.3 + r() * 0.4;
    if (horiz) return { x: i * P + P * t, z: j * P + (r() < 0.5 ? 5.25 : -5.25) };
    return { x: j * P + (r() < 0.5 ? 5.25 : -5.25), z: i * P + P * t };
  }
}
