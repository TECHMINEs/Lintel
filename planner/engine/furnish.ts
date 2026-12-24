import { type Brief } from './brief.ts';
import { type Piece, PIECES, isPoint, pieceOf } from './catalogue.ts';
import { type Point, add, boxOf, corners, dot, far, heart, inside, less, onLine, overlap, times, toEdge, turn, unit } from './geometry.ts';
import { type Item, type Opening, type Plan, type Space, copy, newID, placeOf, spaces } from './plan.ts';

/*
 * Puts furniture into rooms the way it is used: a bed with room to get in from both sides, a sofa that looks at something, a wardrobe whose doors open,
 * nothing in the way of a door. What finds no good place is left out and named.
 */
export interface Furnished { plan: Plan; /** What there was no room for, room by room. */ out: { room: string; name: string }[] }

type Zone = Point[];
const rect = (at: Point, along: Point, w: number, from: number, to: number): Zone => { const n = turn(along), h = times(along, w / 2); return [add(less(at, h), times(n, from)), add(add(at, h), times(n, from)), add(add(at, h), times(n, to)), add(less(at, h), times(n, to))]; };

/** The floor in front of every opening of a room that has to stay free. */
export function doorways(p: Plan, s: Space): { zone: Zone; o: Opening; at: Point }[] {
  const out: { zone: Zone; o: Opening; at: Point }[] = [], ids = new Set(s.walls.map((w) => w.id));
  for (const o of p.openings) {
    if (!ids.has(o.wall) || o.kind === 'window') continue;
    const q = placeOf(p, o); if (!q) continue;
    const side = s.walls.filter((w) => w.id === o.wall).map((w) => turn(unit(less(w.to, w.from))));
    for (const n of side.slice(0, 1)) { const mine = dot(q.into, n) > 0, deep = o.kind === 'door' && mine ? o.w : o.kind === 'double' && mine ? o.w / 2 : o.kind === 'gap' ? 700 : 550, half = q.thick / 2; out.push({ zone: rect(q.mid, { x: n.y, y: -n.x }, o.w, half, half + deep), o, at: add(q.mid, times(n, half + deep / 2)) }); }
  }
  return out;
}
const windowsOf = (p: Plan, s: Space): { zone: Zone; at: Point; sill: number }[] => p.openings.filter((o) => o.kind === 'window' && s.walls.some((w) => w.id === o.wall)).flatMap((o) => { const q = placeOf(p, o); if (!q) return []; const w = s.walls.find((x) => x.id === o.wall)!, n = turn(unit(less(w.to, w.from))); return [{ zone: rect(q.mid, { x: n.y, y: -n.x }, o.w, q.thick / 2, q.thick / 2 + 250), at: q.mid, sill: o.sill }]; });

/** Whether a shape lies in the room with every corner and every side. */
export function within(shape: Zone, s: Space, slack = 6): boolean {
  return shape.every((q, i) => { const m = { x: (q.x + shape[(i + 1) % shape.length].x) / 2, y: (q.y + shape[(i + 1) % shape.length].y) / 2 }; return [q, m].every((x) => inside(x, s.clear) || toEdge(x, s.clear) <= slack); }) && !s.holes.some((h) => h.some((q) => inside(q, shape)) || shape.some((q) => inside(q, h))) && s.clear.every((q) => !inside(q, shape) || toEdge(q, shape) <= slack);
}
/** The floor in front of a piece that is needed to use it. */
export function frontOf(i: Pick<Item, 'x' | 'y' | 'w' | 'h' | 'a'>, deep: number): Zone {
  const r = (i.a * Math.PI) / 180, down = { x: -Math.sin(r), y: Math.cos(r) }, along = { x: Math.cos(r), y: Math.sin(r) };
  return rect(add(i, times(down, i.h / 2)), along, i.w, 0, deep).map((q) => q);
}

