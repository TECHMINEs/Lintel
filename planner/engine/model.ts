import { type Piece, isPoint, pieceOf, shapeAt } from './catalogue.ts';
import { wallShape } from './draw.ts';
import { type Point, add, cross, far, less, times, turn, unit } from './geometry.ts';
import { type Item, type Plan, ends, spaces } from './plan.ts';

/*
 * The plan as a solid model in millimetres. X and Y follow the plan, Z points upwards. Every face is flat and has one colour; floors carry a pattern as well.
 * `cut` is the height at which the walls end, so that one can look into the rooms.
 */
export type Solid = [number, number, number];
export type Pattern = 'plain' | 'wood' | 'tile' | 'glass';
export interface Face { points: Solid[]; color: string; pattern: Pattern; holes?: Solid[][] }

export const FINISH: Record<string, { name: string; color: string; pattern: Pattern }> = {
  oak: { name: 'Honey oak', color: '#d9b684', pattern: 'wood' }, ash: { name: 'Pale ash', color: '#e0d3b8', pattern: 'wood' }, teak: { name: 'Teak', color: '#a86e4c', pattern: 'wood' }, walnut: { name: 'Walnut', color: '#805640', pattern: 'wood' },
  ivory: { name: 'Ivory tile', color: '#ebe3d2', pattern: 'tile' }, slate: { name: 'Slate tile', color: '#93a3a5', pattern: 'tile' }, sage: { name: 'Sage tile', color: '#b5c2ab', pattern: 'tile' }, clay: { name: 'Terracotta', color: '#c58d70', pattern: 'tile' }, marble: { name: 'White marble', color: '#f0eeea', pattern: 'tile' }, carpet: { name: 'Carpet', color: '#b9b2a6', pattern: 'plain' },
};
const USUAL: Record<string, string> = { living: 'marble', dining: 'marble', entry: 'marble', walk: 'marble', bed: 'oak', master: 'oak', study: 'oak', dress: 'oak', servant: 'ivory', bath: 'slate', powder: 'slate', utility: 'slate', kitchen: 'ivory', pantry: 'ivory', store: 'ivory', balcony: 'clay', sitout: 'clay', garage: 'slate', gym: 'carpet', media: 'carpet', open: 'carpet', cabin: 'carpet', meeting: 'carpet', reception: 'marble', waiting: 'marble', shop: 'marble', pooja: 'marble' };
export const finishOf = (kind: string, finish?: string): string => (finish && Object.hasOwn(FINISH, finish) ? finish : USUAL[kind] ?? 'ivory');

