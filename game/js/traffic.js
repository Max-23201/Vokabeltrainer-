// Traffic AI, police AI and pedestrians
import * as THREE from 'three';
import { P, N, HALF, DIRS, rightOf, lightState, LANES, EXT, SIDE } from './world.js';
import { Vehicle, randomType, randomPaint } from './vehicles.js';
import { Human, randomLook } from './human.js';

const wrap = (a) => { while (a > Math.PI) a -= 2 * Math.PI; while (a < -Math.PI) a += 2 * Math.PI; return a; };
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const inGrid = (i, j) => Math.abs(i) <= N && Math.abs(j) <= N;

export class AI {
  constructor(v, mode) {
    this.v = v; this.mode = mode;
    this.i = 0; this.j = 0; this.d = 0; this.lane = 0; this.off = LANES[0]; this.offT = LANES[0];
    this.phase = 'straight'; this.d2 = -1; this.t = 0;
    this.p0 = new THREE.Vector2(); this.p1 = new THREE.Vector2(); this.p2 = new THREE.Vector2(); this.arc = 10;
    this.cruise = 11 + Math.random() * 3;
    this.stuck = 0; this.reverse = 0; this.blocked = 0; this.direct = false; this.lostT = 0;
    this.honk = 0;
  }
  // put vehicle at segment start
  spawnOn(i, j, d, lane, s) {
    this.i = i; this.j = j; this.d = d; this.lane = lane; this.off = this.offT = LANES[lane];
    this.phase = 'straight'; this.d2 = -1;
    const [fx, fz] = DIRS[d], [rx, rz] = rightOf(d);
    const x = i * P + fx * s + rx * this.off, z = j * P + fz * s + rz * this.off;
    this.v.place(x, z, Math.atan2(fx, fz));
  }
  attach() {
    const v = this.v;
    const sh = Math.sin(v.heading), ch = Math.cos(v.heading);
    const x = v.pos.x, z = v.pos.z;
    const kx = Math.round(x / P), kz = Math.round(z / P);
    const dV = Math.abs(x - kx * P), dH = Math.abs(z - kz * P);
    let alongX = Math.abs(sh) > Math.abs(ch);
    if (alongX && dH > HALF + 3 && dV < HALF + 3) alongX = false;
    else if (!alongX && dV > HALF + 3 && dH < HALF + 3) alongX = true;
    let d;
    if (alongX) { d = sh > 0 ? 0 : 2; this.j = clamp(kz, -N, N); this.i = clamp(d === 0 ? Math.floor(x / P) : Math.ceil(x / P), -N, N); }
    else { d = ch > 0 ? 1 : 3; this.i = clamp(kx, -N, N); this.j = clamp(d === 1 ? Math.floor(z / P) : Math.ceil(z / P), -N, N); }
    const [fx, fz] = DIRS[d];
    if (!inGrid(this.i + fx, this.j + fz)) { d = (d + 2) % 4; this.i += fx; this.j += fz; this.i = clamp(this.i, -N, N); this.j = clamp(this.j, -N, N); }
    this.d = d;
    const [rx, rz] = rightOf(d);
    const lat = (x - this.i * P) * rx + (z - this.j * P) * rz;
    this.off = clamp(lat, -2, 7);
    this.lane = Math.abs(lat - LANES[1]) < Math.abs(lat - LANES[0]) ? 1 : 0;
    this.offT = LANES[this.lane];
    this.phase = 'straight'; this.d2 = -1;
  }
  chooseNext(playerPos) {
    const [fx, fz] = DIRS[this.d];
    const bi = this.i + fx, bj = this.j + fz;
    const opts = [];
    for (let d = 0; d < 4; d++) {
      if (d === (this.d + 2) % 4) continue;
      const [ax, az] = DIRS[d];
      if (inGrid(bi + ax, bj + az)) opts.push(d);
    }
    if (!opts.length) { this.d2 = (this.d + 2) % 4; return; }
    if (this.mode === 'police' && playerPos) {
      let best = opts[0], bd = 1e9;
      for (const d of opts) {
        const [ax, az] = DIRS[d];
        const dd = Math.hypot((bi + ax) * P - playerPos.x, (bj + az) * P - playerPos.z);
        if (dd < bd) { bd = dd; best = d; }
      }
      this.d2 = best; return;
    }
    if (opts.includes(this.d) && Math.random() < 0.55) { this.d2 = this.d; return; }
    this.d2 = opts[Math.floor(Math.random() * opts.length)];
  }
}

