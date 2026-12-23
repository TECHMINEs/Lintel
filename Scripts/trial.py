#!/usr/bin/env python3
"""Does Lintel save anybody anything? A building with mistakes planted in its drawings, and a revised issue of it.

    python3 Scripts/trial.py lintel folder [--floors 6] [--seed 1] [--buildings 5] [--say]
    python3 Scripts/trial.py lintel folder --scan 200 --printer program [--told]       the same as scans, with the scale told or not

Draws a hotel-like building, one floor to a sheet, as a CAD program plots it to PDF: walls, doors with marks, windows, furniture,
dimensions and a door schedule on every sheet. Knows where every door is and which mistakes it planted. Then Lintel reads both issues,
and what it found is compared with the truth. Nothing of Lintel is used to draw them.
"""
import json, math, os, random, subprocess, sys, time

PT = 72 / 25.4 / 100                    # points on paper to one millimetre in the building, at 1:100
SIZES = {'D1': (1000, 2100, 'single', 'MAIN DOOR, TEAK'), 'D2': (900, 2100, 'single', 'FLUSH, VENEER'), 'D3': (750, 2100, 'single', 'FLUSH, LAMINATE'),
         'D4': (1500, 2100, 'double', 'FIRE DOOR'), 'D5': (800, 2100, 'single', 'STORE'), 'SD1': (1800, 2100, 'sliding', 'ALUMINIUM SLIDER')}
DEEP, HALL, THICK, THIN, OUT = 5200, 1800, 150, 115, 230


class Sheet:
    """A page in millimetres of the building, with y pointing up."""
    def __init__(self, w, h): self.w, self.h, self.ops = w, h, []
    def p(self, x, y): return f'{(x + 4200) * PT:.3f} {(y + 4200) * PT:.3f}'
    def pen(self, mm): self.ops.append(f'{mm * 72 / 25.4:.3f} w')
    def line(self, *pts): self.ops.append(' '.join(f"{self.p(x, y)} {'m' if i == 0 else 'l'}" for i, (x, y) in enumerate(pts)) + ' S')
    def box(self, x0, y0, x1, y1): self.line((x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0))
    def arc(self, cx, cy, r, a, b):
        n = max(1, math.ceil(abs(b - a) / 90)); s = math.radians((b - a) / n); k = 4 / 3 * math.tan(s / 4); t = math.radians(a); out = [self.p(cx + r * math.cos(t), cy + r * math.sin(t)) + ' m']
        for _ in range(n):
            u = t + s; out.append(f'{self.p(cx + r * (math.cos(t) - k * math.sin(t)), cy + r * (math.sin(t) + k * math.cos(t)))} {self.p(cx + r * (math.cos(u) + k * math.sin(u)), cy + r * (math.sin(u) - k * math.cos(u)))} {self.p(cx + r * math.cos(u), cy + r * math.sin(u))} c'); t = u
        self.ops.append(' '.join(out) + ' S')
    def text(self, x, y, mm, s, center=True):
        size = mm * PT / 0.72; w = len(s) * size * 0.55
        s = s.replace('\\', '\\\\').replace('(', '\\(').replace(')', '\\)')
        self.ops.append(f'BT /F {size:.2f} Tf {(x + 4200) * PT - (w / 2 if center else 0):.2f} {(y + 4200) * PT - (size * 0.36 if center else 0):.2f} Td ({s}) Tj ET')


def write(path, sheets):
    objs = ['<< /Type /Catalog /Pages 2 0 R >>', f"<< /Type /Pages /Count {len(sheets)} /Kids [{' '.join(f'{4 + 2 * i} 0 R' for i in range(len(sheets)))}] >>", '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>']
    for i, s in enumerate(sheets):
        body = '1 J 0.35 w\n' + '\n'.join(s.ops)
        objs += [f'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {(s.w + 8400) * PT:.2f} {(s.h + 8400) * PT:.2f}] /Resources << /Font << /F 3 0 R >> >> /Contents {5 + 2 * i} 0 R >>', f'<< /Length {len(body)} >>\nstream\n{body}\nendstream']
    out, at = b'%PDF-1.4\n', []
    for i, o in enumerate(objs): at.append(len(out)); out += f'{i + 1} 0 obj\n{o}\nendobj\n'.encode('latin-1')
    x = len(out); out += (f'xref\n0 {len(objs) + 1}\n0000000000 65535 f \n' + ''.join(f'{a:010d} 00000 n \n' for a in at) + f'trailer << /Size {len(objs) + 1} /Root 1 0 R >>\nstartxref\n{x}\n%%EOF\n').encode()
    open(path, 'wb').write(out)


