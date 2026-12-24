import { type Brief, type Side, type Wish, readBrief } from './brief.ts';
import { fits } from './edit.ts';
import { type Box, type Point, add, area as areaOf, boxOf, clamp, dot, far, inside, less, onLine, times, turn, unit } from './geometry.ts';
import { type Arrangement, type Fault, DOOR, arrange, mayPass, rightAngled } from './layout.ts';
import { type Opening, type OpeningKind, type Plan, type Space, type Wall, THICK, copy, cornerAt, emptyPlan, ends, lengthOf, newID, settled, spaces } from './plan.ts';
import { kindOf } from './rooms.ts';
import { type Unit, floorText, nominal, roughly } from './units.ts';

/*
 * From a brief to finished plans: walls, doors and windows round the boxes that layout.ts found, and in words what each plan is good at, what it gives
 * up, and what of the brief it couldn’t do. Nothing that was asked for may be missing without being named here.
 */
export interface Option { plan: Plan; name: string; good: string[]; gives: string[]; missing: { words: string; why: string }[]; figures: Figures }
export interface Figures { inside: number; passage: number; share: number; rooms: number; lit: number; people: number }
export interface Asked { text: string; outline: Point[]; seed?: number; many?: number; effort?: number; /** In feet, walls are 9 and 4½ inches thick and stand on every third inch. */ unit?: 'ft' | 'm' | 'mm'; /** A plan of which some rooms are to stay. */ keep?: Plan }
export interface Answer { options: Option[]; brief: Brief; problem: string | null }

const AT = (s: Side) => ({ N: 'on the north side', E: 'on the east side', S: 'on the south side', W: 'on the west side', NE: 'in the north-east', NW: 'in the north-west', SE: 'in the south-east', SW: 'in the south-west' })[s];
const lower = (s: string) => (/^[A-Z][a-z]/.test(s) ? s[0].toLowerCase() + s.slice(1) : s);
export const listed = (all: string[]): string => (all.length < 2 ? all[0] ?? '' : `${all.slice(0, -1).join(', ')} and ${all.at(-1)}`);

/** In which unit the sentences of the answer are written. It is set anew for every answer. */
let speaks: Unit = 'm'; const sq = (m2: number): string => floorText(m2, speaks);
export function design(asked: Asked): Answer {
  speaks = asked.unit ?? 'm';
  const brief = readBrief(asked.text), size = Math.abs(areaOf(asked.outline)) / 1e6, missing: Option['missing'] = [...brief.cannot, ...brief.unknown.map((w) => ({ words: w, why: 'This word isn’t known here. Say it in another way, or add it by hand.' }))];
  if (!asked.text.trim()) return { options: [], brief, problem: 'Say which rooms you want, such as “2 BHK with two bathrooms and a balcony”.' };
  if (!brief.rooms.length) return { options: [], brief, problem: `No room was found in this brief. ${brief.unknown.length ? `These words aren’t known here: ${brief.unknown.join(', ')}.` : 'Name the rooms, such as “living, kitchen, two bedrooms”.'}` };
  if (!rightAngled(asked.outline)) return { options: [], brief, problem: 'The outline has walls that aren’t at right angles. Rooms can be drawn in it by hand, but not found by themselves.' };
  if (size < 4) return { options: [], brief, problem: `The outline is smaller than ${sq(4)}.` };
  // Rooms that stay: each takes the place of a wish of its kind, so that it isn’t made twice.
  let wishes: Wish[] = brief.rooms.map((w) => ({ ...w })), links = brief.links.map((l) => ({ ...l }));
  const fixed: { wish: number; boxes: Box[]; room: string }[] = [], kept = asked.keep ? spaces(asked.keep).filter((s) => s.room?.lock) : [];
  for (const s of kept) {
    let i = wishes.findIndex((w, k) => (w.name === s.room!.name || w.kind === s.room!.kind) && !fixed.some((f) => f.wish === k));
    if (i < 0) { i = wishes.length; wishes.push({ kind: s.room!.kind, name: s.room!.name }); } else wishes[i].name = s.room!.name;
    fixed.push({ wish: i, boxes: pieces(s.line), room: s.room!.id });
  }
  // What can’t fit goes, the least important first, and is said.
  const need = () => wishes.reduce((t, w, i) => t + (fixed.some((f) => f.wish === i) ? 0 : Math.max(kindOf(w.kind).least, (w.area ?? 0) * 0.9) * 1.12), 0), free = size - fixed.reduce((t, f) => t + f.boxes.reduce((x, b) => x + (b.w * b.h) / 1e6, 0), 0);
  const last = ['gym', 'media', 'store', 'study', 'server', 'pooja', 'servant', 'dress', 'duct', 'utility', 'balcony', 'sitout', 'garage', 'powder', 'trial', 'pantry', 'lab', 'entry', 'dining', 'bath', 'treat', 'cabin', 'bed'];
  while (need() > free) {
    const i = last.map((k) => wishes.findLastIndex((w, n) => w.kind === k && !fixed.some((f) => f.wish === n))).find((x) => x >= 0);
    if (i === undefined || wishes.length <= 1) return { options: [], brief, problem: `These rooms need about ${sq(need())} at the least, and the outline has ${sq(free)}. Make it larger, or ask for fewer rooms.` };
    missing.push({ words: wishes[i].name, why: `There is no floor left for it. The rooms need at least ${sq(need())}, and there are ${sq(free)}.` });
    wishes = wishes.filter((_, k) => k !== i); links = links.filter((l) => l.a !== i && l.b !== i).map((l) => ({ ...l, a: l.a - (l.a > i ? 1 : 0), b: l.b - (l.b > i ? 1 : 0) })); for (const f of fixed) if (f.wish > i) f.wish--;
  }
  if (wishes.length > 22) return { options: [], brief, problem: `That is ${wishes.length} rooms. One plan is made for up to 22 at a time. Divide the floor, or draw some of them by hand.` };
  const found = arrange({ wishes, links, outline: asked.outline, entrance: brief.entrance, seed: asked.seed ?? 1, fixed, step: asked.unit === 'ft' ? 76.2 : 50 }, asked.many ?? 3, asked.effort ?? 1);
  if (!found.length) return { options: [], brief, problem: 'There is no room left to place anything in. Unlock a room, or make the outline larger.' };
  const options = found.map((a) => build(a, wishes, links, brief, asked, fixed)), all = options.map((o) => o.figures);
  options.forEach((o, i) => { o.missing = [...missing, ...o.missing]; Object.assign(o, praise(o, found[i], wishes, all, i)); });
  return { options, brief, problem: null };
}

