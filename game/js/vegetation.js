// Palm trees and broadleaf trees (built once, rendered with instancing)
import * as THREE from 'three';
import { GeoBatch, mat4 } from './geo.js';
import { palmLeaf, toTex, rng } from './textures.js';

function barkTexture() {
  const c = document.createElement('canvas'); c.width = 64; c.height = 256;
  const x = c.getContext('2d');
  const r = rng(3);
  x.fillStyle = '#8a7a62'; x.fillRect(0, 0, 64, 256);
  for (let y = 0; y < 256; y += 8) {
    const v = 0.8 + r() * 0.3;
    x.fillStyle = `rgb(${120 * v},${105 * v},${85 * v})`; x.fillRect(0, y, 64, 5);
    x.fillStyle = 'rgba(50,40,30,0.5)'; x.fillRect(0, y + 5, 64, 2);
  }
  for (let i = 0; i < 400; i++) { x.fillStyle = `rgba(40,30,20,${r() * 0.2})`; x.fillRect(r() * 64, r() * 256, 2, 3); }
  return toTex(c);
}

function leavesTexture() {
  const c = document.createElement('canvas'); c.width = 256; c.height = 256;
  const x = c.getContext('2d');
  const r = rng(8);
  x.fillStyle = '#2f4a1f'; x.fillRect(0, 0, 256, 256);
  for (let i = 0; i < 1400; i++) {
    const g = 60 + r() * 90;
    x.fillStyle = `rgb(${g * 0.6},${g},${g * 0.35})`;
    const px = r() * 256, py = r() * 256;
    x.beginPath(); x.ellipse(px, py, 5 + r() * 5, 2.5 + r() * 3, r() * 3, 0, 7); x.fill();
  }
  return toTex(c);
}

export const PALM_H = 9;

export function buildPalm() {
  // trunk
  const tb = new GeoBatch();
  const seg = 8, rad = 6, lean = 1.4;
  const ringPts = [];
  for (let i = 0; i <= seg; i++) {
    const t = i / seg;
    const y = t * PALM_H;
    const cx = lean * t * t;
    const r = (0.25 - 0.11 * t) * (1 + 0.06 * Math.sin(i * 2.7));
    const ring = [];
    for (let k = 0; k <= rad; k++) {
      const a = k / rad * Math.PI * 2;
      ring.push([cx + Math.cos(a) * r, y, Math.sin(a) * r, Math.cos(a), Math.sin(a), k / rad, y / 2]);
    }
    ringPts.push(ring);
  }
  for (let i = 0; i < seg; i++) for (let k = 0; k < rad; k++) {
    const a = ringPts[i][k], b = ringPts[i][k + 1], c = ringPts[i + 1][k + 1], d = ringPts[i + 1][k];
    const base = tb.count;
    for (const p of [a, b, c, d]) { tb.pos.push(p[0], p[1], p[2]); tb.nor.push(p[3], 0, p[4]); tb.uv.push(p[5], p[6]); }
    tb.idx.push(base, base + 2, base + 1, base, base + 3, base + 2);
  }
  const trunk = tb.build();

  // crown fronds
  const cb = new GeoBatch();
  const top = new THREE.Vector3(lean, PALM_H, 0);
  const fronds = 10;
  for (let f = 0; f < fronds; f++) {
    const a = f / fronds * Math.PI * 2 + (f % 2) * 0.2;
    const pitch = 0.35 + (f % 3) * 0.18;
    const L = 3.8 + (f % 4) * 0.35, W = 1.5;
    const dx = Math.cos(a), dz = Math.sin(a), px = -dz, pz = dx;
    const n = 6;
    const base = cb.count;
    for (let i = 0; i <= n; i++) {
      const s = i / n;
      const h = s * L;
      const y = Math.sin(pitch) * h - 0.55 * s * s * L * 0.9;
      const cx = top.x + dx * h * Math.cos(pitch * 0.5), cz = top.z + dz * h * Math.cos(pitch * 0.5);
      const cy = top.y + y;
      const fold = 0.22 * W * (0.4 + s);
      for (let j = 0; j < 3; j++) {
        const o = (j - 1) * W * 0.5;
        const yy = cy - (j === 1 ? 0 : fold);
        cb.pos.push(cx + px * o, yy, cz + pz * o);
        cb.nor.push(0, 1, 0);
        cb.uv.push(j / 2, s);
      }
    }
    for (let i = 0; i < n; i++) for (let j = 0; j < 2; j++) {
      const a0 = base + i * 3 + j, a1 = a0 + 1, b0 = a0 + 3, b1 = a0 + 4;
      cb.idx.push(a0, b0, a1, a1, b0, b1);
    }
  }
  // coconuts
  const coco = new THREE.SphereGeometry(0.17, 5, 4);
  for (let i = 0; i < 3; i++) cb.add(coco, mat4(top.x + Math.cos(i * 1.6) * 0.25, top.y - 0.25, Math.sin(i * 1.6) * 0.25));
  const crown = cb.build();
  crown.computeVertexNormals();

  const trunkMat = new THREE.MeshStandardMaterial({ map: barkTexture(), roughness: 0.95 });
  const leafMat = new THREE.MeshStandardMaterial({ map: palmLeaf(), alphaTest: 0.45, side: THREE.DoubleSide, roughness: 0.75 });
  return { trunk, crown, trunkMat, leafMat };
}

