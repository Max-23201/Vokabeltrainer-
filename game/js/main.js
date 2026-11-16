// PALM HARBOR – open world browser game (mobile first)
import * as THREE from 'three';
import { Sky } from '../lib/Sky.js';
import { setAniso, skidMark, smokePuff, radialGlow } from './textures.js';
import { World, P, N, HALF, EXT, SHORE_X } from './world.js';
import { WheelSystem, TYPES } from './vehicles.js';
import { Human, randomLook } from './human.js';
import { TrafficSystem } from './traffic.js';
import { Heli } from './heli.js';
import { Controls } from './controls.js';
import { HUD } from './hud.js';
import { Audio } from './audio.js';
import { vehicleVsWorld, vehicleVsVehicle, charVsVehicles } from './physics.js';

const isMobile = matchMedia('(pointer: coarse)').matches || /Android|iPhone|iPad/i.test(navigator.userAgent);
const DPR = window.devicePixelRatio || 1;
const QUALITY = {
  low: { name: 'Niedrig', pr: Math.min(DPR, 1) * 0.75, shadows: false, shadowSize: 512, shadowExt: 40, traffic: 10, peds: 12, plants: 0.5, physical: false, aa: false, far: 700 },
  mid: { name: 'Mittel', pr: Math.min(DPR, 1.25), shadows: true, shadowSize: 1024, shadowExt: 45, traffic: 16, peds: 20, plants: 0.8, physical: true, aa: false, far: 1000 },
  high: { name: 'Hoch', pr: Math.min(DPR, 2), shadows: true, shadowSize: 2048, shadowExt: 75, traffic: 24, peds: 30, plants: 1, physical: true, aa: true, far: 1400 },
};

const LOOKS = [
  { female: false, skin: 0xc68a62, hair: 0x1a1210, top: 0x2f6f9a, bottom: 0xcdbb94, shoes: 0xf5f5f5, shorts: true, sleeveless: false, hairStyle: 'short', glasses: true, skirt: false, height: 1.03, build: 1.08, pattern: true },
  { female: true, skin: 0xa36b45, hair: 0x1a1210, top: 0xe07a3a, bottom: 0x2a3b5c, shoes: 0xf5f5f5, shorts: false, sleeveless: true, hairStyle: 'long', glasses: true, skirt: false, height: 0.97, build: 1, pattern: false },
];

const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;
const wrap = (a) => { while (a > Math.PI) a -= 2 * Math.PI; while (a < -Math.PI) a += 2 * Math.PI; return a; };

let G = null;

// ---------------- menu ----------------
const menu = document.getElementById('menu');
let selChar = 0, selQ = isMobile ? 'mid' : 'high';
document.querySelectorAll('.char').forEach((el) => el.addEventListener('click', () => {
  selChar = +el.dataset.i;
  document.querySelectorAll('.char').forEach((e) => e.classList.toggle('sel', e === el));
}));
document.querySelectorAll('.qbtn').forEach((el) => {
  el.classList.toggle('sel', el.dataset.q === selQ);
  el.addEventListener('click', () => { selQ = el.dataset.q; document.querySelectorAll('.qbtn').forEach((e) => e.classList.toggle('sel', e === el)); });
});
document.getElementById('play').addEventListener('click', async () => {
  menu.classList.add('hidden');
  document.getElementById('loading').classList.remove('hidden');
  try { if (isMobile && document.documentElement.requestFullscreen) await document.documentElement.requestFullscreen({ navigationUI: 'hide' }); } catch (_) {}
  try { if (screen.orientation && screen.orientation.lock) await screen.orientation.lock('landscape'); } catch (_) {}
  const audio = new Audio(); audio.init();
  setTimeout(() => {
    try { G = new Game(QUALITY[selQ], LOOKS[selChar], audio); window.G = G; }
    catch (e) { console.error(e); document.getElementById('loading').innerHTML = '<p>Fehler beim Laden: ' + e.message + '</p>'; return; }
    document.getElementById('loading').classList.add('hidden');
    document.getElementById('hud').classList.remove('hidden');
    G.hud.resize();
    G.start();
  }, 60);
});

