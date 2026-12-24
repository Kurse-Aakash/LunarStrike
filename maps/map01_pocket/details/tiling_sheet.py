import sys, math, textwrap, json, cairocffi as cairo
sys.path.insert(0, '/home/claude/blk/dorm')
from kit import *
CHK = []
st = json.load(open('/home/claude/blk/pocket/out3/stats.json'))
S = 36.0; PW, PH = 700, 720; COLS = 3; TOP = 130
W, H = COLS * PW + 60, TOP + 2 * 790 + 10
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H); ctx = cairo.Context(surf); ctx.set_source_rgb(1, 1, 1); ctx.paint()
def tile(t): return [(0, 0), V(t), V(t + 1)]
def tiles(p, ts, fill): [p.poly(tile(t), fill=fill) for t in ts]
def label_unit(p, at, a, b):
    p.text(a, at, 13, True, '#5a3f6e'); p.text(b, (at[0], at[1] - 0.55), 10, False, '#5a3f6e')
def wall_spoke(p, t, gaps=()): p.wall((0, 0), V(t), IW, gaps)
def outer(p, ts, doors=()):
    g = {}
    for t, pos, w in doors: g.setdefault(t, []).append((pos, w))
    for t in ts: p.wall(*edge(t), WT, g.get(t, []), arcs=False)
def street_tiles(p, ts):
    tiles(p, ts, 'street_unit')
def wetT(p, t, door=True, r0=0.0, r1=3.0):
    a, b = V(t), V(t + 1); da = (a[0] / R, a[1] / R); db = (b[0] / R, b[1] / R)
    pts = [(da[0] * r0, da[1] * r0), (da[0] * r1, da[1] * r1), (db[0] * r1, db[1] * r1), (db[0] * r0, db[1] * r0)] if r0 > 0 else [(0, 0), (da[0] * r1, da[1] * r1), (db[0] * r1, db[1] * r1)]
    p.poly(pts, fill='wet'); p.wall((da[0] * r1, da[1] * r1), (db[0] * r1, db[1] * r1), IW, [(0.5, 0.75)] if door else [])
def doorm(p, pt, ang):
    p.poly([(pt[0] + math.cos(ang) * 0.15, pt[1] + math.sin(ang) * 0.15), (pt[0] + math.cos(ang) * 0.75 - math.sin(ang) * 0.25, pt[1] + math.sin(ang) * 0.75 + math.cos(ang) * 0.25),
            (pt[0] + math.cos(ang) * 0.75 + math.sin(ang) * 0.25, pt[1] + math.sin(ang) * 0.75 - math.cos(ang) * 0.25)], fill='#1d6e3a')
# ---------------------------------------------------------------- panels
def full(p):
    tiles(p, (1, 2, 3), 'unitA'); tiles(p, (4, 5, 0), 'unitB'); grid(p)
    p.wall((0, CORE[3]), (0, 6.5), IW); p.wall((0, 0), (0, -6.5), IW)
    wetT(p, 3); wetT(p, 4); core(p); riser(p)
    outer(p, range(6), [(2, 0.3, 1.1), (5, 0.7, 1.1)]); doorm(p, (-AP, 1.3), 0); doorm(p, (AP, 1.3), math.pi)
    label_unit(p, (-3.1, 0.5), 'UNIT A', '3 tiles'); label_unit(p, (3.1, 0.5), 'UNIT B', '3 tiles')
def half(p):
    street_tiles(p, (4, 5, 0)); tiles(p, (1, 2, 3), 'unitA'); grid(p)
    p.wall((0, 6.5), (0, -6.5), WT, [(0.177, 1.1), (0.602, 0.85), (0.85, 1.1)], arcs=False)
    core(p, doors='south+west', shift=-2.0, dx=1.25)
    outer(p, (1, 2, 3)); doorm(p, (0, 4.2), math.pi); doorm(p, (0, -1.33), math.pi); doorm(p, (0, -4.55), math.pi); 
    label_unit(p, (-3.2, -0.6), 'ONE UNIT', '3 tiles, 591 sq ft'); p.text('AVENUE', (3.0, 4.6), 13, True, '#5a5752')