/** A shape with right angles as boxes. */
function pieces(line: Point[]): Box[] {
  const xs = [...new Set(line.map((p) => p.x))].sort((a, b) => a - b), ys = [...new Set(line.map((p) => p.y))].sort((a, b) => a - b), out: Box[] = [];
  for (let j = 0; j + 1 < ys.length; j++) { let from = -1; for (let i = 0; i < xs.length; i++) { const yes = i + 1 < xs.length && inside({ x: (xs[i] + xs[i + 1]) / 2, y: (ys[j] + ys[j + 1]) / 2 }, line); if (yes && from < 0) from = i; if (!yes && from >= 0) { const b = { x: xs[from], y: ys[j], w: xs[i] - xs[from], h: ys[j + 1] - ys[j] }, up = out.find((o) => o.x === b.x && o.w === b.w && o.y + o.h === b.y); if (up) up.h += b.h; else out.push(b); from = -1; } } }
  return out;
}

function build(a: Arrangement, wishes: Wish[], links: Brief['links'], brief: Brief, asked: Asked, fixed: { wish: number; boxes: Box[]; room: string }[]): Option {
  const OUTER = asked.unit === 'ft' ? 228.6 : THICK.outer, INNER = asked.unit === 'ft' ? 114.3 : THICK.inner, p: Plan = asked.keep ? stay(asked.keep, fixed.map((f) => f.room)) : emptyPlan(), idOf: string[] = [];
  const wall = (x1: number, y1: number, x2: number, y2: number) => { const c = cornerAt(p, { x: x1, y: y1 }, 5), d = cornerAt(p, { x: x2, y: y2 }, 5); if (c.id !== d.id) p.walls.push({ id: newID(), a: c.id, b: d.id, thick: INNER, kind: 'inner' }); };
  const round = (b: Box) => { wall(b.x, b.y, b.x + b.w, b.y); wall(b.x + b.w, b.y, b.x + b.w, b.y + b.h); wall(b.x + b.w, b.y + b.h, b.x, b.y + b.h); wall(b.x, b.y + b.h, b.x, b.y); };
  wishes.forEach((w, i) => { const f = fixed.find((x) => x.wish === i); if (f) { idOf[i] = f.room; return; } const b = a.boxes[i]!; round(b); const id = newID(); idOf[i] = id; p.rooms.push({ id, kind: w.kind, name: w.name, at: { x: b.x + b.w / 2, y: b.y + b.h / 2 } }); });
  a.passages.forEach((b, i) => { round(b); const id = newID(); idOf.push(id); p.rooms.push({ id, kind: 'walk', name: a.passages.length > 1 ? `Passage ${i + 1}` : 'Passage', at: { x: b.x + b.w / 2, y: b.y + b.h / 2 } }); });
  settled(p);
  const all = () => spaces(p), kinds = new Map(p.rooms.map((r) => [r.id, r.kind])), index = new Map(idOf.map((id, i) => [id, i]));
  const beside = (s: Space[]): Map<string, string[]> => { const m = new Map<string, string[]>(); for (const x of s) for (const w of x.walls) { const l = m.get(w.id) ?? []; if (x.room && !l.includes(x.room.id)) l.push(x.room.id); m.set(w.id, l); } return m; };
  const opens = links.filter((l) => l.how === 'open'), isFixed = (id: string) => fixed.some((f) => f.room === id);
  // What each wall is follows from what lies on its two sides.
  let sides = beside(all());
  for (const w of p.walls) {
    const s = sides.get(w.id) ?? [], k = s.map((id) => kinds.get(id)!), out = k.filter((x) => kindOf(x).zone === 'outside').length;
    if (s.length && s.every(isFixed)) continue;
    if (s.length === 1) { w.kind = out ? 'rail' : 'outer'; w.thick = out ? THICK.rail : OUTER; }
    else if (out === 1) { w.kind = 'outer'; w.thick = OUTER; }
    else if (s.length === 2 && opens.some((l) => [idOf[l.a], idOf[l.b]].every((id) => s.includes(id)))) { w.kind = 'none'; w.thick = 0; }
    else { w.kind = 'inner'; w.thick = INNER; }
  }
  settled(p); sides = beside(all());
  const between = (x: string, y: string) => p.walls.filter((w) => { const s = sides.get(w.id) ?? []; return s.includes(x) && s.includes(y); }), rim = (x: string) => p.walls.filter((w) => { const s = sides.get(w.id) ?? []; return s.includes(x) && (s.length === 1 || s.some((y) => y !== x && kindOf(kinds.get(y)!).zone === 'outside')) && w.kind === 'outer'; });
  const run = (x: string, y: string) => between(x, y).reduce((t, w) => Math.max(t, lengthOf(p, w)), 0), linked = (x: string, y: string) => links.some((l) => (l.how === 'attached' || l.how === 'open') && [idOf[l.a], idOf[l.b]].every((id) => id === x || id === y));
  const middle = (id: string) => p.rooms.find((r) => r.id === id)!.at;

  /** Puts an opening into the best place of these walls: near a corner, so that a door rests against the side wall and the rest of the wall stays free. */
  const put = (walls: Wall[], kind: OpeningKind, w: number, into: string, more: Partial<Opening> & { centre?: boolean } = {}): Opening | null => {
    const { centre, ...rest } = more; let best: { o: Opening; s: number } | null = null;
    for (const x of walls) {
      const whole = lengthOf(p, x), step = speaks === 'ft' ? 76.2 : 50, wide = Math.floor(Math.min(nominal(w, speaks), whole - 160) / step + 0.01) * step; if (wide < Math.min(w, kind === 'window' ? 450 : 650)) continue;
      const [c, d] = ends(p, x), along = unit(less(d, c)), n = turn(along), edge = THICK.inner / 2 + 90 + wide / 2, tries = centre ? [whole / 2, whole * 0.4, whole * 0.6, whole * 0.3, whole * 0.7, edge, whole - edge] : [edge, whole - edge, whole * 0.25, whole * 0.75, whole / 2];
      for (const t of tries) {
        const at = clamp(t, wide / 2 + 60, whole - wide / 2 - 60); if (!fits(p, x.id, at, wide)) continue;
        const here = add(c, times(along, at)), side = dot(less(middle(into), here), n) > 0;
        let s = centre ? Math.abs(at - whole / 2) / 400 - whole / 4000 : Math.min(at, whole - at) / 900;
        for (const o of p.openings) { const q = p.walls.find((y) => y.id === o.wall); if (!q) continue; const [e] = ends(p, q), there = add(e, times(unit(less(ends(p, q)[1], e)), o.at)), gap = far(here, there); if (o.kind !== 'window' && kind !== 'window' && gap < 1150) s += (1150 - gap) / 500; }
        const o: Opening = { id: newID(), kind, wall: x.id, at: Math.round(at), w: wide, h: nominal(2100, speaks), sill: 0, swing: !side, flip: at > whole / 2, ...rest };
        if (!best || s < best.s) best = { o, s };
      }
    }
    if (best) p.openings.push(best.o); return best?.o ?? null;
  };

  // The way in, and on from room to room.
  const order = ['entry', 'reception', 'sitout', 'shop', 'waiting', 'living', 'open', 'dining', 'walk'], rimOn = (id: string, s: Side | null) => rim(id).filter((w) => { if (!s) return true; const [c, d] = ends(p, w), m = { x: (c.x + d.x) / 2, y: (c.y + d.y) / 2 }, b = boxOf(asked.outline), flat = Math.abs(c.y - d.y) < 1; return (flat && ((s.includes('N') && Math.abs(m.y - b.y) < b.h / 2) || (s.includes('S') && Math.abs(m.y - b.y) >= b.h / 2))) || (!flat && ((s.includes('W') && Math.abs(m.x - b.x) < b.w / 2) || (s.includes('E') && Math.abs(m.x - b.x) >= b.w / 2))); });
  const starts = p.rooms.filter((r) => order.includes(r.kind)).sort((x, y) => order.indexOf(x.kind) - order.indexOf(y.kind)), lost: Option['missing'] = [];
  let start = starts.find((r) => (r.kind === 'sitout' ? true : rimOn(r.id, brief.entrance).some((w) => lengthOf(p, w) > 1100))) ?? starts.find((r) => rim(r.id).some((w) => lengthOf(p, w) > 1100)) ?? starts[0];
  if (start && !p.openings.some((o) => o.kind === 'door' && (sides.get(o.wall)?.length ?? 0) === 1)) {
    const shopfront = ['shop', 'reception'].includes(start.kind), walls = rimOn(start.id, brief.entrance).length ? rimOn(start.id, brief.entrance) : rim(start.id);
    if (start.kind === 'sitout') { const next = p.rooms.filter((r) => ['entry', 'living', 'reception', 'walk', 'dining'].includes(r.kind) && run(r.id, start!.id) >= DOOR).sort((x, y) => order.indexOf(x.kind) - order.indexOf(y.kind))[0]; const edge = p.walls.filter((w) => w.kind === 'rail' && sides.get(w.id)?.includes(start!.id)); if (next) put(between(next.id, start.id), 'door', 1050, next.id); put(edge, 'gap', 1200, start.id, { centre: true }); if (next) start = next; }
    else if (!put(walls, shopfront ? 'double' : 'door', shopfront ? 1600 : 1050, start.id)) lost.push({ words: 'Entrance', why: 'No outer wall is free for the main door.' });
    if (brief.entrance && start.kind !== 'sitout' && !rimOn(start.id, brief.entrance).length) lost.push({ words: `Entrance ${AT(brief.entrance)}`, why: 'The first room doesn’t reach that side.' });
  }
  const reached = new Set<string>(start ? [start.id] : []), line = start ? [start.id] : [];
  const WIDE: Record<string, number> = { bath: 750, powder: 750, store: 800, pooja: 800, duct: 600, utility: 800, trial: 750, server: 900, dress: 800, meeting: 1000 };
  const connect = (x: string, y: string) => {
    const from = kinds.get(x)!, to = kinds.get(y)!, walls = between(x, y); if (!walls.length || walls.some((w) => w.kind === 'none')) return;
    const both = [from, to], open = both.every((k) => ['living', 'dining', 'walk', 'entry', 'reception', 'waiting', 'open', 'stair', 'shop', 'billing'].includes(k));
    if (both.some((k) => kindOf(k).zone === 'outside')) put(walls, 'slide', Math.min(1800, Math.max(...walls.map((w) => lengthOf(p, w))) - 200), y, { centre: true });
    else if (open) put(walls, 'gap', both.includes('walk') || both.includes('stair') ? 1050 : 1800, y, { centre: !both.includes('walk') });
    else put(walls, 'door', WIDE[to] ?? 900, y);
  };
  for (let h = 0; h < line.length; h++) {
    const x = line[h], from = kinds.get(x)!;
    // The passage and the rooms for everybody are looked at first, so that a room gets its door there and not from the side.
    const next = p.rooms.filter((r) => !reached.has(r.id) && r.kind !== 'duct' && run(x, r.id) >= (['store', 'powder', 'pooja', 'trial'].includes(r.kind) ? 800 : DOOR) && (mayPass(from, r.kind, linked(x, r.id)) || between(x, r.id).some((w) => w.kind === 'none'))).sort((u, v) => Number(kindOf(v.kind).through ?? false) - Number(kindOf(u.kind).through ?? false));
    for (const r of next) {
      // A bathroom that belongs to a bedroom gets its door from there and from nowhere else.
      const owner = links.find((l) => l.how === 'attached' && [idOf[l.a], idOf[l.b]].includes(r.id) && ['bath', 'dress', 'balcony'].includes(r.kind)); if (owner && ![idOf[owner.a], idOf[owner.b]].includes(x) && run(idOf[owner.a], idOf[owner.b]) >= DOOR) continue;
      if (h === 0 && !['walk', 'entry', 'dining', 'living'].includes(r.kind) && p.rooms.some((w) => w.kind === 'walk' && run(w.id, r.id) >= DOOR + 100) && kindOf(r.kind).zone === 'private') continue;
      reached.add(r.id); line.push(r.id); connect(x, r.id);
    }
  }
  for (const r of p.rooms) if (!reached.has(r.id) && r.kind !== 'duct') { const near = p.rooms.filter((x) => reached.has(x.id) && run(x.id, r.id) >= 800).sort((x, y) => Number(kindOf(y.kind).through ?? false) - Number(kindOf(x.kind).through ?? false))[0]; if (near) { connect(near.id, r.id); reached.add(r.id); lost.push({ words: `A way to ${lower(r.name)}`, why: `It can only be reached through ${lower(near.name)}.` }); } else lost.push({ words: `A way to ${lower(r.name)}`, why: 'It touches no room from which one could go in. Move a wall.' }); }
  // Second doors that people expect: from the kitchen to where one eats, and whatever was asked to open into each other.
  const joined = (x: string, y: string) => between(x, y).some((w) => w.kind === 'none' || p.openings.some((o) => o.wall === w.id && o.kind !== 'window'));
  for (const l of links) if (['attached', 'open'].includes(l.how) && !joined(idOf[l.a], idOf[l.b]) && run(idOf[l.a], idOf[l.b]) >= 800) connect(idOf[l.a], idOf[l.b]);
  for (const [u, v] of [['kitchen', 'dining'], ['kitchen', 'utility'], ['living', 'dining'], ['reception', 'waiting'], ['reception', 'open']]) for (const x of p.rooms.filter((r) => r.kind === u)) for (const y of p.rooms.filter((r) => r.kind === v)) if (!joined(x.id, y.id) && run(x.id, y.id) >= DOOR) connect(x.id, y.id);

  // Daylight.
  const BIG: Record<string, [number, number, number]> = { bath: [600, 600, 1500], powder: [600, 600, 1500], kitchen: [1200, 1050, 1050], utility: [900, 900, 1200], store: [600, 600, 1500], stair: [900, 1200, 1200], shop: [2400, 2100, 300], living: [2100, 1350, 750], open: [2100, 1350, 900], garage: [900, 600, 1500] };
  for (const r of p.rooms) {
    if (!kindOf(r.kind).light || kindOf(r.kind).zone === 'outside' || isFixed(r.id)) continue;
    const [w, h, sill] = BIG[r.kind] ?? [1500, 1200, 900], walls = rim(r.id).filter((x) => (sides.get(x.id) ?? []).length === 1).sort((x, y) => lengthOf(p, y) - lengthOf(p, x)); let n = 0; const most = ['living', 'open', 'shop', 'dining'].includes(r.kind) ? 3 : kindOf(r.kind).wet ? 1 : 2, used: number[] = [];
    for (const x of walls) { if (n >= most) break; const [c, d] = ends(p, x), dir = Math.abs(c.y - d.y) < 1 ? (middle(r.id).y > c.y ? 0 : 1) : middle(r.id).x > c.x ? 2 : 3; if (used.includes(dir)) continue; if (put([x], 'window', Math.min(w, Math.max(600, lengthOf(p, x) * 0.45)), r.id, { h: nominal(h, speaks), sill: nominal(sill, speaks), centre: true })) { n++; used.push(dir); } }
  }
  for (const r of p.rooms) if (['stair', 'lift'].includes(r.kind) && !isFixed(r.id)) { const s = all().find((x) => x.room?.id === r.id)!, b = boxOf(s.clear), lie = b.w > b.h; p.items.push({ id: newID(), key: r.kind === 'stair' ? 'stairs' : 'lift', name: r.kind === 'stair' ? 'Stairs' : 'Lift', x: Math.round(b.x + b.w / 2), y: Math.round(b.y + b.h / 2), w: Math.round(Math.min(lie ? b.h : b.w, 2600)), h: Math.round(Math.min(lie ? b.w : b.h, 5200)), a: lie ? 90 : 0, flip: false }); }

  // What of the brief isn’t so.
  for (const f of a.faults) {
    const r = wishes[f.room], n = r?.name ?? ''; if (!r || fixed.some((x) => x.wish === f.room)) continue; const say = excuse(f, wishes, links); if (say && !lost.some((x) => x.words === say.words)) lost.push(say); void n;
  }
  for (const w of wishes) if (w.seats && w.kind === 'open') { const s = all().find((x) => x.room?.name === w.name); if (s && s.area / 1e6 < w.seats * 3.2) lost.push({ words: `${w.seats} workstations`, why: `${sq(s.area / 1e6)} are tight for them. About ${sq(w.seats * 4.2)} would be better.` }); }
  const now = all(), inner = now.filter((s) => kindOf(s.room?.kind ?? 'room').zone !== 'outside'), clear = inner.reduce((t, s) => t + s.area, 0) / 1e6, walk = inner.filter((s) => s.room?.kind === 'walk').reduce((t, s) => t + s.area, 0) / 1e6;
  const lit = inner.filter((s) => s.room && kindOf(s.room.kind).light === 2 && s.walls.some((w) => p.openings.some((o) => o.wall === w.id && (o.kind === 'window' || o.kind === 'slide')))).length, people = inner.filter((s) => s.room && kindOf(s.room.kind).light === 2).length;
  return { plan: p, name: '', good: [], gives: [], missing: lost, figures: { inside: clear, passage: walk, share: clear ? walk / clear : 0, rooms: now.length, lit, people } };
}

