// Staub & Licht – WebGL2.
// Jedes Foto besteht aus Zehntausenden Kacheln. Solange P = 0 ist, liegen sie nahtlos aneinander und zeigen das Foto.
// Mit P > 0 läuft eine Front durchs Bild: Kacheln glimmen, lösen sich, treiben davon. P lässt sich jederzeit
// zurückdrehen – darum heilt das Foto beim Loslassen und setzt sich beim Rückgängigmachen wieder zusammen.
const RAUSCHEN = `
float h1(vec2 p){ p=fract(p*vec2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
vec3 h3(vec2 p){ return vec3(h1(p),h1(p+17.13),h1(p+41.71)); }
float vn(vec2 p){ vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
  return mix(mix(h1(i),h1(i+vec2(1,0)),f.x),mix(h1(i+vec2(0,1)),h1(i+vec2(1,1)),f.x),f.y); }
float fbm(vec2 p){ return vn(p)*.55+vn(p*2.1+7.7)*.29+vn(p*4.3+3.1)*.16; }
vec2 wirbel(vec2 p,float t){ return vec2(sin(p.y*1.7+t*1.1)+.6*sin(p.y*3.9-t*1.7+p.x),cos(p.x*1.5-t*.9)+.6*cos(p.x*3.3+t*1.4+p.y)); }`;

const KARTE_V = `#version 300 es
precision highp float; precision highp int;
uniform vec2 uView,uSize,uMitte,uOff,uGitter; uniform vec3 uRot; uniform float uSkala,uP,uZeit,uSaat; uniform vec4 uUV;
out vec2 vUV; flat out vec2 vC; flat out float vL; out vec2 vQ; flat out float vH;
${RAUSCHEN}
void main(){
  int cols=int(uGitter.x), rows=int(uGitter.y);
  int n=cols*rows-1-gl_InstanceID;                       // zuerst Gelöstes liegt zuletzt oben
  vec2 ij=vec2(n%cols,n/cols), q=vec2(gl_VertexID&1,gl_VertexID>>1), c=(ij+.5)/uGitter;
  float asp=uSize.y/uSize.x; vec3 r=h3(ij+uSaat*3.7);
  float ord=(1.-c.x)*.60+fbm(c*vec2(3.4,3.4*asp)+uSaat)*.40+(c.y-.5)*.10+(r.x-.5)*.05;
  float weich=.46, l=clamp((uP*(1.05+weich)-ord)/weich,0.,1.);
  vec2 zelle=uSize/uGitter, p=(c-.5)*uSize;
  float gr=mix(1.,mix(.95,.34,r.y),smoothstep(0.,.22,l))*(1.-smoothstep(.55,1.,l)*.75);
  vec2 ecke=(q-.5)*zelle*(l>0.?gr*1.04:1.);
  float e=l*l*(1.6-.6*l);
  vec2 w=wirbel(c*vec2(3.2,3.2*asp)+uSaat+r.xy*.5,uZeit*.9+l*2.2);
  vec2 d=vec2(-uOff.x*.62*min(1.,l*2.2),0.)              // Staub bleibt hinter der Karte zurück
        +vec2(-34.,-150.)*e*(.30+r.x)                    // Aufwind
        +w*(30.+78.*r.z)*l*(1.+l*.5)
        +vec2(0.,70.)*l*l*l*r.y;                          // ein Teil rieselt
  float z=(r.z*r.z-.16)*620.*e;
  vec3 v=vec3(p+d+ecke,z);
  float cz=cos(uRot.z),sz=sin(uRot.z),cy=cos(uRot.y),sy=sin(uRot.y),cx=cos(uRot.x),sx=sin(uRot.x);
  v.xy=mat2(cz,sz,-sz,cz)*v.xy; v.xz=mat2(cy,-sy,sy,cy)*v.xz; v.yz=mat2(cx,sx,-sx,cx)*v.yz;
  v*=uSkala; float per=1050./(1050.-min(v.z,860.));
  vec2 s=uMitte+uOff+v.xy*per;
  gl_Position=vec4(s/uView*vec2(2.,-2.)+vec2(-1.,1.),0.,1.);
  vUV=(ij+q)/uGitter; vC=c; vL=l; vQ=q*2.-1.; vH=r.x;
}`;
const KARTE_F = `#version 300 es
precision highp float;
uniform sampler2D uBild; uniform vec4 uUV; uniform vec2 uSize; uniform float uRadius,uDunkel,uLicht,uGlanz,uAlpha,uPx;
in vec2 vUV; flat in vec2 vC; flat in float vL; in vec2 vQ; flat in float vH; out vec4 aus;
float eck(vec2 p,vec2 b,float r){ vec2 q=abs(p)-b+r; return min(max(q.x,q.y),0.)+length(max(q,0.))-r; }
void main(){
  float los=smoothstep(0.,.16,vL);
  vec2 uv=mix(vUV,vC,los);
  vec3 f=texture(uBild,uUV.xy+clamp(uv,.001,.999)*uUV.zw).rgb;
  float a=1.-smoothstep(-uPx,uPx*.2,eck(((vL>0.?vC:vUV)-.5)*uSize,uSize*.5,uRadius));
  if(vL>0.) a*=1.-smoothstep(.62,1.05,length(vQ)*mix(.72,1.,los));      // Kachel wird zum Korn
  // Licht von rechts: Glanz wandert über den Abzug
  float g=(vUV.x*.86+vUV.y*.34)-uGlanz; float gl=exp(-g*g*22.)*.24+exp(-g*g*260.)*.16;
  f+=vec3(1.,.95,.80)*gl*uLicht*(1.-los);
  f=mix(f,f*vec3(1.08,1.04,.93)+vec3(.16,.13,.06)*vUV.x*vUV.x,uLicht*.7);
  // Glut an der Abbruchkante
  float glut=smoothstep(.0,.04,vL)*(1.-smoothstep(.04,.20,vL));
  f=mix(f,vec3(1.,.30+.36*vH,.08+.22*vH*vH),glut*.78)*(1.+glut*.5);
  f*=uDunkel;
  a*=(1.-smoothstep(.66,1.,vL))*uAlpha;
  aus=vec4(f*a,a*(1.-glut*.45));
}`;

