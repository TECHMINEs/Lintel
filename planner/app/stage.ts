import { type Piece, isPoint, pieceOf } from '../engine/catalogue.ts';
import { type Mark, furniture, labels, measures, ownLines, shell, wallShape } from '../engine/draw.ts';
import { points } from '../engine/electric.ts';
import { Cannot, chain, changeOpening, drawWall, moveCorner, moveWall, putOpening, reach, usual, wallNear } from '../engine/edit.ts';
import { type Point, add, between, clamp, corners, cross, dot, far, inside, less, onLine, times, turn, unit } from '../engine/geometry.ts';
import { type Item, type OpeningKind, type Plan, type Space, copy, ends, envelope, newID, placeOf, spaces, wallOf } from '../engine/plan.ts';
import { lengthText, readLength } from '../engine/units.ts';
import { type Chosen, office } from './state.ts';

/* The sheet of paper in the middle: it draws the plan, finds what the pointer is on, and turns what the hand does into changes. */
export interface Palette { [name: string]: string }
const LIGHT: Palette = { paper: '#fbfaf6', dot: '#dcdcd2', floor: '#ffffff', wall: '#3a3732', outer: '#24211d', rail: '#a79f91', leaf: '#8a6442', glass: '#4f86a3', swing: '#b9a78f', open: '#b3aa9b', name: '#24302c', size: '#66716c', wood: '#ecdcbf', soft: '#dfe7e0', white: '#fffdf8', water: '#d8e6ec', green: '#a8c6a5', dark: '#55625f', metal: '#d8dcda', line: '#7d766b', point: '#8c2f1b', wire: '#c0806c', measure: '#6f7a74', chosen: '#1c6f56', tint: 'rgba(28,111,86,.13)', bad: '#b4431f', hint: '#a8741b', live: '#1f73c9', duct: '#d3ccbf' };
const DARK: Palette = { paper: '#161b19', dot: '#2a312e', floor: '#1e2422', wall: '#c9c4b9', outer: '#e9e5da', rail: '#7c776c', leaf: '#cda27a', glass: '#7fb6d2', swing: '#6d6353', open: '#6f695f', name: '#eef2ef', size: '#9fada6', wood: '#4d4230', soft: '#33403b', white: '#2a312e', water: '#2b3d45', green: '#3f5d43', dark: '#8c9a95', metal: '#3b4341', line: '#8b8579', point: '#f0a48f', wire: '#8a5a4c', measure: '#91a099', chosen: '#5fd0a8', tint: 'rgba(95,208,168,.16)', bad: '#f08a5d', hint: '#e0b04f', live: '#6db3ff', duct: '#4a463e' };
/** A quiet colour for each use of a floor. */
const FLOOR: Record<string, [string, string]> = { living: ['#fdf6ea', '#2b2820'], dining: ['#fdf3e4', '#2d271d'], bed: ['#f1f4fb', '#212733'], master: ['#edf1fb', '#222838'], kitchen: ['#fdf0ea', '#30241f'], bath: ['#e9f4f5', '#1c2d30'], powder: ['#e9f4f5', '#1c2d30'], utility: ['#eaf2f0', '#1f2b28'], study: ['#f3f1fa', '#272436'], pooja: ['#fdf1dc', '#33291a'], balcony: ['#eef6ea', '#212c20'], sitout: ['#eef6ea', '#212c20'], walk: ['#f7f5f0', '#232522'], entry: ['#f7f5f0', '#232522'], open: ['#f2f6fa', '#212932'], meeting: ['#f3f1fa', '#272436'], cabin: ['#f1f4fb', '#212733'], reception: ['#fdf6ea', '#2b2820'], waiting: ['#fdf6ea', '#2b2820'] };

export const isDark = (): boolean => document.documentElement.dataset.theme === 'dark';
export const palette = (): Palette => (isDark() ? DARK : LIGHT);

interface Eye { x: number; y: number; k: number }
interface Grab { kind: 'pan' | 'wall' | 'opening' | 'items' | 'corner' | 'turn' | 'size' | 'column' | 'under'; id: string; from: Point; screen: Point; before: typeof office.project; plan: Plan; moved: boolean; alt: boolean; more?: { items?: Item[]; edge?: string } }
export interface Snap { at: Point; lines: [Point, Point][]; corner: boolean; words: string }

