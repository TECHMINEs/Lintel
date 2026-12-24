import { type Face, type Solid, normal, triangles } from '../engine/model.ts';

/* The model in the browser: one sun with real shadows, a soft sky, planks and tiles, and a hand that turns it round. Needs no library. */
export interface Eye3 { yaw: number; tilt: number; far: number; x: number; y: number; /** Standing in a room, at the height of the eyes. */ stand: boolean }
const VERT = `#version 300 es
layout(location=0) in vec3 p; layout(location=1) in vec3 n; layout(location=2) in vec4 c; uniform mat4 m, sun; out vec3 P, N; out vec4 C, S;
void main(){ P=p; N=n; C=c; S=sun*vec4(p,1.); gl_Position=m*vec4(p,1.); }`;
const FRAG = `#version 300 es
precision highp float; precision highp sampler2DShadow; in vec3 P, N; in vec4 C, S; uniform sampler2DShadow shade; uniform vec3 light, eye; uniform float amb; out vec4 o;
float h(vec2 v){ return fract(sin(dot(v,vec2(127.1,311.7)))*43758.5453); }
void main(){ vec3 n=normalize(N); if(dot(n,eye-P)<0.) n=-n; vec3 c=C.rgb; float kind=floor(C.a*4.+.5), a=1.;
 if(kind==1.){ vec2 q=P.xy/vec2(1300.,150.); float row=floor(q.y); q.x+=h(vec2(row,3.)); vec2 id=vec2(floor(q.x),row), f=fract(q); vec2 w=fwidth(P.xy/vec2(1300.,150.)); float joint=min(smoothstep(0.,w.x*1.5+.0012,min(f.x,1.-f.x)),smoothstep(0.,w.y*1.5+.012,min(f.y,1.-f.y))); float fade=clamp(1.-w.y*2.2,0.,1.); c*=mix(1.,(.93+.12*h(id))*(1.-.22*(1.-joint)),fade); c*=1.+fade*.03*sin(P.x*.02+h(id)*40.+sin(P.y*.09)*2.); }
 if(kind==2.){ vec2 q=P.xy/600., f=fract(q), w=fwidth(q); float joint=min(smoothstep(0.,w.x*1.5+.004,min(f.x,1.-f.x)),smoothstep(0.,w.y*1.5+.004,min(f.y,1.-f.y))); float fade=clamp(1.-max(w.x,w.y)*4.,0.,1.); c*=mix(1.,(.975+.05*h(floor(q)))*(1.-.16*(1.-joint)),fade); }
 vec3 s=S.xyz/S.w*.5+.5; float d=max(dot(n,light),0.), lit=0.; vec2 t=1./vec2(textureSize(shade,0)); float bias=.0011+.0022*(1.-d);
 if(s.x>0.&&s.x<1.&&s.y>0.&&s.y<1.&&s.z<1.){ for(int i=-2;i<=2;i++)for(int j=-2;j<=2;j++) lit+=texture(shade,vec3(s.xy+vec2(i,j)*t*1.1,s.z-bias)); lit/=25.; } else lit=1.;
 vec3 lin=pow(c,vec3(2.2)); vec3 sky=mix(vec3(.38,.36,.33),vec3(.62,.66,.72),n.z*.5+.5); if(abs(n.z)<.5) sky*=.92+.1*n.x; float low=smoothstep(-50.,520.,P.z); sky*=mix(.82,1.,max(low,step(.5,n.z)));
 vec3 r=lin*(sky*amb+vec3(1.12,1.02,.88)*d*lit*.95); if(kind==3.){ a=.34; r=mix(r,vec3(.75,.85,.9),.35); } r=r/(1.+r*.18); o=vec4(pow(r,vec3(1./2.2)),a); }`;
const DEEP = `#version 300 es
layout(location=0) in vec3 p; uniform mat4 m; void main(){ gl_Position=m*vec4(p,1.); }`, NONE = `#version 300 es
precision mediump float; void main(){}`;

