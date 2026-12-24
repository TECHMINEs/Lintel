import { PIECES, isPoint, pieceOf, shapeAt } from './catalogue.ts';
import type { Mark } from './draw.ts';
import { doorways } from './furnish.ts';
import { type Point, add, boxOf, corners, dot, far, heart, inside, less, onLine, times, turn, unit } from './geometry.ts';
import { type Item, type Plan, type Space, copy, newID, placeOf, spaces, wallOf } from './plan.ts';

/*
 * Lights, fans, switches and sockets. The points are pieces on the plan like furniture, but they are drawn, counted and handed over by themselves.
 * `usualPoints` puts a first arrangement into a room, to be moved and completed. Its numbers and heights are habits and no rule of any code: they stand in
 * docs/ROOMWRIGHT.md, and an electrician has to check the load, the circuits and the distances from water.
 */
/** The usual height of a point, in full quarters of a foot for whoever works in feet. */
export const usualUp = (key: string, feet = false): number | null => { const up = pieceOf(key).point?.up ?? null; return up === null ? null : inFeet(up, feet); };
const inFeet = (up: number, feet: boolean): number => (feet ? Math.round(up / 76.2) * 76.2 : up);
export const upOf = (i: Item, feet = false): number | null => i.up ?? usualUp(i.key, feet);

/** The points as marks. On paper small signs grow to `least` millimetres of the building, away from the wall that they stand at. `wires` shows which board switches which light. */
export function points(p: Plan, least = 0, wires = true, height: ((up: number) => string) | null = null): Mark[] {
  const all = p.items.filter(isPoint), out: Mark[] = []; if (!all.length) return out;
  const rooms = wires ? spaces(p) : [], big = (i: Item): Item => { const grow = Math.max(i.w, i.h), k = grow < 1000 && grow < least ? least / grow : 1; if (k === 1) return i; const r = (i.a * Math.PI) / 180, out1 = pieceOf(i.key).stands === 'wall' ? (i.h * (k - 1)) / 2 : 0; return { ...i, w: i.w * k, h: i.h * k, x: i.x - Math.sin(r) * out1, y: i.y + Math.cos(r) * out1 }; };
  if (wires) {
    const boards = all.filter((i) => i.key === 'e-switch'), home = new Map(all.map((i) => [i.id, rooms.find((s) => inside(i, s.line))]));
    // A room without a board of its own is switched from the one that stands nearest to its door.
    const seen = new Map<Space, Item | undefined>(), atDoor = (s: Space | undefined): Item | undefined => { if (!s) return undefined; if (!seen.has(s)) { const doors = p.openings.filter((o) => o.kind !== 'window' && s.walls.some((w) => w.id === o.wall)).flatMap((o) => placeOf(p, o)?.mid ?? []), near = boards.map((b) => ({ b, d: Math.min(...doors.map((q) => far(q, b))) })).sort((a, b) => a.d - b.d)[0]; seen.set(s, near && near.d < 2500 ? near.b : undefined); } return seen.get(s); };
    for (const i of all) {
      if (!PIECES[i.key].point!.lit) continue; const s = home.get(i.id), near = boards.filter((b) => home.get(b.id) === s).sort((a, b) => far(a, i) - far(b, i))[0] ?? atDoor(s); if (!near) continue;
      const from = big(near), to = big(i), d = less(to, from), long = far(from, to), stop = Math.min(0.9, Math.max(to.w, to.h) / 2 / (long || 1)), c = add(add(from, times(d, 0.5)), times(turn(d), 0.14)), line: Point[] = [];
      for (let k = 0; k <= 14; k++) { const t = (k / 14) * (1 - (i.key === 'e-fan' ? stop * 0.2 : stop)), u = 1 - t; line.push({ x: u * u * from.x + 2 * u * t * c.x + t * t * to.x, y: u * u * from.y + 2 * u * t * c.y + t * t * to.y }); }
      out.push({ t: 'line', points: line, as: 'wire' });
    }
  }
  for (const one of all) { const i = big(one), q = pieceOf(i.key); for (const s of q.shapes) out.push(s.tone === 'line' ? { t: 'line', points: shapeAt(s, i), as: 'point line', id: i.id } : { t: 'fill', points: shapeAt(s, i), as: `point ${s.tone}`, id: i.id }); if (q.point!.letters) out.push({ t: 'text', at: { x: i.x, y: i.y }, s: q.point!.letters, as: 'point', size: Math.min(i.h * 0.62, (i.w * 0.92) / (q.point!.letters.length * 0.66)), id: i.id });
    if (height && one.up !== undefined && Math.abs(one.up - (q.point!.up ?? 0)) > 45) { const r = (i.a * Math.PI) / 180, size = least * 0.52, off = i.h / 2 + size * 0.75; out.push({ t: 'text', at: { x: i.x - Math.sin(r) * off, y: i.y + Math.cos(r) * off }, s: height(one.up), as: 'high', size }); } }
  return out;
}

