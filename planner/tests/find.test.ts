import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { design } from '../engine/design.ts';
import { type Line, findWalls, linesOf, named, squaring, takeOver } from '../engine/find.ts';
import { furnish } from '../engine/furnish.ts';
import { shapeOf } from '../engine/outline.ts';
import type { Plan } from '../engine/plan.ts';
import { type Style, compare, drawn } from './drawn.ts';

/* Walls that are found in drawings whose truth is known. The shares below are what the rules reach today, and may only get better. */
const F = 304.8, plans: Plan[] = ([['2 BHK with two bathrooms and a balcony', 'rect', 30, 38, 0, 0], ['3 BHK, master bedroom with attached bathroom, dining, pooja, utility, staircase', 'L', 40, 46, 12, 16], ['Office with reception, two cabins, meeting room, 12 workstations, pantry, two toilets', 'rect', 52, 38, 0, 0], ['1 BHK', 'rect', 22, 26, 0, 0]] as const).flatMap(([text, shape, w, h, cw, ch]) => design({ text, unit: 'ft', effort: 0.3, many: 2, outline: shapeOf({ corner: 'NE', shape, w: w * F, h: h * F, cw: cw * F, ch: ch * F }) }).options.map((o) => furnish(o.plan, null).plan));
const styles: Record<string, Style> = { 'pens of different width, with a frame': { frame: true }, 'one pen for everything': { frame: true, pens: false }, 'filled walls': { filled: true, frame: true }, 'bare walls': { furnished: false, measured: false }, 'a sheet that lies at a slant': { tilt: 2.5 } };
for (const [name, s] of Object.entries(styles)) test(`walls are found in a CAD drawing: ${name}`, () => {
  let found = 0, right = 0, there = 0, all = 0; for (const p of plans) { const c = compare(takeOver(null, findWalls(drawn(p, s))), p, s.tilt); found += c.found / plans.length; right += c.right / plans.length; there += c.there; all += c.openings; }
  assert.ok(found > 0.94, `${Math.round(found * 100)} % of the walls were found`); assert.ok(right > 0.94, `${Math.round(right * 100)} % of what was found is a wall`); assert.ok(there / all > 0.92, `${there} of ${all} doors and windows`);
});
test('a scanned drawing without any lines of its own', () => {
  // The drawing is put down in dots of 10 mm, as a scanner sees it.
  const p = plans[0], l = drawn(p, { frame: false }), x = l.flatMap((q) => q.points.map((a) => a.x)), y = l.flatMap((q) => q.points.map((a) => a.y)), mm = 10, x0 = Math.min(...x) - 300, y0 = Math.min(...y) - 300, w = Math.ceil((Math.max(...x) + 300 - x0) / mm), h = Math.ceil((Math.max(...y) + 300 - y0) / mm), ink = new Uint8Array(w * h);
  for (const q of l) q.points.slice(1).forEach((b, i) => { const a = q.points[i], n = Math.ceil(Math.hypot(b.x - a.x, b.y - a.y) / mm) + 1, fat = (q.pen ?? 0) > 0.5 ? 1 : 0; for (let k = 0; k <= n; k++) for (let u = 0; u <= fat; u++) for (let v = 0; v <= fat; v++) ink[(Math.round((a.y + ((b.y - a.y) * k) / n - y0) / mm) + v) * w + Math.round((a.x + ((b.x - a.x) * k) / n - x0) / mm) + u] = 1; });
  const f = findWalls(linesOf(ink, w, h, mm), 2.4 * mm); for (const k of f.walls) for (const q of [k.a, k.b]) { q.x += x0; q.y += y0; } for (const o of f.openings) for (const q of [o.side, o.hinge]) if (q) { q.x += x0; q.y += y0; } const c = compare(takeOver(null, f), p); assert.ok(c.found > 0.8 && c.right > 0.95, JSON.stringify(c)); assert.ok(c.there >= c.openings * 0.55, JSON.stringify(c));
});
test('a real PDF of a made-up builder, as the page reads it', () => {
  const l = JSON.parse(readFileSync(new URL('./fixtures/builder.json', import.meta.url), 'utf8')) as Line[], f = findWalls(l), p = takeOver(null, f); assert.equal(f.walls.length, 12); assert.equal(p.rooms.length, 7); const kinds = Map.groupBy(p.openings, (o) => o.kind); assert.deepEqual([kinds.get('window')?.length, kinds.get('door')?.length, kinds.get('slide')?.length], [6, 6, 1]); assert.deepEqual(p.openings.filter((o) => o.kind === 'door').map((o) => Math.round(o.w / 10) * 10).sort((a, b) => a - b), [750, 750, 900, 900, 900, 1050]);
});
test('rooms take the names that are written in them, and measures aren’t names', () => {
  const p = structuredClone(plans[3]); const s = p.rooms.map((r) => ({ ...r })); const words = s.flatMap((r, i) => [{ s: ['BED ROOM 1', 'LIVING / DINING', 'TOILET', `KITCHEN 8'0"X10'0"`][i] ?? 'Store', at: { x: r.at.x - 200, y: r.at.y } }, { s: `12'-0" x 10'-6"`, at: { x: r.at.x - 200, y: r.at.y + 200 } }]); const n = named(p, words); assert.equal(n, p.rooms.length); assert.ok(p.rooms.some((r) => r.name === 'Bedroom 1' && r.kind === 'bed'), p.rooms.map((r) => r.name).join()); assert.ok(p.rooms.some((r) => r.name === 'Kitchen' && r.kind === 'kitchen'), p.rooms.map((r) => r.name).join()); assert.ok(p.rooms.every((r) => !/\d'/.test(r.name)));
});
test('nothing, a single line and scribble give nothing, and no error', () => {
  assert.deepEqual(findWalls([]), { walls: [], openings: [] }); assert.equal(findWalls([{ points: [{ x: 0, y: 0 }, { x: 5000, y: 0 }] }]).walls.length, 0); let k = 7; const r = () => (k = (k * 16807) % 2147483647) / 2147483647; const f = findWalls(Array.from({ length: 400 }, () => ({ points: Array.from({ length: 2 + Math.floor(r() * 9) }, () => ({ x: r() * 20000, y: r() * 20000 })) }))); assert.ok(f.walls.length < 5); assert.doesNotThrow(() => takeOver(null, f));
});
test('four corners of a photograph become a straight rectangle', () => {
  const c = [{ x: 144, y: 348 }, { x: 1413, y: 323 }, { x: 1438, y: 1806 }, { x: 157, y: 1815 }], m = squaring(c, 9230, 10730)!; const at = (x: number, y: number) => { const z = m[6] * x + m[7] * y + 1; return { x: (m[0] * x + m[1] * y + m[2]) / z, y: (m[3] * x + m[4] * y + m[5]) / z }; }; [[0, 0], [9230, 0], [9230, 10730], [0, 10730]].forEach(([x, y], i) => { const q = at(x, y); assert.ok(Math.hypot(q.x - c[i].x, q.y - c[i].y) < 0.01); }); assert.equal(squaring([{ x: 0, y: 0 }, { x: 1, y: 0 }, { x: 2, y: 0 }, { x: 3, y: 0 }], 100, 100), null);
});
