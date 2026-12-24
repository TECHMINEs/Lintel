import { type Box, type Point, NEAR, add, area, between, boxOf, clamp, cross, crossing, dot, far, heart, inside, less, long, meet, onLine, toEdge, same, times, turn, unit } from './geometry.ts';

/*
 * A plan is made of walls. A wall runs from one corner to another along its middle line, and has a thickness. Rooms aren't stored as shapes: they are
 * whatever the walls enclose, and only their name, use and floor are kept, with a point inside that says which space is meant. So a room can have any
 * number of corners, and moving a wall can never leave a gap between a room and its wall.
 */
export interface Corner extends Point { id: string }
export type WallKind = 'outer' | 'inner' | 'rail' | 'none';
export interface Wall { id: string; a: string; b: string; thick: number; kind: WallKind }
export type OpeningKind = 'door' | 'double' | 'slide' | 'window' | 'gap';
/** `at` is how far the middle of the opening lies from corner a, in millimetres. */
export interface Opening { id: string; kind: OpeningKind; wall: string; at: number; w: number; h: number; sill: number; flip: boolean; swing: boolean }
export interface Room { id: string; kind: string; name: string; at: Point; finish?: string; lock?: boolean; note?: string }
export interface Item { id: string; key: string; name: string; x: number; y: number; w: number; h: number; a: number; flip: boolean; lock?: boolean; /** Millimetres above the floor, for a point that isn’t at its usual height. */ up?: number }
export interface Column { id: string; x: number; y: number; w: number; h: number; round: boolean; kind: 'column' | 'duct' }
export interface Plan { corners: Corner[]; walls: Wall[]; openings: Opening[]; rooms: Room[]; items: Item[]; columns: Column[] }

/** A space that walls go round. `line` follows the middle of the walls, and `clear` is what is left between them. */
export interface Space { room: Room | null; line: Point[]; clear: Point[]; holes: Point[][]; walls: { id: string; from: Point; to: Point; forward: boolean }[]; area: number; gross: number; heart: Point }

export const emptyPlan = (): Plan => ({ corners: [], walls: [], openings: [], rooms: [], items: [], columns: [] });
export const THICK: Record<WallKind, number> = { outer: 230, inner: 115, rail: 100, none: 0 };

let made = 0;
export const newID = (): string => `r${Date.now().toString(36)}${(++made).toString(36)}${Math.floor(Math.random() * 1296).toString(36)}`;
export const copy = <T>(x: T): T => structuredClone(x);

const cornerOf = (p: Plan, id: string): Corner => { const c = p.corners.find((x) => x.id === id); if (!c) throw new Error(`The plan has no corner ${id}`); return c; };
export const ends = (p: Plan, w: Wall): [Corner, Corner] => [cornerOf(p, w.a), cornerOf(p, w.b)];
export const lengthOf = (p: Plan, w: Wall): number => far(...ends(p, w));
export const wallOf = (p: Plan, id: string): Wall | undefined => p.walls.find((w) => w.id === id);

/** The corner at this place, a new one if there is none yet. */
export function cornerAt(p: Plan, at: Point, within = NEAR): Corner {
  const had = p.corners.find((c) => same(c, at, within));
  if (had) return had;
  const c = { id: newID(), x: at.x, y: at.y };
  p.corners.push(c);
  return c;
}

/** Cuts a wall in two at a corner that lies on it. Its doors and windows go to the piece on which they stand. */
function cut(p: Plan, w: Wall, c: Corner): Wall {
  const [a] = ends(p, w), first = far(a, c), rest: Wall = { ...w, id: newID(), a: c.id };
  w.b = c.id;
  p.walls.push(rest);
  for (const o of p.openings) if (o.wall === w.id && o.at > first) { o.wall = rest.id; o.at -= first; }
  return rest;
}

/**
 * Brings the walls into order after any change: corners that fell together become one, walls that meet are joined where they meet, walls without length
 * go, and two pieces of one straight wall become one again. An opening keeps its place on the floor through all of it, or is reported as lost.
 */