// ---------------- game ----------------
class Game {
  constructor(q, look, audio) {
    this.q = q; this.audio = audio;
    const renderer = this.renderer = new THREE.WebGLRenderer({ antialias: q.aa, powerPreference: 'high-performance', stencil: false });
    renderer.setPixelRatio(q.pr);
    renderer.setSize(window.innerWidth, window.innerHeight);
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 0.55;
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    renderer.shadowMap.enabled = q.shadows;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    document.getElementById('game').appendChild(renderer.domElement);
    setAniso(Math.min(8, renderer.capabilities.getMaxAnisotropy()));
    this.pr = q.pr;

    const scene = this.scene = new THREE.Scene();
    const cam = this.cam = new THREE.PerspectiveCamera(62, window.innerWidth / window.innerHeight, 0.15, q.far);
    scene.add(cam);
    window.addEventListener('resize', () => this.resize());

    // sky + environment
    this.sky = new Sky(); this.sky.scale.setScalar(4000);
    const u = this.sky.material.uniforms;
    u.turbidity.value = 5.5; u.rayleigh.value = 1.4; u.mieCoefficient.value = 0.006; u.mieDirectionalG.value = 0.82;
    scene.add(this.sky);
    this.envSky = new Sky(); this.envSky.scale.setScalar(900);
    for (const k of ['turbidity', 'rayleigh', 'mieCoefficient', 'mieDirectionalG']) this.envSky.material.uniforms[k].value = u[k].value;
    this.envScene = new THREE.Scene(); this.envScene.add(this.envSky);
    this.pmrem = new THREE.PMREMGenerator(renderer);
    this.envRT = null; this.lastEnvElev = -99;
    scene.fog = new THREE.Fog(0xcfd8de, 120, q.far * 0.92);

    this.sun = new THREE.DirectionalLight(0xffffff, 3);
    this.sun.castShadow = q.shadows;
    if (q.shadows) {
      const s = this.sun.shadow;
      s.mapSize.set(q.shadowSize, q.shadowSize);
      s.camera.left = -q.shadowExt; s.camera.right = q.shadowExt; s.camera.top = q.shadowExt; s.camera.bottom = -q.shadowExt;
      s.camera.near = 10; s.camera.far = 700; s.bias = -0.0004; s.normalBias = 0.06;
    }
    scene.add(this.sun); scene.add(this.sun.target);
    this.hemi = new THREE.HemisphereLight(0xcfe3ff, 0x8a7a64, 0.6);
    scene.add(this.hemi);
    this.buildStars();

    // world
    this.world = new World(scene, q);
    const cap = (q.traffic + 4 + 14) * 4;
    this.wheels = new WheelSystem(scene, cap, q);
    this.traffic = new TrafficSystem(scene, this.world, q, this.wheels);

    // parked cars near spawn and around town
    const spots = this.world.parkingSpots;
    const lot = spots.filter((s) => s.lot);
    const sp = this.world.spawn;
    lot.sort((a, b) => Math.hypot(a.x - sp.x, a.z - sp.z) - Math.hypot(b.x - sp.x, b.z - sp.z));
    const special = [['convertible', 0xb3261e], ['sports', 0x15161a], ['sedan', 0x8d939a], ['suv', 0xf2f2f0], ['pickup', 0x6b4a36], ['sports', 0xe8e4da], ['sedan', 0x1d2f55]];
    this.traffic.addParked('convertible', 0xb3261e, sp.x + 2.3, sp.z + 3, Math.PI);
    special.slice(1).forEach(([t, c], i) => { if (lot[i * 2]) this.traffic.addParked(t, c, lot[i * 2].x, lot[i * 2].z, lot[i * 2].h); });
    const res = spots.filter((s) => !s.lot).sort(() => Math.random() - 0.5).slice(0, 7);
    for (const s of res) this.traffic.addParked(['sedan', 'suv', 'pickup', 'convertible', 'sports'][Math.floor(Math.random() * 5)], [0xf2f2f0, 0x9e1b1b, 0x18191b, 0x7fa8c9, 0xb8a888][Math.floor(Math.random() * 5)], s.x, s.z, s.h);

    // helicopter
    this.heli = new Heli(scene, q);
    const hp = this.world.helipad;
    this.heli.place(hp.x, 0.2, hp.z, Math.PI / 2);

    // player
    this.player = {
      human: new Human(scene, look, q.shadows),
      pos: new THREE.Vector3(sp.x, 0.15, sp.z), vel: new THREE.Vector3(), heading: Math.PI / 2,
      mode: 'foot', vehicle: null, health: 100, money: 500, onGround: true, down: 0, lastHit: 0, alarm: false,
    };
    this.player.human.root.position.copy(this.player.pos);
    this.camYaw = Math.PI * 0.5 + 0.6; this.camPitch = 0.22; this.camDist = 4.4;
    this.camPos = new THREE.Vector3();
    this.camLookOverride = 0;
    this.shake = 0;

    // fx
    this.buildFX();
    this.headlight = new THREE.SpotLight(0xfff2d8, 0, 60, 0.55, 0.5, 1.2);
    this.headlight.castShadow = false;
    scene.add(this.headlight); scene.add(this.headlight.target);

    this.controls = new Controls(renderer.domElement);
    this.hud = new HUD(this.world);
    this.hours = 18.1; this.time = 0;
    this.mission = null; this.missionN = 0; this.missionDelay = 3;
    this.pickups = [];
    this.fade = document.getElementById('fade');
    this.state = 'play';
    this.fpsAcc = 0; this.fpsN = 0; this.fpsLow = 0;
    this.bustT = 0;
    this.buildMarkers();
    this.bindUI();
    this.traffic.initialSpawn(this.player.pos, cam);
    this.updateSun(true);
    this.lastT = performance.now();
  }

  resize() {
    this.renderer.setSize(window.innerWidth, window.innerHeight);
    this.cam.aspect = window.innerWidth / window.innerHeight;
    this.cam.updateProjectionMatrix();
  }

  bindUI() {
    document.getElementById('pauseBtn').addEventListener('click', () => this.togglePause());
    document.getElementById('resume').addEventListener('click', () => this.togglePause());
    this.hud.mm.addEventListener('click', () => { this.bigMap = !this.bigMap; document.getElementById('mmWrap').classList.toggle('big', this.bigMap); setTimeout(() => this.hud.resize(), 30); });
    document.addEventListener('visibilitychange', () => { if (document.hidden && this.state === 'play') this.togglePause(); });
  }
  togglePause() {
    if (this.state === 'play') { this.state = 'pause'; document.getElementById('pause').classList.remove('hidden'); }
    else if (this.state === 'pause') { this.state = 'play'; document.getElementById('pause').classList.add('hidden'); this.lastT = performance.now(); this.audio.resume(); }
  }

