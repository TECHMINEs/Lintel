"""Draws the sample flat that ships with Lintel, as a PDF and as a DXF.

The plan is original. It carries five deliberate mistakes, which the tests expect Lintel to find:
  1. one D2 is drawn 800 wide although the schedule says 900
  2. the schedule asks for three D3, and the plan shows two
  3. tag D5 has no door beside it
  4. the main door and the study door hit each other
  5. one door has no tag

Usage: python3 Scripts/make_sample.py <output folder>   (needs reportlab)
"""
import math
import sys
from pathlib import Path

W, H = 13200, 10200          # overall size in millimetres
OUT, IN = 230, 115           # wall thicknesses

# Walls: x1, y1, x2, y2 along the centre line, thickness, then openings as (from, to) along the wall.
WALLS = [
    (0, 0, W, 0, OUT, [(6300, 7350), (1200, 3600), (9400, 11200)]),
    (0, H, W, H, OUT, [(900, 2400), (4000, 4600), (6000, 7800), (9300, 10800), (12000, 12600)]),
    (0, 0, 0, H, OUT, [(900, 3300), (6600, 8400)]),
    (W, 0, W, H, OUT, [(1200, 3000), (5700, 7200)]),
    (7800, 0, 7800, 4200, IN, [(330, 1230)]),
    (7800, 4200, W, 4200, IN, [(8200, 9100)]),
    (0, 5400, W, 5400, IN, [(2150, 3050), (4050, 4800), (5500, 6300), (9000, 9900)]),
    (3400, 5400, 3400, H, IN, []),
    (5200, 5400, 5200, H, IN, []),
    (8700, 5400, 8700, H, IN, []),
    (11300, 7700, 11300, H, IN, [(8000, 8750)]),
    (11300, 7700, W, 7700, IN, []),
    (6000, 2700, 6000, 4200, IN, []),
    (6000, 4200, 6300, 4200, IN, []),
    (7500, 4200, 7800, 4200, IN, []),
]

# Doors: hinge, latch, side (+1 opens to the left of hinge→latch), tag, where the tag sits.
SINGLES = [
    ((7350, 0), (6300, 0), -1, "D1", (6050, 560)),
    ((7800, 1230), (7800, 330), -1, "D2", (8250, 800)),          # opens into the foyer: hits D1
    ((8200, 4200), (9100, 4200), -1, "D2", (9500, 3800)),
    ((5500, 5400), (6300, 5400), 1, "D2", (6700, 5800)),         # drawn 800, scheduled 900
    ((9900, 5400), (9000, 5400), -1, "D2", (10300, 5850)),
    ((4800, 5400), (4050, 5400), -1, "D3", (4400, 6450)),
    ((11300, 8750), (11300, 8000), 1, "D3", (10880, 8380)),
    ((3050, 5400), (2150, 5400), -1, None, None),                # no tag
]
DOUBLES = [((6300, 4200), (7500, 4200), 1, "D4", (6900, 5080))]
SLIDERS = [((0, 900), (0, 3300), "SD1", (700, 2100))]
ORPHAN = ("D5", (3850, 8900))

WINDOWS = [  # centre line, tag
    ((1200, 0), (3600, 0), "W1"), ((9400, 0), (11200, 0), "W1"), ((900, H), (2400, H), "W2"), ((4000, H), (4600, H), "V1"),
    ((6000, H), (7800, H), "W1"), ((9300, H), (10800, H), "W2"), ((12000, H), (12600, H), "V1"), ((0, 6600), (0, 8400), "W1"),
    ((W, 1200), (W, 3000), "W1"), ((W, 5700), (W, 7200), "W2"),
]
ROOMS = [
    ("LIVING / DINING", "20'-0\" x 13'-9\"", 2700, 4300), ("FOYER", "", 6900, 2500), ("STUDY", "17'-6\" x 13'-6\"", 10700, 2550), ("KITCHEN", "10'-9\" x 15'-6\"", 2050, 8250),
    ("TOILET 1", "", 4300, 7900), ("BEDROOM 2", "11'-3\" x 15'-6\"", 6950, 6850), ("MASTER BEDROOM", "14'-6\" x 15'-6\"", 10350, 7000),
    ("TOILET 2", "", 12300, 9080), ("LOBBY", "", 8900, 4800),
]
SCHEDULE = [("D1", 1050, 2100, 1, "MAIN DOOR, TEAK"), ("D2", 900, 2100, 4, "FLUSH, VENEER"), ("D3", 750, 2100, 3, "FLUSH, LAMINATE"),
            ("D4", 1200, 2100, 1, "GLAZED PAIR"), ("D5", 900, 2100, 1, "FLUSH, LAMINATE"), ("SD1", 2400, 2400, 1, "ALUMINIUM SLIDER")]


