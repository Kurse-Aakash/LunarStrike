"""Homes West on its own: only the hexes of the west neighbourhood, level by level, with the residents' hallway drawn as
built (the seams and spokes buffered 0.7 m each side, flat ends, mitred joints, a lobby where it crosses a hexagon's
centre, clipped to the room tiles), its doors, the stair hall and the residents' stair. One floor drawn large and
dimensioned, the rest as small plans in one frame."""
import json, math, os, sys
import cairocffi as cairo
from collections import defaultdict
from shapely.geometry import Polygon, LineString, Point
from shapely.ops import unary_union

SRC = sys.argv[1] if len(sys.argv) > 1 else '/home/claude/blk/pocket/out3'
OUTP = sys.argv[2] if len(sys.argv) > 2 else '/home/claude/blk/homes west in isolation.png'
T = json.load(open(os.path.join(SRC, 'tiles.json')))['tiles']
M = json.load(open(os.path.join(SRC, 'mapdata.json')))
R = 6.5; HW = 1.4; ZONE = 0; BIG = 2

def hexc(h):
    h = '#' + ''.join(ch * 2 for ch in h[1:]) if len(h) == 4 else h
    return tuple(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))
INK, HOME, HALL, STAIR, WET, WALL, LINE = '#22201d', '#f1cf8f', '#c9a874', '#6f5aa8', '#2f8fa3', '#3a3530', '#8c7b62'

rooms = defaultdict(list); mine = defaultdict(list)
for t in T:
    if t['kind'] == 'room' and t['use'] not in ('alley',): rooms[t['k']].append(Polygon(t['pts']))
    if t['zone'] == ZONE and t['use'] in ('living', 'hall'): mine[t['k']].append(t)
def corridor(k):
    segs = [LineString(sg) for h in M['hallways'] if h['k'] == k and h['zone'] == ZONE for sg in h['seams']]
    if not segs: return None, []
    lobs = []
    for l in M['hall_lobbies']:
        if l['k'] != k or not any(Point(l['x'], l['y']).distance(s_) < 0.1 for s_ in segs): continue
        lobs.append(Polygon([(l['x'] + l['r'] * math.cos(math.radians(30 + 60 * i)), l['y'] + l['r'] * math.sin(math.radians(30 + 60 * i))) for i in range(6)]))
    # the hallway floor exactly as built (with the porches at its street doors), the pieces that carry this block's seams
    fl = [Polygon(h['pts'], h['holes']) for h in M.get('hallway_floor', []) if h['k'] == k]
    fl = [g for g in fl if any(g.buffer(0.05).intersects(s_) for s_ in segs)]
    poly = unary_union(fl) if fl else unary_union([unary_union(segs).buffer(HW / 2, cap_style=2, join_style=2)] + lobs).intersection(unary_union(rooms[k])).buffer(0)
    return poly, segs
CORR = {k: corridor(k) for k in range(-6, 7)}
hs = [h for h in M['home_stairs'] if h['zone'] == ZONE][0]
# one frame for every level: the block and its hallway
pts = [p for k in mine for t in mine[k] for p in t['pts']]
for k, (poly, _) in CORR.items():
    if poly is not None: pts += [c for g in getattr(poly, 'geoms', [poly]) for c in g.exterior.coords]
X0, X1 = min(p[0] for p in pts) - 2, max(p[0] for p in pts) + 2
Y0, Y1 = min(p[1] for p in pts) - 2, max(p[1] for p in pts) + 2

