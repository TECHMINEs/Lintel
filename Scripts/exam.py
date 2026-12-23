#!/usr/bin/env python3
"""Marks Lintel's answers on the made-up flats against the plain facts written beside them.

    lintel made flats --limit 300
    python3 Scripts/exam.py flats .build/release/lintel                 a report
    python3 Scripts/exam.py flats new/lintel --against old/lintel       what got better and what got worse, door by door
    python3 Scripts/exam.py flats lintel --pictures 160                 the same flats as pictures, made with `lintel made --ppm 160`
    python3 Scripts/exam.py flats lintel --plotted                      as PDFs at some scale, which it has to work out by itself.
                                                                        Made with `lintel made --plotted`
    python3 Scripts/exam.py flats lintel --scanned 200                  as scans of those, with every word read off the picture.
                                                                        Made with `lintel made --plotted --dpi 200`. Slow: it takes a second a sheet
    python3 Scripts/exam.py flats android/desk/build/read --pictures 160 --jobs 2       the Android engine, on the same pictures
    python3 Scripts/exam.py flats lintel --least 99                     fails if fewer than 99% are found, or any hinge is wrong

It shares no code with Lintel: it only reads what `lintel read --json` prints. A find counts as the door whose middle lies
nearest, within 350 mm, one to one. What is orderable is counted apart from what is merely shown.
"""
import collections, concurrent.futures, itertools, json, math, os, pathlib, subprocess, sys

def answers(tool, files, ppm=None, plots=None):
    """What this program says about each drawing: middle, width, kind, hand, confidence, and whether it would be ordered."""
    unit, base = (1000 / ppm, 0) if ppm else (100, 14000)
    def ask(batch):
        cmd = [tool, 'read', *map(str, batch), '--json'] + ([] if plots else ['--calibrate', f'0,0,{ppm * 10},0,10000', '--no-words'] if ppm else ['--calibrate', '0,-1,100,-1,10000'])
        r = subprocess.run(cmd + ['--fresh'], capture_output=True, text=True)
        if r.returncode and 'sheets' not in r.stdout:      # Lintel 1.0 took one file at a time and wrote it differently
            return [json.loads(subprocess.run([tool, 'read', str(f), '--json'], capture_output=True, text=True).stdout or '{}') for f in batch]
        d = json.loads(r.stdout)
        return d if isinstance(d, list) else [d]
    size = 20
    with concurrent.futures.ThreadPoolExecutor(int(sys.argv[sys.argv.index('--jobs') + 1]) if '--jobs' in sys.argv else max(2, (os.cpu_count() or 4) - 2)) as pool:
        told = list(itertools.chain(*pool.map(ask, [files[i:i + size] for i in range(0, len(files), size)])))
    out = []
    for i, d in enumerate(told):
        doors = []
        place = lambda m: complex(m.real * unit, m.imag * unit + base)
        if plots:
            mm, zero = plots[i]['millimetresPerPoint'], complex(plots[i]['corner']['x'], plots[i]['corner']['y'])
            place = lambda m, mm=mm, zero=zero: (m - zero) * mm
            s = d['sheets'][0]['scale']; plots[i]['told'] = None if 'no scale' in s['because'].lower() else s['millimetresPerUnit'] / mm - 1; plots[i]['trusted'] = s['isTrusted']; plots[i]['because'] = s['because']
        for o in (d['sheets'][0]['doors'] if 'sheets' in d else d.get('doors', [])):
            g = o if 'opening' in o else o['door']
            # Lintel 1.0 couldn't be told the scale, so its sizes are put right by how far its own guess was out.
            k = 1 if 'sheets' in d else unit / d['scale']['millimetresPerUnit']
            a, b = (complex(g['opening'][e]['x'], g['opening'][e]['y']) for e in 'ab')
            leaves = sorted(g['leaves'], key=lambda l: -math.hypot(l['hinge']['x'] - l['latch']['x'], l['hinge']['y'] - l['latch']['y']))
            hand = None
            if leaves and g['kind'] in ('single', 'unequal') and not g.get('doubleAction'):
                h, c, t = (complex(leaves[0][e]['x'], leaves[0][e]['y']) for e in ('hinge', 'latch', 'tip'))
                hand = 'anticlockwise' if ((t - h).conjugate() * (c - h)).imag > 0 else 'clockwise'
                if o.get('hand') is None and 'sheets' in d: hand = None
            mid = (a + b) / 2
            doors.append(dict(at=place(mid), width=o.get('measuredWidth', o.get('drawnWidth')) * k, kind=g['kind'], hand=hand,
                              sure=g['confidence'], ordered=not o.get('leftOut') if 'sheets' in d else g['confidence'] >= 0.75))
        out.append(doors)
    return out

def match(doors, facts):
    pairs = sorted((abs(d['at'] - f['at']), i, j) for i, d in enumerate(doors) for j, f in enumerate(facts) if abs(d['at'] - f['at']) < 350)
    a, b = {}, {}
    for gap, i, j in pairs:
        if i not in a and j not in b: a[i] = j; b[j] = i
    return a, b