class Door:
    """`at` is the hinge end of the opening for a hinged door. `along` points from there to the other jamb and `into` to where it opens."""
    def __init__(s, tag, at, along, into, width): s.tag, s.at, s.along, s.into, s.width, s.mark, s.drawn = tag, at, along, into, width, True, True
    @property
    def kind(s): return SIZES[s.tag][2]
    @property
    def mid(s): return (s.at[0] + s.along[0] * s.width / 2, s.at[1] + s.along[1] * s.width / 2)
    @property
    def hand(s): return None if s.kind != 'single' else 'clockwise' if s.into[0] * s.along[1] - s.into[1] * s.along[0] < 0 else 'anticlockwise'
    def turned(s):
        """Hung on the other jamb."""
        d = Door(s.tag, (s.at[0] + s.along[0] * s.width, s.at[1] + s.along[1] * s.width), (-s.along[0], -s.along[1]), s.into, s.width); d.mark = s.mark; return d
    def facts(s, floor): return dict(floor=floor, tag=s.tag, kind=s.kind, width=s.width, hand=s.hand, x=s.mid[0], y=s.mid[1])


def floor(rnd):
    """Rooms on both sides of a corridor. Gives the widths of the bays and the doors."""
    bays = [rnd.choice([3600, 3900, 4200, 4500]) for _ in range(9)]; stairs = {2, 6}; doors, x = [], 0
    for i, w in enumerate(bays):
        for up in (False, True):
            wall = DEEP + THICK + HALL if up else DEEP; inside = 1 if up else -1; face = wall + THICK if up else wall
            if i in stairs and up: doors.append(Door('D4', (x + w / 2 - 750, face), (1, 0), (0, inside), 1500)); continue
            if i in stairs: doors.append(Door('D5', (x + 1200, face), (1, 0), (0, inside), 800)); continue
            # The toilet stands in the corner by the corridor, and the room's own door beside it.
            tag = 'D1' if rnd.random() < 0.55 else 'D2'; dw = SIZES[tag][0]; left = x + 1500 + 2 * THIN + 250; d = Door(tag, (left, face), (1, 0), (0, inside), dw); doors.append(d.turned() if rnd.random() < 0.5 else d)
            wc = Door('D3', (x + THIN + 1500, face + inside * 900), (0, inside), (-1, 0), 750); doors.append(wc.turned() if rnd.random() < 0.5 else wc)
            if rnd.random() < 0.4: doors.append(Door('SD1', (x + w / 2 - 900, 2 * DEEP + 2 * THICK + HALL if up else 0), (1, 0), (0, inside), 1800))
        x += w
    return bays, doors