const _bez = new THREE.Vector2();
function bez(a, b, c, t, out) {
  const u = 1 - t;
  return out.set(u * u * a.x + 2 * u * t * b.x + t * t * c.x, u * u * a.y + 2 * u * t * b.y + t * t * c.y);
}

export class TrafficSystem {
  constructor(scene, world, quality, wheels) {
    this.scene = scene; this.world = world; this.q = quality; this.wheels = wheels;
    this.vehicles = [];
    this.traffic = [];
    this.police = [];
    this.parked = [];
    this.peds = [];
    this.wanted = 0; this.wantedT = 0; this.seenT = 0; this.seen = false;
    this.time = 0;
    const r = Math.random;
    for (let k = 0; k < quality.traffic; k++) {
      const v = new Vehicle(scene, randomType(), randomPaint(), quality);
      v.ai = new AI(v, 'traffic');
      v.driver = 'ai';
      v.npc = new Human(scene, randomLook(), false);
      this.seat(v.npc, v);
      this.vehicles.push(v); this.traffic.push(v);
      v.setVisible(false);
    }
    for (let k = 0; k < 4; k++) {
      const v = new Vehicle(scene, 'police', 0x16181c, quality);
      v.paint.color.set(0x121416); v.baseColor.set(0x121416);
      v.ai = new AI(v, 'police'); v.ai.cruise = 26;
      v.driver = 'ai';
      v.npc = new Human(scene, { ...randomLook(), top: 0x1d2f55, bottom: 0x1d2433, hairStyle: 'cap', glasses: true, shorts: false, skirt: false, sleeveless: false }, false);
      this.seat(v.npc, v);
      v.setVisible(false);
      v.npc.setVisible(false);
      this.vehicles.push(v); this.police.push(v);
    }
    // pedestrians
    for (let k = 0; k < quality.peds; k++) {
      const h = new Human(scene, randomLook(), quality.shadows && k < 8);
      const p = { h, pos: new THREE.Vector3(), heading: 0, s: 0, dir: 1, inset: 2.1 + r() * 0.9, speed: 1.1 + r() * 0.5, state: 'walk', timer: r() * 10, vel: new THREE.Vector3(), b: null };
      this.peds.push(p);
      h.setVisible(false);
    }
  }

  seat(h, v) {
    v.body.add(h.root);
    const d = v.def;
    h.root.position.set(d.driverX, d.seatY - 0.98 * h.look.height, d.seatU);
    h.root.rotation.set(0, 0, 0);
    h.animate(0, 0, { sit: true });
  }

  addParked(type, color, x, z, h) {
    const v = new Vehicle(this.scene, type, color, this.q);
    v.place(x, z, h); v.parked = true;
    this.vehicles.push(v); this.parked.push(v);
    return v;
  }

  visible(cam, x, z) {
    const dx = x - cam.position.x, dz = z - cam.position.z;
    const l = Math.hypot(dx, dz) || 1;
    cam.getWorldDirection(this._cd || (this._cd = new THREE.Vector3()));
    return (dx * this._cd.x + dz * this._cd.z) / l > 0.35;
  }