/** Walks through a room on a net of ten centimetres, as somebody 60 cm wide. True when a door can’t be reached from another. */
export function blocked(p: Plan, s: Space, bodies: Point[][]): boolean {
  const doors = doorways(p, s); if (doors.length < 2 || s.area > 4e8) return false;
  const b = boxOf(s.clear), step = 100, W = Math.ceil(b.w / step) + 1, H = Math.ceil(b.h / step) + 1, free = new Uint8Array(W * H), near = 290;
  const lines = [...s.clear.map((q, i): [Point, Point] => [q, s.clear[(i + 1) % s.clear.length]]), ...bodies.flatMap((x) => x.map((q, i): [Point, Point] => [q, x[(i + 1) % x.length]]))];
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) { const q = { x: b.x + x * step, y: b.y + y * step }; if (!inside(q, s.clear) || bodies.some((z) => inside(q, z))) continue; const doorway = doors.some((d) => inside(q, d.zone)); if (doorway || lines.every(([u, v]) => { const d = less(v, u), n = dot(d, d) || 1, t = Math.max(0, Math.min(1, dot(less(q, u), d) / n)); return Math.hypot(u.x + d.x * t - q.x, u.y + d.y * t - q.y) >= near; })) free[y * W + x] = 1; }
  const at = (q: Point) => { const x = Math.round((q.x - b.x) / step), y = Math.round((q.y - b.y) / step); return x >= 0 && y >= 0 && x < W && y < H ? y * W + x : -1; }, start = at(doors[0].at); if (start < 0 || !free[start]) return false;
  const seen = new Uint8Array(W * H), line = [start]; seen[start] = 1; for (let i = 0; i < line.length; i++) for (const d of [1, -1, W, -W]) { const n = line[i] + d; if (n >= 0 && n < W * H && free[n] && !seen[n] && (Math.abs(d) === W || Math.floor(n / W) === Math.floor(line[i] / W))) { seen[n] = 1; line.push(n); } }
  return doors.slice(1).some((d) => { const i = at(d.at); return i >= 0 && free[i] && !seen[i]; });
}

interface Try { x: number; y: number; w: number; h: number; a: number; score: number }
class Room {
  readonly p: Plan; readonly s: Space; readonly doors: ReturnType<typeof doorways>; readonly windows: ReturnType<typeof windowsOf>; readonly mine: Item[] = []; readonly kept: Item[]; readonly need: Zone[] = []; readonly out: string[] = [];
  constructor(p: Plan, s: Space) { this.p = p; this.s = s; this.doors = doorways(p, s); this.windows = windowsOf(p, s); this.kept = p.items.filter((i) => !isPoint(i) && inside(i, s.line)); for (const i of this.kept) { const q = pieceOf(i.key); if (q.front) this.need.push(frontOf(i, q.front)); } }
  get area(): number { return this.s.area / 1e6; }
  get size(): { w: number; h: number } { const b = boxOf(this.s.clear); return { w: b.w, h: b.h }; }
  /** Whether it may stand there, and how good the place is apart from what the caller wants. */
  can(t: Omit<Try, 'score'>, q: Piece, loose = false): number | null {
    const body = corners(t);
    if (!within(body, this.s)) return null;
    if (this.doors.some((d) => overlap(body, d.zone, 10))) return null;
    for (const i of [...this.kept, ...this.mine]) if (overlap(body, corners(i), 5)) return null;
    let bad = 0;
    if (!loose) for (const n of this.need) if (overlap(body, n, 40)) return null;
    if (q.front) { const f = frontOf(t, q.front); if (!within(f, this.s, 60)) bad += 3; for (const i of [...this.kept, ...this.mine]) if (overlap(f, corners(i), 60)) { if (loose) bad += 2; else return null; } }
    if (q.height > 1000) for (const w of this.windows) if (overlap(body, w.zone, 30)) bad += 4;
    return bad;
  }
  put(key: string, t: Omit<Try, 'score'>, name?: string): Item { const q = pieceOf(key), i: Item = { id: newID(), key, name: name ?? q.name, x: Math.round(t.x), y: Math.round(t.y), w: Math.round(t.w), h: Math.round(t.h), a: ((Math.round(t.a) % 360) + 360) % 360, flip: false }; this.mine.push(i); this.p.items.push(i); if (q.front && !['chair', 'coffee'].includes(key)) this.need.push(frontOf(i, Math.min(q.front, 600))); return i; }
  /** Every place along the walls, with the back to the wall. */
  *along(w: number, h: number): Generator<Omit<Try, 'score'> & { wall: number; from: number; to: number }> {
    const c = this.s.clear;
    for (let k = 0; k < c.length; k++) {
      const a = c[k], b = c[(k + 1) % c.length], whole = far(a, b); if (whole < w - 4) continue;
      const d = unit(less(b, a)), n = turn(d), angle = (Math.atan2(d.y, d.x) * 180) / Math.PI, room = whole - w, steps = Math.max(1, Math.min(24, Math.round(room / 100)));
      for (let i = 0; i <= steps; i++) { const t = w / 2 + (room * i) / steps, m = add(add(a, times(d, t)), times(n, h / 2 + 4)); yield { x: m.x, y: m.y, w, h, a: angle, wall: k, from: t - w / 2, to: whole - t - w / 2 }; }
    }
  }
  /** The best place at a wall. `like` gives points off for what the caller doesn’t want. */
  wall(key: string, like: (t: { x: number; y: number; w: number; h: number; a: number; from: number; to: number; wall: number }) => number, more: { w?: number; loose?: boolean; name?: string; quiet?: boolean } = {}): Item | null {
    const q = PIECES[key]; let best: { t: Omit<Try, 'score'>; s: number } | null = null;
    for (const t of this.along(more.w ?? q.w, q.h)) { const ok = this.can(t, q, more.loose); if (ok === null) continue; const s = ok + like(t); if (!best || s < best.s - 1e-9) best = { t, s }; }
    if (best && best.s < 90) return this.put(key, best.t, more.name);
    if (!more.loose) return this.wall(key, like, { ...more, loose: true });
    if (!more.quiet) this.out.push(more.name ?? q.name); return null;
  }
  /** The best free-standing place, found on a net over the room. */
  free(key: string, like: (t: Omit<Try, 'score'>) => number, more: { turns?: number[]; quiet?: boolean; name?: string; away?: number } = {}): Item | null {
    const q = PIECES[key], b = boxOf(this.s.clear); let best: { t: Omit<Try, 'score'>; s: number } | null = null; const step = Math.max(100, Math.max(b.w, b.h) / 40);
    for (const a of more.turns ?? [0, 90]) for (let x = b.x; x <= b.x + b.w; x += step) for (let y = b.y; y <= b.y + b.h; y += step) { const t = { x, y, w: q.w, h: q.h, a }, ok = this.can(t, q); if (ok === null) continue; const s = ok + like(t); if (!best || s < best.s - 1e-9) best = { t, s }; }
    if (best && best.s < 90) return this.put(key, best.t, more.name); if (!more.quiet) this.out.push(more.name ?? q.name); return null;
  }
  /** How far a place is from the nearest door, which most things like to be. */
  door(t: Point): number { return Math.min(9000, ...this.doors.map((d) => far(d.at, t))); }
  light(t: Point): number { return Math.min(9000, ...this.windows.map((d) => far(d.at, t))); }
}

