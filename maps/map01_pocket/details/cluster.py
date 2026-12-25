"""A cluster of homes round a residents' stair: the stair hexagon in the middle (stair hall on the street side, one flat on
the other), five hexagons of two flats each round it, and the residents' hallway in the seams between them. Drawn with
the same furniture and door rules as the tile-variation sheet; every hexagon is laid out on its own, the hallway is one
shape for the whole cluster and each hexagon gets its part of it."""
import sys, math, json
sys.path.insert(0, '/home/claude/blk/dorm')
import matrix as M
import cairocffi as cairo
from kit import Panel, V, edge, hexc
from shapely.geometry import Polygon, LineString, Point
from shapely.ops import unary_union, linemerge
from shapely import affinity
from chamfer import chamfer_corr

R = M.R; AP = R * math.sqrt(3) / 2; HW = 1.4
OUT = sys.argv[1] if len(sys.argv) > 1 else '/home/claude/blk/residents cluster.png'
spec = [t for t in M.TYPES if t[0] == 'living_hall'][0][2]

def gV(c, t): v = V(t); return (c[0] + v[0], c[1] + v[1])
def hexpoly(c): return Polygon([gV(c, t) for t in range(6)])
centre = (0.0, 0.0)
nb = {a: (2 * AP * math.cos(math.radians(a)), 2 * AP * math.sin(math.radians(a))) for a in (60, 120, 180, 240, 300)}
street_c = (2 * AP, 0.0)                                    # east: the street the stair hall opens onto

# the hallway's centre lines: round the stair hexagon's seams (not its street side), and out along the seam between each
# pair of neighbours far enough for the flats beside it to have a door on it
ring = LineString([gV(centre, t) for t in range(6)])       # V0 .. V5: edges 0..4
radials = [LineString([gV(centre, t), (gV(centre, t)[0] * 1.62, gV(centre, t)[1] * 1.62)]) for t in (1, 2, 3, 4)]
lines = linemerge(unary_union([ring] + radials))
CORR = lines.buffer(HW / 2, cap_style=2, join_style=2)
CORR = CORR.buffer(0.9, join_style=2).buffer(-0.9, join_style=2)

def local(geom, c): return affinity.translate(geom, -c[0], -c[1])

hexes = []
# the stair hexagon: the residents' stair at the centre, the hall the street half (tiles 4, 5, 0), one flat (1, 2, 3)
pub = [x for x in M.VARIANTS if x[0] == 'public'][0][2]
v0 = M.hallify('public', pub)
v0['doors'] = [(M.edge_pt(5, 0.5), 0.0, 5)]               # the hall's street door, onto the street to the east
hexes.append(('stair', centre, v0))
# the neighbours: two flats each, split along the diameter that leaves both flats on the hallway
cl = lines
for a, c in nb.items():
    served = [cl.distance(Point(((gV(c, t)[0] + gV(c, t + 1)[0]) / 2, (gV(c, t)[1] + gV(c, t + 1)[1]) / 2))) < 0.05 for t in range(6)]
    best = max(range(3), key=lambda d: (min(sum(served[(d + i) % 6] for i in range(3)), sum(served[(d + 3 + i) % 6] for i in range(3))), -d))
    units = [tuple((best + i) % 6 for i in range(3)), tuple((best + 3 + i) % 6 for i in range(3))]
    v = dict(units=units, street=(), core=None, wet=[(best + 1) % 6, (best + 4) % 6], doors=[], party_spokes=(best, (best + 3) % 6))
    hexes.append((a, c, v))
# every hexagon gets its part of the hallway, with the spikes cut off against its rooms
for name, c, v in hexes:
    corr = local(CORR, c).intersection(M.HEXP).buffer(0)
    rooms = [unary_union([M.tri(t) for t in u]) for u in v['units']]
    corr, _ = chamfer_corr(corr, rooms)
    v.update(corr=corr, corr_full=corr, corr_given=True, hdoor_mid=(name != 'stair'))