  spawnTraffic(v, center, cam, minD, maxD, mustHide) {
    for (let tries = 0; tries < 25; tries++) {
      const i = clamp(Math.round(center.x / P) + Math.floor(Math.random() * 7) - 3, -N, N);
      const j = clamp(Math.round(center.z / P) + Math.floor(Math.random() * 7) - 3, -N, N);
      const d = Math.floor(Math.random() * 4);
      const [fx, fz] = DIRS[d];
      if (!inGrid(i + fx, j + fz)) continue;
      const s = 14 + Math.random() * (P - 32);
      const lane = Math.random() < 0.5 ? 0 : 1;
      const [rx, rz] = rightOf(d);
      const x = i * P + fx * s + rx * LANES[lane], z = j * P + fz * s + rz * LANES[lane];
      const dist = Math.hypot(x - center.x, z - center.z);
      if (dist < minD || dist > maxD) continue;
      if (mustHide && this.visible(cam, x, z) && dist < 160) continue;
      let ok = true;
      for (const o of this.vehicles) if (o !== v && o.active && Math.hypot(o.pos.x - x, o.pos.z - z) < 10) { ok = false; break; }
      if (!ok) continue;
      v.ai.spawnOn(i, j, d, lane, s);
      v.setVisible(true);
      return true;
    }
    return false;
  }

  initialSpawn(center, cam) {
    for (const v of this.traffic) this.spawnTraffic(v, center, cam, 20, 200, false);
  }

  // ------------- per frame -------------
  update(dt, ctx) {
    this.time += dt;
    const { player, cam, night } = ctx;
    const pp = player.pos;
    // recycle traffic
    for (const v of this.traffic) {
      if (v.driver === 'player') continue;
      const d = Math.hypot(v.pos.x - pp.x, v.pos.z - pp.z);
      const fresh = this.time - v.lastUsed < 40 && d < 150;
      if (!v.active || (d > 240 && !fresh) || (d > 130 && !this.visible(cam, v.pos.x, v.pos.z) && !fresh && v.driver !== 'ai')) {
        if (v.driver !== 'ai') { v.driver = 'ai'; v.ai.mode = 'traffic'; if (v.npc) { this.seat(v.npc, v); v.npc.setVisible(true); } }
        v.setColor(randomPaint());
        v.parked = false;
        if (!this.spawnTraffic(v, pp, cam, 90, 210, true)) v.setVisible(false);
      }
    }
    // police spawning
    const want = this.wanted > 0 ? Math.min(4, this.wanted) : 0;
    let activeP = 0;
    for (const v of this.police) if (v.active && v.ai.mode === 'police') activeP++;
    if (activeP < want) {
      for (const v of this.police) {
        if (v.active || v.driver === 'player') continue;
        if (this.spawnTraffic(v, pp, cam, 90, 170, true)) { v.driver = 'ai'; v.ai.mode = 'police'; v.ai.cruise = 26; v.health = 100; v.npc.setVisible(true); this.seat(v.npc, v); break; }
      }
    }
    for (const v of this.police) {
      if (!v.active || v.driver === 'player') continue;
      const d = Math.hypot(v.pos.x - pp.x, v.pos.z - pp.z);
      if (this.wanted === 0 && v.ai.mode === 'police') { v.ai.mode = 'traffic'; v.ai.cruise = 12; v.ai.direct = false; v.ai.attach(); }
      if ((this.wanted === 0 && d > 150) || d > 320 || (v.wrecked && d > 80) || (v.ai.mode === 'none' && d > 120)) { v.setVisible(false); v.npc.setVisible(false); }
    }

    // drive AIs
    const ws = this.wheels;
    for (const v of this.vehicles) {
      if (!v.active) continue;
      if (v.driver === 'ai' && !v.wrecked) this.drive(v, dt, ctx);
      else if (v.driver !== 'player') { v.throttle = 0; v.steerIn = 0; v.handbrake = v.parked || v.speed < 2; }
      if (v.driver !== 'player') v.update(dt, this.world);
      // police lights
      if (v.redM) {
        const on = v.ai.mode === 'police';
        const f = Math.sin(this.time * 14) > 0;
        v.redM.emissiveIntensity = on && f ? 6 : 0.1;
        v.blueM.emissiveIntensity = on && !f ? 6 : 0.1;
      }
      v.setLights(night, v.throttle < -0.05 || (v.handbrake && v.driver === 'ai'));
    }

    // wanted logic
    if (this.wanted > 0) {
      this.seen = false;
      for (const v of this.police) {
        if (!v.active || v.ai.mode !== 'police') continue;
        const d = Math.hypot(v.pos.x - pp.x, v.pos.z - pp.z);
        if (d < 25 || (d < 75 && !this.world.lineBlocked(v.pos.x, v.pos.z, pp.x, pp.z, 3))) this.seen = true;
      }
      if (this.seen) this.seenT = 0; else this.seenT += dt;
      if (this.seenT > 8 + this.wanted * 3) { this.wanted = 0; this.seenT = 0; ctx.onEvade && ctx.onEvade(); }
    }

    this.updatePeds(dt, ctx);
  }