export function tidy(p: Plan): { lost: Opening[] } {
  const place = new Map<string, Point>();
  for (const o of p.openings) { const w = wallOf(p, o.wall); if (w) { const [a, b] = ends(p, w); place.set(o.id, add(a, times(unit(less(b, a)), o.at))); } }
  for (const c of p.corners) { c.x = Math.round(c.x * 10) / 10; c.y = Math.round(c.y * 10) / 10; }
  let again = true;
  for (let round = 0; again && round < 12; round++) {
    again = false;
    // Corners that are one.
    for (let i = 0; i < p.corners.length; i++) {
      for (let j = p.corners.length - 1; j > i; j--) {
        if (!same(p.corners[i], p.corners[j], 2)) continue;
        const [keep, gone] = [p.corners[i].id, p.corners[j].id];
        for (const w of p.walls) { if (w.a === gone) w.a = keep; if (w.b === gone) w.b = keep; }
        p.corners.splice(j, 1); again = true;
      }
    }
    // Walls without length, and two walls between the same corners.
    const seen = new Map<string, Wall>();
    p.walls = p.walls.filter((w) => {
      if (w.a === w.b) { again = true; return false; }
      const key = [w.a, w.b].sort().join(), had = seen.get(key);
      if (had) { had.thick = Math.max(had.thick, w.thick); if (had.kind === 'none' || w.kind === 'outer') had.kind = w.kind; for (const o of p.openings) if (o.wall === w.id) o.wall = had.id; again = true; return false; }
      seen.set(key, w); return true;
    });
    // Corners that lie on a wall, and walls that cross.
    for (const w of [...p.walls]) {
      for (const c of p.corners) {
        if (c.id === w.a || c.id === w.b) continue;
        const [a, b] = ends(p, w), l = onLine(c, a, b);
        if (l.away <= 2 && far(l.at, a) > 2 && far(l.at, b) > 2) { cut(p, w, c); again = true; }
      }
    }
    for (let i = 0; i < p.walls.length; i++) {
      for (let j = i + 1; j < p.walls.length; j++) {
        const v = p.walls[i], w = p.walls[j];
        if (v.a === w.a || v.a === w.b || v.b === w.a || v.b === w.b) continue;
        const x = crossing(...ends(p, v), ...ends(p, w));
        if (!x) continue;
        const c = cornerAt(p, x.at, 2);
        if (v.a !== c.id && v.b !== c.id) cut(p, v, c);
        if (w.a !== c.id && w.b !== c.id) cut(p, w, c);
        again = true;
      }
    }
  }
  straighten(p);
  const used = new Set(p.walls.flatMap((w) => [w.a, w.b]));
  p.corners = p.corners.filter((c) => used.has(c.id));
  return { lost: settle(p, place) };
}

/** Joins two pieces of a straight wall that nothing else meets. */
function straighten(p: Plan): void {
  for (const c of [...p.corners]) {
    const at = p.walls.filter((w) => w.a === c.id || w.b === c.id);
    if (at.length !== 2 || at[0].thick !== at[1].thick || at[0].kind !== at[1].kind) continue;
    const [v, w] = at, far1 = cornerOf(p, v.a === c.id ? v.b : v.a), far2 = cornerOf(p, w.a === c.id ? w.b : w.a);
    const d1 = unit(less(far1, c)), d2 = unit(less(far2, c));
    if (Math.abs(cross(d1, d2)) > 0.0009 || dot(d1, d2) > 0 || far1.id === far2.id) continue;
    if (p.walls.some((x) => x !== v && x !== w && [x.a, x.b].includes(far1.id) && [x.a, x.b].includes(far2.id))) continue;
    const l1 = far(far1, c), l2 = far(far2, c);
    for (const o of p.openings) {
      if (o.wall === v.id) { const from = v.a === far1.id ? o.at : l1 - o.at; if (v.a !== far1.id) o.flip = !o.flip; if (v.a !== far1.id) o.swing = !o.swing; o.at = from; }
      else if (o.wall === w.id) { const from = w.a === c.id ? o.at : l2 - o.at; if (w.a !== c.id) { o.flip = !o.flip; o.swing = !o.swing; } o.at = l1 + from; o.wall = v.id; }
    }
    v.a = far1.id; v.b = far2.id;
    p.walls.splice(p.walls.indexOf(w), 1);
  }
}

/** Puts every opening back on the wall that runs through the place where it stood, and keeps it between the corners. */
function settle(p: Plan, place: Map<string, Point>): Opening[] {
  const lost: Opening[] = [];
  p.openings = p.openings.filter((o) => {
    let w = wallOf(p, o.wall);
    const was = place.get(o.id);
    if ((!w || w.kind === 'none') && was) {
      const near = p.walls.filter((x) => x.kind !== 'none').map((x) => ({ x, l: onLine(was, ...ends(p, x)) })).filter((y) => y.l.away < 30).sort((a, b) => a.l.away - b.l.away)[0];
      if (near) { w = near.x; o.wall = w.id; o.at = near.l.t * lengthOf(p, w); }
    }
    if (!w || w.kind === 'none') { lost.push(o); return false; }
    const whole = lengthOf(p, w), edge = 60;
    if (whole < 400) { lost.push(o); return false; }
    o.w = Math.min(o.w, whole - 2 * edge);
    o.at = clamp(o.at, o.w / 2 + edge, whole - o.w / 2 - edge);
    return true;
  });
  for (const w of p.walls) lost.push(...apart(p, w));
  return lost;
}

