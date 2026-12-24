import { type Piece, PIECES } from './catalogue.ts';
import { THICK, type Item, type Opening, type Plan, type Room, cornerAt, emptyPlan, ends, newID, settled, spaces } from './plan.ts';
import { type Point, dot, inside, less, onLine, turn, unit as unitOf } from './geometry.ts';
import type { Own } from './draw.ts';
import { ROOMS } from './rooms.ts';
import type { Unit } from './units.ts';

/*
 * A project as it is saved: several plans under their names, what lies under the drawing, and what stands on the sheet. Whatever is opened is looked over
 * from end to end before anything of it is shown, because it may come from anywhere. Files of the first Roomwright open as well.
 */
export interface Underlay { name: string; image: string; w: number; h: number; x: number; y: number; /** Millimetres of the building for one dot of the picture. */ scale: number; turn: number; fade: number; shown: boolean; set: boolean }
/** Something that somebody wrote at a place on the plan, on site or while looking. */
export interface Pin { id: string; x: number; y: number; text: string; done: boolean }
export interface Named { id: string; name: string; plan: Plan; brief: string; about: string; pins?: Pin[]; /** Made from the brief, and nobody has changed anything in it. New layouts may take its place. */ fresh?: boolean; /** Lines of measure that somebody put on the plan. */ lines?: Own[] }
export interface Sheet { client: string; project: string; by: string; number: string; revision: string; date: string; note: string; scale: number; /** Whether a person has chosen the scale. Until then it is the largest usual one that fits. */ own: boolean; paper: 'A4' | 'A3' | 'A2'; north: number; /** From floor to ceiling, in millimetres. Wall areas are worked out with it. */ height: number; /** Whether somebody has typed the height, or it is still assumed. */ known: boolean; /** Doors and windows carry marks, and stand in a list on the sheet. */ marks: boolean; /** The electrical points have a sheet of their own behind that of the plan. */ points: boolean; /** The plan that this one is compared with: what is pulled down and what is new is drawn differently. */ against: string }
/** A side from which the model is looked at. `walls`: 0 low, 1 half, 2 full height. */
export interface View { id: string; name: string; yaw: number; tilt: number; zoom: number; walls: number; x: number; y: number; stand: boolean }
/** The floor that layouts are made for: a rectangle, or one with a corner or a side cut out. In millimetres. */
export interface Ask { shape: 'rect' | 'L' | 'T' | 'U'; w: number; h: number; cw: number; ch: number; corner: 'NE' | 'NW' | 'SE' | 'SW' }
export const emptyAsk = (): Ask => ({ shape: 'rect', w: 9144, h: 12192, cw: 3657.6, ch: 4572, corner: 'NE' });
export interface Project { version: 2; ask: Ask; title: string; unit: Unit; plans: Named[]; now: string; underlay: Underlay | null; sheet: Sheet; pieces: Piece[]; views: View[]; brief: string; saved: string }

export const emptySheet = (): Sheet => ({ client: '', project: '', by: '', number: 'A-01', revision: '0', date: '', note: '', scale: 100, own: false, paper: 'A3', north: 0, height: 3000, known: false, marks: true, points: true, against: '' });
export function newProject(title = 'New plan', unit: Unit = 'ft'): Project { const id = newID(); return { version: 2, ask: emptyAsk(), title, unit, plans: [{ id, name: 'Plan 1', plan: emptyPlan(), brief: '', about: '' }], now: id, underlay: null, sheet: { ...emptySheet(), height: unit === 'ft' ? 3048 : 3000 }, pieces: [], views: [], brief: '', saved: '' }; }
export class NotAPlan extends Error {}

const LIMIT = { corners: 4000, walls: 6000, openings: 3000, rooms: 1000, items: 4000, columns: 500 };
const no = (what: string): never => { throw new NotAPlan(`This file can’t be opened: ${what}`); };
const num = (x: unknown, what: string, low = -1e6, high = 1e6): number => (typeof x === 'number' && Number.isFinite(x) && x >= low && x <= high ? x : no(`${what} isn’t a number that a plan can have.`));
const str = (x: unknown, what: string, most = 200): string => (typeof x === 'string' && x.length <= most ? x : no(`${what} isn’t a text, or is too long.`));
const one = <T extends string>(x: unknown, of: readonly T[], what: string): T => (of.includes(x as T) ? (x as T) : no(`${what} is unknown.`));
const list = (x: unknown, what: string, most: number): Record<string, unknown>[] => { if (!Array.isArray(x) || x.length > most || x.some((y) => !y || typeof y !== 'object')) no(`${what} are missing or too many.`); return x as Record<string, unknown>[]; };

