"""The hexagon service core: a bathroom and plumbing layout for the pocket city taken from real hexagonal and radial
buildings. One shaft per hexagon, the same on every floor; wet rooms and kitchens at the points of the wedges round it;
living space at the perimeter."""
import math, sys
sys.path.insert(0, '/home/claude/blk/dorm')
import cairocffi as cairo
from kit import Panel, V, hexc

R = 6.5
OUT = sys.argv[1] if len(sys.argv) > 1 else '/home/claude/blk/hexagon service core.png'
W, H = 2600, 1780
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H); c = cairo.Context(surf); c.set_source_rgb(1, 1, 1); c.paint()
def C(h): return hexc(h)
def text(x, y, s, size=18, bold=False, col='#222222', wrap=None, lh=None):
    c.select_font_face('DejaVu Sans', 0, 1 if bold else 0); c.set_font_size(size); c.set_source_rgb(*C(col))
    lines = [s] if not wrap else wrapl(s, wrap, size, bold)
    for i, ln in enumerate(lines): c.move_to(x, y + i * (lh or size * 1.35)); c.show_text(ln)
    return y + len(lines) * (lh or size * 1.35)
def wrapl(s, width, size, bold):
    c.select_font_face('DejaVu Sans', 0, 1 if bold else 0); c.set_font_size(size)
    out, cur = [], ''
    for w in s.split():
        t = (cur + ' ' + w).strip()
        if c.text_extents(t)[4] > width and cur: out.append(cur); cur = w
        else: cur = t
    if cur: out.append(cur)
    return out
# header
c.set_source_rgb(*C('#2d2b28')); c.rectangle(0, 0, W, 110); c.fill()
text(40, 55, 'The hexagon service core: bathrooms and plumbing from real hexagonal buildings', 38, True, '#ffffff')
text(40, 92, 'one shaft per hexagon, the same on every floor; wet rooms and kitchens at the points of the wedges round it; living space at the perimeter', 19, False, '#e6e1d6')

# ---- precedents
PRE = [('Marina City, Chicago (Bertrand Goldberg, 1963)',
        'Pie-shaped units round a round core that holds the lifts, stairs and services. Bathrooms and kitchens sit at the narrow '
        'point of each wedge, by the entry and the core; living rooms take the wide end at the windows.',
        'Our tiles are the same wedges. Every bathroom and kitchen goes at the point of its tile, against one shaft at the centre.'),
       ('Hanna\u2013Honeycomb House, Stanford (Frank Lloyd Wright, 1937)',
        'The whole house is planned on a hexagonal grid, with no right angles, and arranged round a central kitchen, the "workspace", '
        'with wings of rooms reaching out from it.',
        'The kitchen belongs at the core too, back to back with the bathroom, so one wet wall serves both.'),
       ('Hexagonal houses with a central core (Haus K, Edge House, Stijn & Nele)',
        'Recent hexagonal houses gather stair, kitchen, toilet and storage into one core in the middle; in Haus K the core itself is '
        'orthogonal, inside the hexagonal shell, and the rooms open round it without corridors.',
        'Fixtures can sit square inside the wedge; the room round them need not follow the grid.'),
       ('Hivehaus modular hexagons (Barry Jackson)',
        'A hexagonal modular home whose shower room is a smaller pod added to the cluster: a fully tanked wet room with the toilet in it.',
        'A wet room is one standard pod: the same few pods, repeated, wherever a hexagon needs one.')]
x0, y0, cw = 40, 140, 615
for i, (t, what, take) in enumerate(PRE):
    x = x0 + i * (cw + 20)
    c.set_source_rgb(*C('#f7f3ea')); c.rectangle(x, y0, cw, 205); c.fill()
    y = text(x + 16, y0 + 34, t, 18, True, '#111111', cw - 32)
    y = text(x + 16, y + 6, what, 15, False, '#333333', cw - 32, 21)
    text(x + 16, y + 8, 'We take: ' + take, 15, True, '#1f5f8f', cw - 32, 21)

# ---- plans
FIX = dict(wc='#ffffff', basin='#bfe3ee', shower='#d9eef3', counter='#c9b9a0', sink='#bfe3ee', bed='#ddd3ec', table='#c79d6b', wet='#a6d3dc', ring='#eef6f8',
           kitchen='#efe4cf', shaft='#5a6b78', stair='#e39a3b', hall='#d9bf8e')
