import { drawing } from '../engine/draw.ts';
import { doorRows, dxf, quantityBook } from '../engine/files.ts';
import { glb, scene } from '../engine/model.ts';
import { isPoint } from '../engine/catalogue.ts';
import { choice, page } from '../engine/paper.ts';
import { type Painted, writePDF } from '../engine/pdf.ts';
import { type Named, type Project, saveProject } from '../engine/project.ts';
import { svg } from '../engine/svg.ts';
import { says } from './device.ts';
import { office } from './state.ts';
import { FONT } from './stage.ts';

/* Everything that leaves the program as a file. In the apps for Mac and Windows the files go through a small bridge, everywhere else through the browser. */
interface Bridge { postMessage(m: unknown): void }
interface Around { webkit?: { messageHandlers?: { storey?: Bridge } }; storeyApp?: Bridge; storeyAndroid?: { post(m: string): void } }
/** The app around the page, on a computer, a tablet or a phone. In a browser there is none. */
export const app = (): Bridge | null => { const g = globalThis as Around, droid = g.storeyAndroid; return g.webkit?.messageHandlers?.storey ?? g.storeyApp ?? (droid ? { postMessage: (m) => droid.post(JSON.stringify(m)) } : null); };
export const clean = (s: string): string => s.replace(/[\\/:*?"<>|\u0000-\u001f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 80) || 'Plan';
/** `more` is for projects: which one it is, so that the app can write it into the same file again, and whether to ask for a new place. */
export function give(name: string, data: string | Uint8Array, type: string, more: { project?: number; anew?: boolean } = {}): void {
  const m = app(); if (m) { const b = typeof data === 'string' ? new TextEncoder().encode(data) : data; let s = ''; for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000)); m.postMessage({ do: 'save', name, data: btoa(s), ...more }); return; }
  const a = document.createElement('a'), url = URL.createObjectURL(new Blob([data as BlobPart], { type })); a.href = url; a.download = name; document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(url), 20000); office.say(`${name} is saved.`);
}
export const title = () => clean(office.project.title === 'New plan' ? office.project.sheet.project || 'New plan' : office.project.title), day = () => new Date().toLocaleDateString('sv');
interface Handle { name: string; createWritable(): Promise<{ write(d: string): Promise<void>; close(): Promise<void> }> }
type Picker = (o: object) => Promise<Handle>;
/** The file that this project was last written to. Where the browser allows it, saving again writes into the same file and asks nothing. */
let into: { file: Handle; project: number } | null = null;
let sent: { no: number; project: Project } | null = null;
/** The app says that a project lies in its file now. What was changed while it asked for a place isn't in there. */
export function wasSaved(no: number): void { if (sent?.no === no && office.opened === no) { office.filed = sent.project; office.tell(); } sent = null; }
export function saveFile(anew = false): void {
  const text = saveProject(office.project), name = `${title()}.storey`, ask = (globalThis as unknown as { showSaveFilePicker?: Picker }).showSaveFilePicker, mine = office.opened, plain = () => { give(name, text, 'application/json'); office.saved(); };
  if (app()) { sent = { no: mine, project: office.project }; give(name, text, 'application/json', { project: mine, anew }); return; }
  if (!ask) { plain(); return; }
  void (async () => { try { const file = into?.project === mine && !anew ? into.file : await ask({ suggestedName: name, types: [{ description: 'Storey project', accept: { 'application/json': ['.storey'] } }] }), w = await file.createWritable(); await w.write(text); await w.close(); into = { file, project: mine }; office.saved(); office.say(`${file.name} is saved.`); } catch (e) { if ((e as Error).name !== 'AbortError') plain(); } })();
}

/** Letters that the PDF doesn’t have in itself come in as a picture. */
export function paint(s: string, size: number, bold: boolean, color: string): Painted | null {
  const k = 24, c = document.createElement('canvas'), g = c.getContext('2d')!, font = `${bold ? 700 : 400} ${size * k}px ${FONT}, "Noto Sans Devanagari", "Kohinoor Devanagari", "Nirmala UI", sans-serif`; g.font = font; const m = g.measureText(s), up = Math.ceil(size * k * 1.15), down = Math.ceil(size * k * 0.45); c.width = Math.max(1, Math.ceil(m.width) + 4); c.height = up + down; g.font = font; g.fillStyle = color; g.textBaseline = 'alphabetic'; g.fillText(s, 2, up);
  const d = g.getImageData(0, 0, c.width, c.height).data, rgb = new Uint8Array(c.width * c.height * 3), alpha = new Uint8Array(c.width * c.height), col = [1, 3, 5].map((i) => parseInt(color.slice(i, i + 2), 16)); for (let i = 0; i < alpha.length; i++) { rgb.set(col, i * 3); alpha[i] = d[i * 4 + 3]; } return { w: c.width, h: c.height, rgb, alpha, mm: [c.width / k, c.height / k], base: down / k };
}
export const sheetPDF = (project: Project, plans: string[] = [project.now]): Uint8Array => writePDF(plans.flatMap((id, i) => { const p = { ...project, now: id, sheet: plans.length > 1 && i ? { ...project.sheet, number: after(project.sheet.number, i) } : project.sheet }; return [page(p), ...(p.sheet.points && p.plans.find((n) => n.id === id)?.plan.items.some(isPoint) ? [page(p, 'points')] : [])]; }), { title: `${project.sheet.project || project.title}, ${project.sheet.number}`, by: project.sheet.by }, paint);
/** A-01, A-02, A-03. */
const after = (n: string, i: number): string => n.replace(/(\d+)(?!.*\d)/, (d) => String(Number(d) + i).padStart(d.length, '0')) || String(i + 1);

