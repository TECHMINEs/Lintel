import assert from 'node:assert/strict';
import { test } from 'node:test';
import { area, boxOf } from '../engine/geometry.ts';
import { box, changeOpening, changeWall, drawWall, joinRooms, lengthen, moveCorner, moveWall, outline, putOpening, removeWall, resizeRoom, splitRoom } from '../engine/edit.ts';
import { type Plan, ends, lengthOf, placeOf, spaces, wallOf } from '../engine/plan.ts';

/* The plan of walls: rooms are what the walls enclose, whatever is done to them. */
const named = (p: Plan) => Object.fromEntries(spaces(p).map((s) => [s.room!.name, s])), size = (p: Plan, name: string) => { const b = boxOf(named(p)[name].clear); return [Math.round(b.w), Math.round(b.h)]; };
const wallAt = (p: Plan, x: number, y: number) => p.walls.find((w) => { const [a, b] = ends(p, w); return Math.min(a.x, b.x) - 1 <= x && Math.max(a.x, b.x) + 1 >= x && Math.min(a.y, b.y) - 1 <= y && Math.max(a.y, b.y) + 1 >= y; })!;
/** What must be true of every plan at every moment: no space is lost and none is counted twice. */
const whole = (p: Plan) => { const all = spaces(p), b = boxOf(p.corners); void b; const ids = all.map((s) => s.room?.id); assert.equal(new Set(ids).size, ids.length, 'one room for every space'); assert.equal(p.rooms.length, all.length); for (const o of p.openings) { const w = wallOf(p, o.wall)!; assert.ok(o.at - o.w / 2 >= 49 && o.at + o.w / 2 <= lengthOf(p, w) - 49, 'openings stay inside their walls'); } return all.reduce((t, s) => t + s.gross, 0); };