def draw(bays, doors, name, counts, extra_marks=()):
    length = sum(bays); top = 2 * DEEP + 2 * THICK + HALL; s = Sheet(length + 9000, top); shown = [d for d in doors if d.drawn]
    def wall(y0, y1, x0, x1, holes):
        at = x0; s.pen(0.35)
        for a, b in sorted(holes) + [(x1, x1)]:
            if a > at: s.box(at, y0, a, y1)
            at = b
    def upright(x0, x1, y0, y1, holes):
        at = y0; s.pen(0.35)
        for a, b in sorted(holes) + [(y1, y1)]:
            if a > at: s.box(x0, at, x1, a)
            at = b
    def gaps(y): return [tuple(sorted((d.at[0], d.at[0] + d.along[0] * d.width))) for d in shown if d.along[1] == 0 and abs(d.at[1] - y) < 160]
    windows = {0: [], top: []}; x = 0
    for w in bays:
        for y in windows:
            if not any(a - 100 < x + w / 2 < b + 100 for a, b in gaps(y) or [(-1, -1)]): windows[y].append((x + w / 2 - 750, x + w / 2 + 750))
        x += w
    wall(-OUT, 0, -OUT, length + OUT, gaps(0) + windows[0]); wall(top, top + OUT, -OUT, length + OUT, gaps(top) + windows[top])
    wall(DEEP, DEEP + THICK, 0, length, gaps(DEEP)); wall(DEEP + THICK + HALL, top - DEEP, 0, length, gaps(top - DEEP)); upright(-OUT, 0, 0, top, []); upright(length, length + OUT, 0, top, [])
    s.pen(0.13)
    for y, all in windows.items():
        for a, b in all:
            for k in (0, 0.5, 1): s.line((a, y + (OUT * k if y else -OUT * k)), (b, y + (OUT * k if y else -OUT * k)))
    x = 0
    for i, w in enumerate(bays):
        for up in (False, True):
            face = top - DEEP if up else DEEP; away = 1 if up else -1; y0, y1 = sorted((face, face + away * DEEP))
            if i: upright(x - THIN / 2, x + THIN / 2, y0, y1, [])
            if i in (2, 6):
                s.pen(0.13)
                if up:
                    for k in range(9): s.line((x + 600 + 250 * k, face + away * 2200), (x + 600 + 250 * k, face + away * 4600))
                continue
            wc = [tuple(sorted((d.at[1], d.at[1] + d.along[1] * d.width))) for d in shown if d.along[0] == 0 and abs(d.at[0] - (x + THIN + 1500)) < 60 and y0 < d.mid[1] < y1]
            a, b = sorted((face, face + away * 2300)); upright(x + THIN + 1500, x + 2 * THIN + 1500, a, b, wc); a, b = sorted((face + away * 2300, face + away * (2300 + THIN))); wall(a, b, x + THIN / 2, x + 2 * THIN + 1500, [])
            s.pen(0.13); a = face + away * 3300; s.box(x + w - 2100, min(a, a + away * 1600), x + w - 200, max(a, a + away * 1600)); s.arc(x + 500, face + away * 1900, 180, 0, 360); s.text(x + w / 2, face + away * 2700, 170, 'BEDROOM')
        x += w
    s.text(length / 2, DEEP + THICK + HALL / 2, 200, 'CORRIDOR')
    for d in shown:
        (x, y), (u, v), (p, q), w = d.at, d.along, d.into, d.width; s.pen(0.25)
        def leaf(hx, hy, u, v, r):
            s.line((hx, hy), (hx + p * r, hy + q * r), (hx + p * r + u * 40, hy + q * r + v * 40), (hx + u * 40, hy + v * 40), (hx, hy)); a, b = math.degrees(math.atan2(v, u)), math.degrees(math.atan2(q, p)); s.pen(0.13); s.arc(hx, hy, r, a, a + ((b - a + 180) % 360 - 180)); s.pen(0.25)
        if d.kind == 'single': leaf(x, y, u, v, w)
        elif d.kind == 'double': leaf(x, y, u, v, w / 2); leaf(x + u * w, y + v * w, -u, -v, w / 2)
        else:
            o = -OUT / 2 if y == 0 else OUT / 2
            s.box(x, y + o, x + w * 0.54, y + o + 45); s.box(x + w * 0.46, y + o - 50, x + w, y + o - 5)
    def mark(t, x, y): s.pen(0.13); s.arc(x, y, 230, 0, 360); s.text(x, y, 170, t)
    for d in doors:
        if d.mark:
            m = d.mid; away = 420 if d.kind != 'sliding' else 700; mark(d.tag, m[0] - d.into[0] * away, m[1] - d.into[1] * (away + (THICK if d.along[1] == 0 else 0)))
    for t, x, y in extra_marks: mark(t, x, y)
    s.pen(0.13); x = 0; y = -1700
    for w in bays + [None]:
        s.line((x - 90, y - 90), (x + 90, y + 90)); s.line((x, y - 200), (x, -600))
        if w: s.line((x, y), (x + w, y)); s.text(x + w / 2, y + 190, 200, str(w)); x += w
    y = -2500; s.line((0, y), (length, y)); s.line((-90, y - 90), (90, y + 90)); s.line((length - 90, y - 90), (length + 90, y + 90)); s.text(length / 2, y + 190, 200, str(length))
    tx, ty, cols = length + 2200, top - 500, [0, 1100, 3000, 4000, 7000]; rows = [('TAG', 'SIZE', 'NOS', 'TYPE')] + [(t, f'{SIZES[t][0]} x {SIZES[t][1]}', str(n), SIZES[t][3]) for t, n in sorted(counts.items()) if n]; s.text(tx + 3500, ty + 400, 260, 'DOOR SCHEDULE'); s.pen(0.18)
    for i, r in enumerate(rows):
        s.box(tx, ty - 450 * (i + 1), tx + 7000, ty - 450 * i)
        for c, t in enumerate(r): s.text(tx + (cols[c] + cols[c + 1]) / 2, ty - 450 * i - 225, 170, t)
    for c in cols[1:-1]: s.line((tx + c, ty), (tx + c, ty - 450 * len(rows)))
    s.text(tx + 3500, 1200, 300, name); s.text(tx + 3500, 600, 200, 'SCALE 1:100, SIZES IN MILLIMETRES'); s.pen(0.5); s.box(-3400, -3400, length + 9900, top + 3000); return s