export class Stage {
  readonly canvas: HTMLCanvasElement; private readonly g: CanvasRenderingContext2D;
  private pen = -Infinity; private later = false; /** Doors, columns and furniture one after another, without choosing the tool each time. */ several = false; eye: Eye = { x: 0, y: 0, k: 0.05 }; private hover: Chosen | null = null; private pointer: Point | null = null; private grab: Grab | null = null; private line: Point[] = []; private typed = ''; private snap: Snap | null = null; private fingers = new Map<number, Point>(); private pinch: { d: number; k: number; mid: Point } | null = null; private picture: { src: string; img: HTMLImageElement } | null = null; private queued = false; private space = false;
  /** Two places and a length: the picture below gets its scale. */
  onScale: ((a: Point, b: Point) => void) | null = null;
  /** The four corners of the house on a photograph. */
  onSquare: ((corners: Point[]) => void) | null = null;
  /** A note: a new one at this place, or one that is there. */
  onNote: ((at: Point, id: string | null) => void) | null = null;
  /** Walls that the reader suggests, before anybody has taken them over. */
  ghosts: { a: Point; b: Point; thick: number; sure: number; off?: boolean }[] = [];
  onGhost: ((i: number) => void) | null = null;
  constructor(canvas: HTMLCanvasElement) {
    this.canvas = canvas; this.g = canvas.getContext('2d')!;
    new ResizeObserver(() => this.size()).observe(canvas.parentElement!); this.size();
    canvas.addEventListener('pointerdown', (e) => this.down(e)); canvas.addEventListener('pointermove', (e) => this.move(e)); canvas.addEventListener('pointerup', (e) => this.up(e)); canvas.addEventListener('pointercancel', (e) => this.up(e, true)); canvas.addEventListener('pointerleave', () => { if (!this.grab) { this.hover = null; this.pointer = null; this.draw(); } });
    canvas.addEventListener('wheel', (e) => { e.preventDefault(); if (e.ctrlKey || e.metaKey || !e.shiftKey && Math.abs(e.deltaY) >= Math.abs(e.deltaX) && e.deltaMode === 0 && Math.abs(e.deltaY) > 40 || e.deltaMode === 1) this.zoom(Math.exp(-e.deltaY * (e.deltaMode ? 0.06 : 0.0024)), { x: e.offsetX, y: e.offsetY }); else { this.eye.x += e.deltaX / this.eye.k; this.eye.y += e.deltaY / this.eye.k; this.draw(); } }, { passive: false });
    canvas.addEventListener('dblclick', () => { if (this.line.length) this.endLine(); }); canvas.addEventListener('contextmenu', (e) => { e.preventDefault(); if (this.line.length) this.endLine(); });
  }
  /** Makes the paper as large as its place is now. */
  private spread(): number { const b = this.canvas.parentElement!.getBoundingClientRect(), r = devicePixelRatio || 1; this.canvas.width = Math.max(1, Math.round(b.width * r)); this.canvas.height = Math.max(1, Math.round(b.height * r)); this.canvas.style.width = `${b.width}px`; this.canvas.style.height = `${b.height}px`; return b.width; }
  private size(): void { if (this.spread() > 20 && this.late) this.fit(); else this.draw(); }
  /** Somebody asked for the whole plan while the paper was hidden. */
  private late = false;
  get wide(): number { return this.canvas.clientWidth; }
  get high(): number { return this.canvas.clientHeight; }
  toPlan(p: Point): Point { return { x: this.eye.x + p.x / this.eye.k, y: this.eye.y + p.y / this.eye.k }; }
  toScreen(p: Point): Point { return { x: (p.x - this.eye.x) * this.eye.k, y: (p.y - this.eye.y) * this.eye.k }; }
  zoom(by: number, at: Point = { x: this.wide / 2, y: this.high / 2 }): void { const p = this.toPlan(at), k = clamp(this.eye.k * by, 0.002, 1.2); this.eye = { k, x: p.x - at.x / k, y: p.y - at.y / k }; this.draw(); }
  /** Shows everything there is, with room for the measures round it. */
  fit(): void {
    this.spread(); this.late = this.wide <= 20; if (this.late) return;
    const p = office.plan, u = office.project.underlay, e = p.walls.length ? envelope(p) : u?.shown ? { x: u.x, y: u.y, w: u.w * u.scale, h: u.h * u.scale } : { x: -500, y: -500, w: 10000, h: 7600 };
    const left = office.look.measures && p.walls.length ? 1250 : 500, more = left > 500 ? 850 : 700, w = e.w + left + more, h = e.h + left + more, box = this.canvas.getBoundingClientRect(), bar = document.querySelector('.over.up')?.getBoundingClientRect(), foot = document.querySelector('.over.low')?.getBoundingClientRect(), low = bar?.height ? Math.max(24, bar.bottom - box.top + 12) : 74, under = foot?.height ? Math.max(24, box.bottom - foot.top + 8) : 60, k = clamp(Math.min(this.wide / w, (this.high - low - under) / h), 0.002, 0.4);
    this.eye = { k, x: e.x - left - (this.wide / k - w) / 2, y: e.y - left - ((this.high - low - under) / k - h) / 2 - low / k }; this.draw();
  }

