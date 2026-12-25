"""Every building type of the map in every tile variation it occurs in, each with its stair core, furnished by a small
rule-based layout: wall modules along the walls, floor modules in the free floor, around the core, the wet corners and
the doorways."""
import sys, math, json, textwrap, cairocffi as cairo
sys.path.insert(0, '/home/claude/blk/dorm')
from kit import *
from shapely.geometry import Polygon, Point, LineString, box as sbox
from shapely.ops import unary_union
from shapely import affinity
def tri(t): return Polygon([(0, 0), V(t), V(t + 1)])
def rot_pts(pts, deg, shift=0.0):
    a = math.radians(deg); c, s = math.cos(a), math.sin(a)
    return [(x * c - (y + shift) * s, x * s + (y + shift) * c) for x, y in pts]
# ---------------------------------------------------------------- the tile variations
# units: tuples of tiles; street: tiles of street; core: (rot, shift, doors) or 'spiral'; wet: tile per unit; doors: (point, inward angle)
def edge_pt(t, f): a, b = edge(t); return (a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f)
def spoke_pt(t, r): v = V(t); return (v[0] * r / R, v[1] * r / R)
VARIANTS = [
    ('whole', 'Whole hexagon', dict(units=[(1, 2, 3), (4, 5, 0)], street=(), core=dict(rot=0, shift=0.0), wet=[3, 4],
                                    doors=[(edge_pt(2, 0.3), 0.0, 2), (edge_pt(5, 0.7), math.pi, 5)])),
    ('half', 'Half hexagon on an avenue', dict(units=[(1, 2, 3)], street=(4, 5, 0), core=dict(rot=0, shift=-2.0, dx=1.25, outside=True), wet=[],
                                    doors=[(spoke_pt(1, 4.0), math.pi, 's1'), (spoke_pt(4, 4.6), math.pi, 's4')])),
    ('arc4', 'Four tiles, diagonal street', dict(units=[(0, 1, 2, 3)], street=(4, 5), core=dict(rot=60, shift=0.6), wet=[3],
                                    doors=[(spoke_pt(4, 4.2), math.radians(180), 's4'), (spoke_pt(0, 4.2), math.radians(-150), 's0')])),
    ('arc5', 'Five tiles, one tile of street', dict(units=[(0, 1, 2, 3, 4)], street=(5,), core=dict(rot=0, shift=0.0), wet=[3, 4],
                                    doors=[(spoke_pt(5, 4.2), math.radians(150), 's5'), (spoke_pt(0, 4.2), math.radians(-150), 's0')])),
    ('public', 'Round a public spiral (S#)', dict(units=[(1, 2, 3)], street=(4, 5, 0), core='spiral', wet=[],
                                    doors=[(spoke_pt(1, 4.7), math.pi, 's1'), (spoke_pt(4, 4.9), math.pi, 's4')])),
]
# ---------------------------------------------------------------- modules: (length along the wall or x, depth or y), drawing, capacity
def draw_rect(p, cx, cy, w, h, ang, k): p.poly(rect(cx, cy, w, h, math.degrees(ang)), fill=k, stroke='#333', lw=0.7)
def loc(c, ang, dx, dy): return (c[0] + dx * math.cos(ang) - dy * math.sin(ang), c[1] + dx * math.sin(ang) + dy * math.cos(ang))
def m_draw(p, kind, c, ang):
    """ang: the module's x axis (along the wall for wall modules, +y local points away from the wall into the room)."""
    def R_(dx, dy, w, h, k): q = loc(c, ang, dx, dy); draw_rect(p, q[0], q[1], w, h, ang, k)
    if kind == 'bed_d': R_(0, 0, 1.4, 2.0, 'bed'); R_(0, -0.8, 1.3, 0.3, '#f4f4f4')
    elif kind in ('bed_s', 'bunk'): R_(0, 0, 2.0, 0.9, 'bed' if kind == 'bed_s' else 'bunk'); R_(-0.8, 0, 0.3, 0.8, '#f4f4f4')
    elif kind == 'medbed': R_(0, 0, 0.9, 1.9, 'medbed'); p.line(loc(c, ang, -0.55, -0.95), loc(c, ang, -0.55, 0.95), '#a58fb8', 1.5)
    elif kind in ('counter', 'shelf', 'cook', 'bench', 'cabinet', 'rack', 'pipes', 'barc'):
        L, D = MOD[kind][0], MOD[kind][1]; R_(0, 0, L, D, dict(counter='counter', shelf='shelf', cook='machine', bench='steel', cabinet='locker', rack='rack', pipes='riser', barc='bar')[kind])
        if kind == 'barc':
            for i in range(4): R_(-1.1 + 0.73 * i, 0.65, 0.34, 0.34, 'chair')
    elif kind == 'table4':
        R_(0, 0, 1.2, 0.8, 'table')
        for dx, dy in ((-0.3, -0.62), (0.3, -0.62), (-0.3, 0.62), (0.3, 0.62)): R_(dx, dy, 0.36, 0.36, 'chair')
    elif kind == 'table2':
        R_(0, 0, 0.7, 0.7, 'table'); R_(0, -0.55, 0.36, 0.36, 'chair'); R_(0, 0.55, 0.36, 0.36, 'chair')
    elif kind == 'card':
        R_(0, 0, 0.9, 0.9, 'felt')
        for dx, dy in ((0, -0.68), (0, 0.68), (-0.68, 0), (0.68, 0)): R_(dx, dy, 0.34, 0.34, 'chair')
    elif kind == 'desks4':
        for dx in (-0.7, 0.7):
            for dy, cdy in ((-0.35, -0.95), (0.35, 0.95)): R_(dx, dy, 1.4, 0.7, 'desk'); R_(dx, cdy, 0.4, 0.4, 'chair')
    elif kind == 'desks2':
        for dy, cdy in ((-0.35, -0.95), (0.35, 0.95)): R_(0, dy, 1.4, 0.7, 'desk'); R_(0, cdy, 0.4, 0.4, 'chair')
    elif kind == 'counter3':
        R_(0, -0.2, 1.6, 0.4, 'bar'); [R_(-0.55 + 0.55 * i, 0.25, 0.32, 0.32, 'chair') for i in range(3)]
    elif kind == 'tv': R_(0, 0, 1.2, 0.15, '#1f2a33'); R_(0, 0.02, 1.0, 0.06, '#5d8fb3')
    elif kind == 'pcdesk': R_(0, -0.05, 1.2, 0.6, 'desk'); R_(0, -0.2, 0.55, 0.08, '#1f2a33'); R_(0, 0.5, 0.4, 0.4, 'chair')
    elif kind == 'suite':     # a private room: partitions either side and in front, a door into the lounge, a bed and a basin
        L, D = MOD['suite'][0], MOD['suite'][1]
        R_(-0.45, -0.15, 1.95, 1.4, 'bed'); R_(-1.3, -0.15, 0.3, 1.3, '#f4f4f4'); R_(1.15, -0.55, 0.45, 0.4, 'wc')
        a1, a2 = loc(c, ang, -L / 2, -D / 2), loc(c, ang, -L / 2, D / 2); b1, b2 = loc(c, ang, L / 2, -D / 2), loc(c, ang, L / 2, D / 2)
        p.wall(a1, a2, 0.1, arcs=False); p.wall(b1, b2, 0.1, arcs=False); p.wall(a2, b2, 0.1, [(0.85, 0.8)], arcs=False)
    elif kind == 'gondola': R_(0, 0, 1.8, 0.6, 'shelf')
    elif kind == 'till': R_(0, 0, 1.4, 0.6, 'counter')
    elif kind == 'sofa': R_(0, -0.45, 2.0, 0.75, 'sofa'); R_(0, 0.45, 1.0, 0.5, 'table')
    elif kind == 'machine': R_(0, 0, 1.4, 1.0, 'machine')
    elif kind == 'prep': R_(0, 0, 1.6, 0.8, 'steel')
    elif kind == 'vat':
        r = 0.78; p.poly([loc(c, 0, r * math.cos(a * math.pi / 8), r * math.sin(a * math.pi / 8)) for a in range(16)], fill='#7fc9a8', stroke='#333', lw=0.7)
    elif kind == 'skid': R_(0, 0, 1.3, 1.4, 'machine'); R_(0, 0, 0.9, 1.0, 'steel')
    elif kind == 'rackrow': R_(0, 0, 3.0, 0.6, 'rack')
    elif kind == 'lockers': R_(0, 0, 2.0, 0.5, 'locker')
    elif kind == 'chairs': [R_(-0.9 + 0.6 * i, 0, 0.42, 0.42, 'sofa') for i in range(4)]
    elif kind == 'lift': R_(0, 0, 2.0, 2.0, 'lift')
    elif kind == 'basin': R_(0, 0, 0.5, 0.4, '#f7f7f7'); q = loc(c, ang, 0, 0); p.text('B', (q[0], q[1]), 8, True, col='#1f4d5c')