def bis(t): a = math.radians(60 + 60 * t); return (math.cos(a), math.sin(a))
def per(t): b = bis(t); return (-b[1], b[0])
def at(t, d, p=0.0): b, q = bis(t), per(t); return (b[0] * d + q[0] * p, b[1] * d + q[1] * p)
def spoke(t, r): a = math.radians(30 + 60 * t); return (r * math.cos(a), r * math.sin(a))
def rect(P, t, d, p, w, h, fill, label=None, ang=None):
    """a w x h fixture at (d, p) in tile t's frame (w across the bisector, h along it)"""
    b, q = bis(t), per(t)
    if ang is not None: a = math.radians(ang); b, q = (math.cos(a), math.sin(a)), (-math.sin(a), math.cos(a))
    cen = at(t, d, p) if ang is None else (d, p)
    pts = [(cen[0] + b[0] * y + q[0] * x, cen[1] + b[1] * y + q[1] * x) for x, y in ((-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2))]
    P.poly(pts, fill=fill, stroke='#333333', lw=0.8)
    if label: P.text(label, cen, 10, False, '#333333')
def shaft(P, cen=(0, 0)):
    P.poly([(cen[0] + 0.42 * math.cos(i * math.pi / 3), cen[1] + 0.42 * math.sin(i * math.pi / 3)) for i in range(6)], fill=FIX['shaft'], stroke='#222222', lw=1)
def apex_room(P, tiles, r1, fill, r0=0.0):
    """the point of one or more tiles out to r1 (a wet room or a kitchen)"""
    t0, t1 = tiles[0], tiles[-1]
    pts = ([spoke(t0, r0)] if r0 else [(0, 0)]) + [spoke(t, r1) for t in range(t0, t1 + 2)] + ([spoke(t1 + 1, r0)] + [spoke(t, r0) for t in range(t1, t0 - 1, -1)][1:] if r0 else [])
    P.poly(pts, fill=fill)
    return pts
def hexbase(P):
    P.poly([V(t) for t in range(6)], fill='#fbf8f1')
    for t in range(6): P.line((0, 0), V(t), '#d8cfbd', 0.6, [3, 3])
def outer(P, doors=()):
    for t in range(6): P.wall(V(t), V(t + 1), 0.25, [(0.5, 1.0)] if t in doors else [], arcs=False)
def caption(P, x, y, title, lines, w=560):
    yy = text(x, y, title, 20, True, '#111111', w)
    for ln in lines: yy = text(x, yy + 2, ln, 15, False, '#333333', w, 20)
    return yy

S = 40; PY = 365 + 285; COLX = [40 + 320, 40 + 320 + 640, 40 + 320 + 1280, 40 + 320 + 1920]
# A. two homes back to back
P = Panel(c, COLX[0], PY, S); hexbase(P)
for t in (2, 3): apex_room(P, [t], 3.0, FIX['wet'])
for t in (1, 4): apex_room(P, [t], 3.0, FIX['kitchen'])
outer(P, doors=(1, 4))
for s_ in (0, 3): P.wall((0, 0), V(s_), 0.15, arcs=False)               # the party wall
for t in (2, 3):                                                           # the bathroom's front wall, door in it
    P.wall(spoke(t, 3.0), spoke(t + 1, 3.0), 0.12, [(0.62, 0.8)], arcs=False)
P.wall((0, 0), spoke(2, 3.0), 0.12, arcs=False); P.wall((0, 0), spoke(5, 3.0), 0.12, arcs=False)
for t in (2, 3):
    rect(P, t, 1.35, 0.0, 0.42, 0.68, FIX['wc'], 'WC'); rect(P, t, 2.05, -0.6, 0.8, 0.8, FIX['shower'], 'sh')
    rect(P, t, 1.95, 0.75, 0.42, 0.5, FIX['basin'], 'b')
for sp, inward in ((2, 60), (4, 0)):                                       # kitchenette along the wet wall it shares with the bathroom
    q = spoke(sp, 1.75); a = math.radians(inward)
    rect(P, 0, q[0] + 0.36 * math.cos(a), q[1] + 0.36 * math.sin(a), 0.6, 2.0, FIX['counter'], 'kitchen', ang=30 + 60 * sp)
