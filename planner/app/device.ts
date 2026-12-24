import { type Project, openProject, saveProject } from '../engine/project.ts';
import { app, planSVG, title } from './share.ts';
import { office } from './state.ts';
import { button, dialog, h, icon, small } from './ui.ts';

/*
 * On a tablet or a phone the projects lie on the device itself. Every change is saved there without anybody asking for it, and nothing needs a network.
 * The app around the page only keeps files; which project is which is decided here. Its answers come back through `storey.device`.
 */
interface Entry { name: string; at: number; size: number }
/** What the device is called: iPad, iPhone, tablet or phone. Empty on a computer and in a browser. */
export const device = (): string => (globalThis as { storeyDevice?: string }).storeyDevice ?? '';
/** Whoever works with a finger has no mouse and mostly no keyboard, and is told so in the right words. */
export const fingers = (): boolean => !!device() || matchMedia('(pointer:coarse)').matches;
const place = (s: string): string => !device() ? s : s.replace('This computer or browser', 'This device').replace('This browser', 'This device').replace('this computer', `this ${device()}`);
export const says = (s0: string): string => { const s = place(s0); return !fingers() ? s : s.replace(/ Hold Shift to put in several\.| Shift puts in several\.| Escape puts it back\./g, '').replace(' Type a length and press Enter. Escape ends it.', ' Slide before you let go, and it sits exactly.').replace('Shift and drag to move it. The wheel comes closer.', 'Two fingers move it and come closer.').replace(' The wheel walks.', ' Two fingers walk.').replace(/\bClick\b/g, 'Tap').replace(/\bclick(s?)\b/g, 'tap$1'); };
interface Hooks { openText(name: string, text: string): Promise<number>; fresh(): void; fit(): void; go(tab: 'sheet' | 'show'): void }
let hooks: Hooks | null = null;
const send = (m: object) => app()?.postMessage(m), shut = () => document.querySelector('dialog')?.close(), short = (n: string) => n.replace(/\.storey$/i, '');
const get = (k: string) => { try { return localStorage.getItem(k); } catch { return null; } }, set = (k: string, v: string | null) => { try { if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch { /* without a place to keep it, the library still has every project */ } };

/** The file of each project that was open since the start, by its number. */
const names = new Map<number, string>();
let ready = false, put: Project | null = null, busy = 0, timer: ReturnType<typeof setTimeout> | undefined, size = 0, wanted = false, gone = '';
const worth = (p: Project) => !!p.underlay || !!p.brief.trim() || p.plans.some((n) => n.plan.walls.length > 0 || n.plan.items.length > 0 || (n.pins?.length ?? 0) > 0);
const due = () => !!device() && ready && !office.sealed && office.project !== put && (worth(office.project) || names.has(office.opened));

/** After every change. A project with a large picture under it is written a little less often. */
export function changed(): void { if (!due()) return; clearTimeout(timer); timer = setTimeout(flush, 900 + size / 2000); }
/** Now, because the app goes into the background or another project takes the place of this one. */
export function flush(): void {
  clearTimeout(timer); if (!due()) return;
  if (busy && Date.now() - busy < 8000) return; // wasPut looks again
  const no = office.opened, text = saveProject(office.project); size = text.length; put = office.project; busy = Date.now();
  send({ do: 'put', no, at: names.get(no) ?? '', name: `${title()}.storey`, text });
}
function wasPut(no: number, name: string, why = ''): void {
  busy = 0; if (why) { put = null; office.say(why, true); return; }
  names.set(no, name); if (no !== office.opened) { changed(); return; }
  set('storey-at', name); if (office.project === put) { office.filed = put; void draw(name); } office.tell(); changed();
}
/** A small picture of the plan for the shelf. */
async function draw(name: string): Promise<void> {
  if (!office.plan.walls.length) { set(`storey-look:${name}`, null); return; }
  try { const s = planSVG(), box = /viewBox="([-\d. ]+)"/.exec(s)![1].split(' ').map(Number), img = new Image(), k = Math.min(264 / box[2], 176 / box[3]), w = Math.round(box[2] * k), t = Math.round(box[3] * k); img.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(s.replace('<svg ', `<svg width="${w}" height="${t}" `))}`; await img.decode();
    const c = document.createElement('canvas'); c.width = 264; c.height = 176; const g = c.getContext('2d')!; g.fillStyle = '#fff'; g.fillRect(0, 0, 264, 176); g.drawImage(img, (264 - w) / 2, (176 - t) / 2, w, t); set(`storey-look:${name}`, c.toDataURL('image/jpeg', 0.75)); } catch { /* an empty plan has no picture */ }
}

export function begin(h1: Hooks): void {
  hooks = h1; if (!device()) return; document.documentElement.classList.add('device'); addEventListener('focusout', () => setTimeout(() => { if (!/^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement?.tagName ?? '')) scrollTo(0, 0); }, 80)); const at = get('storey-at');
  if (!at) { ready = true; changed(); return; }
  names.set(1, at); send({ do: 'take', name: at, start: true }); setTimeout(() => { if (!ready) { ready = true; changed(); } }, 5000);
}
/** What was open last time is there at once out of the page's own memory. The file is the truth, and it also holds pictures that are too large for that memory. */
function took(name: string, text: string | null, start: boolean): void {
  if (!start) { if (text === null) { office.say(`${short(name)} can’t be read.`, true); return; } void hooks?.openText(name, text).then((no) => { if (!no) return; names.set(no, name); set('storey-at', name); put = office.project; }); return; }
  if (!ready && office.opened === 1) {
    if (text === null) { names.delete(1); set('storey-at', null); }
    else try { const f = openProject(text).project, l = office.project, newer = Date.parse(l.saved) > Date.parse(f.saved) && worth(l); office.project = newer ? { ...l, underlay: l.underlay ?? f.underlay } : f; if (!newer) { put = f; office.filed = f; } hooks?.fit(); } catch { names.delete(1); }
  }
  ready = true; office.tell(); changed();
}

export function shelf(): void { wanted = true; flush(); send({ do: 'list' }); }
const when = (t: number) => { const d = new Date(t), clock = new Intl.DateTimeFormat('en-IN', { timeStyle: 'short' }).format(d), day = new Date(); return d.toDateString() === day.toDateString() ? `Today, ${clock}` : `${new Intl.DateTimeFormat('en-IN', { dateStyle: 'medium' }).format(d)}, ${clock}`; };
function list(all: Entry[]): void {
  if (!wanted) return; wanted = false; shut(); const now = names.get(office.opened);
  const drop = (n: string) => { gone = n; wanted = true; if (n === now) { names.delete(office.opened); put = office.project; set('storey-at', null); hooks?.fresh(); } send({ do: 'drop', name: n }); };
  const book = (e: Entry) => { const look = get(`storey-look:${e.name}`); return h('div', { cls: `book ${e.name === now ? 'on' : ''}` }, h('button', { type: 'button', cls: 'take', 'aria-label': `Open ${short(e.name)}`, onclick: () => { shut(); if (e.name === now) return; flush(); send({ do: 'take', name: e.name }); } }, look ? h('img', { src: look, alt: '' }) : h('span', { cls: 'blank' }, icon('edit', 30)), h('b', null, short(e.name)), h('span', { cls: 'small' }, e.name === now ? 'Open now' : when(e.at))), h('div', { cls: 'row' }, small('share', `Share ${short(e.name)}`, () => { if (e.name === now) flush(); send({ do: 'pass', name: e.name }); }), small('bin', `Delete ${short(e.name)}`, () => drop(e.name)))); };
  const files = device().startsWith('i') ? ` In the Files app they are under On My ${device()}, Storey.` : '', back = gone; gone = '';
  dialog('Your projects', [h('div', { cls: 'row wrap' }, button('New project', () => { shut(); flush(); hooks?.fresh(); }, { cls: 'main', icon: 'new' }), button(device().startsWith('i') ? 'Open from Files' : 'Open a file', () => { shut(); send({ do: 'open' }); }, { icon: 'open' })), back ? h('div', { cls: 'row lost' }, h('span', { cls: 'grow' }, `${short(back)} is deleted.`), button('Bring it back', () => { wanted = true; send({ do: 'back', name: back }); }, { icon: 'undo' })) : null, all.length ? h('div', { cls: 'shelf' }, ...[...all].sort((a, b) => b.at - a.at).map(book)) : h('p', null, 'Nothing is here yet. A project lands here by itself as soon as there is something in it.'), h('p', { cls: 'small' }, `They lie on this ${device()} and nowhere else.${files} Share one to pass it on or to keep a copy somewhere else.`)], true);
}
/** What can leave the device, in the words of the person who sends it. */
export function shareIt(): void {
  flush(); const at = names.get(office.opened), to = (f: () => void) => () => { shut(); f(); };
  dialog('Share', [h('div', { cls: 'ways' }, button('The drawing sheet, as a PDF', to(() => hooks?.go('sheet')), { icon: 'sheet' }), button('For the client: one file to look at', to(() => hooks?.go('show')), { icon: 'cube' }), button('The project, to go on with it in Storey', to(() => { if (at) send({ do: 'pass', name: at }); }), { icon: 'share', off: !at })), h('p', { cls: 'small' }, 'Nothing leaves the device before you have chosen where it goes.')]);
}
/** What the page looks like, for the line with the time above it. */
export const look = (): void => { if (device()) send({ do: 'look', dark: document.documentElement.dataset.theme === 'dark' }); };
export const answers = { wasPut, took, list, flush };