# size (x, y) of the footprint, and the clear space it needs round it
MOD = dict(bed_d=(1.4, 2.0, 0.3), bed_s=(2.0, 0.9, 0.3), bunk=(2.0, 0.9, 0.3), medbed=(0.9, 1.9, 0.3), counter=(1.8, 0.6, 0.4), shelf=(1.8, 0.5, 0.4),
           cook=(1.8, 0.85, 0.4), bench=(1.8, 0.8, 0.4), cabinet=(1.6, 0.5, 0.4), rack=(1.8, 0.6, 0.4), pipes=(1.8, 0.4, 0.3), barc=(3.0, 1.1, 0.4),
           table4=(1.6, 2.0, 0.35), table2=(0.8, 1.9, 0.35), card=(2.1, 2.1, 0.35), desks4=(2.9, 2.5, 0.35), desks2=(1.5, 2.5, 0.35),
           gondola=(1.8, 0.6, 0.55), tv=(1.2, 0.15, 0.3), pcdesk=(1.2, 1.0, 0.35), suite=(3.0, 1.8, 0.95), counter3=(1.6, 0.9, 0.3), till=(1.4, 0.6, 0.4), sofa=(2.0, 1.6, 0.35), machine=(1.4, 1.0, 0.5), prep=(1.6, 0.8, 0.5),
           vat=(1.6, 1.6, 0.45), skid=(1.3, 1.4, 0.45), rackrow=(3.0, 0.6, 0.6), lockers=(2.0, 0.5, 0.3), chairs=(2.4, 0.5, 0.3), lift=(2.0, 2.0, 0.3))
CAP = dict(bed_d=('beds', 2), bed_s=('beds', 1), bunk=('beds', 2), medbed=('beds', 1), table4=('seats', 4), table2=('seats', 2), card=('seats', 4),
           barc=('seats', 4), desks4=('desks', 4), desks2=('desks', 2), vat=('vats', 1), skid=('skids', 1), rackrow=('racks', 1), machine=('machines', 1),
           cook=('cook line m', 1.8), suite=('rooms', 1), counter3=('seats', 3), gondola=('gondolas', 1))
# ---------------------------------------------------------------- the building types: wall modules [(module, max, where)], floor modules [(module, max)]
BATH = {'living_hall': 'BWS for each flat, moved to its middle tile where the hallway crosses the hexagon', 'dorm_hall': 'BWS for each dorm, off the hallway', 'living': 'BWS for each flat', 'dorm': 'BWS for each dorm', 'food': 'BW + scullery sink, B at the kitchen', 'shop': "BW + cleaner's sink", 'leisure': 'BW + glass-wash sink behind the bar', 'brothel': 'two BWS, B in every room', 'office': 'two BW', 'clinic': 'BWS + sluice sink, B at the beds', 'work': 'BW + wash-up sink', 'farm': 'BW + wash-down sink, B at the door', 'plant': 'none (crew floor above)', 'warehouse': 'one BW'}
TYPES = [
    ('living', 'Homes', dict(party=True, fix='BWS', per_unit=True, wall=[('bed_d', 1, 'back'), ('bed_s', 2, 'back'), ('counter', 1, 'any'), ('tv', 1, 'any')], floor=[('table4', 1), ('sofa', 1)]),
     'Flats of 3+ tiles for about 4 people: a double bed and two singles on the quiet walls, a kitchenette, a table, a sofa and a TV.'),
    ('dorm', 'Staff dorms', dict(party=True, fix='BWS', per_unit=True, wall=[('bunk', 2, 'back'), ('counter', 1, 'any'), ('pcdesk', 1, 'any')], floor=[('table4', 1), ('lockers', 1)], beds_per_tile=1.33),
     'Four beds in two double bunks per 3 tiles, a kitchenette, a table, lockers and a shared computer.'),
    ('living_hall', 'Homes on the\ninterstitial hallway', dict(party=True, hall=True, fix='BWS', per_unit=True, wall=[('bed_d', 1, 'back'), ('bed_s', 2, 'back'), ('counter', 1, 'any'), ('tv', 1, 'any')], floor=[('table4', 1), ('sofa', 1)]),
     'The same flats inside a neighbourhood: a 1.4 m residents\u2019 hallway runs in the seam between hexagons, or along the wall between the two flats of a hexagon through a lobby at its centre; each flat has a door onto it. Last column: the residents\u2019 stair hexagon, its stair hall and one flat. Pale strips outside: the hallway carrying on past the corner along the next seam.'),
    ('dorm_hall', 'Dorms on the\ninterstitial hallway', dict(party=True, hall=True, fix='BWS', per_unit=True, wall=[('bunk', 2, 'back'), ('counter', 1, 'any'), ('pcdesk', 1, 'any')], floor=[('table4', 1), ('lockers', 1)], beds_per_tile=1.33),
     'Dorm rooms laid out the same way on a residents\u2019 hallway: bunks on the quiet walls, the door off the hallway, the bathroom moved off it.'),
    ('food', 'Restaurants', dict(fix='BW|SINK', B=True, kitchen=True, wall=[('cook', 3, 'kitchen'), ('bench', 1, 'kitchen')], kfloor=[('prep', 1)], floor=[('table4', 6), ('table2', 4), ('counter3', 2)]),
     'Kitchen in the tile farthest from the street, round the scullery sink in the second wet corner, a hand basin by the line; tables for four and two in the rest.'),
    ('shop', 'Shops', dict(fix='BW|SINK', wall=[('shelf', 8, 'any')], floor=[('till', 1), ('gondola', 6)]),
     'Shelves on every wall, a till by the door, gondolas between.'),
    ('leisure', 'Bars and card halls', dict(fix='BW|SINK', wall=[('barc', 1, 'back'), ('shelf', 2, 'back')], floor=[('card', 6)]),
     'Bars, card halls, baths, brothels: the leisure trades. The bar on a back wall with stools, card tables in the rest; a bathhouse puts tubs where the tables are.'),
    ('brothel', 'Brothels', dict(fix='BWS|BWS', wall=[('suite', 6, 'any'), ('barc', 1, 'any')], floor=[('till', 1), ('sofa', 2)]),
     'Bars, card halls, baths, brothels: the leisure trades. A brothel puts private rooms with a bed and basin on the back walls, a lounge with a bar and sofas by the door.'),
    ('office', 'Offices', dict(fix='BW|BW', wall=[('cabinet', 4, 'back')], floor=[('till', 1), ('desks4', 3), ('desks2', 2)]),
     'Records on the back walls, reception by the door, desks in fours and twos.'),
    ('clinic', 'Clinics', dict(fix='BWS|SINK', B=True, wall=[('medbed', 5, 'back'), ('cabinet', 1, 'any')], floor=[('till', 1), ('chairs', 1)]),
     'Beds with curtains on the back walls, a reception desk and waiting chairs by the door.'),
    ('work', 'Workshops', dict(fix='BW|SINK', wall=[('bench', 5, 'back'), ('rack', 3, 'any')], floor=[('machine', 4)]),
     'Benches on the back walls, racks on the front, machines in the middle.'),
    ('farm', 'Farms', dict(fix='BW|SINK', B=True, wall=[('rack', 4, 'any')], floor=[('vat', 8)]),
     'Fish tanks or algae vats on the floor, feed and filter racks on the walls.'),
    ('plant', 'Utility plants', dict(fix='-', wall=[('pipes', 6, 'any')], floor=[('skid', 8)]),
     'Scrubber skids or electrolysers on the floor, pipe runs on the walls; no WC on a machine floor, the crew use the shift-bunk floor above.'),
    ('warehouse', 'Warehouses', dict(fix='BW|-', wall=[('rack', 6, 'any')], floor=[('lift', 1), ('rackrow', 6)]),
     'Racks on the walls and in rows, a goods lift to the bulk store below; the stair is for staff.'),
]
# ---------------------------------------------------------------- layout one floor
HEXP = Polygon(HEX)
OUTSIDE = sbox(-30, -30, 30, 30).difference(HEXP)
def core_geom(cs):
    def T(pts): return affinity.translate(Polygon(rot_pts(pts, cs['rot'], cs['shift'])), cs.get('dx', 0.0), 0)
    x0, x1, y0 = -1.1, 1.1, 0.2
    sides = dict(west=T([(x0 - 0.98, y0 + 0.04), (x0 - 0.08, y0 + 0.04), (x0 - 0.08, y0 + 0.89), (x0 - 0.98, y0 + 0.89)]),
                 east=T([(x1 + 0.08, y0 + 0.04), (x1 + 0.98, y0 + 0.04), (x1 + 0.98, y0 + 0.89), (x1 + 0.08, y0 + 0.89)]),
                 south=T([(-0.37, y0 - 0.98), (0.37, y0 - 0.98), (0.37, y0 - 0.08), (-0.37, y0 - 0.08)]))
    return T([(-1.1, 0.2), (1.1, 0.2), (1.1, 4.85), (-1.1, 4.85)]), sides
