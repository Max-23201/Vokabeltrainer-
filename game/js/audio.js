// Synthesized audio: engine, skid, siren, crashes, ambience, helicopter, simple radio
export class Audio {
  constructor() {
    this.ok = false;
  }
  init() {
    if (this.ok) return;
    const AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return;
    const c = this.c = new AC();
    this.master = c.createGain(); this.master.gain.value = 0.8; this.master.connect(c.destination);
    // noise buffer
    const nb = c.createBuffer(1, c.sampleRate * 2, c.sampleRate);
    const d = nb.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    this.noiseBuf = nb;
    const noise = () => { const s = c.createBufferSource(); s.buffer = nb; s.loop = true; s.start(); return s; };

    // engine
    this.eng = c.createGain(); this.eng.gain.value = 0;
    const lp = c.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = 900; lp.Q.value = 2;
    this.engLP = lp;
    this.o1 = c.createOscillator(); this.o1.type = 'sawtooth';
    this.o2 = c.createOscillator(); this.o2.type = 'square';
    const g2 = c.createGain(); g2.gain.value = 0.35;
    this.o1.connect(lp); this.o2.connect(g2); g2.connect(lp); lp.connect(this.eng); this.eng.connect(this.master);
    this.o1.start(); this.o2.start();
    // skid
    this.skid = c.createGain(); this.skid.gain.value = 0;
    const bp = c.createBiquadFilter(); bp.type = 'bandpass'; bp.frequency.value = 1800; bp.Q.value = 3;
    noise().connect(bp); bp.connect(this.skid); this.skid.connect(this.master);
    // ambience (city hum + waves)
    this.amb = c.createGain(); this.amb.gain.value = 0.05;
    const alp = c.createBiquadFilter(); alp.type = 'lowpass'; alp.frequency.value = 400;
    noise().connect(alp); alp.connect(this.amb); this.amb.connect(this.master);
    this.waves = c.createGain(); this.waves.gain.value = 0;
    const wlp = c.createBiquadFilter(); wlp.type = 'lowpass'; wlp.frequency.value = 700;
    noise().connect(wlp); wlp.connect(this.waves); this.waves.connect(this.master);
    // siren
    this.sir = c.createGain(); this.sir.gain.value = 0;
    this.so = c.createOscillator(); this.so.type = 'triangle'; this.so.frequency.value = 700;
    this.so.connect(this.sir); this.sir.connect(this.master); this.so.start();
    // heli
    this.heli = c.createGain(); this.heli.gain.value = 0;
    const hlp = c.createBiquadFilter(); hlp.type = 'lowpass'; hlp.frequency.value = 300;
    this.heliMod = c.createGain(); this.heliMod.gain.value = 0.5;
    const lfo = c.createOscillator(); lfo.frequency.value = 18; this.heliLfo = lfo;
    const lfoG = c.createGain(); lfoG.gain.value = 0.5; lfo.connect(lfoG); lfoG.connect(this.heliMod.gain); lfo.start();
    noise().connect(hlp); hlp.connect(this.heliMod); this.heliMod.connect(this.heli); this.heli.connect(this.master);
    // radio bus
    this.radioG = c.createGain(); this.radioG.gain.value = 0; this.radioG.connect(this.master);
    this.radioOn = false; this.nextBeat = 0; this.beat = 0;
    this.ok = true;
  }
  resume() { if (this.c && this.c.state !== 'running') this.c.resume(); }

