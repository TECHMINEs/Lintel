import { ROOMS, kindOf } from './rooms.ts';

/*
 * Reads what somebody wants in their own words. Every word of a brief ends in one of three places: it is understood and becomes a wish, it is one of the
 * small words that carry nothing, or it is listed as not understood. So a planner can never quietly leave something out.
 */
export type Side = 'N' | 'E' | 'S' | 'W' | 'NE' | 'NW' | 'SE' | 'SW';
export interface Wish { kind: string; name: string; area?: number; size?: [number, number]; side?: Side; seats?: number }
/** `guess` marks what nobody asked for and most homes have. It guides the search, and is never reported as missing. */
export interface Link { a: number; b: number; how: 'attached' | 'near' | 'open' | 'apart'; words: string; guess?: boolean }
export interface Furnish { words: string; count: number; room?: string }
export interface Brief {
  rooms: Wish[]; links: Link[]; shape: 'L' | 'T' | 'U' | null; entrance: Side | null; furniture: Furnish[]; bare: boolean;
  /** What was asked for and can’t be part of this plan, with the reason. */
  cannot: { words: string; why: string }[];
  /** Words that nobody here understands. */
  unknown: string[];
}

const NUMBERS: Record<string, number> = { a: 1, an: 1, one: 1, single: 1, two: 2, double: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10, eleven: 11, twelve: 12, fifteen: 15, twenty: 20 };
const SMALL = new Set('the of and with for in on at to by from is are be as or plus also then want wants need needs needed require required requires please make me us our my we i it its this that these those which has have having should would could like likes nice good big large small spacious cosy cozy modern simple comfortable plan plans planning layout layouts design designs home house houses flat flats apartment apartments villa villas bungalow plot site floor floors ground level space spaces area areas around about approximately approx nearly some any each every all both other others another more well very separate separately independent direct directly access opening open opens into inside within side sides family person persons people member members couple guests kids children parents elderly working work office offices clinic clinics shop store shops building commercial residential total only just keep give put place placed located location preferably possible maximum minimum max min least most no without not than there where when if so but shape shaped shapes type style new old existing proposed one two three four five six seven eight nine ten will can may per use used using'.split(' '));
const FURNITURE: [string, string][] = [['king', 'king(?:[ -]size)?(?: beds?)?'], ['queen', 'queen(?:[ -]size)?(?: beds?)?|double beds?'], ['single', 'single beds?|twin beds?|bunk beds?'], ['bed', 'beds?(?! ?room)'], ['side', 'night ?stands?|bed ?side tables?'], ['sofa', 'sofas?(?: sets?)?|couch(?:es)?'], ['chair', '(?:lounge |arm ?|easy )chairs?|chairs?'], ['coffee', 'coffee tables?|cent(?:er|re) tables?'], ['desk', 'desks?|study tables?|work tables?'], ['wardrobe', 'wardrobes?|cupboards?|closets?|almirahs?'], ['dining', 'dining (?:tables?|sets?)'], ['round', 'round tables?'], ['tv', 'tv(?: units?)?|televisions?'], ['plant', 'plants?'], ['fridge', 'fridges?|refrigerators?'], ['island', '(?:kitchen )?islands?'], ['counter', '(?:kitchen )?counters?(?:tops?)?'], ['tub', 'bath ?tubs?|jacuzzis?'], ['shower', 'showers?'], ['car', 'cars?'], ['bookshelf', 'book ?(?:shel(?:f|ves)|cases?)'], ['crockery', 'crockery units?'], ['swing', 'swings?|jhoolas?']];
/** Things that belong to a building and not on the plan of one floor. */
const ELSEWHERE: [string, string][] = [['chajjas?|sunshades?', 'It lies above the windows and belongs on the elevation. The plan shows none.'], ['lofts?|mezzanines?', 'It lies above the room. This plan shows what stands on the floor.'], ['(?:swimming )?pools?|gardens?|lawns?|landscap(?:e|ing)|driveways?|compound walls?', 'It lies outside the building, and the plan ends at the outer walls.'], ['basements?|(?:first|second|third|upper|top|next) floors?|duplex(?:es)?|triplex(?:es)?|(?:2|two|3|three|double|multi)[ -]?(?:stor(?:e?y|ies|eyed?)|floors?|levels?)', 'One plan is one floor. Make a plan for each floor, with the staircase in the same place.'], ['vaa?stu(?: compliant)?', 'The planner knows no rules of Vastu. Say where a room should lie, such as “kitchen in the south-east”.'], ['false ceilings?|ceilings?|lighting|electrical points?|plumbing lines?|air condition(?:ing|ers?)|acs?', 'It isn’t part of this plan. Write it as a note to the room.'], ['budgets?|costs?|cheap|economical|price', 'The planner knows no prices.']];
const SIDES: [string, Side][] = [['north[ -]?east(?:ern)?', 'NE'], ['north[ -]?west(?:ern)?', 'NW'], ['south[ -]?east(?:ern)?', 'SE'], ['south[ -]?west(?:ern)?', 'SW'], ['north(?:ern)?', 'N'], ['south(?:ern)?', 'S'], ['east(?:ern)?', 'E'], ['west(?:ern)?', 'W']];