/** Reads a plan piece by piece. Nothing is taken over that isn’t known here. */
export function readPlan(raw: unknown, own: Piece[] = []): Plan {
  if (!raw || typeof raw !== 'object') no('there is no plan in it.');
  const r = raw as Record<string, unknown>, ids = new Set<string>(), id = (x: unknown): string => { const s = str(x, 'A mark', 60); if (ids.has(s)) no('two things carry the same mark.'); ids.add(s); return s; };
  const p: Plan = emptyPlan();
  p.corners = list(r.corners, 'Corners', LIMIT.corners).map((c) => ({ id: id(c.id), x: num(c.x, 'A corner'), y: num(c.y, 'A corner') }));
  const corners = new Set(p.corners.map((c) => c.id));
  p.walls = list(r.walls, 'Walls', LIMIT.walls).map((w) => { if (!corners.has(w.a as string) || !corners.has(w.b as string) || w.a === w.b) no('a wall leads to a corner that isn’t there.'); return { id: id(w.id), a: w.a as string, b: w.b as string, thick: num(w.thick, 'The thickness of a wall', 0, 2000), kind: one(w.kind, ['outer', 'inner', 'rail', 'none'] as const, 'A kind of wall') }; });
  const walls = new Set(p.walls.map((w) => w.id));
  p.openings = list(r.openings, 'Openings', LIMIT.openings).map((o) => { if (!walls.has(o.wall as string)) no('an opening stands in a wall that isn’t there.'); return { id: id(o.id), kind: one(o.kind, ['door', 'double', 'slide', 'window', 'gap'] as const, 'A kind of opening'), wall: o.wall as string, at: num(o.at, 'An opening', 0), w: num(o.w, 'An opening', 1, 30000), h: num(o.h ?? 2100, 'An opening', 1, 20000), sill: num(o.sill ?? 0, 'An opening', 0, 20000), flip: !!o.flip, swing: !!o.swing }; });
  p.rooms = list(r.rooms, 'Rooms', LIMIT.rooms).map((x): Room => { const at = (x.at ?? {}) as Record<string, unknown>; return { id: id(x.id), kind: Object.hasOwn(ROOMS, String(x.kind)) ? (x.kind as string) : 'room', name: str(x.name, 'The name of a room', 80), at: { x: num(at.x, 'A room'), y: num(at.y, 'A room') }, ...(x.finish ? { finish: str(x.finish, 'A floor', 30) } : {}), ...(x.lock ? { lock: true } : {}), ...(x.note ? { note: str(x.note, 'A note', 1000) } : {}) }; });
  p.items = list(r.items, 'Furniture', LIMIT.items).map((i): Item => { const key = str(i.key, 'A piece of furniture', 60); return { id: id(i.id), key: Object.hasOwn(PIECES, key) || own.some((q) => q.key === key) ? key : 'rect', name: str(i.name, 'The name of a piece', 80), x: num(i.x, 'A piece'), y: num(i.y, 'A piece'), w: num(i.w, 'A piece', 1, 50000), h: num(i.h, 'A piece', 1, 50000), a: num(i.a, 'A piece', -3600, 3600), flip: !!i.flip, ...(i.lock ? { lock: true } : {}), ...(typeof i.up === 'number' ? { up: num(i.up, 'The height of a point', 0, 20000) } : {}) }; });
  p.columns = list(r.columns ?? [], 'Columns', LIMIT.columns).map((c) => ({ id: id(c.id), x: num(c.x, 'A column'), y: num(c.y, 'A column'), w: num(c.w, 'A column', 1, 10000), h: num(c.h, 'A column', 1, 10000), round: !!c.round, kind: one(c.kind ?? 'column', ['column', 'duct'] as const, 'A column') }));
  return p;
}
function readPiece(x: Record<string, unknown>): Piece {
  let dots = 0; const shapes = list(x.shapes, 'The lines of a block', 3000).map((s) => { if (!Array.isArray(s.points) || (dots += s.points.length) > 60000) no('a block has too many lines.'); return { points: (s.points as unknown[]).map((q) => { if (!Array.isArray(q)) no('a block has a broken line.'); const [u, v] = q as unknown[]; return [num(u, 'A block', -200, 300), num(v, 'A block', -200, 300)] as [number, number]; }), tone: one(s.tone, ['wood', 'soft', 'paper', 'water', 'green', 'line', 'dark', 'metal'] as const, 'A colour') }; });
  return { key: str(x.key, 'A block', 60), name: str(x.name, 'A block', 80), group: 'My blocks', w: num(x.w, 'A block', 1, 50000), h: num(x.h, 'A block', 1, 50000), height: num(x.height ?? 720, 'A block', 0, 12000), front: num(x.front ?? 0, 'A block', 0, 5000), sides: num(x.sides ?? 0, 'A block', 0, 5000), stands: one(x.stands ?? 'free', ['wall', 'free', 'corner'] as const, 'A block'), words: '', shapes };
}