  drive(v, dt, ctx) {
    const ai = v.ai;
    const pp = ctx.player.pos;
    let target = _tgt;
    let tSpeed = ai.cruise;
    const police = ai.mode === 'police';
    const sp = v.fwdSpeed;

    // police direct chase
    if (police) {
      const dx = pp.x - v.pos.x, dz = pp.z - v.pos.z, d = Math.hypot(dx, dz);
      const los = d < 80 && !this.world.lineBlocked(v.pos.x, v.pos.z, pp.x, pp.z, 3);
      if (los && d < 70) { ai.direct = true; ai.lostT = 0; }
      else if (ai.direct) { ai.lostT += dt; if (ai.lostT > 2) { ai.direct = false; ai.attach(); } }
      if (ai.direct) {
        const pv = ctx.player.vel;
        target.set(pp.x + pv.x * 0.6, pp.z + pv.z * 0.6);
        tSpeed = d < 14 ? Math.max(4, Math.hypot(pv.x, pv.z) + 2) : 34;
        if (ctx.player.mode === 'foot' && d < 9) tSpeed = 0;
        return this.steerTo(v, target, tSpeed, dt, true);
      }
    }

    const [fx, fz] = DIRS[ai.d], [rx, rz] = rightOf(ai.d);
    const ax = ai.i * P, az = ai.j * P;
    // lane offset easing
    ai.off += clamp(ai.offT - ai.off, -2 * dt, 2 * dt);
    if (ai.phase === 'straight') {
      const s = (v.pos.x - ax) * fx + (v.pos.z - az) * fz;
      if (ai.d2 < 0 && s > P - 40) ai.chooseNext(pp);
      const stopS = P - 12;
      if (s > stopS) {
        if (ai.d2 < 0) ai.chooseNext(pp);
        const bx = ax + fx * P, bz = az + fz * P;
        if (ai.d2 === ai.d) { ai.i += fx; ai.j += fz; ai.d2 = -1; return this.drive(v, 0, ctx) || undefined; }
        // set up turn
        const [gx, gz] = DIRS[ai.d2], [sx, sz] = rightOf(ai.d2);
        const off2 = ai.d2 === (ai.d + 2) % 4 ? LANES[0] : ai.off;
        ai.p0.set(bx - fx * 12 + rx * ai.off, bz - fz * 12 + rz * ai.off);
        ai.p2.set(bx + gx * 12 + sx * off2, bz + gz * 12 + sz * off2);
        if (ai.d2 === (ai.d + 2) % 4) ai.p1.set(bx + fx * 4, bz + fz * 4);
        else ai.p1.set(bx + rx * ai.off + sx * off2, bz + rz * ai.off + sz * off2);
        ai.arc = ai.p0.distanceTo(ai.p1) + ai.p1.distanceTo(ai.p2);
        ai.t = 0; ai.phase = 'turn'; ai.offAfter = off2;
      } else {
        const look = 5 + Math.abs(sp) * 0.45;
        target.set(ax + fx * (s + look) + rx * ai.off, az + fz * (s + look) + rz * ai.off);
        // traffic lights
        if (!police) {
          const st = lightState(ai.d % 2, this.time);
          const toStop = stopS - 0.5 - s;
          if (st !== 'G' && toStop > 0 && !(st === 'Y' && toStop < 7)) {
            const bi = ai.i + fx, bj = ai.j + fz;
            if (inGrid(bi, bj)) tSpeed = Math.min(tSpeed, Math.sqrt(Math.max(0, 2 * 4 * (toStop - 0.5))));
          }
          if (ai.d2 >= 0 && ai.d2 !== ai.d && s > P - 32) tSpeed = Math.min(tSpeed, 7);
        } else if (ai.d2 >= 0 && ai.d2 !== ai.d && s > P - 30) tSpeed = Math.min(tSpeed, 13);
      }
    }
    if (ai.phase === 'turn') {
      ai.t += Math.max(0.5, Math.abs(sp)) * dt / ai.arc;
      bez(ai.p0, ai.p1, ai.p2, Math.min(1, ai.t + 4.5 / ai.arc), target);
      tSpeed = Math.min(tSpeed, police ? 12 : 6.5);
      if (ai.t >= 1) {
        const [fx2, fz2] = DIRS[ai.d];
        ai.i += fx2; ai.j += fz2; ai.d = ai.d2; ai.d2 = -1; ai.phase = 'straight';
        ai.off = ai.offAfter; ai.offT = LANES[ai.off > 3.5 ? 1 : 0]; ai.lane = ai.off > 3.5 ? 1 : 0;
      }
    }
    // obstacles ahead
    const sh = Math.sin(v.heading), ch = Math.cos(v.heading);
    let block = 1e9, blockSpeed = 0, blocker = null;
    for (const o of this.vehicles) {
      if (o === v || !o.active) continue;
      const dx = o.pos.x - v.pos.x, dz = o.pos.z - v.pos.z;
      if (dx * dx + dz * dz > 625) continue;
      const ahead = dx * sh + dz * ch, lat = dx * -ch + dz * sh;
      if (ahead > 0 && ahead < 25 && Math.abs(lat) < (o.def.W + v.def.W) / 2 + 0.3) {
        if (ahead < block) { block = ahead; blockSpeed = o.fwdSpeed; blocker = o; }
      }
    }
    if (ctx.player.mode === 'foot') {
      const dx = pp.x - v.pos.x, dz = pp.z - v.pos.z;
      const ahead = dx * sh + dz * ch, lat = dx * -ch + dz * sh;
      if (ahead > 0 && ahead < 14 && Math.abs(lat) < 1.6 && !police) { if (ahead < block) { block = ahead; blockSpeed = 0; } if (ahead < 9) ai.honk += dt; }
    }
    for (const p of this.peds) {
      if (p.state === 'down' || !p.b) continue;
      const dx = p.pos.x - v.pos.x, dz = p.pos.z - v.pos.z;
      if (dx * dx + dz * dz > 225 || !this.world.isRoad(p.pos.x, p.pos.z)) continue;
      const ahead = dx * sh + dz * ch, lat = dx * -ch + dz * sh;
      if (ahead > 0 && ahead < 12 && Math.abs(lat) < 1.5 && !police && ahead < block) { block = ahead; blockSpeed = 0; }
    }
    if (block < 1e8) {
      const gap = v.def.L / 2 + 3.5;
      const lim = Math.max(0, (block - gap) * 0.9 + Math.max(0, blockSpeed) * 0.6);
      tSpeed = Math.min(tSpeed, lim);
      if (police && block < 9 && blocker && blocker.driver !== 'player') tSpeed = Math.min(tSpeed, 3);
    }
    // lane change if blocked by a stopped thing
    if (ai.phase === 'straight' && block < 16 && blockSpeed < 1 && Math.abs(sp) < 2 && tSpeed < 1 && lightState(ai.d % 2, this.time) === 'G') {
      ai.blocked += dt;
      if (ai.blocked > 2.5) {
        ai.blocked = 0;
        const other = 1 - ai.lane;
        ai.lane = other; ai.offT = LANES[other];
      }
    } else ai.blocked = Math.max(0, ai.blocked - dt);
    this.steerTo(v, target, tSpeed, dt, police);
  }