  buildStars() {
    const n = 1500, pos = new Float32Array(n * 3);
    for (let i = 0; i < n; i++) {
      const a = Math.random() * Math.PI * 2, e = Math.random() * 1.4 + 0.08;
      pos[i * 3] = Math.cos(a) * Math.cos(e) * 1800; pos[i * 3 + 1] = Math.sin(e) * 1800; pos[i * 3 + 2] = Math.sin(a) * Math.cos(e) * 1800;
    }
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(pos, 3));
    this.starMat = new THREE.PointsMaterial({ color: 0xffffff, size: 2, sizeAttenuation: false, transparent: true, opacity: 0, fog: false, depthWrite: false });
    this.stars = new THREE.Points(g, this.starMat);
    this.stars.frustumCulled = false;
    this.scene.add(this.stars);
  }

  buildFX() {
    // skid marks
    this.skidN = 500; this.skidI = 0;
    const sm = new THREE.MeshBasicMaterial({ map: skidMark(), transparent: true, opacity: 0.55, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -4 });
    const g = new THREE.PlaneGeometry(0.24, 1); g.rotateX(-Math.PI / 2);
    this.skids = new THREE.InstancedMesh(g, sm, this.skidN);
    this.skids.frustumCulled = false;
    const zero = new THREE.Matrix4().makeScale(0, 0, 0);
    for (let i = 0; i < this.skidN; i++) this.skids.setMatrixAt(i, zero);
    this.scene.add(this.skids);
    this.skidTimer = 0;
    // smoke sprites
    const smat = new THREE.SpriteMaterial({ map: smokePuff(), color: 0xdddddd, transparent: true, depthWrite: false, opacity: 0.6 });
    this.smoke = [];
    for (let i = 0; i < 40; i++) { const s = new THREE.Sprite(smat.clone()); s.visible = false; this.scene.add(s); this.smoke.push({ s, life: 0, v: new THREE.Vector3() }); }
    this.smokeI = 0;
    this.glowTex = radialGlow();
  }
  puff(x, y, z, col = 0xdddddd, size = 1.2, vy = 1) {
    const p = this.smoke[this.smokeI++ % this.smoke.length];
    p.s.position.set(x, y, z); p.s.visible = true; p.life = 1; p.size = size;
    p.s.material.color.set(col);
    p.v.set((Math.random() - 0.5) * 0.8, vy * (0.6 + Math.random() * 0.6), (Math.random() - 0.5) * 0.8);
  }
  skid(x, z, h, len) {
    const m = new THREE.Matrix4().compose(new THREE.Vector3(x, 0.03 + (this.skidI % 7) * 0.001, z), new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 1, 0), h), new THREE.Vector3(1, 1, len));
    this.skids.setMatrixAt(this.skidI++ % this.skidN, m);
    this.skids.instanceMatrix.needsUpdate = true;
  }

  buildMarkers() {
    // mission marker: beam + ring
    const beamMat = new THREE.MeshBasicMaterial({ color: 0xffd23c, transparent: true, opacity: 0.35, depthWrite: false, side: THREE.DoubleSide, blending: THREE.AdditiveBlending, fog: false });
    const beam = new THREE.Mesh(new THREE.CylinderGeometry(1.6, 1.6, 60, 20, 1, true), beamMat);
    beam.position.y = 30;
    const ring = new THREE.Mesh(new THREE.TorusGeometry(2.6, 0.18, 6, 32), new THREE.MeshBasicMaterial({ color: 0xffd23c }));
    ring.rotation.x = Math.PI / 2; ring.position.y = 0.3;
    const arrow = new THREE.Mesh(new THREE.ConeGeometry(0.7, 1.4, 4), new THREE.MeshStandardMaterial({ color: 0xffd23c, emissive: 0xffa000, emissiveIntensity: 0.8 }));
    arrow.rotation.x = Math.PI; arrow.position.y = 4;
    this.marker = new THREE.Group(); this.marker.add(beam, ring, arrow); this.marker.visible = false;
    this.markerArrow = arrow; this.markerRing = ring;
    this.scene.add(this.marker);
    // cash pickup template
    this.cashGeo = new THREE.BoxGeometry(0.7, 0.5, 0.25);
    this.cashMat = new THREE.MeshStandardMaterial({ color: 0x2e9e4f, emissive: 0x30ff70, emissiveIntensity: 0.6, roughness: 0.4 });
    this.cashGlow = new THREE.SpriteMaterial({ map: this.glowTex, color: 0x50ff80, transparent: true, opacity: 0.7, depthWrite: false, blending: THREE.AdditiveBlending });
  }

  start() {
    this.hud.bigText('PALM HARBOR', 'Willkommen an der Küste', 3.5, 'title');
    setTimeout(() => this.hud.toast(isMobile ? 'Links ziehen = laufen · Rechts wischen = Kamera · Taste = einsteigen' : 'WASD laufen/fahren · Maus ziehen = Kamera · F = einsteigen · Leertaste = Handbremse/Springen · R = Radio', 6), 3500);
    const loop = () => { requestAnimationFrame(loop); this.frame(); };
    loop();
  }

  // ---------------- sun / sky ----------------
  updateSun(force) {
    const h = this.hours % 24;
    const az = (h - 6.4) / 13 * Math.PI;
    const e = Math.sin((h - 6.4) / 13 * Math.PI) * 1.05;
    const se = Math.sin(e);
    const dir = new THREE.Vector3(Math.cos(az) * Math.cos(e), Math.sin(e), 0.45 * Math.cos(e) + 0.25).normalize();
    this.sunDir = dir;
    this.sky.material.uniforms.sunPosition.value.copy(dir);
    const day = clamp(se * 4 + 0.15, 0, 1);
    const night = clamp((0.06 - se) / 0.2, 0, 1);
    this.night = night;
    const low = clamp(1 - se * 2.4, 0, 1);
    const sunCol = new THREE.Color(0xfff3e0).lerp(new THREE.Color(0xffa060), low * 0.85);
    if (se > -0.02) {
      this.sun.color.copy(sunCol); this.sun.intensity = 4.6 * day;
      this.lightDir = dir;
    } else {
      this.sun.color.set(0x9db4ff); this.sun.intensity = 0.9 * night;
      this.lightDir = new THREE.Vector3(-dir.x, Math.abs(dir.y) + 0.3, -dir.z).normalize();
    }
    this.hemi.intensity = 0.2 + 0.3 * day + 0.45 * night;
    this.hemi.color.set(0xcfe3ff).lerp(new THREE.Color(0x5a6a9a), night);
    this.hemi.groundColor.set(0x8a7a64).lerp(new THREE.Color(0x1a1a22), night);
    const fog = new THREE.Color(0xc4d6e4).lerp(new THREE.Color(0xf0b88c), low * 0.7).lerp(new THREE.Color(0x0c1424), night);
    this.scene.fog.color.copy(fog);
    this.scene.environmentIntensity = 0.3 + 0.35 * day;
    this.renderer.toneMappingExposure = 0.5 + night * 0.5;
    this.starMat.opacity = night * 0.9;
    // env map regeneration
    if (force || Math.abs(e - this.lastEnvElev) > 0.03) {
      this.lastEnvElev = e;
      this.envSky.material.uniforms.sunPosition.value.copy(dir);
      const rt = this.pmrem.fromScene(this.envScene, 0, 1, 2000);
      if (this.envRT) this.envRT.dispose();
      this.envRT = rt;
      this.scene.environment = rt.texture;
    }
  }

  // ---------------- main loop ----------------
  frame() {
    const now = performance.now();
    let dt = (now - this.lastT) / 1000; this.lastT = now;
    if (this.state === 'pause') return;
    dt = Math.min(dt, 0.05);
    this.adaptQuality(dt);
    this.time += dt;
    this.hours += dt * 24 / (20 * 60);
    this.updateSun(false);

    const input = this.controls.read();
    if (input.pause) { this.togglePause(); return; }
    if (input.radio) { const on = this.audio.toggleRadio(); this.hud.toast(on ? '📻 Radio: Palm FM' : '📻 Radio aus', 2); }

    const pl = this.player;
    if (this.state === 'play') {
      if (pl.mode === 'foot') this.updateFoot(dt, input);
      else if (pl.mode === 'car') this.updateCar(dt, input);
      else if (pl.mode === 'heli') this.updateHeli(dt, input);
    }

    this.traffic.update(dt, { player: pl, cam: this.cam, night: this.night, onEvade: () => { this.hud.toast('Du hast die Polizei abgehängt!', 3); this.audio.chime(true); } });
    // heli when unoccupied
    if (pl.mode !== 'heli') this.heli.update(dt, { mx: 0, my: 0 }, this.world);

    this.physics(dt);
    this.updateMission(dt);
    this.updateFX(dt);
    this.updateCamera(dt, input);
    this.world.update(dt, this.time, this.night);
    this.updateHUD(dt);
    this.updateAudio(dt);
    this.checkFail(dt);

    this.wheels.begin();
    this.traffic.pushWheels(this.wheels);
    this.wheels.end();

    // shadow camera follows player
    const c = pl.pos;
    if (this.q.shadows) {
      const texel = (2 * this.q.shadowExt) / this.q.shadowSize;
      const fx = Math.round(c.x / texel) * texel, fz = Math.round(c.z / texel) * texel;
      this.sun.target.position.set(fx, 0, fz);
      this.sun.position.set(fx + this.lightDir.x * 300, this.lightDir.y * 300, fz + this.lightDir.z * 300);
    } else {
      this.sun.target.position.set(c.x, 0, c.z);
      this.sun.position.set(c.x + this.lightDir.x * 300, this.lightDir.y * 300, c.z + this.lightDir.z * 300);
    }
    this.sky.position.copy(this.cam.position);
    this.stars.position.copy(this.cam.position);
    this.renderer.render(this.scene, this.cam);
  }

  adaptQuality(dt) {
    this.fpsAcc += dt; this.fpsN++;
    if (this.fpsAcc > 2) {
      const fps = this.fpsN / this.fpsAcc;
      this.fpsAcc = 0; this.fpsN = 0;
      if (fps < 26) this.fpsLow++; else this.fpsLow = 0;
      if (this.fpsLow >= 2 && this.pr > 0.55) {
        this.pr = Math.max(0.55, this.pr - 0.15);
        this.renderer.setPixelRatio(this.pr);
        this.resize();
        this.fpsLow = 0;
      }
    }
  }

  // ---------------- player on foot ----------------
  updateFoot(dt, input) {
    const pl = this.player;
    const h = pl.human;
    this.camYaw -= input.lookDx * 0.006;
    this.camPitch = clamp(this.camPitch + input.lookDy * 0.004, -0.3, 1.1);
    if (pl.down > 0) {
      pl.down -= dt;
      pl.pos.x += pl.vel.x * dt; pl.pos.z += pl.vel.z * dt;
      pl.vel.x *= Math.exp(-dt * 3); pl.vel.z *= Math.exp(-dt * 3);
      this.world.collideCircle(pl.pos, 0.3, pl.pos.y);
      pl.pos.y = this.world.groundY(pl.pos.x, pl.pos.z);
      h.root.position.copy(pl.pos);
      h.animate(dt, 0, { down: true });
      this.setButtons('foot', null);
      return;
    }
    const fx = Math.sin(this.camYaw), fz = Math.cos(this.camYaw);
    const rx = -fz, rz = fx;
    let mx = input.mx, my = input.my;
    const mag = Math.min(1, Math.hypot(mx, my));
    let tx = (fx * my + rx * mx), tz = (fz * my + rz * mx);
    const tl = Math.hypot(tx, tz);
    let speed = 0;
    if (mag > 0.1 && tl > 0) {
      tx /= tl; tz /= tl;
      const keyboard = Math.abs(mx) === 1 || Math.abs(my) === 1;
      speed = input.sprint ? 7.2 : (keyboard ? 4.4 : (mag > 0.85 ? 4.4 : 1.8 * mag / 0.85 + 0.4));
      const desired = Math.atan2(tx, tz);
      pl.heading += wrap(desired - pl.heading) * Math.min(1, dt * 12);
    }
    const accel = pl.onGround ? 14 : 3;
    pl.vel.x += (tx * speed - pl.vel.x) * Math.min(1, accel * dt) * (mag > 0.1 ? 1 : 1);
    pl.vel.z += (tz * speed - pl.vel.z) * Math.min(1, accel * dt);
    if (mag <= 0.1 && pl.onGround) { pl.vel.x *= Math.exp(-dt * 12); pl.vel.z *= Math.exp(-dt * 12); }
    if (input.jump && pl.onGround) { pl.vel.y = 5.2; pl.onGround = false; }
    pl.vel.y -= 16 * dt;
    pl.pos.addScaledVector(pl.vel, dt);
    const gy = this.world.groundY(pl.pos.x, pl.pos.z);
    if (pl.pos.y <= gy) { pl.pos.y = gy; pl.vel.y = 0; pl.onGround = true; }
    else if (pl.pos.y - gy > 0.25) pl.onGround = false;
    else if (pl.vel.y <= 0) { pl.pos.y = gy; pl.vel.y = 0; pl.onGround = true; }
    this.world.collideCircle(pl.pos, 0.32, pl.pos.y + 0.2);
    // vehicles
    const hit = charVsVehicles(pl.pos, pl.vel, 0.32, this.traffic.vehicles, this._ch || (this._ch = {}));
    if (hit.v && hit.rel > 5.5) this.hurtPlayer(hit.rel * 3.2, hit.v.vx * 0.8, hit.v.vz * 0.8);
    h.root.position.copy(pl.pos);
    h.root.rotation.y = pl.heading;
    const hs = Math.hypot(pl.vel.x, pl.vel.z);
    h.animate(dt, hs, { air: !pl.onGround });

    // nearby enterables
    const near = this.findEnterable();
    this.setButtons('foot', near);
    if (input.action && near) this.enter(near);
  }

  hurtPlayer(dmg, vx, vz) {
    const pl = this.player;
    if (this.time - pl.lastHit < 1) return;
    pl.lastHit = this.time;
    pl.health -= dmg;
    pl.down = 2.2; pl.vel.set(vx, 3, vz);
    this.audio.crash(Math.min(1, dmg / 40));
    this.shake = 0.4;
  }

  findEnterable() {
    const pl = this.player;
    let best = null, bd = 3.6;
    for (const v of this.traffic.vehicles) {
      if (!v.active) continue;
      const d = Math.hypot(v.pos.x - pl.pos.x, v.pos.z - pl.pos.z);
      if (d < bd + v.def.L * 0.3) { bd = d; best = v; }
    }
    const hd = Math.hypot(this.heli.pos.x - pl.pos.x, this.heli.pos.z - pl.pos.z);
    if (hd < 5 && Math.abs(this.heli.pos.y - pl.pos.y) < 2) best = this.heli;
    return best;
  }

  enter(v) {
    const pl = this.player;
    if (v === this.heli) {
      pl.mode = 'heli'; this.heli.occupied = true;
      this.heli.body.add(pl.human.root);
      pl.human.root.position.copy(this.heli.seatOffset).setY(this.heli.seatOffset.y - 0.98 * pl.human.look.height + 0.45);
      pl.human.root.rotation.set(0, 0, 0);
      pl.human.animate(0, 0, { sit: true });
      this.hud.toast('Helikopter: Joystick = fliegen · ▲▼ = Höhe', 4);
      return;
    }
    if (v.driver === 'ai') {
      // carjack: throw out the driver
      if (v.npc) v.npc.setVisible(false);
      this.ejectNPC(v);
      if (v.def.police) { this.addWanted(2); }
      else if (Math.random() < 0.35 || this.policeNear(60)) this.addWanted(1);
    }
    if (v.ai && v.ai.mode === 'police') v.ai.mode = 'none';
    v.driver = 'player'; v.parked = false; v.handbrake = false;
    pl.mode = 'car'; pl.vehicle = v;
    this.traffic.seat(pl.human, v);
    pl.human.root.visible = true;
    this.camYaw = v.heading;
    this.hud.toast(TYPES[v.type].name + (v.wrecked ? ' (kaputt)' : ''), 2);
  }

  ejectNPC(v) {
    // reuse the farthest pedestrian as the fleeing driver
    const peds = this.traffic.peds;
    let far = null, fd = -1;
    for (const p of peds) { const d = p.b ? Math.hypot(p.pos.x - v.pos.x, p.pos.z - v.pos.z) : 1e9; if (d > fd) { fd = d; far = p; } }
    if (!far) return;
    // put on nearest block sidewalk
    let bb = null, bd = 1e9;
    for (const b of this.world.blocks) { const d = Math.hypot(b.cx - v.pos.x, b.cz - v.pos.z); if (d < bd) { bd = d; bb = b; } }
    far.b = bb; far.s = Math.random() * 200;
    this.traffic.pedPos(far);
    far.h.setVisible(true); far.h.root.rotation.set(0, 0, 0);
    this.traffic.flee(far, v.pos);
  }

  exitVehicle() {
    const pl = this.player;
    if (pl.mode === 'heli') {
      if (!this.heli.landed) { this.hud.toast('Erst landen!', 1.5); return; }
      this.heli.occupied = false;
      this.scene.add(pl.human.root);
      const sh = Math.sin(this.heli.yaw), ch = Math.cos(this.heli.yaw);
      pl.pos.set(this.heli.pos.x + ch * 2.2, this.heli.pos.y, this.heli.pos.z - sh * 2.2);
    } else {
      const v = pl.vehicle;
      const sh = Math.sin(v.heading), ch = Math.cos(v.heading);
      let side = 1;
      const tryPos = (s) => new THREE.Vector3(v.pos.x + ch * (v.def.W / 2 + 0.7) * s, 0, v.pos.z - sh * (v.def.W / 2 + 0.7) * s);
      let p = tryPos(1);
      const before = p.clone();
      this.world.collideCircle(p, 0.35, 0.5);
      if (p.distanceTo(before) > 0.2) { p = tryPos(-1); side = -1; }
      pl.pos.set(p.x, this.world.groundY(p.x, p.z), p.z);
      v.driver = null; v.lastUsed = this.traffic.time; v.throttle = 0; v.steerIn = 0;
      if (v.speed > 9) { pl.down = 1.5; pl.vel.set(v.vx * 0.6, 2, v.vz * 0.6); pl.health -= 10; }
      else pl.vel.set(0, 0, 0);
      this.scene.add(pl.human.root);
      pl.vehicle = null;
      this.camYaw = v.heading;
      void side;
    }
    pl.human.root.rotation.set(0, 0, 0);
    pl.heading = this.camYaw;
    pl.mode = 'foot';
    this.headlight.intensity = 0;
  }

  // ---------------- player driving ----------------
  updateCar(dt, input) {
    const pl = this.player, v = pl.vehicle;
    let thr = 0;
    if (input.gas) thr = 1; else if (input.brake) thr = -1; else if (Math.abs(input.my) > 0.35 && !isMobileButtonsOnly) thr = input.my;
    v.throttle = thr;
    v.steerIn = -input.mx;
    v.handbrake = !!input.handbrake;
    v.update(dt, this.world);
    pl.pos.copy(v.pos);
    pl.vel.set(v.vx, 0, v.vz);
    pl.human.animate(dt, 0, { sit: true, steer: v.steer * 2 });
    if (input.look) { /* noop */ }
    if (input.lookDx || input.lookDy) { this.camLookOverride = 1.4; this.camYaw -= input.lookDx * 0.006; this.camPitch = clamp(this.camPitch + input.lookDy * 0.004, -0.1, 0.9); }
    if (input.horn && !this._horn) { this.audio.horn(); this.traffic.peds.forEach((p) => { if (Math.hypot(p.pos.x - v.pos.x, p.pos.z - v.pos.z) < 15 && Math.random() < 0.5) this.traffic.flee(p, v.pos); }); }
    this._horn = input.horn;
    if (input.action) { this.exitVehicle(); return; }
    // headlights
    const sh = Math.sin(v.heading), ch = Math.cos(v.heading);
    this.headlight.intensity = this.night > 0.3 ? 60 * this.night : 0;
    this.headlight.position.set(v.pos.x + sh * (v.def.L / 2), 0.8, v.pos.z + ch * (v.def.L / 2));
    this.headlight.target.position.set(v.pos.x + sh * 20, 0, v.pos.z + ch * 20);
    this.setButtons('car', null);
  }

  updateHeli(dt, input) {
    const pl = this.player, hl = this.heli;
    hl.update(dt, { mx: input.mx, my: input.my, up: input.up || input.gas, down: input.downB || input.brake }, this.world);
    if (hl.impact > 9) { this.audio.crash(Math.min(1, hl.impact / 20)); this.shake = 0.5; pl.health -= hl.impact; }
    hl.impact = 0;
    pl.pos.copy(hl.pos); pl.vel.copy(hl.vel);
    if (input.lookDx || input.lookDy) { this.camLookOverride = 1.4; this.camYaw -= input.lookDx * 0.006; this.camPitch = clamp(this.camPitch + input.lookDy * 0.004, -0.2, 1.2); }
    if (input.action) { this.exitVehicle(); return; }
    this.setButtons('heli', null);
  }

  setButtons(mode, near) {
    const key = mode + (near ? (near === this.heli ? 'H' : 'V') : '');
    if (key === this._btnKey) return;
    this._btnKey = key;
    document.body.dataset.mode = mode;
    const act = document.getElementById('btnAction');
    act.style.display = (mode !== 'foot' || near) ? 'flex' : 'none';
    act.textContent = mode === 'foot' ? (near === this.heli ? 'FLIEGEN' : 'EINSTEIGEN') : 'AUSSTEIGEN';
  }

  // ---------------- physics glue ----------------
  physics(dt) {
    const list = this.traffic.vehicles;
    const onImpact = (a, b, imp) => {
      const pv = this.player.vehicle;
      if (a === pv || b === pv) {
        this.audio.crash(Math.min(1, imp / 18));
        this.shake = Math.min(0.6, imp * 0.03);
        if (pv) pv.damage(imp * 1.1);
        const other = a === pv ? b : a;
        if (other && other.ai && other.ai.mode === 'police' && imp > 4) this.addWanted(1, true);
        if (other) other.damage(imp * 0.8);
      } else {
        if (a.speed + (b ? b.speed : 0) > 0) { a.damage(imp * 0.5); if (b) b.damage(imp * 0.5); }
      }
    };
    for (const v of list) if (v.active) vehicleVsWorld(v, this.world, onImpact);
    vehicleVsVehicle(list, onImpact);
    // vehicles vs heli on ground
    // pedestrians vs vehicles
    for (const p of this.traffic.peds) {
      if (!p.b || p.state === 'down') continue;
      for (const v of list) {
        if (!v.active) continue;
        const dx = p.pos.x - v.pos.x, dz = p.pos.z - v.pos.z;
        if (dx * dx + dz * dz > 12) continue;
        const sh = Math.sin(v.heading), ch = Math.cos(v.heading);
        const lf = dx * sh + dz * ch, lr = dx * -ch + dz * sh;
        if (Math.abs(lf) < v.def.L / 2 + 0.25 && Math.abs(lr) < v.def.W / 2 + 0.25) {
          if (v.speed > 3) {
            this.traffic.knock(p, v.vx, v.vz, v.speed);
            if (v.driver === 'player') { this.addWanted(this.policeNear(70) ? 2 : 1); this.audio.crash(0.3); v.damage(2); }
          } else { p.state = 'flee'; p.timer = 3; }
        }
      }
    }
    // smoke for damaged cars
    for (const v of list) {
      if (!v.active || v.health > 35) continue;
      if (Math.random() < dt * (v.wrecked ? 10 : 4)) {
        const sh = Math.sin(v.heading), ch = Math.cos(v.heading);
        this.puff(v.pos.x + sh * v.def.L * 0.38, v.pos.y + 1.0, v.pos.z + ch * v.def.L * 0.38, v.wrecked ? 0x333333 : 0xbbbbbb, 1.6, 1.6);
      }
    }
  }

  policeNear(r) {
    for (const v of this.traffic.police) if (v.active && v.ai.mode === 'police' && Math.hypot(v.pos.x - this.player.pos.x, v.pos.z - this.player.pos.z) < r) return true;
    return false;
  }
  addWanted(n, max) {
    const t = this.traffic;
    const before = t.wanted;
    t.wanted = clamp(max ? Math.max(t.wanted, Math.min(5, t.wanted + n)) : Math.min(5, t.wanted + n), 0, 5);
    t.seenT = 0;
    if (t.wanted > before) this.hud.toast(t.wanted === 1 ? 'Die Polizei ist hinter dir her!' : 'Fahndungslevel: ' + '★'.repeat(t.wanted), 2.5);
  }

  // ---------------- missions ----------------
  updateMission(dt) {
    const pl = this.player;
    if (!this.mission) {
      this.missionDelay -= dt;
      if (this.missionDelay <= 0) this.newMission();
      this.marker.visible = false;
      return;
    }
    const m = this.mission;
    m.t += dt;
    if (m.type === 'deliver') {
      this.marker.visible = true;
      this.marker.position.set(m.x, this.world.groundY(m.x, m.z), m.z);
      this.markerArrow.position.y = 4 + Math.sin(this.time * 3) * 0.4;
      this.markerArrow.rotation.y += dt * 2;
      const d = Math.hypot(pl.pos.x - m.x, pl.pos.z - m.z);
      const left = Math.max(0, m.limit - m.t);
      this.hud.setMission(`<b>${m.title}</b><br>${m.text} · ${Math.round(d)} m${left > 0 ? ` · Bonus ${Math.ceil(left)}s` : ''}`);
      if (d < (pl.mode === 'car' ? 6 : 3.2) && (!m.needCar || pl.mode === 'car')) {
        let reward = m.reward + (left > 0 ? Math.round(m.reward * 0.5) : 0);
        if (pl.mode === 'car' && pl.vehicle) reward = Math.round(reward * (0.5 + pl.vehicle.health / 200));
        this.complete(reward);
      } else if (d < 6 && m.needCar && pl.mode !== 'car') this.hud.toast('Du brauchst ein Fahrzeug!', 1);
    } else if (m.type === 'cash') {
      this.marker.visible = false;
      let left = 0;
      for (const p of this.pickups) {
        if (p.taken) continue;
        left++;
        p.g.rotation.y += dt * 2.5; p.g.position.y = this.world.groundY(p.x, p.z) + 0.9 + Math.sin(this.time * 3 + p.x) * 0.15;
        if (Math.hypot(pl.pos.x - p.x, pl.pos.z - p.z) < (pl.mode === 'foot' ? 1.6 : 3.5) && Math.abs(pl.pos.y - p.g.position.y) < 4) {
          p.taken = true; this.scene.remove(p.g); pl.money += 150; this.audio.chime(true); this.hud.toast('+$150', 1.2); left--;
        }
      }
      this.hud.setMission(`<b>${m.title}</b><br>Sammle die Geldtaschen: ${m.total - left}/${m.total}`);
      if (left === 0) { this.pickups = []; this.complete(m.reward); }
    }
  }
  newMission() {
    const pl = this.player;
    this.missionN++;
    if (this.missionN % 3 === 0) {
      // cash hunt
      const total = 6;
      this.pickups = [];
      for (let i = 0; i < total; i++) {
        let p;
        for (let k = 0; k < 30; k++) { p = this.world.randomRoadPoint(); if (Math.hypot(p.x - pl.pos.x, p.z - pl.pos.z) < 260 && Math.hypot(p.x - pl.pos.x, p.z - pl.pos.z) > 40) break; }
        const g = new THREE.Group();
        const box = new THREE.Mesh(this.cashGeo, this.cashMat); g.add(box);
        const glow = new THREE.Sprite(this.cashGlow); glow.scale.setScalar(2.2); g.add(glow);
        g.position.set(p.x, 1, p.z);
        this.scene.add(g);
        this.pickups.push({ g, x: p.x, z: p.z, taken: false });
      }
      this.mission = { type: 'cash', title: 'Geldregen', total, reward: 600, t: 0 };
      this.hud.bigText('NEUER AUFTRAG', 'Geldregen – sammle alle Taschen ein', 3);
    } else {
      const places = [
        ['Hotelmeile', 'Bring den Wagen zur Hotelmeile', () => ({ x: EXT - 5.25, z: (Math.random() - 0.5) * 500 })],
        ['Hafen', 'Liefere die Ware im Hafen ab', () => ({ x: -EXT + 5.25, z: -100 + Math.random() * 200 })],
        ['Downtown', 'Treffpunkt in Downtown', () => ({ x: (Math.random() < 0.5 ? -1 : 1) * P + 5.25, z: -2 * P + Math.random() * P })],
        ['Kanalviertel', 'Abholung im Kanalviertel', () => ({ x: -3 * P + Math.random() * 3 * P, z: 3 * P + 5.25 })],
        ['Pier', 'Fahr zum Pier am Strand', () => ({ x: 412, z: 0 })],
        ['Palmenpark', 'Treffen am Palmenpark', () => ({ x: 2 * P + 36, z: P * 1 + 5.25 })],
        ['Coral Heights', 'Ein Kunde wartet in Coral Heights', () => ({ x: 3 * P + 5.25, z: -4 * P + 30 })],
      ];
      let pick, pos;
      for (let k = 0; k < 10; k++) { pick = places[Math.floor(Math.random() * places.length)]; pos = pick[2](); if (Math.hypot(pos.x - pl.pos.x, pos.z - pl.pos.z) > 150) break; }
      const d = Math.hypot(pos.x - pl.pos.x, pos.z - pl.pos.z);
      this.mission = { type: 'deliver', title: pick[0], text: pick[1], x: pos.x, z: pos.z, reward: Math.round(150 + d * 1.1), limit: d / 13 + 25, t: 0, needCar: true };
      this.hud.bigText('NEUER AUFTRAG', pick[1], 3);
    }
    this.audio.chime(true);
  }
  complete(reward) {
    this.player.money += reward;
    this.hud.bigText('AUFTRAG ERFÜLLT', '+$' + reward.toLocaleString('de-DE'), 3, 'good');
    this.audio.chime(true);
    this.mission = null; this.missionDelay = 5;
    this.hud.setMission('');
  }

  // ---------------- fail states ----------------
  checkFail(dt) {
    const pl = this.player;
    if (this.state !== 'play') return;
    if (pl.health <= 0) return this.failure('K.O.', 'Du wachst im Krankenhaus auf · -$100', this.world.hospital, 100);
    if (this.traffic.wanted > 0 && pl.mode !== 'heli') {
      const ps = Math.hypot(pl.vel.x, pl.vel.z);
      let close = false;
      for (const v of this.traffic.police) if (v.active && v.ai.mode === 'police' && v.speed < 3.5 && Math.hypot(v.pos.x - pl.pos.x, v.pos.z - pl.pos.z) < 8) close = true;
      if (close && ps < 2.2) this.bustT += dt; else this.bustT = Math.max(0, this.bustT - dt);
      if (this.bustT > 2.5) return this.failure('VERHAFTET', 'Kaution bezahlt · -10%', this.world.policeStation, Math.round(pl.money * 0.1));
      if (this.bustT > 0.3) this.hud.toast('Die Polizei nimmt dich fest…', 0.5);
    }
    if (pl.health < 100 && this.time - pl.lastHit > 8) pl.health = Math.min(100, pl.health + dt * 2);
  }
  failure(title, sub, place, cost) {
    this.state = 'fail';
    this.hud.bigText(title, sub, 3.5, 'bad');
    this.audio.chime(false);
    this.fade.style.opacity = 1;
    setTimeout(() => {
      const pl = this.player;
      if (pl.mode !== 'foot') this.exitForce();
      pl.money = Math.max(0, pl.money - cost);
      pl.health = 100; pl.down = 0;
      pl.pos.set(place.x, 0.15, place.z); pl.vel.set(0, 0, 0);
      this.traffic.wanted = 0; this.bustT = 0;
      for (const v of this.traffic.police) { v.setVisible(false); v.npc && v.npc.setVisible(false); }
      this.state = 'play';
      this.fade.style.opacity = 0;
    }, 2600);
  }
  exitForce() {
    const pl = this.player;
    if (pl.mode === 'heli') { this.heli.occupied = false; }
    else if (pl.vehicle) { pl.vehicle.driver = null; pl.vehicle.lastUsed = this.traffic.time; pl.vehicle = null; }
    this.scene.add(pl.human.root);
    pl.human.root.rotation.set(0, 0, 0);
    pl.mode = 'foot';
  }

  // ---------------- fx ----------------
  updateFX(dt) {
    const pl = this.player;
    const v = pl.vehicle;
    if (v && pl.mode === 'car') {
      this.skidTimer -= dt;
      if (v.slip > 0.3 && v.speed > 5 && this.skidTimer <= 0 && v.pos.y < 0.3) {
        this.skidTimer = 0.04;
        const sh = Math.sin(v.heading), ch = Math.cos(v.heading);
        const len = v.speed * 0.05 + 0.2;
        for (const s of [-1, 1]) {
          const x = v.pos.x + sh * v.def.rw + -ch * s * (v.def.W / 2 - 0.2), z = v.pos.z + ch * v.def.rw + sh * s * (v.def.W / 2 - 0.2);
          this.skid(x, z, Math.atan2(v.vx, v.vz), len);
          if (Math.random() < 0.35) this.puff(x, 0.3, z, 0xeeeeee, 1.0, 0.4);
        }
      }
    }
    for (const p of this.smoke) {
      if (p.life <= 0) continue;
      p.life -= dt * 0.7;
      p.s.position.addScaledVector(p.v, dt);
      const s = p.size * (1.6 - p.life);
      p.s.scale.set(s, s, s);
      p.s.material.opacity = Math.max(0, p.life) * 0.5;
      if (p.life <= 0) p.s.visible = false;
    }
  }

  // ---------------- camera ----------------
  updateCamera(dt, input) {
    const pl = this.player;
    const cam = this.cam;
    let target, dist, height, fov = 62;
    if (this.camLookOverride > 0) this.camLookOverride -= dt;
    if (pl.mode === 'foot') {
      target = _v1.set(pl.pos.x, pl.pos.y + 1.55, pl.pos.z);
      dist = this.camDist; height = 0;
      const fx = Math.sin(this.camYaw), fz = Math.cos(this.camYaw);
      // over-the-shoulder offset
      target.x += -fz * -0.35; target.z += fx * -0.35;
      void input;
    } else if (pl.mode === 'car') {
      const v = pl.vehicle;
      const sp = v.speed;
      if (this.camLookOverride <= 0) {
        const vh = sp > 3 && v.fwdSpeed < -2 ? v.heading + Math.PI : v.heading;
        this.camYaw += wrap(vh - this.camYaw) * Math.min(1, dt * 3.2);
        this.camPitch += (0.18 - this.camPitch) * Math.min(1, dt * 2);
      }
      target = _v1.set(v.pos.x, v.pos.y + 1.25, v.pos.z);
      dist = 5.2 + v.def.L * 0.55 + sp * 0.03; height = 0.4;
      fov = 62 + Math.min(16, sp * 0.3);
    } else {
      const h = this.heli;
      if (this.camLookOverride <= 0) {
        this.camYaw += wrap(h.yaw - this.camYaw) * Math.min(1, dt * 2);
        this.camPitch += (0.3 - this.camPitch) * Math.min(1, dt * 2);
      }
      target = _v1.set(h.pos.x, h.pos.y + 2, h.pos.z);
      dist = 15; height = 1;
      fov = 64;
    }
    const cp = Math.cos(this.camPitch), sp2 = Math.sin(this.camPitch);
    const fx = Math.sin(this.camYaw), fz = Math.cos(this.camYaw);
    let want = _v2.set(target.x - fx * dist * cp, target.y + dist * sp2 + height, target.z - fz * dist * cp);
    // keep camera out of buildings
    want = this.clipCamera(target, want);
    const ground = this.world.groundY(want.x, want.z) + 0.35;
    if (want.y < ground) want.y = ground;
    if (want.y < -0.6) want.y = -0.6;
    if (pl.mode === 'foot') this.camPos.lerp(want, Math.min(1, dt * 14));
    else this.camPos.lerp(want, Math.min(1, dt * 9));
    cam.position.copy(this.camPos);
    if (this.shake > 0) { this.shake -= dt; cam.position.x += (Math.random() - 0.5) * this.shake * 0.5; cam.position.y += (Math.random() - 0.5) * this.shake * 0.5; }
    cam.lookAt(target);
    if (Math.abs(cam.fov - fov) > 0.1) { cam.fov += (fov - cam.fov) * Math.min(1, dt * 3); cam.updateProjectionMatrix(); }
  }
  clipCamera(t, w) {
    const steps = 10;
    let last = t.clone();
    for (let i = 1; i <= steps; i++) {
      const p = _v3.lerpVectors(t, w, i / steps);
      const boxes = this.world.query(p.x, p.z, 0.4);
      let inside = false;
      for (const b of boxes) {
        if (b.kind !== 'building') continue;
        if (p.x > b.x0 - 0.3 && p.x < b.x1 + 0.3 && p.z > b.z0 - 0.3 && p.z < b.z1 + 0.3 && p.y < b.h + 0.5) { inside = true; break; }
      }
      if (inside) return last;
      last.copy(p);
    }
    return w;
  }

  // ---------------- HUD / audio ----------------
  updateHUD(dt) {
    const pl = this.player, hud = this.hud, t = this.traffic;
    hud.update(dt);
    hud.setMoney(pl.money);
    hud.setStars(t.wanted, t.wanted > 0 && t.seen);
    hud.setClock(this.hours);
    hud.setHealth(pl.health);
    hud.setSpeed(pl.mode === 'car' ? pl.vehicle.speed * 3.6 : pl.mode === 'heli' ? Math.hypot(this.heli.vel.x, this.heli.vel.z) * 3.6 : 0, pl.mode !== 'foot');
    this._zoneT = (this._zoneT || 0) - dt;
    if (this._zoneT <= 0) { this._zoneT = 0.5; hud.setZone(this.world.districtAt(pl.pos.x, pl.pos.z)); }
    // minimap
    this._mmT = (this._mmT || 0) - dt;
    if (this._mmT <= 0) {
      this._mmT = 1 / 24;
      const blips = [];
      const fl = Math.sin(this.time * 10) > 0;
      for (const v of t.police) if (v.active && v.ai.mode === 'police') blips.push({ x: v.pos.x, z: v.pos.z, color: fl ? '#ff3b3b' : '#3b6bff', r: 4, edge: false });
      if (pl.mode !== 'heli') blips.push({ x: this.heli.pos.x, z: this.heli.pos.z, color: '#9ad1ff', r: 5, label: 'H', edge: false });
      let route = null;
      if (this.mission && this.mission.type === 'deliver') {
        blips.push({ x: this.mission.x, z: this.mission.z, color: '#ffd23c', r: 6, edge: true });
        route = hud.route(pl.pos.x, pl.pos.z, this.mission.x, this.mission.z);
      }
      for (const p of this.pickups) if (!p.taken) blips.push({ x: p.x, z: p.z, color: '#3ce07a', r: 4.5, label: '$', edge: true });
      const yaw = pl.mode === 'foot' ? this.camYaw : this.camYaw;
      hud.zoomF = this.bigMap ? 0.35 : 1;
      hud.drawMap(pl.pos.x, pl.pos.z, yaw, blips, route, this.time);
    }
  }
  updateAudio() {
    const a = this.audio, pl = this.player;
    if (!a.ok) return;
    if (pl.mode === 'car') {
      const v = pl.vehicle;
      a.engine(!v.wrecked, v.rpm, Math.abs(v.throttle), v.type);
      a.skidding(v.slip > 0.3 && v.speed > 5 ? v.slip : 0);
    } else { a.engine(false, 0, 0); a.skidding(0); }
    a.heliSound(this.heli.rotorSpeed * (pl.mode === 'heli' ? 1 : Math.max(0, 1 - this.heli.pos.distanceTo(pl.pos) / 80)), this.heli.rotorSpeed);
    let sd = 1e9;
    for (const v of this.traffic.police) if (v.active && v.ai.mode === 'police') sd = Math.min(sd, v.pos.distanceTo(pl.pos));
    a.siren(sd < 200 ? 1 - sd / 200 : 0);
    const beach = clamp(1 - Math.abs(pl.pos.x - SHORE_X) / 120, 0, 1);
    a.ambience(1 - beach * 0.5, beach);
    a.tickRadio(pl.mode !== 'foot');
  }
}

const isMobileButtonsOnly = false;
const _v1 = new THREE.Vector3(), _v2 = new THREE.Vector3(), _v3 = new THREE.Vector3();
void N; void HALF; void randomLook;