const corner = (t: { from: number; to: number }): number => Math.min(t.from, t.to) / 700;
/** What usually stands in a room of this kind. */
const FILL: Record<string, (r: Room, wish: { seats?: number; keys: string[] }) => void> = {
  bed(r, w) { bedroom(r, w.keys.find((k) => ['king', 'queen', 'single'].includes(k)) ?? (r.area > 15 ? 'king' : 'queen')); },
  master(r, w) { bedroom(r, w.keys.find((k) => ['king', 'queen', 'single'].includes(k)) ?? 'king'); },
  servant(r) { r.wall('single', (t) => corner(t) - r.door(t) / 9000); r.wall('cabinet', (t) => corner(t), { name: 'Cupboard', quiet: true }); },
  living(r) {
    const sofa = r.wall(r.area < 11 ? 'sofa2' : 'sofa', (t) => { const f = frontOf(t, 2600), open = within(f, r.s, 200) ? 0 : 3; return open + Math.abs(t.from - t.to) / 2600 - Math.min(r.door(t), 3000) / 3000; }, { quiet: true }) ?? r.free('sofa2', (t) => { const f = frontOf(t, 2300); return (within(f, r.s, 200) ? 0 : 4) - Math.min(r.door(t), 2500) / 2500; }, { turns: [0, 90, 180, 270], quiet: true }); if (!sofa) { r.out.push('Sofa'); return; }
    const ra = (sofa.a * Math.PI) / 180, down = { x: -Math.sin(ra), y: Math.cos(ra) };
    const tv = r.wall('tv', (t) => { const d = less(t, sofa), ahead = dot(d, down), aside = Math.abs(d.x * down.y - d.y * down.x), facing = Math.abs(((t.a - sofa.a + 540) % 360) - 0) < 5 || Math.abs(Math.abs(t.a - sofa.a) - 180) < 5; return (facing ? 0 : 60) + aside / 500 + (ahead < 1900 ? 40 : 0) + Math.max(0, ahead - 4200) / 1500; }, { quiet: true, loose: true }); void tv;
    const c = add(sofa, times(down, sofa.h / 2 + 400 + 280)), t = { x: c.x, y: c.y, w: 1080, h: 560, a: sofa.a }; if (r.can(t, PIECES.coffee, true) !== null) r.put('coffee', t);
    if (r.area > 15) for (const s of [-1, 1]) { const along = { x: Math.cos(ra), y: Math.sin(ra) }, m = add(add(sofa, times(down, 1150)), times(along, s * (sofa.w / 2 + 350))), q = { x: m.x, y: m.y, w: 810, h: 800, a: sofa.a + (s < 0 ? -90 : 90) }; if (r.can(q, { ...PIECES.chair, front: 0 }, true) !== null) { r.put('chair', q); break; } }
    if (r.area > 12) r.wall('plant', (q) => corner(q) * 3 + r.light(q) / 6000, { quiet: true });
  },
  dining(r, w) { const n = w.seats ?? (r.area > 13 ? 8 : r.area > 9 ? 6 : 4), m = heart(r.s.clear).at; for (const k of n > 6 ? ['dining8', 'dining6', 'dining'] : n > 4 ? ['dining6', 'dining'] : ['dining']) if (r.free(k, (t) => far(t, m) / 1000, { quiet: true })) break; if (!r.mine.length) r.wall('diningwall', (t) => far(t, m) / 1000); r.wall('crockery', (t) => corner(t), { quiet: true }); },
  kitchen(r) { kitchen(r); },
  pantry(r) { kitchen(r, true); if (r.area > 7) r.free('round', (t) => -toEdge(t, r.s.clear) / 2000, { quiet: true }); },
  bath(r) { bathroom(r); }, powder(r) { r.wall('wc', (t) => 2 - Math.min(r.door(t), 2500) / 1500 + corner(t) / 3); r.wall('sink', (t) => corner(t) / 2 + r.door(t) / 5000); },
  study(r) { r.wall('desk', (t) => r.light(t) / 2500 + corner(t) / 3); r.wall('bookshelf', (t) => corner(t), { quiet: true }); if (r.area > 9) r.wall('sofa2', (t) => corner(t) + (r.door(t) < 1200 ? 1 : 0), { quiet: true }); },
  utility(r) { r.wall('washer', (t) => corner(t)); r.wall('worktop', (t) => corner(t), { w: 1200, name: 'Wash place', quiet: true }); },
  store(r) { for (let i = 0; i < Math.min(6, Math.max(1, Math.floor(r.area / 1.8))); i++) if (!r.wall('rack', (t) => corner(t), { w: 1000, quiet: i > 0 })) break; },
  dress(r) { for (let i = 0; i < 2; i++) r.wall('wardrobe', (t) => corner(t), { quiet: i > 0 }); r.wall('dresser', (t) => r.light(t) / 4000, { quiet: true }); },
  pooja(r) { r.wall('mandir', (t) => Math.abs(t.from - t.to) / 800 - r.door(t) / 5000); },
  balcony(r) { r.wall('plant', (t) => corner(t), { quiet: true }); if (r.area > 4) r.free('chair', (t) => -toEdge(t, r.s.clear) / 4000 + 1 / (1 + r.door(t)), { quiet: true, turns: [0, 90, 180, 270] }); },
  sitout(r) { r.wall('swing', (t) => Math.abs(t.from - t.to) / 2000, { quiet: true, loose: true }); r.wall('plant', (t) => corner(t), { quiet: true }); },
  entry(r) { r.wall('cabinet', (t) => corner(t), { name: 'Shoe rack', quiet: true }); }, garage(r) { r.free('car', (t) => far(t, heart(r.s.clear).at) / 1000); }, gym(r) { for (let i = 0; i < 3; i++) r.free('treadmill', (t) => r.light(t) / 3000, { quiet: i > 0 }); },
  media(r) { FILL.living(r, { keys: [] }); },
  // Offices, shops and clinics.
  open(r, w) { workplaces(r, w.seats ?? Math.max(2, Math.floor(r.area / 4.5))); r.wall('cabinet', (t) => corner(t), { quiet: true }); r.wall('plant', (t) => corner(t), { quiet: true }); },
  cabin(r) { if (!r.free('execdesk', (t) => r.light(t) / 4000 - r.door(t) / 4000, { turns: [0, 90, 180, 270], quiet: true })) r.wall('desk', (t) => r.light(t) / 3000); r.wall('cabinet', (t) => corner(t), { quiet: true }); if (r.area > 14) r.wall('sofa2', (t) => corner(t), { quiet: true }); },
  meeting(r, w) { const m = heart(r.s.clear).at; for (const k of (w.seats ?? (r.area > 18 ? 10 : 6)) > 6 ? ['meet8', 'meet', 'dining'] : ['meet', 'dining']) if (r.free(k, (t) => far(t, m) / 800, { quiet: k !== 'dining' })) break; },
  reception(r) { r.free('front', (t) => { const f = frontOf(t, 1200), d = r.doors[0]; void f; const ra = (t.a * Math.PI) / 180, down = { x: -Math.sin(ra), y: Math.cos(ra) }; return d ? 2 - dot(unit(less(d.at, t)), down) * 2 - Math.min(far(d.at, t), 3000) / 3000 : 0; }, { turns: [0, 90, 180, 270] }); r.wall('seats', (t) => corner(t) / 2 + r.door(t) / 8000, { quiet: true }); r.wall('plant', (t) => corner(t), { quiet: true }); },
  waiting(r, w) { const n = Math.ceil((w.seats ?? Math.max(3, Math.floor(r.area / 2))) / 3); for (let i = 0; i < Math.min(n, 8); i++) if (!r.wall('seats', (t) => corner(t) / 4, { quiet: i >= n - 1 && !w.seats })) break; r.wall('plant', (t) => corner(t), { quiet: true }); },
  consult(r) { if (!r.free('execdesk', (t) => r.light(t) / 5000 - r.door(t) / 5000, { turns: [0, 90, 180, 270], quiet: true })) r.wall('desk', () => 0); r.wall('couch', (t) => corner(t)); r.wall('cabinet', (t) => corner(t), { quiet: true }); },
  treat(r) { r.wall('couch', (t) => 1 - Math.min(t.from, t.to) / 2000); r.wall('sink', (t) => corner(t)); r.wall('cabinet', (t) => corner(t), { quiet: true }); },
  pharmacy(r) { r.wall('till', (t) => r.door(t) / 2000, { quiet: true, name: 'Counter' }); for (let i = 0; i < 5; i++) if (!r.wall('rack', (t) => corner(t), { quiet: i > 0 })) break; }, lab(r) { r.wall('worktop', (t) => r.light(t) / 4000, { name: 'Work bench' }); r.wall('sink', (t) => corner(t), { quiet: true }); r.wall('fridge', (t) => corner(t), { quiet: true }); },
  server(r) { for (let i = 0; i < 3; i++) if (!r.wall('cabinet', (t) => corner(t), { name: 'Server rack', quiet: i > 0 })) break; }, billing(r) { if (!r.free('till', (t) => far(t, heart(r.s.clear).at) / 900, { turns: [0, 90, 180, 270], quiet: true })) r.wall('till', () => 0); },
  trial(r) { r.wall('chair', (t) => corner(t), { name: 'Seat', quiet: true }); },
  shop(r) { for (let i = 0; i < 14; i++) if (!r.wall('wallshelf', (t) => corner(t) + (r.light(t) < 900 ? 4 : 0), { quiet: i > 0 })) break; for (let i = 0; i < Math.floor(r.area / 9); i++) if (!r.free('gondola', (t) => -Math.min(1600, toEdge(t, r.s.clear)) / 1600, { quiet: true })) break; },
};