type M = Float32Array;
const mul = (a: M, b: M): M => { const o = new Float32Array(16); for (let i = 0; i < 4; i++) for (let j = 0; j < 4; j++) for (let k = 0; k < 4; k++) o[i * 4 + j] += b[i * 4 + k] * a[k * 4 + j]; return o; };
const persp = (f: number, r: number, n: number, z: number): M => { const t = 1 / Math.tan(f / 2); return new Float32Array([t / r, 0, 0, 0, 0, t, 0, 0, 0, 0, (z + n) / (n - z), -1, 0, 0, (2 * z * n) / (n - z), 0]); };
const ortho = (w: number, h: number, n: number, f: number): M => new Float32Array([1 / w, 0, 0, 0, 0, 1 / h, 0, 0, 0, 0, -2 / (f - n), 0, 0, 0, -(f + n) / (f - n), 1]);
const sub = (a: Solid, b: Solid): Solid => [a[0] - b[0], a[1] - b[1], a[2] - b[2]], crs = (a: Solid, b: Solid): Solid => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]], nrm = (a: Solid): Solid => { const l = Math.hypot(...a) || 1; return [a[0] / l, a[1] / l, a[2] / l]; }, dt = (a: Solid, b: Solid) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
/** The plan has Y pointing down, so the picture is taken from a mirrored space. That keeps left on the left. */
const look = (e: Solid, t: Solid, up: Solid): M => { const z = nrm(sub(e, t)), x = nrm(crs(z, up)), y = crs(x, z); return new Float32Array([x[0], y[0], z[0], 0, x[1], y[1], z[1], 0, x[2], y[2], z[2], 0, -dt(x, e), -dt(y, e), -dt(z, e), 1]); };