const PUNKT_V = `#version 300 es
precision highp float;
layout(location=0) in vec2 aA; layout(location=1) in vec2 aB; layout(location=2) in vec3 aF; layout(location=3) in vec4 aR;
uniform vec2 uView; uniform float uT,uDpr,uKorn,uSammeln; uniform vec3 uFinger[6]; out vec3 vF; out float vA;
${RAUSCHEN}
void main(){
  float warte=aR.x*.30+(aA.y/uView.y)*.30;
  float k1=clamp((uT-warte)/.9,0.,1.); k1=k1*k1*(3.-2.*k1);
  float k2=clamp((uT-uSammeln-aR.y*.75)/1.15,0.,1.); k2=k2<.5?4.*k2*k2*k2:1.-pow(-2.*k2+2.,3.)/2.;
  vec2 w=wirbel(aA*.0085+aR.zw*1.4,uT*.8);
  vec2 frei=aA+(w*(46.+70.*aR.z)+vec2(0.,-60.-90.*aR.w))*k1;
  vec2 p=mix(frei,aB,k2)+wirbel(aB*.010+aR.xy*2.,uT*.6)*sin(k2*3.14159)*46.;
  p+=vec2(sin(uT*1.9+aR.z*50.),cos(uT*1.6+aR.w*50.))*.55*k2;
  for(int i=0;i<6;i++){ vec2 d=p-uFinger[i].xy; float m=dot(d,d); p+=(d/sqrt(m+40.))*uFinger[i].z*exp(-m/3600.)*(46.+38.*aR.x)*k2; }
  float z=(aR.z-.45)*sin(min(1.,k1)*3.14159*.5)*(1.-k2);
  gl_Position=vec4(p/uView*vec2(2.,-2.)+vec2(-1.,1.),0.,1.);
  gl_PointSize=uKorn*uDpr*mix(1.35,.78+.5*aR.x,k2)*(1.+z*1.6);
  vF=aF; vA=1.;
}`;
const PUNKT_F = `#version 300 es
precision highp float; in vec3 vF; in float vA; out vec4 aus;
void main(){ vec2 q=gl_PointCoord*2.-1.; float a=(1.-smoothstep(.72,1.,length(q)))*vA; aus=vec4(vF*a,a); }`;

// Schwebeteilchen: Rest der gelöschten Fotos, treibt im Licht der Bühne
const MOTTE_V = `#version 300 es
precision highp float; layout(location=0) in vec4 aM; layout(location=1) in vec4 aC; uniform vec2 uView; uniform float uT,uDpr,uLicht; out vec3 vF; out float vA;
void main(){ float s=aM.z,alt=uT-aM.w,t=uT*.16; vec2 p=aM.xy+vec2(sin(t*(1.+s)+s*40.)*70.+sin(t*2.3+s*9.)*22.,cos(t*(.8+s)+s*23.)*90.+sin(t*1.7+s*31.)*26.-alt*2.*s);
  p=mod(p+40.,uView+80.)-40.; gl_Position=vec4(p/uView*vec2(2.,-2.)+vec2(-1.,1.),0.,1.); float n=fract(s*7.31); gl_PointSize=(1.6+3.6*n*n*n+1.2*uLicht)*uDpr;
  vF=aC.rgb*(1.+uLicht*.9); vA=smoothstep(.5,2.2,alt)*(.30+.45*(.5+.5*sin(uT*(.7+s)+s*60.)))*(1.-n*.35); }`;