export function openProject(text: string): { project: Project; from: 1 | 2 } {
  if (text.length > 60e6) no('it is larger than 60 MB.');
  let raw: Record<string, unknown>;
  try { raw = JSON.parse(text) as Record<string, unknown>; } catch { return no('it isn’t a Roomwright file, or it was cut off while it was saved.'); }
  if (!raw || typeof raw !== 'object') no('it isn’t a Roomwright file.');
  if (raw.version === 1) return { project: fromFirst(raw), from: 1 };
  if (raw.version !== 2) no(typeof raw.version === 'number' && raw.version > 2 ? 'it was made with a newer Roomwright.' : 'it isn’t a Roomwright file.');
  const pieces = list(raw.pieces ?? [], 'Blocks', 300).map(readPiece), plans = list(raw.plans, 'Plans', 60).map((n): Named => ({ id: str(n.id, 'A plan', 60), name: str(n.name, 'The name of a plan', 80), brief: str(n.brief ?? '', 'A brief', 4000), about: str(n.about ?? '', 'A note', 2000), plan: readPlan(n.plan, pieces), ...(n.pins ? { pins: list(n.pins, 'Notes', 500).map((k) => ({ id: str(k.id, 'A note', 60), x: num(k.x, 'A note'), y: num(k.y, 'A note'), text: str(k.text, 'A note', 500), done: !!k.done })) } : {}), ...(n.fresh ? { fresh: true } : {}), ...(n.lines ? { lines: list(n.lines, 'Lines of measure', 500).map((k) => { const at = (q: unknown): Point => { const o = (q ?? {}) as Record<string, unknown>; return { x: num(o.x, 'A line of measure'), y: num(o.y, 'A line of measure') }; }; return { id: str(k.id, 'A line of measure', 60), a: at(k.a), b: at(k.b) }; }) } : {}) }));
  if (!plans.length) no('there is no plan in it.');
  const u = raw.underlay as Record<string, unknown> | null | undefined, s = (raw.sheet ?? {}) as Record<string, unknown>, e = emptySheet();
  const underlay: Underlay | null = u ? { name: str(u.name, 'The picture below', 200), image: /^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/=]*$/.test(String(u.image)) ? (u.image as string) : no('the picture below is broken.'), w: num(u.w, 'The picture', 1, 30000), h: num(u.h, 'The picture', 1, 30000), x: num(u.x, 'The picture'), y: num(u.y, 'The picture'), scale: num(u.scale, 'The scale', 1e-4, 1e4), turn: num(u.turn ?? 0, 'The picture', -360, 360), fade: num(u.fade ?? 0.5, 'The picture', 0, 1), shown: u.shown !== false, set: !!u.set } : null;
  const words = (k: keyof Sheet) => str(s[k] ?? e[k], 'The sheet', 300), scale = Number(s.scale ?? 100);
  const q = (raw.ask ?? {}) as Record<string, unknown>, d = emptyAsk(), ask: Ask = { shape: one(q.shape ?? 'rect', ['rect', 'L', 'T', 'U'] as const, 'The shape'), corner: one(q.corner ?? 'NE', ['NE', 'NW', 'SE', 'SW'] as const, 'The corner'), w: num(q.w ?? d.w, 'The width', 500, 200000), h: num(q.h ?? d.h, 'The depth', 500, 200000), cw: num(q.cw ?? d.cw, 'The part cut out', 0, 200000), ch: num(q.ch ?? d.ch, 'The part cut out', 0, 200000) };
  return { from: 2, project: { version: 2, ask, title: str(raw.title, 'The title', 120), unit: one(raw.unit, ['ft', 'm', 'mm'] as const, 'The unit'), plans, now: plans.some((n) => n.id === raw.now) ? (raw.now as string) : plans[0].id, underlay, pieces, brief: str(raw.brief ?? '', 'The brief', 4000), saved: str(raw.saved ?? '', 'The day', 40), sheet: { client: words('client'), project: words('project'), by: words('by'), number: words('number'), revision: words('revision'), date: words('date'), note: words('note'), scale: [20, 25, 50, 75, 100, 150, 200, 250, 500].includes(scale) ? scale : 100, paper: one(s.paper ?? 'A3', ['A4', 'A3', 'A2'] as const, 'The paper'), north: num(s.north ?? 0, 'North', -360, 360), height: num(s.height ?? 3000, 'The height of the rooms', 1500, 12000), known: !!s.known, own: !!s.own, marks: s.marks !== false, points: s.points !== false, against: str(s.against ?? '', 'The sheet', 60) }, views: list(raw.views ?? [], 'Views', 60).map((v) => ({ id: str(v.id, 'A view', 60), name: str(v.name, 'A view', 80), yaw: num(v.yaw, 'A view'), tilt: num(v.tilt, 'A view'), zoom: num(v.zoom, 'A view', 0.05, 50), walls: num(v.walls, 'A view', 0, 12000), x: num(v.x ?? 0, 'A view'), y: num(v.y ?? 0, 'A view'), stand: !!v.stand })) } };
}
export const saveProject = (p: Project): string => JSON.stringify({ ...p, saved: new Date().toISOString() });