def pct(a, b): return f'{100 * a / b:5.1f}%' if b else '    –'

def scales(plots, files):
    """Whether the scale was right, by what was written on the sheet. Being wrong is no harm while it says that it isn't sure."""
    says = lambda p: ('sizes' if p['sizes'] != 'none' else '') + (' and ' if p['sizes'] != 'none' and p.get('note') else '') + ((f"a note, printed at {p['shrunk']:.0%}" if p['shrunk'] != 1 else 'a note') if p.get('note') else '') or 'nothing'
    rows = collections.defaultdict(collections.Counter)
    for p, f in zip(plots, files):
        how = 'none' if p['told'] is None else ('right' if abs(p['told']) < 0.01 else 'wrong') + (', sure' if p['trusted'] else '')
        rows[says(p)][how] += 1
        if '--list' in sys.argv and how != 'right, sure': print('scale', f.stem, says(p), how, None if p['told'] is None else f"{p['told']:+.1%}", p['because'])
    cols = ['right, sure', 'right', 'wrong', 'none', 'wrong, sure']
    print('written on the sheet         ' + ''.join(f'{c:>13}' for c in cols))
    for k in sorted(rows, key=lambda k: -sum(rows[k].values())): print(f'{k:29}' + ''.join(f'{rows[k][c] or "":>13}' for c in cols))
    print()

def self_test():
    """The marking itself, on answers known beforehand."""
    f = lambda x: dict(at=complex(x, 0)); g = f
    assert match([], []) == ({}, {})
    assert match([g(0), g(20)], [f(5)]) == ({0: 0}, {0: 0})                        # found twice: one is extra
    assert match([g(0), g(500)], [f(480), f(30)]) == ({1: 0, 0: 1}, {0: 1, 1: 0})  # neighbours don't swap
    assert match([g(0)], [f(400)]) == ({}, {})                                     # too far away: a miss and an extra
    assert match([g(100)], [f(0), f(150)]) == ({0: 1}, {1: 0})                     # the nearer one

