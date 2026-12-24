import { type Piece, type Tone, pieceOf, shapeAt } from './catalogue.ts';
import { type Point, add, dot, far, heart, less, times, turn, unit } from './geometry.ts';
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
export interface Look { unit: Unit; names: boolean; areas: boolean; sizes: boolean; furniture: boolean; floors: boolean; own?: Piece[] }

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
  return p.items.flatMap((i) => pieceOf(i.key, own).shapes.map((s): Mark => (s.tone === 'line' ? { t: 'line', points: shapeAt(s, i), as: 'piece line', id: i.id } : { t: 'fill', points: shapeAt(s, i), as: `piece ${PAINT[s.tone]}`, id: i.id })));
}

/** Names, areas and sizes, each where the room has the most place for it, and small enough to fit. */
export function labels(p: Plan, look: Look, all: Space[] = spaces(p)): Mark[] {
  const out: Mark[] = [];
  for (const s of all) {
    if (!s.room) continue;
    const xs = s.clear.map((q) => q.x), ys = s.clear.map((q) => q.y), w = Math.max(...xs) - Math.min(...xs), h = Math.max(...ys) - Math.min(...ys), square = s.area > w * h * 0.985 && !s.holes.length;
    const lines: [string, string, number][] = [];
    if (look.names) lines.push([s.room.name, 'name', 1]);
    if (look.sizes) lines.push([square ? `${lengthText(w, look.unit)} × ${lengthText(h, look.unit)}` : areaText(s.area, look.unit), 'size', 0.78]); else if (look.areas) lines.push([areaText(s.area, look.unit), 'size', 0.78]);
    if (!lines.length) continue;
    const free = heart(s.clear.length > 2 ? s.clear : s.line, s.holes), bw = { x: (Math.min(...xs) + Math.max(...xs)) / 2, y: (Math.min(...ys) + Math.max(...ys)) / 2 }, full = s.area > w * h * 0.97 && !s.holes.length, room = full ? { at: bw, room: Math.min(w, h) / 2 } : free, longest = Math.max(...lines.map(([t, , k]) => t.length * k)), size = Math.max(95, Math.min(260, (Math.min(w, full ? w : room.room * 2.4) * 0.86) / (longest * 0.56), (h * 0.7) / (lines.length * 1.3)));
    let y = room.at.y - ((lines.length - 1) * size * 1.25) / 2;
    for (const [t, as, k] of lines) { out.push({ t: 'text', at: { x: room.at.x, y }, s: t, as, size: size * k, id: s.room.id }); y += size * 1.25; }
  }
  return out;
}

/** Lines of measure outside the walls: every room along each side, and the whole. */
export function measures(p: Plan, unitName: Unit): Mark[] {
  const out: Mark[] = []; if (!p.walls.length) return out;
  const e = envelope(p), xs = new Set<number>(), ys = new Set<number>();
  const near = (set: Set<number>, v: number) => { if (![...set].some((x) => Math.abs(x - v) < 30)) set.add(v); };
  for (const w of p.walls) { if (w.kind === 'none') continue; const [a, b] = ends(p, w); if (Math.abs(a.x - b.x) < 1) near(xs, a.x); if (Math.abs(a.y - b.y) < 1) near(ys, a.y); }
  const row = (values: number[], at: number, flat: boolean, further: number) => {
    const v = [...values].sort((a, b) => a - b), pt = (x: number, y: number): Point => (flat ? { x, y } : { x: y, y: x });
    if (v.length < 2) return;
    out.push({ t: 'line', points: [pt(v[0], at), pt(v.at(-1)!, at)], as: 'measure' });
    v.forEach((x, i) => { out.push({ t: 'line', points: [pt(x - 45, at + (flat ? 45 : 45)), pt(x + 45, at - 45)], as: 'tick' }, { t: 'line', points: [pt(x, at - further * 90), pt(x, at + further * 220)], as: 'lead' }); if (i) { const l = x - v[i - 1], t = lengthText(l, unitName), size = Math.min(150, (l * 0.92) / (t.length * 0.55)); if (size > 62) out.push({ t: 'text', at: pt((x + v[i - 1]) / 2, at - (flat ? 95 : 95)), s: t, as: 'measure', size, turn: flat ? 0 : -90 }); } });
  };
  const top = side(p, [...xs], true, e.y), left = side(p, [...ys], false, e.x);
  if (top.length > 2) row(top, e.y - 420, true, 1); row([Math.min(...xs), Math.max(...xs)], e.y - (top.length > 2 ? 860 : 420), true, 1);
  if (left.length > 2) row(left, e.x - 420, false, 1); row([Math.min(...ys), Math.max(...ys)], e.x - (left.length > 2 ? 860 : 420), false, 1);
  return out;
}
/** Only those lines count that reach the side on which the measure stands. */
function side(p: Plan, all: number[], flat: boolean, at: number): number[] {
  const half = Math.max(...p.walls.map((w) => w.thick)) + 60, v = p.corners.filter((c) => (flat ? c.y : c.x) - at < half + 5).map((c) => (flat ? c.x : c.y));
  const kept = all.filter((x) => v.some((y) => Math.abs(x - y) < 30));
  const ends_ = [Math.min(...all), Math.max(...all)];
  return [...new Set([...kept, ...ends_])];
}

/** The whole drawing, from the floor upwards. */
export function drawing(p: Plan, look: Look): Mark[] {
  const all = spaces(p);
  return [...(look.floors ? all.map((s): Mark => ({ t: 'fill', points: s.line, holes: s.holes, as: `floor ${s.room?.kind ?? 'room'}`, id: s.room?.id })) : []), ...(look.furniture ? furniture(p, look.own) : []), ...shell(p), ...labels(p, look, all)];
}
export { far, wallOf };