const WALL = '#f2ede2', TOP = '#5b625f', RAIL = '#b9b4a8', LEAF = '#a9764f', FRAME = '#8d6748', GLASS = '#a9ccd6', STONE = '#dcd6ca';
export function scene(p: Plan, own: Piece[] = [], cut = 1250, full = 3000): Face[] {
  const out: Face[] = [], face = (points: Solid[], color: string, pattern: Pattern = 'plain', holes?: Solid[][]) => { if (points.length > 2) out.push({ points, color, pattern, ...(holes?.length ? { holes } : {}) }); };
  /** An upright solid over any outline. The outline is taken as it comes and turned the right way round. */
  const prism = (base: Point[], z: number, h: number, color: string, top = color, pattern: Pattern = 'plain') => {
    if (base.length < 3 || h <= 0) return; let a = 0; base.forEach((q, i) => { a += cross(q, base[(i + 1) % base.length]); }); const b = a < 0 ? [...base].reverse() : base;
    face(b.map((q): Solid => [q.x, q.y, z + h]), top, pattern); if (z > 1) face([...b].reverse().map((q): Solid => [q.x, q.y, z]), color, pattern);
    b.forEach((q, i) => { const r = b[(i + 1) % b.length]; face([[q.x, q.y, z], [r.x, r.y, z], [r.x, r.y, z + h], [q.x, q.y, z + h]], color, pattern); });
  };
  for (const s of spaces(p)) { const f = FINISH[finishOf(s.room?.kind ?? 'room', s.room?.finish)]; face(s.line.map((q): Solid => [q.x, q.y, 0]), f.color, f.pattern, s.holes.map((h) => h.map((q): Solid => [q.x, q.y, 0]))); }
  for (const w of p.walls) {
    if (w.kind === 'none') continue; const [a, b] = ends(p, w), d = unit(less(b, a)), n = times(turn(d), w.thick / 2), whole = far(a, b), outline = wallShape(p, w), first = -Math.abs((outline[0].x - a.x) * d.x + (outline[0].y - a.y) * d.y), last = whole + Math.abs((outline[1].x - b.x) * d.x + (outline[1].y - b.y) * d.y);
    const part = (from: number, to: number, z: number, h: number, color: string, top: string, half = 1, pattern: Pattern = 'plain') => { if (to - from < 1) return; const s = add(a, times(d, from)), e = add(a, times(d, to)), m = times(n, half); prism([add(s, m), add(e, m), less(e, m), less(s, m)], z, h, color, top, pattern); };
    if (w.kind === 'rail') { part(first, last, 0, 90, STONE, STONE); part(first, last, 1000, 45, RAIL, RAIL, 0.6); for (let u = 60; u < whole; u += 130) part(u, u + 16, 90, 910, RAIL, RAIL, 0.16); continue; }
    const high = Math.min(cut, full), open = p.openings.filter((o) => o.wall === w.id).sort((x, y) => x.at - y.at); let from = first;
    for (const o of open) {
      const l = o.at - o.w / 2, r = o.at + o.w / 2, top = Math.min(high, o.sill + o.h); part(from, l, 0, high, WALL, TOP); from = r;
      if (o.sill > 0) part(l, r, 0, Math.min(o.sill, high), WALL, o.sill > high ? TOP : STONE);
      if (o.sill + o.h < high) part(l, r, o.sill + o.h, high - o.sill - o.h, WALL, TOP);
      if (o.kind === 'window' && top > o.sill) { part(l, r, o.sill, 40, FRAME, FRAME, 1.12); part(l, r, o.sill + 40, top - o.sill - 40, GLASS, GLASS, 0.07, 'glass'); for (const u of [l, (l + r) / 2 - 20, r - 40]) part(u, u + 40, o.sill + 40, top - o.sill - 40, FRAME, FRAME, 0.35); if (top === o.sill + o.h) part(l, r, top - 45, 45, FRAME, FRAME, 0.4); }
      else if (o.kind === 'slide') { part(l, r, 0, 25, FRAME, FRAME, 0.7); part(l, l + o.w * 0.53, 25, top - 25, GLASS, GLASS, 0.06, 'glass'); part(r - o.w * 0.53, r, 25, top - 25, GLASS, GLASS, 0.12, 'glass'); for (const u of [l, l + o.w * 0.5, r - 45]) part(u, u + 45, 25, top - 25, FRAME, FRAME, 0.35); }
      else if (o.kind !== 'gap') {
        for (const u of [l, r - 40]) part(u, u + 40, 0, top, FRAME, FRAME, 1.06);
        // Leaves stand open, as they do on the drawing.
        const side = (o.swing ? -1 : 1), leaf = (u: number, way: number, wide: number) => { const hinge = add(add(a, times(d, u)), times(turn(d), side * (w.thick / 2))), into = times(turn(d), side), t = times(d, way * 40); prism([hinge, add(hinge, t), add(add(hinge, t), times(into, wide)), add(hinge, times(into, wide))], 8, top - 8, LEAF); };
        const left = o.flip ? r : l, way = o.flip ? -1 : 1; if (o.kind === 'double') { leaf(l, 1, o.w / 2); leaf(r, -1, o.w / 2); } else leaf(left, way, o.w);
      }
    }
    part(from, last, 0, high, WALL, TOP);
  }
  for (const c of p.columns) prism(c.round ? Array.from({ length: 24 }, (_, i) => ({ x: c.x + (c.w / 2) * Math.cos((i * Math.PI) / 12), y: c.y + (c.h / 2) * Math.sin((i * Math.PI) / 12) })) : [{ x: c.x - c.w / 2, y: c.y - c.h / 2 }, { x: c.x + c.w / 2, y: c.y - c.h / 2 }, { x: c.x + c.w / 2, y: c.y + c.h / 2 }, { x: c.x - c.w / 2, y: c.y + c.h / 2 }], 0, Math.min(cut, full), '#cfc9bd', TOP);
  for (const i of p.items) if (!isPoint(i)) solid(i, pieceOf(i.key, own), prism, cut);
  return out;
}

