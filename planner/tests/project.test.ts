import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { test } from 'node:test';
import { design } from '../engine/design.ts';
import { furnish } from '../engine/furnish.ts';
import { spaces } from '../engine/plan.ts';
import { NotAPlan, newProject, openProject, saveProject } from '../engine/project.ts';

const R = (w: number, h: number) => [{ x: 0, y: 0 }, { x: w, y: 0 }, { x: w, y: h }, { x: 0, y: h }];
test('a project comes back as it was saved', () => {
  const p = newProject('A flat'), d = design({ text: '2 BHK with two bathrooms', outline: R(9000, 11000), effort: 0.3 }); p.plans[0].plan = furnish(d.options[0].plan, d.brief).plan; const back = openProject(saveProject(p)); assert.equal(back.from, 2); assert.deepEqual(back.project.plans, p.plans); assert.equal(back.project.title, 'A flat');
});
test('a broken, foreign or dangerous file is refused with a reason, and never half opened', () => {
  const good = JSON.parse(saveProject(newProject())), bad = (how: (x: any) => void) => { const x = structuredClone(good); how(x); return JSON.stringify(x); };
  for (const [text, why] of [['', /cut off/], ['{"version":2', /cut off/], ['[]', /isn’t a Roomwright/], ['{"version":9}', /newer/], ['{"hello":1}', /isn’t a Roomwright/], [bad((x) => { x.plans = []; }), /no plan/], [bad((x) => { x.plans[0].plan.corners = [{ id: 'a', x: 'far', y: 0 }]; }), /number/], [bad((x) => { x.plans[0].plan.walls = [{ id: 'w', a: 'p', b: 'q', thick: 100, kind: 'inner' }]; }), /corner that isn’t there/], [bad((x) => { x.title = 'x'.repeat(500); }), /too long/], [bad((x) => { x.underlay = { name: 'x', image: 'https://example.com/x.png', w: 10, h: 10, x: 0, y: 0, scale: 1 }; }), /picture below/], [bad((x) => { x.plans[0].plan.items = Array(9000).fill({}); }), /too many/]] as const) assert.throws(() => openProject(text), (e: Error) => e instanceof NotAPlan && why.test(e.message), text.slice(0, 60));
  // A piece that nobody knows becomes a plain box instead of an empty place.
  const odd = openProject(bad((x) => { x.plans[0].plan.items = [{ id: 'i', key: 'constructor', name: 'Odd', x: 0, y: 0, w: 100, h: 100, a: 0 }]; })); assert.equal(odd.project.plans[0].plan.items[0].key, 'rect');
});
test('files of the first Roomwright open, with their rooms, doors, furniture, blocks and saved designs', { skip: !existsSync(new URL('./fixtures/Two-Bedroom.roomwright.json', import.meta.url)) }, () => {
  for (const [name, rooms] of [['Two-Bedroom', 7], ['Guest-Suite', 0], ['Studio-Office', 0]] as const) {
    const raw = readFileSync(new URL(`./fixtures/${name}.roomwright.json`, import.meta.url), 'utf8'), was = JSON.parse(raw), { project, from } = openProject(raw), p = project.plans[0].plan; assert.equal(from, 1); assert.equal(spaces(p).length, was.rooms.length, name); if (rooms) assert.equal(was.rooms.length, rooms); assert.equal(p.items.length, was.items.length); assert.equal(p.openings.length, was.openings.length); assert.equal(project.pieces.length, was.blocks.length); assert.equal(project.plans.length, 1 + (was.options?.length ?? 0));
    for (const r of was.rooms) { const s = spaces(p).find((x) => x.room?.name === r.name)!; assert.ok(s, r.name); assert.ok(Math.abs(s.gross - r.w * r.h) < 2000 * 10, `${r.name} has the same floor`); } assert.deepEqual(openProject(saveProject(project)).project.plans, project.plans);
  }
});