def choose_core_doors(cs, U, street, wets):
    """A side gets a door only if the 0.9 m in front of it is clear floor: inside the unit for an inside core; for a core
    outside the unit, one side into the unit (through a door in the unit's wall) and one onto the street."""
    poly, sides = core_geom(cs); allu = unary_union(U); wetu = unary_union([w[1] for w in wets]) if wets else None
    def clear_in(z, reg): return reg.buffer(-0.03).contains(z) and (wetu is None or not z.intersects(wetu))
    if not cs.get('outside'):
        ok = [k for k, z in sides.items() if clear_in(z, allu)]
        return ok, []
    into = [k for k, z in sides.items() if z.intersects(allu) and allu.buffer(0.3).contains(z) and not z.intersects(wetu or Polygon())]
    out_ = [k for k, z in sides.items() if street.buffer(-0.03).contains(z) and not z.intersects(allu)]
    return (into[:1] + out_[:1]), [sides[k] for k in into[:1]]
def slide_doors(v, U, street, solids):
    """Each outer door needs 0.9 m clear on both sides; a door that fails slides along its wall until it is clear."""
    allu = unary_union(U); out = []; moved = 0
    outside = unary_union([street, OUTSIDE])
    for d_ in v['doors']:
        pt, an, where = d_[:3]; wd = d_[3] if len(d_) > 3 else 1.1
        if isinstance(where, int): a, b = edge(where)
        else: a, b = (0.0, 0.0), V(int(where[1:]))
        L = math.dist(a, b); u = ((b[0] - a[0]) / L, (b[1] - a[1]) / L); s0 = math.dist(a, pt)
        def zones(s):
            c = (a[0] + u[0] * s, a[1] + u[1] * s); n = (-u[1], u[0]); res = []
            for sg in (1, -1):
                res.append(Polygon([(c[0] + u[0] * da + n[0] * sg * dd, c[1] + u[1] * da + n[1] * sg * dd) for da, dd in ((-0.49, 0.16), (0.49, 0.16), (0.49, 1.05), (-0.49, 1.05))]))
            return c, res
        best = None
        for k_ in range(0, 17):
            for s in ((s0 + 0.25 * k_), (s0 - 0.25 * k_)):
                if s < 0.7 or s > L - 0.7: continue
                c, zs = zones(s)
                inside = [z for z in zs if z.centroid.within(allu)]; outz = [z for z in zs if not z.centroid.within(allu)]
                if len(inside) != 1 or len(outz) != 1: continue
                if not allu.buffer(-0.03).contains(inside[0]) or any(inside[0].intersects(g) for g in solids): continue
                if not outside.buffer(-0.03).contains(outz[0]) or any(outz[0].intersects(g) for g in solids): continue
                best = c; break
            if best: break
        if best and math.dist(best, pt) > 0.01: moved += 1
        q = best or pt; n = (-u[1], u[0])
        if not Point(q[0] + n[0] * 0.3, q[1] + n[1] * 0.3).within(allu): n = (-n[0], -n[1])
        out.append((q, math.atan2(n[1], n[0]), where, wd))
    return out, moved
def wet_chord(t, v):
    # the front wall of a wet corner: its two ends and the unit normal pointing out of the corner
    r1 = 4.6 if v['core'] == 'spiral' else 3.0; a, b = V(t), V(t + 1)
    A = (a[0] / R * r1, a[1] / R * r1); B_ = (b[0] / R * r1, b[1] / R * r1)
    m = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2); mm = math.hypot(*m); return A, B_, (m[0] / mm, m[1] / mm)
HALL_W = 1.4; LOBBY_R = 1.8; import os; NOCH = os.environ.get('NOCH') == '1'
def hallify(key, v):
    # the residents' hallway in a tile variation: a strip 0.7 m each side of a seam (an outer edge shared with the next
    # hexagon) or of the dividing wall of a hexagon of two flats, through a lobby at its centre
    v = dict(v); v['street'] = tuple(v['street']); hexp = HEXP
    if key == 'whole':
        line = [V(1), (0.0, 0.0), V(4)]; v['wet'] = [2, 5]; v['wet_r0'] = LOBBY_R + 0.15
        v['doors'] = []                   # inside the block: each flat's way in is its hallway door
        lobby = Polygon([(LOBBY_R * math.cos(math.radians(30 + 60 * i)), LOBBY_R * math.sin(math.radians(30 + 60 * i))) for i in range(6)])
    elif key == 'public':             # the residents' stair hexagon: the stair hall is the half beside the stair
        v.update(units=[(1, 2, 3)], street=(), core='hspiral', wet=[2], wet_r0=1.9, hall_tiles=(4, 5, 0),
                 doors=[(edge_pt(0, 0.5), 0.0, 0), ((0.0, -(1.75 + 0.55 * (R - 1.75))), math.pi, 'h', 0.9)])
        line = list(edge(5)); lobby = None
    else:
        t = dict(half=2, arc4=1, arc5=2)[key]; line = list(edge(t)); lobby = None
        if key == 'half': v['doors'] = [d for d in v['doors'] if d[2] != 's4']      # the hallway door is its second way in: the quiet wall gets the beds
    # one path, mitred at its bends: in along the next seam, through this hexagon, out along the seam beyond
    a, b = line[0], line[-1]
    path = [(a[0] * 1.12, a[1] * 1.12)] + line + [(b[0] * 1.12, b[1] * 1.12)]
    full = LineString(path).buffer(HALL_W / 2, cap_style=2, join_style=2)
    if lobby is not None: full = unary_union([full, lobby])
    v['corr_full'] = full; v['corr'] = full.intersection(hexp)
    from chamfer import chamfer_corr                 # no spiked room corners against the hallway
    if not NOCH: v['corr'], _ = chamfer_corr(v['corr'], [unary_union([tri(t) for t in u_]) for u_ in v['units']])
    v['corr_full'] = unary_union([v['corr_full'], v['corr']])
    return v
