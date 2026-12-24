import assert from 'node:assert/strict';
import { test } from 'node:test';
import { inflateRawSync } from 'node:zlib';
import { NoCad, pieceFrom, readCad } from '../engine/cadread.ts';
import { checks } from '../engine/checks.ts';
import { changes } from '../engine/changes.ts';
import { box, drawWall, moveWall, outline, putOpening } from '../engine/edit.ts';
import { doorRows, dxf, quantityBook } from '../engine/files.ts';
import { area, boxOf } from '../engine/geometry.ts';
import { glb, normal, scene, triangles } from '../engine/model.ts';
import { rim, shapeOf } from '../engine/outline.ts';
import { bestScale, choice, page, scaleOfSheet, widthOf } from '../engine/paper.ts';
import { writePDF } from '../engine/pdf.ts';
import type { Plan } from '../engine/plan.ts';
import { type Project, newProject, openProject, saveProject } from '../engine/project.ts';
import { quantities } from '../engine/quantities.ts';
import { svg } from '../engine/svg.ts';
import { floorText, roughly } from '../engine/units.ts';

/* What leaves the program: the sheet, the workbook, the CAD drawing, the picture and the model. Figures are worked out by hand here. */
/** Two rooms side by side in a box of 6 by 4 metres, measured along the middle of the walls, with a door between them, a front door and a window. */
function sample(): Project {
  let p: Plan = box(0, 0, 6000, 4000, 'Hall', 'living'); p = drawWall(p, { x: 4000, y: 0 }, { x: 4000, y: 4000 }).plan; p.rooms.find((r) => r.name === 'Room')!.name = 'Bed & bath <b>'; p = putOpening(p, 'door', { x: 4000, y: 2000 }).plan; p = putOpening(p, 'door', { x: 1500, y: 4000 }, { w: 1000 }).plan; p = putOpening(p, 'window', { x: 2000, y: 0 }).plan;
  p.items.push({ id: 's', key: 'sofa', name: 'Sofa', x: 1500, y: 700, w: 2120, h: 900, a: 0, flip: false }, { id: 't', key: 'side', name: 'Bedside table', x: 5600, y: 600, w: 450, h: 430, a: 0, flip: false }, { id: 'u', key: 'side', name: 'Bedside table', x: 5600, y: 3400, w: 450, h: 430, a: 0, flip: false });
  const x = newProject('Sample', 'm'); x.plans[0].plan = p; x.sheet = { ...x.sheet, project: 'Villa (test) \\ नमूना', client: 'Somebody', height: 3000, known: true }; return x;
}
const text = (b: Uint8Array) => Buffer.from(b).toString('latin1');

