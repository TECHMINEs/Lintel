import { pieceOf } from './catalogue.ts';
import { type Point, boxOf, corners, dot, far, inside, less, overlap, turn, unit } from './geometry.ts';
import { doorways, frontOf, within } from './furnish.ts';
import { type Plan, type Space, placeOf, spaces } from './plan.ts';
import { kindOf } from './rooms.ts';

/*
 * Looks a plan over the way a colleague would, and says at the place itself what will be a nuisance, with a way out where there is one. It is a help and
 * no approval: nothing here says that a plan keeps any law or rule of building.
 */
export interface Issue { id: string; weight: 'bad' | 'hint'; words: string; at: Point; about: string[]; fix?: { words: string; does: Fix } }
export type Fix = { do: 'swing' | 'flip'; opening: string } | { do: 'move'; item: string; to: Point } | { do: 'remove'; item: string } | { do: 'window' | 'door'; room: string };

export function checks(p: Plan): Issue[] {
  const out: Issue[] = [], all = spaces(p), say = (i: Omit<Issue, 'id'>) => out.push({ ...i, id: `${i.words}|${i.about.join()}` }), home = (i: { x: number; y: number }): Space | undefined => all.filter((s) => inside(i, s.line)).at(-1);
  // Rooms: a way in, daylight, and a size in which one can live.
  for (const s of all) {
    if (!s.room) continue; const k = kindOf(s.room.kind), ways = doorways(p, s), open = s.walls.some((w) => p.walls.find((x) => x.id === w.id)?.kind === 'none'), n = s.room.name;
    if (!ways.length && !open && s.room.kind !== 'duct' && all.length > 0) say({ weight: 'bad', words: `${n} has no door.`, at: s.heart, about: [s.room.id], fix: { words: 'Put a door in', does: { do: 'door', room: s.room.id } } });
    const lit = p.openings.some((o) => ['window', 'slide'].includes(o.kind) && s.walls.some((w) => w.id === o.wall)), rim = s.walls.some((w) => p.walls.find((x) => x.id === w.id)?.kind === 'outer');
    if (k.light === 2 && k.zone !== 'outside' && !lit && !(open && s.room.kind === 'dining')) say({ weight: 'hint', words: rim ? `${n} has no window.` : `${n} has no outer wall, so it gets no daylight.`, at: s.heart, about: [s.room.id], ...(rim ? { fix: { words: 'Put a window in', does: { do: 'window', room: s.room.id } } } : {}) });
    const b = boxOf(s.clear), thin = Math.min(b.w, b.h); if (s.room.kind !== 'room' && thin < k.wide - 25 && s.clear.length === 4) say({ weight: 'hint', words: `${n} is ${(thin / 1000).toFixed(2)} m wide. ${(k.wide / 1000).toFixed(1)} m or more is usual.`, at: s.heart, about: [s.room.id] });
  }
  // Doors that meet each other when both are open.
  const leaves = p.openings.filter((o) => o.kind === 'door').map((o) => { const q = placeOf(p, o)!; return { o, zone: [q.from, q.to, { x: q.to.x + q.into.x * o.w, y: q.to.y + q.into.y * o.w }, { x: q.from.x + q.into.x * o.w, y: q.from.y + q.into.y * o.w }], q }; });
  leaves.forEach((a, i) => leaves.slice(i + 1).forEach((b) => { if (overlap(a.zone, b.zone, 120) && home(a.q.mid) !== undefined && dist(a, b) < a.o.w + b.o.w) say({ weight: 'hint', words: 'Two doors hit each other when both are open.', at: { x: (a.q.mid.x + b.q.mid.x) / 2, y: (a.q.mid.y + b.q.mid.y) / 2 }, about: [a.o.id, b.o.id], fix: { words: 'Let one open to the other side', does: { do: 'swing', opening: b.o.id } } }); }));
  // Furniture.
  const items = p.items.map((i) => ({ i, q: pieceOf(i.key), body: corners(i), s: home(i) }));
  for (const { i, q, body, s } of items) {
    if (['stairs', 'lift', 'partition'].includes(i.key)) continue;
    if (!s) { say({ weight: 'bad', words: `${i.name} stands outside every room.`, at: i, about: [i.id], fix: { words: 'Take it away', does: { do: 'remove', item: i.id } } }); continue; }
    if (!within(body, s, 25)) { const c = centre(s, i, body); say({ weight: 'bad', words: `${i.name} stands in a wall.`, at: i, about: [i.id], ...(c ? { fix: { words: 'Move it into the room', does: { do: 'move', item: i.id, to: c } } } : {}) }); }
    for (const d of doorways(p, s)) if (overlap(body, d.zone, 30)) { const other = d.o.kind === 'door' ? { words: 'Let the door open to the other side', does: { do: 'swing' as const, opening: d.o.id } } : undefined; say({ weight: 'bad', words: `${i.name} is in the way of a door.`, at: i, about: [i.id, d.o.id], fix: other }); }
    if (q.front) {
      const f = frontOf(i, q.front), tight = items.filter((x) => x.i.id !== i.id && x.s === s && !['chair', 'coffee', 'side', 'plant'].includes(x.i.key) && overlap(f, x.body, 60));
      if (tight.length) say({ weight: 'hint', words: `${i.name} has less than ${q.front / 10} cm in front of it, because of ${lower(tight[0].i.name)}.`, at: i, about: [i.id, tight[0].i.id] }); else if (!within(f, s, 60)) say({ weight: 'hint', words: `${i.name} has less than ${q.front / 10} cm in front of it.`, at: i, about: [i.id] });
    }
    if (q.sides && ['king', 'queen'].includes(i.key)) { const r = (i.a * Math.PI) / 180, along = { x: Math.cos(r), y: Math.sin(r) }, free = [-1, 1].filter((v) => { const m = { x: i.x + along.x * v * (i.w / 2 + 250), y: i.y + along.y * v * (i.w / 2 + 250) + 0 }, zone = corners({ x: m.x - Math.sin(r) * i.h * 0.2, y: m.y + Math.cos(r) * i.h * 0.2, w: 480, h: i.h * 0.55, a: i.a }); return within(zone, s, 30) && !items.some((x) => x.i.id !== i.id && overlap(zone, x.body, 40)); }).length; if (free < 2) say({ weight: 'hint', words: free ? `One gets into the ${lower(i.name)} from one side only.` : `There is no way to the sides of the ${lower(i.name)}.`, at: i, about: [i.id] }); }
  }
  for (let a = 0; a < items.length; a++) for (let b = a + 1; b < items.length; b++) if (!['stairs', 'lift'].includes(items[a].i.key) && overlap(items[a].body, items[b].body, 25)) say({ weight: 'bad', words: `${items[a].i.name} and ${lower(items[b].i.name)} stand in each other.`, at: { x: (items[a].i.x + items[b].i.x) / 2, y: (items[a].i.y + items[b].i.y) / 2 }, about: [items[a].i.id, items[b].i.id] });
  // The way from sink to hob to fridge, there and back.
  for (const s of all.filter((x) => x.room?.kind === 'kitchen')) { const c = items.find((x) => x.i.key === 'counter' && x.s === s), f = items.find((x) => x.i.key === 'fridge' && x.s === s); if (!c || !f) continue; const r = (c.i.a * Math.PI) / 180, at = (u: number): Point => ({ x: c.i.x + Math.cos(r) * u * c.i.w * (c.i.flip ? -1 : 1), y: c.i.y + Math.sin(r) * u * c.i.w * (c.i.flip ? -1 : 1) }), sink = at(-0.33), hob = at(0.3), whole = far(sink, hob) + far(hob, f.i) + far(f.i, sink); if (whole > 7900) say({ weight: 'hint', words: `The way from sink to hob to fridge and back is ${(whole / 1000).toFixed(1)} m. Up to 7.9 m is comfortable.`, at: s.heart, about: [c.i.id, f.i.id] }); }
  // From every door one has to come through the room to the others.
  for (const s of all) { const stuck = blocked(p, s, items.filter((x) => x.s === s).map((x) => x.body)); if (stuck) say({ weight: 'bad', words: `There is no way of 60 cm through ${lower(s.room?.name ?? 'the room')} from one door to another.`, at: s.heart, about: s.room ? [s.room.id] : [] }); }
  return out;
}
const lower = (s: string) => (/^[A-Z][a-z]/.test(s) ? s[0].toLowerCase() + s.slice(1) : s), dist = (a: { q: { mid: Point } }, b: { q: { mid: Point } }) => far(a.q.mid, b.q.mid);
/** Where a piece would stand if it were pushed off the walls. */
function centre(s: Space, i: { x: number; y: number }, body: Point[]): Point | null { const b = boxOf(body), r = boxOf(s.clear); if (b.w > r.w || b.h > r.h) return null; return { x: Math.round(Math.max(r.x + b.w / 2 + 5, Math.min(r.x + r.w - b.w / 2 - 5, i.x))), y: Math.round(Math.max(r.y + b.h / 2 + 5, Math.min(r.y + r.h - b.h / 2 - 5, i.y))) }; }
/** Walks through a room on a net of ten centimetres, as somebody 60 cm wide. True when a door can’t be reached from another. */
function blocked(p: Plan, s: Space, bodies: Point[][]): boolean {
  const doors = doorways(p, s); if (doors.length < 2 || s.area > 4e8) return false;
  const b = boxOf(s.clear), step = 100, W = Math.ceil(b.w / step) + 1, H = Math.ceil(b.h / step) + 1, free = new Uint8Array(W * H), near = 290;
  const lines = [...s.clear.map((q, i): [Point, Point] => [q, s.clear[(i + 1) % s.clear.length]]), ...bodies.flatMap((x) => x.map((q, i): [Point, Point] => [q, x[(i + 1) % x.length]]))];
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) { const q = { x: b.x + x * step, y: b.y + y * step }; if (!inside(q, s.clear) || bodies.some((z) => inside(q, z))) continue; const doorway = doors.some((d) => inside(q, d.zone)); if (doorway || lines.every(([u, v]) => { const d = less(v, u), n = dot(d, d) || 1, t = Math.max(0, Math.min(1, dot(less(q, u), d) / n)); return Math.hypot(u.x + d.x * t - q.x, u.y + d.y * t - q.y) >= near; })) free[y * W + x] = 1; }
  const at = (q: Point) => { const x = Math.round((q.x - b.x) / step), y = Math.round((q.y - b.y) / step); return x >= 0 && y >= 0 && x < W && y < H ? y * W + x : -1; }, start = at(doors[0].at); if (start < 0 || !free[start]) return false;
  const seen = new Uint8Array(W * H), line = [start]; seen[start] = 1; for (let i = 0; i < line.length; i++) for (const d of [1, -1, W, -W]) { const n = line[i] + d; if (n >= 0 && n < W * H && free[n] && !seen[n] && (Math.abs(d) === W || Math.floor(n / W) === Math.floor(line[i] / W))) { seen[n] = 1; line.push(n); } }
  return doors.slice(1).some((d) => { const i = at(d.at); return i >= 0 && free[i] && !seen[i]; });
}
export { turn, unit };
