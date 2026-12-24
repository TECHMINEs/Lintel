import { type Piece, type Tone, isPoint, pieceOf, shapeAt } from './catalogue.ts';
import { type Point, add, boxOf, corners, dot, far, heart, inside, less, times, turn, unit } from './geometry.ts';
import { type Plan, type Space, type Wall, ends, envelope, placeOf, spaces, wallOf } from './plan.ts';
import { type Unit, areaText, lengthText } from './units.ts';

/*
 * The plan as a drawing: walls, openings, furniture, names and measures, in millimetres of the building. The screen, the printed sheet and every export are
 * made from the marks that come out here, so that they can’t differ.
 */
export type Mark =
  | { t: 'fill'; points: Point[]; holes?: Point[][]; as: string; id?: string }
  | { t: 'line'; points: Point[]; as: string; id?: string }
  | { t: 'text'; at: Point; s: string; as: string; size: number; turn?: number; id?: string };
export interface Look { unit: Unit; names: boolean; areas: boolean; sizes: boolean; furniture: boolean; floors: boolean; own?: Piece[]; /** Lights, switches and sockets. */ points?: boolean; /** The smallest letters that can be read, in millimetres of the building. */ least?: number }

/** The outline of a wall, out to the middle of the walls that it meets, so that corners are full. */
export function wallShape(p: Plan, w: Wall): Point[] {
  const [a, b] = ends(p, w), d = unit(less(b, a)), n = times(turn(d), w.thick / 2);
  const out = (c: string, way: Point): number => {
    let most = 0;
    for (const x of p.walls) { if (x.id === w.id || (x.a !== c && x.b !== c) || x.kind === 'none') continue; const [e, f] = ends(p, x), side = Math.abs(dot(unit(less(f, e)), way)); if (side < 0.98) most = Math.max(most, x.thick / 2 - (x.thick < w.thick && meets(p, w, c, x) ? 0 : 0)); }
    return most;
  };
  const s = add(a, times(d, -out(w.a, d))), e = add(b, times(d, out(w.b, d)));
  return [add(s, n), add(e, n), less(e, n), less(s, n)];
}
const meets = (_p: Plan, _w: Wall, _c: string, _x: Wall): boolean => true;

/** Everything that is drawn for the walls and what stands in them. */
export function shell(p: Plan): Mark[] {
  const out: Mark[] = [];
  const order: Record<string, number> = { rail: 0, inner: 1, outer: 2, none: -1 };
  for (const w of [...p.walls].sort((x, y) => order[x.kind] - order[y.kind])) {
    if (w.kind === 'none') { const [a, b] = ends(p, w); out.push({ t: 'line', points: [a, b], as: 'open', id: w.id }); continue; }
    out.push({ t: 'fill', points: wallShape(p, w), as: w.kind === 'rail' ? 'rail' : w.kind === 'outer' ? 'wall outer' : 'wall', id: w.id });
  }
  for (const c of p.columns) out.push({ t: 'fill', points: c.round ? Array.from({ length: 24 }, (_, i) => ({ x: c.x + (c.w / 2) * Math.cos((i * Math.PI) / 12), y: c.y + (c.h / 2) * Math.sin((i * Math.PI) / 12) })) : [{ x: c.x - c.w / 2, y: c.y - c.h / 2 }, { x: c.x + c.w / 2, y: c.y - c.h / 2 }, { x: c.x + c.w / 2, y: c.y + c.h / 2 }, { x: c.x - c.w / 2, y: c.y + c.h / 2 }], as: c.kind === 'duct' ? 'duct' : 'wall outer', id: c.id });
  for (const o of p.openings) {
    const q = placeOf(p, o); if (!q) continue;
    const n = times(turn(q.along), q.thick / 2 + 1), a = q.from, b = q.to, along = unit(less(b, a)), at = (u: number, v: number): Point => add(add(a, times(along, u)), times(q.into, v)), half = q.thick / 2;
    out.push({ t: 'fill', points: [add(a, n), add(b, n), less(b, n), less(a, n)], as: 'hole', id: o.id });
    const jamb = (u: number) => out.push({ t: 'line', points: [at(u, -half), at(u, half)], as: 'jamb', id: o.id }); jamb(0); jamb(o.w);
    if (o.kind === 'window') { for (const v of [-half, half]) out.push({ t: 'line', points: [at(0, v), at(o.w, v)], as: 'frame', id: o.id }); out.push({ t: 'line', points: [at(0, 0), at(o.w, 0)], as: 'glass', id: o.id }); }
    else if (o.kind === 'slide') { out.push({ t: 'fill', points: [at(0, -35), at(o.w * 0.55, -35), at(o.w * 0.55, 0), at(0, 0)], as: 'leaf', id: o.id }, { t: 'fill', points: [at(o.w * 0.45, 0), at(o.w, 0), at(o.w, 35), at(o.w * 0.45, 35)], as: 'leaf', id: o.id }); }
    else if (o.kind === 'gap') { for (const v of [-half, half]) out.push({ t: 'line', points: [at(0, v), at(o.w, v)], as: 'open', id: o.id }); }
    else {
      const leaf = (u: number, dir: number, w: number) => {
        const swing = Array.from({ length: 19 }, (_, k) => { const t = (k * Math.PI) / 36; return at(u + dir * w * Math.cos(t), half + w * Math.sin(t)); });
        out.push({ t: 'line', points: swing, as: 'swing', id: o.id }, { t: 'fill', points: [at(u, half), at(u + dir * 40, half), at(u + dir * 40, half + w), at(u, half + w)], as: 'leaf', id: o.id });
      };
      if (o.kind === 'double') { leaf(0, 1, o.w / 2); leaf(o.w, -1, o.w / 2); } else leaf(0, 1, o.w);
    }
  }
  return out;
}

