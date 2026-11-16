// Procedural humans: rigidly skinned mesh (1 draw call each) + procedural animation
import * as THREE from 'three';
import { GeoBatch, mat4, between } from './geo.js';

const BONES = [
  ['hips', -1, [0, 0.98, 0]],
  ['spine', 0, [0, 1.12, 0]],
  ['chest', 1, [0, 1.3, 0]],
  ['neck', 2, [0, 1.5, 0]],
  ['head', 3, [0, 1.58, 0]],
  ['uArmL', 2, [0.2, 1.43, 0]],
  ['fArmL', 5, [0.215, 1.16, 0]],
  ['handL', 6, [0.225, 0.91, 0]],
  ['uArmR', 2, [-0.2, 1.43, 0]],
  ['fArmR', 8, [-0.215, 1.16, 0]],
  ['handR', 9, [-0.225, 0.91, 0]],
  ['thighL', 0, [0.095, 0.94, 0]],
  ['shinL', 11, [0.095, 0.52, 0]],
  ['footL', 12, [0.095, 0.085, 0]],
  ['thighR', 0, [-0.095, 0.94, 0]],
  ['shinR', 14, [-0.095, 0.52, 0]],
  ['footR', 15, [-0.095, 0.085, 0]],
];
const BI = {}; BONES.forEach((b, i) => BI[b[0]] = i);

const SKIN = [0xf1c8a8, 0xe0ac86, 0xc68a62, 0xa36b45, 0x7a4b2e, 0x5a3622, 0xf6d7bf];
const HAIR = [0x1a1210, 0x2b1d14, 0x4a3020, 0x7a5532, 0xc8a060, 0x111111, 0x8a8a8a];
const TOPS = [0xffffff, 0x1e1e22, 0x2f5d8a, 0xc23b3b, 0xe8c547, 0x3f8f6b, 0xf28db2, 0x8bc4e8, 0xf4efe0, 0x6b4f8f, 0xe07a3a, 0x9aa3a8];
const BOTTOMS = [0x2a3b5c, 0x1c1c1e, 0xcdbb94, 0x5d6b4a, 0x6f7a86, 0xf2f0ea, 0x3a2a22, 0x88a9c8];
const SHOES = [0xf5f5f5, 0x1a1a1a, 0x7a5638, 0xc23b3b, 0x2a2a6a];

const pick = (a, r) => a[Math.floor(r() * a.length)];

export function randomLook(r = Math.random, female = r() < 0.5) {
  return {
    female,
    skin: pick(SKIN, r), hair: pick(HAIR, r), top: pick(TOPS, r), bottom: pick(BOTTOMS, r), shoes: pick(SHOES, r),
    shorts: r() < 0.55, sleeveless: r() < 0.3, hairStyle: female ? (r() < 0.6 ? 'long' : 'bun') : (r() < 0.2 ? 'bald' : r() < 0.35 ? 'cap' : 'short'),
    glasses: r() < 0.35, skirt: female && r() < 0.3, height: female ? 0.93 + r() * 0.07 : 0.98 + r() * 0.08, build: 0.92 + r() * 0.18,
    pattern: r() < 0.25,
  };
}

const _a = new THREE.Vector3(), _b = new THREE.Vector3();
const C = (hex) => new THREE.Color(hex);

