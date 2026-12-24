import { type Piece } from '../engine/catalogue.ts';
import { type Issue, checks } from '../engine/checks.ts';
import { Cannot, type Done } from '../engine/edit.ts';
import { type Plan, type Space, spaces } from '../engine/plan.ts';
import { type Named, type Project, NotAPlan, newProject, openProject, saveProject } from '../engine/project.ts';

/*
 * What is open, what is chosen, and what was before. Every change goes through `change`, so that each of them can be undone, is saved on this computer by
 * itself, and says what was lost by it.
 */
export type Kind = 'room' | 'wall' | 'opening' | 'item' | 'column' | 'corner' | 'line';
export interface Chosen { kind: Kind; id: string }
export type Tool = 'select' | 'pan' | 'wall' | 'line' | 'door' | 'double' | 'slide' | 'window' | 'gap' | 'measure' | 'scale' | 'square' | 'column' | 'duct' | 'place' | 'note';
export type Tab = 'brief' | 'below' | 'room' | 'furniture' | 'checks' | 'sheet' | 'show';

export interface Look { names: boolean; sizes: boolean; measures: boolean; furniture: boolean; points: boolean; colours: boolean; grid: boolean }
interface Step { project: Project; words: string; /** The number of the project that this step came from, when it was another one. */ no?: number }

type Listener = () => void;
class Office {
  project: Project = newProject();
  chosen: Chosen[] = [];
  tool: Tool = 'select';
  /** The piece of furniture that the next click puts down. */
  placing: string | null = null;
  tab: Tab = 'brief';
  look: Look = { names: true, sizes: true, measures: true, furniture: true, points: true, colours: true, grid: true };
  /** The panel of pieces shows furniture, or the electrical points. */
  electric = false;
  deep = false;
  past: Step[] = [];
  next: Step[] = [];
  /** What the next picture of the plan is to show beside it. */
  compare: string | null = null;
  message: { words: string; bad: boolean; at: number; undo?: boolean } | null = null;
  kept: 'yes' | 'no' | 'full' = 'yes';
  /** A file that only shows and can’t be changed. */
  sealed = false;
  /** What was last written to a file, to say whether something is only in this browser. */
  filed: Project | null = null; since = 0;
  private listeners = new Set<Listener>();
  private timer: ReturnType<typeof setTimeout> | undefined;
  private cache: { plan: Plan; spaces: Space[] } | null = null;
  private looked: { plan: Plan; unit: string; issues: Issue[] } | null = null;

  on(f: Listener): void { this.listeners.add(f); }
  tell(): void { for (const f of this.listeners) f(); }

  get named(): Named { return this.project.plans.find((p) => p.id === this.project.now) ?? this.project.plans[0]; }
  get plan(): Plan { return this.named.plan; }
  get own(): Piece[] { return this.project.pieces; }
  get spaces(): Space[] { if (this.cache?.plan !== this.plan) this.cache = { plan: this.plan, spaces: spaces(this.plan) }; return this.cache.spaces; }
  get issues(): Issue[] { if (this.looked?.plan !== this.plan || this.looked.unit !== this.project.unit) this.looked = { plan: this.plan, unit: this.project.unit, issues: checks(this.plan, this.project.unit) }; return this.looked.issues; }
  get one(): Chosen | null { return this.chosen.length === 1 ? this.chosen[0] : null; }