def building(floors, seed):
    rnd = random.Random(seed); plans, wrong = [], []; names = ['GROUND', 'FIRST', 'SECOND', 'THIRD', 'FOURTH', 'FIFTH', 'SIXTH', 'SEVENTH', 'EIGHTH', 'NINTH']
    for f in range(floors):
        bays, doors = floor(rnd); marks = []; plain = [d for d in doors if d.kind == 'single']; rnd.shuffle(plain); what = f % 5
        def note(kind, d, text): wrong.append(dict(floor=f, kind=kind, tag=d.tag, x=d.mid[0], y=d.mid[1], text=text))
        # Every floor gets two mistakes of different kinds, and which ones goes round.
        a, b, c = plain[0], plain[1], plain[2]
        if what in (0, 3): a.mark = False; note('doorWithoutTag', a, 'a door has no mark')
        if what in (1, 4): b.drawn = False; note('tagWithoutDoor', b, 'a mark stands where no door was drawn')
        if what in (0, 2):
            c.width += 150 if c.tag == 'D3' else -150; note('sizeDiffersFromSchedule', c, f'{c.tag} is drawn {c.width} wide')
        counts = {t: sum(1 for d in doors if d.tag == t) for t in SIZES}
        if what in (1, 3): used = (a.tag if what == 3 else b.tag); t = next(k for k in ('D2', 'D3', 'D1') if counts[k] > 1 and k != used); counts[t] -= 1; wrong.append(dict(floor=f, kind='countDiffersFromSchedule', tag=t, text=f'the schedule has {counts[t]} {t}, the plan one more'))
        if what in (2, 4):
            # A toilet door that opens out, across the swing of the room's own.
            beside = lambda d: min((r for r in doors if r.tag in ('D1', 'D2')), key=lambda r: math.dist(r.mid, d.mid)); d = next(d for d in doors if d.tag == 'D3' and d is not b and d is not c and beside(d).drawn); room = beside(d); n = room if room.at[0] < room.mid[0] else room.turned(); doors[doors.index(room)] = n; n.drawn, n.mark = room.drawn, room.mark
            i = doors.index(d); y = min(d.at[1], d.at[1] + d.along[1] * d.width); near = room.at[1]; hinge = min((y, y + d.width), key=lambda v: abs(v - near)); hinge += 400 if hinge < near else -400; o = Door('D3', (d.at[0] + THIN, hinge), (0, 1 if hinge > near else -1), (1, 0), d.width); o.mark = d.mark; doors[i] = o; note('clash', o, 'two doors hit each other')
        plans.append(dict(name=f'{names[f]} FLOOR PLAN', bays=bays, doors=doors, counts=counts))
    return plans, wrong


def revise(plans, seed):
    """The next issue: on every floor a door is hung the other way, one is made wider, one is taken out and one is moved."""
    import copy
    rnd = random.Random(seed + 77); new, changes = copy.deepcopy(plans), []
    for f, p in enumerate(new):
        pick = [d for d in p['doors'] if d.tag in ('D1', 'D2') and d.drawn and d.mark and d.width == SIZES[d.tag][0]]; rnd.shuffle(pick)
        for kind, d in zip(('rehung', 'widened', 'removed', 'moved'), pick):
            i = p['doors'].index(d); changes.append(dict(floor=f, kind=kind, tag=d.tag, x=d.mid[0], y=d.mid[1]))
            if kind == 'rehung': p['doors'][i] = d.turned()
            elif kind == 'widened': d.width += 100; d.at = (d.at[0] - (100 if d.along[0] < 0 else 0) + (100 if d.along[0] < 0 else 0), d.at[1])
            elif kind == 'removed': p['doors'].pop(i); p['counts'][d.tag] -= 1
            else: d.at = (d.at[0] + 350, d.at[1])
    return new, changes