def feet(mm):
    halves = round(mm / 25.4 * 2)
    f, h = divmod(halves, 24)
    return f"{f}'-{h // 2}{'½' if h % 2 else ''}\""


class Sheet:
    """Collects lines, arcs and words in millimetres; writers below turn them into files."""

    def __init__(self):
        self.items = []

    def line(self, a, b, layer="A-WALL", w=0.25):
        self.items.append(("line", a, b, layer, w))

    def poly(self, pts, layer, w=0.25, fill=None):
        self.items.append(("poly", pts, layer, w, fill))

    def arc(self, c, r, a0, a1, layer, w=0.18):
        self.items.append(("arc", c, r, a0, a1, layer, w))

    def text(self, s, p, h, layer="A-TEXT", angle=0, bold=False):
        self.items.append(("text", s, p, h, layer, angle, bold))

    def rect(self, x0, y0, x1, y1, layer, w=0.18, fill=None):
        self.poly([(x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0)], layer, w, fill)


def walls(s):
    for x1, y1, x2, y2, t, gaps in WALLS:
        horizontal = y1 == y2
        lo, hi = (min(x1, x2), max(x1, x2)) if horizontal else (min(y1, y2), max(y1, y2))
        ext = t / 2 if t == OUT else -OUT / 2 if (lo == 0 and hi in (W, H)) else 0
        edges = [lo - ext] + [g for gap in sorted(gaps) for g in gap] + [hi + ext]
        for a, b in zip(edges[::2], edges[1::2]):
            if horizontal:
                s.rect(a, y1 - t / 2, b, y1 + t / 2, "A-WALL", 0.5, "wall")
            else:
                s.rect(x1 - t / 2, a, x1 + t / 2, b, "A-WALL", 0.5, "wall")


def single(s, hinge, latch, side, thick=40):
    hx, hy = hinge
    dx, dy = latch[0] - hx, latch[1] - hy
    r = math.hypot(dx, dy)
    ux, uy = dx / r, dy / r
    nx, ny = -uy * side, ux * side
    tip = (hx + nx * r, hy + ny * r)
    s.poly([hinge, tip, (tip[0] + ux * thick, tip[1] + uy * thick), (hx + ux * thick, hy + uy * thick), hinge], "A-DOOR", 0.35)
    a, b = math.degrees(math.atan2(uy, ux)), math.degrees(math.atan2(ny, nx))
    if side < 0:
        a, b = b, a
    while b < a:
        b += 360
    s.arc(hinge, r, a, b, "A-DOOR")


def tag(s, name, p):
    r = 250
    s.poly([(p[0] + r * math.cos(math.radians(60 * k)), p[1] + r * math.sin(math.radians(60 * k)) * 0.86) for k in range(7)], "A-TAGS", 0.18)
    s.text(name, p, 170, "A-TAGS", bold=True)


def furniture(s):
    L = "A-FURN"
    # sofa, rug, dining table
    s.rect(1300, 350, 3500, 1150, L); s.rect(1300, 350, 3500, 560, L); s.line((2400, 560), (2400, 1150), L)
    s.rect(1650, 1500, 3150, 2050, L)
    s.rect(3900, 1500, 5300, 3300, L)
    for y in (1750, 2350, 2950):
        s.rect(3480, y - 200, 3860, y + 200, L); s.rect(5340, y - 200, 5720, y + 200, L)
    # beds
    for x, y in ((6100, 7550), (9100, 7550)):
        y0 = y + 500
        s.rect(x, y0, x + 1700, y0 + 1900, L); s.rect(x + 120, y0 + 1450, x + 780, y0 + 1820, L); s.rect(x + 920, y0 + 1450, x + 1580, y0 + 1820, L)
        s.line((x, y0 + 1300), (x + 1700, y0 + 1300), L)
    # study desk and chair
    s.rect(9500, 350, 11300, 1000, L); s.arc((10400, 1300), 260, 180, 360, L); s.line((10140, 1300), (10660, 1300), L)
    # kitchen counter, hob, sink
    s.poly([(120, 6500), (720, 6500), (720, 9480), (3340, 9480)], L); s.rect(180, 7100, 620, 7800, L)
    for cy in (7280, 7620):
        s.arc((400, cy), 110, 0, 360, L)
    s.rect(1300, 9560, 2100, 9990, L); s.arc((1700, 9770), 40, 0, 360, L)
    # toilets
    for x, y in ((3900, 9500), (11700, 9500)):
        s.rect(x, y + 330, x + 420, y + 560, L); s.arc((x + 210, y + 100), 190, 180, 360, L)
        s.line((x + 20, y + 100), (x + 20, y + 330), L); s.line((x + 400, y + 100), (x + 400, y + 330), L)
        s.arc((x + 900, y + 420), 170, 0, 360, L)
    # shower screen, a curved line that is not a door
    s.arc((12950, 7900), 620, 95, 175, L)
    # stairs beyond the lobby
    for k in range(7):
        s.line((10600 + k * 280, 4260), (10600 + k * 280, 5340), "A-STAIR")
    s.line((10600, 4800), (12400, 4800), "A-STAIR")