function bedroom(r: Room, size: string): void {
  const bed = [size, 'queen', 'single'].filter((k, i, all) => all.indexOf(k) === i && PIECES[k].w <= PIECES[size].w);
  let at: Item | null = null;
  // Room on both sides, away from the door, and the head not under a window.
  for (const k of bed) { at = r.wall(k, (t) => { const side = Math.min(t.from, t.to), both = k === 'single' ? 0 : side >= 600 ? 0 : side >= 450 ? 1.5 : 6, below = r.windows.some((w) => overlap(corners(t), w.zone, 60)) ? 1.6 : 0; return both + below + Math.abs(t.from - t.to) / 3500 - Math.min(r.door(t), 3500) / 3500; }, { quiet: k !== bed.at(-1) }); if (at) break; }
  if (at && at.key !== 'single') { const ra = (at.a * Math.PI) / 180, along = { x: Math.cos(ra), y: Math.sin(ra) }, up = { x: Math.sin(ra), y: -Math.cos(ra) }; for (const s of [-1, 1]) { const m = add(add(at, times(along, s * (at.w / 2 + 225 + 30))), times(up, at.h / 2 - 215)), t = { x: m.x, y: m.y, w: 450, h: 430, a: at.a }; if (r.can(t, PIECES.side, true) !== null) r.put('side', t); } }
  const wide = r.area > 14 ? 2400 : r.area > 10 ? 1800 : 1200; if (!r.wall('wardrobe', (t) => corner(t) * 2 + (r.windows.some((w) => overlap(corners(t), w.zone, 30)) ? 6 : 0), { w: wide, quiet: true })) r.wall('wardrobe', (t) => corner(t), { w: 1200 });
  if (r.area > 13) r.wall('dresser', (t) => r.light(t) / 5000 + corner(t) / 4, { quiet: true });
}
function kitchen(r: Room, small = false): void {
  // Along the longest wall that no door cuts, with the sink and the hob, and round the corner if there is room.
  let done: Item | null = null;
  for (const w of small ? [1800, 1500] : [3600, 3000, 2700, 2400, 2100, 1800]) { done = r.wall('counter', (t) => Math.min(t.from, t.to) / 500 + r.light(t) / 6000, { w, quiet: w > (small ? 1500 : 1800) }); if (done) break; }
  const ra = done ? (done.a * Math.PI) / 180 : 0, along = { x: Math.cos(ra), y: Math.sin(ra) };
  r.wall('fridge', (t) => (done ? Math.abs(far(t, done) - done.w / 2 - 500) / 1500 : 0) + corner(t) / 3);
  if (!small && r.area > 7) for (const w of [2100, 1500, 1200, 900]) if (r.wall('worktop', (t) => { const across = done ? Math.abs(dot({ x: Math.cos((t.a * Math.PI) / 180), y: Math.sin((t.a * Math.PI) / 180) }, along)) : 0; return (across < 0.1 ? 0 : 2) + (done ? far(t, done) / 4000 : 0); }, { w, quiet: true })) break;
  if (r.area > 16) r.free('island', (t) => -toEdge(t, r.s.clear) / 1500, { quiet: true });
}
function bathroom(r: Room): void {
  if (r.area > 7.5) r.wall('tub', (t) => corner(t) - r.door(t) / 5000, { quiet: true });
  r.wall('shower', (t) => corner(t) * 3 - Math.min(r.door(t), 4000) / 1800); r.wall('wc', (t) => { const side = Math.min(t.from, t.to); return (side < 150 ? 0.6 : 0) - r.door(t) / 9000 + side / 4000; }); r.wall('sink', (t) => r.door(t) / 4500 + corner(t) / 3);
}
/** Rows of desks, two and two, with ways between them. */
function workplaces(r: Room, seats: number): void {
  const q = PIECES.bench2, b = boxOf(r.s.clear); let best: { at: { x: number; y: number; a: number }[]; s: number } | null = null; const want = Math.ceil(seats / 2);
  for (const a of [0, 90]) {
    const w = a ? q.h : q.w, h = a ? q.w : q.h;
    // Desks may stand side by side. Behind the chairs there is a way.
    for (const [gx, gy] of a ? [[250, 0], [500, 0]] : [[0, 250], [0, 500]]) for (const [ox, oy] of [[900, 900], [1200, 900], [900, 1200], [700, 700]]) {
      const at: { x: number; y: number; a: number }[] = []; let run = 0;
      for (let y = b.y + oy + h / 2; y <= b.y + b.h - 600 - h / 2; y += h + gy) for (let x = b.x + ox + w / 2, k = 0; x <= b.x + b.w - 600 - w / 2; x += w + gx, k++) { run++; const aisle = !a ? Math.floor(k / 4) * 1000 : 0, t = { x: x + aisle, y, w: q.w, h: q.h, a }; if (r.can(t, { ...q, front: 0 }) !== null) at.push({ x: t.x, y: t.y, a }); }
      void run; const n = Math.min(at.length, want), s = n * 10 - at.length * 0.01; if (!best || s > best.s) best = { at: at.slice(0, want), s };
    }
  }
  for (const t of best?.at ?? []) r.put('bench2', { ...t, w: q.w, h: q.h });
  const got = (best?.at.length ?? 0) * 2; if (got < seats) { for (let i = got; i < seats; i++) if (!r.wall('desk', (t) => r.light(t) / 5000 + corner(t) / 6, { quiet: true })) { r.out.push(`${seats - i} of ${seats} workstations`); break; } }
}