const PAINT: Record<Tone, string> = { wood: 'wood', soft: 'soft', paper: 'paper', water: 'water', green: 'green', line: 'line', dark: 'dark', metal: 'metal' };
export function furniture(p: Plan, own: Piece[] = []): Mark[] {
  return p.items.filter((i) => !isPoint(i)).flatMap((i) => pieceOf(i.key, own).shapes.map((s): Mark => (s.tone === 'line' ? { t: 'line', points: shapeAt(s, i), as: 'piece line', id: i.id } : { t: 'fill', points: shapeAt(s, i), as: `piece ${PAINT[s.tone]}`, id: i.id })));
}

/** Names, areas and sizes, each where the room has the most place for it, and small enough to fit. */
export function labels(p: Plan, look: Look, all: Space[] = spaces(p)): Mark[] {
  const out: Mark[] = [];
  for (const s of all) {
    if (!s.room) continue;
    const xs = s.clear.map((q) => q.x), ys = s.clear.map((q) => q.y), w = Math.max(...xs) - Math.min(...xs), h = Math.max(...ys) - Math.min(...ys), square = s.area > w * h * 0.985 && !s.holes.length;
    let lines: [string, string, number][] = [];
    if (look.names) lines.push([s.room.name, 'name', 1]);
    if (look.sizes) lines.push([square ? `${lengthText(w, look.unit)} × ${lengthText(h, look.unit)}` : areaText(s.area, look.unit), 'size', 0.78]); else if (look.areas) lines.push([areaText(s.area, look.unit), 'size', 0.78]);
    if (!lines.length) continue;
    const free = heart(s.clear.length > 2 ? s.clear : s.line, s.holes), middle = { x: (Math.min(...xs) + Math.max(...xs)) / 2, y: (Math.min(...ys) + Math.max(...ys)) / 2 }, full = s.area > w * h * 0.97 && !s.holes.length, room = full ? { at: middle, room: Math.min(w, h) / 2 } : free, least = look.least ?? 95, wide = full ? w : Math.min(w, room.room * 2.4), high = full ? h : Math.min(h, room.room * 2.4);
    const longest = () => Math.max(...lines.map(([t, , k]) => t.length * k)) * 0.56, fit = (a: number, b: number) => Math.min(260, (a * 0.86) / longest(), (b * 0.7) / (lines.length * 1.3));
    // In a narrow room the name stands along it. Where two lines are too many, the name is enough.
    let size = fit(wide, high), turned = false; if (size < Math.max(least, 120) && fit(high, wide) > size * 1.3) { size = fit(high, wide); turned = true; }
    if (size < least * 0.9 && lines.length > 1) { lines = lines.slice(0, 1); size = fit(wide, high); turned = size < least && fit(high, wide) > size * 1.3; if (turned) size = fit(high, wide); }
    size = Math.max(least, size); const long = longest() * size, tall = lines.length * size * 1.25, place = look.furniture || look.points ? freePlace(p, s, room.at, turned ? tall : long, turned ? long : tall, look) : room.at;
    let u = -((lines.length - 1) * size * 1.25) / 2;
    for (const [t, as, k] of lines) { out.push({ t: 'text', at: turned ? { x: place.x + u, y: place.y } : { x: place.x, y: place.y + u }, s: t, as, size: size * k, id: s.room.id, ...(turned ? { turn: -90 } : {}) }); u += size * 1.25; }
  }
  return out;
}

