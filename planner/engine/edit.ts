import { type Unit, nominal } from './units.ts';
import { type Point, add, area, clamp, cross, dot, far, inside, less, long, onLine, times, turn, unit } from './geometry.ts';
import { type Opening, type OpeningKind, type Plan, type Room, type Space, type Wall, type WallKind, THICK, copy, cornerAt, ends, lengthOf, newID, settled, spaces, wallOf } from './plan.ts';

/*
 * Every change that somebody can make to a plan. Each takes a plan and gives back a new one, with what was lost on the way, so that a change can always be
 * taken back, and nothing disappears without a word. A change that can't be made says why, and leaves the plan as it is.
 */
export interface Done { plan: Plan; notes: string[] }
export class Cannot extends Error {}

const say = (before: Plan, x: { plan: Plan; lost: Opening[]; gone: Room[] }): string[] => [
  ...(x.lost.length ? [`${x.lost.length === 1 ? 'One opening' : `${x.lost.length} openings`} had no wall to stand in any more and went.`] : []),
  ...x.gone.map((r) => `${r.name} has no walls round it any more and is part of the space beside it.`),
  ...(before.walls.length && !x.plan.walls.length ? ['There are no walls left.'] : []),
];
function done(before: Plan, change: (p: Plan) => void): Done {
  const p = copy(before);
  change(p); hold(before, p);
  const x = settled(p);
  return { plan: x.plan, notes: say(before, x) };
}

/**
 * The place of an opening is counted from the first end of its wall. When only that end moves, because the wall beside it has moved, the opening stays where
 * it stands in the building.
 */
function hold(before: Plan, p: Plan): void {
  for (const o of p.openings) {
    const had = before.openings.find((x) => x.id === o.id), was = wallOf(before, o.wall), now = wallOf(p, o.wall); if (!had || !was || !now || had.at !== o.at) continue;
    const [a0, b0] = ends(before, was), [a1, b1] = ends(p, now); if (far(a0, a1) > 0.01 && far(b0, b1) < 0.01) o.at += far(a1, b1) - far(a0, b0);
  }
}

/** After walls have moved, every room is where its walls are now, even if they went past the place where its name stood. */
function follow(p: Plan, before: Space[]): void {
  const now = spaces({ ...p, rooms: [] });
  const taken = new Set<Space>();
  for (const s of before) {
    if (!s.room) continue;
    const mine = new Set(s.walls.map((w) => w.id)), r = p.rooms.find((x) => x.id === s.room!.id);
    const best = now.filter((x) => !taken.has(x)).map((x) => ({ x, n: x.walls.filter((w) => mine.has(w.id)).length })).sort((a, b) => b.n - a.n)[0];
    if (r && best && best.n > 0) { r.at = { ...best.x.heart }; taken.add(best.x); }
  }
}

/** All pieces of the straight line that a wall is part of, one after the other. */
export function chain(p: Plan, id: string): Wall[] {
  const start = wallOf(p, id);
  if (!start) return [];
  const all = new Set([start]), [a, b] = ends(p, start), d = unit(less(b, a));
  for (let grew = true; grew;) {
    grew = false;
    for (const w of p.walls) {
      if (all.has(w) || ![...all].some((v) => [v.a, v.b].some((c) => c === w.a || c === w.b))) continue;
      const [c, e] = ends(p, w);
      if (Math.abs(cross(d, unit(less(e, c)))) < 0.002 && w.kind !== 'none' === (start.kind !== 'none')) { all.add(w); grew = true; }
    }
  }
  return [...all];
}