  /** Puts another project in the place of this one, as one step that can be taken back. */
  change(words: string, how: (p: Project) => Project, quiet = false): void {
    if (this.sealed) return;
    const before = this.project, after = how(before);
    if (after === before) return;
    this.past.push({ project: before, words });
    if (this.past.length > 200) this.past.shift();
    this.next = [];
    this.project = after;
    this.prune();
    if (!quiet) this.message = null;
    this.keep();
    this.tell();
  }
  /** A change to the plan that is open. What it couldn’t do is said, and the plan stays as it is. */
  edit(words: string, how: (p: Plan) => Done | Plan): boolean {
    try {
      const done = how(this.plan), x = 'notes' in done ? done : { plan: done, notes: [] as string[] };
      if (x.plan !== this.plan) this.change(words, (p) => ({ ...p, plans: p.plans.map((n) => (n.id === p.now ? { ...n, plan: x.plan, fresh: undefined } : n)) }), true);
      if (x.notes.length) this.say(x.notes.join(' '), false, true); else this.message = null;
      this.tell();
      return true;
    } catch (e) { if (!(e instanceof Cannot)) throw e; this.say(e.message, true); return false; }
  }
  /** While something is dragged, the plan changes without a step. The step is written when it is put down. */
  show(plan: Plan): void { this.project = { ...this.project, plans: this.project.plans.map((n) => (n.id === this.project.now ? { ...n, plan } : n)) }; this.tell(); }
  /** Writes one step for everything since `before`. */
  settle(words: string, before: Project): void { if (before === this.project) return; this.project = { ...this.project, plans: this.project.plans.map((n) => (n.id === this.project.now && n.fresh ? { ...n, fresh: undefined } : n)) }; this.past.push({ project: before, words }); this.next = []; this.prune(); this.keep(); this.tell(); }

  undo(): void { const s = this.past.pop(); if (!s) return; this.next.push({ project: this.project, words: s.words, no: s.no && this.opened }); this.project = s.project; if (s.no) this.opened = s.no; this.prune(); this.message = null; this.keep(); this.tell(); }
  redo(): void { const s = this.next.pop(); if (!s) return; this.past.push({ project: this.project, words: s.words, no: s.no && this.opened }); this.project = s.project; if (s.no) this.opened = s.no; this.prune(); this.message = null; this.keep(); this.tell(); }

  saved(): void { this.filed = this.project; this.tell(); }
  say(words: string, bad = false, undo = false): void { this.message = { words, bad, at: Date.now(), undo }; this.tell(); }
  choose(...c: Chosen[]): void { this.chosen = c; const k = c[0]?.kind; if (k && this.tab !== 'room' && !(k === 'item' && this.tab === 'furniture')) this.tab = 'room'; this.tell(); }
  use(tool: Tool, placing: string | null = null): void { this.tool = tool; this.placing = placing; if (tool !== 'select') this.chosen = []; this.tell(); }
  private prune(): void { const p = this.plan, has: Record<Kind, { id: string }[]> = { room: p.rooms, wall: p.walls, opening: p.openings, item: p.items, column: p.columns, corner: p.corners, line: this.named.lines ?? [] }; this.chosen = this.chosen.filter((c) => has[c.kind].some((x) => x.id === c.id)); if (this.compare && !this.project.plans.some((n) => n.id === this.compare)) this.compare = null; }

  // Kept on this computer after every change, so that closing the window in the middle of work loses nothing.
  keep(): void { if (this.sealed) return; clearTimeout(this.timer); this.timer = setTimeout(() => this.keepNow(), 250); }
  keepNow(): void {
    if (this.sealed) return;
    clearTimeout(this.timer);
    const was = this.kept;
    try { localStorage.setItem(KEY, saveProject(this.project)); this.kept = 'yes'; }
    catch { try { localStorage.setItem(KEY, saveProject({ ...this.project, underlay: null })); this.kept = 'full'; } catch { this.kept = 'no'; } }
    if (was !== this.kept) this.tell();
  }
  /** What was open when the window was closed. A copy that is broken is put aside and never thrown away. */
  wake(): 'fresh' | 'back' | 'broken' {
    let raw: string | null = null;
    try { raw = localStorage.getItem(KEY); } catch { this.kept = 'no'; }
    if (!raw) return 'fresh';
    try { this.project = openProject(raw).project; return 'back'; }
    catch (e) { if (!(e instanceof NotAPlan)) throw e; try { localStorage.setItem(`${KEY}-broken`, raw); } catch { /* there is no room for a second copy */ } return 'broken'; }
  }
  /** The number of the project that is open, so that one is never saved over the file of another, also after taking back. The first one has 1. */
  opened = 1; private count = 1;
  open(p: Project): void { this.past.push({ project: this.project, words: 'Open another project', no: this.opened }); this.opened = ++this.count; this.next = []; this.project = p; this.chosen = []; this.compare = null; this.message = null; this.keep(); this.tell(); }
}
const KEY = 'storey-2';
export const office = new Office();