const count = (s: string | undefined): number | null => (s === undefined ? null : NUMBERS[s] ?? (/^\d+$/.test(s) ? Number(s) : null));
const NUM = `(?:\\d+|${Object.keys(NUMBERS).join('|')})`;
/** A length as people type it in a brief, in millimetres. */
export function lengthIn(raw: string, unit: string | undefined): number {
  const n = Number(raw);
  return Math.round(/^m(?:et(?:er|re)s?)?$/.test(unit ?? '') ? n * 1000 : /^cm/.test(unit ?? '') ? n * 10 : /^mm/.test(unit ?? '') ? n : n * 304.8);
}

export function readBrief(raw: string): Brief {
  const out: Brief = { rooms: [], links: [], shape: null, entrance: null, furniture: [], bare: false, cannot: [], unknown: [] };
  let text = ` ${raw.toLowerCase().replace(/[’‘`]/g, "'").replace(/[“”"]/g, ' ').replace(/[–—]/g, '-').replace(/\s+/g, ' ')} `;
  /** Takes a piece out of the text, so that nothing is read twice, and leaves a mark where it stood. */
  const take = (re: RegExp, found: (m: RegExpMatchArray) => string | void): void => { text = text.replace(re, (...m) => { const groups = m.slice(0, m.findIndex((x, i) => i > 0 && typeof x === 'number')) as unknown as RegExpMatchArray; return found(groups) ?? ' ; '; }); };
  const word = (s: string, flags = 'g') => new RegExp(`(?<![\\w-])(?:${s})(?![\\w])`, flags);

  for (const [s, why] of ELSEWHERE) take(word(s), (m) => { const words = m[0].trim(); if (!out.cannot.some((x) => x.words === words)) out.cannot.push({ words, why }); });
  take(word('(?:un|not )furnished|empty|bare|no furniture|without furniture'), () => { out.bare = true; });
  take(word('(l|t|u)[ -]?shap(?:e|ed)?(?: (?:plot|house|home|flat|building|plan|floor|site|layout|outline))?'), (m) => { out.shape = m[1].toUpperCase() as 'L'; });

  // Where the entrance is: “entrance from the east”, “east facing”.
  for (const [s, side] of SIDES) {
    take(word(`(?:main )?(?:entrance|entry|door|gate)(?: (?:is|on|from|at|to|in|facing|towards|the|side))* ${s}(?: side)?|${s}[ -]?facing(?: (?:plot|house|flat|home|entrance|site))?|facing (?:the )?${s}`), () => { out.entrance = side; });
  }
  // “3 BHK”: bedrooms, a hall and a kitchen. Half a room is a study.
  let bhk = 0;
  take(word('(\\d+)(\\.5)? ?-?(?:bhk|bed ?rooms? hall kitchen)'), (m) => { bhk = Number(m[1]); for (const k of ['living', 'kitchen']) out.rooms.push({ kind: k, name: '' }); if (m[2]) out.rooms.push({ kind: 'study', name: '' }); });

  // “Master bathroom” is the bathroom of the master bedroom.
  text = text.replace(/\b(?:master|main)(?:'s)? (?=(?:bath|toilet|wash ?room|en-?suite)\w*)/g, 'master bedroom with attached ');
  interface Seen { common: boolean; at: number; end: number; kind: string; n: number | null; first: number; wish: Partial<Wish>; words: string; each: boolean; lone: boolean }
  const seen: Seen[] = [];
  // Work places: “10 workstations”, “seats for twelve”, “office for 12 people”.
  take(word(`(?:seat(?:s|ing)? (?:for )?|offices? for |space for |room for )?(${NUM})\\+? ?(?:work ?stations?|work ?places?|(?:office )?desks|seats?(?: office)?|staff|employees|people|persons|pax)|(?:work ?stations?|seating|seats?) for (${NUM})(?: (?:people|persons|staff))?|offices? for (${NUM})(?: (?:people|persons|staff|employees))?`), (m) => {
    const n = count(m[1] ?? m[2] ?? m[3]) ?? 1;
    if (/people|persons|pax|family/.test(m[0]) && !/office|work|seat|desk|staff/.test(`${m[0]}${raw.toLowerCase()}`)) return ' ; ';
    const had = out.rooms.find((r) => r.kind === 'open');
    if (had) had.seats = Math.max(had.seats ?? 0, n); else out.rooms.push({ kind: 'open', name: '', seats: n, area: Math.max(12, n * 4.2) });
  });
  take(word('work ?stations?'), () => { if (!out.rooms.some((r) => r.kind === 'open')) out.rooms.push({ kind: 'open', name: '' }); });

  // The text as it is now is read from left to right: rooms with their number, size and place, and the words that tie two of them together.
  const kinds = Object.entries(ROOMS).map(([k, r]) => `(?<${k}>${r.words})`);
  const order = ['master', 'powder', 'servant', 'consult', 'treat', 'trial', 'server', 'cabin', 'meeting', 'media', 'dress', 'utility', 'sitout', 'entry', 'pantry', 'open', 'shop', 'reception', 'waiting', 'billing', 'pharmacy', 'lab'];
  const list = [...order, ...Object.keys(ROOMS).filter((k) => !order.includes(k))].map((k) => kinds[Object.keys(ROOMS).indexOf(k)]);
  const SIZE = '(?:(?:of|is|about|approx(?:imately)?|min(?:imum)?|at least|,|\\() ?)?(\\d+(?:\\.\\d+)?) ?(ft|feet|\'|m|met(?:er|re)s?|cm|mm)? ?(?:x|by|\\*|×) ?(\\d+(?:\\.\\d+)?) ?(ft|feet|\'|m(?:et(?:er|re)s?)?|cm|mm)?|(?:(?:of|is|about|at least|,|\\() ?)?(\\d+(?:\\.\\d+)?) ?(sq\\.? ?(?:ft|feet|m|met(?:er|re)s?)|sft|sqft|sqm|m2)';
  const re = new RegExp(`(?<![\\w-])(?:(?<no>no|without(?: an?)?|skip|except)\\s+(?:the |any |a |an )?)?(?:(?<n>${NUM})(?: ?(?:nos?\\.?|x))?[ -]+)?(?<adj>(?:(?:attached|adjoining|ensuite|en-suite|en suite|private|common|shared|open|separate|big|large|small|spacious|extra|own|enclosed|closed|semi-open|modular|wide|cosy|cozy|good|nice|proper)[ -]+)*)(?:${list.join('|')})(?![\\w])\\)?(?: ?(?:${SIZE})\\)?)?`, 'g');
  for (const m of text.matchAll(re)) {
    const g = m.groups!, kind = Object.keys(ROOMS).find((k) => g[k] !== undefined)!;
    if (g.no) { seen.push({ at: m.index, end: m.index + m[0].length, kind, n: 0, first: -1, wish: {}, words: m[0].trim(), each: false, lone: false, common: false }); continue; }
    const rest = m.slice(-6), wish: Partial<Wish> = {};
    const s = m[0].match(new RegExp(SIZE)); void rest;
    if (s?.[1] && s[3]) { const u = s[4] ?? s[2]; wish.size = [lengthIn(s[1], u), lengthIn(s[3], u)]; wish.area = (wish.size[0] * wish.size[1]) / 1e6; }
    else if (s?.[5]) wish.area = /m/.test(s[6]) && !/f/.test(s[6]) ? Number(s[5]) : Number(s[5]) * 0.09290304;
    const seats = ['waiting', 'meeting', 'dining', 'reception'].includes(kind) ? text.slice(m.index + m[0].length).match(new RegExp(`^ (?:for|of|with|seating) (${NUM})(?: (?:people|persons|patients|seats?|chairs?))?`)) : null;
    if (seats) { wish.seats = count(seats[1])!; wish.area ??= Math.max(kindOf(kind).least, wish.seats * (kind === 'waiting' ? 1.5 : 1.9) + 2); }
    seen.push({ at: m.index, end: m.index + m[0].length, kind, n: count(g.n), first: -1, wish, words: m[0].trim(), each: false, lone: /attached|adjoining|en-? ?suite|private|own/.test(g.adj ?? ''), common: kind === 'bath' && /common|shared/.test(g.adj ?? '') });
  }
  const plural = (s: Seen) => /s\b/.test(s.words.replace(/\bchildren's|kids'?|parents'?|ots\b/g, '')) && !/^stairs$|suites? /.test(s.words);

  // How many of each there are. “2 BHK with two bathrooms and a master bedroom” has two bedrooms, and one of them is the master.
  const start = new Map<string, number>();
  /** Bathrooms that are for everybody. They are never given to a bedroom. */
  const common = new Set<Wish>();
  const push = (s: Seen, n: number) => { s.first = out.rooms.length; for (let i = 0; i < n; i++) { const r: Wish = { kind: s.kind, name: s.common && n === 1 && !out.rooms.some((x) => x.name === 'Common bathroom') ? 'Common bathroom' : '', ...s.wish }; out.rooms.push(r); if (s.common) common.add(r); } };
  const beds = seen.filter((s) => s.kind === 'bed' && s.n !== 0), masters = seen.filter((s) => s.kind === 'master' && s.n !== 0), said = new Set(seen.filter((s) => s.n === 0).map((s) => s.kind));
  if (bhk) { out.rooms = out.rooms.filter((r) => !said.has(r.kind)); if (!seen.some((s) => ['bath', 'powder'].includes(s.kind) && s.n !== 0 && !s.lone)) start.set('bath', Math.max(1, bhk - (bhk > 2 ? 1 : 0))); }
  const typed = beds.reduce((t, s) => Math.max(t, s.n ?? 0), 0), whole = Math.max(bhk, typed);
  let left = whole ? whole - (masters.length ? 1 : 0) : 0;
  for (const s of seen) {
    if (s.n === 0) continue;
    const between = text.slice(s.end, s.end + 24);
    const had = out.rooms.findIndex((r) => r.kind === s.kind);
    if (s.kind === 'master') { if (out.rooms.some((r) => r.kind === 'master')) s.first = out.rooms.findIndex((r) => r.kind === 'master'); else push(s, 1); continue; }
    if (s.kind === 'bed') {
      // Named ones, such as the guest room, are among the number that was given.
      const named = /guest|kid|child|parent/.test(s.words);
      if (whole) { if (s.n && s.n === whole && !named && left > 0) { push(s, left); left = 0; } else if (left > 0 && named) { push(s, 1); left--; } else s.first = out.rooms.findIndex((r) => r.kind === 'bed'); }
      else push(s, s.n ?? (plural(s) ? 2 : 1));
      if (named && s.first >= 0 && out.rooms[s.first].kind === 'bed') out.rooms[s.first].name = s.words.replace(/^(?:a|an|one|the|\d+)\s+/, '').replace(/^\w/, (c) => c.toUpperCase()).replace(/ ?rooms?$/, ' room').replace(/bed room/, 'bedroom');
      continue;
    }
    // The same room again, only to say where it lies: “kitchen next to the dining room” after both were listed.
    if (had >= 0 && s.n === null && !s.lone && !s.wish.area && !plural(s) && !(s.common && !out.rooms.some((r) => common.has(r)))) { s.first = s.common ? out.rooms.findIndex((r) => common.has(r)) : had; continue; }
    if (['living', 'kitchen', 'open'].includes(s.kind) && had >= 0 && (s.n ?? 1) <= 1) { s.first = had; Object.assign(out.rooms[had], s.wish); continue; }
    if (s.lone && ['bath', 'dress', 'balcony', 'utility', 'powder'].includes(s.kind)) { s.first = -2; s.each = plural(s) || /each|every|all|both/.test(text.slice(Math.max(0, s.at - 40), s.at) + between); continue; }
    push(s, Math.min(s.n ?? (plural(s) && s.kind !== 'stair' && s.kind !== 'trial' ? 2 : 1), 12));
  }
  if (left > 0) for (let i = 0; i < left; i++) out.rooms.push({ kind: 'bed', name: '' });
  if (start.has('bath') && !said.has('bath')) for (let i = 0; i < start.get('bath')!; i++) out.rooms.push({ kind: 'bath', name: '' });

  // “Servant room with toilet”, “bedroom with balcony”: what comes with a room belongs to it.
  for (let i = 0; i + 1 < seen.length; i++) {
    const a = seen[i], b = seen[i + 1], mid = text.slice(a.end, b.at);
    if (b.first >= 0 && a.first >= 0 && ['bed', 'master', 'servant', 'cabin', 'consult'].includes(a.kind) && ['bath', 'powder', 'dress', 'balcony'].includes(b.kind) && b.n !== 0 && (b.n ?? 1) === 1 && (a.n ?? 1) === 1 && /^\s*(?:with|and its|having|has)\s+(?:an? |its |own )*$/.test(mid)) out.links.push({ a: a.first, b: b.first, how: 'attached', words: `${a.words} ${mid.trim()} ${b.words}` });
  }
  // “Attached bathroom”: one more for the bedroom that it belongs to, or for each of them.
  const bedsNow = () => out.rooms.map((r, i) => ({ r, i })).filter((x) => ['bed', 'master', 'cabin', 'consult'].includes(x.r.kind));
  const link = (a: number, b: number, how: Link['how'], words: string) => { if (a >= 0 && b >= 0 && a !== b && !out.links.some((l) => (l.a === a && l.b === b) || (l.a === b && l.b === a))) out.links.push({ a, b, how, words }); };
  const spare = () => out.rooms.map((r, i) => ({ r, i })).filter((x) => x.r.kind === 'bath' && !common.has(x.r) && !out.links.some((l) => l.how === 'attached' && (l.a === x.i || l.b === x.i)));
  for (const s of seen.filter((x) => x.first === -2)) {
    const before = seen.filter((x) => x.at < s.at && ['bed', 'master', 'cabin', 'consult'].includes(x.kind)).at(-1), hosts = bedsNow();
    if (!hosts.length) { push(s, s.n ?? 1); continue; }
    const nearest = before ? hosts.filter((h) => h.r.kind === before.kind) : hosts;
    const want = s.each || (s.n ?? 1) > 1 || (before && (before.n ?? 1) > 1 && !/\bone\b/.test(text.slice(before.end, s.at))) ? (s.n && s.n > 1 ? hosts.slice(0, s.n) : before && (before.n ?? 0) > 1 ? hosts : s.each ? hosts : nearest.slice(0, 1)) : nearest.slice(0, 1);
    s.first = out.rooms.length;
    for (const h of want) {
      const free = s.kind === 'bath' && bhk ? spare()[0] : undefined;
      let i = free?.i ?? -1;
      if (i < 0) { i = out.rooms.length; out.rooms.push({ kind: s.kind, name: '', ...s.wish }); }
      link(h.i, i, 'attached', `${s.words} for ${h.r.kind === 'master' ? 'the master bedroom' : 'a bedroom'}`);
    }
  }

  // “With attached bathroom and balcony”: what follows the and belongs to the same room.
  for (let i = 0; i + 2 < seen.length; i++) {
    const a = seen[i]; if (!['bed', 'master'].includes(a.kind) || a.first < 0 || (a.n ?? 1) !== 1 || !/^\s*(?:with|having|has)\s/.test(text.slice(a.end, seen[i + 1].at))) continue;
    for (let k = i + 2; k < seen.length && /^\s*(?:and|&|\+)\s+(?:an? |its |own )*$/.test(text.slice(seen[k - 1].end, seen[k].at)) && ['bath', 'dress', 'balcony'].includes(seen[k].kind); k++) if (seen[k].first >= 0 && !seen[k].common) link(a.first, seen[k].first, 'attached', `${a.words} with ${seen[k].words}`);
  }

  // “Next to”, “attached to”, “off the”, “open to”, “away from”.
  for (let i = 0; i + 1 < seen.length; i++) {
    const a = seen[i], b = seen[i + 1], mid = text.slice(a.end, b.at);
    if (a.n === 0 || b.n === 0 || mid.length > 46) continue;
    const how: Link['how'] | null = /\b(?:away from|far from|not (?:near|next to|facing))\b/.test(mid) ? 'apart' : /\b(?:open(?:ing|s)? (?:to|into|onto)|merged with|combined with)\b/.test(mid) ? 'open' : /\b(?:attached (?:to|with)|connected (?:to|with)|off|adjoining|inside|within)\b/.test(mid) ? 'attached' : /\b(?:next to|near(?:by)?|beside|adjacent(?: to)?|close to|by|against|behind|in front of|along(?:side)?|besides)\b/.test(mid) ? 'near' : null;
    if (how) link(a.first, b.first, how, `${a.words} ${mid.trim()} ${b.words}`.replace(/\s+/g, ' '));
    // “Living and dining” in one space.
    else if ([a.kind, b.kind].sort().join() === 'dining,living' && /^\s*(?:\/|&|\+|-|cum)\s*$/.test(mid)) link(a.first, b.first, 'open', `${a.words}${mid}${b.words}`);
  }
  if (/\bopen[ -]?(?:plan|concept|kitchen)|combined living|living[ -]dining|living (?:cum|&|\/) dining/.test(text)) { const l = out.rooms.findIndex((r) => r.kind === 'living'), d = out.rooms.findIndex((r) => r.kind === 'dining'), k = out.rooms.findIndex((r) => r.kind === 'kitchen'); if (/open[ -]?kitchen/.test(text)) link(k, d >= 0 ? d : l, 'open', 'open kitchen'); if (/plan|concept|combined|living[ -]dining|cum|&|\//.test(text)) link(l, d, 'open', 'open plan'); }

  // “Kitchen in the south-east corner.”
  for (const s of seen) {
    const after = text.slice(s.end, s.end + 40);
    for (const [w, side] of SIDES) { const m = after.match(new RegExp(`^\\s*(?:(?:is|located|placed|lies|should|be)\\s+)*(?:in|on|at|to|towards|facing)?\\s*(?:the\\s+)?${w}(?![\\w-])(?: (?:corner|side|part|direction))?`)); if (m && s.first >= 0) { out.rooms[s.first].side = side; text = text.slice(0, s.end) + ' '.repeat(m[0].length) + text.slice(s.end + m[0].length); break; } }
  }
  for (const s of [...seen].reverse()) text = text.slice(0, s.at) + ' '.repeat(s.end - s.at) + text.slice(s.end);

  for (const [key, w] of FURNITURE) take(word(`(?:(${NUM})[ -]+)?(?:${w})`), (m) => { out.furniture.push({ words: key, count: count(m[1]) ?? 1 }); });
  // What is left over, and says something.
  take(word('(?:next to|near|beside|adjacent|attached|connected|away|far|close|off|ensuite|en-suite|facing|corner|corners|cum|besides|behind|front|combined|merged|plan|concept|private|common|shared|modular|enclosed|closed|window|windows|door|doors|entrance|entry|main|natural|light|lights|daylight|ventilation|ventilated|bright|airy|seat|seats|seating|bhk|sq|sqft|sft|sqm|ft|feet|m|mm|cm|x|nos|no|rooms?|size|sized|sizes|dimensions?|width|depth|long|wide|deep)'), () => ' ');
  for (const w of text.split(/[^a-z'-]+/)) { const x = w.replace(/^['-]+|['-]+$/g, ''); if (x.length > 1 && !SMALL.has(x) && !(x in NUMBERS) && !out.unknown.includes(x)) out.unknown.push(x); }

  // With two bathrooms or more in a home, one usually belongs to the main bedroom, and one stays open to everybody.
  const loose = out.rooms.map((r, i) => ({ r, i })).filter((x) => x.r.kind === 'bath' && !common.has(x.r) && !out.links.some((l) => l.how === 'attached' && (l.a === x.i || l.b === x.i))), sleep = out.rooms.map((r, i) => ({ r, i })).filter((x) => ['master', 'bed'].includes(x.r.kind) && !out.links.some((l) => l.how === 'attached' && (l.a === x.i || l.b === x.i) && [l.a, l.b].some((k) => out.rooms[k].kind === 'bath'))).sort((x, y) => Number(y.r.kind === 'master') - Number(x.r.kind === 'master'));
  for (let i = 0; i < Math.min(loose.length - (common.size ? 0 : 1), sleep.length); i++) out.links.push({ a: sleep[i].i, b: loose[i].i, how: 'attached', words: '', guess: true });

  // Names: numbers only where there are several of a kind.
  const totals = new Map<string, number>(), at = new Map<string, number>();
  const plain = (r: Wish) => !r.name;
  for (const r of out.rooms.filter(plain)) totals.set(r.kind, (totals.get(r.kind) ?? 0) + 1);
  for (const r of out.rooms.filter(plain)) { const n = (at.get(r.kind) ?? 0) + 1; at.set(r.kind, n); const homes = out.rooms.some((x) => ['bed', 'master'].includes(x.kind)), title = r.kind === 'bath' && !homes ? 'Toilet' : r.kind === 'trial' && totals.get('trial')! > 1 ? 'Trial room' : kindOf(r.kind).title; r.name = `${title}${totals.get(r.kind)! > 1 ? ` ${n}` : ''}`; }
  for (const l of out.links) if (l.how === 'attached') { const [host, part] = ['bath', 'dress', 'balcony'].includes(out.rooms[l.b].kind) ? [l.a, l.b] : [l.b, l.a]; if (out.rooms[part].kind === 'bath' && out.rooms[host].kind === 'master') out.rooms[part].name = 'Master bathroom'; }
  const baths = out.rooms.filter((r) => r.kind === 'bath' && /^Bathroom \d+$/.test(r.name)); baths.forEach((r, i) => { r.name = baths.length > 1 ? `Bathroom ${i + 1}` : 'Bathroom'; });
  return out;
}