/** Openings of one wall that a shorter wall has pushed onto each other move apart. Where there is no room for all of them, the smallest goes. */
function apart(p: Plan, w: Wall): Opening[] {
  const lost: Opening[] = [], edge = 60, gap = 40, whole = lengthOf(p, w); let on = p.openings.filter((o) => o.wall === w.id).sort((a, b) => a.at - b.at);
  if (on.length < 2 || on.every((o, i) => !i || o.at - o.w / 2 >= on[i - 1].at + on[i - 1].w / 2)) return lost;
  while (on.length > 1 && on.reduce((t, o) => t + o.w + gap, -gap) > whole - 2 * edge) { const least = [...on].sort((a, b) => (a.kind === 'window' ? 0 : 1) - (b.kind === 'window' ? 0 : 1) || a.w - b.w)[0]; lost.push(least); on = on.filter((o) => o !== least); p.openings.splice(p.openings.indexOf(least), 1); }
  let from = edge; for (const o of on) { o.at = Math.max(o.at, from + o.w / 2); from = o.at + o.w / 2 + gap; }
  let to = whole - edge; for (const o of [...on].reverse()) { o.at = Math.min(o.at, to - o.w / 2); to = o.at - o.w / 2 - gap; }
  return lost;
}

interface Half { wall: Wall; from: Corner; to: Corner; next?: Half; used?: boolean }

/** Every space that the walls enclose, largest first. */
export function spaces(p: Plan): Space[] {
  const at = new Map<string, Half[]>(), halves: Half[] = [], find = new Map(p.corners.map((c) => [c.id, c]));
  for (const w of p.walls) {
    const a = find.get(w.a)!, b = find.get(w.b)!;
    for (const h of [{ wall: w, from: a, to: b }, { wall: w, from: b, to: a }] as Half[]) { halves.push(h); const list = at.get(h.from.id) ?? []; list.push(h); at.set(h.from.id, list); }
  }
  const angle = (h: Half) => Math.atan2(h.to.y - h.from.y, h.to.x - h.from.x);
  for (const list of at.values()) list.sort((x, y) => angle(x) - angle(y));
  // Coming into a corner, the way on is the next wall round from the one that was just walked. That keeps the space on one side all the time.
  for (const h of halves) { const list = at.get(h.to.id)!, back = list.findIndex((x) => x.wall === h.wall && x.to === h.from); h.next = list[(back + list.length - 1) % list.length]; }
  const rounds: { path: Half[]; line: Point[]; size: number }[] = [];
  for (const h of halves) {
    if (h.used) continue;
    const path: Half[] = [];
    for (let x = h; !x.used; x = x.next!) { x.used = true; path.push(x); }
    const line = path.map((x) => ({ x: x.from.x, y: x.from.y }));
    rounds.push({ path, line, size: area(line) });
  }
  const outside = rounds.filter((r) => r.size < -1), found: Space[] = [];
  for (const r of rounds.filter((x) => x.size > 1e4)) {
    // Walls that stand free in a space, with everything they enclose, are no part of it.
    const holes = outside.filter((o) => o.path[0].from !== r.path[0].from && o.line.every((q) => inside(q, r.line)) && !r.path.some((x) => o.path.some((y) => y.from.id === x.from.id))).map((o) => o.line);
    const clear = shrink(r.path), hole = holes.reduce((t, h) => t + Math.abs(area(h)), 0);
    const mine = p.rooms.filter((x) => inside(x.at, r.line) && !holes.some((h) => inside(x.at, h)));
    found.push({ room: mine[0] ?? null, line: r.line, clear, holes, walls: r.path.map((x) => ({ id: x.wall.id, from: x.from, to: x.to, forward: x.wall.a === x.from.id })), area: floorOf(clear, r.line, r.path, r.size, hole), gross: r.size - hole, heart: clear.length === 4 && !holes.length ? middleOf(clear) : heart(clear.length > 2 ? clear : r.line, holes).at });
  }
  return found.sort((a, b) => b.gross - a.gross);
}