interface Spot { at: Point; n: Point; wall: string; /** Millimetres to the nearest edge of a door or an opening. */ clear: number; end: number }
class Room {
  readonly p: Plan; readonly s: Space; readonly items: Item[]; readonly places: Spot[] = []; readonly taken: Point[] = [];
  constructor(p: Plan, s: Space, feet: boolean) {
    this.p = p; this.s = s; this.feet = feet; const within = p.items.filter((i) => inside(i, s.line)); this.items = within.filter((i) => !isPoint(i)); this.taken.push(...within.filter(isPoint)); const c = s.clear, way = Math.sign(c.reduce((t, a, i) => { const b = c[(i + 1) % c.length]; return t + a.x * b.y - b.x * a.y; }, 0)) || 1, holes = p.openings.filter((o) => s.walls.some((w) => w.id === o.wall)).flatMap((o) => { const q = placeOf(p, o); return q ? [{ o, q }] : []; });
    c.forEach((a, i) => { const b = c[(i + 1) % c.length], long = far(a, b); if (long < 300) return; const u = unit(less(b, a)), n = times(turn(u), way), inward = inside(add(add(a, times(u, long / 2)), times(n, 30)), c) ? n : times(n, -1), wall = s.walls.map((w) => ({ w, d: onLine(add(a, times(u, long / 2)), w.from, w.to).away + Math.abs(dot(unit(less(w.to, w.from)), turn(u))) * 500 })).sort((x, y) => x.d - y.d)[0]?.w.id ?? ''; if (wallOf(p, wall)?.kind === 'none' || wallOf(p, wall)?.kind === 'rail') return;
      for (let t = 130; t <= long - 130; t += 60) { const at = add(a, times(u, t)); let clear = Infinity; this.hold.set(at, []); for (const { o, q } of holes) { const l = onLine(at, q.from, q.to); if (Math.abs(dot(less(at, q.mid), turn(q.along))) > q.thick) continue; const edge = Math.abs(dot(less(at, q.mid), q.along)) - o.w / 2; void l; if (o.kind === 'window') { if (edge < 130) this.hold.get(at)!.push([o.sill, o.sill + o.h]); } else clear = Math.min(clear, edge); } this.places.push({ at, n: inward, wall, clear, end: Math.min(t, long - t) }); } });
  }
  readonly feet: boolean; private readonly hold = new Map<Point, [number, number][]>();
  /** The best place on a wall: near what it is for, clear of doors and of windows at its height, and not on top of another point. */
  wall(key: string, near: (q: Spot) => number, up = pieceOf(key).point!.up ?? 0, name?: string): Item | null {
    const d = pieceOf(key), wide = d.w / 2; let best: Spot | null = null, least = Infinity;
    for (const q of this.places) { if (q.clear < Math.max(110, wide * 0.8) || q.end < Math.min(wide, 400) || this.hold.get(q.at)!.some(([a, b]) => up > a - 60 && up < b + 40)) continue; const crowd = this.taken.some((t) => far(t, q.at) < wide + 210) ? 4000 : 0, n = near(q) + crowd; if (n < least) { least = n; best = q; } }
    return best && least < 1e6 ? this.put(key, add(best.at, times(best.n, d.h / 2)), (Math.atan2(-best.n.x, best.n.y) * 180) / Math.PI, up === d.point!.up ? undefined : inFeet(up, this.feet), name, best.at) : null;
  }
  put(key: string, at: Point, a = 0, up?: number, name?: string, mark = at): Item { const d = pieceOf(key), i: Item = { id: newID(), key, name: name ?? d.name, x: Math.round(at.x), y: Math.round(at.y), w: d.w, h: d.h, a: ((Math.round(a) % 360) + 360) % 360, flip: false, ...(up === undefined ? {} : { up }) }; this.taken.push(mark); this.p.items.push(i); return i; }
  of(...keys: string[]): Item[] { return this.items.filter((i) => keys.includes(i.key)); }
}
const BED = ['king', 'queen', 'single'], COOL = ['living', 'bed', 'master', 'dining', 'study', 'open', 'cabin', 'meeting', 'reception', 'waiting', 'gym', 'media', 'consult', 'treat', 'servant', 'pharmacy', 'shop', 'room'], AIR = ['living', 'bed', 'master', 'study', 'cabin', 'meeting', 'open', 'media', 'consult', 'server', 'treat'], OPEN = ['balcony', 'sitout'], WET = ['bath', 'powder'], NONE = ['duct', 'lift', 'garden'];

