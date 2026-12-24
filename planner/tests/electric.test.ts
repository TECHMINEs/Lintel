import assert from 'node:assert/strict';
import { test } from 'node:test';
import { PIECES, isPoint, pieceOf } from '../engine/catalogue.ts';
import { checks } from '../engine/checks.ts';
import { design } from '../engine/design.ts';
import { furniture } from '../engine/draw.ts';
import { points, upOf, usualPoints } from '../engine/electric.ts';
import { doorways, furnish } from '../engine/furnish.ts';
import { dxf, quantityBook } from '../engine/files.ts';
import { corners, far, inside, onLine } from '../engine/geometry.ts';
import { electricNumber, page } from '../engine/paper.ts';
import { writePDF } from '../engine/pdf.ts';
import { type Plan, placeOf, spaces } from '../engine/plan.ts';
import { newProject, openProject, saveProject } from '../engine/project.ts';
import { quantities } from '../engine/quantities.ts';

const rect = (w: number, h: number) => [{ x: 0, y: 0 }, { x: w, y: 0 }, { x: w, y: h }, { x: 0, y: h }];
const made: { name: string; plan: Plan }[] = [];
for (const [text, w, h] of [['3 BHK, master bedroom with attached bathroom, common bathroom, dining, balcony, utility', 9144, 12192], ['2 bedrooms, bathroom, living, kitchen', 8000, 9000], ['Office with reception, open office for 12, meeting room, two cabins, pantry, toilet', 14000, 11000], ['Clinic with waiting, two consulting rooms, pharmacy, lab, toilet', 11000, 9000]] as const) {
  const a = design({ text, outline: rect(w, h), many: 3, unit: 'ft' }); for (const o of a.options) { made.push({ name: `${text.slice(0, 12)} ${o.name}, empty`, plan: o.plan }, { name: `${text.slice(0, 12)} ${o.name}, furnished`, plan: furnish(o.plan, a.brief).plan }); }
}

