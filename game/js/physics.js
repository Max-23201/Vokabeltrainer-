// Simple arcade collision resolution
import * as THREE from 'three';

const CA = [new THREE.Vector2(), new THREE.Vector2(), new THREE.Vector2()];
const CB = [new THREE.Vector2(), new THREE.Vector2(), new THREE.Vector2()];
const tmp = new THREE.Vector3();

export function vehicleVsWorld(v, world, onImpact) {
  const cs = v.circles(CA);
  let worst = 0;
  for (let k = 0; k < 3; k++) {
    const c = cs[k];
    tmp.set(c.x, 0, c.y);
    const hit = world.collideCircle(tmp, v.r, v.pos.y + 0.2);
    if (!hit) continue;
    const dx = tmp.x - c.x, dz = tmp.z - c.y;
    v.pos.x += dx; v.pos.z += dz;
    const vn = v.vx * hit.nx + v.vz * hit.nz;
    if (vn < 0) {
      v.vx -= hit.nx * vn * 1.25; v.vz -= hit.nz * vn * 1.25;
      // spin from off-center hits
      const ox = c.x - v.pos.x, oz = c.y - v.pos.z;
      v.angVel += (ox * hit.nz - oz * hit.nx) * vn * 0.04;
      worst = Math.max(worst, -vn);
    }
  }
  if (worst > 2 && onImpact) onImpact(v, null, worst);
}

export function vehicleVsVehicle(list, onImpact) {
  const n = list.length;
  for (let i = 0; i < n; i++) {
    const a = list[i];
    if (!a.active) continue;
    for (let j = i + 1; j < n; j++) {
      const b = list[j];
      if (!b.active) continue;
      const dx = a.pos.x - b.pos.x, dz = a.pos.z - b.pos.z;
      const lim = (a.def.L + b.def.L) / 2 + 0.3;
      if (dx * dx + dz * dz > lim * lim) continue;
      const ca = a.circles(CA), cb = b.circles(CB);
      let impact = 0;
      for (let p = 0; p < 3; p++) for (let q = 0; q < 3; q++) {
        const ex = ca[p].x - cb[q].x, ez = ca[p].y - cb[q].y;
        const rr = a.r + b.r;
        const d2 = ex * ex + ez * ez;
        if (d2 >= rr * rr || d2 < 1e-6) continue;
        const d = Math.sqrt(d2), nx = ex / d, nz = ez / d, pen = rr - d;
        const ma = a.mass, mb = b.mass, ia = a.parked ? 0.3 : 1, ib = b.parked ? 0.3 : 1;
        const wa = (mb * ia) / (ma * ia + mb * ib), wb = 1 - wa;
        a.pos.x += nx * pen * wa; a.pos.z += nz * pen * wa;
        b.pos.x -= nx * pen * wb; b.pos.z -= nz * pen * wb;
        ca[p].x += nx * pen * wa; ca[p].y += nz * pen * wa;
        const vn = (a.vx - b.vx) * nx + (a.vz - b.vz) * nz;
        if (vn < 0) {
          const jimp = -(1.3) * vn / (1 / ma + 1 / mb);
          a.vx += nx * jimp / ma; a.vz += nz * jimp / ma;
          b.vx -= nx * jimp / mb; b.vz -= nz * jimp / mb;
          const oax = ca[p].x - a.pos.x, oaz = ca[p].y - a.pos.z;
          const obx = cb[q].x - b.pos.x, obz = cb[q].y - b.pos.z;
          a.angVel += (oax * nz - oaz * nx) * (jimp / ma) * 0.15;
          b.angVel -= (obx * nz - obz * nx) * (jimp / mb) * 0.15;
          impact = Math.max(impact, -vn);
        }
      }
      if (impact > 1.5 && onImpact) onImpact(a, b, impact);
    }
  }
}

// character (circle at p with radius r) against vehicles. returns hit vehicle with relative speed
export function charVsVehicles(p, vel, r, list, out) {
  out.v = null; out.rel = 0;
  for (const v of list) {
    if (!v.active) continue;
    const dx = p.x - v.pos.x, dz = p.z - v.pos.z;
    if (dx * dx + dz * dz > 16) continue;
    // oriented box test
    const sh = Math.sin(v.heading), ch = Math.cos(v.heading);
    const lf = dx * sh + dz * ch, lr = dx * -ch + dz * sh;
    const hl = v.def.L / 2 + r, hw = v.def.W / 2 + r;
    if (Math.abs(lf) >= hl || Math.abs(lr) >= hw) continue;
    // push out along smaller penetration
    const pf = hl - Math.abs(lf), pr = hw - Math.abs(lr);
    let nx, nz;
    if (pf < pr) { const s = Math.sign(lf) || 1; nx = sh * s; nz = ch * s; p.x += nx * pf; p.z += nz * pf; }
    else { const s = Math.sign(lr) || 1; nx = -ch * s; nz = sh * s; p.x += nx * pr; p.z += nz * pr; }
    const rel = (v.vx - vel.x) * nx + (v.vz - vel.z) * nz;
    if (rel > out.rel) { out.v = v; out.rel = rel; out.nx = nx; out.nz = nz; }
  }
  return out;
}
