/*
 * What the planner knows of each kind of room: what people call it, how large it usually is, and what it needs. The areas are starting values for a home
 * or an office of ordinary size, and nobody's rule. The smallest sizes come from the sources named in docs/ROOMWRIGHT.md or are marked as assumptions there.
 */
export type Zone = 'public' | 'private' | 'service' | 'way' | 'outside';
export interface RoomKind {
  title: string; words: string;
  /** Usual and smallest floor in square metres, and the smallest width in millimetres. */
  area: number; least: number; wide: number;
  zone: Zone;
  /** 2: people live in it and it has to have daylight. 1: better with a window. 0: none needed. */
  light: 0 | 1 | 2;
  wet?: boolean;
  /** One may walk through it to reach another room. */
  through?: boolean;
  /** Longer than this in relation to its width, and it is hard to use. */
  slim?: number;
}

export const ROOMS: Record<string, RoomKind> = {
  living: { title: 'Living', words: 'living(?: ?rooms?| areas?)?|lounges?(?! chairs?)|drawing ?rooms?|family (?:rooms?|lounges?)|sitting rooms?|halls?|great rooms?', area: 20, least: 9.5, wide: 2700, zone: 'public', light: 2, through: true, slim: 2 },
  dining: { title: 'Dining', words: 'dining(?! (?:tables?|sets?|chairs?))(?: ?rooms?| areas?| halls?| spaces?)?', area: 11, least: 6, wide: 2400, zone: 'public', light: 1, through: true, slim: 2 },
  bed: { title: 'Bedroom', words: 'bed ?rooms?|guest ?rooms?|kids?\'? ?(?:bed ?)?rooms?|children\'?s? ?(?:bed ?)?rooms?|parents\'? ?(?:bed ?)?rooms?|suites?', area: 13, least: 9.5, wide: 2400, zone: 'private', light: 2, slim: 1.8 },
  master: { title: 'Master bedroom', words: 'master (?:bed ?rooms?|suites?)|main bed ?rooms?|master', area: 16, least: 9.5, wide: 3000, zone: 'private', light: 2, slim: 1.8 },
  servant: { title: 'Servant room', words: '(?:servants?\'?|maids?\'?|staff|helpers?\'?|driver\'?s?) ?(?:rooms?|quarters?)', area: 6, least: 5, wide: 1800, zone: 'service', light: 1, slim: 2 },
  kitchen: { title: 'Kitchen', words: 'kitchens?|kitchenettes?', area: 9.5, least: 5, wide: 1800, zone: 'service', light: 2, wet: true, through: true, slim: 2.4 },
  bath: { title: 'Bathroom', words: 'bath(?:s| ?rooms?)?|wash ?rooms?|toilets?(?: blocks?)?|wcs?|rest ?rooms?|lavator(?:y|ies)|loos?', area: 4.4, least: 2.8, wide: 1200, zone: 'private', light: 1, wet: true, slim: 2.6 },
  powder: { title: 'Powder room', words: 'powder (?:rooms?|toilets?)|guest toilets?|half baths?|common toilets?', area: 2.2, least: 1.1, wide: 900, zone: 'public', light: 0, wet: true, slim: 2.6 },
  study: { title: 'Study', words: 'stud(?:y|ies)(?! tables?)(?: ?rooms?)?|home offices?|work ?rooms?|librar(?:y|ies)|dens?', area: 9, least: 6, wide: 2100, zone: 'private', light: 2, slim: 1.9 },
  pooja: { title: 'Pooja', words: '(?:pooja|puja|prayer)(?: ?rooms?| areas?| units?)?|mandirs?|temple', area: 2.6, least: 1.2, wide: 1000, zone: 'public', light: 0, slim: 2 },
  utility: { title: 'Utility', words: 'utilit(?:y|ies)(?: ?rooms?| areas?)?|laundr(?:y|ies)(?: ?rooms?)?|wash(?:ing)? areas?|wash yards?|dry balcon(?:y|ies)', area: 4, least: 2, wide: 1100, zone: 'service', light: 1, wet: true, slim: 3 },
  store: { title: 'Store', words: 'stor(?:e|age)s?(?: ?rooms?| areas?)?|box rooms?|godowns?|stock ?rooms?|back rooms?', area: 4, least: 1.5, wide: 1000, zone: 'service', light: 0, slim: 3 },
  pantry: { title: 'Pantry', words: 'pantr(?:y|ies)|tea points?|break ?(?:rooms?|areas?)|cafeterias?|canteens?', area: 7, least: 3, wide: 1500, zone: 'service', light: 1, wet: true, slim: 2.4 },
  dress: { title: 'Dressing', words: 'dressing(?! tables?)|dress(?:ing|er)?(?: ?rooms?| areas?)|walk[ -]?in (?:closets?|wardrobes?)', area: 4.5, least: 2.5, wide: 1500, zone: 'private', light: 0, through: true, slim: 2.4 },
  entry: { title: 'Foyer', words: 'foyers?|entry(?:way)?s?(?: halls?| lobb(?:y|ies))?|entrance (?:halls?|lobb(?:y|ies))|vestibules?|lobb(?:y|ies)', area: 5, least: 2, wide: 1200, zone: 'way', light: 0, through: true, slim: 2.6 },
  stair: { title: 'Staircase', words: 'stair(?:s|cases?|wells?| cases?)?|steps to (?:the )?(?:first|upper) floor', area: 10, least: 7, wide: 2000, zone: 'way', light: 1, slim: 2.6 },
  lift: { title: 'Lift', words: 'lifts?|elevators?', area: 3.4, least: 2.2, wide: 1500, zone: 'way', light: 0, slim: 1.5 },
  duct: { title: 'Duct', words: 'ducts?|(?:plumbing |service )?shafts?|ots|open to sky', area: 1.6, least: 0.6, wide: 600, zone: 'service', light: 0, slim: 4 },
  balcony: { title: 'Balcony', words: 'balcon(?:y|ies)|terraces?|decks?', area: 5, least: 2, wide: 1000, zone: 'outside', light: 2, slim: 5 },
  sitout: { title: 'Sit-out', words: 'sit[ -]?outs?|verand(?:a|ah|as|ahs)|porch(?:es)?|patios?', area: 7, least: 3, wide: 1400, zone: 'outside', light: 2, through: true, slim: 4 },
  garage: { title: 'Garage', words: 'garages?|car ?parks?|(?:car )?parking|carports?', area: 17, least: 13, wide: 2700, zone: 'service', light: 1, slim: 2.4 },
  gym: { title: 'Gym', words: 'gyms?|exercise rooms?|yoga (?:rooms?|areas?)', area: 13, least: 8, wide: 2700, zone: 'private', light: 1, slim: 2 },
  media: { title: 'Media room', words: 'media rooms?|home theat(?:re|er)s?|tv rooms?', area: 16, least: 9.5, wide: 3000, zone: 'public', light: 0, slim: 1.9 },
  // Offices, shops and clinics.
  reception: { title: 'Reception', words: 'receptions?(?: areas?| desks?| lobb(?:y|ies))?|front desks?', area: 14, least: 7, wide: 2700, zone: 'public', light: 1, through: true, slim: 2.2 },
  waiting: { title: 'Waiting', words: 'waiting(?: ?rooms?| areas?| halls?)?', area: 14, least: 6, wide: 2400, zone: 'public', light: 1, through: true, slim: 2.2 },
  open: { title: 'Workstations', words: 'open (?:offices?|work ?(?:spaces?|areas?))|work ?(?:spaces?|floors?|halls?)|bullpens?', area: 40, least: 12, wide: 3000, zone: 'public', light: 2, through: true, slim: 2.6 },
  cabin: { title: 'Cabin', words: '(?:(?:manager|director|md|ceo|boss|private|executive)\'?s? )?(?:cabins?|offices?(?= ?(?:room|for (?:the )?(?:manager|director|md|ceo))))|(?:private|manager\'?s?|director\'?s?|executive) offices?', area: 11, least: 7, wide: 2400, zone: 'private', light: 2, slim: 1.8 },
  meeting: { title: 'Meeting room', words: '(?:meeting|conference|board|discussion) ?rooms?|huddle rooms?', area: 16, least: 8, wide: 2700, zone: 'public', light: 1, slim: 2 },
  server: { title: 'Server room', words: '(?:server|it|hub|electrical|ups) rooms?', area: 5, least: 2.5, wide: 1500, zone: 'service', light: 0, slim: 2.4 },
  consult: { title: 'Consulting room', words: '(?:consult(?:ing|ation)|doctor\'?s?|examination|exam) (?:rooms?|chambers?|cabins?)|consultations?', area: 12, least: 9, wide: 2700, zone: 'private', light: 2, slim: 1.8 },
  treat: { title: 'Treatment room', words: '(?:treatment|procedure|dressing|injection|minor ot|therapy|dental) ?(?:rooms?|chairs? areas?)|minor ot', area: 12, least: 9, wide: 2700, zone: 'private', light: 1, wet: true, slim: 1.9 },
  pharmacy: { title: 'Pharmacy', words: 'pharmac(?:y|ies)|dispensar(?:y|ies)|chemists?', area: 10, least: 6, wide: 2100, zone: 'public', light: 0, slim: 2.2 },
  lab: { title: 'Lab', words: 'lab(?:s|orator(?:y|ies))?|sample (?:collection|rooms?)|x-?ray rooms?', area: 9, least: 6, wide: 2100, zone: 'service', light: 0, wet: true, slim: 2.2 },
  shop: { title: 'Shop floor', words: 'shop floors?|sales (?:floors?|areas?)|show ?rooms?|displays?(?: areas?)?|retail (?:areas?|spaces?)|shops?|galler(?:y|ies)', area: 45, least: 12, wide: 3000, zone: 'public', light: 2, through: true, slim: 2.6 },
  billing: { title: 'Billing', words: '(?:billing|cash|payment)(?: ?(?:counters?|desks?|areas?))?', area: 5, least: 2.5, wide: 1500, zone: 'public', light: 0, through: true, slim: 2.4 },
  trial: { title: 'Trial rooms', words: '(?:trial|fitting|changing) ?rooms?', area: 3, least: 1.2, wide: 1000, zone: 'public', light: 0, slim: 3 },
  walk: { title: 'Passage', words: 'passages?|corridors?|hallways?', area: 6, least: 1, wide: 1000, zone: 'way', light: 0, through: true, slim: 20 },
  room: { title: 'Room', words: 'rooms?', area: 11, least: 6, wide: 2100, zone: 'private', light: 1, slim: 2 },
};
export const kindOf = (kind: string): RoomKind => (Object.hasOwn(ROOMS, kind) ? ROOMS[kind] : ROOMS.room);
