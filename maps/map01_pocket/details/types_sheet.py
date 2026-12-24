import sys, math, textwrap, cairocffi as cairo
sys.path.insert(0, '/home/claude/blk/dorm')
from kit import *
CHK = []
import dorm_layout as DL
S = 40.0; PW, PH = 700, 740; COLS = 3; TOP = 165
W, H = COLS * PW + 60, TOP + 4 * PH + 20
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H); ctx = cairo.Context(surf)
ctx.set_source_rgb(1, 1, 1); ctx.paint()
WD = [(2, 0.30, 1.1), (5, 0.70, 1.1)]        # the two street doors
def street_ctx(p):
    for sx in (-1, 1): p.poly([(sx * AP, -6.6), (sx * (AP + 1.4), -6.6), (sx * (AP + 1.4), 6.6), (sx * AP, 6.6)], fill='street')
def both(p, f):
    f(p); p.mx = -1; f(p); p.mx = 1
def mirror_poly(pts): return [(-x, y) for x, y in pts][::-1]
# ------------------------------------------------------------------ the designs (core on the north spoke)
def homes(p):
    def flat(p):
        p.wall((-AP, 2.6), (-1.1, 2.6), IW, [(0.8, 0.8)])                                  # bedroom
        p.box(-2.6, -1.2, 2.85, 4.8, 'bed'); p.box(-5.0, -3.4, 2.68, 3.2, 'locker')
        a = (-AP, -0.94); b = (0.0, -4.19); p.wall(a, b, IW, [(0.3, 0.8)])                  # children's room
        p.on_wall(3, 0.4, 2.3, 0.9, 'bed'); p.on_wall(3, 2.6, 4.5, 0.9, 'bed')
        p.box(-5.5, -4.7, -0.45, 0.6, 'sofa'); p.table4(-3.1, 1.2); p.box(-1.75, -1.15, 1.3, 2.5, 'counter')
        p.box(-3.75, -3.35, -0.5, 0.4, 'desk'); p.box(-3.72, -3.62, -0.4, 0.3, '#1f2a33')                 # the TV, facing the sofa
    both(p, flat); party(p)
    wet(p, 'W'); wet(p, 'E'); core(p)
    p.text('bed', (-1.9, 4.2), 10); p.text('2 beds', (-2.6, -4.6), 10); p.text('TV', (-3.55, 0.75), 9)
def hostel(p):
    for k, pts, z0, z1, lab in [(it[1], it[2], it[3], it[4], it[5]) for it in DL.items(True)]:
        if k in ('wet', 'shower', 'wc', 'basin'): continue
        p.poly(pts, fill=DL.COL[k], stroke=None if k == 'curtain' else '#333', lw=0.8)
    party(p); wet(p, 'W'); wet(p, 'E'); core(p)
def shop(p):
    for t, s0, s1 in ((3, 0.4, 4.6), (4, 1.9, 6.1), (1, 1.7, 6.1), (0, 0.4, 4.8)): p.on_wall(t, s0, s1, 0.5, 'shelf')
    for y in (0.0, 1.7):
        p.box(-3.9, -2.0, y, y + 0.6, 'shelf'); p.box(2.0, 3.9, y, y + 0.6, 'shelf')
    p.box(-4.7, -4.1, -0.9, 0.55, 'counter'); p.box(4.1, 4.7, 2.0, 3.0, 'fridge')
    for sx in (-1, 1): p.wall((sx * AP, -1.5), (sx * 2.598, -1.5), IW, [(0.45, 0.9)])
    wet(p, 'W', 'BW'); wet(p, 'E', 'SINK'); core(p, open_=True)
    p.text('stockroom', (-2.9, -2.9), 10); p.text('stockroom', (2.9, -2.9), 10); p.text('till', (-4.4, -1.2), 10)
