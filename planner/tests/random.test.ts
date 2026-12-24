import assert from 'node:assert/strict';
import { test } from 'node:test';
import { changes } from '../engine/changes.ts';
import { checks } from '../engine/checks.ts';
import { usualPoints } from '../engine/electric.ts';
import { design } from '../engine/design.ts';
import { Cannot, type Done, changeOpening, changeWall, drawWall, joinRooms, lengthen, moveCorner, moveWall, putOpening, removeWall, resizeRoom, splitRoom } from '../engine/edit.ts';
import { furnish } from '../engine/furnish.ts';
import { far } from '../engine/geometry.ts';
import { scene } from '../engine/model.ts';
import { shapeOf } from '../engine/outline.ts';
import { page } from '../engine/paper.ts';
import { type Plan, ends, lengthOf, placeOf, spaces, wallOf } from '../engine/plan.ts';
import { newProject, openProject, saveProject } from '../engine/project.ts';
import { quantities } from '../engine/quantities.ts';

/* Plans that are changed at random, step by step. After every step the plan has to be sound: this is what no list of examples can cover. SEED and STEPS choose others. */
const SEED = Number(process.env.SEED ?? 11), STEPS = Number(process.env.STEPS ?? 160);
function dice(seed: number): () => number { let k = (seed * 48271) % 2147483647 || 1; return () => (k = (k * 16807) % 2147483647) / 2147483647; }
const F = 304.8, BRIEFS: [string, 'rect' | 'L', number, number][] = [['2 BHK with two bathrooms and a balcony', 'rect', 30, 38], ['3 BHK, master bedroom with attached bathroom, dining, staircase', 'L', 40, 46], ['Office with reception, two cabins, 8 workstations, pantry, toilet', 'rect', 44, 32]];

const w0 = (w: Plan['walls'][number], p: Plan): string => ends(p, w).map((c) => `${Math.round(c.x)},${Math.round(c.y)}`).join(' – ');
const square = (p: Plan): boolean => p.walls.every((w) => { const [a, b] = ends(p, w); return Math.abs(a.x - b.x) < 1 || Math.abs(a.y - b.y) < 1; });
function sound(p: Plan, after: string): void {
  const say = (s: string) => `${s}, after: ${after}`, ids = new Set<string>(); for (const l of [p.corners, p.walls, p.openings, p.rooms, p.items, p.columns]) for (const x of l) { assert.ok(!ids.has(x.id), say(`the mark ${x.id} is there twice`)); ids.add(x.id); }
  for (const c of p.corners) assert.ok(Number.isFinite(c.x) && Number.isFinite(c.y), say('a corner is nowhere')); for (const w of p.walls) { assert.ok(p.corners.some((c) => c.id === w.a) && p.corners.some((c) => c.id === w.b), say('a wall leads to nothing')); assert.ok(lengthOf(p, w) > 0.5, say('a wall has no length')); }
  for (const o of p.openings) { const w = wallOf(p, o.wall); assert.ok(w, say('an opening stands in nothing')); assert.notEqual(w.kind, 'none', say('an opening stands in a line')); assert.ok(o.at - o.w / 2 > -1 && o.at + o.w / 2 < lengthOf(p, w) + 1, say(`an opening of ${Math.round(o.w)} at ${Math.round(o.at)} sticks out of its wall of ${Math.round(lengthOf(p, w))}`)); }
  for (const w of p.walls) { const on = p.openings.filter((o) => o.wall === w.id).sort((a, b) => a.at - b.at); on.forEach((o, i) => { if (i) assert.ok(o.at - o.w / 2 >= on[i - 1].at + on[i - 1].w / 2 - 1, say('two openings lie on each other')); }); }
  const s = spaces(p); assert.equal(s.length, p.rooms.length, say('every space is a room')); assert.ok(s.every((x) => x.room), say('a space has no name')); assert.equal(new Set(s.map((x) => x.room!.id)).size, s.length, say('two spaces share a room'));
}