test('the usual points stand where points can stand, in every room of every plan', () => {
  assert.ok(made.length >= 16);
  for (const { name, plan } of made) {
    const { plan: p, put } = usualPoints(plan), dots = p.items.filter(isPoint), all = spaces(p); assert.equal(dots.length, put, name); assert.equal(dots.filter((i) => i.key === 'e-db').length, 1, `${name}: one distribution board`); assert.ok(put > all.length * 2, name);
    for (const i of dots) {
      const d = pieceOf(i.key), s = all.find((x) => inside(i, x.line)); if (i.key === 'e-bell') { assert.equal(s, undefined, `${name}: the bell is outside`); continue; } assert.ok(s, `${name}: ${i.name} is in no room`);
      if (d.stands !== 'wall') { assert.ok(inside(i, s.clear), `${name}: ${i.name} hangs over a wall`); continue; }
      const r = (i.a * Math.PI) / 180, back = { x: i.x + Math.sin(r) * (i.h / 2), y: i.y - Math.cos(r) * (i.h / 2) }, away = Math.min(...s.clear.map((c, k) => onLine(back, c, s.clear[(k + 1) % s.clear.length]).away)); assert.ok(away < 3, `${name}: ${i.name} is ${Math.round(away)} mm from the wall`);
      for (const o of p.openings) { const q = placeOf(p, o)!, l = onLine(back, q.from, q.to); if (l.away > q.thick / 2 + 5 || far(back, q.mid) > o.w / 2 - 5) continue; assert.ok(o.kind === 'window' && (upOf(i)! < o.sill || upOf(i)! > o.sill + o.h), `${name}: ${i.name} sits in a ${o.kind}`); }
      if (i.key === 'e-exhaust') { const w = s.walls.filter((x) => onLine(back, x.from, x.to).away < 200), next = all.find((x) => x !== s && x.walls.some((v) => w.some((u) => u.id === v.id))); assert.ok(!next || ['balcony', 'sitout', 'duct', 'garden', 'lift'].includes(next.room?.kind ?? ''), `${name}: an exhaust fan blows into ${next?.room?.name}`); }
    }
    for (const [n, a] of dots.entries()) for (const b of dots.slice(n + 1)) if (pieceOf(a.key).stands === 'wall' && pieceOf(b.key).stands === 'wall' && all.find((x) => inside(a, x.line)) === all.find((x) => inside(b, x.line))) assert.ok(far(a, b) > 120, `${name}: ${a.name} on ${b.name}`);
    for (const s of all) { if (!s.room || ['duct', 'lift'].includes(s.room.kind)) continue; const mine = dots.filter((i) => inside(i, s.line)); assert.ok(mine.some((i) => PIECES[i.key].point!.lit && i.key !== 'e-fan' && i.key !== 'e-exhaust'), `${name}: ${s.room.name} is dark`); if (['bed', 'master', 'living', 'kitchen', 'cabin'].includes(s.room.kind)) assert.ok(mine.some((i) => ['e-6a', 'e-16a'].includes(i.key)), `${name}: no socket in ${s.room.name}`); }
  }
});
test('a switchboard is never behind an open door where there is another place', () => { let behind = 0, boards = 0; for (const { plan } of made) { const p = usualPoints(plan).plan; for (const s of spaces(p)) for (const i of p.items.filter((x) => x.key === 'e-switch' && inside(x, s.line))) { boards++; if (doorways(p, s).some((d) => d.o.kind === 'door' && inside(i, d.zone))) behind++; } } assert.ok(boards > 60); assert.ok(behind <= boards * 0.05, `${behind} of ${boards}`); });
test('points and furniture leave each other alone', () => {
  const { plan } = made[1], one = usualPoints(plan), p = one.plan; assert.deepEqual(furniture(p), furniture(plan)); assert.deepEqual(checks(p, 'ft').map((x) => x.words), checks(plan, 'ft').map((x) => x.words)); assert.deepEqual(quantities(p, 3000).pieces, quantities(plan, 3000).pieces); assert.equal(quantities(p, 3000).points.reduce((t, o) => t + o.count, 0), one.put);
  assert.equal(usualPoints(p).put, 0, 'what is there stays'); const s = spaces(p).find((x) => x.room?.kind === 'master')!, again = usualPoints(p, s.room!.id, true); assert.ok(again.put > 4); const dots = (x: Plan) => x.items.filter((i) => isPoint(i) && !inside(i, s.line)).length; assert.ok(dots(again.plan) >= dots(p), 'other rooms keep theirs');
  const anew = furnish(p, null, s.room!.id, true).plan; assert.deepEqual(anew.items.filter(isPoint), p.items.filter(isPoint)); const locked = { ...p, items: p.items.map((i) => (i.key === 'e-fan' ? { ...i, lock: true } : i)) }; assert.ok(usualPoints(locked, s.room!.id, true).plan.items.some((i) => i.lock && inside(i, s.line)));
});
test('in feet the heights are in full quarters of a foot', () => { for (const i of usualPoints(made[1].plan, null, false, true).plan.items.filter(isPoint)) { const up = upOf(i, true); if (up !== null) assert.ok(Math.abs(up / 76.2 - Math.round(up / 76.2)) < 1e-6, `${i.name} ${up}`); } });
test('the electrical sheet, the count for Excel and the layer for CAD', () => {
  const p = newProject(); p.plans[0].plan = usualPoints(made[1].plan, null, false, true).plan; p.sheet.number = 'A-07'; const n = p.plans[0].plan.items.filter(isPoint).length, g = page(p, 'points'), words = g.ink.filter((k) => k.t === 'text').map((k) => k.s!); assert.equal(g.problem, null); assert.ok(words.includes('E-07') && words.includes('What the signs mean') && words.includes(String(n))); assert.ok(!words.some((w) => /^D1$/.test(w)), 'no marks of doors');
  for (const k of g.ink) for (const q of k.points ?? [k.at!]) assert.ok(q.x >= 0 && q.y >= 0 && q.x <= g.w && q.y <= g.h); assert.ok(!page(p).ink.some((k) => k.s === 'What the signs mean')); assert.match(page(newProject(), 'points').problem!, /nothing on the plan/); assert.match(page({ ...p, plans: [{ ...p.plans[0], plan: made[1].plan }] }, 'points').problem!, /no electrical points/);
  assert.deepEqual(['A-01', 'AR 12', '7', '', 'Plan-3'].map(electricNumber), ['E-01', 'E 12', '7-E', '1-E', 'E-3']);
  const pdf = new TextDecoder('latin1').decode(writePDF([page(p), g], { title: 'x', by: '' })); assert.equal(pdf.match(/\/Type \/Page /g)?.length, 2);
  const cad = dxf(p, p.plans[0].plan); assert.ok(cad.includes('ELECTRICAL')); assert.ok(cad.split('\r\n').filter((l) => l === 'ELECTRICAL').length > n * 4); assert.ok(quantityBook(p, p.plans[0].plan).length > quantityBook({ ...p }, made[1].plan).length);
  const back = openProject(saveProject(p)).project; assert.deepEqual(back.plans[0].plan.items, p.plans[0].plan.items, 'heights are kept'); assert.equal(back.sheet.points, true); assert.equal(points(made[1].plan).length, 0); void corners;
});