const MOTTE_F = `#version 300 es
precision highp float; in vec3 vF; in float vA; out vec4 aus;
void main(){ float r=length(gl_PointCoord*2.-1.); float a=(1.-smoothstep(.15,1.,r))*vA; aus=vec4(vF*a,a*.6); }`;

const LICHT_V = `#version 300 es
precision highp float; out vec2 v; void main(){ v=vec2(gl_VertexID&1,gl_VertexID>>1); gl_Position=vec4(v*2.-1.,0.,1.); v.y=1.-v.y; }`;
const LICHT_F = `#version 300 es
precision highp float; in vec2 v; uniform vec2 uView; uniform float uR,uL,uT; out vec4 aus;
${RAUSCHEN}
void main(){
  vec2 p=v*uView; vec3 c=vec3(0.);
  if(uR>.001){ vec2 q=vec2(uView.x*(1.18-.10*uR),uView.y*.40), d=q-p; float dist=length(d)/uView.x, w=atan(d.y,d.x);
    float st=fbm(vec2(w*7.+uT*.05,uT*.12))*.8+fbm(vec2(w*19.-uT*.09,3.))*.5;
    float g=exp(-dist*dist*2.7)*1.05+exp(-dist*1.9)*st*.55; c+=vec3(1.,.90,.62)*g*uR; }
  if(uL>.001){ float d=p.x/uView.x; float g=exp(-d*d*22.)*(.35+.65*fbm(vec2(p.y*.006,uT*.35)))*uL; c+=vec3(1.,.24,.08)*g*.40; }
  c+=(h1(p+uT)-.5)/255.*1.5*step(.001,uR+uL);
  aus=vec4(max(c,0.),0.);                                  // Alpha 0: addiert sich auf die Oberfläche
}`;