def draw_level(c, k, ox, oy, S, big=False, fr=None):
    x0_, y1_ = (fr or (X0, Y1))
    def P(x, y): return ox + (x - x0_) * S, oy + (y1_ - y) * S
    def path(coords):
        c.move_to(*P(*coords[0]))
        for q in coords[1:]: c.line_to(*P(*q))
        c.close_path()
    ts = mine.get(k, [])
    units = defaultdict(list)
    for t in ts: units[t['unit']].append(t)
    for t in ts:                                     # floors
        path(t['pts']); c.set_source_rgb(*hexc(HALL if t['use'] == 'hall' else HOME)); c.fill_preserve()
        c.set_source_rgba(0, 0, 0, 0.10); c.set_line_width(0.6); c.stroke()
    poly, segs = CORR[k]
    if poly is not None:                             # the hallway: floor, then its walls with door gaps
        for g in getattr(poly, 'geoms', [poly]):
            path(list(g.exterior.coords)[:-1]); c.set_source_rgb(*hexc(HALL)); c.fill()
        hall_u = unary_union([Polygon(t['pts']) for t in ts if t['use'] == 'hall']).buffer(0.02) if any(t['use'] == 'hall' for t in ts) else None
        for g in getattr(poly, 'geoms', [poly]):
            for ring in [g.exterior] + list(g.interiors):
                ln = LineString(ring.coords)
                if hall_u is not None: ln = ln.difference(hall_u)      # no wall where the hallway runs into the stair hall
                for g2 in getattr(ln, 'geoms', [ln]):
                    if g2.is_empty: continue
                    cs = list(g2.coords); c.move_to(*P(*cs[0]))
                    for q in cs[1:]: c.line_to(*P(*q))
                    c.set_source_rgb(*hexc(WALL)); c.set_line_width(max(1.2, 0.16 * S)); c.stroke()
        if big:
            for s_ in segs:                              # centre lines: the seams and spokes it follows
                (a, b) = list(s_.coords); c.move_to(*P(*a)); c.line_to(*P(*b))
                c.set_source_rgba(*hexc(LINE), 0.9); c.set_line_width(1); c.set_dash([5, 4]); c.stroke(); c.set_dash([])
        for d in M['hallway_doors']:                 # doors: a gap in the hallway wall, 0.9 m to a home, wider to the hall
            if d['k'] != k or poly.exterior.distance(Point(d['x'], d['y'])) > 0.3 if poly.geom_type == 'Polygon' else poly.boundary.distance(Point(d['x'], d['y'])) > 0.3: continue
            if d['to'] == 'hall': continue
            w_ = 1.2 if d['to'] == 'street' else 0.9
            bd = poly.boundary; pr = bd.project(Point(d['x'], d['y']))
            p0, p1 = bd.interpolate(pr - w_ / 2), bd.interpolate(pr + w_ / 2)
            c.move_to(*P(p0.x, p0.y)); c.line_to(*P(p1.x, p1.y)); c.set_source_rgb(*hexc(HALL)); c.set_line_width(max(2.4, 0.3 * S)); c.stroke()
            if big or d['to'] == 'street':
                x, y = P(d['x'], d['y']); c.arc(x, y, 3.2 if d['to'] != 'street' else max(3.0, 0.45 * S), 0, 2 * math.pi); c.set_source_rgb(*hexc('#b8462e' if d['to'] != 'street' else '#2e7d4f')); c.fill()
    # walls between flats (unit edges), the block's outer edge
    edges = defaultdict(list)
    for t in ts:
        for a in range(3):
            p0, p1 = t['pts'][a], t['pts'][(a + 1) % 3]
            edges[tuple(sorted([(round(p0[0], 1), round(p0[1], 1)), (round(p1[0], 1), round(p1[1], 1))]))].append(t['unit'])
    for key, us in edges.items():
        if len(us) == 2 and us[0] == us[1]: continue
        ln = LineString(key)
        if poly is not None: ln = ln.difference(poly)     # walls stop at the hallway's edge
        for g in getattr(ln, 'geoms', [ln]):
            if g.is_empty or g.length < 0.05: continue
            cs = list(g.coords); c.move_to(*P(*cs[0])); c.line_to(*P(*cs[-1]))
            c.set_source_rgb(*hexc(INK)); c.set_line_width(max(1.4, (0.22 if len(us) == 2 else 0.3) * S)); c.stroke()
    if poly is not None:                             # street doors cut through the block's outer wall too
        for d in M['hallway_doors']:
            if d['k'] != k or d['to'] != 'street' or poly.boundary.distance(Point(d['x'], d['y'])) > 0.3: continue
            bd = poly.boundary; pr = bd.project(Point(d['x'], d['y']))
            p0, p1 = bd.interpolate(pr - 0.6), bd.interpolate(pr + 0.6)
            c.move_to(*P(p0.x, p0.y)); c.line_to(*P(p1.x, p1.y)); c.set_source_rgb(*hexc(HALL)); c.set_line_width(max(2.4, 0.4 * S)); c.stroke()
            x, y = P(d['x'], d['y']); c.arc(x, y, max(3.0, 0.45 * S), 0, 2 * math.pi); c.set_source_rgb(*hexc('#2e7d4f')); c.fill()
    for b in M['bathrooms']:                         # bathrooms of the block's homes
        if b['k'] == k and b['func'] == 'living' and any(Polygon(t['pts']).buffer(0.05).contains(Point(b['x'], b['y'])) for t in ts):
            x, y = P(b['x'], b['y']); c.arc(x, y, max(2.6, 0.45 * S), 0, 2 * math.pi); c.set_source_rgb(*hexc(WET)); c.fill()
    if hs['k0'] <= k <= hs['k1']:                    # the residents' stair
        x, y = P(hs['x'], hs['y']); c.arc(x, y, 1.6 * S, 0, 2 * math.pi); c.set_source_rgb(*hexc(STAIR)); c.fill()
        if big:
            for i in range(9):
                a = math.radians(hs['landing_deg'] + 30 + 40 * i)
                c.move_to(x + 0.25 * S * math.cos(a), y - 0.25 * S * math.sin(a)); c.line_to(x + 1.55 * S * math.cos(a), y - 1.55 * S * math.sin(a))
            c.set_source_rgba(1, 1, 1, 0.7); c.set_line_width(1); c.stroke()
    people = 0
    for u, us_ in units.items():                     # people in each flat
        if us_[0]['use'] != 'living': continue
        n = us_[0]['people']; people += n
        cx = sum(q[0] for t in us_ for q in t['pts']) / (3 * len(us_)); cy = sum(q[1] for t in us_ for q in t['pts']) / (3 * len(us_))
        x, y = P(cx, cy); c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(max(11, 0.5 * S)); c.set_source_rgb(*hexc('#4a3410'))
        e = c.text_extents(str(n)); c.move_to(x - e[2] / 2, y + e[3] / 2); c.show_text(str(n))
    return sum(1 for us_ in units.values() if us_[0]['use'] == 'living'), people, P