  steerTo(v, target, tSpeed, dt, aggressive) {
    const ai = v.ai;
    const sp = v.fwdSpeed;
    // stuck recovery
    if (ai.reverse > 0) {
      ai.reverse -= dt;
      v.throttle = -0.8; v.handbrake = false;
      v.steerIn = -ai.revSteer;
      return;
    }
    if (tSpeed > 3 && Math.abs(sp) < 0.6) { ai.stuck += dt; if (ai.stuck > (aggressive ? 1.2 : 5)) { ai.stuck = 0; ai.reverse = aggressive ? 1.0 : 1.6; ai.revSteer = v.steerIn || 1; } }
    else ai.stuck = 0;
    const dx = target.x - v.pos.x, dz = target.y - v.pos.z;
    const des = Math.atan2(dx, dz);
    const diff = wrap(des - v.heading);
    v.steerIn = clamp(diff * (aggressive ? 2.8 : 2.2), -1, 1);
    if (Math.abs(diff) > 1.2 && aggressive) tSpeed = Math.min(tSpeed, 12);
    const err = tSpeed - sp;
    if (tSpeed < 0.4 && Math.abs(sp) < 0.8) { v.throttle = 0; v.handbrake = true; return; }
    v.handbrake = false;
    v.throttle = clamp(err * 0.4, -1, 1);
  }