/** The floor between the walls. In a space that is narrower than its walls are thick, the lines of the faces cross, and the walls are taken off by their length. */
function floorOf(clear: Point[], line: Point[], path: Half[], size: number, hole: number): number {
  const fair = clear.every((q) => inside(q, line) || toEdge(q, line) < 1), free = fair ? area(clear) : size - path.reduce((t, h) => t + (far(h.from, h.to) * h.wall.thick) / 2, 0); return Math.max(0, Math.min(free, size) - hole);
}
const middleOf = (shape: Point[]): Point => { const b = boxOf(shape); return { x: b.x + b.w / 2, y: b.y + b.h / 2 }; };
/** The same round, half a wall further in on every side. */
function shrink(path: Half[]): Point[] {
  // A wall that ends in the room is walked to its end and back. It takes no floor worth counting.
  const steps = [...path];
  for (let i = 0; i < steps.length && steps.length > 2;) { const j = (i + 1) % steps.length; if (steps[i].wall === steps[j].wall) { steps.splice(Math.max(i, j), 1); steps.splice(Math.min(i, j), 1); i = 0; } else i++; }
  const out: Point[] = [];
  for (let i = 0; i < steps.length; i++) {
    const h = steps[i], n = steps[(i + 1) % steps.length];
    const d1 = unit(less(h.to, h.from)), d2 = unit(less(n.to, n.from));
    const p1 = add(h.to, times(turn(d1), h.wall.thick / 2)), p2 = add(n.from, times(turn(d2), n.wall.thick / 2));
    const x = Math.abs(cross(d1, d2)) < 0.02 ? null : meet(p1, d1, p2, d2);
    if (x) out.push(x); else { out.push(p1); if (!same(p1, p2, 0.5)) out.push(p2); }
  }
  return out;
}

/** A place that is surely inside of a space, however narrow it is: in its middle, or else just beside its longest wall. */
function spot(s: Space): Point {
  const good = (q: Point) => inside(q, s.line) && !s.holes.some((h) => inside(q, h)), round = { x: Math.round(s.heart.x), y: Math.round(s.heart.y) }; if (good(round)) return round;
  const h = heart(s.line, s.holes).at; if (good(h)) return h;
  for (const w of [...s.walls].sort((a, b) => far(b.from, b.to) - far(a.from, a.to))) { const m = between(w.from, w.to), n = turn(unit(less(w.to, w.from))); for (const k of [20, 3, 0.8, 0.2, 0.04]) { const q = add(m, times(n, k)); if (good(q)) return q; } } return s.heart;
}
/** Gives every space a room, and takes away rooms whose space is gone. A room that was swallowed by another is told. */
/** Room, Room 2, Room 3: no two rooms carry the same name by themselves. */
const free = (p: Plan, title: string): string => { const has = new Set(p.rooms.map((r) => r.name)); let t = title, n = 2; while (has.has(t)) t = `${title} ${n++}`; return t; };
export function nameSpaces(p: Plan): { added: Room[]; gone: Room[] } {
  const all = spaces(p), kept = new Set<Room>(), added: Room[] = [];
  for (const s of all) {
    if (s.room) { kept.add(s.room); continue; }
    const r: Room = { id: newID(), kind: 'room', name: free(p, 'Room'), at: spot(s) };
    p.rooms.push(r); kept.add(r); added.push(r);
  }
  const gone = p.rooms.filter((r) => !kept.has(r));
  p.rooms = p.rooms.filter((r) => kept.has(r));
  return { added, gone };
}

/** After an edit: order in the walls, a room for every space, and the points of the rooms back in their middle. */
export function settled(p: Plan): { plan: Plan; lost: Opening[]; added: Room[]; gone: Room[] } {
  const { lost } = tidy(p), { added, gone } = nameSpaces(p);
  for (const s of spaces(p)) if (s.room) s.room.at = spot(s);
  return { plan: p, lost, added, gone };
}

/** The outline of the whole plan along the middle of its outer walls. */
export function frame(p: Plan): Box { return boxOf(p.corners); }
/** The same to the outside of the walls. */
export function envelope(p: Plan): Box {
  const all: Point[] = [];
  for (const w of p.walls) { const [a, b] = ends(p, w), n = times(turn(unit(less(b, a))), w.thick / 2), d = times(unit(less(b, a)), w.thick / 2); all.push(add(add(a, n), times(d, -1)), less(less(a, n), d), add(add(b, n), d), add(less(b, n), d)); }
  return boxOf(all.length ? all : p.corners);
}

/** Where an opening is on the floor: its two sides on the middle line, the direction of the wall, and the side to which a door opens. */
export function placeOf(p: Plan, o: Opening): { from: Point; to: Point; mid: Point; along: Point; into: Point; thick: number } | null {
  const w = wallOf(p, o.wall);
  if (!w) return null;
  const [a, b] = ends(p, w), along = unit(less(b, a)), mid = add(a, times(along, o.at)), half = times(along, o.w / 2), into = times(turn(along), o.swing ? -1 : 1);
  const [from, to] = o.flip ? [add(mid, half), less(mid, half)] : [less(mid, half), add(mid, half)];
  return { from, to, mid, along, into, thick: w.thick };
}

export { between, long };