def ask(tool, *a):
    t = time.time(); r = subprocess.run([tool, *a], capture_output=True, text=True); return r.stdout, time.time() - t, r.stderr


def place(p): return p['x'] / PT - 4200, p['y'] / PT - 4200


def judge(truth, sheets):
    """Which doors were found, and how many of their facts are right."""
    good = dict(found=0, kind=0, width=0, hand=0, handed=0, tag=0, tagged=0); missed, false = [], []
    for f, s in enumerate(sheets):
        mine = [d for d in truth if d['floor'] == f]; seen = [(place(dict(x=(d['opening']['a']['x'] + d['opening']['b']['x']) / 2, y=(d['opening']['a']['y'] + d['opening']['b']['y']) / 2)), d) for d in s['doors']]
        for t in mine:
            near = min(seen, key=lambda q: math.dist(q[0], (t['x'], t['y'])), default=None)
            if near is None or math.dist(near[0], (t['x'], t['y'])) > 260: missed.append(t); continue
            seen.remove(near); d = near[1]; t['number'] = d['number']; good['found'] += 1; good['kind'] += d['kind'] == t['kind']; good['width'] += abs(d['measuredWidth'] - t['width']) <= 10
            if t['hand']: good['handed'] += 1; good['hand'] += d.get('hand') == t['hand']
            if t['mark']: good['tagged'] += 1; good['tag'] += d.get('tag') == t['tag']
        false += [d for _, d in seen]
    return good, missed, false


def told(m, issues, truth):
    """Whether one of the things Lintel says to settle is about this mistake."""
    def on(i): return i.get('sheet') == m['floor'] + 1
    number = min((t for t in truth if t['floor'] == m['floor']), key=lambda t: math.dist((t['x'], t['y']), (m.get('x', 0), m.get('y', 0)))).get('number')
    words = {'doorWithoutTag': 'no tag', 'tagWithoutDoor': 'no door beside it', 'sizeDiffersFromSchedule': 'different size from the schedule', 'countDiffersFromSchedule': 'in the schedule', 'clash': 'hit each other'}[m['kind']]
    for i in issues:
        if not on(i) or words not in i['title'] + i['detail']: continue
        if m['kind'] in ('countDiffersFromSchedule', 'tagWithoutDoor'):
            if i['title'].startswith(m['tag']): return i
        elif number in i['doors']: return i
    return None