def layout(var, typ, mode='multi'):
    v = dict(var); spec = typ
    if spec.get('hall') and not v.get('corr_given'): v = hallify(v.get('_key'), v)     # a cluster drawing passes its own hallway
    units = v['units']
    if not spec.get('party') and len(units) > 1: units = [tuple(t for u in units for t in u)]          # one trade: one open floor
    U = [unary_union([tri(t) for t in u]) for u in units]
    street = unary_union([tri(t) for t in v['street']] + [OUTSIDE]) if v['street'] else OUTSIDE
    wets0 = []
    for t in v['wet']:
        a, b = V(t), V(t + 1); r0, r1 = (2.9, 4.6) if v['core'] == 'spiral' else (v['wet_r0'], max(3.0, v['wet_r0'] + 2.6)) if v.get('wet_r0') else (0.0, 3.0)
        da = (a[0] / R, a[1] / R); db = (b[0] / R, b[1] / R)
        pts = [(da[0] * r0, da[1] * r0), (da[0] * r1, da[1] * r1), (db[0] * r1, db[1] * r1), (db[0] * r0, db[1] * r0)] if r0 else [(0, 0), (da[0] * r1, da[1] * r1), (db[0] * r1, db[1] * r1)]
        m = ((da[0] + db[0]) / 2 * (r1 + 0.6), (da[1] + db[1]) / 2 * (r1 + 0.6))
        wets0.append((t, Polygon(pts), Point(m).buffer(0.75)))
    core_doors, core_unit_zones = [], []
    if v['core'] == 'spiral':
        core_poly = Point(0, 0).buffer(2.75, 32); core_clear = Point(0, 0).buffer(2.9, 32)
    elif v['core'] == 'hspiral':
        core_poly = Point(0, 0).buffer(1.6, 32); core_clear = Point(0, 0).buffer(1.75, 32)
    elif mode == 'single' or v['core'] is None:
        core_poly = Polygon(); core_clear = Polygon(); v['core'] = None
    else:
        cs = v['core']; core_poly, sides = core_geom(cs)
        v['_open'] = len(units) == 1 and not cs.get('outside')          # one unit: an open stair with a balustrade
        core_doors, core_unit_zones = choose_core_doors(cs, U, street, wets0)
        if cs.get('outside'):        # the unit's wall gets a door where the core's vestibule meets it
            for k_ in core_doors:
                z = sides[k_]
                if z.intersects(unary_union(U)):
                    cpt = z.centroid; best = None
                    for s_ in range(6):
                        if ((s_ - 1) % 6 in v['street']) != (s_ in v['street']):
                            a, b = (0.0, 0.0), V(s_); L_ = math.dist(a, b); u = ((b[0] - a[0]) / L_, (b[1] - a[1]) / L_)
                            tt = max(0.6, min(L_ - 0.6, (cpt.x - a[0]) * u[0] + (cpt.y - a[1]) * u[1])); q = (a[0] + u[0] * tt, a[1] + u[1] * tt)
                            if best is None or math.dist(q, (cpt.x, cpt.y)) < best[0]: best = (math.dist(q, (cpt.x, cpt.y)), q, s_)
                    v['doors'] = list(v['doors']) + [(best[1], 0.0, 's%d' % best[2], 0.85)]
        core_clear = unary_union([core_poly.buffer(0.1)] + [sides[k_].buffer(0.1) for k_ in core_doors])
    solids = [core_poly] if not core_poly.is_empty else []
    fixed = [d for d in v['doors'] if len(d) > 3 and d[3] == 0.85]
    inner = [d for d in v['doors'] if d[2] == 'h']          # the flat's door into the stair hall stays where it is
    rest = [d for d in v['doors'] if d not in fixed and d not in inner]
    rest, moved = slide_doors(dict(v, doors=rest), U, street, solids + [w[1] for w in wets0])
    rest = list(rest) + inner
    allu_ = unary_union(U); fx = []
    for d_ in fixed:          # the vestibule door: point it into the unit
        q = d_[0]; s_ = int(d_[2][1:]); u = (V(s_)[0] / R, V(s_)[1] / R); n = (-u[1], u[0])
        if not Point(q[0] + n[0] * 0.3, q[1] + n[1] * 0.3).within(allu_): n = (-n[0], -n[1])
        fx.append((q, math.atan2(n[1], n[0]), d_[2], d_[3]))
    v['doors'] = fx + rest; v['_core_doors'] = '+'.join(core_doors) if core_doors else ''; v['_moved'] = moved
    if v.get('corr') is not None:
        corr = v['corr']; hd = []
        for ui, u in enumerate(U):
            best = None
            for g in (getattr(corr, 'geoms', None) or [corr]):
                cs = list(g.exterior.coords)
                for a, b in zip(cs, cs[1:]):
                    Lw = math.dist(a, b)
                    if Lw < 1.4: continue
                    m = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2); n = (-(b[1] - a[1]) / Lw, (b[0] - a[0]) / Lw)
                    q = (m[0] + n[0] * 0.3, m[1] + n[1] * 0.3)
                    if not u.contains(Point(q)): n = (-n[0], -n[1]); q = (m[0] + n[0] * 0.3, m[1] + n[1] * 0.3)
                    if not u.contains(Point(q)) or HEXP.exterior.distance(Point(m)) < 0.2: continue
                    sc_ = Lw - 0.5 * math.hypot(*m) / R
                    # the door sits near the lobby end of the wall, leaving the far corner of the flat clear to furnish
                    e0, e1 = (a, b) if math.hypot(*a) <= math.hypot(*b) else (b, a)
                    f_ = 0.5 if v.get('hdoor_mid') else min(0.5, 1.2 / Lw); md = (e0[0] + (e1[0] - e0[0]) * f_, e0[1] + (e1[1] - e0[1]) * f_)
                    if best is None or sc_ > best[0]: best = (sc_, a, b, md, math.atan2(n[1], n[0]))
            if best: hd.append(best[1:])
        v['hdoors'] = hd
        v['doors'] = list(v['doors']) + [(m, ang, 'hall', 0.9) for a, b, m, ang in hd]
    codes = typ.get('fix', 'BW').split('|')
    wets = [w for i, w in enumerate(wets0) if codes[min(i, len(codes) - 1)] != '-']
    wcodes = [c_ for i, c_ in enumerate(codes[min(i, len(codes) - 1)] for i in range(len(wets0))) if c_ != '-']
    door_zones = [Point(d_[0][0] + math.cos(d_[1]) * 0.6, d_[0][1] + math.sin(d_[1]) * 0.6).buffer(0.8 if d_[2] == 'hall' else 1.0) for d_ in v['doors']]   # a 1.5 m clear circle inside each door
    blocked = unary_union([core_clear] + [w[1].buffer(0.06) for w in wets] + [w[2] for w in wets] + door_zones + ([v['corr'].buffer(0.16)] if v.get('corr') is not None else []))
    placed = []           # (kind, centre, ang, polygon)
    out = dict(units=U, core=core_poly, wets=wets, placed=placed, kitchen=None, v=v, wcodes=wcodes)
    for (t, wp, _), c_ in zip(wets, wcodes):        # B: a hand basin on the outside of the bathroom wall, once per floor
        if not spec.get('B') or c_ not in ('BW', 'BWS') or any(m_[0] == 'basin' for m_ in placed): continue
        A, Bq, outw = wet_chord(t, v)
        q = (A[0] + (Bq[0] - A[0]) * 0.27 + outw[0] * 0.3, A[1] + (Bq[1] - A[1]) * 0.27 + outw[1] * 0.3)
        ang = math.atan2(Bq[1] - A[1], Bq[0] - A[0]); placed.append(('basin', q, ang, Polygon(rect(q[0], q[1], 0.5, 0.4, math.degrees(ang)))))
    for ui, u in enumerate(U):
        free = u.buffer(-0.16).difference(blocked)
        kitchen = None
        if spec.get('kitchen'):
            ts = units[ui]; far = max(ts, key=lambda t: min(math.dist(((V(t)[0] + V(t + 1)[0]) / 3, (V(t)[1] + V(t + 1)[1]) / 3), d[0]) for d in v['doors']))
            if len(ts) <= 3:          # a small unit: the kitchen is a strip along the far wall, the rest stays dining
                a_, b_ = edge(far); band = Polygon([a_, b_, (b_[0] * 0.62, b_[1] * 0.62), (a_[0] * 0.62, a_[1] * 0.62)])
                kitchen = band.intersection(u)
            else: kitchen = unary_union([tri(far)] + [w[1] for w in wets][:1]).intersection(u)
            out['kitchen'] = kitchen
        # the walls of this unit: outer hexagon edges of its tiles, and the spokes it shares with street tiles
        segs = []
        for t in units[ui]:
            segs.append((V(t), V(t + 1), 'outer', t))
            for s_, nb in ((t, (t - 1) % 6), ((t + 1) % 6, (t + 1) % 6)):
                if nb in v['street']: segs.append(((0, 0), V(s_), 'street', t))
        if v.get('corr') is not None:     # the hallway's walls on this unit's side are walls to furnish against too
            for g in (getattr(v['corr'], 'geoms', None) or [v['corr']]):
                cs = list(g.exterior.coords)
                for a, b in zip(cs, cs[1:]):
                    Lw = math.dist(a, b)
                    if Lw < 1.2: continue
                    m = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2); n_ = (-(b[1] - a[1]) / Lw * 0.3, (b[0] - a[0]) / Lw * 0.3)
                    if u.contains(Point(m[0] + n_[0], m[1] + n_[1])) or u.contains(Point(m[0] - n_[0], m[1] - n_[1])): segs.append((a, b, 'hallw', units[ui][0]))
        def fits(poly, region, gap):
            if not region.buffer(1e-6).contains(poly): return False
            return all(not poly.buffer(gap).intersects(q[3]) for q in placed)
        def wall_mods(mod, n, where):
            L, D, gap = MOD[mod]; got = 0
            for a, b, kind_, t in segs:
                if where == 'back' and kind_ == 'street': continue
                if where == 'back' and kind_ == 'hallw' and any(Point(d[0]).distance(LineString([a, b])) < 0.6 for d in v['doors']): continue
                if where == 'back' and kind_ != 'hallw' and any(Point(d[0]).distance(Polygon([a, b, (0, 0)]).boundary) < 0.3 for d in v['doors']): continue
                if where == 'kitchen' and (kitchen is None or not tri(t).buffer(0.05).contains(Polygon([a, b, ((a[0] + b[0]) / 2 * 0.9, (a[1] + b[1]) / 2 * 0.9)]))): continue
                Lw = math.dist(a, b); d = ((b[0] - a[0]) / Lw, (b[1] - a[1]) / Lw); nrm = (-d[1], d[0])
                mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
                if nrm[0] * (0 - mid[0]) + nrm[1] * (0 - mid[1]) < 0 and kind_ == 'outer': nrm = (-nrm[0], -nrm[1])
                if kind_ in ('street', 'hallw'):
                    cen = u.centroid; 
                    if nrm[0] * (cen.x - mid[0]) + nrm[1] * (cen.y - mid[1]) < 0: nrm = (-nrm[0], -nrm[1])
                ang = math.atan2(d[1], d[0])
                if nrm[0] * -math.sin(ang) + nrm[1] * math.cos(ang) < 0: ang += math.pi; 
                s = 0.25
                region = free if where != 'kitchen' else free.intersection(kitchen)
                while s + L < Lw - 0.2 and got < n:
                    c = (a[0] + d[0] * (s + L / 2) + nrm[0] * (0.18 + D / 2), a[1] + d[1] * (s + L / 2) + nrm[1] * (0.18 + D / 2))
                    poly = affinity.rotate(sbox(c[0] - L / 2, c[1] - D / 2, c[0] + L / 2, c[1] + D / 2), math.degrees(ang), origin=c)
                    if mod == 'suite':        # a room keeps a clear apron in front of its door
                        poly = affinity.rotate(sbox(c[0] - L / 2, c[1] - D / 2, c[0] + L / 2, c[1] + D / 2 + 0.9), math.degrees(ang), origin=c)
                    if fits(poly, region, 0.05): placed.append((mod, c, ang, poly)); got += 1; s += L + 0.15
                    else: s += 0.15
                if got >= n: return
        def array_mods(mod, n, region):
            """Plant, tanks and rack rows go in a regular array: rows parallel to one of the hexagon's sides or spokes, one pitch,
            whole unbroken runs of two or more (a lone unit reads as clutter), the lattice with the most units in such runs wins."""
            L, D, gap = MOD[mod]; px, py = L + 0.9, D + 1.0
            best = None; minx, miny, maxx, maxy = region.bounds; cx_, cy_ = region.centroid.x, region.centroid.y
            for ang in (0.0, 30.0, 60.0, 90.0, 120.0, 150.0):
                a = math.radians(ang); ca, sa = math.cos(a), math.sin(a)
                for ox in [i * 0.3 for i in range(int(px / 0.3) + 1)]:
                    for oy in [j * 0.3 for j in range(int(py / 0.3) + 1)]:
                        rows = {}
                        for i in range(-8, 9):
                            for j in range(-8, 9):
                                lx, ly = ox + i * px, oy + j * py
                                q = (cx_ + lx * ca - ly * sa, cy_ + lx * sa + ly * ca)
                                if not (minx - 1 < q[0] < maxx + 1 and miny - 1 < q[1] < maxy + 1): continue
                                poly = affinity.rotate(sbox(q[0] - L / 2, q[1] - D / 2, q[0] + L / 2, q[1] + D / 2), ang, origin=q)
                                if fits(poly, region, gap): rows.setdefault(j, []).append((i, q, poly))
                        runs = []
                        for j, rr in rows.items():
                            rr.sort(key=lambda e: e[0]); cur = [rr[0]]
                            for e in rr[1:]:
                                if e[0] == cur[-1][0] + 1: cur.append(e)
                                else: runs.append((j, cur)); cur = [e]
                            runs.append((j, cur))
                        long_ = sorted([r for r in runs if len(r[1]) >= 2], key=lambda r: (-len(r[1]), r[0]))
                        pool = long_ or sorted(runs, key=lambda r: (-len(r[1]), r[0]))[:1]
                        sel = []
                        for j, rr in pool:
                            if len(sel) >= n: break
                            take = rr[:n - len(sel)]
                            if len(take) == 1 and sel: break          # never end on a lone unit
                            sel.append((j, take))
                        cnt = sum(len(t) for _, t in sel)
                        xs = [e[1][0] for _, t in sel for e in t] or [0]; ys = [e[1][1] for _, t in sel for e in t] or [0]
                        sc = (-cnt, len(sel), round(max(xs) - min(xs) + max(ys) - min(ys), 1))
                        if best is None or sc < best[0]: best = (sc, ang, sel)
            if not best: return
            _, ang, sel = best
            for j, take in sel:
                for i, q, poly in take: placed.append((mod, q, math.radians(ang), poly))
                if mod == 'skid' and len(take) >= 2:          # a pipe header along the run, overhead
                    d = (math.cos(math.radians(ang)), math.sin(math.radians(ang)))
                    q0, q1 = take[0][1], take[-1][1]
                    out.setdefault('hdrs', []).append(((q0[0] - d[0] * L / 2, q0[1] - d[1] * L / 2), (q1[0] + d[0] * L / 2, q1[1] + d[1] * L / 2)))
        def floor_mods(mod, n, region):
            if mod in ('skid', 'vat', 'rackrow'): return array_mods(mod, n, region)
            L, D, gap = MOD[mod]; got = 0
            minx, miny, maxx, maxy = region.bounds
            cand = []
            y = miny + 0.2
            while y < maxy:
                x = minx + 0.2
                while x < maxx:
                    cand.append((x, y)); x += 0.25
                y += 0.25
            anchor = v['doors'][0][0] if mod in ('till', 'chairs') else (u.centroid.x, u.centroid.y)
            cand.sort(key=lambda q: math.dist(q, anchor) if mod in ('till', 'chairs', 'lift') else (round(-q[1] / 1.2), q[0]))
            for q in cand:
                if got >= n: break
                for ang in ((0.0, math.pi / 2) + ((math.pi / 6, math.pi / 3, 2 * math.pi / 3, 5 * math.pi / 6) if mod in ('table4', 'table2', 'sofa') else ())):
                    poly = affinity.rotate(sbox(q[0] - L / 2, q[1] - D / 2, q[0] + L / 2, q[1] + D / 2), math.degrees(ang), origin=q)
                    if fits(poly, region, gap): placed.append((mod, q, ang, poly)); got += 1; break
        BEDS = ('bed_s', 'bed_d', 'bunk')
        wall_list = list(spec['wall'])
        if spec.get('per_unit'):          # homes and dorms: beds, then the table, then the small wall items in what is left
            wall_list = [w for w in wall_list if w[0] in BEDS] + [('__floor_table__', 0, '')] + [w for w in wall_list if w[0] not in BEDS]
        table_done = False
        for mod, n, where in wall_list:
            if mod == '__floor_table__':
                for fm, fn in spec['floor']:
                    if fm in ('table4',):
                        before = len(placed); floor_mods(fm, fn, free)
                        if len(placed) == before: floor_mods('table2', fn, free)
                        table_done = True
                continue
            nn = n
            if spec.get('per_unit') and mod in ('bunk',): nn = max(1, int(len(units[ui]) * 4 / 3 / 2 + 1e-9))     # 4 beds per 3 tiles, whole bunks, rounded down
            before = sum(1 for q in placed if q[0] == mod)
            wall_mods(mod, nn, where)
            miss = nn - (sum(1 for q in placed if q[0] == mod) - before)
            if miss > 0 and where == 'back': wall_mods(mod, miss, 'any')                  # no quiet wall left: any wall
            miss = nn - (sum(1 for q in placed if q[0] == mod) - before)
            if miss > 0 and mod in ('bed_s', 'bed_d', 'bunk'): floor_mods(mod, miss, free)  # still short: free-standing
        if kitchen is not None:
            for mod, n in spec.get('kfloor', []): floor_mods(mod, n, free.intersection(kitchen))
            dining = free.difference(kitchen.buffer(0.4))
        else: dining = free
        for mod, n in spec['floor']:
            if table_done and mod == 'table4': continue
            nn = n
            if spec.get('per_unit') is None and mod in ('desks4', 'gondola', 'card', 'vat', 'skid', 'rackrow', 'machine', 'table4', 'table2'):
                nn = n
            before = len(placed)
            floor_mods(mod, nn, dining)
            if mod == 'table4' and len(placed) == before: floor_mods('table2', nn, dining)     # no room for four: a table for two
    return out