const SMALLER: Record<string, string> = { dining8: 'dining6', dining6: 'dining', dining: 'diningwall', meet8: 'meet', king: 'queen', sofa: 'sofa2' };
/** Nobody gets through any more: something smaller takes the place of the last piece, or that piece goes, and is named. */
function clearWay(r: Room): void {
  const stuck = () => blocked(r.p, r.s, [...r.kept, ...r.mine].map((i) => corners(i)));
  const drop = (i: Item) => { r.p.items.splice(r.p.items.indexOf(i), 1); r.mine.splice(r.mine.indexOf(i), 1); }, back = (i: Item) => { r.p.items.push(i); r.mine.push(i); };
  for (let round = 0; round < 6 && stuck(); round++) {
    const less_ = [...r.mine].reverse().find((i) => { drop(i); const free = !stuck(); back(i); return free; }) ?? r.mine.at(-1);
    if (!less_) return;
    drop(less_);
    let key: string | undefined = less_.key, again: Item | null = null;
    while ((key = SMALLER[key!])) { again = PIECES[key].stands === 'free' ? r.free(key, (t) => far(t, less_) / 1000, { quiet: true }) : r.wall(key, (t) => far(t, less_) / 1000, { quiet: true }); if (again && !stuck()) break; if (again) drop(again); again = null; }
    if (!again) r.out.push(less_.name);
  }
}