type Prism = (base: Point[], z: number, h: number, color: string, top?: string, pattern?: Pattern) => void;
/** One piece of furniture, built from simple bodies in shares of its width and depth. */
function solid(i: Item, d: Piece, prism: Prism, cut: number): void {
  const r = (i.a * Math.PI) / 180, c = Math.cos(r), s = Math.sin(r), at = (u: number, v: number): Point => { const x = (u - 0.5) * i.w * (i.flip ? -1 : 1), y = (v - 0.5) * i.h; return { x: i.x + x * c - y * s, y: i.y + x * s + y * c }; };
  const box = (x: number, y: number, z: number, w: number, h: number, high: number, color: string) => prism([at(x, y), at(x + w, y), at(x + w, y + h), at(x, y + h)], z, high, color);
  const round = (x: number, y: number, z: number, w: number, h: number, high: number, color: string, n = 24) => prism(Array.from({ length: n }, (_, k) => at(x + (w / 2) * Math.cos((k * Math.PI * 2) / n), y + (h / 2) * Math.sin((k * Math.PI * 2) / n))), z, high, color);
  const mm = (u: number) => u / i.w, md = (v: number) => v / i.h;
  const WOOD = '#a5714c', HONEY = '#cfa273', SHEET = '#f7f3e8', SAGE = '#9db3a3', SKY = '#9bb4bd', IRON = '#454f4d', STEEL = '#c3cac7', CLOTH = '#7b978f', PALE = '#d9d2c2';
  const table = (x: number, y: number, w: number, h: number, z: number, color = HONEY) => { const lw = mm(60), lh = md(60); for (const u of [x + mm(40), x + w - mm(100)]) for (const v of [y + md(40), y + h - md(100)]) box(u, v, 0, lw, lh, z - 40, WOOD); box(x, y, z - 40, w, h, 40, color); };
  const seat = (x: number, y: number, w: number, h: number, back: 'N' | 'S' | 'E' | 'W', color = SAGE) => { box(x + w * 0.1, y + h * 0.1, 0, w * 0.8, h * 0.8, 400, WOOD); box(x, y, 400, w, h, 60, color); const t = 0.12; if (back === 'N') box(x, y, 460, w, h * t, 380, color); if (back === 'S') box(x, y + h * (1 - t), 460, w, h * t, 380, color); if (back === 'W') box(x, y, 460, w * t, h, 380, color); if (back === 'E') box(x + w * (1 - t), y, 460, w * t, h, 380, color); };
  switch (i.key) {
    case 'king': case 'queen': case 'single': {
      const one = i.key === 'single'; box(0, 0, 0, 1, 1, 260, WOOD); box(0, 0, 260, 1, 0.045, 720, HONEY); box(0.015, 0.05, 260, 0.97, 0.94, 220, SHEET); box(0.005, 0.34, 470, 0.99, 0.655, 50, SKY); box(0.005, 0.34, 520, 0.99, 0.09, 22, '#dfe5e1');
      for (const x of one ? [0.1] : [0.06, 0.53]) box(x, 0.075, 480, one ? 0.8 : 0.41, 0.19, 110, '#fffdf7'); box(0.005, 0.8, 520, 0.99, 0.14, 14, CLOTH); break; }
    case 'sofa': case 'sofa2': case 'chair': case 'couch': {
      if (i.key === 'couch') { box(0.05, 0.03, 0, 0.9, 0.94, 560, STEEL); box(0, 0, 560, 1, 1, 130, SKY); box(0.1, 0.03, 690, 0.8, 0.16, 70, SHEET); break; }
      const n = i.key === 'sofa' ? 3 : i.key === 'sofa2' ? 2 : 1, arm = mm(140); box(0, 0, 60, 1, 1, 230, CLOTH); box(0, 0, 290, 1, 0.2, 490, SAGE); for (const x of [0, 1 - arm]) box(x, 0.18, 290, arm, 0.82, 300, SAGE);
      for (let k = 0; k < n; k++) { const w = (1 - 2 * arm) / n; box(arm + k * w + 0.004, 0.19, 290, w - 0.008, 0.8, 160, '#cbdacc'); box(arm + k * w + 0.004, 0.19, 450, w - 0.008, 0.18, 280, '#b3c8b6'); } if (n > 1) box(arm + 0.02, 0.3, 450, mm(330), 0.17, 250, '#c67f5b'); break; }
    case 'coffee': case 'side': table(0, 0, 1, 1, d.height); round(0.33, 0.45, d.height, 0.2, 0.3, 90, i.key === 'side' ? SHEET : '#8f604d'); if (i.key === 'side') round(0.33, 0.45, d.height + 90, 0.44, 0.44, 210, '#f3e3bd'); break;
    case 'tv': box(0, 0, 60, 1, 1, 380, WOOD); box(0.1, 0.3, 500, 0.8, 0.12, 760, '#23302f'); box(0.4, 0.25, 440, 0.2, 0.3, 60, IRON); break;
    case 'swing': box(0.04, 0.2, 420, 0.92, 0.6, 60, WOOD); box(0.04, 0.2, 480, 0.92, 0.1, 380, WOOD); for (const x of [0, 0.985]) { box(x, 0, 0, 0.015, 0.06, 1900, IRON); box(x, 0.94, 0, 0.015, 0.06, 1900, IRON); } box(0, 0.47, 1860, 1, 0.06, 40, IRON); break;
    case 'plant': round(0.5, 0.5, 0, 0.66, 0.66, 380, '#b57650'); round(0.5, 0.5, 380, 0.58, 0.58, 20, '#4d4338'); for (const [z, w, k] of [[420, 0.75, 0], [600, 1, 1], [800, 0.8, 0], [960, 0.45, 1]] as const) round(0.5 + (k ? 0.05 : -0.04), 0.5 + (k ? -0.05 : 0.05), z, w, w, 170, k ? '#6f9464' : '#5b8258', 9); break;
    case 'dining': case 'dining6': case 'dining8': case 'round': case 'meet': case 'meet8': {
      if (i.key === 'round') { round(0.5, 0.5, 0, 0.12, 0.12, 700, WOOD); round(0.5, 0.5, 700, 0.62, 0.62, 45, HONEY, 32); seat(0.37, 0, 0.26, 0.24, 'N'); seat(0.37, 0.76, 0.26, 0.24, 'S'); seat(0, 0.37, 0.24, 0.26, 'W'); seat(0.76, 0.37, 0.24, 0.26, 'E'); break; }
      const ends1 = ['dining', 'dining8', 'meet', 'meet8'].includes(i.key) && i.key !== 'dining', across = i.key === 'dining' ? 2 : i.key === 'dining6' || i.key === 'dining8' ? 3 : i.key === 'meet' ? 2 : 4, x0 = ends1 ? 0.13 : 0.06, wide = 1 - 2 * x0, w = mm(470);
      table(ends1 ? 0.13 : 0.03, 0.23, ends1 ? 0.74 : 0.94, 0.54, 750, i.key.startsWith('meet') ? '#b98a63' : HONEY); for (let k = 0; k < across; k++) { const x = x0 + (wide * (k + 0.5)) / across - w / 2; seat(x, 0, w, md(470), 'N'); seat(x, 1 - md(470), w, md(470), 'S'); } if (ends1) { seat(0, 0.5 - md(235), mm(470), md(470), 'W'); seat(1 - mm(470), 0.5 - md(235), mm(470), md(470), 'E'); } break; }
    case 'diningwall': table(0.16, 0, 0.68, 0.64, 750); for (const x of [0.22, 0.54]) seat(x, 0.6, 0.24, 0.4, 'S'); seat(0, 0.14, 0.24, 0.36, 'W'); seat(0.76, 0.14, 0.24, 0.36, 'E'); break;
    case 'counter': case 'worktop': case 'island': box(0, 0, 90, 1, 0.94, d.height - 130, i.key === 'island' ? CLOTH : '#8fa098'); box(0, 0, 0, 1, 0.88, 90, IRON); box(0, 0, d.height - 40, 1, 1, 40, '#efeae0'); if (i.key === 'counter') { box(0.05, 0.16, d.height, 0.24, 0.66, 4, '#8fa1a4'); box(0.15, 0.06, d.height, 0.012, 0.05, 240, STEEL); box(0.64, 0.12, d.height, 0.3, 0.76, 9, IRON); for (const a of [0.72, 0.86]) for (const b of [0.32, 0.68]) round(a, b, d.height + 9, 0.07, 0.26, 10, '#7a8785', 14); } break;
    case 'fridge': box(0, 0, 0, 1, 0.95, 1750, STEEL); box(0, 0.95, 20, 0.495, 0.05, 1710, '#d3d9d6'); box(0.505, 0.95, 20, 0.495, 0.05, 1710, '#d3d9d6'); break;
    case 'washer': box(0, 0, 0, 1, 0.97, 860, '#eceeec'); break;
    case 'wc': box(0, 0, 0, 1, 0.27, 760, SHEET); round(0.5, 0.62, 0, 0.7, 0.66, 380, SHEET); round(0.5, 0.62, 380, 0.94, 0.76, 40, SHEET); round(0.5, 0.64, 420, 0.62, 0.5, 2, '#b8c9cd'); break;
    case 'sink': box(0, 0, 300, 1, 1, 500, '#8fa098'); box(0, 0, 800, 1, 1, 50, SHEET); round(0.5, 0.55, 850, 0.66, 0.62, 2, '#b8d3d9'); box(0.47, 0.08, 850, 0.06, 0.09, 180, STEEL); break;
    case 'tub': box(0, 0, 0, 1, 1, 540, SHEET); round(0.5, 0.5, 540, 0.88, 0.76, 3, '#b8d8de', 32); break;
    case 'shower': box(0, 0, 0, 1, 1, 60, '#d6e0de'); round(0.5, 0.5, 60, 0.12, 0.12, 4, IRON); box(0.02, 0.02, 60, 0.04, 0.04, 2000, STEEL); round(0.18, 0.18, 2030, 0.24, 0.24, 25, STEEL); break;
    case 'desk': table(0, 0, 1, md(600), 750); box(0.28, md(120), 750, 0.44, md(40), 330, IRON); box(0.31, md(330), 750, 0.38, md(140), 20, SHEET); seat(0.5 - mm(240), 1 - md(500), mm(480), md(480), 'S', CLOTH); break;
    case 'execdesk': { const y = 0.36; table(0.03, y, 0.94, 0.33, 750, '#8a5a3c'); box(0.38, y + 0.06, 750, 0.24, 0.02, 330, IRON); seat(0.5 - mm(270), 0.02, mm(540), md(520), 'N', IRON); for (const x of [0.18, 0.56]) seat(x, 1 - md(520), mm(450), md(480), 'S', CLOTH); break; }
    case 'bench2': table(0, 0.26, 1, 0.48, 750); box(0, 0.49, 750, 1, 0.02, 380, CLOTH); for (const v of [0.36, 0.6]) box(0.32, v, 750, 0.36, 0.02, 320, IRON); seat(0.5 - mm(240), 0.02, mm(480), md(480), 'N', CLOTH); seat(0.5 - mm(240), 1 - md(500), mm(480), md(480), 'S', CLOTH); break;
    case 'front': case 'till': box(0, 0.62, 0, 1, 0.22, 1060, WOOD); box(0, 0.6, 1060, 1, 0.28, 40, '#efeae0'); box(0, 0.38, 700, 1, 0.24, 40, HONEY); seat(0.5 - mm(240), 0.04, mm(480), md(460), 'N', CLOTH); break;
    case 'seats': for (let k = 0; k < 3; k++) seat(k / 3 + 0.015, 0.05, 1 / 3 - 0.03, 0.9, 'N', CLOTH); break;
    case 'gondola': case 'wallshelf': case 'rack': case 'bookshelf': { const n = Math.max(3, Math.round(d.height / 400)), back = i.key === 'gondola' ? 0.48 : 0; box(0, back, 0, 1, 0.05, d.height, WOOD); for (const x of [0, 1 - mm(30)]) box(x, 0, 0, mm(30), 1, d.height, HONEY); for (let k = 0; k <= n; k++) box(0, 0, (k * (d.height - 30)) / n, 1, 1, 28, HONEY); for (let k = 0; k < n; k++) for (const [x, w, col] of [[0.06, 0.3, '#b8674b'], [0.4, 0.24, '#6f8f86'], [0.68, 0.22, '#d5b46e']] as const) if ((k + x * 10) % 2 < 1.6) box(x, 0.15, (k * (d.height - 30)) / n + 28, w, 0.6, (d.height / n) * 0.55, col); break; }
    case 'wardrobe': case 'crockery': case 'cabinet': { const n = Math.max(1, Math.round(i.w / 600)); box(0, 0, 0, 1, 0.94, d.height, WOOD); for (let k = 0; k < n; k++) box(k / n + 0.004, 0.94, 40, 1 / n - 0.008, 0.06, d.height - 60, HONEY); break; }
    case 'dresser': table(0, 0, 1, 1, 760); box(0.2, 0, 760, 0.6, 0.06, 900, '#bcd2d8'); break;
    case 'mandir': box(0, 0, 0, 1, 1, 700, WOOD); box(0.05, 0.05, 700, 0.9, 0.08, 800, HONEY); for (const x of [0.05, 0.89]) for (const y of [0.05, 0.85]) box(x, y, 700, 0.06, 0.1, 620, HONEY); box(0, 0, 1320, 1, 1, 60, WOOD); box(0.2, 0.2, 1380, 0.6, 0.6, 120, WOOD); break;
    case 'car': box(0, 0.02, 220, 1, 0.96, 560, '#7d9296'); box(0.07, 0.26, 780, 0.86, 0.5, 560, '#3d4c50'); box(0.1, 0.32, 1340, 0.8, 0.38, 40, '#9fb3b7'); for (const x of [0, 0.86]) for (const y of [0.13, 0.72]) box(x, y, 0, 0.14, 0.15, 620, '#2c3230'); break;
    case 'treadmill': box(0, 0, 0, 1, 1, 180, IRON); box(0.12, 0.05, 180, 0.76, 0.93, 12, '#23302f'); for (const x of [0, 0.93]) box(x, 0.03, 180, 0.07, 0.05, 1050, STEEL); box(0, 0.02, 1230, 1, 0.09, 60, IRON); break;
    case 'partition': box(0, 0, 0, 1, 1, Math.min(cut, d.height), '#8c9a95'); break;
    case 'lift': box(0, 0, 0, 1, 1, 20, STEEL); for (const [x, y, w, h] of [[0, 0, 1, 0.05], [0, 0, 0.05, 1], [0.95, 0, 0.05, 1]] as const) box(x, y, 0, w, h, Math.min(cut, 2300), STEEL); break;
    case 'stairs': { const n = Math.max(4, Math.round((i.h * 0.76) / 270)), rise = 165, land = 0.24; // Up on the left, round the landing at the back, and up on the right.
      for (let k = 0; k < n; k++) { const v = 1 - ((k + 1) * (1 - land)) / n; box(0, v, 0, 0.47, (1 - land) / n, Math.min(cut + 200, (k + 1) * rise), PALE); } const mid = (n + 1) * rise; if (mid < cut + 400) box(0, 0, mid - 150, 1, land, 150, PALE); else box(0, 0, 0, 1, land, Math.min(cut, mid), PALE);
      for (let k = 0; k < n; k++) { const z = mid + (k + 1) * rise; if (z > cut + 300) break; box(0.53, land + (k * (1 - land)) / n, z - 160, 0.47, (1 - land) / n, 160, PALE); } break; }
    case 'circle': round(0.5, 0.5, 0, 0.2, 0.2, 680, WOOD); round(0.5, 0.5, 680, 1, 1, 40, HONEY, 32); break;
    default: { // A block of one’s own: its outline as high as it says, with its lines on top.
      box(0, 0, 0, 1, 1, d.height || 720, PALE); let left = 260; for (const x of d.shapes) { const q = shapeAt(x, i); for (let k = 1; k < q.length && left > 0; k++, left--) { const e = unit(less(q[k], q[k - 1])), n = times(turn(e), 5); prism([add(q[k - 1], n), add(q[k], n), less(q[k], n), less(q[k - 1], n)], (d.height || 720), 2, IRON); } } }
  }
}

