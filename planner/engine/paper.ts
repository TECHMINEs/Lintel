import { isPoint, pieceOf } from './catalogue.ts';
import { body, changes } from './changes.ts';
import { type Mark, drawing, measures, ownLines, shell } from './draw.ts';
import { points, usualUp } from './electric.ts';
import type { Point } from './geometry.ts';
import { type Item, envelope, placeOf, spaces } from './plan.ts';
import { quantities } from './quantities.ts';
import { boxOf, inside } from './geometry.ts';
import type { Project, Sheet } from './project.ts';
import { areaText, lengthText } from './units.ts';

/*
 * The drawing sheet, in millimetres of paper. At 1:100 a wall of four metres is forty millimetres long on it, whatever printer it comes out of, as long as
 * nobody lets the printer fit the page.
 */
export interface Ink { t: 'fill' | 'line' | 'text' | 'round'; points?: Point[]; holes?: Point[][]; at?: Point; r?: number; s?: string; size?: number; bold?: boolean; align?: 'left' | 'center' | 'right'; turn?: number; color?: string; fill?: string; width?: number; dash?: [number, number] }
export interface Page { w: number; h: number; ink: Ink[]; /** Why the drawing can’t stand on this paper at this scale. */ problem: string | null }
export const PAPER: Record<Sheet['paper'], [number, number]> = { A4: [297, 210], A3: [420, 297], A2: [594, 420] };
export const SCALES = [20, 25, 50, 75, 100, 150, 200, 250, 500];
const STRIP = 64, EDGE = 10, BIND = 18;

/** What stands on the sheet, with its measures. Letters keep their size on the paper, so in the building they grow with the scale. */
const extent = (p: Project, scale = p.sheet.scale): { x: number; y: number; w: number; h: number } => { const plan = now(p), e = envelope(plan), k = scale / 100, b = boxOf([...measures(plan, p.unit, k).flatMap((m) => (m.t === 'text' ? [{ x: m.at.x - 90 * k, y: m.at.y - 90 * k }] : m.points)), { x: e.x, y: e.y }, { x: e.x + e.w, y: e.y + e.h }]); return b; };
const now = (p: Project) => (p.plans.find((n) => n.id === p.now) ?? p.plans[0]).plan;
const room = (s: Sheet): [number, number] => { const [w, h] = PAPER[s.paper]; return [w - BIND - EDGE - STRIP - 8, h - 2 * EDGE - 8]; };
/** The largest scale at which the plan stands on this paper. */
export function bestScale(p: Project, paper: Sheet['paper'] = p.sheet.paper): number | null { const [w, h] = room({ ...p.sheet, paper }); return SCALES.find((k) => { const e = extent(p, k); return e.w / k <= w && e.h / k <= h; }) ?? null; }