test('a rectangle is one room, measured between the faces of its walls', () => {
  const p = box(0, 0, 6000, 4000, 'Hall'), s = spaces(p); assert.equal(s.length, 1); assert.equal(p.walls.length, 4); assert.deepEqual(size(p, 'Hall'), [5770, 3770]); assert.equal(Math.round(s[0].gross), 24e6); assert.equal(Math.round(s[0].area), 5770 * 3770);
});
test('an L is one room, with its own area and its name in the part that has room for it', () => {
  const p = outline([{ x: 0, y: 0 }, { x: 9000, y: 0 }, { x: 9000, y: 4000 }, { x: 4000, y: 4000 }, { x: 4000, y: 8000 }, { x: 0, y: 8000 }], 'L'), s = spaces(p)[0]; assert.equal(Math.round(s.gross), 9000 * 4000 + 4000 * 4000); assert.equal(p.walls.length, 6); assert.ok(s.heart.x < 4000 || s.heart.y < 4000); assert.equal(s.clear.length, 6); assert.ok(area(s.clear) < s.gross);
});
test('a wall across makes two rooms, and the old name stays where it was', () => {
  const a = drawWall(box(0, 0, 8000, 5000, 'Hall'), { x: 3000, y: 0 }, { x: 3000, y: 5000 }).plan; assert.equal(spaces(a).length, 2); assert.equal(a.walls.length, 7); assert.equal(whole(a), 40e6); assert.ok(named(a).Hall && named(a).Room); const back = removeWall(a, wallAt(a, 3000, 2500).id); assert.equal(spaces(back.plan).length, 1); assert.equal(back.plan.walls.length, 4, 'the outer walls are whole again'); assert.match(back.notes[0], /has no walls round it any more/);
});
test('moving a wall changes both rooms, and never the sum', () => {
  let p = drawWall(box(0, 0, 8000, 5000, 'Left'), { x: 3000, y: 0 }, { x: 3000, y: 5000 }).plan; p = drawWall(p, { x: 3000, y: 2500 }, { x: 8000, y: 2500 }).plan; assert.equal(spaces(p).length, 3); const id = wallAt(p, 3000, 1000).id, [a, b] = ends(p, wallOf(p, id)!), sign = b.y > a.y ? -1 : 1;
  const m = moveWall(p, id, 500 * sign).plan; assert.equal(whole(m), 40e6); assert.equal(Math.round(Math.max(...spaces(m).map((s) => s.gross)) / 1e6 * 10) / 10, 17.5, 'the whole line went, across the other wall'); const far = moveWall(p, id, 20000 * sign).plan; assert.equal(whole(far), 40e6); assert.equal(spaces(far).length, 3, 'it stops before it reaches the next wall');
});
test('one piece of a line can move alone, and makes an L', () => {
  let p = drawWall(box(0, 0, 8000, 6000, 'Left'), { x: 3000, y: 0 }, { x: 3000, y: 6000 }).plan; p = drawWall(p, { x: 3000, y: 3000 }, { x: 8000, y: 3000 }).plan; const w = wallAt(p, 3000, 1000), [a, b] = ends(p, w), x = moveWall(p, w.id, 1000 * (b.y > a.y ? -1 : 1), false); assert.equal(whole(x.plan), 48e6); const l = spaces(x.plan).find((q) => q.line.some((c) => c.x === 0 && c.y === 0))!; assert.equal(l.line.length, 6, 'the room on the left has six corners now'); assert.equal(Math.round(l.gross), 3000 * 6000 + 1000 * 3000);
});
test('doors and windows stay where they are when walls are joined, cut and moved', () => {
  let p = box(0, 0, 8000, 5000, 'Hall'); const d = putOpening(p, 'door', { x: 2000, y: 5000 }), g = putOpening(d.plan, 'window', { x: 6000, y: 0 }); p = g.plan; const where = (q: Plan, id: string) => { const o = q.openings.find((x) => x.id === id)!, [a, b] = ends(q, wallOf(q, o.wall)!), t = o.at / lengthOf(q, wallOf(q, o.wall)!); return [Math.round(a.x + (b.x - a.x) * t), Math.round(a.y + (b.y - a.y) * t)]; };
  p = drawWall(p, { x: 4000, y: 0 }, { x: 4000, y: 5000 }).plan; assert.deepEqual([where(p, d.id), where(p, g.id)], [[2000, 5000], [6000, 0]]); p = removeWall(p, wallAt(p, 4000, 2000).id).plan; assert.deepEqual([where(p, d.id), where(p, g.id)], [[2000, 5000], [6000, 0]]); assert.equal(p.openings.length, 2); whole(p);
  const low = wallAt(p, 4000, 5000), [a, b] = ends(p, low); p = moveWall(p, low.id, 1000 * (b.x > a.x ? 1 : -1)).plan; assert.deepEqual(where(p, d.id), [2000, 6000]); assert.throws(() => changeOpening(p, g.id, { w: 20000 }), /12 m/); assert.throws(() => putOpening(p, 'door', { x: 4000, y: 3000 }), /Click on a wall/); const gone = removeWall(p, low.id); assert.match(gone.notes.join(' '), /opening had no wall/);
});
test('a typed width moves one wall and says when it can’t', () => {
  let p = drawWall(box(0, 0, 8000, 5000, 'A'), { x: 4000, y: 0 }, { x: 4000, y: 5000 }).plan; const names = Object.keys(named(p)); assert.deepEqual(names.sort(), ['A', 'Room']); const left = spaces(p).find((s) => s.heart.x < 4000)!.room!; p = resizeRoom(p, left.id, 'w', 3000).plan; assert.equal(whole(p), 40e6); const now = spaces(p).find((s) => s.room!.id === left.id)!; assert.equal(Math.round(boxOf(now.clear).w), 3000); const tight = resizeRoom(p, left.id, 'w', 9000); assert.match(tight.notes.join(' '), /another wall is in the way/); assert.throws(() => resizeRoom(p, left.id, 'w', 10), /between 30 cm/);
  const top = wallAt(p, 1000, 0), more = lengthen(p, top.id, 3500, ends(p, top)[1].x > ends(p, top)[0].x ? 'b' : 'a').plan; assert.equal(whole(more), 40e6); assert.equal(Math.round(lengthOf(more, wallAt(more, 1000, 0))), 3500);
});
test('rooms are cut and joined, also across corners', () => {
  let p = box(0, 0, 9000, 6000, 'A'); p = splitRoom(p, p.rooms[0].id, 'x').plan; const [l, r] = spaces(p).sort((a, b) => a.heart.x - b.heart.x); p = splitRoom(p, r.room!.id, 'y').plan; assert.equal(spaces(p).length, 3); const low = spaces(p).find((s) => s.heart.x > 4500 && s.heart.y > 3000)!, j = joinRooms(p, l.room!.id, low.room!.id); assert.equal(spaces(j.plan).length, 2); assert.equal(whole(j.plan), 54e6); assert.equal(spaces(j.plan)[0].line.length, 6, 'an L'); const top = spaces(p).find((s) => s.heart.x > 4500 && s.heart.y < 3000)!; assert.throws(() => joinRooms(p, top.room!.id, 'nothing'), /isn’t there/);
});
test('a line that is no wall parts two spaces, and has no thickness', () => {
  let p = drawWall(box(0, 0, 8000, 4000, 'Living'), { x: 5000, y: 0 }, { x: 5000, y: 4000 }, 'none').plan; assert.equal(spaces(p).length, 2); const s = spaces(p); assert.equal(Math.round(s.reduce((t, x) => t + x.area, 0)), 7770 * 3770, 'nothing is lost between them'); const w = p.walls.find((x) => x.kind === 'none')!; p = changeWall(p, w.id, { kind: 'inner' }).plan; assert.equal(wallOf(p, w.id)!.thick, 115); assert.equal(Math.round(spaces(p).reduce((t, x) => t + x.area, 0)), (7770 - 115) * 3770);
});
test('walls that stand free in a room, and a room inside a room', () => {
  let p = box(0, 0, 10000, 8000, 'Office'); p = drawWall(p, { x: 0, y: 4000 }, { x: 3000, y: 4000 }).plan; assert.equal(spaces(p).length, 1, 'half a wall closes nothing'); for (const [a, b] of [[[5000, 3000], [7000, 3000]], [[7000, 3000], [7000, 5000]], [[7000, 5000], [5000, 5000]], [[5000, 5000], [5000, 3000]]]) p = drawWall(p, { x: a[0], y: a[1] }, { x: b[0], y: b[1] }).plan; const s = spaces(p); assert.equal(s.length, 2); assert.equal(s[0].holes.length, 1); assert.equal(Math.round(s[0].gross), 80e6 - 4e6); assert.equal(whole(p), 80e6); assert.ok(!(s[0].heart.x > 5000 && s[0].heart.x < 7000 && s[0].heart.y > 3000 && s[0].heart.y < 5000));
});
test('a door stays where it stands when the wall beside it moves, whichever way its own wall was drawn', () => {
  let p = box(0, 0, 6000, 4000, 'Hall', 'living'); p = drawWall(p, { x: 4000, y: 0 }, { x: 4000, y: 4000 }).plan; for (const q of [{ x: 1500, y: 4000 }, { x: 2000, y: 0 }, { x: 5300, y: 0 }, { x: 5200, y: 4000 }]) p = putOpening(p, 'window', q).plan;
  const spots = (q: Plan) => q.openings.map((o) => placeOf(q, o)!.mid).map((m) => [Math.round(m.x), Math.round(m.y)]), was = spots(p), wall = p.walls.find((w) => ends(p, w).every((c) => c.x === 4000))!; for (const by of [300, -300]) { const m = moveWall(p, wall.id, by).plan; assert.deepEqual(spots(m), was); assert.deepEqual(spots(moveWall(m, m.walls.find((w) => ends(m, w).every((c) => c.x !== 0 && c.x !== 6000))!.id, -by).plan), was, 'and back again'); }
  const room = p.rooms.find((r) => r.name === 'Hall')!; assert.deepEqual(spots(resizeRoom(p, room.id, 'w', 3500).plan), was); for (const c of ends(p, p.walls.find((w) => ends(p, w).some((k) => k.x === 6000 && k.y === 0) && ends(p, w).some((k) => k.x === 4000))!)) if (c.x === 6000) { const m = moveCorner(p, c.id, { x: 6400, y: 0 }).plan; assert.deepEqual(spots(m).filter((q) => q[1] === 0), was.filter((q) => q[1] === 0)); }
});
test('a typed width moves the wall inside the building and leaves the outside where it is', () => {
  let p = box(0, 0, 9000, 4000, 'One', 'bed'); p = drawWall(p, { x: 4000, y: 0 }, { x: 4000, y: 4000 }).plan; const right = spaces(p).find((s) => s.heart.x > 4000)!.room!, left = spaces(p).find((s) => s.heart.x < 4000)!.room!, whole = (q: Plan) => boxOf(q.corners);
  for (const [id, to] of [[right.id, 3500], [left.id, 3000], [right.id, 5500]] as const) { const x = resizeRoom(p, id, 'w', to); assert.deepEqual(whole(x.plan), whole(p)); const c = spaces(x.plan).find((s) => s.room!.id === id)!.clear.map((q) => q.x); assert.ok(Math.abs(Math.max(...c) - Math.min(...c) - to) < 1.5); }
  const deep = resizeRoom(p, left.id, 'h', 3000); assert.ok(whole(deep.plan).h < whole(p).h, 'without a wall inside, an outer one has to move');
});