for (const [i, [text, shape, w, h]] of BRIEFS.entries()) test(`a plan stays sound through ${STEPS} changes at random: ${text}`, () => {
  const r = dice(SEED * 100 + i), one = <T>(l: T[]): T => l[Math.floor(r() * l.length)], start = furnish(design({ text, unit: 'ft', effort: 0.3, many: 1, outline: shapeOf({ shape, corner: 'NE', w: w * F, h: h * F, cw: 12 * F, ch: 16 * F }) }).options[0].plan, null).plan; let p = start, done = 0; sound(p, 'the layout');
  for (let n = 0; n < STEPS; n++) {
    if (p.walls.length < 6 || p.rooms.length < 2) p = start; const wall = one(p.walls), room = one(p.rooms), o = p.openings.length ? one(p.openings) : null, c = one(p.corners), by = Math.round((r() - 0.5) * 2600), at = { x: Math.round(r() * w * F), y: Math.round(r() * h * F) }; let what = '', x: Done | null = null;
    try {
      switch (Math.floor(r() * 12)) {
        case 0: case 1: { what = `move wall ${wall.id} by ${by}`; const spots = p.openings.map((q) => ({ id: q.id, wall: q.wall, m: placeOf(p, q)!.mid })); x = moveWall(p, wall.id, by, r() < 0.7); const [a, b] = ends(p, wall), lying = Math.abs(a.y - b.y) < 1; for (const q of spots) { const k = x.plan.openings.find((y) => y.id === q.id), mine = wallOf(p, q.wall)!, [d, e] = ends(p, mine), across = lying ? Math.abs(d.x - e.x) < 1 : Math.abs(d.y - e.y) < 1, m = k && placeOf(x.plan, k)!.mid; if (m && across && square(p) && p.openings.filter((y) => y.wall === q.wall).length === 1 && x.plan.openings.filter((y) => y.wall === k.wall).length === 1 && far(m, q.m) > 2) { const l = lengthOf(x.plan, wallOf(x.plan, k.wall)!); assert.ok(k.at - k.w / 2 < 130 || k.at + k.w / 2 > l - 130, `an opening moved by ${Math.round(far(m, q.m))} mm without need, from ${Math.round(q.m.x)},${Math.round(q.m.y)} to ${Math.round(m.x)},${Math.round(m.y)}, wide ${Math.round(k.w)}, in a wall of ${Math.round(l)} at ${Math.round(k.at)}, was ${Math.round(lengthOf(p, mine))} at ${Math.round(p.openings.find((y) => y.id === q.id)!.at)}, after: ${what}, ${w0(wall, p)}`); } } break; }
        case 2: what = `corner ${c.id}`; x = moveCorner(p, c.id, { x: c.x + by / 3, y: c.y + Math.round((r() - 0.5) * 500) }); break;
        case 3: what = `divide ${room.name}`; x = splitRoom(p, room.id, r() < 0.5 ? 'x' : 'y'); break;
        case 4: { const s = spaces(p).find((q) => q.room?.id === room.id)!, beside = spaces(p).filter((q) => q !== s && q.walls.some((v) => s.walls.some((u) => u.id === v.id))); if (!beside.length) break; const other = one(beside); what = `join ${room.name} and ${other.room!.name}`; x = joinRooms(p, room.id, other.room!.id); break; }
        case 5: { const kind = one(['door', 'window', 'gap', 'double', 'slide'] as const), [a, b] = ends(p, wall), t = r(); what = `a ${kind}`; x = putOpening(p, kind, { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t }); break; }
        case 6: if (o) { what = 'change an opening'; x = changeOpening(p, o.id, { w: 450 + Math.round(r() * 2200), at: Math.round(r() * 5000) }); } break;
        case 7: what = 'take a wall away'; x = removeWall(p, wall.id); break;
        case 8: what = `${room.name} ${r() < 0.5 ? 'w' : 'h'}`; x = resizeRoom(p, room.id, what.endsWith('w') ? 'w' : 'h', 900 + Math.round(r() * 5000), r() < 0.5); break;
        case 9: what = 'lengthen'; x = lengthen(p, wall.id, 800 + Math.round(r() * 5000), r() < 0.5 ? 'a' : 'b'); break;
        case 10: what = 'a wall across'; x = drawWall(p, at, { x: r() < 0.5 ? at.x : Math.round(r() * w * F), y: r() < 0.5 ? at.y : Math.round(r() * h * F) }, one(['inner', 'outer', 'none', 'rail'] as const)); break;
        default: what = 'kind of a wall'; x = changeWall(p, wall.id, { kind: one(['inner', 'outer', 'none', 'rail'] as const) });
      }
    } catch (e) { if (!(e instanceof Cannot)) throw e; assert.match(e.message, /^[A-Z“].*[.]$/, `a reason is a sentence: ${e.message}`); continue; }
    if (!x) continue; const old = JSON.stringify(p); sound(x.plan, `step ${n}, ${what}`); assert.equal(JSON.stringify(p), old, 'the plan before it is untouched'); if (x.plan.walls.length < 160) p = x.plan; done++;
    if (n % 16 === 0) { const j = newProject('Random', 'ft'); j.plans[0].plan = p; assert.deepEqual(openProject(saveProject(j)).project.plans[0].plan, JSON.parse(JSON.stringify(p))); quantities(p, 3000); checks(p, 'ft'); page(j); scene(p); changes(start, p); const wired = usualPoints(p).plan; for (const i of wired.items) assert.ok([i.x, i.y, i.a].every(Number.isFinite)); page({ ...j, plans: [{ ...j.plans[0], plan: wired }] }, 'points'); for (const s of spaces(p)) assert.ok(s.area >= 0 && s.area <= s.gross + 1, `a floor of ${s.area} in ${s.gross}, after step ${n}, ${what}`); }
  }
  assert.ok(done > STEPS * 0.4, `${done} of ${STEPS} changes went through`);
});