def restaurant(p):
    kit_poly = [(-AP, -1.5), (-2.598, -1.5), (0, -3.0), (2.598, -1.5), (AP, -1.5), V(5), V(4), V(3)]
    p.poly(kit_poly, fill='kitchen')
    p.on_wall(3, 0.4, 4.6, 0.85, 'machine'); p.poly(on_wall(3, 0.3, 4.8, 1.0, 0.0), stroke='#4f5a66', lw=1.2, dash=[5, 3])
    p.box(-1.0, 1.0, -5.4, -3.9, 'cooler'); p.on_wall(4, 2.2, 5.4, 0.75, 'steel'); p.on_wall(4, 5.55, 6.4, 0.5, 'shelf')
    p.box(-5.0, -2.8, -1.5, -0.95, 'bar')
    for i in range(4): p.rect(-4.6 + 0.55 * i, -0.5, 0.34, 0.34, 'chair')
    p.wall((-AP, -1.5), (-5.0, -1.5), IW); p.wall((2.598, -1.5), (AP, -1.5), IW, [(0.65, 0.9)])
    p.box(2.9, 4.0, -1.65, -1.35, 'steel')
    p.wall((-2.7, 3.6), (-1.15, 3.6), IW, [(0.5, 0.75)]); p.wall((-2.7, 3.6), (-2.7, 4.94), IW)
    p.poly([(-2.7, 3.6), (-1.15, 3.6), (-1.15, 5.84), (-2.7, 4.94)], fill='wet'); p.box(-1.9, -1.45, 4.2, 4.75, 'wc')
    p.table4(-3.6, 1.6); p.table2(-3.8, 3.5); p.table2(-2.2, 0.35)
    p.table4(3.0, 1.9); p.table4(3.3, 0.0); p.table2(3.6, 3.7); p.table2(2.0, 4.2)
    wet(p, 'W', 'SINK', B=True); wet(p, 'E', 'BW'); core(p, open_=True)
    p.text('kitchen', (-2.4, -3.2), 11, True); p.text('cust. WC', (-1.95, 3.85), 9)
def bar(p):
    p.wall((-AP, -1.5), (-2.598, -1.5), IW, [(0.5, 0.9)])
    p.poly([(-AP, -1.5), (-2.598, -1.5), (0, -3.0), (0, -6.5), V(3)], fill='rug')
    p.table4(-2.6, -3.6, sq=True)
    p.box(2.8, 5.0, -1.5, -0.95, 'bar'); p.on_wall(4, 2.0, 6.2, 0.5, 'shelf'); p.box(4.2, 5.2, -3.0, -2.3, 'steel')
    for i in range(4): p.rect(3.15 + 0.55 * i, -0.5, 0.34, 0.34, 'chair')
    for x, y in ((-3.6, 1.2), (-3.8, 3.2), (-2.2, -0.4), (3.3, 1.4), (3.5, 3.3)): p.table4(x, y, sq=True)
    p.wall((-2.7, 3.6), (-1.15, 3.6), IW, [(0.5, 0.75)]); p.wall((-2.7, 3.6), (-2.7, 4.94), IW)
    p.poly([(-2.7, 3.6), (-1.15, 3.6), (-1.15, 5.84), (-2.7, 4.94)], fill='wet'); p.box(-1.9, -1.45, 4.2, 4.75, 'wc')
    wet(p, 'W', 'BW'); wet(p, 'E', 'SINK'); core(p, open_=True)
    p.text('private room', (-2.6, -2.55), 10); p.text('behind the bar', (3.6, -2.0), 9)