/** The scale of the sheet: the one that somebody chose, or the largest of the usual ones at which the plan fits. */
export const scaleOfSheet = (p: Project): number => (p.sheet.own ? p.sheet.scale : [50, 100, 200, 500].find((k) => { const e = extent(p, k), [w, h] = room(p.sheet); return e.w / k <= w && e.h / k <= h; }) ?? 100);
const FILL: Record<string, string> = { wall: '#1f1f1f', rail: '#8a8a8a', duct: '#d8d8d8', hole: '#ffffff', leaf: '#1f1f1f', piece: '#ffffff' }, PEN: Record<string, number> = { piece: 0.1, open: 0.12, jamb: 0.25, frame: 0.18, glass: 0.18, swing: 0.13, measure: 0.13, tick: 0.3, lead: 0.1, point: 0.22, wire: 0.13 };
/** Marks of the building as ink on the paper. Letters keep a size that can be read. */
function inked(all: Mark[], at: (q: Point) => Point, k: number, grey = false): Ink[] {
  const ink: Ink[] = [];
  for (const m of all) {
    const as = m.as.split(' ')[0];
    if (as === 'point' || as === 'wire') { ink.push(m.t === 'text' ? { t: 'text', at: at(m.at), s: m.s, size: m.size * k, bold: true, align: 'center', color: '#111111' } : m.t === 'fill' ? { t: 'fill', points: m.points.map(at), fill: m.as.endsWith('dark') ? '#111111' : '#ffffff', color: '#111111', width: PEN.point } : { t: 'line', points: m.points.map(at), color: as === 'wire' ? '#444444' : '#111111', width: PEN[as], ...(as === 'wire' ? { dash: [1.4, 1] as [number, number] } : {}) }); continue; }
    if (m.t === 'text' && as === 'high') { const q = at(m.at), size = 1.9, w = widthOf(m.s, size, false) / 2 + 0.3; ink.push({ t: 'fill', points: [{ x: q.x - w, y: q.y - 1.1 }, { x: q.x + w, y: q.y - 1.1 }, { x: q.x + w, y: q.y + 1.1 }, { x: q.x - w, y: q.y + 1.1 }], fill: '#ffffff' }, { t: 'text', at: q, s: m.s, size, align: 'center', color: '#111111' }); continue; }
    if (m.t === 'text') { const size = Math.max(m.as === 'measure' ? 1.7 : 1.9, Math.min(m.as === 'name' ? 3.6 : 2.7, m.size * k)); ink.push({ t: 'text', at: at(m.at), s: m.s, size, bold: m.as === 'name', align: 'center', turn: m.turn, color: m.as === 'name' ? '#111111' : '#333333' }); }
    else if (m.t === 'fill') ink.push({ t: 'fill', points: m.points.map(at), fill: grey && as === 'wall' ? '#c9c9c9' : FILL[as] ?? '#ffffff', ...(grey && as === 'wall' ? { color: '#7a7a7a', width: 0.12 } : {}), ...(as === 'piece' ? { color: '#6b6b6b', width: 0.1 } : as === 'duct' ? { color: '#1f1f1f', width: 0.18 } : {}) });
    else ink.push({ t: 'line', points: m.points.map(at), color: as === 'piece' || as === 'lead' || as === 'swing' ? '#6b6b6b' : '#1f1f1f', width: PEN[as] ?? 0.15, ...(as === 'open' ? { dash: [1, 0.8] as [number, number] } : {}) });
  }
  return ink;
}
/** The sheet of the plan, or the one of its electrical points: the same plan in grey, the points in black, and what each sign means with its number. */
export const electricNumber = (n: string): string => (/^[A-Za-z]+(?=[-\s]?\d)/.test(n) ? n.replace(/^[A-Za-z]+/, 'E') : `${n || '1'}-E`);
export function page(p0: Project, what: 'plan' | 'points' = 'plan'): Page {
  const p = { ...p0, sheet: { ...p0.sheet, scale: scaleOfSheet(p0) } }, s = p.sheet, [w, h] = PAPER[s.paper], ink: Ink[] = [], e = extent(p), [rw, rh] = room(s), k = 1 / s.scale, plan = now(p), electric = what === 'points', named = p.plans.find((n) => n.id === p.now) ?? p.plans[0];
  let problem: string | null = null;
  if (!plan.walls.length) problem = 'There is nothing on the plan yet.';
  else if (electric && !plan.items.some(isPoint)) problem = 'There are no electrical points on this plan yet.';
  else if (e.w * k > rw || e.h * k > rh) { const b = bestScale(p), up = (['A3', 'A2'] as const).find((x) => PAPER[x][0] > w && (bestScale(p, x) ?? 1e9) <= s.scale); problem = `At 1:${s.scale} the plan doesn’t fit on ${s.paper}. ${[b ? `Take 1:${b}` : '', up ? `take ${up}` : ''].filter(Boolean).join(', or ') || 'Divide it over several sheets'}.`; }
  // The plan in its middle.
  const ox = BIND + 4 + (rw - e.w * k) / 2, oy = EDGE + 4 + (rh - e.h * k) / 2, at = (q: Point): Point => ({ x: ox + (q.x - e.x) * k, y: oy + (q.y - e.y) * k });
  const all: Mark[] = [...drawing(plan, { unit: p.unit, names: true, areas: !electric, sizes: !electric, furniture: true, floors: false, own: p.pieces, least: 2.1 / k, points: electric }), ...measures(plan, p.unit, s.scale / 100), ...(electric ? [] : ownLines(named.lines ?? [], p.unit, s.scale / 100))];
  // Against an earlier plan: what stays is grey, what is new is black, and what goes is a broken outline.
  const base = electric ? undefined : p.plans.find((n) => n.id === s.against && n.id !== named.id), diff = base ? changes(base.plan, plan) : null;
  if (diff) for (const x of diff.gone) { const q = body(x).map(at); ink.push({ t: 'fill', points: q, fill: '#ffffff' }, { t: 'line', points: [...q, q[0]], color: '#b3261e', width: 0.22, dash: [1.1, 0.8] }, { t: 'line', points: [q[0], q[2]], color: '#b3261e', width: 0.12 }, { t: 'line', points: [q[1], q[3]], color: '#b3261e', width: 0.12 }); }
  ink.push(...inked(all, at, k, !!diff || electric)); if (electric) ink.push(...inked(points(plan, 3.1 / k, true, (up) => lengthText(up, p.unit)), at, k));
  if (diff) {
    // New walls go over the grey ones, and the openings in them are cut out again.
    for (const x of diff.fresh) ink.push({ t: 'fill', points: body(x).map(at), fill: '#1f1f1f' });
    for (const m of shell(plan)) if (m.t === 'fill' && ['hole', 'leaf'].includes(m.as)) ink.push({ t: 'fill', points: m.points.map(at), fill: FILL[m.as] }); else if (m.t === 'line' && ['jamb', 'frame', 'glass', 'swing'].includes(m.as)) ink.push({ t: 'line', points: m.points.map(at), color: m.as === 'swing' ? '#6b6b6b' : '#1f1f1f', width: PEN[m.as] });
    const y0 = h - EDGE - 8, x0 = BIND + 3; let u = x0; for (const [words, kind] of [['stays', 0], [`new, ${lengthText(diff.built * 1000, p.unit)}`, 1], [`pulled down, ${lengthText(diff.pulled * 1000, p.unit)}`, 2]] as const) { const q = [{ x: u, y: y0 - 1.3 }, { x: u + 7, y: y0 - 1.3 }, { x: u + 7, y: y0 + 1.3 }, { x: u, y: y0 + 1.3 }]; ink.push(kind === 2 ? { t: 'line', points: [...q, q[0]], color: '#b3261e', width: 0.22, dash: [1.1, 0.8] } : { t: 'fill', points: q, fill: kind ? '#1f1f1f' : '#c9c9c9', color: '#7a7a7a', width: 0.12 }, { t: 'text', at: { x: u + 8.5, y: y0 }, s: words, size: 2.4, align: 'left', color: '#1f1f1f' }); u += 14 + widthOf(words, 2.4, false); }
    ink.push({ t: 'text', at: { x: u + 2, y: y0 }, s: `compared with ${base!.name}`, size: 2.1, align: 'left', color: '#666666' });
  }
  // Marks of doors and windows: a door’s in its swing, a window’s in its room, so that they keep clear of the lines of measure.
  const floors = spaces(plan).map((q) => q.line), list = s.marks && !electric ? quantities(plan, s.height, p.pieces).openings.filter((o) => o.mark[0] !== 'O') : [];
  for (const o of list) for (const id of o.ids) { const x = plan.openings.find((y) => y.id === id)!, q = placeOf(plan, x); if (!q) continue; const leaf = x.kind === 'door' || x.kind === 'double', inner = floors.some((l) => inside({ x: q.mid.x + q.into.x * (q.thick / 2 + 60), y: q.mid.y + q.into.y * (q.thick / 2 + 60) }, l)), away = q.thick / 2 + Math.max(3.1 * s.scale, leaf ? x.w * (x.kind === 'double' ? 0.2 : 0.46) : 0), way = leaf || inner ? 1 : -1, c = at({ x: q.mid.x + q.into.x * away * way, y: q.mid.y + q.into.y * away * way }); ink.push({ t: 'round', at: c, r: 2.3, color: '#1f1f1f', width: 0.15, fill: '#ffffff' }, { t: 'text', at: c, s: o.mark, size: 1.75, align: 'center', bold: true, color: '#1f1f1f' }); }
  // The frame and the strip on the right.
  const box = (x: number, y: number, a: number, b: number, width: number) => ink.push({ t: 'line', points: [{ x, y }, { x: x + a, y }, { x: x + a, y: y + b }, { x, y: y + b }, { x, y }], color: '#1f1f1f', width });
  const X = w - EDGE - STRIP, line = (y: number, width = 0.18) => ink.push({ t: 'line', points: [{ x: X, y }, { x: w - EDGE, y }], color: '#1f1f1f', width }), text = (t: string, x: number, y: number, size: number, more: Partial<Ink> = {}) => ink.push({ t: 'text', s: t, at: { x, y }, size, align: 'left', color: '#1f1f1f', ...more });
  box(BIND, EDGE, w - BIND - EDGE, h - 2 * EDGE, 0.5); ink.push({ t: 'line', points: [{ x: X, y: EDGE }, { x: X, y: h - EDGE }], color: '#1f1f1f', width: 0.35 });
  const field = (name: string, value: string, y: number, x = X + 3, bold = false) => { text(name, x, y, 1.9, { color: '#666666' }); wrap(value || '–', STRIP - 6 - (x - X - 3), bold ? 3.6 : 2.9).slice(0, 2).forEach((t, i) => text(t, x, y + 3.7 + i * 3.6, bold ? 3.6 : 2.9, { bold })); };
  let y = h - EDGE - 72;
  line(y, 0.35); field('Project', s.project || p.title, y + 3.5, X + 3, true); line(y + 14); field('Client', s.client, y + 17); line(y + 26); field('Drawing', electric ? `Electrical points, ${named.name}` : named.name, y + 29); line(y + 38);
  field('Drawn by', s.by, y + 41); field('Date', s.date, y + 41, X + 36); line(y + 50); field('Scale', `1:${s.scale} on ${s.paper}`, y + 53); field('Number', electric ? electricNumber(s.number) : s.number, y + 53, X + 36, true); line(y + 62); text('Revision', X + 3, y + 65.5, 1.9, { color: '#666666' }); text(s.revision || '0', X + 18, y + 66.2, 3.2, { bold: true }); text('Check every measure on site.', X + 26, y + 66, 2, { color: '#666666' });
  text(electric ? 'Broken lines lead from a switchboard to what it switches. An electrician has to check load, circuits, earthing and the distances from water before work begins.' : 'Lines of measure: outer over the faces, inner from middle to middle of the walls. Sizes of rooms: between the faces.', BIND + 3, h - EDGE - 2.6, 1.9, { color: '#666666' });
  // North, and a bar that stays true when the sheet is copied smaller.
  const nx = X + STRIP - 13, ny = EDGE + 14, r = 8, a = (s.north * Math.PI) / 180, pt = (d: number, t: number): Point => ({ x: nx + Math.sin(a + t) * d, y: ny - Math.cos(a + t) * d });
  ink.push({ t: 'round', at: { x: nx, y: ny }, r, color: '#1f1f1f', width: 0.25 }, { t: 'fill', points: [pt(r, 0), pt(r * 0.62, 2.62), pt(r * 0.3, Math.PI), pt(r * 0.62, -2.62)], fill: '#1f1f1f' }); const t = pt(r + 2.6, 0); text('N', t.x, t.y, 3, { bold: true, align: 'center' });
  const bar = s.scale <= 50 ? 2 : s.scale <= 100 ? 5 : 10, feet = p.unit === 'ft', part = feet ? (s.scale <= 50 ? 5 : 10) * 304.8 : bar * 1000, bx = X + 3, by = EDGE + 26; const lb = Math.min(part * k, STRIP - 10); if (part * k <= STRIP - 10) { ink.push({ t: 'fill', points: [{ x: bx, y: by }, { x: bx + lb / 2, y: by }, { x: bx + lb / 2, y: by + 1.4 }, { x: bx, y: by + 1.4 }], fill: '#1f1f1f' }); ink.push({ t: 'line', points: [{ x: bx, y: by }, { x: bx + lb, y: by }, { x: bx + lb, y: by + 1.4 }, { x: bx, y: by + 1.4 }, { x: bx, y: by }], color: '#1f1f1f', width: 0.2 }); text('0', bx, by + 4, 2); text(feet ? `${Math.round(part / 304.8)} ft` : `${part / 1000} m`, bx + lb, by + 4, 2, { align: 'right' }); }
  if (electric) {
    y = EDGE + 38; line(y - 4); text('What the signs mean', X + 3, y, 2.4, { bold: true }); text('Nos', X + STRIP - 3, y, 2, { align: 'right', color: '#666666' }); y += 5.4;
    for (const o of quantities(plan, s.height).points) { const q = pieceOf(o.key), g = 4.2 / Math.max(q.w, q.h), sign: Item = { id: '', key: o.key, name: '', x: 0, y: 0, w: q.w, h: q.h, a: 0, flip: false }; ink.push(...inked(points({ ...plan, items: [sign] }, 0, false), (u) => ({ x: X + 6 + u.x * g, y: y + u.y * g }), g)); text(cutTo(o.name, 24, 2.3), X + 11, y, 2.3); text(q.point!.up === null ? (o.key === 'e-floor' ? 'floor' : 'ceiling') : lengthText(usualUp(o.key, p.unit === 'ft')!, p.unit), X + 52, y, 2, { align: 'right', color: '#444444' }); text(String(o.count), X + STRIP - 3, y, 2.3, { align: 'right', bold: true }); y += 5.3; }
    line(y - 1.6); text('All points', X + 3, y + 1.4, 2.3, { bold: true }); text(String(quantities(plan, s.height).points.reduce((t, o) => t + o.count, 0)), X + STRIP - 3, y + 1.4, 2.3, { align: 'right', bold: true }); y += 7; for (const t of wrap('Heights are from the finished floor to the middle of the point. Where another height is written beside a sign, it counts.', STRIP - 6, 2)) { text(t, X + 3, y, 2, { color: '#444444' }); y += 3; }
    return { w, h, ink, problem };
  }
  // The rooms with their floor. As many as there is place for, and the rest is counted.
  y = EDGE + 38; line(y - 4); text('Rooms, between the walls', X + 3, y, 2.4, { bold: true }); y += 4.4; const rooms = spaces(plan).filter((q) => q.room), end = h - EDGE - 72 - (s.note ? 20 : 6), fit = Math.floor((end - y) / 3.9);
  const shown = rooms.length > fit ? rooms.slice(0, Math.max(0, fit - 1)) : rooms; for (const q of shown) { const xs = q.clear.map((c) => c.x), ys = q.clear.map((c) => c.y), a1 = Math.max(...xs) - Math.min(...xs), b1 = Math.max(...ys) - Math.min(...ys), full = q.area > a1 * b1 * 0.985; text(cutTo(q.room!.name, 24, 2.3), X + 3, y, 2.3); text(full ? `${lengthText(a1, p.unit).replace(' m', '')} × ${lengthText(b1, p.unit).replace(' m', '')}` : '', X + 46, y, 2, { align: 'right', color: '#444444' }); text(areaText(q.area, p.unit).replace('sq ft', 'sf'), X + STRIP - 3, y, 2.3, { align: 'right' }); y += 3.9; } if (shown.length < rooms.length) text(`and ${rooms.length - shown.length} more`, X + 3, y, 2.3, { color: '#666666' });
  // Doors and windows by their marks.
  if (list.length && shown.length === rooms.length && end - y > 14) { y += 3.2; line(y - 3.4); text('Doors and windows', X + 3, y, 2.4, { bold: true }); y += 4.4; const n = Math.floor((end - y) / 3.9), some = list.length > n ? list.slice(0, Math.max(0, n - 1)) : list; for (const o of some) { text(o.mark, X + 3, y, 2.3, { bold: true }); text(cutTo(o.kind, 20, 2.2), X + 10, y, 2.2); text(`${lengthText(o.w, p.unit).replace(' m', '')} × ${lengthText(o.h, p.unit).replace(' m', '')}`, X + 52, y, 2, { align: 'right', color: '#444444' }); text(String(o.count), X + STRIP - 3, y, 2.3, { align: 'right' }); y += 3.9; } if (some.length < list.length) text(`and ${list.length - some.length} more, in the Excel file`, X + 3, y, 2.3, { color: '#666666' }); }
  if (s.note) { const ny1 = h - EDGE - 72 - 16; line(ny1 - 3); wrap(s.note, STRIP - 6, 2.3).slice(0, 4).forEach((q, i) => text(q, X + 3, ny1 + 1 + i * 3.4, 2.3)); }
  return { w, h, ink, problem };
}
/** Up to three plans beside each other on one sheet, all at the same scale, for a client to choose from. */
export function choice(p: Project, ids: string[], said: (id: string) => { figures: string; lines: string[] }): Page {
  const s = p.sheet, [w, h] = PAPER[s.paper], ink: Ink[] = [], some = p.plans.filter((n) => ids.includes(n.id) && n.plan.walls.length).slice(0, 3), cell = (w - 24 - 8 * (some.length - 1)) / Math.max(1, some.length), top = 25, deep = h - top - 62;
  const text = (t: string, x: number, y: number, size: number, more: Partial<Ink> = {}) => ink.push({ t: 'text', s: t, at: { x, y }, size, align: 'left', color: '#1f1f1f', ...more }), rule = (y: number, from = 12, to = w - 12) => ink.push({ t: 'line', points: [{ x: from, y }, { x: to, y }], color: '#1f1f1f', width: 0.25 });
  if (!some.length) return { w, h, ink, problem: 'There is no plan to show yet.' };
  const box = some.map((n) => { const e = envelope(n.plan); return { x: e.x - 100, y: e.y - 620, w: e.w + 200, h: e.h + 720 }; }), scale = [50, 100, 150, 200, 250, 500].find((k) => box.every((b) => b.w / k <= cell && b.h / k <= deep)), k = 1 / (scale ?? 500);
  text(s.project || p.title, 12, 13, 6, { bold: true }); if (s.client) text(`for ${s.client}`, 12, 19.4, 3, { color: '#555555' }); text([s.by, s.date].filter(Boolean).join(', '), w - 12, 13, 3, { align: 'right', color: '#555555' }); rule(22.6);
  some.forEach((n, i) => {
    const x0 = 12 + i * (cell + 8), b = box[i], ox = x0 + (cell - b.w * k) / 2, oy = top + Math.max(0, (deep - b.h * k) / 2), at = (q: Point): Point => ({ x: ox + (q.x - b.x) * k, y: oy + (q.y - b.y) * k }), e = envelope(n.plan), wide = { id: 'w', a: { x: e.x, y: e.y - 330 / (100 * k) }, b: { x: e.x + e.w, y: e.y - 330 / (100 * k) } };
    ink.push(...inked([...drawing(n.plan, { unit: p.unit, names: true, areas: true, sizes: true, furniture: true, floors: false, own: p.pieces, least: 2.1 / k }), ...ownLines([wide], p.unit, 1 / (100 * k))], at, k));
    let y = h - 32; const said1 = said(n.id); rule(y - 5, x0, x0 + cell); text(n.name, x0, y, 4, { bold: true }); text(said1.figures, x0 + cell, y, 2.4, { align: 'right', color: '#555555' }); y += 5; for (const l of said1.lines.slice(0, 5)) for (const t of wrap(l, cell, 2.4).slice(0, 2)) { if (y > h - 9) break; text(t, x0, y, 2.4, { color: '#333333' }); y += 3.5; }
  });
  text(scale ? `1:${scale} on ${s.paper}. For choosing between, not for building.` : 'Not to scale. For choosing between, not for building.', w - 12, h - 5, 2.2, { align: 'right', color: '#666666' }); return { w, h, ink, problem: scale ? null : `The plans are too large for ${s.paper} beside each other. Take a larger sheet or fewer plans.` };
}
const cutTo = (s: string, w: number, size: number): string => { let t = s; while (t.length > 1 && widthOf(t, size, false) > w) t = t.slice(0, -1); return t === s ? s : `${t.trimEnd()}…`; };
function wrap(s: string, w: number, size: number): string[] { const out: string[] = []; for (const para of s.split('\n')) { let t = ''; for (const word of para.split(/\s+/)) { const u = t ? `${t} ${word}` : word; if (widthOf(u, size, false) <= w || !t) t = u; else { out.push(t); t = word; } } out.push(t); } return out; }

