// Geometry batching helpers: merge many static pieces into few draw calls
import * as THREE from 'three';

const _v = new THREE.Vector3();
const _n = new THREE.Vector3();
const _nm = new THREE.Matrix3();

export class GeoBatch {
  constructor(withColor = false) {
    this.pos = []; this.nor = []; this.uv = []; this.idx = []; this.col = withColor ? [] : null;
    this.extra = {}; // name -> {size, data[]}
  }
  get count() { return this.pos.length / 3; }

  // add a three geometry transformed by matrix; optional color / extra attrs per vertex
  add(geo, matrix, color, extra) {
    const p = geo.attributes.position, n = geo.attributes.normal, uv = geo.attributes.uv;
    const base = this.count;
    if (matrix) _nm.getNormalMatrix(matrix);
    for (let i = 0; i < p.count; i++) {
      _v.fromBufferAttribute(p, i);
      if (matrix) _v.applyMatrix4(matrix);
      this.pos.push(_v.x, _v.y, _v.z);
      if (n) { _n.fromBufferAttribute(n, i); if (matrix) _n.applyMatrix3(_nm).normalize(); this.nor.push(_n.x, _n.y, _n.z); }
      else this.nor.push(0, 1, 0);
      if (uv) this.uv.push(uv.getX(i), uv.getY(i)); else this.uv.push(0, 0);
      if (this.col) { const c = color || { r: 1, g: 1, b: 1 }; this.col.push(c.r, c.g, c.b); }
      if (extra) for (const k in extra) {
        if (!this.extra[k]) this.extra[k] = { size: extra[k].length, data: [] };
        this.extra[k].data.push(...extra[k]);
      }
    }
    if (geo.index) {
      const ix = geo.index.array;
      for (let i = 0; i < ix.length; i++) this.idx.push(base + ix[i]);
    } else {
      for (let i = 0; i < p.count; i++) this.idx.push(base + i);
    }
    // flip winding if matrix mirrors
    if (matrix && matrix.determinant() < 0) {
      const start = this.idx.length - (geo.index ? geo.index.count : p.count);
      for (let i = start; i < this.idx.length; i += 3) { const t = this.idx[i + 1]; this.idx[i + 1] = this.idx[i + 2]; this.idx[i + 2] = t; }
    }
  }

  // quad with explicit corners (counter-clockwise when seen from front) and uvs
  quad(a, b, c, d, n, uva, uvb, uvc, uvd) {
    const base = this.count;
    for (const [p, u] of [[a, uva], [b, uvb], [c, uvc], [d, uvd]]) {
      this.pos.push(p[0], p[1], p[2]); this.nor.push(n[0], n[1], n[2]); this.uv.push(u[0], u[1]);
      if (this.col) this.col.push(1, 1, 1);
    }
    this.idx.push(base, base + 1, base + 2, base, base + 2, base + 3);
  }

  tri(a, b, c, n, ua, ub, uc) {
    const base = this.count;
    for (const [p, u] of [[a, ua], [b, ub], [c, uc]]) {
      this.pos.push(p[0], p[1], p[2]); this.nor.push(n[0], n[1], n[2]); this.uv.push(u[0], u[1]);
      if (this.col) this.col.push(1, 1, 1);
    }
    this.idx.push(base, base + 1, base + 2);
  }

  // polygon (3 or 4 points, CCW from outside) with auto normal and uv function
  face(pts, uvf) {
    const [a, b, c] = pts;
    const ux = b[0] - a[0], uy = b[1] - a[1], uz = b[2] - a[2];
    const vx = c[0] - a[0], vy = c[1] - a[1], vz = c[2] - a[2];
    let nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx;
    const l = Math.hypot(nx, ny, nz) || 1; nx /= l; ny /= l; nz /= l;
    const n = [nx, ny, nz];
    const uvs = pts.map(p => uvf(p, n));
    if (pts.length === 3) this.tri(pts[0], pts[1], pts[2], n, uvs[0], uvs[1], uvs[2]);
    else this.quad(pts[0], pts[1], pts[2], pts[3], n, uvs[0], uvs[1], uvs[2], uvs[3]);
  }