/** How far a wall can go to either side before it meets something else that runs along it. */
export function reach(p: Plan, id: string, whole = true): [number, number] {
  const mine = whole ? chain(p, id) : p.walls.filter((w) => w.id === id), own = new Set(mine.flatMap((w) => [w.a, w.b]));
  if (!mine.length) return [0, 0];
  const [a, b] = ends(p, mine[0]), d = unit(less(b, a)), n = turn(d);
  let low = -30000, high = 30000;
  const span = mine.flatMap((w) => ends(p, w)).map((c) => dot(less(c, a), d)), from = Math.min(...span), to = Math.max(...span);
  for (const c of p.corners) {
    if (own.has(c.id)) continue;
    const along = dot(less(c, a), d), away = dot(less(c, a), n);
    if (along < from - 1 || along > to + 1) continue;
    if (away > 1) high = Math.min(high, away); else if (away < -1) low = Math.max(low, away);
  }
  for (const w of p.walls) {
    if (own.has(w.a) || own.has(w.b)) continue;
    const [c, e] = ends(p, w), u = [dot(less(c, a), d), dot(less(e, a), d)], v = [dot(less(c, a), n), dot(less(e, a), n)];
    if (Math.max(...u) <= from || Math.min(...u) >= to) continue;
    const near = Math.abs(v[0]) < Math.abs(v[1]) ? v[0] : v[1];
    if (near > 1) high = Math.min(high, near); else if (near < -1) low = Math.max(low, near);
  }
  return [low, high];
}

/**
 * Moves a wall sideways. Walls that end at it get longer or shorter. With `whole`, everything in the same line goes along. Without it only this piece moves,
 * and short pieces join it to the line that it left.
 */
export function moveWall(before: Plan, id: string, by: number, whole = true, gap = 300): Done {
  const w0 = wallOf(before, id);
  if (!w0) throw new Cannot('That wall isn’t there any more.');
  const [low, high] = reach(before, id, whole), to = clamp(by, low === -30000 ? low : low + gap, high === 30000 ? high : high - gap);
  if (Math.sign(to) !== Math.sign(by) && by) throw new Cannot('There is no room for it to go that way.');
  const rooms = spaces(before);
  return done(before, (p) => {
    const mine = whole ? chain(p, id) : p.walls.filter((w) => w.id === id), [a, b] = ends(p, mine[0]), shift = times(turn(unit(less(b, a))), to);
    const own = new Set(mine.flatMap((w) => [w.a, w.b]));
    if (!whole) {
      // The line goes on beyond this piece: its neighbours stay, and a short wall leads over to it.
      for (const c of [...own]) {
        const more = p.walls.filter((w) => w.id !== id && (w.a === c || w.b === c)), here = p.corners.find((x) => x.id === c)!;
        const along = more.filter((w) => { const [q, r] = ends(p, w); return Math.abs(cross(unit(less(b, a)), unit(less(r, q)))) < 0.002; });
        const side = more.filter((w) => !along.includes(w));
        if (!along.length) continue;
        const stay = { id: newID(), x: here.x, y: here.y };
        p.corners.push(stay);
        const goes = side.filter((w) => { const other = p.corners.find((x) => x.id === (w.a === c ? w.b : w.a))!; return dot(less(other, here), shift) > 0; });
        for (const w of [...along, ...side.filter((x) => !goes.includes(x))]) { if (w.a === c) w.a = stay.id; if (w.b === c) w.b = stay.id; }
        p.walls.push({ id: newID(), a: stay.id, b: c, thick: mine[0].thick, kind: mine[0].kind });
      }
    }
    for (const c of p.corners) if (own.has(c.id)) { c.x += shift.x; c.y += shift.y; }
    follow(p, rooms);
  });
}

/** Draws a wall. Where it meets others they are joined, and a space that it closes becomes a room. */
export function drawWall(before: Plan, from: Point, to: Point, kind: WallKind = 'inner', thick = THICK[kind]): Done {
  if (far(from, to) < 100) throw new Cannot('That wall would be shorter than 10 cm.');
  return done(before, (p) => { const a = cornerAt(p, from, 5), b = cornerAt(p, to, 5); if (a.id !== b.id) p.walls.push({ id: newID(), a: a.id, b: b.id, thick, kind }); });
}

export function removeWall(before: Plan, id: string): Done {
  if (!wallOf(before, id)) throw new Cannot('That wall isn’t there any more.');
  return done(before, (p) => { p.walls = p.walls.filter((w) => w.id !== id); });
}

export function changeWall(before: Plan, id: string, to: Partial<Pick<Wall, 'thick' | 'kind'>>): Done {
  if (to.thick !== undefined && !(to.thick >= 0 && to.thick <= 1000)) throw new Cannot('A wall is between nought and one metre thick.');
  return done(before, (p) => { const w = wallOf(p, id); if (!w) throw new Cannot('That wall isn’t there any more.'); Object.assign(w, to); if (to.kind === 'none') w.thick = 0; else if (!w.thick) w.thick = THICK[w.kind]; });
}