def suite(p, t, s0, flip=False):
    """A private room against outer wall t, 3.0 m along it from s0, 1.8 m deep: partitions, a door near one end, a bed, a basin."""
    a, b = edge(t); d = ((b[0] - a[0]) / R, (b[1] - a[1]) / R); n = (-d[1], d[0])
    def P_(s, o): return (a[0] + d[0] * s + n[0] * o, a[1] + d[1] * s + n[1] * o)
    ang = math.degrees(math.atan2(d[1], d[0]))
    f = (lambda s: s0 + 3.0 - (s - s0)) if flip else (lambda s: s)
    q = P_(f(s0 + 1.05), 0.95); p.poly(rect(q[0], q[1], 1.95, 1.4, ang), fill='bed', stroke='#333', lw=0.8)
    q = P_(f(s0 + 0.2), 0.95); p.poly(rect(q[0], q[1], 0.3, 1.3, ang), fill='#f4f4f4', stroke='#333', lw=0.6)
    q = P_(f(s0 + 2.65), 0.55); p.poly(rect(q[0], q[1], 0.45, 0.4, ang), fill='wc', stroke='#333', lw=0.6)
    p.wall(P_(s0, 0.12), P_(s0, 1.95), 0.1); p.wall(P_(s0 + 3.0, 0.12), P_(s0 + 3.0, 1.95), 0.1)
    p.wall(P_(s0, 1.95), P_(s0 + 3.0, 1.95), 0.1, [(0.15 if flip else 0.85, 0.8)])
def brothel(p):
    for t, s0, fl in ((3, 0.1, False), (3, 3.2, True), (4, 1.3, False), (0, 0.9, True)): suite(p, t, s0, fl)
    p.on_wall(1, 1.8, 4.8, 0.6, 'bar')
    for i in range(4): (lambda q: p.rect(q[0][0], q[0][1], 0.34, 0.34, 'chair'))(along_wall(1, 2.2 + 0.75 * i, 1.0))
    p.box(-4.9, -3.3, 0.4, 1.0, 'sofa'); p.box(3.3, 4.9, 0.4, 1.0, 'sofa'); p.box(-4.6, -4.0, -1.2, 0.0, 'counter')
    wet(p, 'W', 'BWS'); wet(p, 'E', 'BWS'); core(p, open_=True)
    p.text('lounge', (-3.3, 2.1), 10); p.text('reception', (-4.3, -1.5), 9)
def office(p):
    for sx in (-1, 1): p.wall((sx * AP, 2.9), (sx * 1.1, 2.9), 0.08, [(0.7, 0.85)], glass=True)
    p.box(-3.6, -2.2, 3.3, 3.95, 'desk'); p.rect(-2.9, 4.3, 0.45, 0.45, 'chair'); p.rect(-2.9, 2.95 + 0.25, 0.4, 0.4, 'chair')
    p.box(2.0, 3.6, 3.25, 3.95, 'table')
    for x in (2.4, 3.2):
        for y in (3.0, 4.2): p.rect(x, y, 0.38, 0.38, 'chair')
    p.box(-4.6, -4.0, -0.9, 0.5, 'counter')
    for cx, cy, n in ((-2.8, 1.5, 2), (3.0, 1.4, 4)):
        xs = (cx,) if n == 2 else (cx - 0.7, cx + 0.7)
        for x in xs:
            for dy, cdy in ((-0.35, -0.95), (0.35, 0.95)): p.box(x - 0.7, x + 0.7, cy + dy - 0.35, cy + dy + 0.35, 'desk'); p.rect(x, cy + cdy, 0.4, 0.4, 'chair')
    p.on_wall(3, 1.0, 3.4, 0.5, 'locker'); p.on_wall(3, 3.6, 4.4, 0.6, 'machine'); p.on_wall(3, 4.6, 5.3, 0.6, 'void')
    for s0 in (2.2, 3.8): p.on_wall(4, s0, s0 + 1.4, 0.7, 'desk')
    p.box(AP - 0.65, AP - 0.05, -2.6, -0.9, 'counter')
    wet(p, 'W', 'BW'); wet(p, 'E', 'BW'); core(p, open_=True)
    p.text("boss", (-2.9, 3.55), 9); p.text('meeting', (2.8, 3.6), 9)