  /** Brings a place into the middle, close enough to see it. */
  goTo(q: Point): void { const k = Math.max(this.eye.k, 0.05); this.eye = { k, x: q.x - this.wide / 2 / k, y: q.y - this.high / 2 / k }; this.draw(); }
  // Drawing.
  draw(): void { if (this.queued) return; this.queued = true; requestAnimationFrame(() => { this.queued = false; this.paint(); }); }
  private paint(): void {
    const g = this.g, r = devicePixelRatio || 1, c = palette(), { k } = this.eye, p = office.plan, look = office.look;
    g.setTransform(r, 0, 0, r, 0, 0); g.fillStyle = c.paper; g.fillRect(0, 0, this.wide, this.high);
    if (look.grid) this.net(c);
    g.setTransform(r * k, 0, 0, r * k, -this.eye.x * k * r, -this.eye.y * k * r); g.lineJoin = 'round'; g.lineCap = 'butt';
    this.below();
    const all = office.spaces, faint = office.project.underlay?.shown && office.tab === 'below';
    if (!faint) for (const s of all) { g.beginPath(); for (const x of [s.line, ...s.holes]) this.path(x); g.fillStyle = look.colours ? FLOOR[s.room?.kind ?? '']?.[isDark() ? 1 : 0] ?? c.floor : c.floor; g.fill('evenodd'); }
    for (const s of all) if (office.chosen.some((x) => x.kind === 'room' && x.id === s.room?.id) || (this.hover?.kind === 'room' && this.hover.id === s.room?.id && office.tool === 'select')) { g.beginPath(); for (const x of [s.line, ...s.holes]) this.path(x); g.fillStyle = c.tint; g.fill('evenodd'); }
    if (look.furniture) for (const m of furniture(p, office.own)) this.mark(m, c, 1 / k);
    g.globalAlpha = faint ? 0.75 : 1; for (const m of shell(p)) this.mark(m, c, 1 / k); g.globalAlpha = 1;
    if (look.points) for (const m of points(p)) this.mark(m, c, 1 / k);
    this.marksOf(c, 1 / k);
    const text: Mark[] = [...labels(p, { unit: office.project.unit, names: look.names, areas: false, sizes: look.sizes, furniture: true, points: look.points, floors: true }, all), ...(look.measures ? [...measures(p, office.project.unit), ...ownLines(office.named.lines ?? [], office.project.unit)] : [])]; for (const m of text) this.mark(m, c, 1 / k);
    this.pins(c, 1 / k); this.live(c, 1 / k); g.setTransform(r, 0, 0, r, 0, 0);
  }
  private pins(c: Palette, dot1: number): void { const g = this.g; (office.named.pins ?? []).forEach((n, i) => { const r = 11 * dot1, y = n.y - r * 1.55; g.globalAlpha = n.done ? 0.5 : 1; g.beginPath(); g.moveTo(n.x, n.y); g.arc(n.x, y, r, Math.PI * 0.75, Math.PI * 0.25); g.closePath(); g.fillStyle = n.done ? c.size : c.live; g.fill(); g.strokeStyle = isDark() ? '#0f1412' : '#fff'; g.lineWidth = dot1 * 1.5; g.stroke(); g.fillStyle = isDark() ? '#0f1412' : '#fff'; g.font = `700 ${r * 1.05}px ${FONT}`; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(n.done ? '✓' : String(i + 1), n.x, y + dot1 * 0.5); g.globalAlpha = 1; }); }
  private pinAt(q: Point): string | null { const d = 1 / this.eye.k; return [...(office.named.pins ?? [])].reverse().find((n) => Math.hypot(q.x - n.x, q.y - (n.y - 17 * d)) < 14 * d)?.id ?? null; }
  private net(c: Palette): void { const g = this.g, { k, x, y } = this.eye, ft = office.project.unit === 'ft'; let step = ft ? 304.8 : 500; while (step * k < 14) step *= ft ? (step < 1000 ? 5 : 2) : 2; g.fillStyle = c.dot; const x0 = Math.ceil(x / step) * step, y0 = Math.ceil(y / step) * step; for (let a = x0; (a - x) * k < this.wide; a += step) for (let b = y0; (b - y) * k < this.high; b += step) g.fillRect((a - x) * k - 0.75, (b - y) * k - 0.75, 1.5, 1.5); }
  private below(): void {
    const u = office.project.underlay; if (!u?.shown) return;
    if (this.picture?.src !== u.image) { const img = new Image(); img.onload = () => this.draw(); img.src = u.image; this.picture = { src: u.image, img }; }
    const { img } = this.picture!; if (!img.complete || !img.naturalWidth) return;
    // While it isn’t traced, the picture steps back.
    const g = this.g; g.save(); g.globalAlpha = (1 - u.fade) * (office.tab === 'below' || !office.plan.walls.length || ['wall', 'line', 'scale', 'square'].includes(office.tool) ? 1 : 0.28); g.translate(u.x + (u.w * u.scale) / 2, u.y + (u.h * u.scale) / 2); g.rotate((u.turn * Math.PI) / 180); if (isDark()) g.filter = 'invert(1)'; g.drawImage(img, (-u.w * u.scale) / 2, (-u.h * u.scale) / 2, u.w * u.scale, u.h * u.scale); g.restore();
  }
  private path(points: Point[], close = true): void { points.forEach((q, i) => (i ? this.g.lineTo(q.x, q.y) : this.g.moveTo(q.x, q.y))); if (close) this.g.closePath(); }
  private mark(m: Mark, c: Palette, dot1: number): void {
    const g = this.g, as = m.as.split(' ');
    if (as[0] === 'point' || as[0] === 'wire') {
      if (m.t === 'text') { if (m.size * this.eye.k < 4) return; g.font = `700 ${m.size}px ${FONT}`; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillStyle = c.point; g.fillText(m.s, m.at.x, m.at.y); return; }
      g.beginPath(); this.path(m.points, m.t === 'fill'); if (m.t === 'fill') { g.fillStyle = as[1] === 'dark' ? c.point : c.floor; g.fill(); } g.strokeStyle = as[0] === 'wire' ? c.wire : c.point; g.lineWidth = as[0] === 'wire' ? Math.max(8, dot1 * 0.8) : Math.max(12, dot1 * 1.1); if (as[0] === 'wire') g.setLineDash([70, 55]); g.stroke(); g.setLineDash([]); return;
    }
    if (m.t === 'text') { if (m.size * this.eye.k < 5.5) return; g.save(); g.translate(m.at.x, m.at.y); if (m.turn) g.rotate((m.turn * Math.PI) / 180); g.font = `${m.as === 'name' ? 620 : 460} ${m.size}px ${FONT}`; g.textAlign = 'center'; g.textBaseline = 'middle'; if (m.as !== 'measure') { g.lineWidth = m.size * 0.28; g.strokeStyle = isDark() ? 'rgba(24,29,27,.82)' : 'rgba(255,255,255,.8)'; g.lineJoin = 'round'; g.strokeText(m.s, 0, 0); } g.fillStyle = m.as === 'name' ? c.name : m.as === 'size' ? c.size : c.measure; g.fillText(m.s, 0, 0); g.restore(); return; }
    g.beginPath();
    if (m.t === 'fill') {
      this.path(m.points); for (const h of m.holes ?? []) this.path(h);
      if (as[0] === 'piece') { g.fillStyle = { wood: c.wood, soft: c.soft, paper: c.white, water: c.water, green: c.green, dark: c.dark, metal: c.metal }[as[1]] ?? c.white; g.fill(); g.strokeStyle = c.line; g.lineWidth = Math.max(6, dot1 * 0.7); g.stroke(); return; }
      if (as[0] === 'hole') { g.fillStyle = c.floor; g.fill(); return; }
      g.fillStyle = as[0] === 'wall' ? (as[1] ? c.outer : c.wall) : as[0] === 'rail' ? c.rail : as[0] === 'duct' ? c.duct : c.leaf; g.fill(); if (as[0] === 'duct') { g.strokeStyle = c.outer; g.lineWidth = dot1; g.stroke(); } return;
    }
    this.path(m.points, false); const w: Record<string, [string, number]> = { piece: [c.line, 6], open: [c.open, 10], jamb: [c.wall, 12], frame: [c.wall, 12], glass: [c.glass, 26], swing: [c.swing, 9], measure: [c.measure, 7], tick: [c.measure, 12], lead: [c.open, 6] }, [colour, thick] = w[as[0]] ?? [c.wall, 10]; g.strokeStyle = colour; g.lineWidth = Math.max(thick, dot1 * (as[0] === 'glass' ? 1.4 : 0.8)); if (as[0] === 'open') g.setLineDash([90, 70]); g.stroke(); g.setLineDash([]);
  }
  /** What is chosen, what the pointer is on, and what the checks have found. */
  private marksOf(c: Palette, dot1: number): void {
    const g = this.g, p = office.plan, show = (x: Chosen, strong: boolean) => {
      g.strokeStyle = c.chosen; g.lineWidth = dot1 * (strong ? 2 : 1.4); g.globalAlpha = strong ? 1 : 0.55;
      if (x.kind === 'wall') { const w = wallOf(p, x.id); if (!w) return; g.beginPath(); if (w.kind === 'none') { const [a, b] = ends(p, w); g.lineWidth = dot1 * 4; this.path([a, b], false); g.stroke(); } else { this.path(wallShape(p, w)); g.fillStyle = c.chosen; g.globalAlpha = strong ? 0.85 : 0.4; g.fill(); } }
      else if (x.kind === 'opening') { const o = p.openings.find((y) => y.id === x.id), q = o && placeOf(p, o); if (!q) return; const n = times(turn(q.along), q.thick / 2 + 40); g.beginPath(); this.path([add(q.from, n), add(q.to, n), less(q.to, n), less(q.from, n)]); g.stroke(); if (strong && !office.sealed) for (const e of [q.from, q.to]) this.handle(e, c, dot1); }
      else if (x.kind === 'item') { const i = p.items.find((y) => y.id === x.id); if (!i) return; g.beginPath(); this.path(corners({ ...i, w: i.w + 60, h: i.h + 60 })); g.stroke(); if (strong && office.chosen.length === 1 && !office.sealed) { this.handle(this.turner(i), c, dot1, true); for (const q of corners(i)) this.handle(q, c, dot1); } }
      else if (x.kind === 'line') { const l = office.named.lines?.find((y) => y.id === x.id); if (!l) return; g.lineWidth = dot1 * 3; g.beginPath(); this.path([l.a, l.b], false); g.stroke(); }
      else if (x.kind === 'column') { const i = p.columns.find((y) => y.id === x.id); if (!i) return; g.beginPath(); this.path(corners({ ...i, w: i.w + 60, h: i.h + 60, a: 0 })); g.stroke(); }
      g.globalAlpha = 1;
    };
    if (this.hover && office.tool === 'select' && !office.chosen.some((x) => x.id === this.hover!.id)) show(this.hover, false); g.globalAlpha = 1; for (const x of office.chosen) show(x, true); g.globalAlpha = 1;
    const one = office.one; if (one?.kind === 'wall' && !office.sealed) { const w = wallOf(p, one.id); if (w) for (const e of ends(p, w)) this.handle(e, c, dot1); }
    if (office.tab === 'checks') for (const i of office.issues) { const r = Math.max(9 * dot1, 90); g.beginPath(); g.arc(i.at.x, i.at.y, r, 0, 7); g.fillStyle = i.weight === 'bad' ? c.bad : c.hint; g.globalAlpha = 0.92; g.fill(); g.globalAlpha = 1; g.fillStyle = isDark() ? '#1a1f1d' : '#fff'; g.font = `700 ${r * 1.35}px ${FONT}`; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText('!', i.at.x, i.at.y + r * 0.08); }
    for (const [i, h] of this.ghosts.entries()) { void i; const d = unit(less(h.b, h.a)), n = times(turn(d), h.thick / 2); g.beginPath(); this.path([add(h.a, n), add(h.b, n), less(h.b, n), less(h.a, n)]); g.fillStyle = h.off ? c.open : h.sure > 0.75 ? c.chosen : c.hint; g.globalAlpha = h.off ? 0.25 : 0.55; g.fill(); g.globalAlpha = 1; }
  }
  private handle(at: Point, c: Palette, dot1: number, round = false): void { const g = this.g, r = 5 * dot1; g.beginPath(); if (round) g.arc(at.x, at.y, r * 1.15, 0, 7); else g.rect(at.x - r, at.y - r, r * 2, r * 2); g.fillStyle = isDark() ? '#1a1f1d' : '#fff'; g.fill(); g.strokeStyle = c.chosen; g.lineWidth = dot1 * 1.8; g.stroke(); }
  private turner(i: Item): Point { const r = (i.a * Math.PI) / 180, d = i.h / 2 + 24 / this.eye.k; return { x: i.x + Math.sin(r) * d, y: i.y - Math.cos(r) * d }; }
  /** The line that is being drawn, its length, and what it is about to snap to. */
  private live(c: Palette, dot1: number): void {
    const g = this.g, s = this.snap; g.lineWidth = dot1 * 1.6; g.strokeStyle = c.live; g.fillStyle = c.live;
    if (s) { g.setLineDash([5 * dot1, 4 * dot1]); g.lineWidth = dot1; for (const [a, b] of s.lines) { g.beginPath(); this.path([a, b], false); g.stroke(); } g.setLineDash([]); if (['wall', 'line', 'measure', 'scale', 'square'].includes(office.tool)) { g.beginPath(); g.arc(s.at.x, s.at.y, (s.corner ? 5.5 : 3.5) * dot1, 0, 7); if (s.corner) { g.lineWidth = dot1 * 2; g.stroke(); } else g.fill(); } }
    // Where the next wall goes on. Without a mouse there is nothing else to see it by.
    if (this.drawing) { const c = this.line.at(-1)!, r = 6 / this.eye.k; g.save(); g.beginPath(); g.arc(c.x, c.y, r * 1.9, 0, 7); g.globalAlpha = 0.18; g.fillStyle = '#1f73c9'; g.fill(); g.globalAlpha = 1; g.beginPath(); g.arc(c.x, c.y, r, 0, 7); g.fill(); g.lineWidth = 2 / this.eye.k; g.strokeStyle = '#fff'; g.stroke(); g.restore(); }
    const to = s?.at ?? this.pointer; if (this.line.length && to) { const from = this.line.at(-1)!, a = office.tool === 'square' ? to : this.typedEnd(from, to) ?? to; g.lineWidth = office.tool === 'wall' ? Math.max(115, dot1 * 3) : dot1 * 2; g.globalAlpha = office.tool === 'wall' ? 0.45 : 1; g.beginPath(); this.path([from, a], false); g.stroke(); g.globalAlpha = 1; const l = far(from, a); if (l > 30 && office.tool !== 'square') this.tag(between(from, a), this.typed ? `${this.typed}▏` : lengthText(l, office.project.unit), c, dot1); }
    if (this.line.length > 1) { g.lineWidth = dot1 * 2; g.beginPath(); this.path(this.line, false); g.stroke(); }
    if (office.tool === 'square') for (const q of this.line) { g.beginPath(); g.arc(q.x, q.y, 4 * dot1, 0, 7); g.fill(); }
    if (office.tool === 'measure') for (const [a, b] of this.taken) { g.lineWidth = dot1 * 1.6; g.beginPath(); this.path([a, b], false); g.stroke(); for (const q of [a, b]) { g.beginPath(); g.arc(q.x, q.y, 3 * dot1, 0, 7); g.fill(); } this.tag(between(a, b), lengthText(far(a, b), office.project.unit), c, dot1); }
    if (office.tool === 'place' && office.placing && this.pointer) { const i = this.ghost(this.pointer); if (i) { g.globalAlpha = 0.65; for (const m of [...furniture({ ...office.plan, items: [i] }, office.own), ...points({ ...office.plan, items: [i] }, 0, false)]) this.mark(m, c, dot1); g.globalAlpha = 1; } }
    if (['door', 'double', 'slide', 'window', 'gap'].includes(office.tool) && this.pointer) { try { const x = putOpening(office.plan, office.tool as OpeningKind, this.pointer, usual(office.tool as OpeningKind, office.project.unit)), o = x.plan.openings.at(-1)!; g.globalAlpha = 0.7; for (const m of shell({ ...x.plan, walls: x.plan.walls, columns: [], openings: [o] }).filter((q) => q.id === o.id)) this.mark(m, c, dot1); const q = placeOf(x.plan, o)!; g.globalAlpha = 1; g.strokeStyle = c.live; g.lineWidth = dot1 * 2; const n = times(turn(q.along), q.thick / 2 + 30); g.beginPath(); this.path([add(q.from, n), add(q.to, n), less(q.to, n), less(q.from, n)]); g.stroke(); const w = wallOf(x.plan, o.wall)!, [a, b] = ends(x.plan, w); this.tag(add(q.mid, times(turn(q.along), 16 / this.eye.k + q.thick)), `${lengthText(far(a, q.mid) - o.w / 2, office.project.unit)} · ${lengthText(o.w, office.project.unit)} · ${lengthText(far(b, q.mid) - o.w / 2, office.project.unit)}`, c, dot1); } catch (e) { if (!(e instanceof Cannot)) throw e; } }
    if (this.grab?.moved && this.grab.kind === 'wall') { const w = wallOf(office.plan, this.grab.id); if (w) for (const x of office.spaces.filter((q) => q.walls.some((v) => v.id === w.id))) { const [a, b] = ends(office.plan, w), flat = Math.abs(a.y - b.y) < Math.abs(a.x - b.x), v = x.clear.map((q) => (flat ? q.y : q.x)); this.tag(x.heart, lengthText(Math.max(...v) - Math.min(...v), office.project.unit), c, dot1); } }
  }
  private tag(at: Point, s: string, c: Palette, dot1: number): void { const g = this.g, h = 12.5 * dot1; g.font = `600 ${h}px ${FONT}`; const w = g.measureText(s).width; g.fillStyle = c.live; g.beginPath(); g.roundRect(at.x - w / 2 - 6 * dot1, at.y - h * 0.86, w + 12 * dot1, h * 1.72, 4 * dot1); g.fill(); g.fillStyle = isDark() ? '#0f1412' : '#fff'; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(s, at.x, at.y + dot1 * 0.5); }
  private taken: [Point, Point][] = [];