/** Triangles of a face, with the holes cut out of floors by joining them to the outline. */
export function triangles(f: Face): [Solid, Solid, Solid][] {
  let line = [...f.points]; const n = normal(line), flat = Math.abs(n[2]) > 0.7;
  if (line.length === 3) return [[line[0], line[1], line[2]]];
  if (line.length === 4 && !f.holes?.length && convex(line, flat)) return [[line[0], line[1], line[2]], [line[0], line[2], line[3]]];
  if (!flat) return line.slice(2).map((q, i) => [line[0], line[i + 1], q]);
  const sign = (q: Solid[]) => q.reduce((t, a, i) => { const b = q[(i + 1) % q.length]; return t + a[0] * b[1] - b[0] * a[1]; }, 0); if (sign(line) < 0) line.reverse();
  for (const h0 of f.holes ?? []) { const h = sign(h0) > 0 ? [...h0].reverse() : h0; let best = [0, 0, Infinity]; line.forEach((a, i) => h.forEach((b, j) => { const d = Math.hypot(a[0] - b[0], a[1] - b[1]); if (d < best[2]) best = [i, j, d]; })); const [i, j] = best; line = [...line.slice(0, i + 1), ...h.slice(j), ...h.slice(0, j + 1), ...line.slice(i)]; }
  const out: [Solid, Solid, Solid][] = [], left = line.map((q) => q); let guard = left.length * left.length;
  const c = (a: Solid, b: Solid, d: Solid) => (b[0] - a[0]) * (d[1] - a[1]) - (b[1] - a[1]) * (d[0] - a[0]);
  while (left.length > 3 && guard-- > 0) {
    let cut = -1; for (let i = 0; i < left.length; i++) { const a = left[(i + left.length - 1) % left.length], b = left[i], d = left[(i + 1) % left.length]; if (c(a, b, d) <= 1e-6) continue; if (left.some((q) => q !== a && q !== b && q !== d && !(near(q, a) || near(q, b) || near(q, d)) && c(a, b, q) >= 0 && c(b, d, q) >= 0 && c(d, a, q) >= 0)) continue; out.push([a, b, d]); cut = i; break; }
    if (cut < 0) { const i = left.findIndex((b, k) => Math.abs(c(left[(k + left.length - 1) % left.length], b, left[(k + 1) % left.length])) <= 1e-6); left.splice(Math.max(0, i), 1); continue; } left.splice(cut, 1);
  }
  if (left.length === 3) out.push([left[0], left[1], left[2]]); return out;
}
const near = (a: Solid, b: Solid) => Math.abs(a[0] - b[0]) < 0.01 && Math.abs(a[1] - b[1]) < 0.01;
function convex(q: Solid[], flat: boolean): boolean { if (!flat) return true; let s = 0; return q.every((a, i) => { const b = q[(i + 1) % q.length], c = q[(i + 2) % q.length], x = (b[0] - a[0]) * (c[1] - b[1]) - (b[1] - a[1]) * (c[0] - b[0]); if (Math.abs(x) < 1e-6) return true; if (!s) s = Math.sign(x); return Math.sign(x) === s; }); }
/** Which way a face looks, one long. */
export function normal(q: Solid[]): Solid { let x = 0, y = 0, z = 0; q.forEach((a, i) => { const b = q[(i + 1) % q.length]; x += (a[1] - b[1]) * (a[2] + b[2]); y += (a[2] - b[2]) * (a[0] + b[0]); z += (a[0] - b[0]) * (a[1] + b[1]); }); const l = Math.hypot(x, y, z) || 1; return [x / l, y / l, z / l]; }