# ---------------------------------------------------------------- draw
def clipw(a, b, corr):
    # a wall stops at the hallway's edge
    if corr is None: return [(a, b)]
    ln = LineString([a, b]).difference(corr.buffer(0.01))      # a hair wider, so a wall lying on its edge goes too
    return [tuple(g.coords)[::len(g.coords) - 1] for g in (getattr(ln, 'geoms', None) or [ln]) if not g.is_empty and g.length > 0.05]
def draw_floor(p, var, typ, key, mode='multi'):
    L_ = layout(dict(var, _key=key), typ, mode); v = L_['v']; corr = v.get('corr')
    for t in v['street']: p.poly([(0, 0), V(t), V(t + 1)], fill='street_unit')
    for t in v.get('hall_tiles', ()): p.poly([(0, 0), V(t), V(t + 1)], fill='#d9bf8e')
    for u in L_['units']:
        for geom in (getattr(u, 'geoms', None) or [u]): p.poly(list(geom.exterior.coords), fill='floor')
    if L_['kitchen'] is not None and not L_['kitchen'].is_empty:
        for geom in (getattr(L_['kitchen'], 'geoms', None) or [L_['kitchen']]): p.poly(list(geom.exterior.coords), fill='kitchen')
    for t in range(6):
        if t not in v['street']: p.line((0, 0), V(t), '#cdbfa6', 0.6, [3, 3])
    if corr is not None:              # the hallway: its floor here, and where it carries on into the next hexagon
        for g in (getattr(v['corr_full'], 'geoms', None) or [v['corr_full']]): p.poly(list(g.exterior.coords), fill='#efe2c8')
        for g in (getattr(v['corr_full'], 'geoms', None) or [v['corr_full']]):      # its walls beyond this hexagon, the far ends open: it carries on
            cs = list(g.exterior.coords)
            for a, b in zip(cs, cs[1:]):
                m = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
                if HEXP.buffer(-0.02).contains(Point(m)) or math.hypot(*m) > R * 1.06 and abs(math.dist(a, b) - HALL_W) < 0.05: continue
                for a_, b_ in clipw(a, b, HEXP.buffer(0.02)): p.line(a_, b_, '#9c9182', 2.2)
        for g in (getattr(corr, 'geoms', None) or [corr]): p.poly(list(g.exterior.coords), fill='#d9bf8e')
    for mod, c, ang, poly in L_['placed']: m_draw(p, mod, c, ang)
    for q0, q1 in L_.get('hdrs', []): p.line(q0, q1, '#5d6b75', 3.2)
    for i, (t, wp, _) in enumerate(L_['wets']):
        fx = L_['wcodes'][i]; a, b = V(t), V(t + 1); m = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        p.poly(list(wp.exterior.coords), fill='steelfloor' if fx == 'SINK' else 'wet')
        r_in = 2.9 if v['core'] == 'spiral' else v.get('wet_r0', 0.0); mm = math.hypot(*m); ang_m = math.degrees(math.atan2(m[1], m[0]))
        def at(r): return (m[0] / mm * r, m[1] / mm * r)
        A, Bq, outw = wet_chord(t, v); ang_c = math.degrees(math.atan2(Bq[1] - A[1], Bq[0] - A[0]))
        def on_ch(f_, off): return (A[0] + (Bq[0] - A[0]) * f_ + outw[0] * off, A[1] + (Bq[1] - A[1]) * f_ + outw[1] * off)
        if fx in ('BW', 'BWS'):
            q = at(r_in + 0.8); p.poly(rect(q[0], q[1], 0.4, 0.5, ang_m), fill='wc', stroke='#333', lw=0.6)
            q = on_ch(0.27, -0.3); p.poly(rect(q[0], q[1], 0.5, 0.4, ang_c), fill='#f7f7f7', stroke='#333', lw=0.6)
        if fx == 'BWS': q = at(r_in + 1.7); p.poly(rect(q[0], q[1], 0.75, 0.75, ang_m), fill='shower', stroke='#333', lw=0.6)
        if fx == 'SINK': q = at(r_in + 1.4); p.poly(rect(q[0], q[1], 1.2, 0.6, ang_m + 90), fill='steel', stroke='#333', lw=0.6)
        p.text(fx, on_ch(0.74, -0.5), 9, True, col='#1f4d5c')
        if fx == 'SINK': continue          # an open corner: no walls, no door
        p.wall(A, Bq, IW, [(0.5, 0.75)], arcs=False)
        for s_, nt in ((t, (t - 1) % 6), ((t + 1) % 6, (t + 1) % 6)):     # wet room sides inside the unit
            if any(nt in u for u in v['units']) and not (typ.get('party') and len(v['units']) > 1 and (nt in v['units'][1]) != (t in v['units'][1])):
                vv = V(s_); r1 = 4.6 if v['core'] == 'spiral' else max(3.0, r_in + 2.6) if r_in else 3.0
                for a_, b_ in clipw((vv[0] / R * r_in, vv[1] / R * r_in), (vv[0] / R * r1, vv[1] / R * r1), corr): p.wall(a_, b_, IW, arcs=False)
    # walls: outer edges of unit tiles, spoke walls against the street (with the doors), party walls
    unit_tiles = {t for u in v['units'] for t in u}
    gaps_outer = {}; gaps_spoke = {}
    for d_ in v['doors']:
        pt, an, where = d_[:3]; wd = d_[3] if len(d_) > 3 else 1.1
        if where in ('hall', 'h'): continue          # hallway doors are drawn with the hallway
        if isinstance(where, int): gaps_outer.setdefault(where, []).append((pt, wd))
        else: gaps_spoke.setdefault(int(where[1:]), []).append((pt, wd))
    for t in sorted(unit_tiles | set(v.get('hall_tiles', ()))):
        a, b = edge(t)
        for a_, b_ in clipw(a, b, corr):
            Lp = math.dist(a_, b_); g = [(math.dist(a_, q) / Lp, wd) for q, wd in gaps_outer.get(t, []) if Point(q).distance(LineString([a_, b_])) < 0.05]
            p.wall(a_, b_, WT, g, arcs=False)
    for s_ in range(6):
        l, r = (s_ - 1) % 6, s_
        if (l in unit_tiles) != (r in unit_tiles) and not (set((l, r)) & set(v.get('hall_tiles', ()))):
            r0 = 2.9 if v['core'] == 'spiral' else 0.0; a = (V(s_)[0] * r0 / R, V(s_)[1] * r0 / R); b = V(s_)
            g = [(math.dist(a, q) / math.dist(a, b), wd) for q, wd in gaps_spoke.get(s_, [])]; p.wall(a, b, WT, g, arcs=False)
    if typ.get('party') and len(v['units']) > 1:
        cp = L_['core']
        for s_ in v.get('party_spokes', (1, 4)):
            a, b = (0, 0), V(s_); seg = [(a[0] + (b[0] - a[0]) * f / 40, a[1] + (b[1] - a[1]) * f / 40) for f in range(41)]
            run = [q for q in seg if not cp.buffer(0.05).contains(Point(q))]
            if len(run) > 1:
                for a_, b_ in clipw(run[0], run[-1], corr): p.wall(a_, b_, IW, arcs=False)
    if v.get('hall_tiles'):           # the stair hall against the flat: a wall with the flat's door, and the stair walled off
        for s_ in (1, 4):
            a, b = (V(s_)[0] * 1.75 / R, V(s_)[1] * 1.75 / R), V(s_)
            p.wall(a, b, IW, [(0.55, 0.9)] if s_ == 4 and any(d[2] == 'h' for d in v['doors']) else [], arcs=False)
        for i in range(12):           # the stair's own wall on the flat's side
            a0, a1 = math.radians(90 + 15 * i), math.radians(90 + 15 * (i + 1)); r_ = 1.75
            p.line((r_ * math.cos(a0), r_ * math.sin(a0)), (r_ * math.cos(a1), r_ * math.sin(a1)), '#2d2b28', 3.0)
    if corr is not None:              # the hallway's walls, with a door into each unit beside it
        doors_at = {(round(a[0], 2), round(a[1], 2), round(b[0], 2), round(b[1], 2)): math.dist(a, m) / math.dist(a, b) for a, b, m, ang in v.get('hdoors', [])}
        for g in (getattr(corr, 'geoms', None) or [corr]):
            cs = list(g.exterior.coords)
            for a, b in zip(cs, cs[1:]):
                if math.dist(a, b) < 0.1 or HEXP.exterior.distance(Point(((a[0] + b[0]) / 2, (a[1] + b[1]) / 2))) < 0.05: continue
                if v.get('hall_tiles') and unary_union([tri(t) for t in v['hall_tiles']]).buffer(0.05).contains(LineString([a, b])): continue     # open to the stair hall
                kk = (round(a[0], 2), round(a[1], 2), round(b[0], 2), round(b[1], 2))
                p.wall(a, b, IW, [(doors_at[kk], 0.9)] if kk in doors_at else [], arcs=False)
    if v['core'] == 'hspiral':
        rs = 1.55; p.poly([(rs * math.cos(a * math.pi / 24), rs * math.sin(a * math.pi / 24)) for a in range(48)], fill='#8f7cc8', stroke='#4b3a86', lw=0.8)
        for i in range(14): a = math.radians(-150 + 20 * i); p.line((0.25 * math.cos(a), 0.25 * math.sin(a)), (rs * math.cos(a), rs * math.sin(a)), '#4b3a86', 0.6)
    elif v['core'] == 'spiral':
        rs = 2.6; p.poly([(rs * math.cos(a * math.pi / 24), rs * math.sin(a * math.pi / 24)) for a in range(48)], fill='spiral', stroke='#7a4a10', lw=0.8)
        for i in range(14): a = math.radians(-40 + 20 * i); p.line((0.3 * math.cos(a), 0.3 * math.sin(a)), (rs * math.cos(a), rs * math.sin(a)), '#7a4a10', 0.6)
        for a0 in range(90, 271, 10):
            a = math.radians(a0); b = math.radians(a0 + 10); r_ = rs + 0.1; p.line((r_ * math.cos(a), r_ * math.sin(a)), (r_ * math.cos(b), r_ * math.sin(b)), '#2d2b28', 2.5)
    elif v['core'] is not None and isinstance(v['core'], dict):
        cs = v['core']; core(p, doors=v['_core_doors'] or 'none', rot=cs['rot'], shift=cs['shift'], dx=cs.get('dx', 0.0), label=False, open_=v.get('_open', False))
    if v['wet'] and not v.get('wet_r0'): riser(p, (0.0, -0.25) if v['core'] != 'spiral' else (0.0, -2.75))
    for d_ in v['doors']: doorm(p, d_[0], d_[1])
    cap = {}
    for mod, c, ang, poly in L_['placed']:
        if mod in CAP: k_, n_ = CAP[mod]; cap[k_] = cap.get(k_, 0) + n_
    area = sum(u.area for u in L_['units'])
    n, bad = door_check(p, solids_of(L_['placed']))
    mark_bad(p, bad)
    STATS['doors'] += n; STATS['bad'] += len(bad); STATS['moved'] += v['_moved']
    return cap, area