rect(P, 0, 4.2, 0.0, 1.6, 2.0, FIX['bed'], 'bed'); rect(P, 5, 4.3, 0.0, 1.6, 2.0, FIX['bed'], 'bed')
rect(P, 1, 4.4, 0.0, 1.2, 0.8, FIX['table'], 'table'); rect(P, 4, 4.4, 0.0, 1.2, 0.8, FIX['table'], 'table')
rect(P, 2, 4.4, 0.0, 0.9, 2.0, FIX['bed'], 'bed'); rect(P, 3, 4.4, 0.0, 0.9, 2.0, FIX['bed'], 'bed')
shaft(P)
caption(P, COLX[0] - 300, PY + 290, 'A. Two homes back to back', ['Each home\u2019s bathroom and kitchenette sit at the', 'points of two of its tiles, round the one shaft;', 'beds and table out at the walls. The two', 'bathrooms share the party wall and the shaft.', 'Bathroom 3.9 m\u00b2: WC, basin, 0.8 m shower.'])
# B. a large restaurant: kitchen ring at the core, restrooms on the shaft, dining outside
P = Panel(c, COLX[1], PY, S); hexbase(P)
apex_room(P, [0, 1, 2], 3.2, FIX['kitchen']); apex_room(P, [3, 4], 3.0, FIX['wet']); apex_room(P, [5], 3.0, FIX['wet'])
outer(P, doors=(0, 3))
P.wall(spoke(3, 3.0), spoke(4, 3.0), 0.12, [(0.5, 0.9)], arcs=False); P.wall(spoke(4, 3.0), spoke(5, 3.0), 0.12, arcs=False)      # accessible WC, 0.9 m door
P.wall(spoke(5, 3.0), spoke(0, 3.0), 0.12, [(0.5, 0.8)], arcs=False)       # staff WC
P.wall((0, 0), spoke(3, 3.0), 0.12, arcs=False); P.wall((0, 0), spoke(5, 3.0), 0.12, arcs=False); P.wall((0, 0), spoke(0, 3.2), 0.12, arcs=False)
P.wall(spoke(0, 3.2), spoke(1, 3.2), 0.12, [(0.5, 1.2)], arcs=False); P.wall(spoke(1, 3.2), spoke(2, 3.2), 0.12, [(0.5, 1.0)], arcs=False)
P.wall(spoke(2, 3.2), spoke(3, 3.2), 0.12, arcs=False)
P.poly([(0.75 * math.cos(math.radians(270)) + 0.75 * math.cos(a * math.pi / 24) + 0.0, -1.55 + 0.75 * math.sin(a * math.pi / 24)) for a in range(48)], stroke='#2e7d4f', lw=1.2, dash=[4, 3])
rect(P, 3, 1.5, -0.5, 0.42, 0.7, FIX['wc'], 'WC'); rect(P, 4, 1.4, 0.55, 0.45, 0.5, FIX['basin'], 'b')
rect(P, 5, 1.35, 0.0, 0.42, 0.68, FIX['wc'], 'WC'); rect(P, 5, 2.1, 0.7, 0.42, 0.5, FIX['basin'], 'b')
rect(P, 1, 2.0, 0.0, 0.7, 1.8, FIX['counter'], 'range'); rect(P, 0, 2.0, -0.2, 0.6, 1.4, FIX['counter'], 'sink'); rect(P, 2, 2.0, 0.2, 0.6, 1.4, FIX['counter'], 'prep')
for t in (0, 1, 2, 3, 4, 5):
    for d, p in ((4.3, -0.9), (4.3, 0.9)): rect(P, t, d, p, 0.75, 0.75, FIX['table'])