def arc4(p):
    street_tiles(p, (4, 5)); tiles(p, (0, 1, 2, 3), 'unitA'); grid(p)
    p.wall((0, 0), V(4), WT, [(0.55, 1.1)], arcs=False); p.wall((0, 0), V(0), WT, [(0.6, 1.1)], arcs=False)
    wetT(p, 3); core(p, doors='west+east', rot=60, shift=0.6, open_=True); riser(p)
    outer(p, (0, 1, 2, 3)); doorm(p, (0.0, -3.6), math.pi * 0.17); doorm(p, (3.4, 1.95), -math.pi * 0.33)
    label_unit(p, (-3.6, -0.9), 'ONE UNIT', '4 tiles, 788 sq ft'); p.text('LANTERN ST', (3.2, -2.8), 12, True, '#5a5752')
def arc5(p):
    street_tiles(p, (5,)); tiles(p, (0, 1, 2, 3, 4), 'unitA'); grid(p)
    p.wall((0, 0), V(5), WT, [(0.6, 1.1)], arcs=False); p.wall((0, 0), V(0), WT, [(0.6, 1.1)], arcs=False)
    wetT(p, 3); wetT(p, 4); p.wall((0, 0), (0, -3.0), IW); core(p, doors='west', open_=True); riser(p)
    outer(p, (0, 1, 2, 3, 4)); doorm(p, (3.4, -1.95), math.pi * 0.83); doorm(p, (3.4, 1.95), -math.pi * 0.83)
    label_unit(p, (-3.2, 0.4), 'ONE UNIT', '5 tiles, 985 sq ft'); p.text('STREET', (4.3, 0.0), 11, True, '#5a5752')
def public(p):
    street_tiles(p, (4, 5, 0)); tiles(p, (1, 2, 3), 'unitA'); grid(p)
    rs = 2.6; c = ctx
    p.poly([(rs * math.cos(a * math.pi / 24), rs * math.sin(a * math.pi / 24)) for a in range(48)], fill='spiral', stroke='#7a4a10', lw=1)
    for i in range(14):
        a = math.radians(-40 + 20 * i); p.line((0.35 * math.cos(a), 0.35 * math.sin(a)), (rs * math.cos(a), rs * math.sin(a)), '#7a4a10', 0.8)
    p.poly([(0, 0)] + [(rs * math.cos(math.radians(a)), rs * math.sin(math.radians(a))) for a in range(-45, 46, 5)], fill='land', stroke='#7a4a10')
    for a0 in range(90, 271, 10):
        a = math.radians(a0); b = math.radians(a0 + 10); r_ = rs + 0.08; p.line((r_ * math.cos(a), r_ * math.sin(a)), (r_ * math.cos(b), r_ * math.sin(b)), '#2d2b28', 3)
    p.wall((0, rs), (0, 6.5), WT, [(0.55, 1.1)], arcs=False); p.wall((0, -rs), (0, -6.5), WT, [(0.45, 1.1)], arcs=False)
    outer(p, (1, 2, 3))
    label_unit(p, (-4.3, 1.4), 'ONE UNIT', 'round the stair'); p.text('AVENUE', (3.4, 4.6), 13, True, '#5a5752')
    p.text('S#: public spiral', (0.0, 0.0), 10, True, '#3b2508'); doorm(p, (2.9, 0.0), math.pi)