function buildGeometry(look) {
  const g = new GeoBatch(true);
  const add = (geo, m, col, bone) => g.add(geo, m, C(col), { skinIndex: [bone, 0, 0, 0], skinWeight: [1, 0, 0, 0] });
  const sph = (r, ws = 8, hs = 6) => new THREE.SphereGeometry(r, ws, hs);
  const cyl = (rt, rb, seg = 8) => new THREE.CylinderGeometry(rt, rb, 1, seg, 1, true);
  const limb = (a, b, r1, r2, col, bone, sz = 1) => add(cyl(r2, r1), between(_a.set(...a), _b.set(...b), 1, sz), col, bone);
  const ell = (x, y, z, rx, ry, rz, col, bone, seg) => add(sph(1, seg?.[0] ?? 8, seg?.[1] ?? 6), mat4(x, y, z, 0, 0, 0, rx, ry, rz), col, bone);
  const F = look.female, bw = look.build;
  const sh = F ? 0.17 : 0.2 * bw;
  const top = look.top, bot = look.bottom, skin = look.skin;
  const topAlt = new THREE.Color(top).multiplyScalar(0.75).getHex();

  // pelvis
  ell(0, 0.95, 0, F ? 0.17 : 0.16 * bw, 0.11, 0.115, bot, BI.hips, [10, 7]);
  // lower torso
  add(cyl(F ? 0.13 : 0.15 * bw, F ? 0.155 : 0.155 * bw, 12), mat4(0, 1.12, 0, 0, 0, 0, 1, 0.3, 0.66), top, BI.spine);
  ell(0, 1.0, 0, F ? 0.16 : 0.155 * bw, 0.06, 0.105, look.skirt ? bot : top, BI.spine);
  // chest
  add(cyl(sh, F ? 0.135 : 0.15 * bw, 12), mat4(0, 1.36, 0, 0, 0, 0, 1, 0.22, 0.62), top, BI.chest);
  ell(0, 1.465, 0, sh, 0.045, 0.11, top, BI.chest);
  if (F) { ell(0.065, 1.33, 0.07, 0.065, 0.06, 0.055, top, BI.chest); ell(-0.065, 1.33, 0.07, 0.065, 0.06, 0.055, top, BI.chest); }
  if (look.pattern) for (let i = 0; i < 7; i++) ell((i % 3 - 1) * 0.09, 1.18 + Math.floor(i / 3) * 0.1, 0.1, 0.03, 0.03, 0.012, topAlt, BI.chest);
  // shoulders
  for (const s of [1, -1]) ell(s * (sh - 0.01), 1.425, 0, 0.065, 0.06, 0.07, look.sleeveless ? skin : top, BI.chest);
  // neck
  limb([0, 1.45, 0], [0, 1.6, 0.0], 0.055, 0.05, skin, BI.neck);
  // head
  const hy = 1.7;
  ell(0, hy, 0.005, 0.092, 0.115, 0.102, skin, BI.head, [14, 10]);
  ell(0, hy - 0.065, 0.03, 0.07, 0.06, 0.075, skin, BI.head);
  add(new THREE.ConeGeometry(0.018, 0.05, 6), mat4(0, hy - 0.005, 0.102, Math.PI / 2 + 0.3, 0, 0), skin, BI.head);
  for (const s of [1, -1]) {
    ell(s * 0.092, hy, 0, 0.015, 0.03, 0.02, skin, BI.head);
    if (look.glasses) ell(s * 0.035, hy + 0.02, 0.094, 0.03, 0.019, 0.01, 0x101010, BI.head);
    else {
      ell(s * 0.034, hy + 0.02, 0.087, 0.016, 0.01, 0.008, 0xf5f5f5, BI.head);
      ell(s * 0.034, hy + 0.02, 0.094, 0.008, 0.008, 0.004, 0x2a1a10, BI.head);
    }
    ell(s * 0.036, hy + 0.045, 0.092, 0.022, 0.006, 0.008, look.hair, BI.head);
  }
  if (look.glasses) ell(0, hy + 0.025, 0.1, 0.012, 0.004, 0.004, 0x101010, BI.head);
  ell(0, hy - 0.055, 0.085, 0.026, 0.007, 0.01, 0xa0524a, BI.head);
  // hair
  const hc = look.hair;
  if (look.hairStyle !== 'bald') {
    const hh = new THREE.SphereGeometry(1, 16, 10, 0, Math.PI * 2, 0, Math.PI * 0.55);
    add(hh, mat4(0, hy + 0.01, -0.005, -0.25, 0, 0, 0.1, 0.125, 0.112), hc, BI.head);
  }
  if (look.hairStyle === 'long') {
    add(sph(1), mat4(0, hy - 0.08, -0.06, 0.15, 0, 0, 0.1, 0.17, 0.07), hc, BI.head);
  } else if (look.hairStyle === 'bun') {
    ell(0, hy + 0.08, -0.09, 0.05, 0.05, 0.05, hc, BI.head);
  } else if (look.hairStyle === 'cap') {
    const capCol = pick(TOPS, Math.random);
    const cap = new THREE.SphereGeometry(1, 14, 8, 0, Math.PI * 2, 0, Math.PI * 0.5);
    add(cap, mat4(0, hy + 0.025, 0, 0, 0, 0, 0.102, 0.11, 0.11), capCol, BI.head);
    add(new THREE.CylinderGeometry(0.09, 0.09, 0.012, 12, 1, false, -Math.PI / 2, Math.PI), mat4(0, hy + 0.03, 0.06, 0.1, 0, 0, 1, 1, 1.1), capCol, BI.head);
  }
  // arms
  for (const s of [1, -1]) {
    const sfx = s > 0 ? 'L' : 'R';
    const u = BI['uArm' + sfx], f = BI['fArm' + sfx], h = BI['hand' + sfx];
    const ax = s * 0.2, ex = s * 0.215, wx = s * 0.225;
    limb([ax, 1.43, 0], [ex, 1.16, 0], 0.05 * bw, 0.042, skin, u);
    if (!look.sleeveless) limb([ax, 1.45, 0], [s * 0.208, 1.3, 0], 0.064 * bw, 0.056, top, u);
    ell(ex, 1.16, 0, 0.043, 0.045, 0.043, skin, f);
    limb([ex, 1.16, 0], [wx, 0.93, 0], 0.041, 0.032, skin, f);
    ell(wx, 0.86, 0.008, 0.026, 0.06, 0.042, skin, h);
    ell(wx - s * 0.005, 0.89, 0.04, 0.015, 0.03, 0.015, skin, h);
  }
  // legs
  for (const s of [1, -1]) {
    const sfx = s > 0 ? 'L' : 'R';
    const t = BI['thigh' + sfx], k = BI['shin' + sfx], ft = BI['foot' + sfx];
    const x = s * 0.095;
    const legCol = look.shorts || look.skirt ? skin : bot;
    limb([x, 0.95, 0], [x, 0.52, 0.0], F ? 0.082 : 0.078 * bw, 0.056, legCol, t);
    if (look.shorts && !look.skirt) limb([x, 0.97, 0], [x, 0.6, 0.0], F ? 0.09 : 0.088 * bw, 0.072, bot, t);
    ell(x, 0.52, 0.005, 0.058, 0.06, 0.06, legCol, k);
    limb([x, 0.52, 0], [x, 0.1, -0.01], 0.057, 0.04, F && !look.shorts && !look.skirt ? bot : (look.shorts || look.skirt ? skin : bot), k);
    // shoe
    add(new THREE.BoxGeometry(0.095, 0.07, 0.25), mat4(x, 0.045, 0.045), look.shoes, ft);
    ell(x, 0.05, 0.16, 0.047, 0.035, 0.035, look.shoes, ft);
    add(new THREE.BoxGeometry(0.1, 0.02, 0.27), mat4(x, 0.01, 0.05), 0xe8e8e8, ft);
  }
  if (look.skirt) add(new THREE.CylinderGeometry(0.17, 0.25, 0.42, 14, 1, true), mat4(0, 0.78, 0), bot, BI.hips);
  return g.build();
}