def clinic(p):
    for sx in (-1, 1): p.wall((sx * AP, 2.6), (sx * 1.1, 2.6), IW, [(0.75, 0.9)])
    p.box(-2.6, -1.9, 2.9, 4.8, 'medbed'); p.box(1.9, 2.6, 2.9, 4.8, 'medbed'); p.box(-5.0, -3.4, 2.7, 3.15, 'locker'); p.box(3.4, 5.0, 2.7, 3.15, 'locker')
    p.on_wall(2, 0.3, 1.6, 0.6, 'sofa'); p.box(-3.6, -3.0, -0.4, 1.0, 'counter')
    for y in (-0.85, 0.45, 1.75):
        p.box(3.6, 5.5, y, y + 0.85, 'medbed'); p.line((3.5, y - 0.12), (5.5, y - 0.12), '#a58fb8', 2)
    p.wall((2.598, -1.5), (AP, -1.5), IW, [(0.4, 0.9)]); p.on_wall(4, 2.4, 5.6, 0.6, 'steel')
    p.box(-4.9, -3.4, -1.95, -1.45, 'counter'); p.on_wall(3, 0.8, 4.4, 0.45, 'shelf')
    wet(p, 'W', 'BWS', B=True); wet(p, 'E', 'SINK'); core(p, open_=True)
    p.text('treatment', (-3.3, 4.0), 9); p.text('treatment', (3.3, 4.0), 9); p.text('ward', (4.5, -1.2), 9)
    p.text('dispensary', (-3.0, -2.6), 9); p.text('sterilising', (3.0, -2.4), 9); p.text('waiting', (-4.6, -1.0), 9)
def workshop(p):
    p.on_wall(3, 0.4, 5.0, 0.8, 'steel'); p.on_wall(4, 1.5, 6.1, 0.8, 'steel')
    p.on_wall(1, 1.8, 6.0, 0.5, 'rack'); p.on_wall(0, 0.4, 4.7, 0.5, 'rack')
    p.box(-4.2, -2.8, 0.2, 1.0, 'machine'); p.box(-3.9, -3.1, 2.0, 2.8, 'machine'); p.box(2.4, 4.4, 0.6, 2.2, 'machine'); p.box(3.0, 4.2, -1.1, -0.3, 'machine')
    wet(p, 'W', 'BW'); wet(p, 'E', 'SINK'); core(p, open_=True)
    p.text('lathe', (-3.5, 0.6), 9, False, '#fff'); p.text('press', (-3.5, 2.4), 9, False, '#fff'); p.text('suit test rig', (3.4, 1.4), 9, False, '#fff')
    p.text('benches', (-2.6, -4.2), 9); p.text('benches', (2.9, -4.2), 9)
def warehouse(p):
    for x in (-4.9, -3.4): p.box(x, x + 0.6, -1.2, 2.4, 'rack')
    p.box(-2.0, -1.4, 0.4, 3.4, 'rack')
    for x in (2.9, 4.4): p.box(x, x + 0.6, -1.0, 2.2, 'rack')
    p.box(1.3, 3.1, 2.9, 4.5, 'lift'); p.text('L', (2.2, 3.7), 16, True, '#fff')
    for cx, cy in ((-2.2, -4.0), (-1.2, -4.8), (1.4, -4.4), (2.6, -3.5)): p.rect(cx, cy, 0.9, 0.9, 'crate')
    wet(p, 'W', 'BW'); core(p, doors='west', open_=True)
    p.text('goods lift', (2.2, 2.6), 9)
