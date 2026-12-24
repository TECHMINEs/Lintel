import { PIECES, isPoint, pieceOf } from './catalogue.ts';
import { area, far, onLine } from './geometry.ts';
import { rim } from './outline.ts';
import { type Opening, type Plan, ends, spaces, wallOf } from './plan.ts';
import type { Project } from './project.ts';

/*
 * What a room needs of floor, skirting and wall, and which doors, windows and pieces there are. Everything is measured between the finished faces of the
 * walls as they are drawn, and there are no prices.
 */
export interface RoomRow { name: string; floor: number; round: number; skirting: number; walls: number; openings: number; ceiling: number; doors: number; windows: number }
export interface OpeningRow { mark: string; kind: string; w: number; h: number; sill: number; count: number; where: string[]; /** Which openings on the plan carry this mark. */ ids: string[] }
export interface PieceRow { name: string; w: number; h: number; count: number; where: string[] }
export interface PointRow { key: string; name: string; count: number; /** How many in which room. */ where: Record<string, number> }
export interface Quantities { rooms: RoomRow[]; openings: OpeningRow[]; pieces: PieceRow[]; points: PointRow[]; whole: { floor: number; built: number; skirting: number; walls: number } }

const SAY: Record<Opening['kind'], string> = { door: 'Door', double: 'Double door', slide: 'Sliding door', window: 'Window', gap: 'Opening without a door' };
export function quantities(p: Plan, height: number, own: Project['pieces'] = []): Quantities {
  const all = spaces(p), rooms: RoomRow[] = [], marks = new Map<string, OpeningRow>(), pieces = new Map<string, PieceRow>();
  const nameOf = (id: string) => all.filter((s) => s.walls.some((w) => w.id === id)).map((s) => s.room?.name ?? 'Room');
  for (const s of all) {
    // A line that is no wall has no skirting and nothing to paint.
    let round = 0; const bare = s.walls.filter((w) => wallOf(p, w.id)?.kind === 'none').reduce((t, w) => t + far(w.from, w.to), 0);
    s.clear.forEach((a, i) => { round += far(a, s.clear[(i + 1) % s.clear.length]); });
    const own1 = p.openings.filter((o) => s.walls.some((w) => w.id === o.wall)), side = Math.max(0, round - bare), low = own1.filter((o) => o.sill < 50).reduce((t, o) => t + o.w, 0), holes = own1.reduce((t, o) => t + o.w * Math.min(o.h, height - o.sill), 0);
    rooms.push({ name: s.room?.name ?? 'Room', floor: s.area / 1e6, round: round / 1000, skirting: Math.max(0, side - low) / 1000, walls: Math.max(0, side * height - holes) / 1e6, openings: holes / 1e6, ceiling: s.area / 1e6, doors: own1.filter((o) => ['door', 'double', 'slide'].includes(o.kind)).length, windows: own1.filter((o) => o.kind === 'window').length });
  }
  const count = { D: 0, W: 0, O: 0 };
  for (const o of [...p.openings].sort((a, b) => a.kind.localeCompare(b.kind) || b.w - a.w)) {
    const key = `${o.kind} ${Math.round(o.w)} ${Math.round(o.h)} ${Math.round(o.sill)}`, had = marks.get(key), where = nameOf(o.wall).join(' – ');
    if (had) { had.count++; had.where.push(where); had.ids.push(o.id); } else { const l = o.kind === 'window' ? 'W' as const : o.kind === 'gap' ? 'O' as const : 'D' as const; marks.set(key, { mark: `${l}${++count[l]}`, kind: SAY[o.kind], w: o.w, h: o.h, sill: o.sill, count: 1, where: [where], ids: [o.id] }); }
  }
  const points = new Map<string, PointRow>(); for (const i of p.items) if (isPoint(i)) { const r = points.get(i.key) ?? { key: i.key, name: pieceOf(i.key).name, count: 0, where: {} }, at = all.find((x) => x.room && insideBox(x.line, i))?.room?.name ?? 'outside'; r.count++; r.where[at] = (r.where[at] ?? 0) + 1; points.set(i.key, r); }
  for (const i of p.items) { if (isPoint(i) || ['stairs', 'lift'].includes(i.key)) continue; const name = i.name || pieceOf(i.key, own).name, key = `${name} ${i.w} ${i.h}`, s = all.find((x) => x.room && insideBox(x.line, i)), had = pieces.get(key), where = s?.room?.name ?? 'outside'; if (had) { had.count++; had.where.push(where); } else pieces.set(key, { name, w: i.w, h: i.h, count: 1, where: [where] }); }
  const sum = (k: 'floor' | 'skirting' | 'walls') => rooms.reduce((t, r) => t + r[k], 0);
  return { rooms, openings: [...marks.values()], pieces: [...pieces.values()].sort((a, b) => a.name.localeCompare(b.name)), points: Object.keys(PIECES).flatMap((k) => points.get(k) ?? []), whole: { floor: sum('floor'), skirting: sum('skirting'), walls: sum('walls'), built: built(p) } };
}
function insideBox(line: { x: number; y: number }[], q: { x: number; y: number }): boolean { let yes = false; for (let i = 0, j = line.length - 1; i < line.length; j = i++) { const a = line[i], b = line[j]; if ((a.y > q.y) !== (b.y > q.y) && q.x < ((b.x - a.x) * (q.y - a.y)) / (b.y - a.y) + a.x) yes = !yes; } return yes; }
/** The floor with all its walls, out to the outside of the outer ones. */
function built(p: Plan): number { const all = spaces(p); let sum = all.reduce((t, s) => t + s.gross, 0); const seen = new Map<string, number>(); for (const s of all) for (const w of s.walls) seen.set(w.id, (seen.get(w.id) ?? 0) + 1); for (const s of all) for (const w of s.walls) if (seen.get(w.id) === 1) { const x = wallOf(p, w.id); if (x) sum += (far(w.from, w.to) * x.thick) / 2; }
  // The squares at the corners: one more where the house turns outwards, one less where it turns in.
  const line = rim(p) ?? [], way = Math.sign(area(line)), half = (a: { x: number; y: number }, b: { x: number; y: number }) => (p.walls.filter((w) => { const [c, d] = ends(p, w), m = { x: a.x + ((b.x - a.x) * 60) / (far(a, b) || 1), y: a.y + ((b.y - a.y) * 60) / (far(a, b) || 1) }; return onLine(m, c, d).away < 2; })[0]?.thick ?? 0) / 2;
  line.forEach((q, i) => { const a = line[(i + line.length - 1) % line.length], b = line[(i + 1) % line.length], turn = (q.x - a.x) * (b.y - q.y) - (q.y - a.y) * (b.x - q.x), sine = turn / (far(a, q) * far(q, b) || 1); sum += Math.sign(sine) * way * half(q, a) * half(q, b) * Math.abs(sine); });
  return sum / 1e6;
}