def dimension(s, a, b, off, vertical=False):
    L = "A-DIMS"
    if vertical:
        s.line((off, a), (off, b), L, 0.13)
        for y in (a, b):
            s.line((off - 160, y), (off + 160, y), L, 0.13); s.line((off - 60, y - 60), (off + 60, y + 60), L, 0.25)
        s.text(feet(b - a), (off - 130, (a + b) / 2), 150, L, 90)
    else:
        s.line((a, off), (b, off), L, 0.13)
        for x in (a, b):
            s.line((x, off - 160), (x, off + 160), L, 0.13); s.line((x - 60, off - 60), (x + 60, off + 60), L, 0.25)
        s.text(feet(b - a), ((a + b) / 2, off + 130), 150, L)


def earlier():
    """The sheet as first issued: four doors differ from the current one."""
    singles = list(SINGLES)
    singles[2] = ((9100, 4200), (8200, 4200), 1, "D2", (9500, 3800))        # study door hinged on the other side
    singles[3] = ((5500, 5400), (6400, 5400), 1, "D2", (6750, 5850))        # was 900 wide, now 800
    singles[7] = ((3050, 5400), (2150, 5400), -1, "D2", (1700, 5850))       # had its tag
    singles.append(((6000, 3800), (6000, 2950), -1, "D6", (5300, 3350)))    # since removed
    gaps = [w[:5] + ([(5500, 6400) if g == (5500, 6300) else g for g in w[5]] if w[:4] == (0, 5400, W, 5400) else [(2950, 3800)] if w[:4] == (6000, 2700, 6000, 4200) else w[5],) for w in WALLS]
    return singles, gaps


def build(rev="A"):
    s = Sheet()
    walls(s)
    for a, b, name in WINDOWS:
        horizontal = a[1] == b[1]
        for o in (-OUT / 2, -25, 25, OUT / 2):
            d = (0, o) if horizontal else (o, 0)
            s.line((a[0] + d[0], a[1] + d[1]), (b[0] + d[0], b[1] + d[1]), "A-GLAZ", 0.18)
        m = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        shift = (0, -330 if m[1] == 0 else 330) if horizontal else (-330 if m[0] == 0 else 330, 0)
        s.text(name, (m[0] + shift[0], m[1] + shift[1]), 150, "A-TAGS")
    for hinge, latch, side, name, at in SINGLES:
        single(s, hinge, latch, side)
        if name:
            tag(s, name, at)
    for a, b, side, name, at in DOUBLES:
        m = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        single(s, a, m, side); single(s, b, m, -side)
        tag(s, name, at)
    for a, b, name, at in SLIDERS:
        mid = (a[1] + b[1]) / 2
        s.rect(-50, a[1], 0, mid + 60, "A-DOOR", 0.3); s.rect(0, mid - 60, 50, b[1], "A-DOOR", 0.3)
        for x in (-OUT / 2, OUT / 2):
            s.line((x, a[1]), (x, b[1]), "A-DOOR", 0.13)
        tag(s, name, at)
    tag(s, *ORPHAN)
    furniture(s)
    for name, size, x, y in ROOMS:
        s.text(name, (x, y), 210, "A-TEXT", bold=True)
        if size:
            s.text(size, (x, y - 300), 140)
    for a, b in ((0, 6000), (6000, 7800), (7800, W)):
        dimension(s, a, b, -900)
    dimension(s, 0, W, -1500)
    for a, b in ((0, 3400), (3400, 5200), (5200, 8700), (8700, 11300), (11300, W)):
        dimension(s, a, b, H + 800)
    for a, b in ((0, 4200), (4200, 5400), (5400, H)):
        dimension(s, a, b, -900, True)
    dimension(s, 0, H, -1500, True)

    # schedule
    x0, y0, row = 14150, 9900, 520
    s.text("DOOR SCHEDULE", (x0 + 2100, y0 + 420), 240, bold=True)
    columns = [0, 650, 1800, 2350, 4150]
    for k in range(len(SCHEDULE) + 2):
        s.line((x0, y0 - k * row), (x0 + columns[-1], y0 - k * row), "A-TABLE", 0.18)
    for c in columns:
        s.line((x0 + c, y0), (x0 + c, y0 - row * (len(SCHEDULE) + 1)), "A-TABLE", 0.18)
    for k, cells in enumerate([("TAG", "SIZE", "NOS", "TYPE")] + [(t, f"{w} x {h}", str(q), n) for t, w, h, q, n in SCHEDULE]):
        for c, words in enumerate(cells):
            s.text(words, (x0 + (columns[c] + columns[c + 1]) / 2, y0 - (k + 0.5) * row), 120, bold=k == 0)
    # title block
    s.rect(14150, -1500, 18300, 400, "A-TABLE", 0.35)
    s.line((14150, -500), (18300, -500), "A-TABLE", 0.18)
    s.text("THREE BEDROOM FLAT", (16225, 60), 230, bold=True)
    s.text("SAMPLE DRAWING FOR LINTEL", (16225, -290), 130)
    s.text("GROUND FLOOR PLAN", (15350, -850), 140); s.text(f"REV {rev}", (17800, -850), 140)
    s.text("SCALE 1:50", (15010, -1200), 140); s.text("CHECK ALL SIZES ON SITE", (17210, -1200), 105)
    return s