  // ------------- pedestrians -------------
  pedPos(p) {
    const b = p.b, e = p.inset;
    const w = b.x1 - b.x0 - 2 * e, d = b.z1 - b.z0 - 2 * e;
    const per = 2 * (w + d);
    let s = ((p.s % per) + per) % per;
    p.s = s;
    let x, z, tx, tz;
    if (s < w) { x = b.x0 + e + s; z = b.z0 + e; tx = 1; tz = 0; }
    else if (s < w + d) { x = b.x1 - e; z = b.z0 + e + (s - w); tx = 0; tz = 1; }
    else if (s < 2 * w + d) { x = b.x1 - e - (s - w - d); z = b.z1 - e; tx = -1; tz = 0; }
    else { x = b.x0 + e; z = b.z1 - e - (s - 2 * w - d); tx = 0; tz = -1; }
    p.pos.x = x; p.pos.z = z;
    p.heading = Math.atan2(tx * p.dir, tz * p.dir);
  }

  spawnPed(p, center, cam, minD, maxD, hide) {
    for (let k = 0; k < 20; k++) {
      const b = this.world.blocks[Math.floor(Math.random() * this.world.blocks.length)];
      const d = Math.hypot(b.cx - center.x, b.cz - center.z);
      if (d > maxD || d < minD - 40) continue;
      p.b = b; p.s = Math.random() * 200; p.dir = Math.random() < 0.5 ? 1 : -1;
      this.pedPos(p);
      const dd = Math.hypot(p.pos.x - center.x, p.pos.z - center.z);
      if (dd < minD) continue;
      if (hide && dd < 90 && this.visible(cam, p.pos.x, p.pos.z)) continue;
      p.state = 'walk'; p.timer = 3 + Math.random() * 10;
      p.pos.y = 0.15;
      p.h.setVisible(true);
      p.h.root.rotation.set(0, 0, 0);
      return true;
    }
    return false;
  }