/** Makes a wall as long as somebody typed. The end that carries less moves, or the one that is asked for. */
export function lengthen(before: Plan, id: string, to: number, end: 'a' | 'b' = 'b'): Done {
  const w = wallOf(before, id);
  if (!w) throw new Cannot('That wall isn’t there any more.');
  if (!(to >= 100 && to <= 100000)) throw new Cannot('A wall is between 10 cm and 100 m long.');
  const [a, b] = ends(before, w), d = unit(less(b, a)), by = (to - far(a, b)) * (end === 'b' ? 1 : -1), corner = end === 'b' ? w.b : w.a;
  if (Math.abs(by) < 0.5) return { plan: before, notes: [] };
  // What stands across the end of the wall moves as a whole, so that a square room stays square.
  const across = before.walls.find((x) => x.id !== id && (x.a === corner || x.b === corner) && Math.abs(dot(unit(less(...ends(before, x))), d)) < 0.02);
  if (!across) { const rooms = spaces(before); return done(before, (p) => { const c = p.corners.find((x) => x.id === corner)!; c.x += d.x * by; c.y += d.y * by; follow(p, rooms); }); }
  const [q, r] = ends(before, across), side = dot(turn(unit(less(r, q))), d);
  const x = moveWall(before, across.id, by * Math.sign(side));
  const now = wallOf(x.plan, id);
  if (now && Math.abs(lengthOf(x.plan, now) - to) > 1) x.notes.push('It could only go as far as the next wall.');
  return x;
}

/** The width or the depth of a room, measured between the faces of its walls. The wall on the right or below moves, or the opposite one when that is the only one inside the building. */
export function resizeRoom(before: Plan, room: string, side: 'w' | 'h', to: number, which?: boolean): Done {
  const all = spaces(before), s = all.find((x) => x.room?.id === room);
  if (!s) throw new Cannot('That room isn’t there any more.');
  if (!(to >= 300 && to <= 60000)) throw new Cannot('A room is between 30 cm and 60 m wide.');
  const v = (q: Point) => (side === 'w' ? q.x : q.y), low = Math.min(...s.clear.map(v)), high = Math.max(...s.clear.map(v)), by = to - (high - low);
  const at = (goal: number) => s.walls.map((x) => wallOf(before, x.id)!).filter((w) => { const [a, b] = ends(before, w); return Math.abs(v(a) - v(b)) < 1 && Math.abs(Math.abs(v(a) - goal) - w.thick / 2) < 2; });
  // The outside of a building stays, as long as there is a wall inside that can move.
  const inner = (l: Wall[]) => l.length > 0 && l.every((w) => w.kind !== 'outer' && all.filter((x) => x.walls.some((y) => y.id === w.id)).length > 1), first = which ?? (!inner(at(high)) && inner(at(low))), goal = first ? low : high, walls = at(goal);
  if (!walls.length) throw new Cannot('This side of the room isn’t one straight wall. Move its walls one by one.');
  const [a, b] = ends(before, walls[0]), n = turn(unit(less(b, a))), toward = side === 'w' ? n.x : n.y;
  const x = moveWall(before, walls[0].id, (first ? -by : by) * Math.sign(toward)), now = spaces(x.plan).find((y) => y.room?.id === room);
  if (now) { const got = Math.max(...now.clear.map(v)) - Math.min(...now.clear.map(v)); if (Math.abs(got - to) > 1.5) x.notes.push('It couldn’t go that far, because another wall is in the way.'); }
  return x;
}