test('floors, skirting and walls are what somebody with a tape would find', () => {
  const q = quantities(sample().plans[0].plan, 3000), hall = q.rooms.find((r) => r.name === 'Hall')!, bed = q.rooms.find((r) => r !== hall)!;
  // The hall: 4000 − 115 − 57.5 by 4000 − 230. Doors of 0.9 and 1.0 m, a window of 1.2 × 1.2 m.
  assert.ok(Math.abs(hall.floor - 3.8275 * 3.77) < 1e-6); assert.ok(Math.abs(hall.skirting - (2 * (3.8275 + 3.77) - 1.9)) < 1e-6); assert.ok(Math.abs(hall.walls - (2 * (3.8275 + 3.77) * 3 - 1.9 * 2.1 - 1.44)) < 1e-6); assert.deepEqual([hall.doors, hall.windows, bed.doors, bed.windows], [2, 1, 1, 0]);
  assert.ok(Math.abs(bed.floor - 1.8275 * 3.77) < 1e-6); assert.ok(Math.abs(q.whole.built - 6.23 * 4.23) < 1e-6, `${q.whole.built}`); const l = outline(shapeOf({ shape: 'L', corner: 'NE', w: 10000, h: 8000, cw: 3000, ch: 2000 })); assert.ok(Math.abs(quantities(l, 3000).whole.built - (10.23 * 8.23 - 3 * 2)) < 1e-6, 'an L is measured over its corners, too'); assert.deepEqual(q.openings.map((o) => [o.mark, o.kind, o.w, o.count]), [['D1', 'Door', 1000, 1], ['D2', 'Door', 900, 1], ['W1', 'Window', 1200, 1]]); assert.deepEqual(q.pieces.map((i) => [i.name, i.count]), [['Bedside table', 2], ['Sofa', 1]]);
});
test('on the sheet, four metres at 1:50 are eighty millimetres', () => {
  const p = sample(), g = page(p); assert.equal(scaleOfSheet(p), 50); assert.equal(g.problem, null); assert.deepEqual([g.w, g.h], [420, 297]);
  // The outside of the house: 6230 by 4230 mm.
  const black = g.ink.filter((k) => k.t === 'fill' && k.fill === '#1f1f1f' && k.points!.length === 4).flatMap((k) => k.points!).filter((q) => q.x < 340), b = boxOf(black); assert.ok(Math.abs(b.w - 6230 / 50) < 0.3 && Math.abs(b.h - 4230 / 50) < 0.3, `${b.w} × ${b.h}`);
  const words = g.ink.filter((k) => k.t === 'text').map((k) => k.s); for (const w of ['Hall', '1:50 on A3', 'D1', 'D2', 'W1', 'Doors and windows', '6.23 m', '4.23 m', 'N']) assert.ok(words.includes(w), w); for (const k of g.ink) for (const q of k.points ?? [k.at!]) assert.ok(q.x >= 0 && q.y >= 0 && q.x <= g.w && q.y <= g.h, 'nothing falls off the paper');
  assert.match(page({ ...p, sheet: { ...p.sheet, scale: 20, own: true, paper: 'A4' } }).problem ?? '', /doesn’t fit on A4\. Take 1:\d+, or take A\d/); assert.ok(bestScale(p, 'A4')! >= 50); assert.match(page(newProject()).problem ?? '', /nothing on the plan/);
});
test('the PDF is whole: every object lies where its list says, and one unit is one millimetre', () => {
  const p = sample(), painted: string[] = [], b = writePDF([page(p), page(p)], { title: 'Sample', by: 'नाम' }, (s) => { painted.push(s); return { w: 2, h: 1, rgb: new Uint8Array(6), alpha: new Uint8Array([255, 0]), mm: [4, 2], base: 0.5 }; }), t = text(b), start = Number(/startxref\n(\d+)/.exec(t)![1]); assert.ok(t.startsWith('%PDF-1.5')); assert.equal(t.slice(start, start + 4), 'xref');
  const rows = t.slice(start).split('\n').slice(3).filter((r) => / 00000 n $/.test(r)); rows.forEach((r, i) => assert.ok(t.startsWith(`${i + 1} 0 obj\n`, Number(r.slice(0, 10))), `object ${i + 1}`)); for (const m of t.matchAll(/\/Length (\d+) >>\nstream\n/g)) assert.equal(t.slice(m.index + m[0].length + Number(m[1]), m.index + m[0].length + Number(m[1]) + 10), '\nendstream');
  assert.equal([...t.matchAll(/\/Type \/Page /g)].length, 2); assert.match(t, /MediaBox \[0 0 1190\.551 841\.89\]/); assert.match(t, /2\.835 0 0 -2\.835 0 841\.89 cm/); assert.match(t, /PrintScaling \/None/); assert.ok(painted.some((s) => /नमूना/.test(s)), 'letters that the PDF doesn’t have come as a picture'); assert.ok(widthOf('Hall', 10, false) > 16 && widthOf('Hall', 10, false) < 20);
});
test('the workbook opens, and nothing in it is a formula or breaks its file', () => {
  const b = Buffer.from(quantityBook(sample(), sample().plans[0].plan)), files = new Map<string, string>(); let at = 0; while (b.readUInt32LE(at) === 0x04034b50) { const n = b.readUInt16LE(at + 26), size = b.readUInt32LE(at + 18), how = b.readUInt16LE(at + 8), name = b.toString('utf8', at + 30, at + 30 + n), body = b.subarray(at + 30 + n, at + 30 + n + size); files.set(name, (how ? inflateRawSync(body) : body).toString('utf8')); at += 30 + n + size; }
  assert.equal(b.readUInt32LE(b.length - 22), 0x06054b50); assert.equal(files.size, 9); const rooms = files.get('xl/worksheets/sheet1.xml')!; assert.match(rooms, /Bed &amp; bath &lt;b&gt;/); assert.doesNotMatch([...files.values()].join(''), /<f>|<b>[^<]/); assert.match(rooms, /<v>14\.43<\/v>/); assert.match(files.get('xl/worksheets/sheet2.xml')!, /Front|Door/); assert.match(files.get('xl/worksheets/sheet4.xml')!, /3\.00 m\./);
});
test('the CAD drawing is in millimetres, reads back, and keeps its size', () => {
  const p = sample(), t = dxf(p, p.plans[0].plan); assert.match(t, /\$INSUNITS\r\n70\r\n4\r\n/); const c = readCad(t), l = c.lines(); assert.equal(c.unit, 1); assert.deepEqual(l.left, ['text']); const walls = l.lines.filter((_, i) => l.layers[i] === 'WALLS'), b = boxOf(walls.flat()); assert.ok(Math.abs(b.w - 6230) < 1 && Math.abs(b.h - 4230) < 1); for (const n of ['WALLS', 'OPENINGS', 'GLASS', 'FURNITURE']) assert.ok(l.layers.includes(n), n);
  assert.throws(() => readCad('AC1032 binary'), NoCad); assert.throws(() => readCad('hello'), NoCad); const bent = readCad(['0', 'SECTION', '2', 'ENTITIES', '0', 'LWPOLYLINE', '8', '0', '70', '1', '10', '0', '20', '0', '42', '1', '10', '2', '20', '0', '42', '1', '0', 'LINE', '8', '0', '10', '0', '20', '0', '11', '2', '21', '0', '0', 'ENDSEC', '0', 'EOF'].join('\n')); const s = pieceFrom('Round', bent.lines().lines, 500, 'own-1'); assert.ok(Math.abs(s.w - 1000) <= 1 && Math.abs(s.h - 1000) <= 1, 'two half circles make a circle of one metre'); const round = openProject(saveProject({ ...p, pieces: [s] })).project.pieces[0]; assert.equal(round.name, 'Round');
});
test('the picture names nothing that could run', () => { const s = svg(sample().plans[0].plan, { unit: 'm' }); assert.match(s, /^<svg xmlns/); assert.doesNotMatch(s, /<b>|<script|javascript/i); assert.match(s, /Bed &#38; bath &#60;b&#62;/); });
test('the model stands on its floor, looks outwards and is as large as the house', () => {
  const p = sample().plans[0].plan, f = scene(p, [], 3000, 3000), all = f.flatMap((x) => x.points), b = boxOf(all.map(([x, y]) => ({ x, y }))), top = Math.max(...all.map((q) => q[2])); assert.ok(Math.abs(b.w - 6230) < 80 && Math.abs(b.h - 4230) < 1000); assert.equal(top, 3000); const floor = f.filter((x) => x.pattern === 'tile' || x.pattern === 'wood'), size = floor.flatMap(triangles).reduce((t, [a, c, d]) => t + Math.abs((c[0] - a[0]) * (d[1] - a[1]) - (c[1] - a[1]) * (d[0] - a[0])) / 2, 0); assert.ok(Math.abs(size - 24e6) < 1000, 'the floors fill the outline'); assert.ok(floor.every((x) => Math.abs(normal(x.points)[2]) > 0.99));
  const g = Buffer.from(glb(f)); assert.equal(g.toString('latin1', 0, 4), 'glTF'); assert.equal(g.readUInt32LE(8), g.length); const doc = JSON.parse(g.toString('utf8', 20, 20 + g.readUInt32LE(12))); assert.equal(doc.accessors[0].count + (doc.accessors[2]?.count ?? 0), g.readUInt32LE(20 + g.readUInt32LE(12)) / 16); assert.ok(Math.abs(doc.accessors[0].max[1] - 3) < 1e-6, 'three metres high');
  const hole = triangles({ points: [[0, 0, 0], [10, 0, 0], [10, 10, 0], [0, 10, 0]], holes: [[[4, 4, 0], [6, 4, 0], [6, 6, 0], [4, 6, 0]]], color: '#ffffff', pattern: 'plain' }).reduce((t, [a, c, d]) => t + Math.abs((c[0] - a[0]) * (d[1] - a[1]) - (c[1] - a[1]) * (d[0] - a[0])) / 2, 0); assert.ok(Math.abs(hole - 96) < 1e-6, `${hole}`);
});
test('the four shapes of a floor, and the outline of what is drawn', () => {
  const size = (shape: 'rect' | 'L' | 'T' | 'U', corner: 'NE' | 'SW' = 'NE') => Math.abs(area(shapeOf({ shape, corner, w: 10000, h: 8000, cw: 3000, ch: 2000 }))) / 1e6; assert.deepEqual([size('rect'), size('L'), size('L', 'SW'), size('T'), size('U')], [80, 74, 74, 68, 74]); const r = rim(sample().plans[0].plan)!; assert.equal(r.length, 4); assert.equal(Math.abs(area(r)), 24e6); assert.equal(rim(newProject().plans[0].plan), null);
});
test('sentences speak in the unit of the plan', () => {
  assert.deepEqual([roughly(600, 'ft'), roughly(610, 'ft'), roughly(300, 'ft'), roughly(711, 'ft'), roughly(600, 'm'), roughly(1200, 'm'), roughly(600, 'mm')], [`2'-0"`, `2'-0"`, `1'-0"`, `2'-4"`, '60 cm', '1.2 m', '600 mm']); assert.deepEqual([floorText(24, 'ft'), floorText(9.5, 'm'), floorText(24, 'm')], ['258 sq ft', '9.5 m²', '24 m²']);
  const p = sample().plans[0].plan; p.items = p.items.filter((i) => i.key !== 'sofa'); p.items.push({ id: 'w', key: 'wardrobe', name: 'Wardrobe', x: 3000, y: 3500, w: 1800, h: 600, a: 180, flip: false }, { id: 'v', key: 'tv', name: 'TV unit', x: 3000, y: 2900, w: 1600, h: 385, a: 0, flip: false }); assert.ok(checks(p, 'ft').some((i) => /2'-4"/.test(i.words)) && !checks(p, 'ft').some((i) => /\d (?:cm|m)\b/.test(i.words))); assert.ok(checks(p, 'm').some((i) => /70 cm/.test(i.words)));
});
test('doors as rows for an estimate', () => { const p = sample(), t = doorRows({ ...p, unit: 'ft' }, p.plans[0].plan).split('\n').map((r) => r.split('\t')); assert.deepEqual(t[0], ['Reference', 'Room', 'Number', 'Frame width', 'Frame height', 'Note']); assert.deepEqual(t.slice(1).map((r) => [r[0], r[2], r[3], r[4]]), [['D1', '1', `3'-3¼"`, `6'-10¾"`], ['D2', '1', `2'-11½"`, `6'-10¾"`]]); assert.equal(doorRows(newProject(), newProject().plans[0].plan), ''); });
test('what is pulled down and what is new, stretch by stretch', () => {
  const a = sample().plans[0].plan, wall = a.walls.find((w) => { const [c, d] = [w.a, w.b].map((k) => a.corners.find((x) => x.id === k)!); return c.x === 4000 && d.x === 4000; })!, moved = moveWall(a, wall.id, 500 * (a.corners.find((c) => c.id === wall.b)!.y > a.corners.find((c) => c.id === wall.a)!.y ? -1 : 1)).plan, x = changes(a, moved);
  assert.deepEqual([x.gone.length, x.fresh.length], [1, 1]); assert.ok(Math.abs(x.pulled - 4) < 0.3 && Math.abs(x.built - 4) < 0.3, `${x.pulled} ${x.built}`); assert.deepEqual([x.doorsGone, x.doorsNew], [1, 1]); const same = changes(a, structuredClone(a)); assert.deepEqual([same.gone, same.fresh, same.doorsGone], [[], [], 0]);
  // Half a wall goes: only that half is counted.
  const half = splitWall(a); const y = changes(a, half); assert.ok(Math.abs(y.pulled - 2) < 0.25 && y.built === 0, `${y.pulled} ${y.built}`);
  const p = sample(); p.plans.push({ id: 'two', name: 'New', plan: moved, brief: '', about: '' }); const g = page({ ...p, now: 'two', sheet: { ...p.sheet, against: p.plans[0].id } }), words = g.ink.filter((k) => k.t === 'text').map((k) => k.s!); assert.ok(words.some((w) => /^pulled down, 3\.\d\d m|^pulled down, 4\.\d\d m/.test(w)), words.join('|')); assert.ok(words.includes('compared with Plan 1')); assert.ok(g.ink.some((k) => k.color === '#b3261e')); assert.ok(!page({ ...p, sheet: { ...p.sheet, against: p.plans[0].id } }).ink.some((k) => k.color === '#b3261e'), 'a plan is never compared with itself');
});
function splitWall(p: Plan): Plan { const q = structuredClone(p), w = q.walls.find((x) => { const [c, d] = [x.a, x.b].map((k) => q.corners.find((y) => y.id === k)!); return c.x === 4000 && d.x === 4000; })!, low = [w.a, w.b].sort((a, b) => q.corners.find((c) => c.id === b)!.y - q.corners.find((c) => c.id === a)!.y)[0]; q.openings = q.openings.filter((o) => o.wall !== w.id); q.corners.push({ id: 'mid', x: 4000, y: 2000 }); if (w.a === low) w.a = 'mid'; else w.b = 'mid'; return q; }
test('own lines of measure stand on the sheet and in the file, and read from below or from the right', () => {
  const p = sample(); p.plans[0].lines = [{ id: 'l1', a: { x: 1000, y: 1000 }, b: { x: 3400, y: 1000 } }, { id: 'l2', a: { x: 5000, y: 3000 }, b: { x: 5000, y: 1500 } }, { id: 'l3', a: { x: 3000, y: 3000 }, b: { x: 1000, y: 3000 } }]; const back = openProject(saveProject(p)).project; assert.deepEqual(back.plans[0].lines, p.plans[0].lines);
  const words = page(back).ink.filter((k) => k.t === 'text'), of = (s: string) => words.filter((k) => k.s === s); assert.equal(of('2.40 m')[0].turn, 0); assert.equal(of('1.50 m')[0].turn, -90); assert.equal(of('2.00 m')[0].turn, 0, 'drawn from right to left, it still stands upright'); assert.ok(words.some((k) => /^3\.83 m × 3\.77 m$/.test(k.s!)), 'rooms carry their size'); assert.throws(() => openProject(saveProject({ ...p, plans: [{ ...p.plans[0], lines: [{ id: 'x', a: { x: NaN, y: 0 }, b: { x: 1, y: 1 } }] }] })), /line of measure/);
});
test('three plans on one sheet share one scale and stay on the paper', () => {
  const p = sample(); for (const n of ['B', 'C', 'D']) p.plans.push({ ...structuredClone(p.plans[0]), id: n, name: `Option ${n}` }); const g = choice(p, p.plans.map((n) => n.id), (id) => ({ figures: `figures of ${id}`, lines: ['+ A very long sentence that has to be broken into more than one line because the column beside it is needed for the next plan', '– Short'] })); assert.equal(g.problem, null); const words = g.ink.filter((k) => k.t === 'text').map((k) => k.s!); assert.ok(words.includes('Option B') && words.includes('Option C') && !words.includes('Option D'), 'three at most'); assert.ok(words.some((w) => /^1:\d+ on A3\. For choosing/.test(w)));
  for (const k of g.ink) for (const q of k.points ?? [k.at!]) assert.ok(q.x >= 0 && q.y >= 0 && q.x <= g.w && q.y <= g.h); const walls = boxOf(g.ink.filter((k) => k.t === 'fill' && k.fill === '#1f1f1f').flatMap((k) => k.points!)); assert.ok(walls.w < 400); assert.match(choice(newProject(), [], () => ({ figures: '', lines: [] })).problem ?? '', /no plan/);
});