shaft(P)
caption(P, COLX[1] - 300, PY + 290, 'B. A large restaurant (one hexagon)', ['Kitchen round the core, the pass on its outer', 'wall; an accessible WC over two tile points', '(7.8 m\u00b2, 0.9 m door, 1.5 m turning circle) and', 'a staff WC on the same shaft; dining at the', 'windows. A building over several hexagons', 'gets a core like this in each of them.'])
# C. a stair hexagon: the shaft beside the stair, the same spot on every floor
P = Panel(c, COLX[2], PY, S); hexbase(P)
P.poly([(2.7 * math.cos(a * math.pi / 24), 2.7 * math.sin(a * math.pi / 24)) for a in range(48)], fill=FIX['stair'], stroke='#8a4313', lw=1)
P.text('public stair', (0, 0), 12, True, '#ffffff')
for t in (5, 0): apex_room(P, [t], 5.0, FIX['wet'], r0=2.95)
outer(P, doors=(1, 4))
for s_ in (0, 3): P.wall(spoke(s_, 2.85), V(s_), 0.15, arcs=False)
P.wall(spoke(5, 2.95), spoke(5, 5.0), 0.12, arcs=False); P.wall(spoke(1, 2.95), spoke(1, 5.0), 0.12, arcs=False)
P.wall(spoke(5, 5.0), spoke(0, 5.0), 0.12, [(0.55, 0.8)], arcs=False); P.wall(spoke(0, 5.0), spoke(1, 5.0), 0.12, [(0.45, 0.8)], arcs=False)
rect(P, 5, 3.6, -0.35, 0.42, 0.68, FIX['wc'], 'WC'); rect(P, 0, 3.6, 0.35, 0.42, 0.68, FIX['wc'], 'WC')
rect(P, 5, 4.35, 0.95, 0.42, 0.5, FIX['basin'], 'b'); rect(P, 0, 4.35, -0.95, 0.42, 0.5, FIX['basin'], 'b')
shaft(P, spoke(0, 3.25))
caption(P, COLX[2] - 300, PY + 290, 'C. A stair hexagon', ['The stair takes the centre, so the shaft stands', 'just outside the stair well on one spoke, at', 'the same spot on every floor of this hexagon;', 'both units put their wet rooms on that spoke.', 'Stair hexagons, residents\u2019 stairs and', 'compound stairs all work this way.'])
# D. the four pods
P = Panel(c, COLX[3], PY, 62)
pods = [('BW: toilet room', [5], 2.6, '#cfe6e2'), ('BWS: bathroom', [0], 3.0, '#a6d3dc'), ('Accessible', [1, 2], 3.0, '#cde8d3'), ('Restroom, 2 WC + urinal', [3, 4], 3.4, '#bcd7ea')]
for name, tiles, r1, col in pods:
    apex_room(P, tiles, r1, col)
for name, tiles, r1, col in pods:
    for j, t in enumerate(tiles):     # a front wall along each tile's chord, the door in the first
        P.wall(spoke(t, r1), spoke(t + 1, r1), 0.12, [(0.5, 0.9 if len(tiles) > 1 else 0.8)] if j == 0 else [], arcs=False)
    P.wall((0, 0), spoke(tiles[0], r1), 0.12, arcs=False); P.wall((0, 0), spoke(tiles[-1] + 1, r1), 0.12, arcs=False)
rect(P, 5, 1.3, 0, 0.42, 0.68, FIX['wc'], 'WC'); rect(P, 5, 1.95, 0.6, 0.4, 0.45, FIX['basin'], 'b')
rect(P, 0, 1.35, 0, 0.42, 0.68, FIX['wc'], 'WC'); rect(P, 0, 2.05, -0.6, 0.8, 0.8, FIX['shower'], 'sh'); rect(P, 0, 1.95, 0.75, 0.42, 0.5, FIX['basin'], 'b')
rect(P, 1, 1.5, -0.45, 0.42, 0.7, FIX['wc'], 'WC'); rect(P, 2, 1.5, 0.45, 0.45, 0.5, FIX['basin'], 'b')
P.poly([(spoke(2, 1.75)[0] + 0.75 * math.cos(a * math.pi / 24), spoke(2, 1.75)[1] + 0.75 * math.sin(a * math.pi / 24)) for a in range(48)], stroke='#2e7d4f', lw=1.2, dash=[4, 3])
rect(P, 3, 1.4, 0.15, 0.42, 0.68, FIX['wc'], 'WC'); rect(P, 4, 1.4, -0.15, 0.42, 0.68, FIX['wc'], 'WC')
P.wall((0, 0), spoke(4, 2.3), 0.08, arcs=False)
rect(P, 4, 2.4, 0.9, 0.3, 0.4, '#ffffff', 'u'); rect(P, 3, 2.6, -0.6, 0.42, 0.5, FIX['basin'], 'b'); rect(P, 3, 2.6, 0.2, 0.42, 0.5, FIX['basin'], 'b')
for name, tiles, r1, col in pods:
    mid = sum(tiles) / len(tiles); q = at(mid, r1 + 0.55); P.text(name, q, 13, True, '#1f4d5c', bg='#ffffff')
shaft(P)
caption(P, COLX[3] - 300, PY + 290, 'D. Four standard wet rooms', ['Each is the point of one or two tiles on the', 'shaft: BW toilet room 2.9 m\u00b2; BWS bathroom', '3.9 m\u00b2; accessible 7.8 m\u00b2 with the turning', 'circle and a 0.9 m door; a restroom of two', 'WCs, a urinal and two basins for a big', 'restaurant, bar or bathhouse.'])