/** The place nearest to the middle where a name covers no furniture and no door that swings. Where there is none, the one that covers the least. */
function freePlace(p: Plan, s: Space, at: Point, w: number, h: number, look: Look): Point {
  const b = boxOf(s.clear), solid = [...p.items.filter((i) => (isPoint(i) ? look.points : look.furniture) && inside(i, s.line)).map((i) => boxOf(corners(i))), ...p.columns.filter((c) => inside(c, s.line)).map((c) => ({ x: c.x - c.w / 2, y: c.y - c.h / 2, w: c.w, h: c.h }))];
  for (const o of p.openings) { if (o.kind !== 'door' && o.kind !== 'double') continue; const q = placeOf(p, o); if (!q || !s.walls.some((v) => v.id === o.wall)) continue; const deep = o.kind === 'double' ? o.w / 2 : o.w, z = boxOf([q.from, q.to, add(q.from, times(q.into, deep)), add(q.to, times(q.into, deep))]); solid.push({ x: z.x, y: z.y, w: z.w, h: z.h }); }
  if (!solid.length) return at;
  const cost = (c: Point): number => { const x = c.x - w / 2, y = c.y - h / 2, m = 30; if (![[x, y], [x + w, y], [x + w, y + h], [x, y + h]].every(([u, v]) => inside({ x: u, y: v }, s.clear))) return Infinity; let t = 0; for (const o of solid) { const a = Math.min(x + w + m, o.x + o.w) - Math.max(x - m, o.x), d = Math.min(y + h + m, o.y + o.h) - Math.max(y - m, o.y); if (a > 0 && d > 0) t += (a * d) / (w * h); } return t * 12 + far(c, at) / Math.max(b.w, b.h); };
  let best = at, least = cost(at); if (least < 0.001) return at;
  const nx = Math.min(24, Math.ceil(b.w / 130)), ny = Math.min(24, Math.ceil(b.h / 130)); for (let i = 1; i < nx; i++) for (let j = 1; j < ny; j++) { const c = { x: b.x + (b.w * i) / nx, y: b.y + (b.h * j) / ny }, k = cost(c); if (k < least - 1e-9) { least = k; best = c; } } return best;
}

/**
 * Lines of measure outside the walls. The inner line goes from the middle of one wall to the middle of the next, the outer line over the outer faces. Sides
 * that are divided alike are measured once. `k` makes the letters and distances smaller for sheets at a larger scale.
 */
