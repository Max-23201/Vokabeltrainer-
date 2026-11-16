// Touch + keyboard + mouse input
export class Controls {
  constructor(el) {
    this.el = el;
    this.move = { x: 0, y: 0 };
    this.look = { dx: 0, dy: 0 };
    this.btn = {};        // held buttons
    this.pressed = {};    // one-shot presses (consumed per frame)
    this.keys = {};
    this.joy = { id: null, ox: 0, oy: 0 };
    this.lookId = null; this.lx = 0; this.ly = 0;
    this.lastLookTime = 0;
    this.joyBase = document.getElementById('joyBase');
    this.joyKnob = document.getElementById('joyKnob');
    this.R = 56;

    el.addEventListener('pointerdown', (e) => this.down(e));
    window.addEventListener('pointermove', (e) => this.moveEv(e));
    window.addEventListener('pointerup', (e) => this.up(e));
    window.addEventListener('pointercancel', (e) => this.up(e));
    window.addEventListener('keydown', (e) => {
      if (!this.keys[e.code]) this.pressed[e.code] = true;
      this.keys[e.code] = true;
      if (['Space', 'ArrowUp', 'ArrowDown'].includes(e.code)) e.preventDefault();
    });
    window.addEventListener('keyup', (e) => { this.keys[e.code] = false; });
    window.addEventListener('blur', () => { this.keys = {}; this.btn = {}; });

    document.querySelectorAll('[data-btn]').forEach((b) => {
      const name = b.dataset.btn;
      const on = (e) => { e.preventDefault(); e.stopPropagation(); if (!this.btn[name]) this.pressed[name] = true; this.btn[name] = true; b.classList.add('on'); try { b.setPointerCapture(e.pointerId); } catch (_) {} };
      const off = (e) => { e.preventDefault(); this.btn[name] = false; b.classList.remove('on'); };
      b.addEventListener('pointerdown', on);
      b.addEventListener('pointerup', off);
      b.addEventListener('pointercancel', off);
      b.addEventListener('lostpointercapture', off);
      b.addEventListener('contextmenu', (e) => e.preventDefault());
    });
  }

  down(e) {
    if (e.target.closest('[data-btn]') || e.target.closest('.ui')) return;
    const w = window.innerWidth;
    if (e.clientX < w * 0.42 && this.joy.id === null && e.pointerType !== 'mouse') {
      this.joy.id = e.pointerId; this.joy.ox = e.clientX; this.joy.oy = e.clientY;
      this.joyBase.style.display = 'block';
      this.joyBase.style.left = e.clientX + 'px'; this.joyBase.style.top = e.clientY + 'px';
      this.joyKnob.style.transform = 'translate(-50%,-50%)';
    } else if (this.lookId === null) {
      this.lookId = e.pointerId; this.lx = e.clientX; this.ly = e.clientY;
    }
  }
  moveEv(e) {
    if (e.pointerId === this.joy.id) {
      let dx = e.clientX - this.joy.ox, dy = e.clientY - this.joy.oy;
      const l = Math.hypot(dx, dy);
      if (l > this.R) { dx *= this.R / l; dy *= this.R / l; }
      this.move.x = dx / this.R; this.move.y = -dy / this.R;
      this.joyKnob.style.transform = `translate(calc(-50% + ${dx}px), calc(-50% + ${dy}px))`;
    } else if (e.pointerId === this.lookId) {
      this.look.dx += e.clientX - this.lx; this.look.dy += e.clientY - this.ly;
      this.lx = e.clientX; this.ly = e.clientY;
      this.lastLookTime = performance.now();
    }
  }
  up(e) {
    if (e.pointerId === this.joy.id) {
      this.joy.id = null; this.move.x = this.move.y = 0;
      this.joyBase.style.display = 'none';
    }
    if (e.pointerId === this.lookId) this.lookId = null;
  }

  // merged state for this frame
  read() {
    const k = this.keys;
    let mx = this.move.x, my = this.move.y;
    if (k.KeyA || k.ArrowLeft) mx = -1;
    if (k.KeyD || k.ArrowRight) mx = 1;
    if (k.KeyW || k.ArrowUp) my = 1;
    if (k.KeyS || k.ArrowDown) my = -1;
    const p = this.pressed;
    const st = {
      mx, my,
      lookDx: this.look.dx, lookDy: this.look.dy,
      looking: this.lookId !== null || performance.now() - this.lastLookTime < 1200,
      gas: this.btn.gas || k.KeyW || k.ArrowUp,
      brake: this.btn.brake || k.KeyS || k.ArrowDown,
      handbrake: this.btn.handbrake || k.Space,
      sprint: this.btn.sprint || k.ShiftLeft || k.ShiftRight,
      jump: p.jump || p.Space,
      action: p.action || p.KeyF || p.KeyE || p.Enter,
      up: this.btn.up || k.Space,
      downB: this.btn.down || k.ControlLeft || k.KeyC,
      horn: this.btn.horn || k.KeyH,
      radio: p.radio || p.KeyR,
      cam: p.cam || p.KeyV,
      map: p.KeyM,
      pause: p.Escape || p.KeyP,
    };
    this.look.dx = this.look.dy = 0;
    this.pressed = {};
    return st;
  }
}