def section(p):
    """A section through the core of a mixed stack, three floors."""
    S_ = p.S; x0 = -6.0
    for k in range(4):
        y = -6.0 + k * 3.5; p.poly(box(x0, 6.0, y - 0.3, y), fill='#8e8a83', raw=True)
    for k, (lab, col) in enumerate((('SHOP (street floor)', '#a7c98c'), ('FLATS', '#e2d3b8'), ('HOSTEL', '#d4a5c9'))):
        y = -6.0 + k * 3.5; p.poly(box(x0, -1.1, y, y + 3.2), fill=col, raw=True); p.poly(box(1.1, 6.0, y, y + 3.2), fill=col, raw=True)
        p.text(lab, (-3.6, y + 1.6), 13, True, '#3b2f20')
        go = 2.55 / 10; rh = 0.175
        for i in range(10):          # flight 1 (seen in section), flight 2 drawn back
            p.poly(box(-1.0 + go * i * 0.8, -1.0 + go * (i + 1) * 0.8, y, y + rh * (i + 1)), fill='tread', raw=True)
            p.poly(box(1.0 - go * (i + 1) * 0.8, 1.0 - go * i * 0.8, y + 1.75, y + 1.75 + rh * (i + 1)), fill='tread2', raw=True)
        p.poly(box(-1.1, 1.1, y + 1.6, y + 1.75), fill='land', raw=True)
    p.poly(box(-0.12, 0.12, -6.3, 4.5), fill='riser', raw=True)
    p.text('core', (0.0, 5.2), 13, True); p.text('riser', (0.6, -6.9), 11, False, '#2b3338')
PANELS = [('Whole hexagon, two units', full, f"The common case in the map. The core sits on the spoke between the two units' north halves and serves both from one vestibule; the bathrooms sit back to back on the far side of the riser."),
          ('Half hexagon on an avenue', half, f"An avenue takes the other half (in the map, {st['unit_sizes'].get('3', 0)} units are 3 tiles). The core stands outside the unit, against its avenue wall: the unit keeps all three tiles, the stair opens onto the avenue and into the unit, and no WC."),
          ('Four tiles beside a diagonal street', arc4, f"Lantern or Pump Street takes two tiles ({st['unit_sizes'].get('4', 0)} units in the map). The core turns 60° onto the middle spoke and opens only into the unit (its street-side door failed the clearance check); the unit has doors on both street faces."),
          ('Five tiles, one tile of street', arc5, f"One tile is street ({st['unit_sizes'].get('5', 0)} units in the map). The standard core fits as in a whole hexagon but opens only west: its east door would face the street wall."),
          ('Public stair hexagon (S#)', public, 'The map\'s public spirals stand at the centre of a hexagon on an avenue, landing open to the street. The unit wraps round the shaft, with no WC of its own.'),
          ('Section through a mixed stack', section, 'Because the core and the riser stand in the same place in every hexagon, any use can sit over any other: here a shop, flats, then a hostel, one stair and one riser straight up.')]
ctx.set_source_rgb(*hexc('#2d2b28')); ctx.rectangle(0, 0, W, 120); ctx.fill()
ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(48); ctx.set_source_rgb(1, 1, 1); ctx.move_to(40, 62); ctx.show_text('Stair cores and the tile variations')
ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(24); ctx.set_source_rgb(*hexc('#e6e1d6')); ctx.move_to(40, 102)
ctx.show_text('how the core meets each kind of hexagon floor the map makes  ·  LunarStrike map 1')
for i, (name, fn, cap) in enumerate(PANELS):
    col, row = i % COLS, i // COLS; ox = 30 + col * PW + PW / 2; oy = TOP + row * 790 + 280
    p = Panel(ctx, ox, oy, S)
    if fn is not section: hex_floor(p)
    fn(p)
    n_, bad_ = door_check(p); mark_bad(p, bad_); CHK.append((name, n_, bad_))
    ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(26); ctx.set_source_rgb(*hexc('#111')); ctx.move_to(30 + col * PW + 20, oy + 290); ctx.show_text(name)
    ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(17); ctx.set_source_rgb(*hexc('#333'))
    for j, ln in enumerate(textwrap.wrap(cap, 70)): ctx.move_to(30 + col * PW + 20, oy + 322 + 24 * j); ctx.show_text(ln)
surf.write_to_png('/home/claude/blk/stair cores and tile variations.png'); print('ok')
print('door check', sum(c[1] for c in CHK), 'doors', [(c[0], len(c[2])) for c in CHK if c[2]])