# ---- rules and section
ry = PY + 450
c.set_source_rgb(*C('#f7f3ea')); c.rectangle(40, ry, 1560, 600); c.fill()
y = text(64, ry + 44, 'The layout rules', 24, True)
rules = [('One shaft per hexagon, top to bottom.', 'Soil and vent stack, grey-water drain, clean water up, at the centre of the hexagon, or just outside the stair well on one fixed spoke where a stair takes the centre. Every floor uses the same spot, so every stack is straight.'),
         ('Wet rooms and kitchens at the points of the wedges.', 'A wet room is the point of one or two tiles, out to 2.6\u20133.4 m, on the shaft, so its drain is under a metre long; kitchens sit back to back with it on the same wet wall. Living rooms, beds, desks and tables stay at the walls.'),
         ('Standard pods only.', 'BW toilet room, BWS bathroom, accessible room, restroom. The fixtures sit square inside the wedge; the walls round them need not follow the grid.'),
         ('Enough of them.', 'A home or dorm room: one BWS per household. A business: one BW per hexagon it covers, and one of them accessible; a restaurant, bar or bathhouse over 1,000 sq ft gets the restroom instead.'),
         ('Accessible.', 'One accessible room in every building that has public toilets; its door is 0.9 m.'),
         ('Where it all goes.', 'Every stack falls to the lowest floor, into a water recovery plant beside the air plants: settling, filtration and distillation, as on a space station, then a clean-water tank and pumps back up the shafts. Nothing leaves the pocket.')]
for head, body in rules:
    y = text(64, y + 16, head, 18, True, '#1f5f8f', 1500)
    y = text(64, y + 2, body, 16, False, '#333333', 1500, 22)
# section: five floors of one hexagon
sx, sy, fw, fh = 1700, ry + 40, 820, 86
text(sx, sy, 'Section through one hexagon: the same core on every floor', 20, True)
sy += 30
for i in range(5):
    y_ = sy + i * fh
    c.set_source_rgb(*C('#8f8a80')); c.rectangle(sx, y_ + fh - 12, fw, 12); c.fill()
    for xx, ww, col in ((sx + 260, 120, FIX['wet']), (sx + 420, 120, FIX['wet']), (sx + 120, 120, FIX['kitchen']), (sx + 560, 120, FIX['kitchen'])):
        c.set_source_rgb(*C(col)); c.rectangle(xx, y_ + 10, ww, fh - 22); c.fill()
    text(sx + 8, y_ + 48, ['+2', '+1', '0', '\u22121', '\u22122'][i], 15, True)
c.set_source_rgb(*C(FIX['shaft'])); c.rectangle(sx + 390, sy - 4, 24, 5 * fh + 4); c.fill()
c.set_source_rgb(*C('#2e6fb0')); c.set_line_width(4)
c.move_to(sx + 380, sy + 5 * fh + 70); c.line_to(sx + 380, sy); c.stroke()
y_b = sy + 5 * fh + 20
c.set_source_rgb(*C('#d7e7f2')); c.rectangle(sx, y_b, fw, 90); c.fill_preserve(); c.set_source_rgb(*C('#2e6fb0')); c.set_line_width(2); c.stroke()
text(sx + 20, y_b + 36, 'Lowest floor: water recovery plant and clean-water tank', 17, True, '#1f4d5c')
text(sx + 20, y_b + 64, 'waste falls down every shaft; clean water is pumped back up (blue)', 15, False, '#1f4d5c')
text(sx + 420, sy + 14, 'shaft (vent at the top)', 13, True, '#333333')
for xx, lab in ((sx + 120, 'kitchen'), (sx + 260, 'bath'), (sx + 420, 'bath'), (sx + 560, 'kitchen')): text(xx + 8, sy + 30, lab, 13, False, '#333333')
# legend line
text(40, H - 24, 'Plans at 1:180 (hexagon 13 m across). Fixture sizes are typical minimums: WC 0.42 \u00d7 0.68 m, basin 0.45 \u00d7 0.5 m, shower 0.8 \u00d7 0.8 m; accessible room with a 1.5 m turning circle. Sources: see the accompanying notes.', 15, False, '#555555')
surf.write_to_png(OUT); print(OUT)