/** One file that Blender, Windows 3D Viewer and most other programs open. In metres, with Y upwards. */
export function glb(faces: Face[]): Uint8Array {
  const tri = faces.flatMap((f) => triangles(f).map((t) => ({ t, color: f.color, glass: f.pattern === 'glass' }))).sort((a, b) => Number(a.glass) - Number(b.glass)), n = tri.length * 3, solids = tri.filter((t) => !t.glass).length * 3, data = new ArrayBuffer(n * 16), pos = new Float32Array(data, 0, n * 3), rgb = new Uint8Array(data, n * 12, n * 4), low = [Infinity, Infinity, Infinity], top = [-Infinity, -Infinity, -Infinity]; let k = 0;
  for (const { t, color, glass } of tri) { const col = [1, 3, 5].map((i) => Math.round(255 * (parseInt(color.slice(i, i + 2), 16) / 255) ** 2.2)); for (const q of t) { [q[0] / 1000, q[2] / 1000, q[1] / 1000].forEach((v, i) => { pos[k * 3 + i] = v; low[i] = Math.min(low[i], pos[k * 3 + i]); top[i] = Math.max(top[i], pos[k * 3 + i]); }); rgb.set([...col, glass ? 90 : 255], k * 4); k++; } }
  const acc = (from: number, count: number) => [{ bufferView: 0, byteOffset: from * 12, componentType: 5126, type: 'VEC3', count, min: low, max: top }, { bufferView: 1, byteOffset: from * 4, componentType: 5121, type: 'VEC4', count, normalized: true }], rough = { metallicFactor: 0, roughnessFactor: 0.85 }, prims = [{ attributes: { POSITION: 0, COLOR_0: 1 }, material: 0 }], accessors = acc(0, solids); if (n > solids) { accessors.push(...acc(solids, n - solids)); prims.push({ attributes: { POSITION: 2, COLOR_0: 3 }, material: 1 }); }
  const doc = { asset: { version: '2.0', generator: 'Roomwright' }, scene: 0, scenes: [{ nodes: [0] }], nodes: [{ mesh: 0, name: 'Plan' }], meshes: [{ primitives: prims }], materials: [{ doubleSided: true, pbrMetallicRoughness: rough }, { doubleSided: true, alphaMode: 'BLEND', pbrMetallicRoughness: rough }], buffers: [{ byteLength: data.byteLength }], bufferViews: [{ buffer: 0, byteLength: n * 12, target: 34962 }, { buffer: 0, byteOffset: n * 12, byteLength: n * 4, target: 34962 }], accessors };
  const text = new TextEncoder().encode(JSON.stringify(doc)), size = Math.ceil(text.length / 4) * 4, out = new Uint8Array(28 + size + data.byteLength), view = new DataView(out.buffer), put = (o: number, v: number) => view.setUint32(o, v, true);
  put(0, 0x46546c67); put(4, 2); put(8, out.length); put(12, size); put(16, 0x4e4f534a); out.fill(32, 20, 20 + size); out.set(text, 20); put(20 + size, data.byteLength); put(24 + size, 0x004e4942); out.set(new Uint8Array(data), 28 + size); return out;
}