export async function picturePNG(markup: string, wide = 3200): Promise<Uint8Array> {
  const box = /viewBox="([-\d. ]+)"/.exec(markup)![1].split(' ').map(Number), img = new Image(), w = wide, h = Math.round((wide * box[3]) / box[2]); img.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(markup.replace('<svg ', `<svg width="${w}" height="${h}" `))}`; await img.decode();
  const c = document.createElement('canvas'); c.width = w; c.height = h; const g = c.getContext('2d')!; g.fillStyle = '#fff'; g.fillRect(0, 0, w, h); g.drawImage(img, 0, 0, w, h); return bytesOf(c.toDataURL('image/png'));
}
export const bytesOf = (url: string): Uint8Array => Uint8Array.from(atob(url.slice(url.indexOf(',') + 1)), (c) => c.charCodeAt(0));
export const planSVG = (n: Named = office.named): string => svg(n.plan, { unit: office.project.unit, names: true, sizes: true, furniture: true, measures: true, own: office.project.pieces, lines: n.lines, points: office.look.points });
/** Puts rows on the clipboard, also where the browser only allows the old way. */
async function copyText(t: string): Promise<boolean> { try { await navigator.clipboard.writeText(t); return true; } catch { const a = document.createElement('textarea'); a.value = t; a.style.cssText = 'position:fixed;opacity:0'; document.body.append(a); a.select(); let ok = false; try { ok = document.execCommand('copy'); } catch { /* not allowed either */ } a.remove(); return ok; } }
export const out = {
  doors: async () => { const t = doorRows(office.project, office.plan); if (!t) { office.say('There are no doors on this plan yet.'); return; } office.say(await copyText(t) ? `${t.split('\n').length - 1} sizes of door are copied. Paste them into a spreadsheet, or into an estimate that takes a schedule.` : says('This browser doesn’t let anything be copied. Take the quantities for Excel instead.')); },
  pdf: (all = false) => give(`${title()}, ${clean(office.project.sheet.number)}${office.project.sheet.revision && office.project.sheet.revision !== '0' ? ` rev ${clean(office.project.sheet.revision)}` : ''}.pdf`, sheetPDF(office.project, all ? office.project.plans.filter((n) => n.plan.walls.length).map((n) => n.id) : [office.project.now]), 'application/pdf'),
  choice: (ids: string[], said: Parameters<typeof choice>[2]) => { const c = choice(office.project, ids, said); if (c.problem) { office.say(c.problem, true); return; } give(`${title()}, options.pdf`, writePDF([c], { title: `${title()}, options`, by: office.project.sheet.by }, paint), 'application/pdf'); },
  excel: () => give(`${title()}, quantities ${day()}.xlsx`, quantityBook(office.project, office.plan), 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
  cad: () => give(`${title()}, ${clean(office.named.name)}.dxf`, dxf(office.project, office.plan), 'application/dxf'),
  svg: () => give(`${title()}, ${clean(office.named.name)}.svg`, planSVG(), 'image/svg+xml'),
  png: async () => give(`${title()}, ${clean(office.named.name)}.png`, await picturePNG(planSVG()), 'image/png'),
  model: () => give(`${title()}, ${clean(office.named.name)}.glb`, glb(scene(office.plan, office.project.pieces, office.project.sheet.height, office.project.sheet.height)), 'model/gltf-binary'),
};

/** One file that a client opens in any browser: it shows these plans and turns the model round, and has nothing in it that changes them. */
export function clientFile(plans: string[], words: string): string {
  const p = office.project, part = (id: string) => document.getElementById(id)?.textContent ?? '', only = p.plans.filter((n) => plans.includes(n.id)).map(({ pins: _, ...n }) => ({ ...n, brief: '', plan: { ...n.plan, rooms: n.plan.rooms.map(({ note: _1, ...r }) => r) } }));
  const data = JSON.stringify({ sealed: true, words, project: { ...p, plans: only, now: only.some((n) => n.id === p.now) ? p.now : only[0]?.id, underlay: null, brief: '', sheet: { ...p.sheet, note: '' }, saved: new Date().toISOString() } }).replace(/</g, '\\u003c');
  const csp = document.querySelector('meta[http-equiv]')?.getAttribute('content') ?? '', esc = (s: string) => s.replace(/[&<>"]/g, (c) => `&#${c.charCodeAt(0)};`);
  return `<!doctype html>\n<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover"><meta http-equiv="Content-Security-Policy" content="${esc(csp)}"><title>${esc(p.title)}</title><style id="look">${part('look')}</style></head><body><div id="app"></div><script type="application/json" id="project">${data}</${'script'}><script id="program">${part('program')}</${'script'}></body></html>`;
}
export { drawing };