/** A first arrangement for one room, or for all rooms that have no points yet. What is there already stays, unless it is to be replaced. */
export function usualPoints(before: Plan, only: string | null = null, replace = false, feet = false): { plan: Plan; put: number } {
  const p = copy(before), all = spaces(p), sides = new Map<string, number>(); for (const s of all) for (const w of new Set(s.walls.map((x) => x.id))) sides.set(w, (sides.get(w) ?? 0) + 1); const rim = [...sides].filter(([, n]) => n === 1).map(([id]) => id), outer = new Set(rim); let main = true;
  // A wall towards a balcony or a shaft leads outside as well.
  const airy = new Set([...rim, ...all.filter((s) => s.room && [...OPEN, ...NONE].includes(s.room.kind)).flatMap((s) => s.walls.map((w) => w.id))]);
  const gone = new Set<string>();
  const roomed = all.filter((s) => s.room && !NONE.includes(s.room.kind) && (!only || s.room.id === only) && (only || !s.room.lock));
  for (const s of roomed) { const mine = p.items.filter((i) => isPoint(i) && inside(i, s.line)); if (replace) for (const i of mine) { if (!i.lock) gone.add(i.id); } }
  p.items = p.items.filter((i) => !gone.has(i.id)); if (p.items.some((i) => i.key === 'e-db')) main = false; const kept = p.items.length, had = new Set(roomed.filter((s) => p.items.some((i) => isPoint(i) && inside(i, s.line))));
  for (const s of roomed) {
    if (had.has(s)) continue;
    const r = new Room(p, s, feet), kind = s.room!.kind, m2 = s.area / 1e6, b = boxOf(s.clear), square = s.area > b.w * b.h * 0.97 && !s.holes.length, mid = square ? { x: b.x + b.w / 2, y: b.y + b.h / 2 } : heart(s.clear, s.holes).at, wide = b.w >= b.h, to = (q: Point) => (x: Spot) => far(x.at, q), doors = p.openings.filter((o) => ['door', 'double', 'slide', 'gap'].includes(o.kind) && s.walls.some((w) => w.id === o.wall)).flatMap((o) => { const q = placeOf(p, o); return q ? [{ o, q, out: outer.has(o.wall) }] : []; });
    const door = doors.find((d) => d.out && ['door', 'double'].includes(d.o.kind) && !OPEN.includes(kind)) ?? doors.find((d) => d.o.kind === 'door') ?? doors[0], swing = doorways(p, s).filter((d) => d.o.kind === 'door' || d.o.kind === 'double').map((d) => d.zone), hidden = (x: Spot) => (swing.some((z) => [90, 260].some((d) => inside(add(x.at, times(x.n, d)), z))) ? 3000 : 0) + (r.items.some((i) => pieceOf(i.key).height > 1000 && inside(add(x.at, times(x.n, 160)), corners({ ...i, w: i.w + 120, h: i.h + 120 }))) ? 2500 : 0);
    // The board stands beside the door, on the side of the handle. That of a bathroom stands outside, in the room it is entered from.
    if (door && WET.includes(kind)) { const next = all.find((x) => x !== s && x.room && !WET.includes(x.room.kind) && x.walls.some((w) => w.id === door.o.wall) && x.walls.some((w) => w.id === door.o.wall && onLine(door.q.mid, w.from, w.to).away < 60)); if (next) { const n = new Room(p, next, feet); n.wall('e-switch', to(door.q.to)); } }
    else if (door) r.wall('e-switch', (x) => far(x.at, door.q.to) + hidden(x));
    if (door?.out && main && ['door', 'double'].includes(door.o.kind) && !OPEN.includes(kind)) { main = false; r.wall('e-db', (x) => far(x.at, door.q.mid) + hidden(x)); const out = times(turn(door.q.along), dot(less(mid, door.q.mid), turn(door.q.along)) > 0 ? -1 : 1), at = add(add(door.q.to, times(unit(less(door.q.to, door.q.from)), 260)), times(out, door.q.thick / 2 + 110)); if (!all.some((x) => inside(at, x.line))) r.put('e-bell', at, (Math.atan2(-out.x, out.y) * 180) / Math.PI); }
    // Light and air from above.
    const fan = COOL.includes(kind) && m2 > 5, lamp = (q: Point) => { if (inside(q, s.clear) && !s.holes.some((h) => inside(q, h))) r.put('e-light', q); }, along = (t: number, u = 0): Point => (wide ? { x: mid.x + t * b.w, y: mid.y + u * b.h } : { x: mid.x + u * b.w, y: mid.y + t * b.h }), slim = Math.min(b.w, b.h) < 1700;
    if (OPEN.includes(kind)) r.wall('e-wall', (x) => far(x.at, door?.q.mid ?? mid) + (x.clear < 250 ? 500 : 0));
    else if (kind === 'stair') lamp(mid);
    else if (fan) {
      const many = m2 > 26 ? Math.max(2, Math.round(Math.max(b.w, b.h) / 3600)) : 1; for (let i = 0; i < many; i++) { const q = many === 1 ? mid : along((i + 0.5) / many - 0.5); if (inside(q, s.clear)) r.put('e-fan', q); }
      if (m2 <= 12) { lamp(along(-0.34)); lamp(along(0.34)); } else for (const t of many === 1 ? [-0.32, 0.32] : Array.from({ length: many + 1 }, (_, i) => (i / many - 0.5) * 0.86)) { lamp(along(t, -0.27)); lamp(along(t, 0.27)); }
      if (!p.items.slice(kept).some((i) => i.key === 'e-light' && inside(i, s.line))) lamp({ x: mid.x + 850, y: mid.y });
    } else { const n = slim ? Math.max(1, Math.round(Math.max(b.w, b.h) / 2600)) : m2 > 12 ? 2 : 1; for (let i = 0; i < n; i++) lamp(n === 1 ? mid : along((i + 0.5) / n - 0.5)); if (n > 0 && !p.items.slice(kept).some((i) => i.key === 'e-light' && inside(i, s.line))) lamp(mid); }
    const front = (i: Item): Point => { const a = (i.a * Math.PI) / 180; return { x: -Math.sin(a), y: Math.cos(a) }; }, side = (i: Item): Point => { const a = (i.a * Math.PI) / 180; return { x: Math.cos(a), y: Math.sin(a) }; }, back = (i: Item, off: number): Point => add(add(i, times(front(i), -i.h / 2)), times(side(i), off)), outside = (x: Spot) => (airy.has(x.wall) ? 0 : 2500);
    // What stands in the room says where the sockets go.
    const bed = r.of(...BED)[0]; if (bed) { r.wall('e-6a', to(back(bed, bed.w / 2 + 260)), 600); if (bed.key !== 'single') r.wall('e-6a', to(back(bed, -bed.w / 2 - 260)), 600); }
    const tv = r.of('tv')[0]; if (tv || ((bed || ['living', 'media'].includes(kind)) && !WET.includes(kind))) { const at = tv ? back(tv, 0) : bed ? add(bed, times(front(bed), 5000)) : null; if (at) { const put = r.wall('e-tv', to(at)); if (put) r.wall('e-6a', to(put)); if (kind === 'living' || kind === 'media') r.wall('e-data', to(at)); } }
    for (const i of r.of('sofa', 'dresser')) r.wall('e-6a', to(back(i, i.w / 2 + 200)), i.key === 'dresser' ? 900 : undefined);
    for (const i of r.of('counter', 'worktop')) { r.wall('e-16a', to(back(i, -i.w / 4)), 1100); r.wall('e-16a', to(back(i, i.w / 4)), 1100); } for (const i of r.of('fridge', 'washer', 'treadmill')) r.wall('e-16a', to(back(i, 0)), i.key === 'treadmill' ? undefined : 600);
    for (const i of r.of('sink')) { r.wall('e-wall', to(back(i, 0))); r.wall('e-6a', (x) => far(x.at, back(i, i.w / 2 + 150)) + (r.of('shower', 'tub').some((q) => far(q, x.at) < Math.max(q.w, q.h) / 2 + 600) ? 3000 : 0), 1200); } for (const i of r.of('desk', 'cabinet', 'till', 'front', 'execdesk')) if (i.key !== 'cabinet') { const near = r.places.some((x) => far(x.at, i) < i.h / 2 + 900); if (near) { r.wall('e-6a', to(back(i, 160))); r.wall('e-data', to(back(i, -160))); } else r.put('e-floor', { x: i.x, y: i.y }); }
    for (const i of r.of('bench2', 'meet', 'meet8')) r.put('e-floor', { x: i.x, y: i.y });
    if (kind === 'kitchen' || WET.includes(kind)) { const hob = r.of('counter')[0]; r.wall('e-exhaust', (x) => (airy.has(x.wall) ? 0 : Infinity) + (hob ? far(x.at, back(hob, hob.w / 4)) : far(x.at, mid) * 0.2)); }
    if (kind === 'kitchen' && !r.of('counter', 'worktop').length) { r.wall('e-16a', (x) => -x.end, 1100); r.wall('e-16a', (x) => -x.end, 1100); } if (kind === 'bath') { const wash = r.of('shower', 'tub')[0]; r.wall('e-geyser', (x) => (wash ? far(x.at, wash) : -x.end)); }
    if (AIR.includes(kind)) r.wall('e-ac', (x) => outside(x) + (bed ? (far(x.at, back(bed, 0)) < 1400 ? 1500 : 0) : 0) - Math.min(x.end, 1400));
    // Nobody goes without a socket.
    if (![...WET, 'stair', 'store', 'entry', 'walk'].includes(kind)) { const have = p.items.slice(kept).filter((i) => ['e-6a', 'e-16a'].includes(i.key) && inside(i, s.line)).length, want = m2 > 18 ? 3 : m2 > 8 ? 2 : 1; for (let k = have; k < want; k++) r.wall('e-6a', (x) => -Math.min(...[...r.taken, ...r.items].map((q) => far(q, x.at)), 6000) + hidden(x)); }
  }
  // Where the way in leads over a balcony, the main board goes to the room that everybody passes.
  if (main && !only) { const s = ['entry', 'living', 'reception', 'open', 'shop'].flatMap((k) => roomed.filter((x) => x.room!.kind === k))[0] ?? [...roomed].sort((a, b) => b.area - a.area)[0], board = s && p.items.find((i) => i.key === 'e-switch' && inside(i, s.line)); if (s) new Room(p, s, feet).wall('e-db', (x) => (board ? far(x.at, board) : 0) - Math.min(x.clear, 1200)); }
  return { plan: p, put: p.items.length - kept };
}