def main():
    self_test()
    folder, tool = pathlib.Path(sys.argv[1]), sys.argv[2]
    files = sorted(folder.glob('*.svg'))
    if not files: sys.exit(f'There are no drawings in {folder}. Make some with: lintel made {folder}')
    facts, style, plots = [], [], []
    for p in files:
        d = json.loads(p.with_suffix('.json').read_text())
        style.append(d['style']); plots.append(d.get('plot'))
        for f in d['doors']: f.setdefault('closing', None); f['at'] = complex((f['a']['x'] + f['b']['x']) / 2, (f['a']['y'] + f['b']['y']) / 2)
        facts.append(d['doors'])
    option = lambda n: sys.argv[sys.argv.index(n) + 1] if n in sys.argv else None
    ppm = float(option('--pictures')) if option('--pictures') else None
    if ppm: files = [p.with_suffix('.png') for p in files]
    if '--plotted' in sys.argv: files = [p.with_suffix('.pdf') for p in files]
    elif option('--scanned'):
        files, k = [p.with_suffix('.png') for p in files], float(option('--scanned')) / 72
        for p in plots: p['millimetresPerPoint'] /= k; p['corner']['x'] *= k; p['corner']['y'] *= k
    else: plots = None
    told = answers(tool, files, ppm, plots)
    if option('--against'): return compare(told, answers(option('--against'), files, ppm), facts, files)
    if plots: scales(plots, files)

    seen, kinds, errors, hands = collections.Counter(), collections.defaultdict(collections.Counter), collections.defaultdict(list), collections.Counter()
    missed, bands, exact, over, under, extras = collections.Counter(), collections.defaultdict(collections.Counter), 0, 0, 0, collections.Counter()
    for doors, real, s, p in zip(told, facts, style, files):
        a, b = match(doors, real)
        orderable = [f for f in real if f['kind'] != 'lift']
        right = sum(1 for i, j in a.items() if doors[i]['ordered'] and real[j]['kind'] != 'lift'); given = sum(d['ordered'] for d in doors)
        exact += right == given == len(orderable); over += given - right; under += len(orderable) - right
        for i, d in enumerate(doors):
            bands[min(9, int(d['sure'] * 10))]['right' if i in a and (real[a[i]]['kind'] != 'lift' or d['kind'] == 'lift') else 'wrong'] += 1
            if i not in a:
                extras[d['kind'], 'ordered' if d['ordered'] else 'shown'] += 1
                if '--list' in sys.argv: print('no door', p.stem, d['kind'], f"{d['at'].real:.0f},{d['at'].imag:.0f}", 'width', d['width'], 'sure', round(d['sure'], 2), s)
        for j, f in enumerate(real):
            kinds[f['kind']][doors[b[j]]['kind'] if j in b else 'missed'] += 1
            if j not in b: missed[f['kind'], s] += 1; continue
            d = doors[b[j]]
            if d['width']: errors[s].append(d['width'] - f['width'])
            if f['closing']: hands['right' if d['hand'] == f['closing'] else 'none' if d['hand'] is None else 'wrong'] += 1
            if '--list' in sys.argv and (f['closing'] and d['hand'] != f['closing'] or abs(d['width'] - f['width']) > 60): print(p.stem, f['kind'], f['at'], 'width', d['width'], 'for', f['width'], d['hand'], 'for', f['closing'])
        if '--list' in sys.argv:
            for j, f in enumerate(real):
                if j not in b: print('missed', p.stem, f['kind'], f"{f['at'].real:.0f},{f['at'].imag:.0f}", s)

    names = ['single', 'double', 'unequal', 'sliding', 'lift']
    print(f"{len(files)} drawings of {len({p.stem[:4] for p in files})} made-up buildings, {sum(map(len, facts))} doors\n")
    print('what it is  ' + ''.join(f'{n:>9}' for n in names + ['missed']) + '     found')
    for k in names:
        c = kinds[k]; n = sum(c.values())
        print(f'{k:12}' + ''.join(f'{c[x] or "":>9}' for x in names + ['missed']) + f'   {pct(n - c["missed"], n)} of {n}')
    print('not a door  ' + ''.join(f'{(extras[k, "ordered"] + extras[k, "shown"]) or "":>9}' for k in names) + f'     {sum(v for (k, o), v in extras.items() if o == "ordered")} of them would be ordered')
    print(f"\norders exactly right, no door over or short: {exact} of {len(files)}; {over} doors too many and {under} too few in all")
    n = hands['right'] + hands['wrong']
    print(f"hinge side right: {pct(hands['right'], n)} of {n} found doors that have one; no answer for {hands['none']}")
    e = sorted(itertools.chain(*errors.values())); m = sorted(map(abs, e))
    if e:
        at = lambda l, q: l[min(len(l) - 1, int(q * len(l)))]
        print(f"width, against the gap between the walls: middle error {at(e, .5):+.0f} mm; 9 in 10 within {at(m, .9):.0f}, 19 in 20 within {at(m, .95):.0f}; "
              + ', '.join(f'{pct(sum(x <= t for x in m), len(m)).strip()} within {t}' for t in (10, 25, 50, 100)))
    print('\nhow sure      right   wrong')
    for k in sorted(bands, reverse=True): print(f"{k * 10:3d}–{k * 10 + 10}%   {bands[k]['right']:7} {bands[k]['wrong']:7}")
    worst = [(sum(abs(x) > 10 for x in l) / len(l), s, l) for s, l in errors.items() if l]
    if any(w[0] > 0.1 for w in worst): print('\ndrafting styles whose widths come out more than 10 mm wrong'); [print(f'  {pct(w, 1)} {s}, middle {sorted(l)[len(l) // 2]:+.0f} mm') for w, s, l in sorted(worst, reverse=True)[:8] if w > 0.1]
    if missed: print('\nmissed most'); [print(f'  {n:4} {k}, {s}') for (k, s), n in missed.most_common(8)]
    if option('--least'):
        found, false = 100 * (1 - sum(missed.values()) / sum(map(len, facts))), sum(v for (k, o), v in extras.items() if o == 'ordered')
        if found < float(option('--least')) or hands['wrong'] or false > len(files) / 100: sys.exit(f'\nNot good enough: {found:.1f}% found, {hands["wrong"]} hinges wrong, {false} doors ordered that are not there')
        print('\nGood enough')

def compare(new, old, facts, files):
    better, worse, same = [], [], 0
    for n, o, real, p in zip(new, old, facts, files):
        (na, nb), (oa, ob) = match(n, real), match(o, real)
        def good(doors, b, j, f):
            if j not in b: return 'missed'
            d = doors[b[j]]
            faults = [w for w, bad in [('kind', d['kind'] != f['kind']), ('hand', f['closing'] and d['hand'] and d['hand'] != f['closing']), ('width', d['width'] and abs(d['width'] - f['width']) > 25), ('left out', not d['ordered'] and f['kind'] != 'lift')] if bad]
            return ' and '.join(faults)
        for j, f in enumerate(real):
            x, y = good(n, nb, j, f), good(o, ob, j, f)
            if x == y: same += 1
            else: (worse if x and not y else better if y and not x else worse if len(x) > len(y) else better).append(f"{p.stem} {f['kind']} at {f['at'].real:.0f},{f['at'].imag:.0f}: {y or 'right'} → {x or 'right'}")
        for list_, doors, a in ((worse, n, na), (better, o, oa)):
            other = o if doors is n else n
            for i, d in enumerate(doors):
                if i not in a and d['ordered'] and not any(e['ordered'] and abs(e['at'] - d['at']) < 350 for e in other): list_.append(f"{p.stem} a {d['kind']} at {d['at'].real:.0f},{d['at'].imag:.0f} that isn't there")
    print(f'{same} doors the same, {len(better)} better, {len(worse)} worse')
    for name, l in (('better', better), ('worse', worse)): [print(f'  {name}: {x}') for x in l[:15]]
    sys.exit(1 if worse else 0)

if __name__ == '__main__': main()
