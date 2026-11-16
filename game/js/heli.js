// Helicopter model + flight model
import * as THREE from 'three';
import { GeoBatch, mat4 } from './geo.js';

export class Heli {
  constructor(scene, quality) {
    const root = new THREE.Group();
    const body = new THREE.Group(); root.add(body);
    const paint = new THREE.MeshPhysicalMaterial({ color: 0xf4f4f2, metalness: 0.4, roughness: 0.3, clearcoat: 1, clearcoatRoughness: 0.1 });
    const stripe = new THREE.MeshStandardMaterial({ color: 0x1b4f8a, metalness: 0.3, roughness: 0.35 });
    const glass = new THREE.MeshPhysicalMaterial({ color: 0x10202a, roughness: 0.05, metalness: 0.3, transparent: true, opacity: 0.75 });
    const dark = new THREE.MeshStandardMaterial({ color: 0x222428, roughness: 0.5, metalness: 0.5 });
    // fuselage via lathe (teardrop), oriented along +z
    const prof = [];
    for (let i = 0; i <= 16; i++) {
      const t = i / 16;
      const r = Math.sin(Math.pow(t, 0.7) * Math.PI) * 0.95 + 0.02;
      prof.push(new THREE.Vector2(r, (t - 0.5) * 4.6));
    }
    const fus = new THREE.LatheGeometry(prof, 18);
    fus.rotateX(Math.PI / 2);
    const fb = new GeoBatch();
    fb.add(fus, mat4(0, 1.45, 0.1, 0, 0, 0, 1, 0.92, 1));
    const fm = new THREE.Mesh(fb.build(), paint); fm.castShadow = quality.shadows; body.add(fm);
    // cockpit glass bubble
    const bub = new THREE.SphereGeometry(0.9, 16, 12, 0, Math.PI * 2, 0, Math.PI * 0.6);
    const gm = new THREE.Mesh(bub, glass); gm.position.set(0, 1.55, 1.3); gm.rotation.x = 1.1; gm.scale.set(0.98, 1.05, 1.1); body.add(gm);
    // stripe
    const st = new THREE.Mesh(new THREE.BoxGeometry(1.92, 0.18, 3.0), stripe); st.position.set(0, 1.25, -0.1); body.add(st);
    // tail boom
    const boom = new THREE.Mesh(new THREE.CylinderGeometry(0.12, 0.28, 4.6, 10), paint);
    boom.rotation.x = Math.PI / 2 - 0.06; boom.position.set(0, 1.75, -3.9); boom.castShadow = quality.shadows; body.add(boom);
    const fin = new THREE.Mesh(new THREE.BoxGeometry(0.08, 1.3, 0.8), stripe); fin.position.set(0, 2.25, -6.1); fin.rotation.x = -0.35; body.add(fin);
    const hstab = new THREE.Mesh(new THREE.BoxGeometry(1.6, 0.06, 0.45), paint); hstab.position.set(0, 1.85, -5.6); body.add(hstab);
    // skids
    const skidGeo = new THREE.CylinderGeometry(0.05, 0.05, 3.4, 6);
    for (const s of [-1, 1]) {
      const sk = new THREE.Mesh(skidGeo, dark); sk.rotation.x = Math.PI / 2; sk.position.set(s * 0.95, 0.08, 0.2); body.add(sk);
      for (const z of [-0.6, 1.0]) { const leg = new THREE.Mesh(new THREE.CylinderGeometry(0.04, 0.04, 0.8, 5), dark); leg.position.set(s * 0.8, 0.45, z); leg.rotation.z = s * 0.35; body.add(leg); }
    }
    // mast + rotor
    const mast = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.1, 0.5, 8), dark); mast.position.set(0, 2.5, 0.2); body.add(mast);
    this.rotor = new THREE.Group(); this.rotor.position.set(0, 2.75, 0.2);
    const blade = new THREE.BoxGeometry(0.28, 0.04, 5.2);
    for (let i = 0; i < 4; i++) { const b = new THREE.Mesh(blade, dark); b.rotation.z = 0.04; b.castShadow = quality.shadows; const g = new THREE.Group(); b.position.z = 2.6; g.add(b); g.rotation.y = i * Math.PI / 2; this.rotor.add(g); }
    const disc = new THREE.Mesh(new THREE.CircleGeometry(5.3, 32), new THREE.MeshBasicMaterial({ color: 0x222222, transparent: true, opacity: 0, depthWrite: false, side: THREE.DoubleSide }));
    disc.rotation.x = -Math.PI / 2; this.rotor.add(disc); this.disc = disc;
    body.add(this.rotor);
    this.tail = new THREE.Group(); this.tail.position.set(0.12, 2.2, -6.15);
    for (let i = 0; i < 2; i++) { const b = new THREE.Mesh(new THREE.BoxGeometry(0.03, 1.1, 0.1), dark); b.rotation.x = i * Math.PI / 2; this.tail.add(b); }
    body.add(this.tail);
    // nav lights
    const red = new THREE.Mesh(new THREE.SphereGeometry(0.06, 6, 4), new THREE.MeshBasicMaterial({ color: 0xff2020 }));
    red.position.set(0.95, 1.4, 0.4); body.add(red);
    const grn = new THREE.Mesh(new THREE.SphereGeometry(0.06, 6, 4), new THREE.MeshBasicMaterial({ color: 0x20ff40 }));
    grn.position.set(-0.95, 1.4, 0.4); body.add(grn);
    scene.add(root);
    this.root = root; this.body = body;
    this.pos = new THREE.Vector3(); this.vel = new THREE.Vector3();
    this.yaw = 0; this.yawVel = 0; this.rotorSpeed = 0; this.pitch = 0; this.roll = 0;
    this.occupied = false; this.health = 100;
    this.seatOffset = new THREE.Vector3(0.38, 0.92, 1.15);
  }
  place(x, y, z, yaw) { this.pos.set(x, y, z); this.yaw = yaw; this.vel.set(0, 0, 0); this.sync(); }

  update(dt, input, world) {
    const on = this.occupied;
    this.rotorSpeed += ((on ? 1 : 0) - this.rotorSpeed) * Math.min(1, dt * (on ? 0.6 : 0.25));
    const lift = this.rotorSpeed > 0.8;
    const g = world.groundY(this.pos.x, this.pos.z);
    const onGround = this.pos.y <= g + 0.02;
    if (on && lift) {
      const fw = input.my, tr = input.mx;
      this.yawVel += (-tr * 1.4 - this.yawVel) * Math.min(1, dt * 3);
      const sh = Math.sin(this.yaw), ch = Math.cos(this.yaw);
      const acc = 16;
      this.vel.x += sh * fw * acc * dt; this.vel.z += ch * fw * acc * dt;
      const vy = (input.up ? 9 : 0) - (input.down ? 9 : 0);
      this.vel.y += (vy - this.vel.y) * Math.min(1, dt * 2.5);
      this.pitch += ((fw * 0.25) - this.pitch) * Math.min(1, dt * 3);
      this.roll += ((tr * 0.22) - this.roll) * Math.min(1, dt * 3);
    } else {
      this.vel.y -= 9.8 * dt * (1 - this.rotorSpeed * 0.9);
      this.yawVel *= Math.exp(-dt * 2);
      this.pitch *= Math.exp(-dt * 2); this.roll *= Math.exp(-dt * 2);
    }
    this.yaw += this.yawVel * dt;
    const damp = Math.exp(-dt * 0.9);
    this.vel.x *= damp; this.vel.z *= damp;
    const sp = Math.hypot(this.vel.x, this.vel.z);
    if (sp > 45) { this.vel.x *= 45 / sp; this.vel.z *= 45 / sp; }
    this.pos.addScaledVector(this.vel, dt);
    if (this.pos.y > 220) { this.pos.y = 220; this.vel.y = Math.min(0, this.vel.y); }
    // buildings
    const hit = world.collideCircle(this.pos, 3.2, this.pos.y);
    if (hit) {
      const vn = this.vel.x * hit.nx + this.vel.z * hit.nz;
      if (vn < 0) { this.vel.x -= hit.nx * vn * 1.4; this.vel.z -= hit.nz * vn * 1.4; this.impact = -vn; }
    }
    // roofs: land on buildings
    let floor = g;
    const boxes = world.query(this.pos.x, this.pos.z, 0.5);
    for (const b of boxes) if (b.kind === 'building' && this.pos.x > b.x0 && this.pos.x < b.x1 && this.pos.z > b.z0 && this.pos.z < b.z1 && this.pos.y >= b.h - 2.5) floor = Math.max(floor, b.h - 1);
    if (this.pos.y < floor) {
      if (this.vel.y < -8) this.impact = -this.vel.y;
      this.pos.y = floor; this.vel.y = Math.max(0, this.vel.y);
      this.vel.x *= Math.exp(-dt * 6); this.vel.z *= Math.exp(-dt * 6);
      this.yawVel *= Math.exp(-dt * 6);
    }
    this.landed = this.pos.y <= floor + 0.05;
    this.rotor.rotation.y += this.rotorSpeed * dt * 28;
    this.tail.rotation.x += this.rotorSpeed * dt * 40;
    this.disc.material.opacity = this.rotorSpeed * 0.22;
    this.sync();
  }
  sync() {
    this.root.position.copy(this.pos);
    this.root.rotation.y = this.yaw;
    this.body.rotation.set(this.pitch, 0, this.roll);
    this.root.updateMatrixWorld(true);
  }
}