def main():
    opt = lambda n, d: int(sys.argv[sys.argv.index(n) + 1]) if n in sys.argv else d
    tool, out = sys.argv[1], sys.argv[2]; os.makedirs(out, exist_ok=True); floors, first, many = opt('--floors', 6), opt('--seed', 1), opt('--buildings', 1)
    dots = opt('--scan', 0); printer = sys.argv[sys.argv.index('--printer') + 1] if '--printer' in sys.argv else None; lost, every, scales = {}, {}, []
    sums = {}; add = lambda k, v: sums.__setitem__(k, sums.get(k, 0) + v); kinds, moves, slow, lines = {}, {}, 0, 0
    for seed in range(first, first + many):
        one, two = f'{out}/{seed} issue A.pdf', f'{out}/{seed} issue B.pdf'; plans, wrong = building(floors, seed); later, changes = revise(plans, seed)
        write(one, [draw(p['bays'], p['doors'], p['name'], p['counts']) for p in plans]); write(two, [draw(p['bays'], p['doors'], p['name'] + ', REV B', p['counts']) for p in later])
        truth = [dict(d.facts(f), mark=d.mark) for f, p in enumerate(plans) for d in p['doors'] if d.drawn]; json.dump(dict(doors=truth, mistakes=wrong, changes=changes), open(f'{out}/{seed} truth.json', 'w'), indent=1)
        if dots:
            # The same floors as pictures, one to a page. `printer` turns a PDF into them.
            subprocess.run([printer, one, f'{out}/{seed} scan', str(dots)], check=True); sheets, took = [], 0
            for f in range(floors):
                # Large pictures are read at a smaller size, so places are turned back into points on the paper by the width of the sheet.
                file, wide = f'{out}/{seed} scan {f + 1}.png', (sum(plans[f]['bays']) + 9000 + 8400) * PT
                def look(*a): text, t, err = ask(tool, 'read', file, '--json', '--fresh', *a); got = json.loads(text); return (got[0] if isinstance(got, list) else got)['sheets'][0], t
                q, t = look(); k = wide / (q['bounds']['maxX'] - q['bounds']['minX'])
                if '--told' in sys.argv: q, t = look('--calibrate', f'0,0,{72 / 25.4 * 100 / k},0,10000')
                took = max(took, t); scales.append(q['scale']['millimetresPerUnit'] / k * PT)
                for d in q['doors']:
                    for e in ('a', 'b'): d['opening'][e] = dict(x=d['opening'][e]['x'] * k, y=d['opening'][e]['y'] * k)
                sheets.append(q)
            slow = max(slow, took); got = dict(sheets=sheets, toSettle=[])
        else:
            text, took, err = ask(tool, 'read', one, '--all', '--json', '--fresh'); slow = max(slow, took)
            if not text: sys.exit(err or 'Lintel said nothing.')
            got = json.loads(text); got = got[0] if isinstance(got, list) else got
        good, missed, false = judge(truth, got['sheets'])
        for d in missed: lost[d['tag']] = lost.get(d['tag'], 0) + 1; '--say' in sys.argv and print('  missed:', seed, d)
        for d in truth: every[d['tag']] = every.get(d['tag'], 0) + 1
        if dots:
            for k, v in good.items(): add(k, v)
            add('doors', len(truth)); add('missed', len(missed)); add('false', len(false)); continue
        for k, v in good.items(): add(k, v)
        add('doors', len(truth)); add('missed', len(missed)); add('false', len(false)); add('issues', len(got['toSettle'])); about = []
        for m in wrong: i = told(m, got['toSettle'], truth); '--say' in sys.argv and i is None and print('  not reported:', seed, m); k = kinds.setdefault(m['kind'], [0, 0]); k[1] += 1; k[0] += i is not None; about.append(id(i))
        # What a person has to read besides the mistakes: notes about single doors that are as they should be.
        plain = ('checked by a person', 'workshop', 'price', 'rates', 'quotation', 'GST', 'height'); add('noise', sum(1 for i in got['toSettle'] if id(i) not in about and not any(w in i['title'] or w in i['detail'] for w in plain)))
        text, took, err = ask(tool, 'compare', one, two, '--all'); rows = [r.split('\t') for r in text.splitlines() if '\t' in r]; slow = max(slow, took); lines += len(rows)
        said = {'rehung': 'Hung the other way', 'widened': 'New size', 'removed': 'Removed', 'moved': 'Moved'}
        for c in changes: k = moves.setdefault(c['kind'], [0, 0]); k[1] += 1
        for kind, words in said.items(): moves.setdefault(kind, [0, 0]); moves[kind][0] += min(sum(1 for r in rows if words in r[0]), sum(1 for c in changes if c['kind'] == kind))
    s = sums; pct = lambda a, b: f'{a} of {b}' + (f' ({100 * a / b:.1f}%)' if b else '')
    print(f"{many} building{'s' if many > 1 else ''} of {floors} floors, {s['doors']} doors. The slowest step took {slow:.1f} s.")
    print(f"  doors found        {pct(s['found'], s['doors'])}, and {s['false']} that aren't doors"); print(f"  type right         {pct(s['kind'], s['found'])}"); print(f"  width within 10 mm {pct(s['width'], s['found'])}"); print(f"  hinge side right   {pct(s['hand'], s['handed'])}"); print(f"  mark right         {pct(s['tag'], s['tagged'])}")
    if lost: print('  missed             ' + ', '.join(f'{k} {v} of {every[k]}' for k, v in sorted(lost.items())))
    if dots: print(f'  scale right        {sum(1 for x in scales if abs(x - 1) < 0.01)} of {len(scales)} sheets'); return
    print('mistakes planted in the drawings, and reported'); [print(f'  {k:26} {pct(*v)}') for k, v in kinds.items()]; print(f"  other things to read besides them: {s['noise']}, or {s['noise'] / (many * floors):.1f} a sheet")
    print('changes in the next issue, and reported'); [print(f'  {k:26} {pct(*v)}') for k, v in moves.items()]; print(f"  lines in the reports: {lines}, for {sum(v[1] for v in moves.values())} changes")


if __name__ == '__main__': main()