# page
SB = 30.0; SS = 8.5
bp = [p for t in mine[BIG] for p in t['pts']]
BX0, BX1, BY0, BY1 = min(p[0] for p in bp) - 1, max(p[0] for p in bp) + 1, min(p[1] for p in bp) - 1, max(p[1] for p in bp) + 1
BW, BH = (BX1 - BX0) * SB, (BY1 - BY0) * SB
PW, PH = (X1 - X0) * SS + 16, (Y1 - Y0) * SS + 54
COLS = 4; small = [k for k in range(6, -7, -1) if k != BIG]
GW = COLS * PW; TOP = 120
W = int(max(GW, BW + 1100) + 60); H = int(TOP + BH + 120 + math.ceil(len(small) / COLS) * PH + 40)
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H); c = cairo.Context(surf); c.set_source_rgb(*hexc('#f6f3ec')); c.paint()
c.set_source_rgb(*hexc('#2d2b28')); c.rectangle(0, 0, W, 96); c.fill()
c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(38); c.set_source_rgb(1, 1, 1); c.move_to(30, 50); c.show_text('Homes West on its own, with its residents\u2019 hallway')
c.select_font_face('DejaVu Sans', 0, 0); c.set_font_size(19); c.set_source_rgb(*hexc('#e6e1d6')); c.move_to(30, 80)
c.show_text('only the hexes of the west neighbourhood, nothing around them; the same frame on every level  \u00b7  north up  \u00b7  number = people in the flat')
# the big floor
bx, by = 330, TOP + 60
nh, ppl, P = draw_level(c, BIG, bx, by, SB, big=True, fr=(BX0, BY1))
on_big = sum(1 for h in M['hall_homes'] if h['k'] == BIG and h['zone'] == ZONE)
c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(28); c.set_source_rgb(*hexc(INK)); c.move_to(bx, by - 12)
c.show_text(f'Level {BIG:+d}: {nh} homes, {ppl} people, {on_big} of them on the hallway (the one apart opens onto the street)' if on_big < nh else f'Level {BIG:+d}: {nh} homes, {ppl} people, all on the hallway')
# dimension callouts on the big floor
poly, segs = CORR[BIG]
def callout(pt, txt, side, ly):
    # the label sits clear of the block, left or right of it, at height ly; an elbow line runs to the point
    x, y = P(*pt); lx = bx + BW + 20 if side == 'r' else bx - 20
    c.move_to(x, y); c.line_to(lx, ly); c.set_source_rgb(*hexc('#b8462e')); c.set_line_width(1.4); c.stroke()
    c.arc(x, y, 3.5, 0, 2 * math.pi); c.fill()
    c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(17); c.set_source_rgb(*hexc('#7a2a19'))
    for i, ln in enumerate(txt.split('\n')): c.move_to(lx + 6 if side == 'r' else lx - 6 - c.text_extents(ln)[2], ly + 5 + 20 * i); c.show_text(ln)
seam = [s_ for s_ in segs if all(math.dist(s_.coords[0], (cc['x'], cc['y'])) > 0.5 for cc in M['hall_lobbies'])]
lob = [l for l in M['hall_lobbies'] if l['k'] == BIG and any(Point(l['x'], l['y']).distance(s_) < 0.1 for s_ in segs)]
if seam:
    m_ = seam[0].interpolate(0.5, normalized=True); callout((m_.x, m_.y), 'seam corridor: 1.4 m, on the shared\nwall of two hexagons, 0.7 m from each', 'r', by + 0.30 * BH)