/** Furnishes one room, or all of them. What stands there already stays, unless it is to be replaced. */
export function furnish(before: Plan, brief: Brief | null, only: string | null = null, replace = false): Furnished {
  const p = copy(before), out: Furnished['out'] = [];
  for (const s of spaces(p)) {
    if (!s.room || (only && s.room.id !== only) || (!only && s.room.lock)) continue;
    if (replace) p.items = p.items.filter((i) => i.lock || isPoint(i) || !inside(i, s.line) || ['stairs', 'lift'].includes(i.key));
    else if (!only && p.items.some((i) => inside(i, s.line) && !isPoint(i) && !['stairs', 'lift'].includes(i.key))) continue;
    const fill = FILL[s.room.kind]; if (!fill || brief?.bare) continue;
    const r = new Room(p, s), wish = brief?.rooms.find((w) => w.name === s.room!.name), keys = (brief?.furniture ?? []).map((f) => f.words);
    fill(r, { seats: wish?.seats, keys }); clearWay(r); for (const n of r.out) out.push({ room: s.room.name, name: n });
  }
  // What was asked for by name and isn’t there yet goes to the room where it belongs.
  if (brief && !brief.bare) for (const f of brief.furniture) {
    const key = PIECES[f.words] ? f.words : f.words === 'bed' ? 'queen' : null; if (!key) continue; const q = PIECES[key], have = p.items.filter((i) => i.key === key || (f.words === 'bed' && ['king', 'queen', 'single'].includes(i.key)) || (f.words === 'dining' && i.key.startsWith('dining')) || (f.words === 'counter' && i.key === 'worktop')).length;
    for (let n = have; n < f.count; n++) { const homes: Record<string, string[]> = { Bedroom: ['master', 'bed', 'servant'], Living: ['living', 'study', 'sitout', 'reception'], Dining: ['dining', 'living'], Kitchen: ['kitchen', 'utility', 'pantry'], Bathroom: ['bath'], Office: ['study', 'cabin', 'open', 'bed'], Other: ['garage', 'sitout', 'living'] }; let put = false; for (const s of spaces(p).filter((x) => x.room && (!only || x.room.id === only)).sort((x, y) => (homes[q.group] ?? []).indexOf(y.room!.kind) - (homes[q.group] ?? []).indexOf(x.room!.kind))) { if (!only && !(homes[q.group] ?? []).includes(s.room!.kind)) continue; const r = new Room(p, s); if (q.stands === 'free' ? r.free(key, (t) => -toEdge(t, s.clear) / 3000, { quiet: true }) : r.wall(key, (t) => corner(t), { quiet: true })) { put = true; break; } } if (!put) out.push({ room: only ? p.rooms.find((x) => x.id === only)?.name ?? '' : 'The plan', name: q.name }); }
  }
  return { plan: p, out };
}
export { onLine };
