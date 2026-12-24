import { says } from './device.ts';
import { NoCad, readCad } from '../engine/cadread.ts';
import { type Found, type Line, findWalls, linesOf, named, squaring, takeOver } from '../engine/find.ts';
import { type Point, boxOf } from '../engine/geometry.ts';
import type { Plan } from '../engine/plan.ts';
import type { Underlay } from '../engine/project.ts';
import type { PageRead, Read } from './reader.ts';
import { bytesOf } from './share.ts';
import type { Stage } from './stage.ts';
import { office } from './state.ts';
import { button, dialog, field, h, note, pick } from './ui.ts';

/* A plan that exists already goes under the drawing: from a PDF, a photograph or a CAD file. Then its scale is set, and walls are drawn or found over it. */
let reader: Promise<typeof import('./reader.ts')> | null = null, open: { read: Read; page: PageRead; n: number; name: string } | null = null, cad: { lines: Line[]; at: Point } | null = null;
export const found: { now: Found | null; off: Set<number> } = { now: null, off: new Set() };
const load = () => (reader ??= (async () => { const src = document.getElementById('reader')?.textContent ?? ''; if (src.length < 1000) throw new Error('This file can’t read PDFs.'); const url = URL.createObjectURL(new Blob([src], { type: 'text/javascript' })); try { return (await import(/* @vite-ignore */ url)) as typeof import('./reader.ts'); } finally { URL.revokeObjectURL(url); } })());