// Widths of the letters of Helvetica, in thousandths of its size.
const W1 = '278 278 355 556 556 889 667 191 333 333 389 584 278 333 278 278 556 556 556 556 556 556 556 556 556 556 278 278 584 584 584 556 1015 667 667 722 722 667 611 778 722 278 500 667 556 833 722 778 667 778 722 667 611 722 667 944 667 667 611 278 278 278 469 556 333 556 556 500 556 556 278 556 556 222 222 500 222 833 556 556 556 556 333 500 278 556 500 722 500 500 500 334 260 334 584'.split(' ').map(Number);
const W2 = '278 333 474 556 556 889 722 238 333 333 389 584 278 333 278 278 556 556 556 556 556 556 556 556 556 556 333 333 584 584 584 611 975 722 722 722 722 667 611 778 722 278 556 722 611 833 722 778 667 778 722 667 611 722 667 944 667 667 611 333 278 333 584 556 333 556 611 556 611 556 333 611 611 278 278 556 278 889 611 611 611 611 389 556 333 611 556 778 556 556 500 389 280 389 584'.split(' ').map(Number);
export function widthOf(s: string, size: number, bold: boolean): number { let n = 0; for (const c of s) { const i = c.charCodeAt(0) - 32; n += i >= 0 && i < 95 ? (bold ? W2 : W1)[i] : c === '’' || c === '‘' ? (bold ? 278 : 222) : c === '½' || c === '¼' || c === '¾' ? 834 : c === '…' || c === '—' ? 1000 : c === '×' ? 584 : 556; } return (n * size) / 1000; }