  // Finding what is under the pointer. Small things come before large ones.
  at(q: Point): Chosen | null {
    const p = office.plan, r = 7 / this.eye.k;
    if (office.look.measures) for (const l of office.named.lines ?? []) if (onLine(q, l.a, l.b).away < r * 0.8) return { kind: 'line', id: l.id };
    if (office.look.points) { const i = [...p.items].reverse().find((i) => isPoint(i) && inside(q, corners({ ...i, w: Math.max(i.w * (i.key === 'e-fan' ? 0.3 : 1), r * 1.7), h: Math.max(i.h * (i.key === 'e-fan' ? 0.3 : 1), r * 1.7) }))); if (i) return { kind: 'item', id: i.id }; }
    for (const o of p.openings) { const x = placeOf(p, o); if (!x) continue; const l = onLine(q, x.from, x.to); if (l.away < Math.max(x.thick / 2, r)) return { kind: 'opening', id: o.id }; }
    const near = wallNear(p, q, Math.max(60, r)), w = near && near.away <= Math.max(near.wall.thick / 2, r * 0.8) ? near.wall : null, none = p.walls.filter((x) => x.kind === 'none').find((x) => onLine(q, ...ends(p, x)).away < r);
    const item = office.look.furniture ? [...p.items].reverse().find((i) => !isPoint(i) && inside(q, corners(i))) : undefined;
    if (w && !(item && near!.away > near!.wall.thick / 2)) return { kind: 'wall', id: w.id };
    if (item) return { kind: 'item', id: item.id };
    if (none) return { kind: 'wall', id: none.id };
    const c = p.columns.find((x) => Math.abs(x.x - q.x) < x.w / 2 && Math.abs(x.y - q.y) < x.h / 2); if (c) return { kind: 'column', id: c.id };
    const s = office.spaces.filter((x) => inside(q, x.line) && !x.holes.some((h) => inside(q, h))).at(-1); return s?.room ? { kind: 'room', id: s.room.id } : null;
  }
  /** Where a point would like to be: at a corner, on a wall, in line with what is there, straight on from the last point, or on the net. */
  snapTo(q: Point, from: Point | null, free = false): Snap {
    // Seen from far away, a few dots of the screen are half a metre. Things only pull as far as a hand is inexact.
    const p = office.plan, r = Math.min(11 / this.eye.k, 260), near1 = Math.min(r, 130), lines: [Point, Point][] = [], step = office.project.unit === 'ft' ? 76.2 : 50; if (free) return { at: q, lines, corner: false, words: '' };
    const c = p.corners.filter((x) => far(x, q) < r).sort((a, b) => far(a, q) - far(b, q))[0]; if (c) return { at: { x: c.x, y: c.y }, lines, corner: true, words: 'corner' };
    if (office.tool === 'measure') { const all = office.spaces.flatMap((s) => s.clear).filter((x) => far(x, q) < r).sort((a, b) => far(a, q) - far(b, q))[0]; if (all) return { at: all, lines, corner: true, words: 'corner' }; for (const s of office.spaces) for (let i = 0; i < s.clear.length; i++) { const l = onLine(q, s.clear[i], s.clear[(i + 1) % s.clear.length]); if (l.away < r) return { at: straight(l.at, from, r), lines, corner: false, words: 'face' }; } }
    let x: number | null = null, y: number | null = null; const at = { ...q };
    if (from) { const d = less(q, from); if (Math.abs(d.y) < Math.max(r, Math.abs(d.x) * 0.07)) { y = from.y; } else if (Math.abs(d.x) < Math.max(r, Math.abs(d.y) * 0.07)) { x = from.x; } }
    const near = [...p.corners, ...this.line.slice(0, -1)]; if (x === null) { const n = near.filter((k) => Math.abs(k.x - q.x) < near1).sort((a, b) => Math.abs(a.x - q.x) - Math.abs(b.x - q.x))[0]; if (n) { x = n.x; lines.push([{ x: n.x, y: n.y }, { x: n.x, y: y ?? q.y }]); } } if (y === null) { const n = near.filter((k) => Math.abs(k.y - q.y) < near1).sort((a, b) => Math.abs(a.y - q.y) - Math.abs(b.y - q.y))[0]; if (n) { y = n.y; lines.push([{ x: n.x, y: n.y }, { x: x ?? q.x, y: n.y }]); } }
    for (const w of p.walls) { const [a, b] = ends(p, w), l = onLine({ x: x ?? q.x, y: y ?? q.y }, a, b); if (l.away < r) { const flat = Math.abs(a.y - b.y) < 1, stand = Math.abs(a.x - b.x) < 1; if (flat) y = a.y; else if (stand) x = a.x; else { x = l.at.x; y = l.at.y; } break; } }
    const o = from ?? { x: 0, y: 0 }; at.x = x ?? o.x + Math.round((q.x - o.x) / step) * step; at.y = y ?? o.y + Math.round((q.y - o.y) / step) * step; return { at, lines, corner: false, words: '' };
  }
  private typedEnd(from: Point, to: Point): Point | null { const l = this.typed ? readLength(this.typed, office.project.unit) : null; if (!l) return null; return add(from, times(unit(less(to, from)), l)); }
  /** A piece as it would stand here: turned to the nearest wall, with its back to it. */
  private ghost(q: Point, i: Partial<Item> = {}): Item | null {
    const key = i.key ?? office.placing; if (!key) return null; const d: Piece = pieceOf(key, office.own), it: Item = { id: 'ghost', key, name: d.name, w: d.w, h: d.h, a: 0, flip: false, ...i, x: q.x, y: q.y }; return this.lean(it, d);
  }
  private lean(i: Item, d: Piece): Item {
    const s = office.spaces.filter((x) => inside(i, x.line)).at(-1); if (!s) return i; const r = Math.max(260, 14 / this.eye.k); let out = i;
    if (d.stands !== 'free') { let best: { a: number; n: Point; at: Point; away: number } | null = null; s.clear.forEach((a, k) => { const b = s.clear[(k + 1) % s.clear.length], l = onLine(i, a, b), dir = unit(less(b, a)), n = turn(dir); if (far(a, b) > i.w * 0.6 && (!best || l.away < best.away)) best = { a: (Math.atan2(dir.y, dir.x) * 180) / Math.PI, n, at: l.at, away: l.away }; }); const b = best as { a: number; n: Point; at: Point; away: number } | null; if (b && b.away < i.h / 2 + r) { const m = add(b.at, times(b.n, i.h / 2 + 4)); out = { ...i, a: ((Math.round(b.a) % 360) + 360) % 360, x: m.x, y: m.y }; } }
    // Its sides find the walls, too.
    const body = corners(out); for (const [k, a] of s.clear.entries()) { const b = s.clear[(k + 1) % s.clear.length], dir = unit(less(b, a)), n = turn(dir), gap = Math.min(...body.map((q) => dot(less(q, a), n))), on = body.some((q) => { const t = dot(less(q, a), dir); return t > -50 && t < far(a, b) + 50; }); if (on && Math.abs(gap) < Math.min(140, r) && Math.abs(gap - 4) > 0.5) out = { ...out, x: out.x - n.x * (gap - 4), y: out.y - n.y * (gap - 4) }; }
    return { ...out, x: Math.round(out.x), y: Math.round(out.y) };
  }