def write_pdf(s, path):
    from reportlab.lib.pagesizes import A3, landscape
    from reportlab.pdfgen import canvas

    mm = 72 / 25.4
    k = mm / 50                                    # 1:50
    size = landscape(A3)
    c = canvas.Canvas(str(path), pagesize=size, invariant=1)
    c.setTitle("Three bedroom flat, ground floor")
    ox = (size[0] - (18300 + 1750) * k) / 2 + 1750 * k
    oy = (size[1] - (H + 1500 + 1500) * k) / 2 + 1500 * k
    c.rect(14, 14, size[0] - 28, size[1] - 28)

    def at(p):
        return ox + p[0] * k, oy + p[1] * k

    c.setLineCap(0)
    for it in s.items:
        kind = it[0]
        if kind == "line":
            c.setLineWidth(it[4] * mm); c.line(*at(it[1]), *at(it[2]))
        elif kind == "poly":
            c.setLineWidth(it[3] * mm)
            p = c.beginPath(); p.moveTo(*at(it[1][0]))
            for q in it[1][1:]:
                p.lineTo(*at(q))
            if it[4]:
                c.setFillGray(0.82)
            c.drawPath(p, stroke=1, fill=1 if it[4] else 0)
        elif kind == "arc":
            c.setLineWidth(it[6] * mm)
            x, y = at(it[1]); r = it[2] * k
            p = c.beginPath(); p.arc(x - r, y - r, x + r, y + r, it[3], it[4] - it[3])
            c.drawPath(p, stroke=1, fill=0)
        else:
            _, words, p, h, _, angle, bold = it
            c.saveState(); c.translate(*at(p)); c.rotate(angle); c.setFillGray(0)
            c.setFont("Helvetica-Bold" if bold else "Helvetica", h * k / 0.72)
            c.drawCentredString(0, -h * k / 2, words); c.restoreState()
    c.save()


def write_dxf(s, path):
    out = ["0", "SECTION", "2", "HEADER", "9", "$INSUNITS", "70", "4", "0", "ENDSEC", "0", "SECTION", "2", "ENTITIES"]

    def add(kind, layer, *pairs):
        out.extend(["0", kind, "8", layer])
        for code, v in pairs:
            out.extend([str(code), f"{v:.4f}" if isinstance(v, float) else str(v)])

    for it in s.items:
        kind = it[0]
        if kind == "line":
            add("LINE", it[3], (10, float(it[1][0])), (20, float(it[1][1])), (11, float(it[2][0])), (21, float(it[2][1])))
        elif kind == "poly":
            pts = it[1]
            closed = pts[0] == pts[-1]
            pts = pts[:-1] if closed else pts
            add("LWPOLYLINE", it[2], (90, len(pts)), (70, int(closed)), *[(c, float(v)) for q in pts for c, v in ((10, q[0]), (20, q[1]))])
        elif kind == "arc":
            whole = it[4] - it[3] >= 360
            ends = [] if whole else [(50, float(it[3] % 360)), (51, float(it[4] % 360))]
            add("CIRCLE" if whole else "ARC", it[5], (10, float(it[1][0])), (20, float(it[1][1])), (40, float(it[2])), *ends)
        else:
            _, words, p, h, layer, angle, _ = it
            add("MTEXT", layer, (10, float(p[0])), (20, float(p[1])), (40, float(h)), (71, 5), (1, words), (50, float(angle)))
    out += ["0", "ENDSEC", "0", "EOF"]
    Path(path).write_text("\n".join(out) + "\n", encoding="utf-8")


if __name__ == "__main__":
    folder = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    folder.mkdir(parents=True, exist_ok=True)
    sheet = build("B")
    write_pdf(sheet, folder / "Sample flat.pdf")
    write_dxf(sheet, folder / "Sample flat.dxf")
    SINGLES[:], WALLS[:] = earlier()
    write_pdf(build("A"), folder / "Sample flat, earlier issue.pdf")
    print("Wrote the sample to", folder)
