import { PIECES } from './catalogue.ts';
import { type Mark, drawing } from './draw.ts';
import { points } from './electric.ts';
import { type Plan, envelope } from './plan.ts';
import type { Project } from './project.ts';
import { type Quantities, quantities } from './quantities.ts';
import { lengthText } from './units.ts';

/* Files for other programs: a workbook for Excel, and a drawing for CAD. */
const enc = new TextEncoder();
const TABLE = Array.from({ length: 256 }, (_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
const crc = (b: Uint8Array): number => { let c = 0xffffffff; for (const x of b) c = TABLE[(c ^ x) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
/** A zip without compression, which every program reads. */
export function zip(files: [name: string, text: string][]): Uint8Array {
  const parts: Uint8Array[] = [], list: Uint8Array[] = []; let at = 0; const le = (n: number, k: number) => Array.from({ length: k }, (_, i) => (n >>> (8 * i)) & 255);
  for (const [name, text] of files) { const body = enc.encode(text), nm = enc.encode(name), sum = crc(body), head = [...le(20, 2), ...le(0x0800, 2), ...le(0, 2), ...le(0, 2), ...le(0x5a21, 2), ...le(sum, 4), ...le(body.length, 4), ...le(body.length, 4), ...le(nm.length, 2), ...le(0, 2)]; parts.push(new Uint8Array([0x50, 0x4b, 3, 4, ...head]), nm, body); list.push(new Uint8Array([0x50, 0x4b, 1, 2, ...le(20, 2), ...head, ...le(0, 2), ...le(0, 2), ...le(0, 2), ...le(0, 4), ...le(at, 4)]), nm); at += 30 + nm.length + body.length; }
  const size = list.reduce((t, b) => t + b.length, 0), end = new Uint8Array([0x50, 0x4b, 5, 6, 0, 0, 0, 0, ...le(files.length, 2), ...le(files.length, 2), ...le(size, 4), ...le(at, 4), 0, 0]), all = new Uint8Array(at + size + end.length); let o = 0; for (const b of [...parts, ...list, end]) { all.set(b, o); o += b.length; } return all;
}
export type Cell = string | number | { v: string | number; bold?: boolean };
export function workbook(sheets: { name: string; widths: number[]; rows: Cell[][] }[]): Uint8Array {
  const esc = (s: string) => s.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;'), col = (n: number): string => (n < 26 ? String.fromCharCode(65 + n) : col(Math.floor(n / 26) - 1) + String.fromCharCode(65 + (n % 26)));
  const one = (c: Cell, x: number, y: number): string => { const o = typeof c === 'object' ? c : { v: c }, r = `${col(x)}${y + 1}`; if (o.v === '') return ''; return typeof o.v === 'number' ? `<c r="${r}" s="${o.bold ? 3 : 2}"><v>${Math.round(o.v * 1000) / 1000}</v></c>` : `<c r="${r}" s="${o.bold ? 1 : 0}" t="inlineStr"><is><t xml:space="preserve">${esc(o.v)}</t></is></c>`; };
  const X = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n', M = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main', R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  return zip([
    ['[Content_Types].xml', `${X}<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>${sheets.map((_, i) => `<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`).join('')}</Types>`],
    ['_rels/.rels', `${X}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="${R}/officeDocument" Target="xl/workbook.xml"/></Relationships>`],
    ['xl/workbook.xml', `${X}<workbook xmlns="${M}" xmlns:r="${R}"><sheets>${sheets.map((s, i) => `<sheet name="${esc(s.name.slice(0, 31))}" sheetId="${i + 1}" r:id="rId${i + 1}"/>`).join('')}</sheets></workbook>`],
    ['xl/_rels/workbook.xml.rels', `${X}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${sheets.map((_, i) => `<Relationship Id="rId${i + 1}" Type="${R}/worksheet" Target="worksheets/sheet${i + 1}.xml"/>`).join('')}<Relationship Id="rId${sheets.length + 1}" Type="${R}/styles" Target="styles.xml"/></Relationships>`],
    ['xl/styles.xml', `${X}<styleSheet xmlns="${M}"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="4"><xf fontId="0" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf><xf fontId="1" applyFont="1" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf><xf numFmtId="4" fontId="0" applyNumberFormat="1"/><xf numFmtId="4" fontId="1" applyNumberFormat="1" applyFont="1"/></cellXfs></styleSheet>`],
    ...sheets.map((s, i): [string, string] => [`xl/worksheets/sheet${i + 1}.xml`, `${X}<worksheet xmlns="${M}"><sheetViews><sheetView workbookViewId="0"${i === 0 ? ' tabSelected="1"' : ''}><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>${s.widths.map((w, k) => `<col min="${k + 1}" max="${k + 1}" width="${w}" customWidth="1"/>`).join('')}</cols><sheetData>${s.rows.map((r, y) => `<row r="${y + 1}">${r.map((c, x) => one(c, x, y)).join('')}</row>`).join('')}</sheetData></worksheet>`]),
  ]);
}
/** The quantities of a plan as a workbook, in metres and in feet beside each other. */
export function quantityBook(p: Project, plan: Plan): Uint8Array {
  const q: Quantities = quantities(plan, p.sheet.height, p.pieces), F = 10.7639104, L = 3.28084, b = (v: string | number): Cell => ({ v, bold: true }), h = `${(p.sheet.height / 1000).toFixed(2)} m`, wired = [...new Set(q.points.flatMap((o) => Object.keys(o.where)))];
  return workbook([
    { name: 'Rooms', widths: [24, 12, 12, 13, 13, 13, 13, 13, 9, 9], rows: [['Room', 'Floor, m²', 'Floor, sq ft', 'Skirting, m', 'Skirting, ft', 'Walls, m²', 'Walls, sq ft', 'Openings, m²', 'Doors', 'Windows'].map(b), ...q.rooms.map((r): Cell[] => [r.name, r.floor, r.floor * F, r.skirting, r.skirting * L, r.walls, r.walls * F, r.openings, r.doors, r.windows]), [b('All rooms'), b(q.whole.floor), b(q.whole.floor * F), b(q.whole.skirting), b(q.whole.skirting * L), b(q.whole.walls), b(q.whole.walls * F), '', '', '']] },
    { name: 'Doors and windows', widths: [8, 24, 12, 12, 22, 12, 9, 60], rows: [['Mark', 'What', 'Width, mm', 'Height, mm', 'In feet', 'Sill, mm', 'Nos', 'Where'].map(b), ...q.openings.map((o): Cell[] => [o.mark, o.kind, Math.round(o.w), Math.round(o.h), `${lengthText(o.w, 'ft')} × ${lengthText(o.h, 'ft')}`, Math.round(o.sill), o.count, tally(o.where)])] },
    { name: 'Furniture', widths: [28, 12, 12, 9, 60], rows: [['Piece', 'Width, mm', 'Depth, mm', 'Nos', 'Where'].map(b), ...q.pieces.map((o): Cell[] => [o.name, Math.round(o.w), Math.round(o.h), o.count, tally(o.where)])] },
    ...(q.points.length ? [{ name: 'Electrical points', widths: [28, 16, 9, ...q.rooms.map(() => 13)], rows: [['Point', 'Usual height, mm', 'Nos', ...wired].map(b), ...q.points.map((o): Cell[] => [o.name, PIECES[o.key].point!.up ?? 'ceiling', o.count, ...wired.map((r) => o.where[r] ?? '')]), [b('All points'), '', b(q.points.reduce((t, o) => t + o.count, 0)), ...wired.map((r) => b(q.points.reduce((t, o) => t + (o.where[r] ?? 0), 0)))]] }] : []),
    { name: 'How it was measured', widths: [110], rows: [[b('How it was measured')], [`Project: ${p.title}. Plan: ${(p.plans.find((n) => n.id === p.now) ?? p.plans[0]).name}.`], ['Floors are measured between the faces of the walls as they are drawn, without the floor of doorways.'], [`Walls are the way round the room times the height, less doors, windows and openings. The height is ${h}${p.sheet.known ? '' : ', which is assumed, because nobody has typed it yet'}.`], ['Skirting is the way round the room less everything that reaches down to the floor.'], [`The floor with all its walls is ${q.whole.built.toFixed(1)} m² (${Math.round(q.whole.built * F)} sq ft).`], ['Nothing is added for waste, and there are no prices. Measure on site before anything is ordered.']] },
  ]);
}
const tally = (all: string[]): string => [...new Map(all.map((x) => [x, all.filter((y) => y === x).length]))].map(([x, n]) => (n > 1 ? `${x} (${n})` : x)).join(', ');

/** The doors as rows for a spreadsheet or for the estimate of whoever makes them: one row for each size, with headings. The size is that of the opening in the wall. */
export function doorRows(p: Project, plan: Plan): string {
  const rows = quantities(plan, p.sheet.height, p.pieces).openings.filter((o) => o.mark.startsWith('D')).map((o) => [o.mark, tally(o.where), String(o.count), lengthText(o.w, p.unit), lengthText(o.h, p.unit), o.kind === 'Door' ? '' : o.kind]); if (!rows.length) return '';
  return [['Reference', 'Room', 'Number', 'Frame width', 'Frame height', 'Note'], ...rows].map((r) => r.map((c) => c.replace(/[\t\r\n]/g, ' ')).join('\t')).join('\n');
}

/** A drawing in the oldest form that every CAD program reads, in millimetres, with a layer for each kind of thing. */
export function dxf(p: Project, plan: Plan): string {
  const e = envelope(plan), out: string[] = ['0', 'SECTION', '2', 'HEADER', '9', '$ACADVER', '1', 'AC1009', '9', '$INSUNITS', '70', '4', '9', '$EXTMIN', '10', String(Math.round(e.x)), '20', String(Math.round(-e.y - e.h)), '9', '$EXTMAX', '10', String(Math.round(e.x + e.w)), '20', String(Math.round(-e.y)), '0', 'ENDSEC'], LAYERS: [string, number][] = [['WALLS', 7], ['OPENINGS', 3], ['GLASS', 4], ['FURNITURE', 8], ['TEXT', 2], ['COLUMNS', 1], ['ELECTRICAL', 6]];
  out.push('0', 'SECTION', '2', 'TABLES', '0', 'TABLE', '2', 'LAYER', '70', String(LAYERS.length)); for (const [name, c] of LAYERS) out.push('0', 'LAYER', '2', name, '70', '0', '62', String(c), '6', 'CONTINUOUS'); out.push('0', 'ENDTAB', '0', 'ENDSEC', '0', 'SECTION', '2', 'ENTITIES');
  const f = (x: number) => (Math.round(x * 100) / 100).toString(), ascii = (s: string) => s.replace(/½/g, '1/2').replace(/¼/g, '1/4').replace(/¾/g, '3/4').replace(/×/g, 'x').replace(/²/g, '2').replace(/[^\x20-\x7e]/g, (c) => `\\U+${c.charCodeAt(0).toString(16).toUpperCase().padStart(4, '0')}`);
  const layer = (m: Mark): string => { const a = m.as.split(' ')[0]; return a === 'wall' || a === 'rail' ? 'WALLS' : a === 'piece' ? 'FURNITURE' : a === 'glass' || a === 'frame' ? 'GLASS' : a === 'duct' ? 'COLUMNS' : a === 'point' || a === 'wire' ? 'ELECTRICAL' : 'OPENINGS'; };
  for (const m of [...drawing(plan, { unit: p.unit, names: true, areas: true, sizes: false, furniture: true, floors: false, own: p.pieces, points: true }), ...points(plan)]) {
    if (m.t === 'text') { out.push('0', 'TEXT', '8', m.as === 'point' ? 'ELECTRICAL' : 'TEXT', '10', f(m.at.x), '20', f(-m.at.y - m.size * 0.35), '40', f(m.size), '1', ascii(m.s), '72', '1', '11', f(m.at.x), '21', f(-m.at.y - m.size * 0.35)); continue; }
    if (m.as === 'hole') continue;
    out.push('0', 'POLYLINE', '8', layer(m), '66', '1', '70', m.t === 'fill' ? '1' : '0'); for (const q of m.t === 'fill' && m.points.length > 1 && m.points[0].x === m.points.at(-1)!.x && m.points[0].y === m.points.at(-1)!.y ? m.points.slice(0, -1) : m.points) out.push('0', 'VERTEX', '8', layer(m), '10', f(q.x), '20', f(-q.y)); out.push('0', 'SEQEND');
  }
  out.push('0', 'ENDSEC', '0', 'EOF'); return `${out.join('\r\n')}\r\n`;
}