DESIGNS = [('Homes', homes, WD, 'Two flats of 591 sq ft for four. The core is the shared landing: upstairs, each front door opens off its vestibule. Bedroom behind the core, children\'s room on the back wall, a TV facing the sofa.'),
           ('Hostel', hostel, WD + [(1, 0.5, 1.0), (0, 0.5, 1.0)], 'Two 4-bed dorms on one landing (the hostel sheet). Kitchenettes on the street walls, a shared computer on the alley wall; the stair serves both rooms without crossing either.'),
           ('Shop', shop, WD, 'One shop on the whole floor, shopfronts on both streets, gondolas between. Stockrooms behind the bathrooms; the core takes stock and staff to the floors above.'),
           ('Restaurant', restaurant, WD + [(5, 0.17, 1.2)], 'Kitchen at the back round the riser: the scullery SINK and a hand basin B in the west corner, a staff BW in the east; the customer WC sits beside the core. Dining both sides of the core: 24 seats.'),
           ('Bar and card hall', bar, WD, 'Card tables both sides of the core, the bar on the east with a glass-wash SINK behind it, a patrons’ BW on the west, a private card room behind a door on the west. Upstairs: more tables or the owner\'s flat.'),
           ('Brothel', brothel, WD, 'Bars, card halls, baths and brothels are the leisure trades. A brothel: four private rooms with a bed and basin on the back walls, a lounge with a bar and sofas by the doors, reception at the front.'),
           ('Office', office, WD, "The boss's office and a meeting room behind glass either side of the core; open plan in front, records and the safe on the back wall."),
           ('Clinic', clinic, [(2, 0.30, 1.1), (5, 0.1, 1.2)], 'Two treatment rooms either side of the core, a 3-bed ward with curtains, a dispensary; a BWS for patients, a sluice SINK and a hand basin B by the beds; a wide door for stretchers.'),
           ('Workshop', workshop, [(2, 0.30, 1.1), (5, 0.70, 1.8)], 'Benches on the back walls, racks on the front, machines in the middle; a wide door for suits and parts. Farms and plants use the same plan with vats or machines.'),
           ('Warehouse', warehouse, [(2, 0.30, 1.1), (5, 0.25, 2.4)], 'Racks either side, a loading door on the dock side and a goods lift beside the core; the stair is for staff, the lift for pallets.')]
F = lambda s: s
ctx.set_source_rgb(*hexc('#2d2b28')); ctx.rectangle(0, 0, W, 150); ctx.fill()
ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(48); ctx.set_source_rgb(1, 1, 1); ctx.move_to(40, 62); ctx.show_text('Stair cores in every building type')
ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(24); ctx.set_source_rgb(*hexc('#e6e1d6')); ctx.move_to(40, 102)
ctx.show_text('one switchback core in the same place in every hexagon, so any floor stacks on any other; enclosed where two flats share it, open with a balustrade where one trade has the floor  ·  LunarStrike map 1')
ctx.set_font_size(21); ctx.set_source_rgb(*hexc('#9ed3dc')); ctx.move_to(40, 136)
ctx.show_text('wet corners:  BWS basin + WC + shower  ·  BW basin + WC  ·  SINK utility sink, open corner, not a bathroom  ·  B hand basin on a wall')
for i, (name, fn, doors, cap) in enumerate(DESIGNS):
    col, row = i % COLS, i // COLS; ox = 30 + col * PW + PW / 2; oy = TOP + row * PH + 290
    p = Panel(ctx, ox, oy, S); street_ctx(p); hex_floor(p); grid(p)
    fn(p); outer_walls(p, doors); riser(p); door_marks(p, doors)
    n_, bad_ = door_check(p); mark_bad(p, bad_); CHK.append((name, n_, bad_))
    ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(26); ctx.set_source_rgb(*hexc('#111')); ctx.move_to(30 + col * PW + 20, TOP + row * PH + 575); ctx.show_text(name)
    ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(17); ctx.set_source_rgb(*hexc('#333'))
    for j, ln in enumerate(textwrap.wrap(cap, 70)): ctx.move_to(30 + col * PW + 20, TOP + row * PH + 607 + 24 * j); ctx.show_text(ln)
surf.write_to_png('/home/claude/blk/stair cores by building type.png'); print('ok', W, H)
print('door check', sum(c[1] for c in CHK), 'doors', [(c[0], len(c[2])) for c in CHK if c[2]])