export async function takeFile(file: File, stage: Stage, busy: (words: string | null) => void): Promise<void> {
  const name = file.name, ext = name.toLowerCase().split('.').pop() ?? '';
  if (file.size > 80e6) { office.say(`${name} is larger than 80 MB.`, true); return; }
  busy(`Opening ${name}`); await new Promise((r) => setTimeout(r, 30));
  try {
    if (ext === 'pdf' || file.type === 'application/pdf') { const m = await load(), read = await m.openPDF(new Uint8Array(await file.arrayBuffer())); open?.read.close(); busy(null); if (read.pages === 1) await usePage(read, 1, name, stage); else await choosePage(read, name, stage); }
    else if (ext === 'dxf' || ext === 'dwg') useCad(await file.text(), name, stage);
    else if (/^image\//.test(file.type) || ['png', 'jpg', 'jpeg', 'webp', 'heic'].includes(ext)) await usePicture(file, stage);
    else office.say(`${name} is of a kind that can’t be put under a plan. A PDF, a photograph, or a CAD drawing saved as DXF can.`, true);
  } catch (e) { const s = String((e as Error)?.message ?? e); office.say(e instanceof NoCad ? s : /password/i.test(s) ? `${name} is locked with a password. Save it once without one.` : ext === 'pdf' ? `${name} can’t be read. It may be broken: open it in a PDF viewer, print it to a new PDF, and take that.` : ext === 'heic' ? says('This browser can’t show HEIC photographs. Export it as JPEG first.') : `${name} can’t be opened. ${s.slice(0, 120)}`, true); }
  finally { busy(null); }
}
async function choosePage(read: Read, name: string, stage: Stage): Promise<void> {
  const place = h('div', { cls: 'three' }), d = dialog('Which page?', [h('p', null, `${name} has ${read.pages} pages.`), place], true); let on = true; d.addEventListener('close', () => { on = false; });
  for (let n = 1; n <= Math.min(read.pages, 60) && on; n++) { const p = await read.page(n), b = h('button', { type: 'button', cls: 'view', onclick: () => { d.close(); void usePage(read, n, name, stage, p); } }, h('img', { src: p.image, alt: `Page ${n}`, style: 'object-fit:contain;background:#fff' }), h('span', null, `Page ${n}`)); place.append(b); }
}
async function usePage(read: Read, n: number, name: string, stage: Stage, had?: PageRead): Promise<void> {
  const p = had ?? (await read.page(n)); open = { read, page: p, n, name }; cad = null; const said = scaleOf(p.words.map((w) => w.s)), mm = said ? (said * 25.4) / 72 / p.k : 0;
  put({ name: read.pages > 1 ? `${name}, page ${n}` : name, image: p.image, w: p.w, h: p.h, x: 0, y: 0, scale: mm || 12000 / p.w, turn: 0, fade: 0.35, shown: true, set: false }, stage);
  if (said) dialog('The scale of this drawing', [h('p', null, `“1:${said}” is written on it. That is right only if the PDF still has the size it was drawn for, so check one length that you know.`), h('div', { cls: 'row' }, button('Use 1:' + said, () => { setScale(mm, stage); document.querySelector('dialog')?.close(); office.say(`Set to 1:${said}. Measure something whose length you know, to be sure.`); }, { cls: 'main' }), button(says('Set it by two clicks'), () => { document.querySelector('dialog')?.close(); askScale(stage); }))]); else askScale(stage);
}
/** 1:100, Scale 1/50. Only one scale on the sheet can be believed. */
export function scaleOf(words: string[]): number | null { const all = new Set<number>(); for (const m of words.join(' ').matchAll(/(?:^|[^\d.])1 ?[:/] ?(20|25|50|75|100|125|150|200|250|500)(?![\d.])/g)) all.add(Number(m[1])); return all.size === 1 ? [...all][0] : null; }
async function usePicture(file: File, stage: Stage): Promise<void> {
  const map = await createImageBitmap(file, { imageOrientation: 'from-image' }), k = Math.min(1, 3000 / Math.max(map.width, map.height)), c = document.createElement('canvas'); c.width = Math.round(map.width * k); c.height = Math.round(map.height * k); const g = c.getContext('2d')!; g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height); g.drawImage(map, 0, 0, c.width, c.height); map.close(); open?.read.close(); open = null; cad = null;
  put({ name: file.name, image: c.toDataURL('image/jpeg', 0.88), w: c.width, h: c.height, x: 0, y: 0, scale: 12000 / c.width, turn: 0, fade: 0.3, shown: true, set: false }, stage); askSquare(stage);
}
function useCad(text: string, name: string, stage: Stage): void {
  const d = readCad(text), all = d.lines(); if (!all.lines.length) throw new NoCad('There are no lines in this drawing.'); const raw = boxOf(all.lines.flat()), guess = d.unit ?? (Math.max(raw.w, raw.h) > 2000 ? 1 : Math.max(raw.w, raw.h) > 200 ? 25.4 : 1000);
  const go = (mm: number) => {
    const lines = all.lines.map((l) => l.map((q) => ({ x: (q.x - raw.x) * mm, y: (q.y - raw.y) * mm }))), w = raw.w * mm, hh = raw.h * mm, k = 2600 / Math.max(w, hh), c = document.createElement('canvas'), edge = 20; c.width = Math.round(w * k) + 2 * edge; c.height = Math.round(hh * k) + 2 * edge; const g = c.getContext('2d')!; g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height); g.strokeStyle = '#333'; g.lineWidth = 1.3; for (const l of lines) { g.beginPath(); l.forEach((q, i) => (i ? g.lineTo(q.x * k + edge, q.y * k + edge) : g.moveTo(q.x * k + edge, q.y * k + edge))); g.stroke(); }
    open?.read.close(); open = null; cad = { lines: lines.map((points) => ({ points, dark: 1, curve: points.length > 4 })), at: { x: 0, y: 0 } }; put({ name, image: c.toDataURL('image/png'), w: c.width, h: c.height, x: -edge / k, y: -edge / k, scale: 1 / k, turn: 0, fade: 0.35, shown: true, set: true }, stage); office.say(all.left.length ? `${name} is under the plan. Left out: ${all.left.join(', ')}.` : `${name} is under the plan, at its own scale.`);
  };
  if (d.unit) { go(d.unit); return; }
  let unit = String(guess); dialog('How large is this drawing?', [h('p', null, 'The file doesn’t say in which unit it was drawn.'), field('One unit is', pick('cad-unit', unit, [['1', 'a millimetre'], ['10', 'a centimetre'], ['1000', 'a metre'], ['25.4', 'an inch'], ['304.8', 'a foot']], (v) => { unit = v; size.textContent = says(); })), h('p', null, (() => { const s = h('b', null, ''); return s; })()), button('Put it under the plan', () => { document.querySelector('dialog')?.close(); go(Number(unit)); }, { cls: 'main' })]);
  const size = document.querySelector('dialog p b')!, says = () => `The drawing would be ${((raw.w * Number(unit)) / 1000).toFixed(1)} × ${((raw.h * Number(unit)) / 1000).toFixed(1)} m.`; size.textContent = says();
}
function put(u: Underlay, stage: Stage): void { found.now = null; stage.ghosts = []; office.change('Put a plan underneath', (p) => ({ ...p, underlay: u, ...(p.title === 'New plan' ? { title: u.name.replace(/\.[a-z]{3,4}(, page \d+)?$/i, '').slice(0, 100) || p.title } : {}) })); office.tab = 'below'; office.tell(); stage.fit(); }
export function askScale(stage: Stage): void { office.use('scale'); stage.endLine(); office.say(says('Click on both ends of something whose length you know, such as a wall with its measure.')); }
/** Changes the scale and keeps the picture’s middle where it is. */
export function setScale(mm: number, stage: Stage): void { const u = office.project.underlay; if (!u || !(mm > 0)) return; office.change('Set the scale', (p) => ({ ...p, underlay: { ...u, scale: mm, set: true } })); if (!office.plan.walls.length) stage.fit(); }