  // The hand.
  private spot(e: PointerEvent): Point { const b = this.canvas.getBoundingClientRect(); return { x: e.clientX - b.left, y: e.clientY - b.top }; }
  private down(e: PointerEvent): void {
    this.canvas.setPointerCapture(e.pointerId); const s = this.spot(e), q = this.toPlan(s); this.fingers.set(e.pointerId, s); this.pointer = q; (document.activeElement as HTMLElement | null)?.blur?.();
    if (this.fingers.size === 2) { this.later = false; if (this.grab?.moved && this.grab.kind !== 'pan') office.project = this.grab.before; this.grab = null; const [a, b] = [...this.fingers.values()]; this.pinch = { d: far(a, b), k: this.eye.k, mid: this.toPlan(between(a, b)) }; return; }
    const t = office.tool, begin = (kind: Grab['kind'], id: string, more?: Grab['more']) => { this.grab = { kind, id, from: q, screen: s, before: office.project, plan: office.plan, moved: false, alt: e.altKey, more }; };
    // Whoever draws with a pencil rests a hand on the glass. For the next minutes a finger only moves the sheet and never draws.
    if (e.pointerType === 'pen') this.pen = Date.now(); const hand = e.pointerType === 'touch' && Date.now() - this.pen < 600_000 && !['select', 'note', 'place'].includes(t);
    if (e.button === 1 || t === 'pan' || this.space || office.sealed || hand) { begin('pan', ''); this.grab!.more = {}; this.cursor(); return; }
    if (e.button === 2) return;
    if (t === 'select' || (t === 'note' && e.pointerType !== 'touch')) { const id = this.pinAt(q); if (id || t === 'note') { this.fingers.delete(e.pointerId); this.onNote?.(q, id); return; } }
    if (t === 'select') {
      if (this.ghosts.length) { const i = this.ghosts.findIndex((h) => onLine(q, h.a, h.b).away < Math.max(h.thick / 2, 9 / this.eye.k)); if (i >= 0) { this.onGhost?.(i); return; } }
      const near = 9 / this.eye.k, one = office.one;
      if (one?.kind === 'item') { const i = office.plan.items.find((x) => x.id === one.id); if (i && !i.lock) { if (far(this.turner(i), q) < near * 1.4) { begin('turn', i.id); return; } if (corners(i).some((k) => far(k, q) < near)) { begin('size', i.id); return; } } }
      if (one?.kind === 'opening') { const o = office.plan.openings.find((x) => x.id === one.id), x = o && placeOf(office.plan, o); if (o && x) for (const [edge, k] of [['from', x.from], ['to', x.to]] as const) if (far(k, q) < near) { begin('size', o.id, { edge }); return; } }
      if (one?.kind === 'wall') { const w = wallOf(office.plan, one.id); if (w) for (const c of ends(office.plan, w)) if (far(c, q) < near) { begin('corner', c.id); return; } }
      const hit = this.at(q); if (!hit) { if (!e.shiftKey) office.choose(); begin('pan', ''); return; }
      if (e.shiftKey) { office.chosen = office.chosen.some((x) => x.id === hit.id) ? office.chosen.filter((x) => x.id !== hit.id) : [...office.chosen.filter((x) => x.kind === hit.kind), hit]; office.tell(); return; }
      if (!office.chosen.some((x) => x.id === hit.id)) office.choose(hit);
      if (hit.kind === 'item') { const all = office.plan.items.filter((i) => office.chosen.some((x) => x.id === i.id) && !i.lock); if (all.length) begin('items', hit.id, { items: all }); } else if (hit.kind === 'wall') begin('wall', hit.id); else if (hit.kind === 'opening') begin('opening', hit.id); else if (hit.kind === 'column') begin('column', hit.id); else begin('pan', '');
      return;
    }
    // A finger hides what it points at. So the place counts where it lifts, and until then it can slide. A second finger means that nothing was meant.
    if (e.pointerType === 'touch') { this.later = true; this.snap = this.snapTo(q, this.line.at(-1) ?? null, false); this.draw(); return; }
    this.act(q, e.altKey, e.shiftKey);
  }
  private act(q: Point, alt: boolean, more: boolean): void {
    const t = office.tool, shift = more || this.several;
    if (t === 'note') { this.onNote?.(q, this.pinAt(q)); return; }
    const n = this.snapTo(q, this.line.at(-1) ?? null, alt), at = n.at;
    if (t === 'wall' || t === 'line') { const from = this.line.at(-1); if (!from) { this.line = [at]; office.tell(); } else { const to = this.typedEnd(from, at) ?? at; this.wall(from, to, n.corner); } this.draw(); return; }
    if (t === 'measure') { if (this.line.length) { this.taken.push([this.line[0], at]); this.line = []; office.tell(); } else { this.line = [at]; } this.draw(); return; }
    if (t === 'scale') { const raw = alt ? q : straight(q, this.line[0] ?? null, 9 / this.eye.k); if (this.line.length) { const a = this.line[0]; this.line = []; if (far(a, raw) * this.eye.k > 8) this.onScale?.(a, raw); } else this.line = [raw]; this.draw(); return; }
    if (t === 'square') { this.line.push(q); if (this.line.length === 4) { const c = this.line; this.endLine(); this.onSquare?.(c); } this.draw(); return; }
    if (t === 'place' && office.placing) { const i = this.ghost(q); if (i) { const id = newID(); if (office.edit(`Put in ${i.name.toLowerCase()}`, (p) => ({ ...p, items: [...p.items, { ...i, id }] })) && !shift) { office.tool = 'select'; office.placing = null; office.chosen = [{ kind: 'item', id }]; office.tell(); } } return; }
    if (t === 'column' || t === 'duct') { const id = newID(); office.edit(t === 'duct' ? 'A duct' : 'A column', (p) => ({ ...p, columns: [...p.columns, { id, x: at.x, y: at.y, w: t === 'duct' ? 600 : 300, h: t === 'duct' ? 600 : 300, round: false, kind: t === 'duct' ? 'duct' as const : 'column' as const }] })); if (!shift) { office.tool = 'select'; office.choose({ kind: 'column', id }); } return; }
    let id = ''; if (office.edit(`Put in a ${t}`, (p) => { const x = putOpening(p, t as OpeningKind, q, usual(t as OpeningKind, office.project.unit)); id = x.id; return x; }) && !shift) { office.tool = 'select'; office.choose({ kind: 'opening', id }); }
  }
  private wall(from: Point, to: Point, close: boolean): void {
    this.typed = ''; if (far(from, to) < 60) { this.endLine(); return; } const first = this.line[0], ok = office.edit('Draw a wall', (p) => drawWall(p, from, to, office.tool === 'line' ? 'none' : p.walls.length && office.spaces.some((s) => inside(between(from, to), s.line)) ? 'inner' : 'outer')); if (!ok) return;
    // Back where it began, or into another wall: the line is finished.
    const joins = office.plan.walls.filter((w) => { const [a, b] = ends(office.plan, w); return onLine(to, a, b).away < 3; }).length; if (far(first, to) < 5 || close || joins > 1) { this.endLine(); if (office.spaces.length === 1 && !office.project.underlay) this.fit(); } else this.line.push(to);
  }
  endLine(): void { this.line = []; this.typed = ''; this.snap = null; this.draw(); }
  private move(e: PointerEvent): void {
    const s = this.spot(e), q = this.toPlan(s); if (this.fingers.has(e.pointerId)) this.fingers.set(e.pointerId, s); this.pointer = q;
    if (this.pinch && this.fingers.size >= 2) { const [a, b] = [...this.fingers.values()], m = between(a, b), k = clamp((this.pinch.k * far(a, b)) / Math.max(20, this.pinch.d), 0.002, 1.2); this.eye = { k, x: this.pinch.mid.x - m.x / k, y: this.pinch.mid.y - m.y / k }; this.draw(); return; }
    const g = this.grab;
    if (!g) { const t = office.tool; this.hover = t === 'select' && !office.sealed ? this.at(q) : null; this.snap = ['wall', 'line', 'measure'].includes(t) ? this.snapTo(q, this.line.at(-1) ?? null, e.altKey) : t === 'scale' ? { at: e.altKey ? q : straight(q, this.line[0] ?? null, 9 / this.eye.k), lines: [], corner: false, words: '' } : null; this.cursor(); this.draw(); return; }
    if (!g.moved && far(s, g.screen) < (e.pointerType === 'touch' ? 9 : 4)) return; g.moved = true;
    if (g.kind === 'pan') { this.eye.x -= (s.x - g.screen.x) / this.eye.k; this.eye.y -= (s.y - g.screen.y) / this.eye.k; g.screen = s; this.draw(); return; }
    const d = less(q, g.from), step = office.project.unit === 'ft' ? 76.2 : 50, free = e.metaKey || e.ctrlKey; this.snap = null;
    try {
      if (g.kind === 'wall') { const w = wallOf(g.plan, g.id)!, [a, b] = ends(g.plan, w), n = turn(unit(less(b, a))); let by = dot(d, n); const goal = add(a, times(n, by)); if (!free) { const line = g.plan.corners.filter((c) => Math.abs(cross(less(c, a), unit(less(b, a)))) > 5).map((c) => ({ c, away: dot(less(c, goal), n) })).filter((x) => Math.abs(x.away) < 9 / this.eye.k).sort((u, v) => Math.abs(u.away) - Math.abs(v.away))[0]; if (line) { by += line.away; this.snap = { at: line.c, lines: [[line.c, add(line.c, times(unit(less(b, a)), 3000))], [line.c, add(line.c, times(unit(less(b, a)), -3000))]], corner: false, words: '' }; } else by = Math.round(by / step) * step; } office.show(Math.abs(by) < 1 ? g.plan : moveWall(g.plan, g.id, by, !(g.alt || e.altKey)).plan); }
      else if (g.kind === 'corner') office.show(moveCorner(g.plan, g.id, this.snapTo(q, null, free).at).plan);
      else if (g.kind === 'opening') { const o = g.plan.openings.find((x) => x.id === g.id)!, near = wallNear(g.plan, q, 900); if (near) office.show(changeOpening(g.plan, g.id, { wall: near.wall.id, at: free ? near.at : snapAlong(g.plan, near.wall.id, near.at, o.w, step) }).plan); }
      else if (g.kind === 'size') { const o = g.plan.openings.find((x) => x.id === g.id); if (o) { const w = wallOf(g.plan, o.wall)!, [a, b] = ends(g.plan, w), t = dot(less(q, a), unit(less(b, a))), fixedEnd = (g.more!.edge === 'from') === o.flip ? o.at - o.w / 2 : o.at + o.w / 2, raw = Math.abs(t - fixedEnd), width = clamp(free ? raw : Math.round(raw / 50) * 50, 400, 12000), at = t < fixedEnd ? fixedEnd - width / 2 : fixedEnd + width / 2; office.show(changeOpening(g.plan, g.id, { w: width, at }).plan); } else { const i = g.plan.items.find((x) => x.id === g.id)!, r = (i.a * Math.PI) / 180, v = less(q, i), u = Math.abs(v.x * Math.cos(r) + v.y * Math.sin(r)) * 2, h = Math.abs(-v.x * Math.sin(r) + v.y * Math.cos(r)) * 2, round = (x: number) => (free ? Math.round(x) : Math.round(x / 50) * 50); office.show({ ...g.plan, items: g.plan.items.map((x) => (x.id === i.id ? { ...x, w: clamp(round(u), 100, 20000), h: clamp(round(h), 50, 20000) } : x)) }); } }
      else if (g.kind === 'turn') { const i = g.plan.items.find((x) => x.id === g.id)!, a = (Math.atan2(q.x - i.x, -(q.y - i.y)) * 180) / Math.PI, to = free ? Math.round(a) : Math.round(a / 15) * 15; office.show({ ...g.plan, items: g.plan.items.map((x) => (x.id === i.id ? { ...x, a: ((to % 360) + 360) % 360 } : x)) }); }
      else if (g.kind === 'items') { const all = g.more!.items!, ids = new Set(all.map((i) => i.id)); let next = all.map((i) => ({ ...i, x: Math.round(i.x + d.x), y: Math.round(i.y + d.y) })); if (all.length === 1 && !free) next = [this.lean(next[0], pieceOf(next[0].key, office.own))]; office.show({ ...g.plan, items: g.plan.items.map((x) => (ids.has(x.id) ? next.find((n) => n.id === x.id)! : x)) }); }
      else if (g.kind === 'column') office.show({ ...g.plan, columns: g.plan.columns.map((c) => (c.id === g.id ? { ...c, x: Math.round((c.x + d.x) / (free ? 1 : step)) * (free ? 1 : step), y: Math.round((c.y + d.y) / (free ? 1 : step)) * (free ? 1 : step) } : c)) });
    } catch (x) { if (!(x instanceof Cannot)) throw x; }
    this.draw();
  }
  private up(e: PointerEvent, broken = false): void {
    this.fingers.delete(e.pointerId); if (this.pinch) { if (this.fingers.size < 2) this.pinch = null; return; } if (this.later) { this.later = false; this.snap = null; if (!broken) this.act(this.toPlan(this.spot(e)), false, false); return; } const g = this.grab; this.grab = null; this.snap = null; if (!g) return;
    if (broken) { office.project = g.before; office.tell(); return; }
    if (g.moved && g.kind !== 'pan') { const words: Record<string, string> = { wall: 'Move a wall', opening: 'Move an opening', items: 'Move furniture', corner: 'Move a corner', turn: 'Turn it', size: 'Change its size', column: 'Move it' }; office.settle(words[g.kind] ?? 'Move it', g.before); if (g.kind === 'wall') { const gone = g.plan.rooms.filter((r) => !office.plan.rooms.some((x) => x.id === r.id)).map((r) => r.name), less1 = g.plan.openings.length - office.plan.openings.length; if (gone.length || less1 > 0) office.say(`${gone.length ? `${gone.join(', ')} is gone. ` : ''}${less1 > 0 ? `${less1 === 1 ? 'One opening' : `${less1} openings`} had no wall any more.` : ''}`.trim(), false, true); } }
    this.cursor(); this.draw();
  }
  private cursor(): void { const t = office.tool, h = this.hover; this.canvas.style.cursor = this.grab?.kind === 'pan' && this.grab.moved ? 'grabbing' : t === 'pan' || this.space || office.sealed ? 'grab' : t !== 'select' ? 'crosshair' : !h ? 'default' : h.kind === 'item' || h.kind === 'opening' || h.kind === 'column' ? 'move' : h.kind === 'wall' ? (() => { const w = wallOf(office.plan, h.id); if (!w) return 'default'; const [a, b] = ends(office.plan, w); return Math.abs(a.x - b.x) > Math.abs(a.y - b.y) ? 'ns-resize' : 'ew-resize'; })() : 'pointer'; }
  /** Keys that belong to the drawing. True when it was one of them. */
  key(e: KeyboardEvent, down: boolean): boolean {
    if (e.key === ' ') { this.space = down; this.cursor(); return down; } if (!down) return false;
    if (this.line.length && /^[\d.'"½¼¾ ]$/.test(e.key) && (office.tool === 'wall' || office.tool === 'line')) { this.typed += e.key; this.draw(); return true; }
    if (this.line.length && e.key === 'Backspace') { if (this.typed) this.typed = this.typed.slice(0, -1); else this.endLine(); this.draw(); return true; }
    if (this.line.length && e.key === 'Enter') { const from = this.line.at(-1)!, to = this.snap?.at ?? this.pointer, end = to && this.typedEnd(from, to); if (this.typed && !end) office.say(`“${this.typed}” isn’t a length.`, true); else if (end) this.wall(from, end, false); else this.endLine(); return true; }
    if (e.key === 'Escape') { if (this.line.length) { this.endLine(); return true; } if (this.taken.length && office.tool === 'measure') { this.taken = []; } if (office.tool !== 'select') { office.use('select'); return true; } if (office.chosen.length) { office.choose(); return true; } return false; }
    return false;
  }
  /** A wall is being drawn, and the next one goes on from its end. */
  get drawing(): boolean { return this.line.length > 0 && (office.tool === 'wall' || office.tool === 'line'); }
  /** The next wall in one of four directions with a length that was typed, for whoever has no keyboard. */
  go(way: Point, words: string): boolean {
    const from = this.line.at(-1), l = readLength(words, office.project.unit); if (!from) return false; if (!l) { office.say(words.replace(/[^\d]/g, '') ? `“${words}” isn’t a length.` : 'Type the length first.', true); return false; }
    const to = add(from, times(way, l)); this.wall(from, to, false); const s = this.toScreen(to), b = this.canvas.getBoundingClientRect(); if (s.x < 60 || s.y < 120 || s.x > b.width - 60 || s.y > b.height - 90) this.fit(); this.draw(); office.tell(); return true;
  }
  clearMeasures(): void { this.taken = []; this.draw(); office.tell(); }
  get measured(): number { return this.taken.length; }
  /** What was measured becomes part of the plan and of its sheet. */
  keepMeasures(): void { const add_ = this.taken.filter(([a, b]) => far(a, b) > 30).map(([a, b]) => ({ id: newID(), a: { x: Math.round(a.x * 10) / 10, y: Math.round(a.y * 10) / 10 }, b: { x: Math.round(b.x * 10) / 10, y: Math.round(b.y * 10) / 10 } })); this.taken = []; if (add_.length) office.change('Keep a measure', (p) => ({ ...p, plans: p.plans.map((n) => (n.id === p.now ? { ...n, lines: [...(n.lines ?? []), ...add_], fresh: undefined } : n)) })); this.draw(); }
}
export const FONT = '-apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Arial, sans-serif';
/** Straight on in one of the two directions when it is nearly so. */
function straight(q: Point, from: Point | null, r: number): Point { if (!from) return q; const d = less(q, from); if (Math.abs(d.y) < Math.max(r, Math.abs(d.x) * 0.05)) return { x: q.x, y: from.y }; if (Math.abs(d.x) < Math.max(r, Math.abs(d.y) * 0.05)) return { x: from.x, y: q.y }; return q; }
function snapAlong(p: Plan, wall: string, at: number, w: number, step: number): number { const x = wallOf(p, wall)!, [a, b] = ends(p, x), whole = far(a, b); if (Math.abs(at - whole / 2) < 90) return whole / 2; const left = at - w / 2; return Math.round(left / step) * step + w / 2; }
export { chain, copy, reach, spaces }; export type { Space };