/** Cuts a room in two with a new wall through its middle. */
export function splitRoom(before: Plan, room: string, across: 'x' | 'y', at?: number): Done {
  const s = spaces(before).find((x) => x.room?.id === room);
  if (!s) throw new Cannot('That room isn’t there any more.');
  const v = across === 'x' ? s.line.map((q) => q.x) : s.line.map((q) => q.y), where = at ?? Math.round((Math.min(...v) + Math.max(...v)) / 20) * 10;
  const hits: number[] = [];
  s.line.forEach((q, i) => {
    const r = s.line[(i + 1) % s.line.length], [a1, a2, b1, b2] = across === 'x' ? [q.x, r.x, q.y, r.y] : [q.y, r.y, q.x, r.x];
    if ((a1 < where) !== (a2 < where)) hits.push(b1 + ((where - a1) / (a2 - a1)) * (b2 - b1));
  });
  hits.sort((x, y) => x - y);
  if (hits.length < 2) throw new Cannot('The wall would miss the room.');
  const here = across === 'x' ? s.room!.at.y : s.room!.at.x;
  let pair = [hits[0], hits[1]];
  for (let i = 0; i + 1 < hits.length; i += 2) if (hits[i] <= here && hits[i + 1] >= here) pair = [hits[i], hits[i + 1]];
  const [from, to] = pair.map((k) => (across === 'x' ? { x: where, y: k } : { x: k, y: where }));
  if (blocked(before, from, to)) throw new Cannot('A door or a window is where the new wall would end. Move that first.');
  return drawWall(before, from, to);
}
const blocked = (p: Plan, ...at: Point[]): boolean => at.some((q) => p.openings.some((o) => { const w = wallOf(p, o.wall); if (!w) return false; const [a, b] = ends(p, w), l = onLine(q, a, b); return l.away < 5 && Math.abs(l.t * far(a, b) - o.at) < o.w / 2 + 40; }));

/** Takes away what stands between two rooms, so that they are one, of whatever shape. */
export function joinRooms(before: Plan, keep: string, other: string): Done {
  const all = spaces(before), a = all.find((s) => s.room?.id === keep), b = all.find((s) => s.room?.id === other);
  if (!a || !b) throw new Cannot('One of the two rooms isn’t there any more.');
  const shared = a.walls.filter((x) => b.walls.some((y) => y.id === x.id)).map((x) => x.id);
  if (!shared.length) throw new Cannot(`${a.room!.name} and ${b.room!.name} have no wall in common.`);
  return done(before, (p) => { const lone = new Set(shared); p.openings = p.openings.filter((o) => !lone.has(o.wall)); p.walls = p.walls.filter((w) => !lone.has(w.id)); p.rooms = p.rooms.filter((r) => r.id !== other); });
}