  // building walls with world-scaled UVs (uS = meters per texture repeat horizontally, vS vertical)
  walls(cx, cz, w, d, y0, h, uS, vS) {
    const x0 = cx - w / 2, x1 = cx + w / 2, z0 = cz - d / 2, z1 = cz + d / 2, y1 = y0 + h;
    const v0 = y0 / vS, v1 = y1 / vS;
    // south (+z)
    this.quad([x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1], [0, 0, 1], [0, v0], [w / uS, v0], [w / uS, v1], [0, v1]);
    // north (-z)
    this.quad([x1, y0, z0], [x0, y0, z0], [x0, y1, z0], [x1, y1, z0], [0, 0, -1], [0, v0], [w / uS, v0], [w / uS, v1], [0, v1]);
    // east (+x)
    this.quad([x1, y0, z1], [x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [1, 0, 0], [0, v0], [d / uS, v0], [d / uS, v1], [0, v1]);
    // west (-x)
    this.quad([x0, y0, z0], [x0, y0, z1], [x0, y1, z1], [x0, y1, z0], [-1, 0, 0], [0, v0], [d / uS, v0], [d / uS, v1], [0, v1]);
  }

  // horizontal rectangle facing up with world UVs
  top(cx, cz, w, d, y, s = 1) {
    const x0 = cx - w / 2, x1 = cx + w / 2, z0 = cz - d / 2, z1 = cz + d / 2;
    this.quad([x0, y, z1], [x1, y, z1], [x1, y, z0], [x0, y, z0], [0, 1, 0], [x0 / s, -z1 / s], [x1 / s, -z1 / s], [x1 / s, -z0 / s], [x0 / s, -z0 / s]);
  }

  // closed box (all faces), world-uv on top, scaled uv on sides
  box(cx, cy, cz, w, h, d, s = 1) {
    this.walls(cx, cz, w, d, cy - h / 2, h, s, s);
    this.top(cx, cz, w, d, cy + h / 2, s);
  }

  build() {
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(this.pos, 3));
    g.setAttribute('normal', new THREE.Float32BufferAttribute(this.nor, 3));
    g.setAttribute('uv', new THREE.Float32BufferAttribute(this.uv, 2));
    if (this.col) g.setAttribute('color', new THREE.Float32BufferAttribute(this.col, 3));
    for (const k in this.extra) {
      const e = this.extra[k];
      const isIdx = k === 'skinIndex';
      g.setAttribute(k, isIdx ? new THREE.Uint16BufferAttribute(e.data, e.size) : new THREE.Float32BufferAttribute(e.data, e.size));
    }
    g.setIndex(this.count > 65535 ? new THREE.Uint32BufferAttribute(this.idx, 1) : new THREE.Uint16BufferAttribute(this.idx, 1));
    g.computeBoundingSphere();
    g.computeBoundingBox();
    return g;
  }
}

// Collects batches per (chunk, material)
export class ChunkedBatches {
  constructor(chunkSize) { this.cs = chunkSize; this.map = new Map(); }
  get(mat, x, z) {
    const key = mat + '|' + Math.floor(x / this.cs) + ',' + Math.floor(z / this.cs);
    let b = this.map.get(key);
    if (!b) { b = { mat, batch: new GeoBatch() }; this.map.set(key, b); }
    return b.batch;
  }
  buildInto(scene, materials, shadowCfg) {
    const meshes = [];
    for (const { mat, batch } of this.map.values()) {
      if (batch.count === 0) continue;
      const m = new THREE.Mesh(batch.build(), materials[mat]);
      const cfg = shadowCfg[mat] || {};
      m.castShadow = !!cfg.cast; m.receiveShadow = cfg.receive !== false;
      m.matrixAutoUpdate = false; m.updateMatrix();
      scene.add(m); meshes.push(m);
    }
    return meshes;
  }
}

const _m = new THREE.Matrix4();
const _q = new THREE.Quaternion();
const _s = new THREE.Vector3();
const _p = new THREE.Vector3();
const _e = new THREE.Euler();
export function mat4(x, y, z, rx = 0, ry = 0, rz = 0, sx = 1, sy = 1, sz = 1) {
  _e.set(rx, ry, rz);
  _q.setFromEuler(_e);
  return new THREE.Matrix4().compose(_p.set(x, y, z), _q, _s.set(sx, sy, sz));
}

// matrix orienting a Y-axis cylinder between two points
const _up = new THREE.Vector3(0, 1, 0);
export function between(a, b, sx = 1, sz = 1) {
  const dir = new THREE.Vector3().subVectors(b, a);
  const len = dir.length();
  dir.normalize();
  const q = new THREE.Quaternion().setFromUnitVectors(_up, dir);
  const mid = new THREE.Vector3().addVectors(a, b).multiplyScalar(0.5);
  return new THREE.Matrix4().compose(mid, q, new THREE.Vector3(sx, len, sz));
}