let MAT = null;
export function humanMaterial() {
  if (!MAT) MAT = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.75, metalness: 0, side: THREE.DoubleSide });
  return MAT;
}

export class Human {
  constructor(scene, look, shadows) {
    this.look = look;
    const geo = buildGeometry(look);
    const bones = [];
    for (const [name, parent, p] of BONES) {
      const b = new THREE.Bone(); b.name = name;
      const pp = parent >= 0 ? BONES[parent][2] : [0, 0, 0];
      b.position.set(p[0] - pp[0], p[1] - pp[1], p[2] - pp[2]);
      if (parent >= 0) bones[parent].add(b);
      bones.push(b);
    }
    this.mesh = new THREE.SkinnedMesh(geo, humanMaterial());
    this.mesh.add(bones[0]);
    this.mesh.updateMatrixWorld(true);
    this.mesh.bind(new THREE.Skeleton(bones));
    this.mesh.castShadow = shadows;
    this.mesh.frustumCulled = false;
    this.root = new THREE.Group();
    this.root.add(this.mesh);
    this.mesh.scale.setScalar(look.height);
    this.b = {}; BONES.forEach((x, i) => this.b[x[0]] = bones[i]);
    this.hipsY = bones[0].position.y;
    scene.add(this.root);
    this.phase = Math.random() * 10;
    this.state = 'idle';
    this.blend = 0;
  }