/** A fault of an arrangement in words, or nothing when it isn’t worth a sentence. */
function excuse(f: Fault, wishes: Wish[], links: Brief['links']): { words: string; why: string } | null {
  const n = wishes[f.room].name, m = f.other !== undefined ? wishes[f.other]?.name ?? '' : '';
  if (f.kind === 'link') { const l = links[f.link!]; return { words: l.words, why: l.how === 'apart' ? `${n} and ${lower(m)} touch each other in this plan.` : `${n} and ${lower(m)} don’t lie side by side in this plan.` }; }
  if (f.kind === 'light') return kindOf(wishes[f.room].kind).light === 2 ? { words: `Daylight for ${lower(n)}`, why: kindOf(wishes[f.room].kind).zone === 'outside' ? 'It isn’t open to the outside for long enough.' : 'It has no outer wall in this plan.' } : { words: `A window for ${lower(n)}`, why: 'It has no outer wall. It needs a duct or a fan.' };
  if (f.kind === 'small') return { words: `Room enough for ${lower(n)}`, why: `It is only ${f.words}. At least ${sq(kindOf(wishes[f.room].kind).least)} and ${roughly(kindOf(wishes[f.room].kind).wide, speaks)} of width are usual.` };
  if (f.kind === 'slim') return { words: `A good shape for ${lower(n)}`, why: 'It is long and narrow.' };
  if (f.kind === 'side') return { words: `${n} ${AT(f.words as Side)}`, why: 'It lies on another side in this plan.' };
  return null;
}