export function measures(p: Plan, unitName: Unit, k = 1): Mark[] {
  const out: Mark[] = []; if (!p.walls.length) return out;
  const e = envelope(p), xs = new Set<number>(), ys = new Set<number>();
  const near = (set: Set<number>, v: number) => { if (![...set].some((x) => Math.abs(x - v) < 30)) set.add(v); };
  for (const w of p.walls) { if (w.kind === 'none') continue; const [a, b] = ends(p, w); if (Math.abs(a.x - b.x) < 1) near(xs, a.x); if (Math.abs(a.y - b.y) < 1) near(ys, a.y); }
  const row = (values: number[], at: number, flat: boolean, out_: 1 | -1) => {
    const v = [...values].sort((a, b) => a - b), pt = (x: number, y: number): Point => (flat ? { x, y } : { x: y, y: x });
    if (v.length < 2) return;
    out.push({ t: 'line', points: [pt(v[0], at), pt(v.at(-1)!, at)], as: 'measure' });
    v.forEach((x, i) => {
      out.push({ t: 'line', points: [pt(x - 45 * k, at + 45 * k), pt(x + 45 * k, at - 45 * k)], as: 'tick' }, { t: 'line', points: [pt(x, at + out_ * 90 * k), pt(x, at - out_ * 220 * k)], as: 'lead' });
      if (!i) return;
      const l = x - v[i - 1], t = lengthText(l, unitName), size = Math.min(150 * k, (l * 0.92) / (t.length * 0.55));
      if (size > 62 * k) out.push({ t: 'text', at: pt((x + v[i - 1]) / 2, at - 112 * k), s: t, as: 'measure', size, turn: flat ? 0 : -90 });
    });
  };
  const top = side(p, [...xs], true, e.y, 1), low = side(p, [...xs], true, e.y + e.h, -1), left = side(p, [...ys], false, e.x, 1), right = side(p, [...ys], false, e.x + e.w, -1), one = 420 * k, two = 860 * k, alike = (a: number[], b: number[]) => b.length <= 2 || (a.length === b.length && b.every((x) => a.some((y) => Math.abs(x - y) < 30)));
  if (top.length > 2) row(top, e.y - one, true, -1); row([e.x, e.x + e.w], e.y - (top.length > 2 ? two : one), true, -1); if (!alike(top, low)) row(low, e.y + e.h + one, true, 1);
  if (left.length > 2) row(left, e.x - one, false, -1); row([e.y, e.y + e.h], e.x - (left.length > 2 ? two : one), false, -1); if (!alike(left, right)) row(right, e.x + e.w + one + 60 * k, false, 1);
  return out;
}
/** Lines of measure that somebody put between two places. The length stands above the line and can be read from below or from the right. */
export interface Own { id: string; a: Point; b: Point }
export function ownLines(lines: readonly Own[], unitName: Unit, k = 1): Mark[] {
  return lines.flatMap((l): Mark[] => {
    const d = unit(less(l.b, l.a)), n = turn(d); let t = (Math.atan2(d.y, d.x) * 180) / Math.PI; if (t > 89.99) t -= 180; if (t < -90.01) t += 180; const r = (t * Math.PI) / 180, up = { x: Math.sin(r), y: -Math.cos(r) }, s = lengthText(far(l.a, l.b), unitName), size = Math.min(150 * k, Math.max(70 * k, (far(l.a, l.b) * 0.92) / (s.length * 0.55))), m = add(add(l.a, times(less(l.b, l.a), 0.5)), times(up, 112 * k));
    const tick = (q: Point): Mark => ({ t: 'line', points: [add(add(q, times(d, -45 * k)), times(n, 45 * k)), add(add(q, times(d, 45 * k)), times(n, -45 * k))], as: 'tick', id: l.id });
    return [{ t: 'line', points: [l.a, l.b], as: 'measure', id: l.id }, tick(l.a), tick(l.b), { t: 'text', at: m, s, as: 'measure', size, turn: Math.round(t * 100) / 100 + 0, id: l.id }];
  });
}
/** Only those lines count that reach the side on which the measure stands. */
function side(p: Plan, all: number[], flat: boolean, at: number, way: 1 | -1): number[] {
  const half = Math.max(...p.walls.map((w) => w.thick)) + 60, v = p.corners.filter((c) => ((flat ? c.y : c.x) - at) * way < half + 5).map((c) => (flat ? c.x : c.y));
  const kept = all.filter((x) => v.some((y) => Math.abs(x - y) < 30)), ends_ = [Math.min(...all), Math.max(...all)];
  return [...new Set([...kept, ...ends_])];
}

/** The whole drawing, from the floor upwards. */
export function drawing(p: Plan, look: Look): Mark[] {
  const all = spaces(p);
  return [...(look.floors ? all.map((s): Mark => ({ t: 'fill', points: s.line, holes: s.holes, as: `floor ${s.room?.kind ?? 'room'}`, id: s.room?.id })) : []), ...(look.furniture ? furniture(p, look.own) : []), ...shell(p), ...labels(p, look, all)];
}
export { far, wallOf };