class Staub {
  constructor(canvas) {
    const gl = this.gl = canvas.getContext('webgl2', { alpha: true, premultipliedAlpha: true, antialias: false, depth: false, stencil: false, powerPreference: 'high-performance' });
    this.ok = !!gl; if (!gl) return;
    this.c = canvas; this.karteP = this.prog(KARTE_V, KARTE_F); this.punktP = this.prog(PUNKT_V, PUNKT_F); this.motteP = this.prog(MOTTE_V, MOTTE_F); this.lichtP = this.prog(LICHT_V, LICHT_F);
    this.leer = gl.createVertexArray(); this.bilder = new Map(); this.motten = []; this.motteVAO = gl.createVertexArray(); this.motteBuf = gl.createBuffer();
    gl.bindVertexArray(this.motteVAO); gl.bindBuffer(gl.ARRAY_BUFFER, this.motteBuf);
    gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 4, gl.FLOAT, false, 32, 0); gl.enableVertexAttribArray(1); gl.vertexAttribPointer(1, 4, gl.FLOAT, false, 32, 16);
    gl.bindVertexArray(null); gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
  }
  prog(v, f) {
    const gl = this.gl, p = gl.createProgram();
    for (const [t, s] of [[gl.VERTEX_SHADER, v], [gl.FRAGMENT_SHADER, f]]) {
      const o = gl.createShader(t); gl.shaderSource(o, s); gl.compileShader(o);
      if (!gl.getShaderParameter(o, gl.COMPILE_STATUS)) throw new Error('Shader: ' + gl.getShaderInfoLog(o));
      gl.attachShader(p, o);
    }
    gl.linkProgram(p); if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error('Programm: ' + gl.getProgramInfoLog(p));
    const u = {}; for (let i = 0, n = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i < n; i++) { const a = gl.getActiveUniform(p, i), k = a.name.replace('[0]', ''); u[k] = gl.getUniformLocation(p, a.name); }
    return { p, u };
  }
  groesse(w, h, dpr) { this.w = w; this.h = h; this.dpr = dpr; const c = this.c, a = Math.round(w * dpr), b = Math.round(h * dpr); if (c.width !== a || c.height !== b) { c.width = a; c.height = b; } }
  textur(key, quelle) {
    const gl = this.gl; let t = this.bilder.get(key); if (!t) { t = gl.createTexture(); this.bilder.set(key, t); }
    gl.bindTexture(gl.TEXTURE_2D, t); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, quelle); gl.generateMipmap(gl.TEXTURE_2D);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE); return t;
  }
  vergiss(key) { const t = this.bilder.get(key); if (t) { this.gl.deleteTexture(t); this.bilder.delete(key); } }
  beginn() { const gl = this.gl; gl.viewport(0, 0, this.c.width, this.c.height); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT); }
  karte(o) {
    const gl = this.gl, { p, u } = this.karteP, t = this.bilder.get(o.bild); if (!t) return;
    gl.useProgram(p); gl.bindVertexArray(this.leer); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, t); gl.uniform1i(u.uBild, 0);
    const fein = o.P > .0005 ? (o.korn || 2.7) : 40, gx = Math.max(1, Math.round(o.w / fein)), gy = Math.max(1, Math.round(o.h / fein));
    gl.uniform2f(u.uView, this.w, this.h); gl.uniform2f(u.uSize, o.w, o.h); gl.uniform2f(u.uMitte, o.x, o.y); gl.uniform2f(u.uOff, o.dx || 0, o.dy || 0); gl.uniform2f(u.uGitter, gx, gy);
    gl.uniform3f(u.uRot, o.rx || 0, o.ry || 0, o.rz || 0); gl.uniform1f(u.uSkala, o.s ?? 1); gl.uniform1f(u.uP, o.P || 0); gl.uniform1f(u.uZeit, o.t || 0); gl.uniform1f(u.uSaat, o.saat || 0);
    gl.uniform4fv(u.uUV, o.uv || [0, 0, 1, 1]); gl.uniform1f(u.uRadius, o.r ?? 26); gl.uniform1f(u.uDunkel, o.hell ?? 1); gl.uniform1f(u.uLicht, o.licht || 0); gl.uniform1f(u.uGlanz, o.glanz ?? 2); gl.uniform1f(u.uAlpha, o.a ?? 1); gl.uniform1f(u.uPx, 1.2 / this.dpr);
    gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, gx * gy);
  }
  licht(r, l, t) { if (r < .002 && l < .002) return; const gl = this.gl, { p, u } = this.lichtP; gl.useProgram(p); gl.bindVertexArray(this.leer); gl.uniform2f(u.uView, this.w, this.h); gl.uniform1f(u.uR, r); gl.uniform1f(u.uL, l); gl.uniform1f(u.uT, t); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); }
  mottenSetzen(liste) { this.motten = liste; const gl = this.gl, a = new Float32Array(liste.length * 8); liste.forEach((m, i) => a.set([m.x, m.y, m.s, m.t, ...m.f, 1], i * 8)); gl.bindBuffer(gl.ARRAY_BUFFER, this.motteBuf); gl.bufferData(gl.ARRAY_BUFFER, a, gl.DYNAMIC_DRAW); }
  mottenMalen(t, licht) { if (!this.motten.length) return; const gl = this.gl, { p, u } = this.motteP; gl.useProgram(p); gl.bindVertexArray(this.motteVAO); gl.uniform2f(u.uView, this.w, this.h); gl.uniform1f(u.uT, t); gl.uniform1f(u.uDpr, this.dpr); gl.uniform1f(u.uLicht, licht); gl.drawArrays(gl.POINTS, 0, this.motten.length); }
  punkteSetzen(daten, n) { // je Punkt: ax ay bx by r g b r1 r2 r3 r4
    const gl = this.gl; if (!this.pVAO) { this.pVAO = gl.createVertexArray(); this.pBuf = gl.createBuffer(); }
    gl.bindVertexArray(this.pVAO); gl.bindBuffer(gl.ARRAY_BUFFER, this.pBuf); gl.bufferData(gl.ARRAY_BUFFER, daten, gl.STATIC_DRAW);
    let o = 0; [2, 2, 3, 4].forEach((k, i) => { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, k, gl.FLOAT, false, 44, o); o += k * 4; }); gl.bindVertexArray(null); this.pN = n;
  }
  punkte(t, korn, sammeln, finger) { if (!this.pN) return; const gl = this.gl, { p, u } = this.punktP; gl.useProgram(p); gl.bindVertexArray(this.pVAO); gl.uniform2f(u.uView, this.w, this.h); gl.uniform1f(u.uT, t); gl.uniform1f(u.uDpr, this.dpr); gl.uniform1f(u.uKorn, korn); gl.uniform1f(u.uSammeln, sammeln); gl.uniform3fv(u.uFinger, finger); gl.drawArrays(gl.POINTS, 0, this.pN); }
}