/** What is left of a plan when only some of its rooms stay: their walls, openings and furniture. */
function stay(from: Plan, rooms: string[]): Plan {
  const p = copy(from), keep = spaces(p).filter((s) => s.room && rooms.includes(s.room.id)), walls = new Set(keep.flatMap((s) => s.walls.map((w) => w.id)));
  p.walls = p.walls.filter((w) => walls.has(w.id)); p.openings = p.openings.filter((o) => walls.has(o.wall)); p.rooms = p.rooms.filter((r) => rooms.includes(r.id));
  p.items = p.items.filter((i) => keep.some((s) => inside(i, s.line))); p.columns = [...p.columns]; const used = new Set(p.walls.flatMap((w) => [w.a, w.b])); p.corners = p.corners.filter((c) => used.has(c.id));
  // An outer wall is found again from what lies beside it. A door to a room that is gone goes with it.
  return p;
}

/** What a plan is good at beside the others, and what it gives up for it. */
function praise(o: Option, a: Arrangement, wishes: Wish[], all: Figures[], n: number): Pick<Option, 'name' | 'good' | 'gives'> {
  const f = o.figures, good: string[] = [], gives: string[] = [], s = spaces(o.plan), size = (k: string) => (s.find((x) => x.room?.kind === k)?.area ?? 0) / 1e6, home = wishes.some((w) => ['bed', 'master'].includes(w.kind)), main = home ? (wishes.some((w) => w.kind === 'living') ? 'living' : 'bed') : wishes.some((w) => w.kind === 'open') ? 'open' : wishes.some((w) => w.kind === 'shop') ? 'shop' : wishes[0]?.kind ?? 'room';
  const word = lower(kindOf(main).title), short = Math.min(...all.map((x) => x.share)), long = Math.max(...all.map((x) => x.share));
  if (!f.passage) good.push('no floor is spent on passages'); else if (f.share <= short + 0.002 && long - short > 0.015) good.push('the shortest passages of these plans'); if (f.people && f.lit === f.people) good.push(`daylight in every room where people ${home ? 'live' : 'sit'}`);
  const both = s.filter((x) => x.room && kindOf(x.room.kind).light === 2 && new Set(x.walls.filter((w) => o.plan.openings.some((q) => q.wall === w.id && ['window', 'slide'].includes(q.kind))).map((w) => (Math.abs(w.from.y - w.to.y) < 1 ? (w.from.x < w.to.x ? 'N' : 'S') : w.from.y < w.to.y ? 'E' : 'W'))).size > 1).map((x) => x.room!.name);
  if (both.length) good.push(`air from two sides in ${listed(both.slice(0, 3).map(lower))}`); const wet = s.filter((x) => x.room && kindOf(x.room.kind).wet), core = wet.filter((x) => wet.some((y) => y !== x && y.walls.some((w) => x.walls.some((v) => v.id === w.id)))); if (wet.length > 2 && core.length === wet.length) good.push('all water in one place, with short pipes');
  const big = Math.round(size(main)); void big; if (a.strategy === 'zones' && home) good.push('the bedrooms lie apart from the living side');
  if (f.share > 0.09) gives.push(`${Math.round(f.share * 100)}% of the floor is passage`); else if (f.share === long && long - short > 0.015) gives.push('the longest passage of these plans'); if (home && !f.passage && s.some((x) => ['bed', 'master'].includes(x.room?.kind ?? ''))) { const from = s.filter((x) => ['bed', 'master'].includes(x.room?.kind ?? '') && x.walls.some((w) => o.plan.openings.some((q) => q.wall === w.id && q.kind === 'door') && s.some((y) => ['living', 'dining'].includes(y.room?.kind ?? '') && y.walls.some((v) => v.id === w.id)))); if (from.length) gives.push(`${from.length === 1 ? 'one bedroom opens' : `${from.length} bedrooms open`} straight from the ${word}`); }
  const dark = s.filter((x) => x.room && kindOf(x.room.kind).light === 1 && !x.walls.some((w) => o.plan.openings.some((q) => q.wall === w.id && q.kind === 'window'))).map((x) => x.room!.name); if (dark.length) gives.push(`${listed(dark.slice(0, 3).map(lower))} ${dark.length === 1 ? 'has' : 'have'} no window`);
  if (!gives.length) gives.push(wishes.length < 4 ? 'nothing that these rules know of' : `the ${word} ${/s$/.test(word) ? 'take' : 'takes'} ${sq(size(main))} of the floor`);
  const name = a.passages.length ? (a.strategy === 'zones' ? `Two sides, joined by a passage` : `Rooms along a passage`) : a.strategy === 'zones' ? `Two sides without a passage` : `Rooms round the ${word}`; void n;
  return { name, good, gives };
}
export type { Space };
export { onLine };