  reset() {
    for (const k in this.b) this.b[k].rotation.set(0, 0, 0);
    this.b.hips.position.set(0, this.hipsY, 0);
  }

  // speed in m/s drives the walk/run cycle
  animate(dt, speed, opts = {}) {
    const b = this.b;
    this.reset();
    if (opts.sit) return this.sit(opts.steer || 0);
    if (opts.down) { b.hips.rotation.x = -Math.PI / 2; b.hips.position.y = 0.15; b.hips.position.z = -0.7; b.uArmL.rotation.z = 1.2; b.uArmR.rotation.z = -1.2; b.thighL.rotation.z = 0.2; b.thighR.rotation.z = -0.15; b.shinL.rotation.x = 0.4; return; }
    if (opts.air) {
      b.thighL.rotation.x = -0.7; b.shinL.rotation.x = 1.0; b.thighR.rotation.x = 0.2; b.shinR.rotation.x = 0.5;
      b.uArmL.rotation.z = 0.6; b.uArmR.rotation.z = -0.6; b.uArmL.rotation.x = -0.4; b.uArmR.rotation.x = 0.3;
      return;
    }
    const run = Math.min(1, Math.max(0, (speed - 2.2) / 3));
    const walk = Math.min(1, speed / 1.2);
    const freq = 1.6 + speed * 0.95 - run * 1.0;
    this.phase += dt * freq * Math.PI;
    const p = this.phase;
    const s = Math.sin(p), c = Math.cos(p);
    const legA = (0.45 + run * 0.45) * walk;
    b.thighL.rotation.x = -s * legA - run * 0.15;
    b.thighR.rotation.x = s * legA - run * 0.15;
    b.shinL.rotation.x = Math.max(0, c) * (0.6 + run * 0.9) * walk + 0.05;
    b.shinR.rotation.x = Math.max(0, -c) * (0.6 + run * 0.9) * walk + 0.05;
    b.footL.rotation.x = -b.thighL.rotation.x * 0.3;
    b.footR.rotation.x = -b.thighR.rotation.x * 0.3;
    const armA = (0.35 + run * 0.6) * walk;
    b.uArmL.rotation.x = s * armA; b.uArmR.rotation.x = -s * armA;
    b.uArmL.rotation.z = 0.08; b.uArmR.rotation.z = -0.08;
    b.fArmL.rotation.x = -(0.25 + run * 1.1); b.fArmR.rotation.x = -(0.25 + run * 1.1);
    b.hips.position.y = this.hipsY + Math.abs(c) * 0.035 * walk - run * 0.05;
    b.hips.rotation.y = s * 0.08 * walk;
    b.spine.rotation.y = -s * 0.12 * walk;
    b.spine.rotation.x = run * 0.22;
    // idle breathing
    const br = Math.sin(performance.now() * 0.002 + this.phase) * 0.02 * (1 - walk);
    b.chest.rotation.x = br;
    b.uArmL.rotation.z += br; b.uArmR.rotation.z -= br;
    if (opts.flee) { b.uArmL.rotation.x = -2.2 + s * 0.3; b.uArmR.rotation.x = -2.2 - s * 0.3; }
  }

  sit(steer) {
    const b = this.b;
    b.thighL.rotation.x = b.thighR.rotation.x = -1.45;
    b.shinL.rotation.x = b.shinR.rotation.x = 1.35;
    b.uArmL.rotation.x = b.uArmR.rotation.x = -0.95;
    b.fArmL.rotation.x = b.fArmR.rotation.x = -0.55;
    b.uArmL.rotation.z = -0.15 + steer * 0.25; b.uArmR.rotation.z = 0.15 + steer * 0.25;
    b.spine.rotation.x = -0.08;
  }

  setVisible(v) { this.root.visible = v; }
}