STATS = dict(doors=0, bad=0, moved=0)
def solids_of(placed):
    """Furniture for the door check: a private room counts by its bed and basin, not its whole footprint."""
    out = []
    for mod, c, ang, poly in placed:
        if mod == 'suite':
            for dx, dy, w, h in ((-0.45, -0.15, 1.95, 1.4), (1.15, -0.55, 0.45, 0.4)):
                q = loc(c, ang, dx, dy); out.append(Polygon(rect(q[0], q[1], w, h, math.degrees(ang))))
        else: out.append(poly)
    return out
def doorm(p, pt, ang):
    p.poly([(pt[0] - math.cos(ang) * 0.9, pt[1] - math.sin(ang) * 0.9), (pt[0] - math.cos(ang) * 0.15 - math.sin(ang) * 0.4, pt[1] - math.sin(ang) * 0.15 + math.cos(ang) * 0.4),
            (pt[0] - math.cos(ang) * 0.15 + math.sin(ang) * 0.4, pt[1] - math.sin(ang) * 0.15 - math.cos(ang) * 0.4)], fill='#1d6e3a')
# ---------------------------------------------------------------- the sheets
def sheet(rows, out, part):
    S = 27.0; PW, PH = 420, 430; LW = 330; TOP = 285
    W, H = LW + len(VARIANTS) * PW + 30, TOP + len(rows) * PH + 30
    surf = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H); ctx = cairo.Context(surf); ctx.set_source_rgb(1, 1, 1); ctx.paint()
    ctx.set_source_rgb(*hexc('#2d2b28')); ctx.rectangle(0, 0, W, 150); ctx.fill()
    ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(46); ctx.set_source_rgb(1, 1, 1); ctx.move_to(40, 62); ctx.show_text('Units on several floors: building types × tile variations' + (f' ({part})' if part else ''))
    ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(22); ctx.set_source_rgb(*hexc('#e6e1d6')); ctx.move_to(40, 100)
    ctx.show_text('private stair: open with a balustrade inside one unit of 4+ tiles; enclosed where two flats share it, or on the avenue (3 tiles)  ·  doors 0.9 m clear  ·  LunarStrike map 1')
    ctx.set_font_size(20); ctx.set_source_rgb(*hexc('#9ed3dc')); ctx.move_to(40, 134)
    ctx.show_text('wet corners:  BWS basin + WC + shower  ·  BW basin + WC  ·  SINK utility sink, open corner, not a bathroom  ·  B hand basin on a wall')
    st = json.load(open('/home/claude/blk/pocket/out3/stats.json'))['unit_sizes']
    counts = dict(whole='most floors', half=f"{st.get('3', 0)} units", arc4=f"{st.get('4', 0)} units", arc5=f"{st.get('5', 0)} units", public='8 stair hexagons')
    for j, (key, name, v) in enumerate(VARIANTS):
        x = LW + j * PW + 20
        ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(21); ctx.set_source_rgb(*hexc('#111')); ctx.move_to(x, 185); ctx.show_text(name)
        ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(16); ctx.set_source_rgb(*hexc('#555')); ctx.move_to(x, 211); ctx.show_text('in the map: ' + counts[key])
        core_txt = ('the public spiral at the centre' if v['core'] == 'spiral' else 'core outside the unit, on the avenue' if v['core'].get('outside')
                    else 'core on the north spoke' if v['core']['rot'] == 0 else 'core turned 60° onto the middle spoke')
        ctx.move_to(x, 235); ctx.show_text(core_txt)
        if not v['wet']: ctx.move_to(x, 259); ctx.show_text('no WC: public toilets on the street')
    for i, (key, tname, spec, cap_txt) in enumerate(rows):
        y0 = TOP + i * PH
        ctx.set_source_rgb(*hexc('#f4f1ea' if i % 2 == 0 else '#ffffff')); ctx.rectangle(0, y0, W, PH); ctx.fill()
        if spec.get('hall'):              # the interstitial rows: a tan band so they stand out
            ctx.set_source_rgb(*hexc('#f3e6cc')); ctx.rectangle(0, y0, W, PH); ctx.fill()
            ctx.set_source_rgb(*hexc('#c9a874')); ctx.rectangle(0, y0, 12, PH); ctx.fill()
            ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(14); ctx.set_source_rgb(*hexc('#8a6a2e')); ctx.move_to(30, y0 + 28); ctx.show_text('INTERSTITIAL RESIDENTS\u2019 HALLWAY')
        tl_ = tname.split('\n')
        ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(26 if len(tl_) == 1 else 23); ctx.set_source_rgb(*hexc('#111'))
        for k, ln in enumerate(tl_): ctx.move_to(30, y0 + 60 + 28 * k); ctx.show_text(ln)
        dy = 28 * (len(tl_) - 1)
        ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(16); ctx.set_source_rgb(*hexc('#333'))
        cl = textwrap.wrap(cap_txt, 32)
        for k, ln in enumerate(cl): ctx.move_to(30, y0 + 96 + dy + 22 * k); ctx.show_text(ln)
        ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_source_rgb(*hexc('#1f4d5c'))
        for k, ln in enumerate(textwrap.wrap('Bathrooms: ' + BATH.get(key, ''), 32)): ctx.move_to(30, y0 + 110 + dy + 22 * (len(cl) + k)); ctx.show_text(ln)
        for j, (vkey, vname, v) in enumerate(VARIANTS):
            ox = LW + j * PW + PW / 2; oy = y0 + 200
            p = Panel(ctx, ox, oy, S); cap, area = draw_floor(p, v, spec, vkey, 'single' if spec.get('hall') else 'multi')
            if spec.get('hall') and vkey == 'public':      # this column is not the public spiral in these rows
                ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(14); ctx.set_source_rgb(*hexc('#4b3a86'))
                ln = 'here: the residents\u2019 stair, not a public one'
                e_ = ctx.text_extents(ln); ctx.move_to(ox - e_[2] / 2, y0 + 17); ctx.show_text(ln)
            def unit_word(k, n): return k[:-1] if n == 1 and k.endswith('s') else k
            txt = f"{area * 10.7639:,.0f} sq ft" + ''.join(f" · {int(n)} {unit_word(k, n)}" for k, n in cap.items() if k not in ('cook line m',))
            ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(15); ctx.set_source_rgb(*hexc('#333'))
            xb, yb, ew, eh, _, _ = ctx.text_extents(txt); ctx.move_to(ox - ew / 2, y0 + PH - 22); ctx.show_text(txt)
    surf.write_to_png(out); print(out, W, H)
ROWS = [(k, n, s, c) for k, n, s, c in TYPES]
if __name__ == '__main__':
    sheet(ROWS, '/home/claude/blk/building types by tile variation.png', None)
    print('door check:', STATS)