const WIDTH: Record<OpeningKind, [w: number, h: number, sill: number]> = { door: [900, 2100, 0], double: [1500, 2100, 0], slide: [1500, 2100, 0], window: [1200, 1200, 900], gap: [1000, 2100, 0] };
/** The walls near a point, nearest first. */
export function wallNear(p: Plan, at: Point, within = 400): { wall: Wall; at: number; away: number } | null {
  const near = p.walls.filter((w) => w.kind !== 'none').map((wall) => { const [a, b] = ends(p, wall), l = onLine(at, a, b); return { wall, at: l.t * far(a, b), away: l.away }; }).filter((x) => x.away <= within).sort((x, y) => x.away - y.away);
  return near[0] ?? null;
}
/** Whether an opening of this width can stand here: inside its wall, and clear of the next one. */
export function fits(p: Plan, wall: string, at: number, w: number, but = ''): boolean {
  const x = wallOf(p, wall);
  return !!x && x.kind !== 'none' && at - w / 2 >= 50 && at + w / 2 <= lengthOf(p, x) - 50 && !p.openings.some((o) => o.id !== but && o.wall === wall && Math.abs(o.at - at) < (o.w + w) / 2 + 40);
}
/** What a new opening measures when nobody has said anything else. */
export const usual = (kind: OpeningKind, unit: Unit): Pick<Opening, 'w' | 'h' | 'sill'> => { const [w, h, sill] = WIDTH[kind]; return { w: nominal(w, unit), h: nominal(h, unit), sill: nominal(sill, unit) }; };
export function putOpening(before: Plan, kind: OpeningKind, at: Point, more: Partial<Opening> = {}): Done & { id: string } {
  const near = wallNear(before, at);
  if (!near) throw new Cannot('Click on a wall.');
  const [w0, h, sill] = WIDTH[kind], whole = lengthOf(before, near.wall), w = Math.min(more.w ?? w0, whole - 120);
  if (w < 400) throw new Cannot('This piece of wall is too short for it.');
  let place = clamp(near.at, w / 2 + 60, whole - w / 2 - 60);
  // Beside another opening there is often still room a little further on.
  if (!fits(before, near.wall.id, place, w)) { const tries = Array.from({ length: 60 }, (_, i) => place + (i % 2 ? 1 : -1) * Math.ceil(i / 2) * 50).find((t) => fits(before, near.wall.id, t, w)); if (tries === undefined) throw new Cannot('There is no room for it beside what is there.'); place = tries; }
  const o: Opening = { h, sill, flip: false, swing: false, ...more, id: newID(), kind, wall: near.wall.id, at: Math.round(place), w };
  if (more.swing === undefined && (kind === 'door' || kind === 'double')) {
    // A door opens into a room, and of two rooms into the smaller one. On the plan it can be turned with one click.
    const [a, b] = ends(before, near.wall), d = unit(less(b, a)), n = turn(d), mid = add(a, times(d, place)), all = spaces(before), side = (k: number) => roomAt(before, add(mid, times(n, k * (near.wall.thick / 2 + 40))), all), one = side(1), two = side(-1), way = (s: Space | null) => (!s ? Infinity : s.area + (['walk', 'living', 'entry', 'open'].includes(s.room?.kind ?? '') ? 1e9 : 0));
    o.swing = !one && !two ? dot(less(at, mid), n) < 0 : way(two) < way(one);
  }
  const p = copy(before);
  p.openings.push(o);
  return { plan: p, notes: [], id: o.id };
}
export function changeOpening(before: Plan, id: string, to: Partial<Opening>): Done {
  const had = before.openings.find((o) => o.id === id);
  if (!had) throw new Cannot('That opening isn’t there any more.');
  const next = { ...had, ...to, id };
  if (!(next.w >= 400 && next.w <= 12000)) throw new Cannot('An opening is between 40 cm and 12 m wide.');
  if (!fits(before, next.wall, next.at, next.w, id)) {
    const w = wallOf(before, next.wall), whole = w ? lengthOf(before, w) : 0, at = clamp(next.at, next.w / 2 + 50, whole - next.w / 2 - 50);
    if (!w || next.w > whole - 100) throw new Cannot('It is wider than its wall.');
    if (!fits(before, next.wall, at, next.w, id)) throw new Cannot('Another opening is in the way.');
    next.at = at;
  }
  const p = copy(before);
  p.openings = p.openings.map((o) => (o.id === id ? next : o));
  return { plan: p, notes: [] };
}

/** Moves one corner freely, with the walls that end there. */
export function moveCorner(before: Plan, id: string, to: Point): Done {
  if (!before.corners.some((c) => c.id === id)) throw new Cannot('That corner isn’t there any more.');
  const rooms = spaces(before);
  return done(before, (p) => { const c = p.corners.find((x) => x.id === id)!; c.x = to.x; c.y = to.y; follow(p, rooms); });
}

/** A rectangle of walls: the beginning of most plans. */
export function box(x: number, y: number, w: number, h: number, name = 'Room', kind = 'room', wall: WallKind = 'outer'): Plan {
  return outline([{ x, y }, { x: x + w, y }, { x: x + w, y: y + h }, { x, y: y + h }], name, kind, wall);
}
/** Walls round any shape. */
export function outline(shape: Point[], name = 'Room', kind = 'room', wall: WallKind = 'outer'): Plan {
  const p: Plan = { corners: [], walls: [], openings: [], rooms: [], items: [], columns: [] }, ids = shape.map((q) => cornerAt(p, q).id);
  ids.forEach((a, i) => { const b = ids[(i + 1) % ids.length]; if (a !== b) p.walls.push({ id: newID(), a, b, thick: THICK[wall], kind: wall }); });
  settled(p);
  if (p.rooms[0]) { p.rooms[0].name = name; p.rooms[0].kind = kind; }
  return p;
}

export const roomAt = (p: Plan, at: Point, all: Space[] = spaces(p)): Space | null => all.filter((s) => inside(at, s.line) && !s.holes.some((h) => inside(at, h))).sort((a, b) => Math.abs(area(a.line)) - Math.abs(area(b.line)))[0] ?? null;
export { long };