export function buildTree() {
  const tb = new GeoBatch();
  const trunkGeo = new THREE.CylinderGeometry(0.14, 0.26, 3.6, 7);
  tb.add(trunkGeo, mat4(0, 1.8, 0));
  const br = new THREE.CylinderGeometry(0.06, 0.12, 2, 5);
  tb.add(br, mat4(0.5, 3.4, 0, 0, 0, -0.7));
  tb.add(br, mat4(-0.4, 3.5, 0.3, 0.4, 0, 0.6));
  const trunk = tb.build();
  const cb = new GeoBatch();
  const ico = new THREE.IcosahedronGeometry(1, 1);
  const r = rng(12);
  const blobs = [[0, 5.2, 0, 2.3], [1.3, 4.6, 0.5, 1.7], [-1.2, 4.7, -0.4, 1.8], [0.2, 4.4, 1.3, 1.6], [-0.3, 6.2, -0.5, 1.6], [0.4, 4.5, -1.3, 1.5]];
  for (const [x, y, z, s] of blobs) cb.add(ico, mat4(x, y, z, r(), r(), r(), s, s * 0.85, s));
  const crown = cb.build();
  const trunkMat = new THREE.MeshStandardMaterial({ color: 0x6b5a48, roughness: 0.95 });
  const leafTex = leavesTexture(); leafTex.repeat.set(2, 2);
  const leafMat = new THREE.MeshStandardMaterial({ map: leafTex, roughness: 0.85, flatShading: false });
  return { trunk, crown, trunkMat, leafMat };
}

// instanced, chunked set of plants
export class PlantSet {
  constructor(scene, parts, chunk = 144) {
    this.scene = scene; this.parts = parts; this.chunk = chunk; this.items = new Map();
  }
  add(x, y, z, ry, s) {
    const key = Math.floor(x / this.chunk) + ',' + Math.floor(z / this.chunk);
    if (!this.items.has(key)) this.items.set(key, []);
    this.items.get(key).push(mat4(x, y, z, 0, ry, 0, s, s, s));
  }
  build(shadows) {
    for (const list of this.items.values()) {
      for (const [geo, mat] of [[this.parts.trunk, this.parts.trunkMat], [this.parts.crown, this.parts.leafMat]]) {
        const im = new THREE.InstancedMesh(geo, mat, list.length);
        list.forEach((m, i) => im.setMatrixAt(i, m));
        im.castShadow = shadows; im.receiveShadow = false;
        im.computeBoundingSphere();
        this.scene.add(im);
      }
    }
  }
}