export class View3D {
  readonly canvas: HTMLCanvasElement; private gl: WebGL2RenderingContext | null; private main: WebGLProgram | null = null; private deep: WebGLProgram | null = null; private solid = 0; private count = 0; private vao: WebGLVertexArrayObject | null = null; private buffer: WebGLBuffer | null = null; private fbo: WebGLFramebuffer | null = null; private tex: WebGLTexture | null = null; private readonly N = 2048;
  eye: Eye3 = { yaw: 0.6, tilt: 0.85, far: 1, x: 0, y: 0, stand: false }; private size = 10000; private mid: Solid = [0, 0, 0]; private background: [number, number, number] = [0.93, 0.93, 0.9]; private queued = false; private high = 1250; onTurn: (() => void) | null = null; onPick: ((x: number, y: number) => void) | null = null;
  constructor(canvas: HTMLCanvasElement) {
    this.canvas = canvas; this.gl = canvas.getContext('webgl2', { antialias: true, preserveDrawingBuffer: true, alpha: false }); if (this.gl) this.set(); this.hands();
    canvas.addEventListener('webglcontextlost', (e) => e.preventDefault()); canvas.addEventListener('webglcontextrestored', () => { this.set(); if (this.last) this.load(...this.last); });
  }
  get works(): boolean { return !!this.gl; }
  private last: [Face[], number] | null = null;
  private set(): void {
    const g = this.gl!, make = (v: string, f: string) => { const p = g.createProgram()!; for (const [t, s] of [[g.VERTEX_SHADER, v], [g.FRAGMENT_SHADER, f]] as const) { const x = g.createShader(t)!; g.shaderSource(x, s); g.compileShader(x); if (!g.getShaderParameter(x, g.COMPILE_STATUS) && !g.isContextLost()) throw new Error(g.getShaderInfoLog(x) ?? 'shader'); g.attachShader(p, x); } g.linkProgram(p); return p; };
    this.main = make(VERT, FRAG); this.deep = make(DEEP, NONE); this.vao = g.createVertexArray(); this.buffer = g.createBuffer(); this.tex = g.createTexture(); g.bindTexture(g.TEXTURE_2D, this.tex); g.texImage2D(g.TEXTURE_2D, 0, g.DEPTH_COMPONENT24, this.N, this.N, 0, g.DEPTH_COMPONENT, g.UNSIGNED_INT, null);
    for (const [k, v] of [[g.TEXTURE_MIN_FILTER, g.LINEAR], [g.TEXTURE_MAG_FILTER, g.LINEAR], [g.TEXTURE_COMPARE_MODE, g.COMPARE_REF_TO_TEXTURE], [g.TEXTURE_COMPARE_FUNC, g.LEQUAL], [g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE], [g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE]]) g.texParameteri(g.TEXTURE_2D, k, v);
    this.fbo = g.createFramebuffer(); g.bindFramebuffer(g.FRAMEBUFFER, this.fbo); g.framebufferTexture2D(g.FRAMEBUFFER, g.DEPTH_ATTACHMENT, g.TEXTURE_2D, this.tex, 0); g.drawBuffers([g.NONE]); g.bindFramebuffer(g.FRAMEBUFFER, null);
  }
  /** Puts a new model on the table. The eye stays where it is. */
  load(faces: Face[], cut: number): void {
    this.last = [faces, cut]; const g = this.gl; if (!g) return; this.high = cut; const data: number[] = [], KIND = { plain: 0, wood: 1, tile: 2, glass: 3 } as const; let x0 = Infinity, x1 = -Infinity, y0 = Infinity, y1 = -Infinity; const sorted = [...faces.filter((f) => f.pattern !== 'glass'), ...faces.filter((f) => f.pattern === 'glass')]; this.solid = 0;
    for (const f of sorted) { const n = normal(f.points), c = [1, 3, 5].map((i) => parseInt(f.color.slice(i, i + 2), 16) / 255), k = KIND[f.pattern] / 4; for (const t of triangles(f)) for (const q of t) { data.push(q[0], q[1], q[2], n[0], n[1], n[2], c[0], c[1], c[2], k); if (f.pattern !== 'glass') this.solid++; if (q[0] < x0) x0 = q[0]; if (q[0] > x1) x1 = q[0]; if (q[1] < y0) y0 = q[1]; if (q[1] > y1) y1 = q[1]; } }
    this.count = data.length / 10; if (!this.count) { x0 = y0 = 0; x1 = y1 = 1000; } this.mid = [(x0 + x1) / 2, (y0 + y1) / 2, 0]; this.size = Math.max(2000, Math.hypot(x1 - x0, y1 - y0));
    // A table under the house.
    const e = 420, base = [[x0 - e, y0 - e], [x1 + e, y0 - e], [x1 + e, y1 + e], [x0 - e, y1 + e]], q = (a: number, b: number) => [...base[a], -6, ...base[b], -6]; void q; const quad = [0, 1, 2, 0, 2, 3].flatMap((i) => [base[i][0], base[i][1], -8, 0, 0, 1, 0.8, 0.79, 0.75, 0]); if (this.count) { const cut1 = this.solid * 10; data.splice(cut1, 0, ...quad); this.solid += 6; this.count += 6; }
    g.bindVertexArray(this.vao); g.bindBuffer(g.ARRAY_BUFFER, this.buffer); g.bufferData(g.ARRAY_BUFFER, new Float32Array(data), g.STATIC_DRAW); for (const [i, n, o] of [[0, 3, 0], [1, 3, 12], [2, 4, 24]]) { g.enableVertexAttribArray(i); g.vertexAttribPointer(i, n, g.FLOAT, false, 40, o); } g.bindVertexArray(null); this.draw();
  }
  paper(c: [number, number, number]): void { this.background = c; this.draw(); }
  draw(): void { if (this.queued) return; this.queued = true; requestAnimationFrame(() => { this.queued = false; if (this.canvas.isConnected && this.canvas.clientWidth) { const r = Math.min(2, devicePixelRatio || 1), w = Math.round(this.canvas.clientWidth * r), h = Math.round(this.canvas.clientHeight * r); if (this.canvas.width !== w || this.canvas.height !== h) { this.canvas.width = w; this.canvas.height = h; } this.paint(w, h); } }); }
  private camera(w: number, h: number): { m: M; at: Solid } {
    const e = this.eye, c = Math.cos(e.tilt), dir: Solid = [Math.sin(e.yaw) * c, Math.cos(e.yaw) * c, Math.sin(e.tilt)];
    if (e.stand) { const at: Solid = [e.x, e.y, 1550], way: Solid = [-dir[0], -dir[1], -Math.sin(e.tilt)]; return { m: mul(persp(1.15 * Math.min(1, 1.2 * Math.max(0.72, h / w)), w / h, 60, 90000), look(at, [at[0] + way[0], at[1] + way[1], at[2] + way[2]], [0, 0, 1])), at }; }
    const fov = 0.52, d = (this.size / 2 / Math.tan(fov / 2)) * 1.04 * e.far * Math.max(1, (0.92 * h) / w), t: Solid = [this.mid[0] + e.x, this.mid[1] + e.y, Math.min(700, this.high * 0.3)], at: Solid = [t[0] + dir[0] * d, t[1] + dir[1] * d, t[2] + dir[2] * d]; return { m: mul(persp(fov, w / h, Math.max(50, d - this.size * 1.6), d + this.size * 1.6), look(at, t, [0, 0, 1])), at };
  }
  private paint(w: number, h: number): void {
    const g = this.gl; if (!g || g.isContextLost()) return; const light = nrm([-0.5, -0.42, 0.95]), s = this.size * 0.62 + 600, L: Solid = [this.mid[0] + light[0] * s * 2, this.mid[1] + light[1] * s * 2, light[2] * s * 2], sun = mul(ortho(s, s, 10, s * 4), look(L, this.mid, [0, 1, 0]));
    g.enable(g.DEPTH_TEST); g.bindVertexArray(this.vao); g.bindFramebuffer(g.FRAMEBUFFER, this.fbo); g.viewport(0, 0, this.N, this.N); g.clear(g.DEPTH_BUFFER_BIT); g.useProgram(this.deep); g.uniformMatrix4fv(g.getUniformLocation(this.deep!, 'm'), false, sun); g.enable(g.POLYGON_OFFSET_FILL); g.polygonOffset(1.5, 3); g.drawArrays(g.TRIANGLES, 0, this.solid); g.disable(g.POLYGON_OFFSET_FILL);
    const { m, at } = this.camera(w, h), u = (n: string) => g.getUniformLocation(this.main!, n); g.bindFramebuffer(g.FRAMEBUFFER, null); g.viewport(0, 0, w, h); g.clearColor(...this.background, 1); g.clear(g.COLOR_BUFFER_BIT | g.DEPTH_BUFFER_BIT); g.useProgram(this.main); g.uniformMatrix4fv(u('m'), false, m); g.uniformMatrix4fv(u('sun'), false, sun); g.uniform3f(u('light'), ...light); g.uniform3f(u('eye'), ...at); g.activeTexture(g.TEXTURE0); g.bindTexture(g.TEXTURE_2D, this.tex); g.uniform1i(u('shade'), 0); g.uniform1f(u('amb'), this.eye.stand ? 1.55 : 1.02);
    g.disable(g.BLEND); g.drawArrays(g.TRIANGLES, 0, this.solid); if (this.count > this.solid) { g.enable(g.BLEND); g.blendFuncSeparate(g.SRC_ALPHA, g.ONE_MINUS_SRC_ALPHA, g.ONE, g.ONE); g.depthMask(false); g.drawArrays(g.TRIANGLES, this.solid, this.count - this.solid); g.depthMask(true); g.disable(g.BLEND); } g.bindVertexArray(null);
  }
  /** A picture of the size that is asked for, whatever the window is like. */
  picture(w: number, h: number, type = 'image/png'): string { const c = this.canvas, a = c.width, b = c.height; c.width = w; c.height = h; this.paint(w, h); const s = c.toDataURL(type, 0.92); c.width = a; c.height = b; this.paint(a, b); return s; }
  /** Where a point of the screen lies on the floor. */
  floor(x: number, y: number): { x: number; y: number } | null {
    const w = this.canvas.clientWidth, h = this.canvas.clientHeight, { m } = this.camera(w, h), px = (x / w) * 2 - 1, py = 1 - (y / h) * 2, A = m[0] - px * m[3], B = m[4] - px * m[7], C = m[1] - py * m[3], D = m[5] - py * m[7], E = px * m[15] - m[12], F = py * m[15] - m[13], det = A * D - B * C; if (Math.abs(det) < 1e-12) return null; return { x: (E * D - B * F) / det, y: (A * F - E * C) / det };
  }
  private hands(): void {
    const c = this.canvas, on = new Map<number, { x: number; y: number }>(); let moved = 0, wide = 0;
    c.addEventListener('pointerdown', (e) => { c.setPointerCapture(e.pointerId); on.set(e.pointerId, { x: e.clientX, y: e.clientY }); moved = 0; if (on.size === 2) { const [a, b] = [...on.values()]; wide = Math.hypot(a.x - b.x, a.y - b.y); } });
    c.addEventListener('pointermove', (e) => { const p = on.get(e.pointerId); if (!p) return; const dx = e.clientX - p.x, dy = e.clientY - p.y; moved += Math.abs(dx) + Math.abs(dy); on.set(e.pointerId, { x: e.clientX, y: e.clientY }); if (on.size === 2) { const [a, b] = [...on.values()], n = Math.hypot(a.x - b.x, a.y - b.y); this.near(wide / (n || 1)); wide = n; this.slide(dx / 2, dy / 2); return; } if (e.shiftKey || e.buttons === 2 || e.buttons === 4) this.slide(dx, dy); else this.turn(dx, dy); });
    const end = (e: PointerEvent) => { if (on.delete(e.pointerId) && moved < 5 && e.type === 'pointerup') { const b = c.getBoundingClientRect(), f = this.floor(e.clientX - b.left, e.clientY - b.top); if (f) this.onPick?.(f.x, f.y); } }; c.addEventListener('pointerup', end); c.addEventListener('pointercancel', end); c.addEventListener('contextmenu', (e) => e.preventDefault());
    c.addEventListener('wheel', (e) => { e.preventDefault(); this.near(Math.exp(e.deltaY * (e.deltaMode ? 0.05 : 0.0018))); }, { passive: false });
    c.addEventListener('keydown', (e) => { const k = { ArrowLeft: [-24, 0], ArrowRight: [24, 0], ArrowUp: [0, -18], ArrowDown: [0, 18] }[e.key]; if (k) { e.preventDefault(); e.stopPropagation(); if (e.shiftKey) this.slide(-k[0] * 2, -k[1] * 2); else this.turn(k[0], k[1]); } else if (e.key === '+' || e.key === '=') this.near(0.88); else if (e.key === '-') this.near(1.14); });
  }
  turn(dx: number, dy: number): void { const s = this.eye.stand ? -0.0045 : 0.0075; this.eye.yaw += dx * s; this.eye.tilt = Math.max(this.eye.stand ? -0.9 : 0.12, Math.min(this.eye.stand ? 0.9 : 1.5, this.eye.tilt + dy * (this.eye.stand ? -0.0035 : 0.006))); this.onTurn?.(); this.draw(); }
  slide(dx: number, dy: number): void { const e = this.eye, k = e.stand ? 12 : (this.size * e.far) / Math.max(300, this.canvas.clientHeight) * 1.05, s = Math.sin(e.yaw), c = Math.cos(e.yaw); e.x += (-dx * c - dy * s) * k; e.y += (dx * s - dy * c) * k; if (!e.stand) { const m = this.size; e.x = Math.max(-m, Math.min(m, e.x)); e.y = Math.max(-m, Math.min(m, e.y)); } this.onTurn?.(); this.draw(); }
  near(by: number): void { const e = this.eye; if (e.stand) { this.slide(0, (1 - by) * 90); return; } e.far = Math.max(0.15, Math.min(3, e.far * by)); this.onTurn?.(); this.draw(); }
}