if lob:
    l = lob[0]; callout((l['x'], l['y']), 'lobby, 1.8 m: the corridor crosses a\nhexagon of two homes along the wall\nbetween them', 'r', by + 0.55 * BH)
callout((hs['x'], hs['y']), 'residents\u2019 stair, every level,\nlanding in the stair hall', 'l', by + 0.62 * BH)
hall_t = [t for t in mine[BIG] if t['use'] == 'hall']
if hall_t:
    cx = sum(q[0] for t in hall_t for q in t['pts']) / (3 * len(hall_t)); cy = sum(q[1] for t in hall_t for q in t['pts']) / (3 * len(hall_t))
    callout((cx, cy), 'stair hall (half the\nstair hexagon), open\nto the hallway, its\nown street door', 'l', by + 0.86 * BH)
sd = [d for d in M['hallway_doors'] if d['k'] == BIG and d['to'] == 'street' and poly is not None and poly.buffer(0.3).contains(Point(d['x'], d['y']))]
if sd: callout((sd[0]['x'], sd[0]['y']), 'residents\u2019 street door,\n1.2 m, where the hallway\nmeets the street', 'r', by + 0.80 * BH)
# notes beside the big floor
nx = bx + BW + 400; ny = by + 10
c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(24); c.set_source_rgb(*hexc(INK)); c.move_to(nx, ny + 10); c.show_text('The hallway, as built')
c.select_font_face('DejaVu Sans', 0, 0); c.set_font_size(17); c.set_source_rgb(*hexc('#333'))
notes = ['A corridor 1.4 m wide, for residents only.', 'It follows lines of the hex grid that are', 'already walls between two units:',
         '\u2022 seams: the shared outer wall of two', '   hexagon buildings (0.7 m from each);', '\u2022 spokes: the wall between the two homes', '   of a hexagon, through a small lobby',
         '   at its centre (bathrooms there move', '   to the middle of each home).', '', 'Its floor is those lines buffered 0.7 m', 'each side, flat at the ends, mitred at',
         'the turns, kept inside the room tiles.', 'Walls run down both sides; the walls it', 'crosses stop at its edge; furniture is', 'kept out of it.', '',
         'Each home on it has a 0.9 m door (red', 'dots). It runs straight on into the', 'stair hall: no wall between them.', 'Where it reaches a street it has a', '1.2 m street door (green dots); at a', 'corner of the facade its end widens', 'into a small porch so the door sits', 'in a straight run of wall.', 'Homes never open into one another.', '',
         'Dashed: the grid lines it follows.']
for i, ln in enumerate(notes): c.move_to(nx, ny + 46 + 24 * i); c.show_text(ln)
ky = ny + 46 + 24 * len(notes) + 30
for j, (fill, lab) in enumerate([(HOME, 'flat (thick line: walls between flats)'), (HALL, 'stair hall and hallway'), ('#2e7d4f', 'residents\u2019 street door'), (STAIR, 'residents\u2019 stair'), (WET, 'bathroom (BWS)')]):
    y = ky + 34 * j; c.rectangle(nx, y, 26, 22); c.set_source_rgb(*hexc(fill)); c.fill_preserve(); c.set_source_rgb(0.3, 0.3, 0.3); c.set_line_width(0.8); c.stroke()
    c.move_to(nx + 38, y + 17); c.set_source_rgb(*hexc('#222')); c.show_text(lab)
# the other levels
gy = by + BH + 70; tot = [(BIG, nh, ppl)]
for i, k in enumerate(small):
    ox, oy = 30 + (i % COLS) * PW, gy + (i // COLS) * PH
    n_, p_, _ = draw_level(c, k, ox + 8, oy + 44, SS)
    on = sum(1 for h in M['hall_homes'] if h['k'] == k and h['zone'] == ZONE)
    c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(20); c.set_source_rgb(*hexc(INK)); c.move_to(ox + 8, oy + 30)
    c.show_text(f'Level {k:+d}' if k else 'Level 0')
    c.select_font_face('DejaVu Sans', 0, 0); c.set_font_size(15); c.set_source_rgb(*hexc('#555'))
    txt = f'{n_} homes, {on} on the hallway'; e = c.text_extents(txt); c.move_to(ox + PW - 12 - e[2], oy + 30); c.show_text(txt)
    tot.append((k, n_, p_))
surf.write_to_png(OUTP); print(W, H, sorted(tot), sum(t[1] for t in tot), sum(t[2] for t in tot))