S = 30.0; PAD = 70
xs = [c[0] for _, c, _ in hexes] + [street_c[0]]; ys = [c[1] for _, c, _ in hexes]
X0, X1 = min(xs) - R - 1, max(xs) + R + 1; Y0, Y1 = min(ys) - R - 1, max(ys) + R + 1
LEG = 640
W = int((X1 - X0) * S + 2 * PAD + LEG); H = int((Y1 - Y0) * S + 2 * PAD + 120)
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H); ctx = cairo.Context(surf); ctx.set_source_rgb(1, 1, 1); ctx.paint()
ctx.set_source_rgb(*hexc('#2d2b28')); ctx.rectangle(0, 0, W, 104); ctx.fill()
ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(36); ctx.set_source_rgb(1, 1, 1); ctx.move_to(36, 50)
ctx.show_text('A cluster of homes round a residents\u2019 stair')
ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(19); ctx.set_source_rgb(*hexc('#e6e1d6')); ctx.move_to(36, 84)
ctx.show_text('one floor: the stair hexagon in the middle, five hexagons of two flats round it, the residents\u2019 hallway in the seams between them')
OX, OY = PAD - X0 * S, 104 + PAD + Y1 * S
def P(q): return (OX + q[0] * S, OY - q[1] * S)
# the street
ctx.new_path(); [ctx.line_to(*P(q)) for q in hexpoly(street_c).exterior.coords]; ctx.close_path()
ctx.set_source_rgb(*hexc('#cac6bd')); ctx.fill()
ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(20); ctx.set_source_rgb(*hexc('#55524b'))
x, y = P(street_c); e = ctx.text_extents('STREET'); ctx.move_to(x - e[2] / 2, y); ctx.show_text('STREET')
cap_tot = {}; flats = 0
for name, c, v in hexes:
    p = Panel(ctx, OX + c[0] * S, OY - c[1] * S, S)
    cap, area = M.draw_floor(p, v, spec, 'public' if name == 'stair' else 'whole', 'single')
    for k, n in cap.items(): cap_tot[k] = cap_tot.get(k, 0) + n
    flats += len(v['units'])
# the hallway's own street end is the stair hall; mark the doors that matter
def callout(pt, txt, lx, ly, col='#7a2a19'):
    x, y = P(pt); ctx.move_to(x, y); ctx.line_to(lx, ly); ctx.set_source_rgb(*hexc(col)); ctx.set_line_width(1.5); ctx.stroke()
    ctx.arc(x, y, 4, 0, 2 * math.pi); ctx.fill()
    ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(17)
    for i, ln in enumerate(txt.split('\n')): ctx.move_to(lx + 8, ly + 6 + 21 * i); ctx.show_text(ln)
RX = int((X1 - X0) * S + 2 * PAD) + 10
callout((0.0, 0.0), 'residents\u2019 stair, every floor', RX, 215)
callout((3.2, -2.4), 'stair hall: open to the hallway,\nits street door east', RX, 265)
callout(M.edge_pt(5, 0.5), 'the residents\u2019 street door', RX, 340, '#2e7d4f')
callout((2.81 + 0.0, -4.875 - 0.0), 'hallway, 1.4 m, in the seam\nbetween two hexagons', RX, 420)
callout((0.0, 6.5 * 1.62 - 0.3), 'dead end: the hallway stops once the\nflats either side have their doors', RX, 150)
# notes
ny = 600
ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(22); ctx.set_source_rgb(*hexc('#111')); ctx.move_to(RX, ny); ctx.show_text('How it fits together')
ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(17); ctx.set_source_rgb(*hexc('#333'))
notes = [f'{flats} flats, {cap_tot.get("beds", 0)} beds, {cap_tot.get("seats", 0)} seats at tables.',
         'The one way in from the street is the stair hall.',
         'From it the hallway runs round the stair hexagon',
         'in the seams with its neighbours, and out along',
         'the seam between each pair of them.',
         'Every flat has one door, onto the hallway (green',
         'arrows); no flat opens through another.',
         'Each neighbour is split into its two flats along',
         'the diameter that puts both of them on the',
         'hallway; bathrooms sit back at the middle.',
         'Where a hallway wall met another wall at a sharp',
         'angle, the corner is cut square.',
         'Upstairs and down the stair lands in the same',
         'hall, so each floor of the cluster is the same.']
for i, ln in enumerate(notes): ctx.move_to(RX, ny + 36 + 24 * i); ctx.show_text(ln)
surf.write_to_png(OUT); print(OUT, W, H, flats, cap_tot, M.STATS)