  updatePeds(dt, ctx) {
    const pp = ctx.player.pos;
    for (const p of this.peds) {
      const d = p.b ? Math.hypot(p.pos.x - pp.x, p.pos.z - pp.z) : 1e9;
      if (!p.b || d > 150 || (p.state === 'down' && p.timer <= 0 && d > 30)) {
        if (!this.spawnPed(p, pp, ctx.cam, p.b ? 60 : 8, 140, !!p.b)) { p.h.setVisible(false); p.b = null; }
        continue;
      }
      p.timer -= dt;
      let speed = 0;
      if (p.state === 'down') {
        p.pos.x += p.vel.x * dt; p.pos.z += p.vel.z * dt; p.pos.y = Math.max(this.world.groundY(p.pos.x, p.pos.z), p.pos.y + p.vel.y * dt);
        p.vel.y -= 20 * dt;
        p.vel.x *= Math.exp(-dt * 2.5); p.vel.z *= Math.exp(-dt * 2.5);
        const hit = this.world.collideCircle(p.pos, 0.3, 0);
        if (hit) { p.vel.x *= -0.3; p.vel.z *= -0.3; }
      } else {
        if (p.state === 'walk' && p.timer < 0) {
          if (Math.random() < 0.3) { p.state = 'idle'; p.timer = 2 + Math.random() * 5; }
          else { p.timer = 5 + Math.random() * 10; if (Math.random() < 0.2) p.dir *= -1; }
        } else if (p.state === 'idle' && p.timer < 0) { p.state = 'walk'; p.timer = 5 + Math.random() * 10; }
        else if (p.state === 'flee' && p.timer < 0) { p.state = 'walk'; p.timer = 5; }
        speed = p.state === 'walk' ? p.speed : p.state === 'flee' ? 4.6 : 0;
        // threat check
        if (p.state !== 'flee') {
          for (const v of this.vehicles) {
            if (!v.active || v.speed < 9) continue;
            const dx = p.pos.x - v.pos.x, dz = p.pos.z - v.pos.z;
            if (dx * dx + dz * dz < 64) { this.flee(p, v.pos); break; }
          }
          if (ctx.player.alarm && Math.hypot(p.pos.x - pp.x, p.pos.z - pp.z) < 25) this.flee(p, pp);
        }
        p.s += speed * p.dir * dt;
        this.pedPos(p);
        p.pos.y = 0.15;
      }
      const h = p.h;
      h.root.position.copy(p.pos);
      if (p.state !== 'down') h.root.rotation.y = p.heading;
      if (d < 75) h.animate(dt, speed, { down: p.state === 'down', flee: p.state === 'flee' });
      h.root.visible = d < 130;
    }
  }

  flee(p, from) {
    if (p.state === 'down') return;
    p.state = 'flee'; p.timer = 5 + Math.random() * 3;
    // choose direction along perimeter that moves away
    const ox = p.pos.x, oz = p.pos.z;
    p.s += 0.5; this.pedPos(p);
    const dPlus = Math.hypot(p.pos.x - from.x, p.pos.z - from.z);
    p.s -= 1; this.pedPos(p);
    const dMinus = Math.hypot(p.pos.x - from.x, p.pos.z - from.z);
    p.s += 0.5; p.pos.x = ox; p.pos.z = oz;
    p.dir = dPlus > dMinus ? 1 : -1;
  }

  knock(p, vx, vz, speed) {
    p.state = 'down'; p.timer = 8;
    p.vel.set(vx * 0.9, Math.min(7, speed * 0.35), vz * 0.9);
    p.h.root.rotation.y = Math.atan2(vx, vz) + Math.PI;
  }

  pushWheels(ws) {
    for (const v of this.vehicles) if (v.active && v.root.visible) v.pushWheels(ws);
  }
}
const _tgt = new THREE.Vector2();