  engine(on, rpm, throttle, type) {
    if (!this.ok) return;
    const t = this.c.currentTime;
    // simulated gears
    const gears = 5;
    const g = Math.min(gears - 1, Math.floor(rpm * gears * 1.05));
    const inGear = rpm * gears * 1.05 - g;
    const base = type === 'pickup' || type === 'suv' ? 38 : type === 'sports' ? 55 : 45;
    const f = base + (0.25 + inGear * 0.75) * (type === 'sports' ? 150 : 110) * (1 + g * 0.05);
    this.o1.frequency.setTargetAtTime(f, t, 0.05);
    this.o2.frequency.setTargetAtTime(f * 0.5, t, 0.05);
    this.engLP.frequency.setTargetAtTime(500 + throttle * 1400 + rpm * 800, t, 0.08);
    this.eng.gain.setTargetAtTime(on ? 0.05 + Math.abs(throttle) * 0.08 : 0, t, 0.1);
  }
  skidding(v) { if (this.ok) this.skid.gain.setTargetAtTime(v * 0.18, this.c.currentTime, 0.05); }
  siren(v) {
    if (!this.ok) return;
    const t = this.c.currentTime;
    this.so.frequency.setTargetAtTime(650 + Math.sin(t * 2.2) * 380, t, 0.03);
    this.sir.gain.setTargetAtTime(v * 0.07, t, 0.2);
  }
  ambience(city, wave) {
    if (!this.ok) return;
    const t = this.c.currentTime;
    this.amb.gain.setTargetAtTime(0.03 * city, t, 0.5);
    this.waves.gain.setTargetAtTime(wave * (0.05 + Math.sin(t * 0.7) * 0.035), t, 0.3);
  }
  heliSound(v, rotor) {
    if (!this.ok) return;
    const t = this.c.currentTime;
    this.heli.gain.setTargetAtTime(v * 0.35, t, 0.2);
    this.heliLfo.frequency.setTargetAtTime(6 + rotor * 14, t, 0.2);
  }
  crash(v) {
    if (!this.ok || v < 0.05) return;
    const c = this.c, t = c.currentTime;
    const s = c.createBufferSource(); s.buffer = this.noiseBuf;
    const f = c.createBiquadFilter(); f.type = 'lowpass'; f.frequency.value = 600 + v * 1500;
    const g = c.createGain(); g.gain.setValueAtTime(Math.min(0.7, v * 0.6), t); g.gain.exponentialRampToValueAtTime(0.001, t + 0.35 + v * 0.3);
    s.connect(f); f.connect(g); g.connect(this.master); s.start(t, Math.random()); s.stop(t + 1);
  }
  horn() {
    if (!this.ok) return;
    const c = this.c, t = c.currentTime;
    for (const fr of [392, 494]) {
      const o = c.createOscillator(); o.type = 'square'; o.frequency.value = fr;
      const g = c.createGain(); g.gain.setValueAtTime(0.05, t); g.gain.setTargetAtTime(0, t + 0.25, 0.04);
      o.connect(g); g.connect(this.master); o.start(t); o.stop(t + 0.5);
    }
  }
  chime(good = true) {
    if (!this.ok) return;
    const c = this.c, t = c.currentTime;
    const notes = good ? [523, 659, 784, 1046] : [392, 330, 262];
    notes.forEach((n, i) => {
      const o = c.createOscillator(); o.type = 'triangle'; o.frequency.value = n;
      const g = c.createGain(); g.gain.setValueAtTime(0, t + i * 0.1); g.gain.linearRampToValueAtTime(0.12, t + i * 0.1 + 0.02); g.gain.exponentialRampToValueAtTime(0.001, t + i * 0.1 + 0.5);
      o.connect(g); g.connect(this.master); o.start(t + i * 0.1); o.stop(t + i * 0.1 + 0.6);
    });
  }
  toggleRadio() {
    if (!this.ok) return false;
    this.radioOn = !this.radioOn;
    this.radioG.gain.setTargetAtTime(this.radioOn ? 0.35 : 0, this.c.currentTime, 0.2);
    if (this.radioOn) this.nextBeat = this.c.currentTime + 0.1;
    return this.radioOn;
  }
  // tiny generative synthwave loop, scheduled ahead
  tickRadio(inVehicle) {
    if (!this.ok || !this.radioOn) return;
    this.radioG.gain.setTargetAtTime(inVehicle ? 0.35 : 0.12, this.c.currentTime, 0.3);
    const c = this.c, bpm = 104, step = 60 / bpm / 2;
    const chords = [[57, 60, 64], [53, 57, 60], [48, 52, 55], [55, 59, 62]];
    const mtof = (m) => 440 * Math.pow(2, (m - 69) / 12);
    while (this.nextBeat < c.currentTime + 0.25) {
      const t = this.nextBeat, b = this.beat;
      const ch = chords[Math.floor(b / 16) % 4];
      // bass
      if (b % 2 === 0) this.note(mtof(ch[0] - 24), t, step * 0.9, 'sawtooth', 0.12, 500);
      // arp
      this.note(mtof(ch[b % 3] + 12 + (b % 8 > 5 ? 12 : 0)), t, step * 0.7, 'square', 0.035, 2400);
      // pad on bar start
      if (b % 16 === 0) for (const n of ch) this.note(mtof(n), t, step * 16, 'sawtooth', 0.025, 1200);
      // drums
      if (b % 4 === 0) this.kick(t);
      if (b % 8 === 4) this.snare(t);
      if (b % 2 === 1) this.hat(t);
      this.nextBeat += step; this.beat++;
    }
  }
  note(f, t, dur, type, vol, cut) {
    const c = this.c;
    const o = c.createOscillator(); o.type = type; o.frequency.value = f;
    const lp = c.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = cut;
    const g = c.createGain(); g.gain.setValueAtTime(0, t); g.gain.linearRampToValueAtTime(vol, t + 0.01); g.gain.setTargetAtTime(0, t + dur * 0.6, dur * 0.3);
    o.connect(lp); lp.connect(g); g.connect(this.radioG); o.start(t); o.stop(t + dur + 0.5);
  }
  kick(t) {
    const c = this.c;
    const o = c.createOscillator(); o.frequency.setValueAtTime(140, t); o.frequency.exponentialRampToValueAtTime(40, t + 0.15);
    const g = c.createGain(); g.gain.setValueAtTime(0.4, t); g.gain.exponentialRampToValueAtTime(0.001, t + 0.3);
    o.connect(g); g.connect(this.radioG); o.start(t); o.stop(t + 0.35);
  }
  snare(t) {
    const c = this.c;
    const s = c.createBufferSource(); s.buffer = this.noiseBuf;
    const f = c.createBiquadFilter(); f.type = 'highpass'; f.frequency.value = 1500;
    const g = c.createGain(); g.gain.setValueAtTime(0.18, t); g.gain.exponentialRampToValueAtTime(0.001, t + 0.2);
    s.connect(f); f.connect(g); g.connect(this.radioG); s.start(t, Math.random()); s.stop(t + 0.25);
  }
  hat(t) {
    const c = this.c;
    const s = c.createBufferSource(); s.buffer = this.noiseBuf;
    const f = c.createBiquadFilter(); f.type = 'highpass'; f.frequency.value = 7000;
    const g = c.createGain(); g.gain.setValueAtTime(0.05, t); g.gain.exponentialRampToValueAtTime(0.001, t + 0.05);
    s.connect(f); f.connect(g); g.connect(this.radioG); s.start(t, Math.random()); s.stop(t + 0.08);
  }
}