/** Where a dot of the picture below lies in the building. */
function placer(): (x: number, y: number) => Point {
  const u = office.project.underlay!, a = (u.turn * Math.PI) / 180, c = Math.cos(a), s = Math.sin(a), mx = (u.w * u.scale) / 2, my = (u.h * u.scale) / 2, place = (x: number, y: number): Point => { const p = x * u.scale - mx, q = y * u.scale - my; return { x: u.x + mx + p * c - q * s, y: u.y + my + p * s + q * c }; }; return place;
}
/** The lines of the drawing below, when it has any. */
export function linesBelow(): Line[] {
  const u = office.project.underlay, place = u ? placer() : null; if (!u || !place) return [];
  if (cad) return cad.lines.map((l) => ({ ...l, points: l.points.map((q) => ({ x: q.x + u.x + 20 * u.scale, y: q.y + u.y + 20 * u.scale })) }));
  return open && open.page.image === u.image ? open.page.strokes.map((k) => ({ points: k.points.map(([x, y]) => place(x, y)), fill: k.fill, dark: k.dark, curve: k.curve, pen: k.width })) : [];
}
/** Looks for walls, doors and windows in what lies below. */
export async function lookForWalls(): Promise<Found> {
  const u = office.project.underlay!, lines = linesBelow(), place = placer();
  let f = lines.length > 12 ? findWalls(lines) : { walls: [], openings: [] };
  if (f.walls.length < 4) {
    // No lines to read, so it is a photograph or a scan: its ink is looked at.
    const img = new Image(); img.src = u.image; await img.decode(); const r = Math.max(1, Math.min(3, 14 / u.scale)), k = Math.min(1, 1 / Math.max(1, r / 1.4)), w = Math.round(u.w * k), hh = Math.round(u.h * k), cv = document.createElement('canvas'); cv.width = w; cv.height = hh; const g = cv.getContext('2d', { willReadFrequently: true })!; g.drawImage(img, 0, 0, w, hh);
    const raw = linesOf(ink(g.getImageData(0, 0, w, hh).data, w, hh), w, hh, u.scale / k).map((l) => ({ ...l, points: l.points.map((q) => place(q.x / u.scale, q.y / u.scale)) })), seen = findWalls(raw, (2.4 * u.scale) / k); if (seen.walls.length > f.walls.length) f = seen; for (const x of f.walls) x.sure = Math.min(x.sure, 0.7);
  }
  return f;
}
/** What is darker than its surroundings is ink, so that a shadow over the photograph doesn’t count. */
export function ink(d: Uint8ClampedArray, w: number, hh: number): Uint8Array {
  const grey = new Float32Array(w * hh), sum = new Float64Array((w + 1) * (hh + 1)), out = new Uint8Array(w * hh); for (let i = 0; i < grey.length; i++) grey[i] = d[i * 4] * 0.3 + d[i * 4 + 1] * 0.59 + d[i * 4 + 2] * 0.11; for (let y = 0; y < hh; y++) { let row = 0; for (let x = 0; x < w; x++) { row += grey[y * w + x]; sum[(y + 1) * (w + 1) + x + 1] = sum[y * (w + 1) + x + 1] + row; } }
  const r = Math.max(12, Math.round(Math.max(w, hh) / 24)); for (let y = 0; y < hh; y++) for (let x = 0; x < w; x++) { const x0 = Math.max(0, x - r), x1 = Math.min(w, x + r + 1), y0 = Math.max(0, y - r), y1 = Math.min(hh, y + r + 1), mean = (sum[y1 * (w + 1) + x1] - sum[y0 * (w + 1) + x1] - sum[y1 * (w + 1) + x0] + sum[y0 * (w + 1) + x0]) / ((x1 - x0) * (y1 - y0)), v = grey[y * w + x]; if (v < mean * 0.72 && v < 170) out[y * w + x] = 1; } return out;
}
export function askSquare(stage: Stage): void { office.use('square'); stage.endLine(); office.say(says('Click on the four outer corners of the house, one after the other round it. Begin at the upper left.')); }
/** Turns a photograph that was taken at a slant into one that is straight and has its scale. The corners are places in the building, `w` and `h` the real size. */
export async function square(corners: Point[], w: number, h: number): Promise<boolean> {
  const u = office.project.underlay; if (!u) return false; const a = (-u.turn * Math.PI) / 180, c = Math.cos(a), s = Math.sin(a), mx = (u.w * u.scale) / 2, my = (u.h * u.scale) / 2, dots = corners.map((q) => { const x = q.x - u.x - mx, y = q.y - u.y - my; return { x: (x * c - y * s + mx) / u.scale, y: (x * s + y * c + my) / u.scale }; });
  // Some paper stays round the house, for its measures. The new picture is as fine as the old one.
  const edge = 0.14 * Math.max(w, h), W = w + 2 * edge, H = h + 2 * edge, k = Math.min(2800 / Math.max(W, H), (Math.hypot(dots[1].x - dots[0].x, dots[1].y - dots[0].y) / w) * 1.15), cw = Math.round(W * k), ch = Math.round(H * k), m = squaring(dots, w, h); if (!m) return false;
  const img = new Image(); img.src = u.image; await img.decode(); const from = document.createElement('canvas'); from.width = u.w; from.height = u.h; const f = from.getContext('2d', { willReadFrequently: true })!; f.drawImage(img, 0, 0, u.w, u.h); const src = f.getImageData(0, 0, from.width, from.height), to = document.createElement('canvas'); to.width = cw; to.height = ch; const g = to.getContext('2d')!, dst = g.createImageData(cw, ch), S = src.data, D = dst.data, sw = from.width, sh = from.height;
  for (let j = 0; j < ch; j++) for (let i = 0; i < cw; i++) { const x = i / k - edge, y = j / k - edge, z = m[6] * x + m[7] * y + 1, sx = (m[0] * x + m[1] * y + m[2]) / z, sy = (m[3] * x + m[4] * y + m[5]) / z, o = (j * cw + i) * 4, x0 = Math.floor(sx), y0 = Math.floor(sy); D[o + 3] = 255; if (x0 < 0 || y0 < 0 || x0 >= sw - 1 || y0 >= sh - 1) { D[o] = D[o + 1] = D[o + 2] = 255; continue; } const fx = sx - x0, fy = sy - y0, p = (y0 * sw + x0) * 4; for (let q = 0; q < 3; q++) D[o + q] = (S[p + q] * (1 - fx) + S[p + 4 + q] * fx) * (1 - fy) + (S[p + sw * 4 + q] * (1 - fx) + S[p + sw * 4 + 4 + q] * fx) * fy; }
  g.putImageData(dst, 0, 0); office.change('Straighten the picture', (p) => ({ ...p, underlay: { ...u, image: to.toDataURL('image/jpeg', 0.9), w: cw, h: ch, x: -edge, y: -edge, scale: 1 / k, turn: 0, set: true } })); return true;
}
export function showFound(stage: Stage): void { const f = found.now; stage.ghosts = f ? f.walls.map((w, i) => ({ ...w, off: found.off.has(i) })) : []; stage.draw(); }
/** What is written in a room gives it its name and its use. */
function nameRooms(plan: Plan): number {
  if (!open || open.page.image !== office.project.underlay?.image) return 0; const at = placer(), words = open.page.words.map((w) => ({ ...w, q: at(w.x, w.y) })); return named(plan, words.map((w) => ({ s: w.s, at: w.q })));
}
export function accept(stage: Stage, replace: boolean): void {
  const f = found.now; if (!f) return; const keep = f.walls.map((_, i) => i).filter((i) => !found.off.has(i)), number = new Map(keep.map((i, k) => [i, k])), some: Found = { walls: keep.map((i) => f.walls[i]), openings: f.openings.filter((o) => number.has(o.wall)).map((o) => ({ ...o, wall: number.get(o.wall)! })) };
  const plan = takeOver(replace ? null : office.plan, some, office.project.unit), names = nameRooms(plan); found.now = null; found.off.clear(); stage.ghosts = []; office.edit('Take over the walls', () => plan); stage.fit(); office.say(`${some.walls.length} walls, ${some.openings.length} doors and windows and ${plan.rooms.length} rooms are on the plan. ${names ? `${names} of the rooms have the names that are written on the drawing. ` : ''}Look them over against the drawing below${names < plan.rooms.length ? ', and give the other rooms their names' : ''}.`, false, true);
}
export { note, bytesOf };