/** The first Roomwright knew rectangles that touch each other. Out of them come walls, with every door in its place. */
function fromFirst(raw: Record<string, unknown>): Project {
  const p = newProject(str(raw.title, 'The title', 120), raw.unit === 'mm' ? 'mm' : raw.unit === 'm' ? 'm' : 'ft'), colours = (c: string): Piece['shapes'][number]['tone'] => (c === 'none' ? 'line' : 'paper');
  p.pieces = list(raw.blocks ?? [], 'Blocks', 200).map((b): Piece => ({ key: str(b.key, 'A block', 60), name: str(b.name, 'A block', 80), group: 'My blocks', w: num(b.w, 'A block', 0.01, 50000), h: num(b.h, 'A block', 0.01, 50000), height: num(b.height ?? 720, 'A block', 1, 12000), front: 0, sides: 0, stands: 'free', words: '', shapes: (Array.isArray(b.geom) ? b.geom : []).slice(0, 3000).map((g: unknown) => { const [pts, fill] = g as [unknown[], string]; return { points: (Array.isArray(pts) ? pts : no('a block has a broken line.')).map((q) => [num((q as number[])[0], 'A block', -1, 101), num((q as number[])[1], 'A block', -1, 101)] as [number, number]), tone: colours(String(fill)) }; }) }));
  const one1 = (d: Record<string, unknown>): Plan => {
    const plan = emptyPlan(), rooms = list(d.rooms, 'Rooms', 100).map((r) => ({ id: str(r.id, 'A room', 60), kind: str(r.kind, 'A room', 30), name: str(r.name, 'A room', 80), x: num(r.x, 'A room'), y: num(r.y, 'A room'), w: num(r.w, 'A room', 1), h: num(r.h, 'A room', 1), finish: typeof r.finish === 'string' ? r.finish : '' }));
    const wall = (x1: number, y1: number, x2: number, y2: number) => { const a = cornerAt(plan, { x: x1, y: y1 }, 5), b = cornerAt(plan, { x: x2, y: y2 }, 5); if (a.id !== b.id) plan.walls.push({ id: newID(), a: a.id, b: b.id, thick: THICK.inner, kind: 'inner' }); };
    for (const r of rooms) { wall(r.x, r.y, r.x + r.w, r.y); wall(r.x + r.w, r.y, r.x + r.w, r.y + r.h); wall(r.x + r.w, r.y + r.h, r.x, r.y + r.h); wall(r.x, r.y + r.h, r.x, r.y); plan.rooms.push({ id: r.id, kind: Object.hasOwn(ROOMS, r.kind) ? r.kind : 'room', name: r.name, at: { x: r.x + r.w / 2, y: r.y + r.h / 2 }, ...(r.finish ? { finish: r.finish } : {}) }); }
    settled(plan);
    const beside = new Map<string, number>(); for (const s of spaces(plan)) for (const w of s.walls) beside.set(w.id, (beside.get(w.id) ?? 0) + 1); for (const w of plan.walls) if (beside.get(w.id) === 1) { w.kind = 'outer'; w.thick = THICK.outer; }
    for (const o of list(d.openings, 'Openings', 400)) {
      const r = rooms.find((x) => x.id === o.room); if (!r) continue; const side = one(o.side, ['N', 'E', 'S', 'W'] as const, 'A side'), flat = side === 'N' || side === 'S', t = num(o.t, 'An opening', 0, 1), at: Point = flat ? { x: r.x + t * r.w, y: side === 'N' ? r.y : r.y + r.h } : { x: side === 'W' ? r.x : r.x + r.w, y: r.y + t * r.h };
      const near = plan.walls.map((w) => { const [a, b] = ends(plan, w); return { w, l: onLine(at, a, b), a, b }; }).sort((u, v) => u.l.away - v.l.away)[0]; if (!near || near.l.away > 60) continue;
      const whole = Math.hypot(near.b.x - near.a.x, near.b.y - near.a.y), width = Math.min(num(o.w, 'An opening', 1, 30000), whole - 120); if (width < 300) continue;
      const d1 = unitOf(less(near.b, near.a)), into = dot(less({ x: r.x + r.w / 2, y: r.y + r.h / 2 }, at), turn(d1)) > 0, kind = o.type === 'window' ? 'window' as const : o.type === 'gap' ? 'gap' as const : 'door' as const;
      const right = d1.x + d1.y > 0; const x: Opening = { id: newID(), kind, wall: near.w.id, at: Math.max(width / 2 + 60, Math.min(whole - width / 2 - 60, near.l.t * whole)), w: width, h: kind === 'window' ? 1200 : 2100, sill: kind === 'window' ? 900 : 0, flip: right ? !!o.flip : !o.flip, swing: into === !!o.swing }; plan.openings.push(x);
    }
    plan.items = list(d.items, 'Furniture', 600).map((i): Item => { const key = str(i.key, 'A piece', 60); return { id: newID(), key: Object.hasOwn(PIECES, key) || p.pieces.some((q) => q.key === key) ? key : 'rect', name: str(i.name, 'A piece', 80), x: num(i.x, 'A piece'), y: num(i.y, 'A piece'), w: num(i.w, 'A piece', 0.01, 50000), h: num(i.h, 'A piece', 0.01, 50000), a: num(i.a, 'A piece', -1e5, 1e5) % 360, flip: !!i.flip }; });
    return plan;
  };
  p.brief = str(raw.brief ?? '', 'The brief', 4000); p.plans = [{ id: p.now, name: 'Plan 1', plan: one1(raw), brief: p.brief, about: '' }];
  for (const o of list(raw.options ?? [], 'Saved designs', 20)) p.plans.push({ id: newID(), name: str(o.name, 'A saved design', 80), plan: one1(o.data as Record<string, unknown>), brief: String((o.data as Record<string, unknown>)?.brief ?? '').slice(0, 4000), about: '' });
  return p;
}
export { inside };
