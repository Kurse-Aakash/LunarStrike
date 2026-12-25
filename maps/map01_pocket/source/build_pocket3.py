"""LunarStrike map 1, Discrete locale, as a town in a drained pocket under the ice (v3: streets, plazas, room types,
and multi-storey compounds: a business with its staff quarters, joined by a private spiral stair).

The pocket is a roughly elliptical void sealed by an insulating concrete liner. The metro line
runs through the middle at level 0 in a concrete tube; that is the only connection to the other
regions. There is no ground: the town is a honeycomb of hexagonal modules stacked from the bowl
of the liner up to the vault, six levels below the metro line and six above (3.5 m storeys).
Each hexagon is three rooms of about 400 sq ft. Where a whole hexagon does not fit (against the
liner or the metro tube), only the triangles of it that fit are built, so triangles only ever
fill leftover space. Spiral stairs at the centre of some hexagons run the full height of their
stack; three of them drop through the station platform and are the station exits. Some hexagons
are left empty as light wells, crossed by makeshift bridges.

Run with Blender's Python (bpy). Writes map01_pocket.blend and map01_pocket.glb to $OUT.
"""
import bpy, bmesh, math, os, random, json
from collections import Counter
from collections import defaultdict, deque
from shapely.geometry import Polygon as SPoly, Point as SPoint, LineString as SLine, MultiLineString as SMulti, box as sbox_
from shapely.ops import unary_union as sunion
import heapq
from mathutils import Vector

OUT = os.environ.get('OUT', '/home/claude/blk/pocket/out')
os.makedirs(OUT, exist_ok=True)
random.seed(11)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

# ------------------------------------------------------------------ dimensions
SH = 3.5                      # storey height
KMIN, KMAX = -6, 6            # levels; level 0 is the metro / station level
def ZF(k): return k * SH      # floor height of level k
R = 6.5                       # hexagon circumradius (side length)
AP = R * math.sqrt(3) / 2     # apothem
TUBE_HW = AP                  # the tube's half-width: exactly one tile band each side of x = 0 (track pit west, platform east)
PLAT = (0.0, AP, -30.0, 30.0)                # station platform: the tiles of the band 0..AP, y -30..30
Y0 = 3.4                      # row 0 of the honeycomb is centred on the station platform
A, B, C, ZC = 56.0, 44.0, 28.0, 1.75     # pocket ellipsoid semi-axes and centre height
CLEAR = 1.0                   # clearance between buildings and the liner
TUBE_Z0, TUBE_Z1 = -2.0, 5.4   # metro tube bottom and top
TY = 42.5                     # the tube runs north-south from y = -TY to +TY, between the lattice lines x = -AP and x = +AP
RH = 2.6                      # stairwell radius at the centre of a stair hexagon
WT, IW, SLAB = 0.3, 0.15, 0.3

def inside(x, y, z, clr=CLEAR):
    return (x / (A - clr)) ** 2 + (y / (B - clr)) ** 2 + ((z - ZC) / (C - clr)) ** 2 <= 1.0

def bowl_z(x, y):
    q = 1 - (x / A) ** 2 - (y / B) ** 2
    return ZC - C * math.sqrt(max(q, 0.0))

# ------------------------------------------------------------------ materials
MATS = {}
def mat(name, hexcol, rough=0.8):
    r, g, b = (int(hexcol[i:i + 2], 16) / 255 for i in (1, 3, 5))
    m = bpy.data.materials.new(name); m.diffuse_color = (r, g, b, 1)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get('Principled BSDF')
    if bsdf:
        bsdf.inputs['Base Color'].default_value = (r ** 2.2, g ** 2.2, b ** 2.2, 1); bsdf.inputs['Roughness'].default_value = rough
    MATS[name] = m
    return name
for nm, hx in (('Wall', '#cfc9bd'), ('Floor', '#8e8a83'), ('Roof', '#b9b3a7'), ('Makeshift', '#9a7356'), ('Liner', '#9c9a93'),
               ('Tube', '#8b8f94'), ('Platform', '#a8a49b'), ('Track', '#3a3632'), ('Rail', '#5b4b3b'), ('Stairs', '#e39a3b'),
               ('Bridge', '#9a7356'), ('Pier', '#7c7a74'), ('Prop', '#6f7a86'), ('Bulkhead', '#c9a227'), ('Glass', '#9fc7d6'),
               ('Pipes', '#86a3b4'), ('Light', '#f1ecd2'),
               ('FloorLiving', '#e2d3b8'), ('FloorFood', '#e7a46a'), ('FloorShop', '#a7c98c'), ('FloorWork', '#9db2c8'), ('FloorClinic', '#e9eef2'),
               ('FloorDorm', '#d4a5c9'), ('FloorFarm', '#5fb39b'), ('FloorPlant', '#c7bd5a'), ('FloorLeisure', '#c3aee6'), ('FloorStore', '#a89f91'), ('FloorWare', '#a9746e'), ('FloorWet', '#9ec9cf'), ('FloorWC', '#cfe6e2'), ('FloorSink', '#97a2a8'), ('Basin', '#f4f4f4'), ('Steel', '#b9c2c8'), ('Screen', '#1f2a33'), ('Crate', '#8c6a3f'), ('LiftCage', '#3f4a52'),
               ('PrivStairs', '#a8571c'), ('HallStairs', '#6f5aa8'), ('FloorHall', '#c9b48f'), ('Landing', '#c77a2a'), ('PrivLanding', '#8a4313'), ('Alley', '#7b6a55'), ('Vat', '#7fc9a8'), ('Bunk', '#7d6a8a'),
               ('Street', '#6d6a66'), ('Public', '#d8cd9c'), ('Railing', '#56534e'), ('Counter', '#8a5a3c'), ('Table', '#b07a4e'),
               ('Machine', '#4f5a66'), ('Planter', '#5f7d4f'),
               ('Guard', '#d14b3c'), ('PatrolLine', '#d14b3c'), ('HQ', '#7b4fc9'), ('Objective', '#2f6fd1'), ('Contact', '#222222'),
               ('Civilian', '#f4f4f4'), ('Staff', '#f2b632'), ('PlayerStart', '#2e9e5b'), ('Label', '#111111')):
    mat(nm, hx)

# ------------------------------------------------------------------ geometry accumulators: one mesh per (level, kind, material)
ACC = {}
def lvtag(k): return 'Metro' if k == 'metro' else ('L%+d' % k if k != 0 else 'L0')
def _acc(level, kind, m, col):
    key = (level, kind, m, col)
    if key not in ACC: ACC[key] = ([], [])
    return ACC[key]

def ccw(poly):
    a = sum(poly[i][0] * poly[(i + 1) % len(poly)][1] - poly[(i + 1) % len(poly)][0] * poly[i][1] for i in range(len(poly)))
    return poly if a > 0 else poly[::-1]

CORR = {}             # level tag -> polygon of that floor's residents' hallways (filled once the homes are placed)
CLIP = {}             # level tag -> hallways and public passages together: walls stop at them, furniture stays out
def prism(level, kind, m, poly, z0, z1, col=True):
    if z1 - z0 < 0.01: return
    if kind == 'prop' and level in CLIP and CLIP[level].intersects(SPoly(poly).buffer(0)): return      # furniture stays out of hallways and passages
    poly = ccw(poly); V, F = _acc(level, kind, m, col); n = len(poly); b = len(V)
    V += [(x, y, z0) for x, y in poly] + [(x, y, z1) for x, y in poly]
    F.append(tuple(range(b + n - 1, b - 1, -1))); F.append(tuple(range(b + n, b + 2 * n)))
    for i in range(n):
        j = (i + 1) % n; F.append((b + i, b + j, b + n + j, b + n + i))

def box(level, kind, m, x0, x1, y0, y1, z0, z1, col=True):
    if x1 - x0 > 0.01 and y1 - y0 > 0.01: prism(level, kind, m, [(x0, y0), (x1, y0), (x1, y1), (x0, y1)], z0, z1, col)

def obox(level, kind, m, p0, p1, th, z0, z1, col=True):
    if kind in ('wall', 'front', 'stairwell') and level in CLIP and math.dist(p0, p1) > 0.02:
        ln = SLine([p0, p1])
        if ln.intersects(CLIP[level]):        # a wall stops at the edge of a hallway or passage
            rest = ln.difference(CLIP[level].buffer(0.01))
            for g_ in (getattr(rest, 'geoms', None) or [rest]):
                if g_.is_empty or g_.length < 0.05: continue
                cs = list(g_.coords); obox(level, kind + '_', m, cs[0], cs[-1], th, z0, z1, col)
            return
    kind = kind.rstrip('_')
    (ax, ay), (bx, by) = p0, p1
    L = math.hypot(bx - ax, by - ay)
    if L < 0.02: return
    nx, ny = -(by - ay) / L * th / 2, (bx - ax) / L * th / 2
    prism(level, kind, m, [(ax + nx, ay + ny), (bx + nx, by + ny), (bx - nx, by - ny), (ax - nx, ay - ny)], z0, z1, col)

def owall(level, kind, m, p0, p1, z0, h, ops=(), th=WT):
    """Wall from p0 to p1, openings (centre along wall, width, bottom, top)."""
    L = math.dist(p0, p1)
    def at(t): return (p0[0] + (p1[0] - p0[0]) * t / L, p0[1] + (p1[1] - p0[1]) * t / L)
    t = 0
    for c, w, zb, zt in sorted(ops):
        a, b = max(0, c - w / 2), min(L, c + w / 2)
        obox(level, kind, m, at(t), at(a), th, z0, z0 + h)
        obox(level, kind, m, at(a), at(b), th, z0, z0 + zb)
        obox(level, kind, m, at(a), at(b), th, z0 + zt, z0 + h)
        t = b
    obox(level, kind, m, at(t), at(L), th, z0, z0 + h)

def DOOR(L, w=1.0): return (L / 2, w, 0.0, 99.0)     # open to the ceiling: reads as a gap on plans
def WIN(L, w=1.4): return (L / 2, w, 1.0, 2.4)

# ------------------------------------------------------------------ the honeycomb
def hex_center(i, j): return ((i + 0.5 * (j % 2)) * 2 * AP, Y0 + j * 1.5 * R)
def hv(c, t):   # vertex t of a pointy-top hexagon
    a = math.radians(30 + 60 * (t % 6)); return (c[0] + R * math.cos(a), c[1] + R * math.sin(a))
def neighbour(cell, t):   # the cell across outer edge t
    i, j = cell; odd = j % 2
    # directions by edge: t=0 -> 60deg, 1 -> 120, 2 -> 180, 3 -> 240, 4 -> 300, 5 -> 0
    off = {0: ((0, 1), (1, 1)), 1: ((-1, 1), (0, 1)), 2: ((-1, 0), (-1, 0)), 3: ((-1, -1), (0, -1)), 4: ((0, -1), (1, -1)), 5: ((1, 0), (1, 0))}
    di, dj = off[t][odd]
    return (i + di, j + dj)

CELLS = {}
for j in range(-6, 7):
    for i in range(-7, 8):
        c = hex_center(i, j)
        if (c[0] / A) ** 2 + (c[1] / B) ** 2 < 1.15:
            CELLS[(i, j)] = c

def nearest_cell(x, y, pool=None):
    pool = pool or CELLS
    return min(pool, key=lambda k: (CELLS[k][0] - x) ** 2 + (CELLS[k][1] - y) ** 2)

# light wells: hexagons left empty top to bottom
VOIDS = set()      # no light wells: every tile that can hold a floor has one
# station exits: stair hexagons on Station Road (centred on its outer edge, x = 2 AP), north and south of the plaza
EXITS = {nearest_cell(2 * AP, y) for y in (22.9, -16.1)}

def tri_pts(cell, t):
    c = CELLS[cell]; return [c, hv(c, t), hv(c, t + 1)]

def tri_ok(cell, t, k):
    if cell in VOIDS: return False
    pts = tri_pts(cell, t)
    # solid floor plates: every whole tile whose floor is inside the liner is built, so no level has a drop to the
    # one below; where the dome leaves less than standing headroom the tile is low storage (LOW, below)
    if not all(inside(x, y, ZF(k) + 0.05, 0.2) for x, y in pts): return False
    if -1 <= k <= 1:              # the metro tube: the two tile bands either side of x = 0
        xs = [p[0] for p in pts]
        if min(xs) < TUBE_HW - 0.01 and max(xs) > -TUBE_HW + 0.01: return False
    return True

PRESENT = {}   # (cell, t, k) -> True
for cell in CELLS:
    for k in range(KMIN, KMAX + 1):
        for t in range(6):
            if tri_ok(cell, t, k): PRESENT[(cell, t, k)] = True
def P(cell, t, k): return PRESENT.get((cell, t % 6, k), False)
LOW = {(cell, t, k) for (cell, t, k) in PRESENT if not all(inside(x, y, ZF(k) + 2.4, 0.2) for x, y in tri_pts(cell, t))}
LEVELS_OF = defaultdict(set)
for (cell, t, k) in PRESENT: LEVELS_OF[cell].add(k)

# ------------------------------------------------------------------ roads, plazas and what each triangle is
# Roads are straight bands one triangle wide (5.6 m) along the lattice directions 90, 30 and 150 degrees:
# three north-south avenues on every level, and one diagonal through the centre whose direction alternates by level.
def tri_centroid(cell, t):
    p = tri_pts(cell, t); return ((p[0][0] + p[1][0] + p[2][0]) / 3, (p[0][1] + p[1][1] + p[2][1]) / 3)
U0 = 0.8660254 * Y0
ROADS_NS = (-5, 0, 5)
# Level 0 is the arrivals floor. The metro runs north-south in the tile bands either side of x = 0; Station Road is
# the next band east (AP..2AP), along the tube's east wall with the gates in it; Tube Lane the next band west.
GATE_SPANS = [(23.0, 28.5, 'North gate'), (-2.5, 9.0, 'Main gate'), (-26.5, -21.0, 'South gate')]   # spans of y
# The freight dock: the stretch of Tube Lane beside the track south of Lantern Street, behind a customs line at each end,
# with cargo doors in the tube's west wall. Passengers use the east platform, freight the west side of the same track.
DOCK = (-2 * AP, -AP, -30.6, -4.75)                      # x0, x1, y0, y1
DOCK_DOORS = [(-28.5, -22.5), (-20.5, -14.5), (-12.5, -6.5)]   # cargo doors in the west tube wall, spans of y
def road_id(cell, t, k):
    x, y = tri_centroid(cell, t)
    if k == 0 and AP < x < 2 * AP: return 'stn'
    if k == 0 and -2 * AP < x < -AP: return 'dock' if DOCK[2] < y < DOCK[3] else 'lane'
    for m in ROADS_NS:
        if m * AP < x < (m + 1) * AP: return 'ns%d' % m
    u = (-0.5 * x if k % 2 == 0 else 0.5 * x) + 0.8660254 * y
    if U0 < u < U0 + AP: return 'd30' if k % 2 == 0 else 'd150'
    return None
def on_road(cell, t, k): return road_id(cell, t, k) is not None

# public plazas: two on every level, one storey high, each on whole hexagons. The two plazas sit north and south of
# the middle of the floor, between its two neighbourhoods of homes (west and east, below), with the trade round them.
def complete(c, k): return all(P(c, t, k) for t in range(6))
PLAZA_AT = {}          # (cell, level) -> name
PLAZA_LIST = []        # (name, level, [cells])
def plaza_cells(x, y, k, n, radius=None):
    pool = [c for c in CELLS if complete(c, k) and c not in EXITS and (c, k) not in PLAZA_AT
            and not any((neighbour(c, d), k) in PLAZA_AT for d in range(6))]
    if radius is not None: return [c for c in pool if math.dist(CELLS[c], (x, y)) <= radius]
    if not pool: return []
    seed = min(pool, key=lambda c: math.dist(CELLS[c], (x, y))); out = [seed]
    while len(out) < n:
        nb = [c for c in pool if c not in out and any(neighbour(o, d) == c for o in out for d in range(6))]
        if not nb: break
        out.append(min(nb, key=lambda c: math.dist(CELLS[c], (x, y))))
    return out
def add_plaza(name, k, cells):
    for c in cells: PLAZA_AT[(c, k)] = name
    PLAZA_LIST.append((name, k, cells))
add_plaza('STATION PLAZA', 0, plaza_cells(19.0, 3.4, 0, 0, radius=8.5))
add_plaza('MARKET COURT', -2, plaza_cells(-20.0, 17.0, -2, 0, radius=11.5))
add_plaza('SKY PLAZA', 3, plaza_cells(-22.0, -14.0, 3, 0, radius=10.0))
PLAZA_NAMES = iter(['LANTERN SQUARE', 'FISH MARKET', 'TEA COURT', 'BRASS COURT', 'KILN YARD', 'SALT COURT', 'VAT SQUARE', 'ECHO COURT',
                    'SHRINE COURT', 'OLD MARKET', 'SIGNAL SQUARE', 'ICE GARDEN', 'LAMP COURT', 'FERRY COURT', 'COPPER SQUARE', 'NOODLE ROW',
                    'MIRROR COURT', 'BELL YARD', 'GLASS GARDEN', 'DRUM COURT', 'HARBOUR SQUARE', 'WELL COURT', 'SPRING YARD', 'CINDER COURT'])
PLAZA_AIM = {0: [(-22.0, 24.0)], -2: [(10.0, -22.0)], 3: [(8.0, 22.0)]}
for k in [0, -2, 3] + [k for k in range(KMIN, KMAX + 1) if k not in (0, -2, 3)]:
    full = [c for c in CELLS if complete(c, k)]
    if not full: continue
    ym = max(abs(CELLS[c][1]) for c in full); n_ = 1 if len(full) < 25 else 2 if len(full) < 45 else 3
    aims = PLAZA_AIM.get(k, [(0.0, 0.45 * ym), (0.0, -0.45 * ym)])
    for x_, y_ in aims:
        cs = plaza_cells(x_, y_, k, n_)
        if cs: add_plaza(next(PLAZA_NAMES), k, cs)
print('plazas', len(PLAZA_LIST), 'on', len({k for _, k, _ in PLAZA_LIST}), 'levels')

# stair hexagons: the station exits, then cells whose centre sits on an avenue edge (the stairwell opens onto the road)
def on_ns_line(c): return any(abs(CELLS[c][0] - m * AP) < 0.1 or abs(CELLS[c][0] - (m + 1) * AP) < 0.1 for m in ROADS_NS)
# A stairwell is never exposed to the open pocket: it only serves floors where its hexagon is built all round (all six tiles).
def complete_run(c, need=None):
    runs = []; cur = []
    for k in range(KMIN, KMAX + 1):
        if complete(c, k): cur.append(k)
        else:
            if cur: runs.append(cur)
            cur = []
    if cur: runs.append(cur)
    if need is not None: runs = [r for r in runs if need in r]
    return max(runs, key=len) if runs else []
cands = [c for c in CELLS if c not in VOIDS and c not in EXITS and abs(CELLS[c][0]) > AP + 1 and len(complete_run(c)) >= 4]
random.shuffle(cands)
STAIRS = set(EXITS)
for c in sorted(cands, key=lambda c: not on_ns_line(c)):
    gap = 1.5 if on_ns_line(c) else 2.1
    if all(math.dist(CELLS[c], CELLS[s]) > gap * 2 * AP for s in STAIRS):
        STAIRS.add(c)
# Clusters of homes round a residents' stair (level 0 first): the hexagons round the stair are built solid, their street
# tiles closed, so the residents' hallway can run in the seams between them. Each entry: level -> stair cell, cells closed.
CLUSTER_AT = {0: {(-2, 0): [(-1, 0), (-2, 1)]}} if os.environ.get('CLUSTER', '1') == '1' else {}
CLOSED = {(c, t, k) for k, d in CLUSTER_AT.items() for hs_, cs in d.items() for c in cs for t in range(6)}
# Indoor passages (level 0 first): only the avenues stay open-air (the north-south avenues, Station Road and Tube Lane with
# the dock), with the plazas and a street link to every public stair and station exit; every other street tile becomes
# floor for buildings, and the buildings it leaves without a street get a public passage, 2.4 m wide, in the seams.
STREETS_LV = {int(x) for x in os.environ.get('STREETS_LV', '0').split(',') if x != ''}   # levels where only the avenues stay open-air
PASS_LV = {int(x) for x in os.environ.get('PASS_LV', '').split(',') if x != ''}          # indoor passages: off; buildings merge instead
PASS_W = float(os.environ.get('PASS_W', '2.4'))
def _avenue(cell, t, k):
    r = road_id(cell, t, k); return r is not None and (r in ('stn', 'lane', 'dock') or r.startswith('ns'))
def _tile_nbrs(cell, t):
    yield cell, (t + 1) % 6; yield cell, (t - 1) % 6
    n2 = neighbour(cell, t)
    if n2 in CELLS: yield n2, (t + 3) % 6
STREET_KEPT = {}
for k in STREETS_LV:
    road = {(c, t) for c in CELLS for t in range(6) if P(c, t, k) and (c, k) not in PLAZA_AT and on_road(c, t, k) and (c, t, k) not in CLOSED}
    keep = {ct for ct in road if _avenue(ct[0], ct[1], k)}
    def link(start):
        # the shortest run of street tiles from these tiles to an avenue (or a plaza), kept open
        from collections import deque as _dq
        prev = {s_: None for s_ in start}; q = _dq(start)
        while q:
            u = q.popleft()
            if u in keep and u not in start or ((u[0], k) in PLAZA_AT and u not in start):
                while u is not None: 
                    if u in road: keep.add(u)
                    u = prev[u]
                return True
            for v in _tile_nbrs(*u):
                if v in prev or not P(v[0], v[1], k): continue
                if v in road or (v[0], k) in PLAZA_AT: prev[v] = u; q.append(v)
        return False
    for c in sorted(STAIRS):
        if not complete(c, k): continue
        own = [(c, t) for t in range(6) if (c, t) in road]
        if own and not any(o in keep for o in own): link(own)
    for name, kk, cs in PLAZA_LIST:
        if kk != k: continue
        pt = [(c, t) for c in cs for t in range(6) if P(c, t, k)]
        if not any(v in keep for u in pt for v in _tile_nbrs(*u)): link(pt)
    STREET_KEPT[k] = keep
    for c, t in road - keep: CLOSED.add((c, t, k))
    print('street plan level', k, 'street tiles', len(road), 'kept', len(keep), 'closed', len(road - keep))
def ttype(cell, t, k):
    if not P(cell, t, k): return None
    if (cell, k) in PLAZA_AT: return 'plaza'
    if (cell, t % 6, k) in CLOSED: return 'room'
    if on_road(cell, t, k): return 'road'
    return 'room'
def walkable(ty): return ty in ('room', 'road', 'plaza')

# ------------------------------------------------------------------ units: nothing smaller than three adjacent tiles
# The room tiles of each hexagon floor run in arcs between streets and the liner. A whole hexagon floor is split into two
# half-hexagons of 3 tiles; an arc of 3 to 5 tiles is one unit. An arc of 1 or 2 tiles joins the unit next door across the
# hexagon's outer wall; failing that it becomes a nook of the street.
def _arcs(cell, k):
    rt = [ttype(cell, t, k) == 'room' for t in range(6)]
    if not any(rt): return []
    if all(rt): return [list(range(6))]
    s0 = next(t for t in range(6) if not rt[t]); out = []; cur = []
    for i in range(1, 7):
        t = (s0 + i) % 6
        if rt[t]: cur.append(t)
        else:
            if cur: out.append(cur)
            cur = []
    return out
def _pub_out(cell, t, k):
    nc = neighbour(cell, t); return nc in CELLS and ttype(nc, t + 3, k) in ('road', 'plaza')
UNITS = {}            # unit id (home cell, index, level) -> [(cell, t)]
UNIT_OF = {}          # (cell, t, level) -> unit id
_left = []
for cell in sorted(CELLS):
    for k in range(KMIN, KMAX + 1):
        parts = []
        for arc in _arcs(cell, k):
            if len(arc) == 6:
                s_ = max(range(3), key=lambda s_: (sum(any(_pub_out(cell, (s_ + h * 3 + i) % 6, k) for i in range(3)) for h in (0, 1)), -s_))
                parts += [[(s_ + i) % 6 for i in range(3)], [(s_ + 3 + i) % 6 for i in range(3)]]
            elif len(arc) >= 3: parts.append(arc)
            else: _left.append((cell, k, arc))
        for u, ts in enumerate(parts):
            UNITS[(cell, u, k)] = [(cell, t) for t in ts]
            for t in ts: UNIT_OF[(cell, t, k)] = (cell, u, k)
NOOK = set()
for cell, k, arc in _left:
    cands = []
    for t in arc:
        nc = neighbour(cell, t)
        if nc in CELLS and (nc, (t + 3) % 6, k) in UNIT_OF: cands.append(UNIT_OF[(nc, (t + 3) % 6, k)])
    if not cands:
        for t in arc: NOOK.add((cell, t, k))
        continue
    uid = min(cands, key=lambda u: (len(UNITS[u]), u))
    for t in arc: UNITS[uid].append((cell, t)); UNIT_OF[(cell, t, k)] = uid
# Where side streets were built over, a building left without a street of its own is merged into the building next to it
# that has one: one larger business, entered from that street, with no passage needed (repeated, so a deep block merges
# inwards from its street fronts). Clusters of homes and stair hexagons are left alone.
MERGED = []
def _unit_front(u, k):
    for c, t in UNITS[u]:
        n2 = neighbour(c, t)
        if n2 in CELLS and ttype(n2, (t + 3) % 6, k) in ('road', 'plaza'): return True
        if ttype(c, (t + 1) % 6, k) in ('road', 'plaza') or ttype(c, (t - 1) % 6, k) in ('road', 'plaza'): return True
    return False
def _unit_nbrs(u, k):
    out = set()
    for c, t in UNITS[u]:
        for c2, t2 in ((c, (t + 1) % 6), (c, (t - 1) % 6), (neighbour(c, t), (t + 3) % 6)):
            v = UNIT_OF.get((c2, t2, k))
            if v and v != u: out.add(v)
    return out
_keepout = {c for k_, d in CLUSTER_AT.items() for hs_, cs in d.items() for c in [hs_] + list(cs)} | set(STAIRS)
for k in sorted(STREETS_LV):
    while True:
        lone = sorted([u for u in UNITS if u[2] == k and u[0] not in _keepout and not _unit_front(u, k)], key=str)
        done = False
        for u in lone:
            nb = sorted([v for v in _unit_nbrs(u, k) if v[0] not in _keepout and _unit_front(v, k)], key=lambda v: (len(UNITS[v]), str(v)))
            if not nb: continue
            v = nb[0]
            for c, t in UNITS.pop(u): UNITS[v].append((c, t)); UNIT_OF[(c, t, k)] = v
            MERGED.append((u, v)); done = True
        if not done: break
    print('merged buildings level', k, len([m for m in MERGED if m[0][2] == k]), 'still without a street', len([u for u in UNITS if u[2] == k and u[0] not in _keepout and not _unit_front(u, k)]))
FOREIGN = set()       # hexagon floors that gave a pocket to a neighbour's unit (never a compound floor)
for uid, tl in UNITS.items():
    for c, t in tl:
        if c != uid[0]: FOREIGN.add((c, uid[2]))
_ttype_base = ttype
def ttype(cell, t, k):
    if (cell, t % 6, k) in NOOK: return 'road'
    return _ttype_base(cell, t, k)
print('units', len(UNITS), 'joined pockets', sum(1 for c, k, a in _left if (c, a[0], k) in UNIT_OF), 'street nooks', len(NOOK))
def node_of(cell, t, k):
    ty = ttype(cell, t % 6, k)
    if ty == 'room': return UNIT_OF[(cell, t % 6, k)]
    if ty in ('road', 'plaza'): return ('S', cell, t % 6, k)
    return None

# Landings: each spiral climbs a storey in less than a full turn and leaves a flat landing at every floor it serves,
# a sector of LAND_PUB (public) or LAND_PRIV (compound) degrees, turned to face the most usable floor. The flights stack
# under one another; the rest of the opening round the stair gets a railing.
LAND_PUB, LAND_PRIV = math.radians(90), math.radians(60)
def tri_in_sector(t, A, F):
    lo = math.radians(30 + 60 * (t % 6)); hi = lo + math.radians(60)
    return any(min(hi, A + F + o) - max(lo, A + o) > math.radians(5) for o in (-2 * math.pi, 0, 2 * math.pi))
def pick_landing(cell, ks, F, good):
    best = None
    for i in range(12):
        A = math.radians(30 * i)
        sc = sum(1 for k in ks for t in range(6) if tri_in_sector(t, A, F) and good(ttype(cell, t, k)))
        if best is None or sc > best[0]: best = (sc, A)
    return best[1]
STAIR_SPANS = {}
for cell in STAIRS:
    ks_ = complete_run(cell, 0 if cell in EXITS else None)
    if len(ks_) < 2: continue
    STAIR_SPANS[cell] = (ks_[0], ks_[-1])
LAND_A = {cell: pick_landing(cell, range(k0_ + 1, k1_ + 1), LAND_PUB, walkable) for cell, (k0_, k1_) in STAIR_SPANS.items()}
for c_ in EXITS:
    if c_ in LAND_A: LAND_A[c_] = math.radians(135)       # the station exits land facing west, where their platform door is
# warehouses: every hexagon whose floor opens onto the dock is a warehouse on level 0, with a bulk store under it on
# level -1 and a goods lift between the two
DOCK_TILES = {(c, t) for c in CELLS for t in range(6) if P(c, t, 0) and road_id(c, t, 0) == 'dock'}
WARE_CELLS = set()
for c, t in DOCK_TILES:
    for nc, nt in ((neighbour(c, t), (t + 3) % 6), (c, (t + 1) % 6), (c, (t - 1) % 6)):
        u = UNIT_OF.get((nc, nt, 0)) if nc in CELLS else None
        if u and u[0] not in STAIRS and u[0] not in EXITS: WARE_CELLS.add(u[0])
WAREHOUSE = {u for u in UNITS if u[0] in WARE_CELLS and u[2] in (0, -1)}
print('warehouse hexagons', len(WARE_CELLS), 'units', len(WAREHOUSE))
# residents' stairs: each neighbourhood of homes is built round its own stair, a tight spiral at the centre of one solid
# hexagon that climbs through every floor the neighbourhood holds. On each of those floors the half of that hexagon with
# the most street frontage is the stair hall; the residents' hallway runs on from it (below, once the homes are placed).
HALL_F = math.radians(60)
def solid_floor(c, k, half=None):
    ts = range(6) if half is None else half
    return complete(c, k) and (c, k) not in PLAZA_AT and all(ttype(c, t, k) == 'room' for t in ts) and not any((c, t, k) in LOW for t in range(6))
def solid_run(c, half=None):
    if half is None:          # the best half: the one that stays all rooms on the longest run of floors
        return max((solid_run(c, [(s_ + i) % 6 for i in range(3)]) for s_ in range(6)), key=len)
    runs, cur = [], []
    for k in range(KMIN, KMAX + 1):
        if solid_floor(c, k, half): cur.append(k)
        else:
            if cur: runs.append(cur)
            cur = []
    if cur: runs.append(cur)
    return max(runs, key=len) if runs else []
HS = []          # one per neighbourhood: dict(cell, k0, k1, half, A, zone)
HS_AT = {}       # (cell, level) -> index in HS
_hcand = [c for c in CELLS if c not in STAIRS and c not in EXITS and c not in VOIDS and c not in WARE_CELLS
          and c not in STAIRS]
for zi, aim in enumerate([(-32.0, 2.0), (32.0, -8.0)]):
    if not _hcand: break
    print('hs cands', sorted([(len(solid_run(c)), round(math.dist(CELLS[c], aim)), tuple(round(v) for v in CELLS[c])) for c in _hcand], key=lambda r: -r[0] * 6 + r[1])[:8], 'all complete runs', sorted([(len(complete_run(c)), tuple(round(v) for v in CELLS[c])) for c in CELLS if math.dist(CELLS[c], aim) < 20], reverse=True)[:6])
    best = max(_hcand, key=lambda c: (len(solid_run(c)) * 6 - math.dist(CELLS[c], aim), -abs(CELLS[c][1])))
    ks = solid_run(best)
    if len(ks) < 3: continue
    def front(s_): return sum(1 for k in ks for i in range(3) if _pub_out(best, (s_ + i) % 6, k))
    def seamy(s_):          # outer walls of the half that a hallway can run along (another hexagon's room behind them)
        n_ = 0
        for k in ks:
            for i in range(3):
                t = (s0_ := (s_ + i) % 6); c2 = neighbour(best, t)
                if c2 in CELLS and c2 not in STAIRS and P(c2, t + 3, k) and ttype(c2, t + 3, k) == 'room': n_ += 1
        return n_
    s0 = max(range(6), key=lambda s_: (len(solid_run(best, [(s_ + i) % 6 for i in range(3)])), min(front(s_), len(ks)) > 0, seamy(s_) + front(s_) * 0.3, -s_))
    half = [(s0 + i) % 6 for i in range(3)]; ks = solid_run(best, half)
    for k in ks:          # re-split the hexagon floor so the stair hall is the same half on every floor
        strays = []
        for u in [u for u in list(UNITS) if u[0] == best and u[2] == k]:
            for c_, t in UNITS[u]:
                UNIT_OF.pop((c_, t, k), None)
                if c_ != best: strays.append((c_, t))
            del UNITS[u]
        rest = [t for t in ((s0 + 3 + i) % 6 for i in range(3)) if ttype(best, t, k) == 'room']
        parts = (half + rest, []) if len(rest) < 3 else (half, rest)      # a scrap of the other half too small for a home joins the hall
        for ui, ts in enumerate(parts):
            if not ts: continue
            UNITS[(best, ui, k)] = [(best, t) for t in ts]
            for t in ts: UNIT_OF[(best, t, k)] = (best, ui, k)
        for c_, t in strays:          # a neighbour's pocket that had joined this hexagon goes back to the half beside it
            ui = 0 if ((t + 3) % 6 in half or (best, 1, k) not in UNITS) else 1
            UNITS[(best, ui, k)].append((c_, t)); UNIT_OF[(c_, t, k)] = (best, ui, k)
        HS_AT[(best, k)] = len(HS)
    HS.append(dict(cell=best, k0=ks[0], k1=ks[-1], half=half, A=math.radians(30 + 60 * half[1]), zone=zi))
    _hcand = [c for c in _hcand if math.dist(CELLS[c], CELLS[best]) > 4 * AP]
HS_OF_ZONE = {h['zone']: h for h in HS}
print('residents stairs', [(h['zone'], tuple(round(v) for v in CELLS[h['cell']]), h['k0'], h['k1']) for h in HS])
# homes: two neighbourhoods on every level, west and east of the middle, each a compact block round its residents' stair;
# everything else on the floor is trade and work, round and between them
HOME_FRAC = float(os.environ.get('HOME_FRAC', '0.17'))
HOME_AIM = {0: [(-34.0, 0.0), (30.0, -24.0)]}       # level 0: behind the tube, and south of the station
HOME = set(); HOME_ZONE = {}
for k in range(KMIN, KMAX + 1):
    el = [u for u in UNITS if u[2] == k and u not in WAREHOUSE and u[0] not in EXITS and not any((c, t, k) in LOW for c, t in UNITS[u])]
    if not el: continue
    def upos(u): return (sum(tri_centroid(c, t)[0] for c, t in UNITS[u]) / len(UNITS[u]), sum(tri_centroid(c, t)[1] for c, t in UNITS[u]) / len(UNITS[u]))
    xm = max(abs(upos(u)[0]) for u in el)
    seeds = list(HOME_AIM.get(k, [(-0.55 * xm, 0.0), (0.55 * xm, 0.0)]))
    for zi_ in range(2):
        if zi_ in HS_OF_ZONE: seeds[zi_] = CELLS[HS_OF_ZONE[zi_]['cell']]
    side = {u: min(range(2), key=lambda i: math.dist(upos(u), seeds[i])) for u in el}
    elset = set(el)
    def uadj(u):           # units sharing a wall with u (inside a hexagon, or across its outer wall): no street between
        out = set()
        for c, t in UNITS[u]:
            for c2, t2 in ((c, (t + 1) % 6), (c, (t - 1) % 6), (neighbour(c, t), (t + 3) % 6)):
                v = UNIT_OF.get((c2, t2, k))
                if v and v != u and v in elset: out.add(v)
        return out
    def sadj(u):           # units across a seam (a shared outer wall between two hexagons) from u
        out = set()
        for c, t in UNITS[u]:
            c2, t2 = neighbour(c, t), (t + 3) % 6
            if c in STAIRS or c2 in STAIRS or c2 not in CELLS or not (P(c, t, k) and P(c2, t2, k)): continue
            if ttype(c, t, k) != 'room' or ttype(c2, t2, k) != 'room': continue
            v = UNIT_OF.get((c2, t2, k))
            if v and v != u and v in elset: out.add(v)
        return out
    for i in range(2):
        quota = max(2, round(HOME_FRAC * len(el)))
        h_ = HS_OF_ZONE.get(i)
        if h_ and k in CLUSTER_AT and h_['cell'] in CLUSTER_AT[k]:
            cl_cells = {h_['cell']} | set(CLUSTER_AT[k][h_['cell']])
            mine = [u for u in el if u[0] in cl_cells and all(c_ in cl_cells for c_, _ in UNITS[u]) and u not in HOME]
        elif h_ and h_['k0'] <= k <= h_['k1']:
            # the block grows outward from its stair hexagon, wall to wall, so the hallway can reach every home of it
            start = [u for u in el if u[0] == h_['cell']]; got = []; seen = set(start)
            pq = [(math.dist(upos(u), seeds[i]), u) for u in start]; heapq.heapify(pq)
            while pq and len(got) < quota:
                d_, u = heapq.heappop(pq)
                if u in HOME: continue
                got.append(u)
                for v in uadj(u):
                    if v not in seen: seen.add(v); heapq.heappush(pq, (math.dist(upos(v), seeds[i]), v))
            if len(got) < quota:          # boxed in by streets: the rest of the block are the nearest units, on the street
                got += sorted([u for u in el if side[u] == i and u not in HOME and u not in got], key=lambda u: math.dist(upos(u), seeds[i]))[:quota - len(got)]
            mine = got
        else:
            mine = sorted([u for u in el if side[u] == i and u not in HOME], key=lambda u: math.dist(upos(u), seeds[i]))[:quota]
        for u in mine: HOME.add(u); HOME_ZONE[u] = (k, i)
print('homes', len(HOME))
RC = 1.6                      # private stair radius at the centre of a compound hexagon
COMP_AT = {}                  # (cell, level) -> compound index
def rin(cell, k=None):
    if cell in STAIRS: return RH
    if (cell, k) in HS_AT: return RC
    if (cell, k) in COMP_AT: return RC
    return LOBBY.get((cell, k), 0.0) if 'LOBBY' in globals() else 0.0

# ------------------------------------------------------------------ rooms, functions, and the door graph
ROOMS = sorted({n for cell in CELLS for k in LEVELS_OF[cell] for t in range(6) for n in [node_of(cell, t, k)] if n and n[0] != 'S'})
STREETS = sorted({n for cell in CELLS for k in LEVELS_OF[cell] for t in range(6) for n in [node_of(cell, t, k)] if n and n[0] == 'S'})
def is_bay(n): return isinstance(n[1], str)
def room_tiles(n):            # every (cell, t) of a unit, or of a bay
    if is_bay(n): return [(n[0], int(t)) for t in n[1][1:].split('.')]
    return list(UNITS[n])
def room_tris(n): return [t for c, t in room_tiles(n) if c == n[0]]      # the tiles in its home hexagon
WET_F = {'living', 'dorm', 'food', 'shop', 'work', 'office', 'leisure', 'clinic', 'farm', 'warehouse', 'plant'}
FUNC = {}
WET_OVR = {}          # unit -> wet tile moved off a hallway (filled with the hallways)
WET_R0 = set()        # (cell, level) floors where a hallway passes the hexagon's centre: bathrooms start 0.9 m out
def wet_tile(n):
    if n in WET_OVR: return WET_OVR[n]
    # the tile that holds the unit's bathroom: an end of its arc, in the corner at the hexagon's centre, back to back with
    # the bathroom of the other unit of the hexagon floor so the two share one riser
    ts = room_tris(n); s_ = set(ts)
    ends = [t for t in ts if (t - 1) % 6 not in s_ or (t + 1) % 6 not in s_] or ts[:1]
    def other(t, d):
        u = UNIT_OF.get((n[0], (t + d) % 6, n[2])); return u is not None and u != n
    if n[1] == 0: pick = [t for t in ends if (t + 1) % 6 not in s_ and other(t, 1)]
    else: pick = [t for t in ends if (t - 1) % 6 not in s_ and other(t, -1)]
    return (pick or ends)[0]
def comp_type(n):
    ci = COMP_ROOM.get(n); return COMPOUNDS[ci]['type'] if ci is not None else None
def comp_what(n):
    ci = COMP_ROOM.get(n)
    if ci is None or n in ANNEX: return None
    cp = COMPOUNDS[ci]; return cp['floors'][n[2] - cp['k0']][1]
# bathroom tiers (the same tags on the detail sheets and in mapdata.json):
#   BWS  basin + WC + shower: anywhere people sleep or get wet or dirty: homes, dorms, clinics, bathhouses, brothels
#   BW   basin + WC: a customer or staff toilet: restaurants, shops, bars, card halls, offices, workshops, farms, warehouses
#   B    a hand basin, a fixture on the wall, not a room: kitchens, food lines, labs, treatment rooms, brothel rooms, farms
#   SINK a utility sink in an open corner (scullery, sluice, wash-down): not a bathroom, the second corner of a one-trade floor
# a one-trade floor of two units has two wet corners back to back: the second is another bathroom where people live or many
# use it (homes, dorms, offices, bars, bathhouses, brothels), a utility sink where the trade needs one, else nothing
TWIN = {'living': 'same', 'dorm': 'same', 'office': 'same', 'leisure': 'same', 'food': 'SINK', 'shop': 'SINK', 'work': 'SINK',
        'farm': 'SINK', 'clinic': 'SINK', 'warehouse': None, 'plant': None}
B_WHAT = {'kitchen and noodle line', 'fish processing', 'assay lab', 'ovens', 'bakery counter', 'noodle bar', 'treatment rooms', 'ward',
          'private rooms', 'algae vats', 'fish tanks', 'sample desk'}
def bath_tier(n):
    f = FUNC.get(n); ct = comp_type(n)
    if f in ('living', 'dorm', 'clinic'): return 'BWS'
    if f == 'leisure': return 'BWS' if ct in ('bathhouse', 'brothel') else 'BW'
    if f == 'plant': return None if ct else 'BW'          # plant crews use the shift-bunk floor of their compound
    if f in ('food', 'shop', 'office', 'work', 'farm', 'warehouse'): return 'BW'
    return None
def wet_role(n):
    # (tier of this unit's wet corner or None, whether it also gets a hand basin B outside the corner)
    t = bath_tier(n)
    if t is None: return None, False
    twins = sorted([u for u in ROOMS if u != n and u[0] == n[0] and u[2] == n[2] and same_floor_trade(n, u)], key=str)
    if twins and str(twins[0]) < str(n):
        tw = TWIN.get(FUNC[n])
        if FUNC[n] == 'leisure' and comp_type(n) not in ('bathhouse', 'brothel'): tw = 'SINK'          # a glass-wash sink behind the bar
        t = t if tw == 'same' else tw
        if t is None: return None, False
    f = FUNC[n]; w = comp_what(n)
    b = t in ('BW', 'BWS') and (f in ('food', 'farm') or (f == 'clinic') or (w in B_WHAT))
    return t, b
def has_wet(n): return FUNC.get(n) in WET_F and (FUNC.get(n) != 'plant' or comp_type(n) is None) and (n not in MERGE_READY or wet_role(n)[0] is not None)
MERGE_READY = set()
def bays(n):
    # a unit's furniture bays: pairs of neighbouring tiles in its home hexagon (a diamond, like the old rooms), then single tiles;
    # the bathroom's tile stays a single bay of its own
    ts = room_tris(n); s_ = set(ts)
    start = next((t for t in ts if (t - 1) % 6 not in s_), ts[0]); order = [(start + i) % 6 for i in range(6) if (start + i) % 6 in s_]
    tail = []
    if has_wet(n):
        w_ = wet_tile(n)
        if order and order[0] == w_: order = order[::-1]
        if w_ in order: order.remove(w_); tail = [w_]
    out = []; i = 0
    while i < len(order):
        if i + 1 < len(order) and (order[i] + 1) % 6 == order[i + 1]: out.append((n[0], 'b%d.%d' % (order[i], order[i + 1]), n[2])); i += 2
        else: out.append((n[0], 'b%d' % order[i], n[2])); i += 1
    out = sorted(out, key=lambda b: -len(room_tris(b))) + [(n[0], 'b%d' % t, n[2]) for t in tail]
    return out
def is_wet_bay(b, n): return has_wet(n) and len(room_tris(b)) == 1 and room_tris(b)[0] == wet_tile(n)
SQFT_TILE = 0.4330127 * R * R * 10.7639
def tiles_sqft(n): return len(room_tiles(n)) * SQFT_TILE - CORR_LOSS.get(n, 0.0)
def room_centroid(cell, r, k):
    pts = [tri_centroid(c, t) for c, t in room_tiles((cell, r, k))]
    return (sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts), ZF(k))
def node_pos(n):
    if n == 'PLATFORM': return (AP / 2, 0.0, 0.0)
    if n[0] == 'S':
        x, y = tri_centroid(n[1], n[2]); return (x, y, ZF(n[3]))
    return room_centroid(*n)

# every edge between two triangles on one level: (key, side A node, side B node, p, q)
def edges_at(cell, k):
    c = CELLS[cell]
    for t in range(6):    # outer
        n = neighbour(cell, t)
        if not P(cell, t, k): continue
        if n in CELLS and P(n, t + 3, k) and n < cell: continue
        yield ('o', cell, t), (cell, t), ((n, (t + 3) % 6) if n in CELLS else None), hv(c, t), hv(c, t + 1)
    for t in range(6):    # radial (between triangle t-1 and t)
        if P(cell, t - 1, k) or P(cell, t, k):
            v = hv(c, t); s = rin(cell, k) / R
            yield ('r', cell, t), (cell, (t - 1) % 6), (cell, t), (c[0] + (v[0] - c[0]) * s, c[1] + (v[1] - c[1]) * s), v

# room functions: rooms on a street or plaza trade, the rest are homes or work by depth
PUBLIC_ADJ = defaultdict(set)
for cell in CELLS:
    for k in LEVELS_OF[cell]:
        for key, A_, B_, p, q in edges_at(cell, k):
            na = node_of(A_[0], A_[1], k) if A_ else None; nb = node_of(B_[0], B_[1], k) if B_ else None
            for x_, y_ in ((na, nb), (nb, na)):
                if x_ and y_ and x_[0] != 'S' and y_[0] == 'S': PUBLIC_ADJ[x_].add((key, k))

SPECIAL = {}
def pick_room(x, y, k, want_public=None, both=True):
    pool = [n for n in ROOMS if n[2] == k and n[0] not in STAIRS and n not in SPECIAL and n not in WAREHOUSE and n not in HOME and (not both or len(room_tris(n)) >= 3)
            and (want_public is None or bool(PUBLIC_ADJ[n]) == want_public)]
    return min(pool, key=lambda n: (room_centroid(*n)[0] - x) ** 2 + (room_centroid(*n)[1] - y) ** 2)
KB, KM = 4, -4
BIDDER = pick_room(6.0, 24.0, KB, want_public=False); SPECIAL[BIDDER] = 'office'
MAINFRAME = pick_room(24.0, -20.0, KM, want_public=False); SPECIAL[MAINFRAME] = 'server'
CLINIC = pick_room(22.0, 16.0, -2, want_public=True); SPECIAL[CLINIC] = 'clinic'

# ------------------------------------------------------------------ compounds: one business (or tenement) stacked 2 to 4 storeys in one hexagon,
# its floors joined by a private spiral stair; a street entrance on the lowest floor and one back door on the top floor
PROGRAMS = {   # name: (lowest floor, middle floors, top floor), each (function, what it is)
    'noodle works':       (('food', 'noodle bar'), [('work', 'kitchen and noodle line')], ('dorm', 'staff bunks')),
    'bakery':             (('shop', 'bakery counter'), [('work', 'ovens')], ('dorm', 'staff bunks')),
    'hostel':             (('leisure', 'bar'), [('dorm', 'bunk rooms')], ('dorm', 'bunk rooms')),
    'suit repair':        (('work', 'pressure-suit workshop'), [('shop', 'seals and parts')], ('living', "owner's family")),
    'street clinic':      (('clinic', 'treatment rooms'), [('clinic', 'ward')], ('living', "doctor's flat")),
    'assay lab':          (('shop', 'sample desk'), [('work', 'assay lab')], ('dorm', 'staff bunks')),
    'card hall':          (('leisure', 'card and mahjong hall'), [('leisure', 'private rooms')], ('dorm', 'staff bunks')),
    'machine shop':       (('work', 'machine shop'), [('work', 'fabrication')], ('dorm', 'crew bunks')),
    'electronics repair': (('shop', 'repair counter'), [('work', 'bench room')], ('living', "owner's flat")),
    'air plant':          (('plant', 'CO2 scrubbers'), [('plant', 'electrolysers')], ('dorm', 'shift bunks')),
    'water works':        (('plant', 'melt tanks'), [('plant', 'filters')], ('dorm', 'shift bunks')),
    'heat exchange':      (('plant', 'chillers'), [('plant', 'heat pumps')], ('dorm', 'shift bunks')),
    'algae farm':         (('farm', 'algae vats'), [('farm', 'algae vats')], ('dorm', 'shift bunks')),
    'fish farm':          (('farm', 'fish tanks'), [('work', 'fish processing')], ('dorm', 'shift bunks')),
    'bathhouse':          (('leisure', 'baths'), [('leisure', 'steam rooms')], ('dorm', 'staff bunks')),
    'brothel':            (('leisure', 'lounge and bar'), [('leisure', 'private rooms')], ('dorm', 'staff rooms')),
    'tenement':           (('shop', 'corner shop'), [('living', 'flats')], ('living', 'flats')),
    'data broker':        (('office', 'front office'), [('office', 'records room')], ('living', "broker's flat")),
    'tailor':             (('shop', 'tailor shop'), [('work', 'sewing room')], ('living', 'family flat')),
}
BY_DEPTH = {   # which businesses go where: heavy, hot work deep (waste heat goes into the bowl), trade near the metro, quiet trades and homes high
    'deep':  ['air plant', 'water works', 'heat exchange', 'algae farm', 'algae farm', 'fish farm', 'bathhouse', 'machine shop', 'machine shop'],
    'mid':   ['noodle works', 'noodle works', 'bakery', 'hostel', 'hostel', 'suit repair', 'street clinic', 'assay lab', 'card hall', 'brothel', 'machine shop', 'electronics repair'],
    'upper': ['tailor', 'card hall', 'hostel', 'data broker', 'brothel', 'street clinic', 'suit repair', 'electronics repair', 'assay lab'],
}
def floors_of(name, n):
    lo, mids, hi = PROGRAMS[name]
    return [lo] + [mids[i % len(mids)] for i in range(n - 2)] + [hi]
def full_rooms(cell, k):   # at least three room triangles; anything else in the hexagon is street (the stair gets a partition there)
    if any((cell, t, k) in LOW for t in range(6)) or (cell, k) in FOREIGN or (cell in WARE_CELLS and k in (0, -1)): return False
    if any(u[0] == cell and u[2] == k for u in HOME): return False        # the neighbourhoods are homes, not compounds
    if k == 0 and CELLS[cell][0] > 0: return False      # the station side of the arrivals floor stays shops, food and services
    ts = [t for t in range(6) if P(cell, t, k)]
    rooms = [t for t in ts if ttype(cell, t, k) == 'room']
    return len(ts) == 6 and len(rooms) >= 3 and all(ttype(cell, t, k) in ('room', 'road') for t in ts) and not any(node_of(cell, t, k) in SPECIAL for t in rooms)
def fronts_street(cell, k):
    return any(PUBLIC_ADJ[node_of(cell, t, k)] for t in range(6) if ttype(cell, t, k) == 'room')
COMPOUNDS = []
COMP_ROOM = {}        # room node -> compound index
ccells = [c for c in CELLS if c not in STAIRS and c not in VOIDS and c not in EXITS]
random.shuffle(ccells)
# the three air plants are placed first: deep, spread across the pocket, each a whole hexagon column of 3 or 4 floors with no
# street through it (so its scrubber and electrolyser floors have room for the machines)
def solid(cell, k): return full_rooms(cell, k) and all(ttype(cell, t, k) == 'room' for t in range(6)) and fronts_street(cell, k)
air_sites = []
for cell in ccells:
    for k0 in range(KMIN, 1):
        n_ = 4 if all(solid(cell, k) for k in range(k0, k0 + 4)) else 3 if all(solid(cell, k) for k in range(k0, k0 + 3)) else 0
        if n_: air_sites.append((cell, k0, n_))
def site_spread(tri): return min(math.dist(CELLS[a[0]], CELLS[b[0]]) for a, b in itertools.combinations(tri, 2))
import itertools
best_air = max(itertools.combinations(air_sites, 3), key=lambda tri: (round(site_spread(tri) / 10), -sum(a[1] for a in tri), sum(a[2] for a in tri))) if len(air_sites) >= 3 else ()
for cell, k0, n_ in best_air:
    ci = len(COMPOUNDS)
    COMPOUNDS.append(dict(cell=cell, k0=k0, k1=k0 + n_ - 1, type='air plant', floors=floors_of('air plant', n_), reserved_air=True))
    for i in range(n_):
        COMP_AT[(cell, k0 + i)] = ci
        for t in range(6):
            nd = node_of(cell, t, k0 + i)
            if nd and nd[0] != 'S': COMP_ROOM[nd] = ci
for cell in ccells:
    k = KMIN
    while k <= KMAX:
        if (cell, k) in COMP_AT or not (full_rooms(cell, k) and fronts_street(cell, k)) or random.random() > float(os.environ.get('CPROB', '0.75')):
            k += 1; continue
        run = 1
        while k + run <= KMAX and run < 4 and full_rooms(cell, k + run) and (cell, k + run) not in COMP_AT: run += 1
        if run < 2: k += 1; continue
        n = random.choice([s for s in (2, 3, 3, 4) if s <= run])
        name = random.choice(BY_DEPTH['deep' if k <= -3 else 'mid' if k <= 2 else 'upper'])
        ci = len(COMPOUNDS)
        COMPOUNDS.append(dict(cell=cell, k0=k, k1=k + n - 1, type=name, floors=floors_of(name, n)))
        for i in range(n):
            COMP_AT[(cell, k + i)] = ci
            for t in range(6):
                nd = node_of(cell, t, k + i)
                if nd and nd[0] != 'S': COMP_ROOM[nd] = ci
        k += n + int(os.environ.get('CGAP', '1'))
print('compounds', len(COMPOUNDS), 'rooms in compounds', len(COMP_ROOM))

# ------------------------------------------------------------------ life support: the air plants are sized for this pocket, not picked at random
# Three air plants, spread round the deep levels so one fire or sabotage can't take out the town's air, sized so that any two of them
# carry the peak load. Each has CO2 scrubber floors, an electrolyser floor with the liquid-oxygen reserve tanks, and shift bunks on top.
import itertools
SCRUB_KG = 150.0        # kg CO2 removed per day by one scrubber skid (a regenerating pair of amine sorbent beds)
STACK_KG = 185.0        # kg O2 per day from one 50 kW electrolyser stack (about 8 kg an hour)
STACK_KW = 50.0
LOX_T = 3.0             # tonnes of liquid oxygen in each plant's reserve tank
AIR_PROGRAM = {3: [('plant', 'CO2 scrubbers'), ('plant', 'electrolysers, O2 tanks'), ('dorm', 'shift bunks')],
               4: [('plant', 'CO2 scrubbers'), ('plant', 'CO2 scrubbers'), ('plant', 'electrolysers, O2 tanks'), ('dorm', 'shift bunks')]}
def comp_rooms(ci, k): return sorted({n for t in range(6) for n in [node_of(COMPOUNDS[ci]['cell'], t, k)] if n and n[0] != 'S' and COMP_ROOM.get(n) == ci}, key=str)
def full_count(ci): return sum(1 for k in range(COMPOUNDS[ci]['k0'], COMPOUNDS[ci]['k1'] + 1) for n in comp_rooms(ci, k) for b in bays(n) if len(room_tris(b)) == 2)
def plant_room_cap(ci):     # (scrubber skids, electrolyser stacks) the plant's floors can hold
    cp = COMPOUNDS[ci]; n = cp['k1'] - cp['k0'] + 1; ns = 2 if n >= 4 else 1
    def cap(k, full, half): return sum(full if len(room_tris(b)) == 2 else half for r in comp_rooms(ci, k) for b in bays(r))
    return sum(cap(cp['k0'] + i, 4, 1) for i in range(ns)), cap(cp['k0'] + ns, 2, 1)
def fits(ci): sc, st = plant_room_cap(ci); return sc >= 8 and st >= 5        # sized with room to spare; checked exactly below
cand = [ci for ci, cp in enumerate(COMPOUNDS) if cp.get('reserved_air')]
if len(cand) < 3: cand = [ci for ci, cp in enumerate(COMPOUNDS) if 2 <= cp['k1'] - cp['k0'] <= 3 and cp['k0'] <= -3 and fits(ci)]
if len(cand) < 3: cand = [ci for ci, cp in enumerate(COMPOUNDS) if 2 <= cp['k1'] - cp['k0'] <= 3 and cp['k0'] <= 0 and fits(ci)]
def spread(tri): return min(math.dist(CELLS[COMPOUNDS[a]['cell']], CELLS[COMPOUNDS[b]['cell']]) for a, b in itertools.combinations(tri, 2))
AIR = list(max(itertools.combinations(sorted(cand), 3), key=lambda tri: (round(spread(tri) / 10), sum(full_count(ci) for ci in tri))))
AIR.sort(key=lambda ci: CELLS[COMPOUNDS[ci]['cell']][0])          # A1 west to A3 east
for ci, cp in enumerate(COMPOUNDS):
    n = cp['k1'] - cp['k0'] + 1
    if ci in AIR:
        cp['type'] = 'air plant'; cp['floors'] = list(AIR_PROGRAM[min(n, 4)]) if n <= 4 else None
        cp['air'] = 'A%d' % (AIR.index(ci) + 1)
    elif cp['type'] == 'air plant':      # no stray air plants: the town's air comes from the three sized ones
        cp['type'] = 'water works' if cp['k0'] <= -3 else 'machine shop'; cp['floors'] = floors_of(cp['type'], n)
COMP_LAND = [pick_landing(cp['cell'], range(cp['k0'] + 1, cp['k1'] + 1), LAND_PRIV, lambda ty: ty == 'room') for cp in COMPOUNDS]
print('air plants', [(COMPOUNDS[ci]['air'], COMPOUNDS[ci]['k0'], COMPOUNDS[ci]['k1'], tuple(round(v) for v in CELLS[COMPOUNDS[ci]['cell']])) for ci in AIR])

def station_dist(n): x, y, z = node_pos(n); return math.dist((x, y), (0, 3))
# named rooms of the arrivals floor, each the free room nearest its spot (and on a street where it serves the public)
NAMED = {}
for name_, f_, x_, y_, pub_ in (('Ticket office', 'office', 14, -8, True), ('Left luggage', 'shop', 14, 13, True), ('Transit police post', 'office', 14, 17, True),
                                ('Money changer', 'shop', 14, 29, True), ('Customs and weighing', 'office', -13, 1, True),
                                ('Freight forwarder', 'work', -19, 7, True), ('Freight forwarder', 'work', -20, -35, True),
                                ('Hiring hall: SubstrataSys', 'office', 24, 17, True), ('Hiring hall: Katabatic', 'office', 21, 30, True)):
    pool_ = [n for n in ROOMS if n[2] == 0 and n not in COMP_ROOM and n not in SPECIAL and n not in NAMED and n not in WAREHOUSE and n not in HOME and (PUBLIC_ADJ[n] or not pub_)]
    if not pool_: continue
    n = min(pool_, key=lambda n: math.dist(node_pos(n)[:2], (x_, y_)))
    NAMED[n] = name_; SPECIAL[n] = f_
ZONE0 = {   # level 0, by quarter: (rooms on a street, rooms inside the block), each [(function, weight)]
    'north':  ([('food', 3.5), ('shop', 2.5), ('leisure', 1.5), ('office', 1.5)], [('office', 5), ('work', 3), ('shop', 2)]),     # hiring, trade
    'centre': ([('food', 5), ('shop', 3), ('leisure', 1), ('office', 1)], [('office', 5), ('work', 3), ('shop', 2)]),        # round the plaza
    'south':  ([('food', 3), ('shop', 2.5), ('work', 2), ('office', 1.5)], [('work', 5), ('office', 3), ('shop', 2)]),
    'west':   ([('food', 3), ('shop', 2.5), ('work', 2.5), ('leisure', 1)], [('work', 6), ('office', 4)])}                 # behind the tube
RNG0 = random.Random(1801)
def zone0(x, y): return 'west' if x < 0 else 'north' if y > 12 else 'south' if y < -12 else 'centre'
FUNC = {}
for n in ROOMS:
    if n in SPECIAL: FUNC[n] = SPECIAL[n]; continue
    if n in WAREHOUSE: FUNC[n] = 'warehouse'; continue
    if n in HOME: FUNC[n] = 'living'; continue
    if any((c, t, n[2]) in LOW for c, t in room_tiles(n)) and n not in COMP_ROOM: FUNC[n] = 'storage'; continue      # under the dome: too low to stand
    if n in COMP_ROOM:
        cp = COMPOUNDS[COMP_ROOM[n]]; FUNC[n] = cp['floors'][n[2] - cp['k0']][0]; continue
    k = n[2]
    if k == 0:
        x_, y_, _ = node_pos(n); opts = ZONE0[zone0(x_, y_)][0 if PUBLIC_ADJ[n] else 1]
        FUNC[n] = RNG0.choices([o[0] for o in opts], [o[1] for o in opts])[0]; continue
    r = random.random()
    if PUBLIC_ADJ[n]:
        if abs(k) <= 2 and station_dist(n) < 30: FUNC[n] = 'food' if r < 0.55 else 'shop' if r < 0.85 else 'work'
        else: FUNC[n] = 'food' if r < 0.35 else 'shop' if r < 0.65 else 'work' if r < 0.85 else 'leisure'
    else:              # inside the blocks: workshops deep, offices high
        if k <= -3: FUNC[n] = 'work' if r < 0.8 else 'office'
        elif k <= 0: FUNC[n] = 'work' if r < 0.6 else 'office' if r < 0.9 else 'shop'
        else: FUNC[n] = 'office' if r < 0.55 else 'work' if r < 0.85 else 'shop'
COMMERCIAL = ('food', 'shop', 'clinic', 'leisure')
WIDE = COMMERCIAL + ('warehouse',)

# residents' halls: on every floor its stair serves, a neighbourhood gets its stair hall (the half of the stair hexagon)
# and an interstitial hallway: a corridor 1.4 m wide that runs in the seams between hexagon buildings (on the shared outer
# walls, half from each side), from the stair hall to every home of the block. Homes open onto the hallway (or the
# street), never through another home or a business. The hallway is part of the hall: one node of the door graph.
HALLS = set(); HALL_ZONE = {}
HALLWAY = {}          # (level, zone) -> list of seam segments (pa, pb)
HW_HOMES = {}         # home -> (stair-hall unit, the seam segment it opens from)
HW_W = 1.4
HW_DBG = []
VK_FINE = False
def _vk(p):
    # a vertex key. On cluster levels a 5 cm grid, so a corner reached from two hexagon centres is one key; elsewhere the
    # original rounding, which the hallways there were planned with
    if VK_FINE: return (int(round(p[0] * 20)), int(round(p[1] * 20)))
    return (round(p[0], 1), round(p[1], 1))
def _unit_adj(k):
    g = defaultdict(set)
    for cell in CELLS:
        if k not in LEVELS_OF[cell]: continue
        for key, A_, B_, p, q in edges_at(cell, k):
            na = node_of(A_[0], A_[1], k) if A_ else None; nb = node_of(B_[0], B_[1], k) if B_ else None
            if na and nb and na != nb: g[na].add(nb); g[nb].add(na)
    return g
CLUSTER_LV = set(CLUSTER_AT)      # levels where the hallway runs in the seams only and homes are re-split to face it
SPLITS = {}           # (cell, level) -> d: a whole hexagon of two homes split along the diameter through vertices d, d+3
LOBBY = {}            # (cell, level) -> radius of a hallway lobby at the hexagon's centre
RL = 1.8
def _seams(k):
    out = []          # (key a, key b, pa, pb, unit a, unit b, kind)
    for cell in CELLS:
        if k not in LEVELS_OF[cell] or cell in STAIRS: continue
        c = CELLS[cell]
        for t in range(6):         # seams: the shared outer wall of two hexagons
            n2 = neighbour(cell, t)
            if n2 not in CELLS or n2 in STAIRS or not (P(cell, t, k) and P(n2, t + 3, k)) or n2 < cell: continue
            if ttype(cell, t, k) != 'room' or ttype(n2, t + 3, k) != 'room': continue
            a, b = UNIT_OF.get((cell, t, k)), UNIT_OF.get((n2, (t + 3) % 6, k))
            if not a or not b or a == b or any(u in COMP_ROOM or u in SPECIAL or u in WAREHOUSE for u in (a, b)): continue
            out.append((_vk(hv(c, t)), _vk(hv(c, t + 1)), hv(c, t), hv(c, t + 1), a, b, 'seam', ((cell, t % 6), (n2, (t + 3) % 6))))
        if (cell, k) in HS_AT or (cell, k) in COMP_AT: continue
        us = sorted({UNIT_OF.get((cell, t, k)) for t in range(6)} - {None}, key=str)
        whole = (all(ttype(cell, t, k) == 'room' for t in range(6)) and len(us) == 2 and all(u[0] == cell and len(UNITS[u]) == 3 for u in us)
                 and all(FUNC.get(u) == 'living' for u in us))
        for t in range(6):         # spokes: centre to vertex t, between tiles t-1 and t
            if whole:              # a hexagon of two homes can be split along any diameter: the hallway picks one
                out.append((('c', cell, t % 3), _vk(hv(c, t)), c, hv(c, t), us[0], us[1], ('dspoke', cell, t)))
                continue
            if ttype(cell, t - 1, k) != 'room' or ttype(cell, t, k) != 'room': continue
            a, b = UNIT_OF.get((cell, (t - 1) % 6, k)), UNIT_OF.get((cell, t, k))
            if not a or not b or a == b or any(u in COMP_ROOM or u in SPECIAL or u in WAREHOUSE for u in (a, b)): continue
            out.append((('c', cell), _vk(hv(c, t)), c, hv(c, t), a, b, ('spoke', cell, t)))
    return out
for k in range(KMIN, KMAX + 1):
    seams = None; banned = set(); VK_FINE = False
    for h in HS:
        if not (h['k0'] <= k <= h['k1']): continue
        hall_u = (h['cell'], 0, k)
        if hall_u not in HOME: continue
        HALLS.add(hall_u); HALL_ZONE[hall_u] = (k, h['zone']); FUNC[hall_u] = 'hall'; HOME.discard(hall_u)
        if (h['cell'] in CLUSTER_AT.get(k, {})) != VK_FINE: seams = None
        VK_FINE = h['cell'] in CLUSTER_AT.get(k, {})
        seams = seams if seams is not None else _seams(k)
        block = {u for u in HOME if HOME_ZONE.get(u) == (k, h['zone'])}
        inc = defaultdict(list)
        for i, sm in enumerate(seams): inc[sm[0]].append(i); inc[sm[1]].append(i)
        chosen = set(); served = {}
        def ok_seg(i):
            sm = seams[i]; kd = sm[6]
            if i in banned: return False
            if kd != 'seam' and kd[0] == 'dspoke' and not (sm[4] in block and sm[5] in block): return False
            return True
        def take(i):
            chosen.add(i); sm = seams[i]
            for u in (sm[4], sm[5]):
                if u in block and u not in served: served[u] = i
            if sm[6] != 'seam' and sm[6][0] == 'dspoke':          # the hexagon's diameter is now fixed
                _, cell, t = sm[6]
                for j, sm2 in enumerate(seams):
                    if sm2[6] != 'seam' and sm2[6][0] == 'dspoke' and sm2[6][1] == cell and sm2[6][2] % 3 != t % 3: banned.add(j)
        c0 = CELLS[h['cell']]; src = {_vk(hv(c0, h['half'][0] + i)) for i in range(4)}     # the corners of the stair hall
        if h['cell'] in CLUSTER_AT.get(k, {}):
            # the cluster rule: the hallway runs only in the seams between hexagons, never through one. A hexagon of two
            # homes is re-split along whichever diameter puts both of them on it, so it is served once the hallway runs
            # along two of its tiles
            spl = set()
            for cell in {u[0] for u in block}:
                us = [u for u in block if u[0] == cell]
                if (len(us) == 2 and set(us) == {(cell, 0, k), (cell, 1, k)} and (cell, k) not in HS_AT and (cell, k) not in COMP_AT and all(len(UNITS[u]) == 3 and all(c_ == cell for c_, _ in UNITS[u]) for u in us)
                        and all(ttype(cell, t, k) == 'room' for t in range(6))):
                    spl.add(cell)
            st_ = defaultdict(set); served = {}
            sidx = [i for i, sm in enumerate(seams) if sm[6] == 'seam']
            incs = defaultdict(list)
            for i in sidx: incs[seams[i][0]].append(i); incs[seams[i][1]].append(i)
            def helps(i):
                for (c_, t_) in seams[i][7]:
                    u_ = UNIT_OF.get((c_, t_, k))
                    if c_ in spl: 
                        if len(st_[c_]) < 2 and t_ not in st_[c_]: return True
                    elif u_ in block and u_ not in served: return True
                return False
            def take_c(i):
                chosen.add(i)
                for (c_, t_) in seams[i][7]:
                    u_ = UNIT_OF.get((c_, t_, k))
                    if c_ in spl: st_[c_].add(t_)
                    elif u_ in block and u_ not in served: served[u_] = i
            while True:
                dist = {}; prev = {}; pq = []
                for v in src | {seams[i][0] for i in chosen} | {seams[i][1] for i in chosen}:
                    dist[v] = 0.0; heapq.heappush(pq, (0.0, str(v), v))
                hit = None
                while pq:
                    d_, _, v = heapq.heappop(pq)
                    if d_ > dist.get(v, 1e9): continue
                    cand = [i for i in incs[v] if i not in chosen and helps(i)]
                    if cand: hit = (v, cand[0]); break
                    for i in incs[v]:
                        if i in chosen: continue
                        sm = seams[i]; w_ = 1.0 if (sm[4] in block or sm[5] in block) else 1.8
                        u_ = sm[1] if sm[0] == v else sm[0]
                        if d_ + w_ < dist.get(u_, 1e9): dist[u_] = d_ + w_; prev[u_] = (v, i); heapq.heappush(pq, (d_ + w_, str(u_), u_))
                if not hit: break
                v, i = hit; take_c(i)
                while v in prev: v, j = prev[v]; take_c(j)
            for cell in spl:          # each such hexagon split so both of its homes have a served tile
                ts_ = st_[cell]
                ds = [d for d in range(3) if any(t in ts_ for t in ((d, d + 1, d + 2))) and any(t in ts_ for t in ((d + 3) % 6, (d + 4) % 6, (d + 5) % 6))]
                if ds:
                    d = ds[0]; SPLITS[(cell, k)] = d
                    for ui, half_ in enumerate(([(d + i) % 6 for i in range(3)], [(d + 3 + i) % 6 for i in range(3)])):
                        u = (cell, ui, k)
                        for i in chosen:
                            if any(c_ == cell and t_ in half_ for c_, t_ in seams[i][7]): served[u] = i; break
            HALLWAY[(k, h['zone'])] = [(seams[i][2], seams[i][3]) for i in sorted(chosen)]
            _un = [u for u in block if u not in served]
            HW_DBG.append((k, h['zone'], len(block), len(served), len(_un)))
            for u, i in served.items(): HW_HOMES[u] = (hall_u, seams[i])
            continue
        while True:
            todo = {u for u in block if u not in served}
            if not todo: break
            dist = {}; prev = {}; pq = []
            for v in src | {sm[0] for i in chosen for sm in [seams[i]]} | {sm[1] for i in chosen for sm in [seams[i]]}:
                dist[v] = 0.0; heapq.heappush(pq, (0.0, str(v), v))
            hit = None
            while pq:
                d_, _, v = heapq.heappop(pq)
                if d_ > dist.get(v, 1e9): continue
                cand = [i for i in inc[v] if i not in chosen and ok_seg(i) and (seams[i][4] in todo or seams[i][5] in todo)]
                if cand: hit = (v, cand[0]); break
                for i in inc[v]:
                    if i in chosen or not ok_seg(i): continue
                    sm = seams[i]; w_ = (1.0 if (sm[4] in block or sm[5] in block) else 1.8) * (1.0 if sm[6] == 'seam' else 0.6)
                    u_ = sm[1] if sm[0] == v else sm[0]
                    if d_ + w_ < dist.get(u_, 1e9): dist[u_] = d_ + w_; prev[u_] = (v, i); heapq.heappush(pq, (d_ + w_, str(u_), u_))
            if not hit: break
            v, i = hit; take(i)
            while v in prev: v, j = prev[v]; take(j)
        HALLWAY[(k, h['zone'])] = [(seams[i][2], seams[i][3]) for i in sorted(chosen)]
        for i in chosen:
            kd = seams[i][6]
            if kd == 'seam': continue
            LOBBY[(kd[1], k)] = RL
            if kd[0] == 'dspoke': SPLITS.setdefault((kd[1], k), kd[2] % 3)
        _un = [u for u in block if u not in served]
        HW_DBG.append((k, h['zone'], len(block), len(served), len(_un)))
        for u, i in served.items(): HW_HOMES[u] = (hall_u, seams[i])
# a hexagon the hallway crosses is split along its diameter, its two homes either side; bathrooms in every lobby
# hexagon move to the middle tile of their home, away from the hallway
for (cell, k), d in SPLITS.items():
    halves = ([(d + i) % 6 for i in range(3)], [(d + 3 + i) % 6 for i in range(3)])
    for ui, ts in enumerate(halves):
        u = (cell, ui, k); UNITS[u] = [(cell, t) for t in ts]
        for t in ts: UNIT_OF[(cell, t, k)] = u
for (cell, k) in LOBBY:
    lob_sp = {tt for (k_, z_), l in HALLWAY.items() if k_ == k for a, b in l for tt in range(6) if math.dist(a, CELLS[cell]) < 0.1 and math.dist(b, hv(CELLS[cell], tt)) < 0.1}
    for u in {UNIT_OF.get((cell, t, k)) for t in range(6)} - {None}:
        ts = [t for c3, t in UNITS[u] if c3 == cell]
        free = [t for t in ts if t not in lob_sp and (t + 1) % 6 not in lob_sp]
        if free: WET_OVR[u] = free[len(free) // 2]
# the hallway as floor: the seams buffered 0.7 m each side, kept inside the room tiles of the floor
CORR_LOSS = defaultdict(float); CHAMFERS = {}
for k in range(KMIN, KMAX + 1):
    segs = [sg for (k_, z_), l in HALLWAY.items() if k_ == k for sg in l]
    if not segs: continue
    rooms_k = sunion([SPoly(tri_pts(c, t)) for c in CELLS if k in LEVELS_OF[c] for t in range(6) if ttype(c, t, k) == 'room'])
    lobs = [SPoly([(CELLS[c][0] + (hv(CELLS[c], t)[0] - CELLS[c][0]) * r_ / R, CELLS[c][1] + (hv(CELLS[c], t)[1] - CELLS[c][1]) * r_ / R) for t in range(6)])
            for (c, k_), r_ in LOBBY.items() if k_ == k]
    from shapely.ops import linemerge as _lm         # joined end to end first, so each bend is one clean mitre, not two notched ends
    poly = sunion([_lm(sunion([SLine(sg) for sg in segs])).buffer(HW_W / 2, cap_style=2, join_style=2)] + lobs)
    # where a hallway ends at a street on a corner of the facade, the strip meets the street on two short slanted faces:
    # widen that end into a small porch along one face so the residents' street door gets a straight 1.5 m of wall
    streets_k = sunion([SPoly(tri_pts(c, t)) for c in CELLS if k in LEVELS_OF[c] for t in range(6) if ttype(c, t, k) in ('road', 'plaza')])
    porches = []
    for sg in segs:
        for p_ in (sg[0], sg[-1]):
            if streets_k.distance(SPoint(p_)) > 0.05: continue
            near = poly.intersection(SPoint(p_).buffer(1.6)).boundary
            if near.intersection(streets_k.buffer(0.03)).length >= 1.3: continue     # it already meets the street square on
            best = None
            for c in CELLS:
                if k not in LEVELS_OF[c] or math.dist(CELLS[c], p_) > R + 0.1: continue
                for t in range(6):
                    for w in (hv(CELLS[c], t - 1), hv(CELLS[c], t + 1)):
                        if math.dist(hv(CELLS[c], t), p_) > 0.05: continue
                        d_ = math.dist(p_, w); ux, uy = (w[0] - p_[0]) / d_, (w[1] - p_[1]) / d_
                        mid = (p_[0] + ux * 0.75, p_[1] + uy * 0.75)
                        for sgn in (1, -1):
                            if not streets_k.contains(SPoint(mid[0] - uy * sgn * 0.3, mid[1] + ux * sgn * 0.3)): continue
                            q = SPoly([p_, (p_[0] + ux * 1.6, p_[1] + uy * 1.6), (p_[0] + ux * 1.6 + uy * sgn * 1.0, p_[1] + uy * 1.6 - ux * sgn * 1.0),
                                       (p_[0] + uy * sgn * 1.0, p_[1] - ux * sgn * 1.0)]).intersection(rooms_k)
                            if best is None or q.area > best.area: best = q
            if best is not None and best.area > 0.8: porches.append(best)
    if porches: poly = sunion([poly] + porches)
    poly = poly.buffer(0.9, join_style=2).buffer(-0.9, join_style=2)          # close the slivers between branches: no jogged walls
    poly = poly.intersection(rooms_k).buffer(0)
    poly = sunion([g for g in (getattr(poly, 'geoms', None) or [poly]) if g.geom_type == 'Polygon' and g.area > 0.3]) if not poly.is_empty else poly
    # no spiked room corners: where a hallway wall meets another wall of a room at a sharp angle, the tip goes to the hallway
    import sys as _s; _s.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from chamfer import chamfer_corr
    _rooms = defaultdict(list)
    for c in CELLS:
        if k not in LEVELS_OF[c]: continue
        for t in range(6):
            if ttype(c, t, k) == 'room' and UNIT_OF.get((c, t, k)): _rooms[UNIT_OF[(c, t, k)]].append(SPoly(tri_pts(c, t)))
    poly, n_ch = chamfer_corr(poly, [sunion(v_) for v_ in _rooms.values()])
    poly = poly.intersection(rooms_k).buffer(0); CHAMFERS[k] = n_ch
    CORR[lvtag(k)] = poly
    for c in CELLS:
        if k not in LEVELS_OF[c]: continue
        for t in range(6):
            u = UNIT_OF.get((c, t, k))
            if u: CORR_LOSS[u] += SPoly(tri_pts(c, t)).intersection(poly).area * 10.7639
# ------------------------------------------------------------------ indoor public passages (PASS_LV)
# Buildings left without a street of their own (the side streets on these levels were built over) are reached by public
# passages PASS_W wide running in the seams between hexagons, from the street to each of them, never through a building,
# never along a residents' hallway. Each such building gets a door onto its passage; the passage is open to the street.
PASS = {}            # level tag -> passage floor polygon
PASS_DOOR = {}       # unit -> its door onto the passage (x, y)
PASS_SERVED = {}     # unit -> (street node at its mouth, door seam endpoints)
PASS_SEGS = defaultdict(list)
def _front(u):
    k = u[2]
    for c, t in UNITS[u]:
        n2 = neighbour(c, t)
        if n2 in CELLS and ttype(n2, (t + 3) % 6, k) in ('road', 'plaza'): return True
        if ttype(c, (t + 1) % 6, k) in ('road', 'plaza') or ttype(c, (t - 1) % 6, k) in ('road', 'plaza'): return True
    return False
_vk_save = VK_FINE; VK_FINE = True
for k in sorted(PASS_LV):
    hw_keys = {frozenset((_vk(a), _vk(b))) for (kk, z_), segs_ in HALLWAY.items() if kk == k for a, b in segs_}
    def bad_u(u): return u is None or u in COMP_ROOM or u in HALLS or u[0] in STAIRS or (u[0], k) in HS_AT
    def side_ok(c_, u_):          # may the passage take its width out of this side? not out of a stair, compound or residents' hall
        return u_ is not None and c_ not in STAIRS and u_ not in COMP_ROOM and u_ not in HALLS and (c_, k) not in HS_AT and u_ not in WAREHOUSE
    seams_p = []
    for c in CELLS:
        if k not in LEVELS_OF[c]: continue
        for t in range(6):
            n2 = neighbour(c, t)
            if n2 not in CELLS or n2 < c: continue
            if ttype(c, t, k) != 'room' or ttype(n2, (t + 3) % 6, k) != 'room': continue
            a, b = UNIT_OF.get((c, t, k)), UNIT_OF.get((n2, (t + 3) % 6, k))
            if a == b or a in HALLS or b in HALLS: continue
            oka, okb = side_ok(c, a), side_ok(n2, b)
            if not (oka or okb): continue
            pa, pb = hv(CELLS[c], t), hv(CELLS[c], t + 1)
            if frozenset((_vk(pa), _vk(pb))) in hw_keys: continue
            # a side it cannot take width from is not a building it can open into either
            seams_p.append((_vk(pa), _vk(pb), pa, pb, a if oka else None, b if okb else None, c if oka and not okb else n2 if okb and not oka else None))
    targets = {u for u in UNITS if u[2] == k and u not in HOME and not bad_u(u) and u not in WAREHOUSE and u not in SPECIAL and not _front(u)}
    src = {}
    for c in CELLS:
        if k not in LEVELS_OF[c]: continue
        for t in range(6):
            if ttype(c, t, k) in ('road', 'plaza') and ((c, t) in STREET_KEPT.get(k, ()) or (c, k) in PLAZA_AT):
                for q in tri_pts(c, t)[1:]: src.setdefault(_vk(q), ('S', c, t, k))
    inc = defaultdict(list)
    for i, sm in enumerate(seams_p): inc[sm[0]].append(i); inc[sm[1]].append(i)
    chosen = set(); served = {}
    def helps(i): return any(u in targets and u not in served for u in seams_p[i][4:6])
    def take(i):
        chosen.add(i)
        for u in seams_p[i][4:6]:
            if u in targets and u not in served: served[u] = i
    while True:
        dist = {}; prev = {}; pq = []
        for v in set(src) | {seams_p[i][0] for i in chosen} | {seams_p[i][1] for i in chosen}:
            dist[v] = 0.0; heapq.heappush(pq, (0.0, str(v), v))
        hit = None
        while pq:
            d_, _, v = heapq.heappop(pq)
            if d_ > dist.get(v, 1e9): continue
            cand = [i for i in inc[v] if i not in chosen and helps(i)]
            if cand: hit = (v, cand[0]); break
            for i in inc[v]:
                if i in chosen: continue
                sm = seams_p[i]
                w_ = 1.0 if (sm[4] in targets or sm[5] in targets) else 3.0 if (sm[4] in HOME or sm[5] in HOME) else 1.6
                u_ = sm[1] if sm[0] == v else sm[0]
                if d_ + w_ < dist.get(u_, 1e9): dist[u_] = d_ + w_; prev[u_] = (v, i); heapq.heappush(pq, (d_ + w_, str(u_), u_))
        if not hit: break
        v, i = hit; take(i)
        while v in prev: v, j = prev[v]; take(j)
    # each served building's way out: along the passage to the nearest street vertex
    adj = defaultdict(list)
    for i in chosen: adj[seams_p[i][0]].append((seams_p[i][1], i)); adj[seams_p[i][1]].append((seams_p[i][0], i))
    for u, i in served.items():
        from collections import deque as _dq
        start = seams_p[i][0]; seen = {start}; q = _dq([start]); mouth = None
        while q:
            v = q.popleft()
            if v in src: mouth = src[v]; break
            for w, _ in adj[v]:
                if w not in seen: seen.add(w); q.append(w)
        if mouth: PASS_SERVED[u] = (mouth, seams_p[i])
    PASS_SEGS[k] = [(seams_p[i][2], seams_p[i][3], seams_p[i][6]) for i in sorted(chosen)]
    if os.environ.get('PDBG'):
        for u in sorted(targets - set(served), key=str):
            ts_ = [i for i, sm in enumerate(seams_p) if u in sm[4:6]]
            print('PDBG unreached', u, FUNC.get(u), UNITS[u], 'seams touching', len(ts_), 'nbrs', sorted({str(sm[5] if sm[4] == u else sm[4]) for sm in (seams_p[i] for i in ts_)}))
    print('passages level', k, 'buildings without a street', len(targets), 'reached', len(PASS_SERVED and [u for u in PASS_SERVED if u[2] == k]), 'seams', len(chosen))
VK_FINE = _vk_save
from shapely.ops import linemerge as _lm2
for k, segs in PASS_SEGS.items():
    if not segs: continue
    rooms_k = sunion([SPoly(tri_pts(c, t)) for c in CELLS if k in LEVELS_OF[c] for t in range(6) if ttype(c, t, k) == 'room'])
    two = [(a, b) for a, b, one in segs if one is None]
    parts = [_lm2(sunion([SLine(sg) for sg in two])).buffer(PASS_W / 2, cap_style=2, join_style=2)] if two else []
    for a, b, one in segs:          # beside a stair or a compound the passage takes its whole width out of the other side
        if one is None: continue
        cx_, cy_ = CELLS[one]; left = (b[0] - a[0]) * (cy_ - a[1]) - (b[1] - a[1]) * (cx_ - a[0]) > 0
        parts.append(SLine([a, b]).buffer(PASS_W if left else -PASS_W, cap_style=2, join_style=2, single_sided=True))
    poly = sunion(parts)
    poly = poly.buffer(0.9, join_style=2).buffer(-0.9, join_style=2).intersection(rooms_k)
    if CORR.get(lvtag(k)) is not None: poly = poly.difference(CORR[lvtag(k)].buffer(0.15, join_style=2))
    _rooms = defaultdict(list)
    for c in CELLS:
        if k not in LEVELS_OF[c]: continue
        for t in range(6):
            if ttype(c, t, k) == 'room' and UNIT_OF.get((c, t, k)): _rooms[UNIT_OF[(c, t, k)]].append(SPoly(tri_pts(c, t)))
    import sys as _s; _s.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from chamfer import chamfer_corr
    poly, _ = chamfer_corr(poly, [sunion(v_) for v_ in _rooms.values()])
    poly = poly.intersection(rooms_k).buffer(0)
    poly = sunion([g for g in (getattr(poly, 'geoms', None) or [poly]) if g.geom_type == 'Polygon' and g.area > 0.5]) if not poly.is_empty else poly
    PASS[lvtag(k)] = poly
    for c in CELLS:
        if k not in LEVELS_OF[c]: continue
        for t in range(6):
            u = UNIT_OF.get((c, t, k))
            if u: CORR_LOSS[u] += SPoly(tri_pts(c, t)).intersection(poly).area * 10.7639
    print('passage floor level', k, round(poly.area, 1), 'm2')
for lt in set(CORR) | set(PASS):     # what walls and furniture keep out of: hallways and passages
    CLIP[lt] = sunion([g for g in (CORR.get(lt), PASS.get(lt)) if g is not None and not g.is_empty])
print('hw dbg', HW_DBG); print('residents halls', len(HALLS), 'stair halls;', sum(len(v) for v in HALLWAY.values()), 'seams of hallway; homes on it', len(HW_HOMES), 'of', len(HOME))


NODES = ROOMS + STREETS + ['PLATFORM']
EDGES = []    # (a, b, kind, data, forced)
DROPPED = []  # compound walls left without a door
for cell in CELLS:
    for k in LEVELS_OF[cell]:
        for key, A_, B_, p, q in edges_at(cell, k):
            na = node_of(A_[0], A_[1], k) if A_ else None; nb = node_of(B_[0], B_[1], k) if B_ else None
            if not na or not nb or na == nb: continue
            mid = ((p[0] + q[0]) / 2, (p[1] + q[1]) / 2)
            sa, sb = na[0] == 'S', nb[0] == 'S'
            ca, cb = COMP_ROOM.get(na), COMP_ROOM.get(nb)
            if (ca is not None or cb is not None) and ca != cb:     # an outside wall of a compound
                for ci, inner, outer in ((ca, na, nb), (cb, nb, na)):
                    if ci is None: continue
                    kind = 'front' if outer[0] == 'S' else 'door'
                    data = (key, k, mid, inner) if kind == 'front' else (key, k, mid)
                    e = (na, nb, kind, data, True)
                    DROPPED.append((ci, e, inner, outer, k))
                    if k == COMPOUNDS[ci]['k0']: COMPOUNDS[ci].setdefault('in_c', []).append((outer[0] != 'S', e, mid))
                    if k == COMPOUNDS[ci]['k1']: COMPOUNDS[ci].setdefault('out_c', []).append((outer[0] != 'S', COMP_ROOM.get(outer) is not None, e, mid))
                continue
            if sa and sb: EDGES.append((na, nb, 'open', (key, k, mid), True))
            elif sa or sb:
                room = nb if sa else na
                EDGES.append((na, nb, 'front', (key, k, mid, room), FUNC[room] in COMMERCIAL or (FUNC[room] == 'warehouse' and road_id(*(A_ if sa else B_), k) == 'dock')))
            else:
                EDGES.append((na, nb, 'door', (key, k, mid), key[0] == 'r'))
        if cell in STAIRS:
            sp_ = STAIR_SPANS.get(cell, (k, k))
            here = sorted({n for t in range(6) for n in [node_of(cell, t, k)] if n and (k <= sp_[0] or tri_in_sector(t, LAND_A.get(cell, 0), LAND_PUB))}, key=str)
            for n in here[1:]: EDGES.append((here[0], n, 'stair', (cell, k), True))
            up = [kk for kk in sorted(LEVELS_OF[cell]) if kk > k and any(node_of(cell, t, kk) and tri_in_sector(t, LAND_A.get(cell, 0), LAND_PUB) for t in range(6))]
            if up and here:
                there = sorted({n for t in range(6) for n in [node_of(cell, t, up[0])] if n and tri_in_sector(t, LAND_A.get(cell, 0), LAND_PUB)}, key=str)
                EDGES.append((here[0], there[0], 'stair', (cell, k, up[0]), True))
        if (cell, k) in COMP_AT:      # the private stair: every room on a floor opens onto it, and it climbs to the next floor
            ci = COMP_AT[(cell, k)]
            A_ = COMP_LAND[ci]
            here = sorted({n for t in range(6) for n in [node_of(cell, t, k)] if n in COMP_ROOM and (k == COMPOUNDS[ci]['k0'] or tri_in_sector(t, A_, LAND_PRIV))}, key=str)
            for n in here[1:]: EDGES.append((here[0], n, 'cstair', (cell, k), True))
            if k < COMPOUNDS[ci]['k1'] and here:
                there = sorted({n for t in range(6) for n in [node_of(cell, t, k + 1)] if n in COMP_ROOM and tri_in_sector(t, A_, LAND_PRIV)}, key=str)
                if there: EDGES.append((here[0], there[0], 'cstair', (cell, k, k + 1), True))
for u, (hu, sg) in HW_HOMES.items():
    EDGES.append((u, hu, 'hallway', (sg, u[2]), True))
for u, (mouth, sm) in PASS_SERVED.items():
    EDGES.append((u, mouth, 'passage', (('pd', u), u[2], ((sm[2][0] + sm[3][0]) / 2, (sm[2][1] + sm[3][1]) / 2), u), True))
_own = set(HW_HOMES)
for e in EDGES:
    for a, b in ((e[0], e[1]), (e[1], e[0])):
        if a in HOME and (b[0] == 'S' or b in HALLS) and e[2] in ('front', 'door'): _own.add(a)
_pair = set(); _kept = []
for e in EDGES:
    a, b, kind = e[0], e[1], e[2]
    if kind == 'door' and (a in HALLS or b in HALLS):
        h_, o_ = (a, b) if a in HALLS else (b, a)
        if o_ in HALLS or (o_ in HOME and HOME_ZONE[o_][1] == HALL_ZONE[h_][1]):
            if frozenset((a, b)) not in _pair: _pair.add(frozenset((a, b))); e = e[:4] + (True,)
            else: continue
    elif kind == 'front' and (a in HALLS or b in HALLS):
        h_ = a if a in HALLS else b
        if ('front', h_) not in _pair: _pair.add(('front', h_)); e = e[:4] + (True,)
    elif kind == 'door' and ((a in HOME and a in _own) or (b in HOME and b in _own)):
        continue          # a home with its own way in has no door into its neighbours
    _kept.append(e)
EDGES[:] = _kept
for h in HS:
    for k in range(h['k0'], h['k1']):
        a_, b_ = (h['cell'], 0, k), (h['cell'], 0, k + 1)
        if a_ in HALLS and b_ in HALLS: EDGES.append((a_, b_, 'hstair', (h['cell'], k, k + 1), True))
print('homes with their own door (street or hall)', len(_own), 'of', len(HOME))
LIFTS = []
for c in sorted(WARE_CELLS):
    b0 = None
    for u in sorted(u for u in WAREHOUSE if u[0] == c and u[2] == 0):
        if any(len(room_tris(b)) == 2 for b in bays(u)): b0 = next(b for b in bays(u) if len(room_tris(b)) == 2); break
    if b0 is None: continue
    x_, y_, _ = room_centroid(*b0); t_ = room_tris(b0)[0]
    lo = UNIT_OF.get((c, t_, -1))
    if lo is None or lo not in WAREHOUSE: continue
    LIFTS.append((c, x_, y_, UNIT_OF[(c, t_, 0)], lo))
    EDGES.append((lo, UNIT_OF[(c, t_, 0)], 'lift', (c, x_, y_), True))
# pick each compound's street entrance and back door
DOUBLE = set()        # (edge key, level): a wall with two entrances in it
for ci, cp in enumerate(COMPOUNDS):
    ins = cp.get('in_c', []); random.shuffle(ins); ins.sort(key=lambda r: r[0])           # streets first
    e = ins[0][1]; EDGES.append(e); cp['entrance'] = (cp['k0'], ins[0][2])
    st_ = [r for r in ins if not r[0] and r[1][3][0] != e[3][0]]        # a second street door on the lowest floor, on another wall if it can
    if not ins[0][0] and st_: EDGES.append(st_[0][1]); cp['entrance2'] = (cp['k0'], st_[0][2])
    else: DOUBLE.add((e[3][0], e[3][1])); cp['entrance2'] = cp['entrance']
    outs = [o for o in cp.get('out_c', []) if not (cp['k0'] == cp['k1'])]; random.shuffle(outs); outs.sort(key=lambda r: (r[1], r[0]))   # streets, then ordinary rooms
    if outs and outs[0][2] is not e:
        EDGES.append(outs[0][2]); cp['back'] = (cp['k1'], outs[0][3], 'street' if not outs[0][0] else 'room')
    else: cp['back'] = None
# station entrances: streets and the station plaza that reach the tube on level 0
STATION_GATES = []
for ga, gb, gname in GATE_SPANS:
    for n in STREETS:
        if n[3] != 0 or road_id(n[1], n[2], 0) != 'stn': continue
        pts_ = tri_pts(n[1], n[2])
        if not any(abs(p_[0] - AP) < 0.05 for p_ in pts_): continue         # only tiles with an edge on the tube wall
        ys_ = [p_[1] for p_ in pts_]
        if min(ys_) < gb and max(ys_) > ga:
            STATION_GATES.append((ga, gb, n))
            EDGES.append(('PLATFORM', n, 'gate', (AP, (max(ga, min(ys_)) + min(gb, max(ys_))) / 2), True))

# bridges across the light wells
BRIDGES = []
for vc in sorted(VOIDS):
    used = set()
    for d in random.sample((0, 1, 2), 3):
        na, nb = neighbour(vc, d), neighbour(vc, d + 3)
        if na not in CELLS or nb not in CELLS: continue
        ks = [k for k in range(KMIN, KMAX + 1) if k not in used and walkable(ttype(na, (d + 3) % 6, k)) and walkable(ttype(nb, d % 6, k)) and not (-1 <= k <= 1)
              and node_of(na, d + 3, k) not in COMP_ROOM and node_of(nb, d, k) not in COMP_ROOM]
        if not ks: continue
        k = random.choice(ks); used.add(k)
        c = CELLS[vc]; pa = hv(c, d); pb = hv(c, d + 1); pc = hv(c, d + 3); pd = hv(c, d + 4)
        ma = ((pa[0] + pb[0]) / 2, (pa[1] + pb[1]) / 2); mb = ((pc[0] + pd[0]) / 2, (pc[1] + pd[1]) / 2)
        BRIDGES.append((vc, d, k, ma, mb))
        EDGES.append((node_of(na, d + 3, k), node_of(nb, d, k), 'bridge', (vc, d, k, ma, mb), True))
BRIDGE_ENDS = set()
for vc, d, k, ma, mb in BRIDGES:
    BRIDGE_ENDS.add((neighbour(vc, d), (d + 3) % 6, k)); BRIDGE_ENDS.add((neighbour(vc, d + 3), d % 6, k))

parent = {n: n for n in NODES}
def find(a):
    while parent[a] != a: parent[a] = parent[parent[a]]; a = parent[a]
    return a
forced = [e for e in EDGES if e[4]]; rest = [e for e in EDGES if not e[4]]; random.shuffle(rest)
CHOSEN = []
for e in forced + rest:
    ra, rb = find(e[0]), find(e[1])
    if ra != rb: parent[ra] = rb; CHOSEN.append(e)
    elif e[4] or (e[2] == 'door' and random.random() < 0.22) or (e[2] == 'front' and random.random() < 0.45): CHOSEN.append(e)
# a room shut in by compounds becomes an annex of one of them, opening only into it
ANNEX = {}
changed = True
while changed:
    changed = False
    for ci, e, inner, outer, k in DROPPED:
        if outer[0] != 'S' and outer not in COMP_ROOM and find(outer) != find('PLATFORM') and find(inner) == find('PLATFORM'):
            parent[find(outer)] = find(inner); CHOSEN.append(e)
            cp = COMPOUNDS[ci]; COMP_ROOM[outer] = ci; ANNEX[outer] = ci; FUNC[outer] = cp['floors'][k - cp['k0']][0]; changed = True
print('annexes', len(ANNEX))

# ------------------------------------------------------------------ alleys and back stairs: nothing cut off, and no room buried deep in a block
# An alley is a room turned into a covered public passage. Rooms more than MAXH doors from a street or alley get one cut
# towards the nearest street; a pocket that cannot reach the town on its own level gets a straight stair to the level below or above.
MAXH = int(os.environ.get('MAXH', '3'))
ALLEYS = set(); LADDERS = []; EXEMPT = set()
POT = defaultdict(list)
for e in EDGES:
    if e[2] in ('open', 'door', 'front', 'hallway', 'passage'): POT[e[0]].append((e[1], e)); POT[e[1]].append((e[0], e))
def is_public(n): return n == 'PLATFORM' or n[0] == 'S' or n in ALLEYS or n in HALLS
def carvable(n): return n != 'PLATFORM' and n[0] != 'S' and n not in COMP_ROOM and n not in SPECIAL and n not in ALLEYS and n not in WAREHOUSE and n not in HALLS
def add_edge(e):
    CHOSEN.append(e); ra, rb = find(e[0]), find(e[1])
    if ra != rb: parent[ra] = rb
def make_alley(n):
    ALLEYS.add(n); FUNC[n] = 'alley'
    for v, e in POT[n]:          # an alley is open to the streets and alleys beside it
        if is_public(v): add_edge(e)
def hops():
    ch = defaultdict(list)
    for e in CHOSEN: ch[e[0]].append(e[1]); ch[e[1]].append(e[0])
    dist = {}; q = deque()
    for n in NODES:
        if is_public(n) and find(n) == find('PLATFORM'): dist[n] = 0; q.append(n)
    while q:
        u = q.popleft()
        for v in ch[u]:
            if v not in dist and v != 'PLATFORM' and v[0] != 'S' and v not in COMP_ROOM: dist[v] = dist[u] + 1; q.append(v)
    return dist
def carve(src, goal, keep_home=True):
    """Shortest same-level path of possible doorways from src to a goal node; rooms on the way become alleys."""
    home = find(src); prev = {src: None}; q = deque([src])
    while q:
        u = q.popleft()
        if u != src and goal(u):
            v = u
            while prev[v]:
                pu, e = prev[v]; add_edge(e)
                if pu != src and (not keep_home or find(pu) != home) and carvable(pu): make_alley(pu)
                v = pu
            return True
        for v, e in POT[u]:
            if v in prev: continue
            if goal(v) or (keep_home and find(v) == home) or carvable(v): prev[v] = (u, e); q.append(v)
    return False
# 1. pockets cut off from the town
def unreachable(): return [n for n in NODES if find(n) != find('PLATFORM')]
for n in unreachable():
    if find(n) == find('PLATFORM'): continue
    carve(n, lambda v: find(v) == find('PLATFORM') and v not in COMP_ROOM)
for n in unreachable():         # still cut off: a straight stair to the floor below (or above)
    if find(n) == find('PLATFORM'): continue
    tris = [(n[1], n[2])] if n[0] == 'S' else room_tiles(n)
    k = n[3] if n[0] == 'S' else n[2]
    done = False
    for allow_comp in (False, True):      # failing an ordinary room, a compound's top floor may own the roof pocket above it
        for cell, t in tris:
            for kk in (k - 1, k + 1):
                m = node_of(cell, t, kk)
                if not m or find(m) != find('PLATFORM') or m in SPECIAL or m in ALLEYS or cell in STAIRS: continue
                ci = COMP_AT.get((cell, kk))
                if ci is not None and not (allow_comp and kk == k - 1 and COMPOUNDS[ci]['k1'] == kk): continue
                lo, hi = (m, n) if kk < k else (n, m)
                LADDERS.append(dict(cell=cell, t=t, k0=min(k, kk), k1=max(k, kk), lo=lo, hi=hi, comp=ci))
                add_edge((lo, hi, 'ladder', (cell, t, min(k, kk)), True)); done = True
                if ci is not None: COMPOUNDS[ci]['roof'] = k
                break
            if done: break
        if done: break
# 2. no room buried more than MAXH doors from a street or alley
while True:
    dist = hops()
    deep = [n for n in ROOMS if n not in COMP_ROOM and n not in EXEMPT and n not in ALLEYS and dist.get(n, 99) > MAXH]
    if not deep: break
    n = max(deep, key=lambda n: (dist.get(n, 99), str(n)))
    if not carve(n, lambda v: is_public(v) and find(v) == find('PLATFORM'), keep_home=False): EXEMPT.add(n)
# entrances: every building (a hexagon, floor by floor) opens straight onto a street, plaza or alley, with two entrances;
# a building with no frontage at all gets an alley cut to it first
def hex_floors():
    H = defaultdict(list)
    for n in ROOMS:
        if n not in ALLEYS and n not in COMP_ROOM: H[(n[0], n[2])].append(n)
    return H
def pub_edges(n): return [(v, e) for v, e in POT[n] if is_public(v) and v != 'PLATFORM']
for _ in range(4):
    buried = [us for h, us in sorted(hex_floors().items()) if not any(pub_edges(u) for u in us)]
    if not buried: break
    for us in buried:
        if any(pub_edges(u) for u in us if u not in ALLEYS): continue
        carve(us[0], lambda v: is_public(v) and v != 'PLATFORM' and find(v) == find('PLATFORM'), keep_home=False)
ENTR = {}
for h, us in sorted(hex_floors().items()):
    keys = []
    def kind_rank(ve): return (0 if ve[0][0] == 'S' else 1, str(ve[1][3][0]))
    for u in us:
        pe = sorted(pub_edges(u), key=kind_rank)
        if pe:
            v, e = pe[0]; add_edge(e); keys.append((e[3][0], e[3][1], u))
    if len({k_[0] for k_ in keys}) < 2:
        extra = [(v, e) for u in us for v, e in sorted(pub_edges(u), key=kind_rank) if e[3][0] not in {k_[0] for k_ in keys}]
        if extra: add_edge(extra[0][1]); keys.append((extra[0][1][3][0], extra[0][1][3][1], None))
        elif keys: DOUBLE.add((keys[0][0], keys[0][1])); keys.append(keys[0])
    for u in us:           # a unit with no frontage of its own goes in through its neighbour in the same building
        if not pub_edges(u):
            for v, e in POT[u]:
                if v in us and pub_edges(v): add_edge(e); break
    ENTR[h] = len(keys)
print('one-entrance buildings', [(h, [FUNC.get(u) for u in hex_floors()[h]]) for h, v in ENTR.items() if v < 2])
print('buildings', len(ENTR), 'with two entrances', sum(1 for v in ENTR.values() if v >= 2), 'double doors', len(DOUBLE), 'alleys now', len(ALLEYS))
print('warehouse units not warehouse:', [(u, FUNC[u]) for u in WAREHOUSE if FUNC[u] != 'warehouse']); print('alleys', len(ALLEYS), 'back stairs', len(LADDERS), 'exempt', len(EXEMPT), 'still cut off', len([n for n in unreachable()]))
comp = defaultdict(int)
for n in NODES: comp[find(n)] += 1
comp_unreach = [str(n) for n in NODES if find(n) != find('PLATFORM')]
print('rooms', len(ROOMS), 'street tiles', len(STREETS), 'reachable from the station', comp[find('PLATFORM')], 'of', len(NODES), 'components', len(comp))
OPEN = {}
for e in CHOSEN:
    if e[2] in ('open', 'door'): OPEN[(e[3][0], e[3][1])] = 'door'
    elif e[2] == 'front': OPEN[(e[3][0], e[3][1])] = 'shop' if FUNC[e[3][3]] in WIDE else 'door'
ADJ = defaultdict(list)
for e in CHOSEN:
    ADJ[e[0]].append((e[1], e)); ADJ[e[1]].append((e[0], e))

# ------------------------------------------------------------------ build the modules
def well_r(cell, k):
    if cell in STAIR_SPANS and STAIR_SPANS[cell][0] < k <= STAIR_SPANS[cell][1]: return RH
    if (cell, k) in HS_AT: return RC if k > HS[HS_AT[(cell, k)]]['k0'] else 0.0
    ci = COMP_AT.get((cell, k))
    return RC if ci is not None and k > COMPOUNDS[ci]['k0'] else 0.0
def in_well(cell, k): return well_r(cell, k) > 0
def L(k): return lvtag(k)
FLOORMAT = {'living': 'FloorLiving', 'food': 'FloorFood', 'shop': 'FloorShop', 'work': 'FloorWork', 'office': 'FloorWork',
            'server': 'FloorWork', 'clinic': 'FloorClinic', 'dorm': 'FloorDorm', 'farm': 'FloorFarm', 'plant': 'FloorPlant', 'leisure': 'FloorLeisure', 'alley': 'Alley', 'hall': 'FloorHall', 'storage': 'FloorStore', 'warehouse': 'FloorWare'}
LADDER_TOP = {}
SL = 1.3 / AP      # back stairs run along the outer edge of a triangle, in a strip 1.3 m deep
def strip_pts(cell, t):
    c = CELLS[cell]; a, b = hv(c, t), hv(c, t + 1)
    return a, b, (a[0] + (c[0] - a[0]) * SL, a[1] + (c[1] - a[1]) * SL), (b[0] + (c[0] - b[0]) * SL, b[1] + (c[1] - b[1]) * SL)
for ld in LADDERS:
    a, b, a2, b2 = strip_pts(ld['cell'], ld['t']); LADDER_TOP[(ld['cell'], ld['t'], ld['k1'])] = (a2, b2)
def tri_poly(cell, t, k_for_well):
    c = CELLS[cell]; a, b = hv(c, t), hv(c, t + 1)
    lt = LADDER_TOP.get((cell, t % 6, k_for_well))
    if lt: return [c, lt[0], lt[1]]
    wr = well_r(cell, k_for_well)
    if wr > 0:
        ia = (c[0] + (a[0] - c[0]) * wr / R, c[1] + (a[1] - c[1]) * wr / R); ib = (c[0] + (b[0] - c[0]) * wr / R, c[1] + (b[1] - c[1]) * wr / R)
        return [ia, a, b, ib]
    return [c, a, b]

# same-use rooms that share a hexagon and floor are one unit: no partition between them (homes and dorms stay separate studios)
MERGE_F = {'food', 'shop', 'work', 'office', 'leisure', 'storage', 'farm', 'plant', 'warehouse'}
def merged(a, b):
    return (a[0] == b[0] and a[2] == b[2] and FUNC[a] == FUNC[b] and FUNC[a] in MERGE_F and a not in SPECIAL and b not in SPECIAL
            and COMP_ROOM.get(a) == COMP_ROOM.get(b))
MERGE_READY.update(ROOMS); same_floor_trade = merged
UNIT = {n: n for n in ROOMS}
def unit_of(n):
    while UNIT[n] != n: n = UNIT[n]
    return n
for a in ROOMS:
    for b in ROOMS:
        if a < b and a[0] == b[0] and a[2] == b[2] and merged(a, b): UNIT[unit_of(b)] = unit_of(a)
MERGED_UNITS = Counter(unit_of(n) for n in ROOMS)
print('units', len(MERGED_UNITS), 'of', len(ROOMS), 'rooms;', sum(1 for u, c in MERGED_UNITS.items() if c > 1), 'merged units')
TERRACE_DOORS = []
for cell in CELLS:
    for k in sorted(LEVELS_OF[cell]):
        z = ZF(k)
        for t in range(6):
            ty = ttype(cell, t, k)
            if not walkable(ty): continue
            if ty == 'room': m = FLOORMAT[FUNC[node_of(cell, t, k)]]
            else: m = 'Street' if ty == 'road' else 'Public'
            prism(L(k), 'floor', m, tri_poly(cell, t, k), z - SLAB, z)
            if ty == 'room' and ttype(cell, t, k + 1) is None:          # roof over the top room of a stack
                prism(L(k), 'roof', 'Roof', tri_poly(cell, t, k + 1), z + SH - SLAB, z + SH)
                n = neighbour(cell, t)
                if n not in CELLS or (ttype(n, t + 3, k + 1) is None and ttype(n, t + 3, k) is None):
                    a, b = hv(CELLS[cell], t), hv(CELLS[cell], t + 1)
                    owall(L(k), 'parapet', 'Roof', a, b, z + SH, 1.0, (), 0.25)
        for key, A_, B_, p, q in edges_at(cell, k):
            ta = ttype(A_[0], A_[1], k) if A_ else None; tb = ttype(B_[0], B_[1], k) if B_ else None
            na = node_of(A_[0], A_[1], k) if A_ else None; nb = node_of(B_[0], B_[1], k) if B_ else None
            Lw = math.dist(p, q)
            if Lw < 0.3: continue
            op = OPEN.get((key, k))
            if ta == 'room' and tb == 'room':
                if na == nb or (na in ALLEYS and nb in ALLEYS) or (na in HALLS and nb in HALLS) or merged(na, nb): continue
                ops = ([(Lw / 3, 1.0, 0.0, 99.0), (2 * Lw / 3, 1.0, 0.0, 99.0)] if (key, k) in DOUBLE else [DOOR(Lw)]) if op else []
                owall(L(k), 'wall', 'Wall', p, q, z, SH - SLAB, ops, IW)
            elif 'room' in (ta, tb):
                other = tb if ta == 'room' else ta
                room_side = A_ if ta == 'room' else B_
                if other in ('road', 'plaza') and (na in ALLEYS or nb in ALLEYS): continue      # alleys open straight onto the street
                if other in ('road', 'plaza'):
                    ops = [(Lw / 2, min(2.8, Lw - 0.6), 0.0, 2.7)] if op == 'shop' else [DOOR(Lw)] if op else [WIN(Lw, 1.6)]
                    if op == 'shop' and FUNC[na if ta == 'room' else nb] == 'warehouse': ops = [(Lw / 2, min(3.4, Lw - 0.5), 0.0, 99.0)]    # a loading door
                    if op and (key, k) in DOUBLE:      # two entrances in one wall: a shopfront and a door, or two doors
                        ops = [(Lw * 0.36, min(2.6, Lw * 0.5), 0.0, 2.7), (Lw * 0.82, 1.0, 0.0, 99.0)] if op == 'shop' else [(Lw / 3, 1.0, 0.0, 99.0), (2 * Lw / 3, 1.0, 0.0, 99.0)]
                    owall(L(k), 'front', 'Wall', p, q, z, SH, ops, WT)
                else:
                    ops = [WIN(Lw)] if Lw > 2.5 else []
                    if (room_side[0], room_side[1], k) in BRIDGE_ENDS: ops = [DOOR(Lw, 1.2)]
                    elif key[0] == 'o':
                        n2 = neighbour(cell, key[2]) if room_side[0] == cell else cell
                        t2 = (room_side[1] + 3) % 6
                        rc_ = COMP_ROOM.get(node_of(room_side[0], room_side[1], k))
                        if n2 in CELLS and ttype(n2, t2, k) is None and ttype(n2, t2, k - 1) == 'room' and (rc_ is None or COMPOUNDS[rc_]['k1'] == k) and random.random() < 0.4:
                            ops = [DOOR(Lw)]; TERRACE_DOORS.append((room_side[0], room_side[1], k))
                    owall(L(k), 'wall', 'Makeshift' if random.random() < 0.18 else 'Wall', p, q, z, SH, ops, WT)
            elif ta in ('road', 'plaza') or tb in ('road', 'plaza'):
                other = tb if ta in ('road', 'plaza') else ta
                if other in ('road', 'plaza'): continue
                side = A_ if ta in ('road', 'plaza') else B_
                mx_, my_ = (p[0] + q[0]) / 2, (p[1] + q[1]) / 2
                if k == 0 and other is None and abs(abs(mx_) - TUBE_HW) < 0.05: continue     # the tube wall stands here
                gap = [(Lw / 2, 1.4, 0.0, 9.0)] if (side[0], side[1], k) in BRIDGE_ENDS else []
                owall(L(k), 'railing', 'Railing', p, q, z, 1.1, gap, 0.12)
    # piers down to the bowl under the lowest floor
    ks = [k for k in LEVELS_OF[cell] if any(walkable(ttype(cell, t, k)) for t in range(6))]
    if ks:
        c = CELLS[cell]; kmin = min(ks); zb = bowl_z(*c)
        if not (abs(c[0]) < TUBE_HW + R and kmin >= 2) and ZF(kmin) - SLAB - zb > 0.6:
            prism(L(kmin), 'pier', 'Pier', [(c[0] + 0.6 * math.cos(math.radians(30 + 60 * t)), c[1] + 0.6 * math.sin(math.radians(30 + 60 * t))) for t in range(6)], zb - 0.5, ZF(kmin) - SLAB)

# bathrooms: a wet corner in each home, dorm, shop, restaurant and workshop, cut from the tile at the hexagon's centre by a
# wall across it (inside a building the partitions need not follow the tiles); the two of a hexagon floor sit back to back
# round one riser, and the risers of a hexagon stack straight up
WET = []; RISERS = set(); BASINS = []; SINKS = []
def rbox(level, m, c_, u_, w_, h0, h1, col=False):
    # a box w_ wide along the unit vector u_ and d deep along its normal, centred at c_ (w_, d given as (w, d))
    (wd, dd) = w_; nx, ny = -u_[1], u_[0]
    pts = [(c_[0] + u_[0] * a + nx * b, c_[1] + u_[1] * a + ny * b) for a, b in ((-wd / 2, -dd / 2), (wd / 2, -dd / 2), (wd / 2, dd / 2), (-wd / 2, dd / 2))]
    prism(level, 'prop', m, pts, h0, h1, col=col)
for n in ROOMS:
    if not has_wet(n): continue
    tier, extra_b = wet_role(n)
    cell, _, k = n; c = CELLS[cell]; t = wet_tile(n); z = ZF(k)
    r_in = well_r(cell, k) if cell in STAIRS or (cell, k) in COMP_AT else 0.0
    r_in = max(r_in, rin(cell, k))
    r0 = r_in + 0.15 if r_in > 0 else 0.0; r1 = max(3.0, r_in + 2.6)
    va, vb = hv(c, t), hv(c, t + 1)
    da = ((va[0] - c[0]) / R, (va[1] - c[1]) / R); db = ((vb[0] - c[0]) / R, (vb[1] - c[1]) / R)
    def at(d, r): return (c[0] + d[0] * r, c[1] + d[1] * r)
    poly = [at(da, r0), at(da, r1), at(db, r1), at(db, r0)] if r0 > 0 else [c, at(da, r1), at(db, r1)]
    prism(L(k), 'floor', {'BWS': 'FloorWet', 'BW': 'FloorWC', 'SINK': 'FloorSink'}[tier], poly, z, z + 0.02, col=False)
    pa, pb = at(da, r1), at(db, r1)
    m = (da[0] + db[0], da[1] + db[1]); ml = math.hypot(*m); m = (m[0] / ml, m[1] / ml)
    ux, uy = (pb[0] - pa[0]) / math.dist(pa, pb), (pb[1] - pa[1]) / math.dist(pa, pb)        # along the corner's front wall
    def on_wall(f_, off):   # a point on the front wall, f_ of the way from pa, off metres out (+, into the unit) or in (-)
        return (pa[0] + (pb[0] - pa[0]) * f_ + m[0] * off, pa[1] + (pb[1] - pa[1]) * f_ + m[1] * off)
    if tier == 'SINK':      # an open corner: a steel sink on the riser wall, a drain in the floor, no door
        q = (c[0] + m[0] * (r0 + 1.2), c[1] + m[1] * (r0 + 1.2))
        rbox(L(k), 'Steel', q, (ux, uy), (1.2, 0.6), z, z + 0.9)
        SINKS.append(dict(k=k, x=round(q[0], 2), y=round(q[1], 2), func=FUNC[n], use={'food': 'scullery', 'clinic': 'sluice', 'farm': 'wash-down', 'leisure': 'glass wash',
                                                                                 'work': 'wash-up', 'shop': "cleaner's sink"}.get(FUNC[n], 'utility')))
    else:
        owall(L(k), 'wall', 'Wall', pa, pb, z, SH - SLAB, [DOOR(math.dist(pa, pb), 0.8)], IW)         # the bathroom wall, with its door
        for d, nt in ((da, (t - 1) % 6), (db, (t + 1) % 6)):     # a side inside the same unit (or an open same-trade floor) needs its own wall
            nb = node_of(cell, nt, k)
            if nb == n or (nb and nb[0] != 'S' and merged(n, nb)):
                owall(L(k), 'wall', 'Wall', at(d, r0), at(d, r1), z, SH - SLAB, (), IW)
        tx, ty = c[0] + m[0] * (r0 + 0.85), c[1] + m[1] * (r0 + 0.85)
        box(L(k), 'prop', 'Prop', tx - 0.22, tx + 0.22, ty - 0.22, ty + 0.22, z, z + 0.45, col=False)            # WC
        fx = ['basin', 'wc']
        bq = on_wall(0.27, -0.3); rbox(L(k), 'Basin', bq, (ux, uy), (0.5, 0.4), z + 0.75, z + 0.9)              # basin, inside by the door
        if tier == 'BWS':
            sx, sy = pb[0] - db[0] * 0.55 - m[0] * 0.15, pb[1] - db[1] * 0.55 - m[1] * 0.15
            box(L(k), 'prop', 'Glass', sx - 0.4, sx + 0.4, sy - 0.4, sy + 0.4, z, z + 0.06, col=False)              # shower tray
            fx.append('shower')
        WET.append(dict(k=k, x=round(tx, 2), y=round(ty, 2), func=FUNC[n], tier=tier, fixtures=fx, what=comp_what(n) or comp_type(n) or FUNC[n]))
    if extra_b:             # a hand basin on the outside of the corner wall, where the work is
        q = on_wall(0.27, 0.3); rbox(L(k), 'Basin', q, (ux, uy), (0.5, 0.4), z + 0.75, z + 0.9)
        BASINS.append(dict(k=k, x=round(q[0], 2), y=round(q[1], 2), func=FUNC[n], what=comp_what(n) or FUNC[n]))
    rd = db if (UNIT_OF.get((cell, (t + 1) % 6, k)) not in (None, n)) else da
    rx, ry = round(c[0] + rd[0] * (r0 + 0.14), 2), round(c[1] + rd[1] * (r0 + 0.14), 2)
    RISERS.add((cell, k, rx, ry))
for cell, k, rx, ry in RISERS:
    prism(L(k), 'prop', 'Pipes', [(rx + 0.11 * math.cos(a * math.pi / 3), ry + 0.11 * math.sin(a * math.pi / 3)) for a in range(6)], ZF(k), ZF(k) + SH - SLAB, col=False)
from collections import Counter as _C
print('bathrooms', len(WET), dict(_C(w['tier'] for w in WET)), 'basins', len(BASINS), 'sinks', len(SINKS), 'risers', len(RISERS))
if os.environ.get('AUDIT'):
    import json as _j
    au = dict(cut=[], fixtures_lost=[], stacks={}, big_one_wc=[], rooms=[])
    # 1. bathrooms cut by a hallway or passage
    for n in ROOMS:
        if not has_wet(n): continue
        tier, _ = wet_role(n)
        if tier == 'SINK': continue
        cell, _, k = n; c = CELLS[cell]; t = wet_tile(n)
        r_in = max(well_r(cell, k) if cell in STAIRS or (cell, k) in COMP_AT else 0.0, rin(cell, k)); r0 = r_in + 0.15 if r_in > 0 else 0.0; r1 = max(3.0, r_in + 2.6)
        va, vb = hv(c, t), hv(c, t + 1); da = ((va[0] - c[0]) / R, (va[1] - c[1]) / R); db = ((vb[0] - c[0]) / R, (vb[1] - c[1]) / R)
        at = lambda d, r: (c[0] + d[0] * r, c[1] + d[1] * r)
        poly = SPoly([at(da, r0), at(da, r1), at(db, r1), at(db, r0)] if r0 > 0 else [c, at(da, r1), at(db, r1)])
        au['rooms'].append(round(poly.area, 2))
        cl = CLIP.get(lvtag(k))
        if cl is not None and poly.intersection(cl).area > 0.05: au['cut'].append((str(n), FUNC[n], round(poly.intersection(cl).area, 2)))
        m = (da[0] + db[0], da[1] + db[1]); ml = math.hypot(*m); m = (m[0] / ml, m[1] / ml)
        wc = SPoint(c[0] + m[0] * (r0 + 0.85), c[1] + m[1] * (r0 + 0.85)).buffer(0.3)
        if cl is not None and wc.intersects(cl): au['fixtures_lost'].append(str(n))
        if len(room_tiles(n)) > 6 and tier == 'BW': au['big_one_wc'].append((str(n), FUNC[n], len(room_tiles(n)), round(tiles_sqft(n))))
    # 2. do the risers stack: each riser should have one straight below it, down to its hexagon's lowest floor
    by = defaultdict(list)
    for cell, k, rx, ry in RISERS: by[cell].append((k, rx, ry))
    straight = offset = 0; ends = 0
    for cell, lst in by.items():
        for k, rx, ry in lst:
            below = [q for q in lst if q[0] == k - 1]
            if not below: ends += 1; continue
            if any(math.dist((rx, ry), (q[1], q[2])) < 0.2 for q in below): straight += 1
            else: offset += 1
    au['stacks'] = dict(risers=len(RISERS), straight_below=straight, offset_below=offset, stack_bottoms=ends, hexagons=len(by))
    _j.dump(au, open('/tmp/bath_audit.json', 'w'))
    print('AUDIT cut', len(au['cut']), 'fixtures lost', len(au['fixtures_lost']), 'stacks', au['stacks'], 'big one-WC', len(au['big_one_wc']), 'room m2 min/median', min(au['rooms']), sorted(au['rooms'])[len(au['rooms']) // 2])

# walking surfaces for the stairs: the treads are only drawn; a character walks up a smooth invisible ramp
# (a helicoid for the spirals) that the game imports as collision only (the -colonly suffix)
def ramp_quads(level, quads, th=0.08):
    V, F = _acc(level, 'ramp', 'Stairs', 'only')
    for q in quads:
        b = len(V); V += [tuple(p) for p in q] + [(p[0], p[1], p[2] - th) for p in q]
        F.append((b, b + 1, b + 2, b + 3)); F.append((b + 7, b + 6, b + 5, b + 4))
def helix(level, cx, cy, z0, r0, r1, A0, sweep, seg=64, rings=6, th=0.08):
    # a shared grid, fine in both directions: every triangle of a coarse helicoid slopes steeply near the core,
    # and a character treats anything over 45 degrees as a wall
    V, F = _acc(level, 'ramp', 'Stairs', 'only'); n_ = max(4, int(seg * sweep / (2 * math.pi)))
    b = len(V); W = rings + 1
    for i in range(n_ + 1):
        a = A0 + sweep * i / n_; z = z0 + SH * i / n_
        for j in range(W):
            r_ = r0 + (r1 - r0) * j / rings; V.append((cx + r_ * math.cos(a), cy + r_ * math.sin(a), z))
    top = b; bot = len(V)
    V += [(x, y, z - th) for x, y, z in V[top:bot]]
    for i in range(n_):
        for j in range(rings):
            q = (i * W + j, i * W + j + 1, (i + 1) * W + j + 1, (i + 1) * W + j)
            F.append(tuple(top + v for v in q)); F.append(tuple(bot + v for v in reversed(q)))
# spiral stairs: one full turn per storey, the whole height of the stack
def wedge(level, a0, a1, r0, r1, cx, cy, z0, z1, m='Stairs'):
    pts = [(cx + r0 * math.cos(a0), cy + r0 * math.sin(a0)), (cx + r1 * math.cos(a0), cy + r1 * math.sin(a0)),
           (cx + r1 * math.cos(a1), cy + r1 * math.sin(a1)), (cx + r0 * math.cos(a1), cy + r0 * math.sin(a1))]
    prism(level, 'stairs', m, pts, z0, z1, col=False)
def hex_r(theta, wr):     # distance from the centre to the edge of a hexagonal opening (vertices at 30 + 60t degrees)
    t = math.floor((math.degrees(theta) - 30) / 60); mid = math.radians(60 + 60 * t)
    return wr * math.cos(math.radians(30)) / math.cos(theta - mid)
def landing(level, cx, cy, z, A, F, wr, m):
    pts = [(cx, cy)]; angs = [A] + [math.radians(30 + 60 * i) + 2 * math.pi * j for j in (0, 1) for i in range(6)
                                    if A < math.radians(30 + 60 * i) + 2 * math.pi * j < A + F] + [A + F]
    for a in sorted(angs): r_ = hex_r(a, wr) - 0.01; pts.append((cx + r_ * math.cos(a), cy + r_ * math.sin(a)))
    prism(level, 'landing', m, pts, z - SLAB, z)
def well_rail(level, cell, cx, cy, z, A, F, wr, k, ok):
    # a railing round the opening, on the floor side, except at the landing
    for t in range(6):
        shaft = not any(ok(ttype(cell, t_, k)) for t_ in range(6))    # inside an enclosed shaft: rail the whole opening
        if not shaft and not ok(ttype(cell, t, k)): continue
        a, b = hv((cx, cy), t), hv((cx, cy), t + 1); f_ = (wr + 0.06) / R
        a = (cx + (a[0] - cx) * f_, cy + (a[1] - cy) * f_); b = (cx + (b[0] - cx) * f_, cy + (b[1] - cy) * f_)
        run = None
        for i in range(9):
            u0, u1 = i / 9, (i + 1) / 9; m_ = (a[0] + (b[0] - a[0]) * (u0 + u1) / 2, a[1] + (b[1] - a[1]) * (u0 + u1) / 2)
            th = math.atan2(m_[1] - cy, m_[0] - cx) % (2 * math.pi)
            inside = any(A + o <= th <= A + F + o for o in (-2 * math.pi, 0, 2 * math.pi))
            if not inside: run = (run[0] if run else u0, u1)
            if (inside or i == 8) and run:
                p_ = (a[0] + (b[0] - a[0]) * run[0], a[1] + (b[1] - a[1]) * run[0]); q_ = (a[0] + (b[0] - a[0]) * run[1], a[1] + (b[1] - a[1]) * run[1])
                owall(level, 'railing', 'Railing', p_, q_, z, 1.0, (), 0.08); run = None
def flights(cx, cy, k0, k1, A, F, r0, r1, n, m, wr, cell, ok, tread=0.2):
    sweep = 2 * math.pi - F
    for k in range(k0, k1):
        for s in range(n - 1):           # n risers: n-1 treads, then the step up onto the landing above
            a0 = A + F + sweep * s / (n - 1); a1 = A + F + sweep * (s + 1.06) / (n - 1); zt = ZF(k) + SH * (s + 1) / n
            wedge(L(k), a0, a1, r0, r1, cx, cy, zt - tread, zt, m)
        helix(L(k), cx, cy, ZF(k), r0, r1, A + F, sweep)
    for k in range(k0 + 1, k1 + 1):
        landing(L(k), cx, cy, ZF(k), A, F, wr, 'PrivLanding' if m == 'PrivStairs' else 'Landing')
        well_rail(L(k), cell, cx, cy, ZF(k), A, F, wr, k, ok)
for ci, cp in enumerate(COMPOUNDS):     # private stairs: tighter, only inside the compound
    cx, cy = CELLS[cp['cell']]
    flights(cx, cy, cp['k0'], cp['k1'], COMP_LAND[ci], LAND_PRIV, 0.25, RC - 0.12, 18, 'PrivStairs', RC, cp['cell'], lambda ty: ty == 'room', 0.18)
    for k in range(cp['k0'], cp['k1'] + 1):     # where a street crosses the hexagon, a partition keeps the stair private
        for t in range(6):
            if ttype(cp['cell'], t, k) != 'road': continue
            a, b = hv((cx, cy), t), hv((cx, cy), t + 1); f_ = (RC + 0.12) / R
            owall(L(k), 'stairwell', 'Wall', (cx + (a[0] - cx) * f_, cy + (a[1] - cy) * f_), (cx + (b[0] - cx) * f_, cy + (b[1] - cy) * f_), ZF(k), SH, (), 0.15)
    prism(L(cp['k0']), 'stairs', 'PrivStairs', [(cx + 0.24 * math.cos(math.radians(60 * t)), cy + 0.24 * math.sin(math.radians(60 * t))) for t in range(6)], ZF(cp['k0']), ZF(cp['k1']) + 1.1)
# the hallways: a floor finish, a wall down each side, a door to each home on it, an opening into the stair hall
HW_DOORS = []
for k in range(KMIN, KMAX + 1):
    poly = CORR.get(lvtag(k))
    if poly is None or poly.is_empty: continue
    z = ZF(k)
    tiles_k = [(SPoly(tri_pts(c, t)), UNIT_OF.get((c, t, k)) if ttype(c, t, k) == 'room' else ttype(c, t, k)) for c in CELLS if k in LEVELS_OF[c] for t in range(6) if P(c, t, k)]
    def unit_at(q):
        pt = SPoint(q)
        for pg, u in tiles_k:
            if pg.contains(pt): return u
        return None
    pieces = []
    for pg in (getattr(poly, 'geoms', None) or [poly]):
        if pg.geom_type != 'Polygon': continue
        prism(L(k), 'floor', 'FloorHall', list(pg.exterior.coords)[:-1], z + 0.005, z + 0.03, col=False)
        for ring in [pg.exterior] + list(pg.interiors):
            cs = list(ring.coords)
            for a, b in zip(cs, cs[1:]):
                Lw = math.dist(a, b)
                if Lw < 0.25: continue
                m_ = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2); nx, ny = -(b[1] - a[1]) / Lw * 0.3, (b[0] - a[0]) / Lw * 0.3
                q1, q2 = (m_[0] + nx, m_[1] + ny), (m_[0] - nx, m_[1] - ny)
                out = q2 if poly.contains(SPoint(q1)) else q1
                pieces.append((a, b, Lw, unit_at(out)))
    door_at = {}
    for i, (a, b, Lw, u) in enumerate(pieces):
        if not isinstance(u, tuple): continue
        if u in HW_HOMES and Lw > 1.3 and (u not in door_at or Lw > pieces[door_at[u]][2]): door_at[u] = i
    for i, (a, b, Lw, u) in enumerate(pieces):
        if u in HALLS: continue                     # the hallway runs straight on into the stair hall: no wall between them
        ops = []
        if u in ('road', 'plaza'):                  # where the hallway reaches a street: the residents' street door
            if Lw >= 1.1:
                ops = [DOOR(Lw, min(1.2, Lw - 0.2))]
                mx_, my_ = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2; nx_, ny_ = -(b[1] - a[1]) / Lw, (b[0] - a[0]) / Lw
                if not poly.contains(SPoint(mx_ + nx_ * 0.3, my_ + ny_ * 0.3)): nx_, ny_ = -nx_, -ny_
                HW_DOORS.append(dict(k=k, x=round(mx_, 2), y=round(my_, 2), to='street', nx=round(nx_, 3), ny=round(ny_, 3)))      # n: into the hallway
        elif door_at.get(u) == i:
            ops = [DOOR(Lw, 0.9)]
            HW_DOORS.append(dict(k=k, x=round((a[0] + b[0]) / 2, 2), y=round((a[1] + b[1]) / 2, 2), to='home'))
        owall(L(k), 'hallwall', 'Wall', a, b, z, SH - SLAB, ops, IW)
# the passages: a floor finish, open to the street at each mouth, a wall down each side with a door into each building it reaches
PASS_DOORS = []
for k in range(KMIN, KMAX + 1):
    poly = PASS.get(lvtag(k))
    if poly is None or poly.is_empty: continue
    z = ZF(k); hw_poly = CORR.get(lvtag(k))
    tiles_k = [(SPoly(tri_pts(c, t)), UNIT_OF.get((c, t, k)) if ttype(c, t, k) == 'room' else ttype(c, t, k)) for c in CELLS if k in LEVELS_OF[c] for t in range(6) if P(c, t, k)]
    def unit_at(q):
        pt = SPoint(q)
        for pg, u in tiles_k:
            if pg.contains(pt): return u
        return None
    pieces = []
    for pg in (getattr(poly, 'geoms', None) or [poly]):
        if pg.geom_type != 'Polygon': continue
        prism(L(k), 'floor', 'Alley', list(pg.exterior.coords)[:-1], z + 0.005, z + 0.03, col=False)
        for ring in [pg.exterior] + list(pg.interiors):
            cs = list(ring.coords)
            for a, b in zip(cs, cs[1:]):
                Lw = math.dist(a, b)
                if Lw < 0.25: continue
                m_ = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2); nx, ny = -(b[1] - a[1]) / Lw * 0.3, (b[0] - a[0]) / Lw * 0.3
                q1, q2 = (m_[0] + nx, m_[1] + ny), (m_[0] - nx, m_[1] - ny)
                out, inn = (q2, q1) if poly.contains(SPoint(q1)) else (q1, q2)
                in_hw = hw_poly is not None and hw_poly.buffer(0.2).contains(SPoint(out))
                pieces.append((a, b, Lw, 'hw' if in_hw else unit_at(out), inn))
    door_at = {}
    for i, (a, b, Lw, u, inn) in enumerate(pieces):
        if isinstance(u, tuple) and u in PASS_SERVED and Lw > 1.4 and (u not in door_at or Lw > pieces[door_at[u]][2]): door_at[u] = i
    for i, (a, b, Lw, u, inn) in enumerate(pieces):
        if u in ('road', 'plaza'): continue        # open to the street
        ops = []
        if isinstance(u, tuple) and door_at.get(u) == i:
            ops = [DOOR(Lw, 1.0)]; m_ = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
            PASS_DOOR[u] = m_; PASS_DOORS.append(dict(k=k, x=round(m_[0], 2), y=round(m_[1], 2), func=FUNC.get(u)))
        owall(L(k), 'passwall', 'Wall', a, b, z, SH - SLAB, ops, IW)
print('passage doors', len(PASS_DOORS), 'of', len(PASS_SERVED), 'buildings on a passage')
print('chamfers', sum(CHAMFERS.values()), 'hallway doors', len(HW_DOORS), 'street doors', sum(1 for d in HW_DOORS if d['to'] == 'street'), 'homes on the hallway', len(HW_HOMES))
for h in HS:     # residents' stairs: a tight spiral landing in the stair hall, walled off from the homes on the other side
    cx, cy = CELLS[h['cell']]
    flights(cx, cy, h['k0'], h['k1'], h['A'], HALL_F, 0.25, RC - 0.12, 18, 'HallStairs', RC, h['cell'], lambda ty: ty == 'room', 0.18)
    prism(L(h['k0']), 'stairs', 'HallStairs', [(cx + 0.24 * math.cos(math.radians(60 * t)), cy + 0.24 * math.sin(math.radians(60 * t))) for t in range(6)], ZF(h['k0']), ZF(h['k1']) + 1.1)
    for k in range(h['k0'], h['k1'] + 1):
        for t in range(6):
            if t in h['half']: continue
            a, b = hv((cx, cy), t), hv((cx, cy), t + 1); f_ = (RC + 0.12) / R
            owall(L(k), 'stairwell', 'Wall', (cx + (a[0] - cx) * f_, cy + (a[1] - cy) * f_), (cx + (b[0] - cx) * f_, cy + (b[1] - cy) * f_), ZF(k), SH, (), 0.15)
for cell, (k0, k1) in STAIR_SPANS.items():
    cx, cy = CELLS[cell]; A_s = LAND_A[cell]
    flights(cx, cy, k0, k1, A_s, LAND_PUB, 0.35, RH - 0.15, 20, 'Stairs', RH, cell, walkable)
    prism(L(k0), 'stairs', 'Stairs', [(cx + 0.33 * math.cos(math.radians(60 * t)), cy + 0.33 * math.sin(math.radians(60 * t))) for t in range(6)], ZF(k0), ZF(k1) + 1.2)
    for k in range(k0, k1 + 1):
        if any(walkable(ttype(cell, t, k)) for t in range(6)): continue
        for t in range(6):
            p, q = hv((cx, cy), t), hv((cx, cy), t + 1)
            p = (cx + (p[0] - cx) * (RH + 0.2) / R, cy + (p[1] - cy) * (RH + 0.2) / R); q = (cx + (q[0] - cx) * (RH + 0.2) / R, cy + (q[1] - cy) * (RH + 0.2) / R)
            ops = [DOOR(math.dist(p, q), 1.4)] if (k == 0 and tri_in_sector(t, A_s + math.radians(15), LAND_PUB - math.radians(30))) else []   # the shaft's door is at the landing
            owall(L(k), 'stairwell', 'Wall', p, q, ZF(k), SH, ops, 0.2)

# ------------------------------------------------------------------ furniture by room function (also the cover)
def room_frame(n):
    if not is_bay(n): n = bays(n)[0]
    cell, r, k = n; c = CELLS[cell]; ts = room_tris(n); v = hv(c, ts[-1] if len(ts) == 2 else ts[0] + 1)
    ux, uy = (v[0] - c[0]) / R, (v[1] - c[1]) / R
    return c, (ux, uy), (-uy, ux), ZF(k)
PROPS = defaultdict(list)      # what stands in each room, in its own frame, so the staff can be placed clear of it
def put(n, u0, u1, w0, w1, h, m='Prop'):
    PROPS[n].append(('box', min(u0, u1), max(u0, u1), min(w0, w1), max(w0, w1)))
    c, (ux, uy), (wx, wy), z = room_frame(n)
    pts = [(c[0] + ux * u + wx * w, c[1] + uy * u + wy * w) for u, w in ((u0, w0), (u1, w0), (u1, w1), (u0, w1))]
    prism(L(n[2]), 'prop', m, pts, z, z + h)
# back stairs: a straight flight in a strip along the outer wall, through a slot in the floor above, with a rail round the slot
for ld in LADDERS:
    a, b, a2, b2 = strip_pts(ld['cell'], ld['t']); z0 = ZF(ld['k0']); ns = 14
    def at(u, w): return (a[0] + (b[0] - a[0]) * u + (a2[0] - a[0]) * w, a[1] + (b[1] - a[1]) * u + (a2[1] - a[1]) * w)
    for i in range(ns):
        u0 = 0.15 + 0.7 * i / ns; u1 = 0.15 + 0.7 * (i + 1) / ns; zt = z0 + SH * (i + 1) / ns
        prism(L(ld['k0']), 'stairs', 'Stairs', [at(u0, 0.15), at(u1, 0.15), at(u1, 0.9), at(u0, 0.9)], zt - 0.2, zt, col=False)
    ramp_quads(L(ld['k0']), [[(*at(0.15, 0.15), z0), (*at(0.85, 0.15), z0 + SH), (*at(0.85, 0.9), z0 + SH), (*at(0.15, 0.9), z0)]])
    owall(L(ld['k1']), 'railing', 'Railing', a2, b2, ZF(ld['k1']), 1.1, [(math.dist(a2, b2) * 0.86, 1.4, 0.0, 9.0)], 0.12)
AIR_KIT = defaultdict(lambda: dict(scrubbers=[], stacks=[], tanks=[]))
# size the plants from the people they serve: with any one plant down, the other two carry the peak load
O2_PP, CO2_PP, PEAK, VISIT = 0.84, 1.0, 1.3, 0.10        # kg/person/day (NASA planning figures); heavy work and crowds; metro visitors
def bunk_plan(n):     # which bays of a dorm get bunks: a diamond takes two double bunks (4 beds), a single tile one (2), to about 150 sq ft a bed
    target = round(tiles_sqft(n) / 150); got = 0; plan = []
    for i, b in enumerate(bays(n)):
        if got >= target - 1: break
        if is_wet_bay(b, n): continue
        plan.append(i); got += 4 if len(room_tris(b)) == 2 else 2
    return plan, got
def beds(n): return bunk_plan(n)[1] if FUNC[n] == 'dorm' else 0
def household(n): return max(2, round(tiles_sqft(n) / 150)) if FUNC[n] == 'living' else 0    # people in a home, about 150 sq ft each
_homes = sum(1 for n in ROOMS if FUNC[n] == 'living'); _beds = sum(beds(n) for n in ROOMS)
POP = round((sum(household(n) for n in ROOMS) + _beds) * (1 + VISIT))
NEED_SCRUB = math.ceil(POP * CO2_PP * PEAK / (len(AIR) - 1) / SCRUB_KG)     # per plant
NEED_STACK = math.ceil(POP * O2_PP * PEAK / (len(AIR) - 1) / STACK_KG)
LEFT = {ci: dict(scrub=NEED_SCRUB, stack=NEED_STACK) for ci in AIR}
print('sizing: population', POP, 'per plant', NEED_SCRUB, 'scrubbers', NEED_STACK, 'stacks')
def floor_what(n):
    ci = COMP_ROOM.get(n)
    if ci is None or n in ANNEX: return None
    cp = COMPOUNDS[ci]; return cp['floors'][n[2] - cp['k0']][1]
def tank(n, u, w, r, h, m='Glass'):
    PROPS[n].append(('disc', u, w, r))
    c, (ux, uy), (wx, wy), z = room_frame(n); x, y = c[0] + ux * u + wx * w, c[1] + uy * u + wy * w
    prism(L(n[2]), 'prop', m, [(x + r * math.cos(a * math.pi / 4), y + r * math.sin(a * math.pi / 4)) for a in range(8)], z, z + h)
    return x, y, z
def room_pt(n, u, w):
    c, (ux, uy), (wx, wy), z = room_frame(n); return c[0] + ux * u + wx * w, c[1] + uy * u + wy * w, z
# utility plant floors: the machines stand in a regular array, rows parallel to one of the hexagon's walls, one pitch,
# a 0.9 m aisle all round inside the walls (so every door is clear), pipe headers overhead along each row
from shapely.geometry import Polygon as SPoly, Point as SPoint, box as sbox_
from shapely.ops import unary_union as sunion
from shapely import affinity as saff
OBST = defaultdict(list)          # (cell, level) -> machine footprints, for placing staff
PLANT_DONE = set()
PLANT_LOG = []
def plant_region(cell, k, units):
    region = sunion([SPoly(tri_pts(c, t)) for u in units for c, t in room_tiles(u)])
    r_in = rin(cell, k)
    if r_in > 0: region = region.difference(SPoint(CELLS[cell]).buffer(r_in + 0.7))
    for u in units:          # a standalone plant keeps its staff WC corner
        if has_wet(u): region = region.difference(SPoly(tri_pts(u[0], wet_tile(u))).buffer(0.3))
    return region.buffer(-0.85)
def plant_array(cell, k, units, L_, D_, gap=0.85, need=None):
    region = plant_region(cell, k, units)
    if region.is_empty: return []
    px, py = L_ + gap, D_ + gap + 0.1; cx_, cy_ = CELLS[cell]; best = None
    for ang in (0.0, 30.0, 60.0, 90.0, 120.0, 150.0):
        a = math.radians(ang); ca, sa = math.cos(a), math.sin(a)
        for ox in [i * 0.3 for i in range(int(px / 0.3) + 1)]:
            for oy in [j * 0.3 for j in range(int(py / 0.3) + 1)]:
                pts = []
                for i in range(-6, 7):
                    for j in range(-6, 7):
                        lx, ly = ox + i * px, oy + j * py; q = (cx_ + lx * ca - ly * sa, cy_ + lx * sa + ly * ca)
                        if math.dist(q, (cx_, cy_)) > R: continue
                        poly = saff.rotate(sbox_(q[0] - L_ / 2, q[1] - D_ / 2, q[0] + L_ / 2, q[1] + D_ / 2), ang, origin=q)
                        if region.contains(poly): pts.append((j, i, q, poly, ang))
                if len(pts) < (need or 1): continue
                sel, sc = rows_pick(pts, need)
                if best is None or sc < best[1]: best = (sel, sc)
    if best is None and need: return plant_array(cell, k, units, L_, D_, gap, None)[:need]
    return best[0] if best else []
def rows_pick(pts, need):
    # the machines are taken a whole row at a time, longest unbroken runs first, so a part-filled floor still reads as an array
    rows = defaultdict(list)
    for r in pts: rows[r[0]].append(r)
    runs = []
    for j, rr in rows.items():
        rr.sort(key=lambda r: r[1]); cur = [rr[0]]
        for r in rr[1:]:
            if r[1] == cur[-1][1] + 1: cur.append(r)
            else: runs.append(cur); cur = [r]
        runs.append(cur)
    if need is None:          # fill the floor: whole runs of two or more only (a lone machine reads as clutter), fewest runs
        keep = [r for rr in runs if len(rr) >= 2 for r in rr]
        sel = sorted(keep or pts, key=lambda r: (r[0], r[1])); return sel, (-len(keep), sum(1 for rr in runs if len(rr) >= 2), -len(sel))
    runs.sort(key=lambda rr: (-len(rr), rr[0][0]))
    sel = []; used = 0
    first = runs[0]; js = {first[0][0]}
    for rr in runs:
        if len(sel) >= need: break
        if sel and abs(rr[0][0] - first[0][0]) > len(js): continue          # keep to neighbouring rows
        take = rr[:need - len(sel)]; sel += take; used += 1; js.add(rr[0][0])
    if len(sel) < need:
        for rr in runs:
            for r in rr:
                if len(sel) < need and r not in sel: sel.append(r)
    xs = [r[2][0] for r in sel]; ys = [r[2][1] for r in sel]
    spread = (max(xs) - min(xs)) + (max(ys) - min(ys)) if sel else 0
    return sorted(sel, key=lambda r: (r[0], r[1])), (used, round(spread, 1))
def plant_floor(n0, what, ci):
    cell, k = n0[0], n0[2]; z = ZF(k)
    units = [u for u in ROOMS if u[0] == cell and u[2] == k and FUNC[u] == 'plant']
    if what == 'CO2 scrubbers': L_, D_, h, m = 1.3, 1.4, 2.4, 'Machine'
    elif what == 'electrolysers, O2 tanks': L_, D_, h, m = 1.3, 1.0, 2.0, 'Machine'
    else: L_, D_, h, m = 1.4, 1.0, 2.2, 'Machine'
    kit = AIR_KIT[ci] if ci is not None and COMPOUNDS[ci].get('air') else None
    need = None
    if kit is not None:
        need = LEFT[ci]['scrub'] if what == 'CO2 scrubbers' else LEFT[ci]['stack'] if what == 'electrolysers, O2 tanks' else 0
    spare = []
    arr = plant_array(cell, k, units, L_, D_, need=need)
    if need and len(arr) < need: arr = plant_array(cell, k, units, L_, D_, gap=0.6, need=need)        # a tight plant room: narrower aisles
    if kit is not None:
        arr = arr[:need]
        if what == 'electrolysers, O2 tanks' and not kit['tanks'] and arr:       # the LOX tank closes the end of the row
            reg = plant_region(cell, k, units); ang = arr[0][4]; d = (math.cos(math.radians(ang)), math.sin(math.radians(ang)))
            row0 = sorted([r for r in arr if r[0] == arr[0][0]], key=lambda r: r[1])
            for e, sg in ((row0[-1], 1), (row0[0], -1)):
                q = (e[2][0] + sg * d[0] * (L_ / 2 + 0.85 + 0.95), e[2][1] + sg * d[1] * (L_ / 2 + 0.85 + 0.95))
                if reg.contains(SPoint(q).buffer(0.95)): spare = [(None, None, q, None, ang)]; break
        if what == 'electrolysers, O2 tanks' and not kit['tanks']:      # the LOX reserve tank: a spare place in the array, else any clear spot
            q = spare[0][2] if spare else None
            if q is None:
                reg = sunion([SPoly(tri_pts(c, t)) for u in units for c, t in room_tiles(u)]).buffer(-1.85)
                if rin(cell, k) > 0: reg = reg.difference(SPoint(CELLS[cell]).buffer(rin(cell, k) + 1.7))
                taken_ = sunion([r_[3] for r_ in arr]).buffer(1.0) if arr else None
                cands = [] if reg.is_empty else [(x_, y_) for x_ in [reg.bounds[0] + 0.2 * i for i in range(80)] for y_ in [reg.bounds[1] + 0.2 * j for j in range(80)]
                                                  if reg.contains(SPoint(x_, y_)) and (taken_ is None or not taken_.contains(SPoint(x_, y_)))]
                q = cands[0] if cands else None
            if q is not None:
                prism(L(k), 'prop', 'Glass', [(q[0] + 0.95 * math.cos(a * math.pi / 4), q[1] + 0.95 * math.sin(a * math.pi / 4)) for a in range(8)], z, z + 3.1)
                kit['tanks'].append((q[0], q[1], z)); OBST[(cell, k)].append(SPoint(q).buffer(0.95))
        if what == 'CO2 scrubbers': LEFT[ci]['scrub'] -= len(arr)
        elif what == 'electrolysers, O2 tanks': LEFT[ci]['stack'] -= len(arr)
    PLANT_LOG.append((cell, k, what, len(arr), [(u[1], len(room_tiles(u))) for u in units], [(u[1], FUNC[u]) for u in ROOMS if u[0] == cell and u[2] == k and FUNC[u] != 'plant'], rin(cell, k)))
    rows = defaultdict(list)
    for j, i, q, poly, ang in arr:
        prism(L(k), 'prop', m, list(poly.exterior.coords)[:-1], z, z + h); OBST[(cell, k)].append(poly)
        rows[(j, ang)].append((i, q))
        if kit is not None and what == 'CO2 scrubbers': kit['scrubbers'].append((q[0], q[1], z))
        if kit is not None and what == 'electrolysers, O2 tanks': kit['stacks'].append((q[0], q[1], z))
    runs_ = []
    for (j, ang), iq in rows.items():          # a pipe header over each unbroken run of a row, 2.75-2.95 m up
        iq.sort(); cur = [iq[0]]
        for e in iq[1:]:
            if e[0] == cur[-1][0] + 1: cur.append(e)
            else: runs_.append((ang, cur)); cur = [e]
        runs_.append((ang, cur))
    for ang, iq in runs_:
        qs = [q for _, q in iq]
        if len(qs) < 2: continue
        a = math.radians(ang); d = (math.cos(a), math.sin(a)); qs.sort(key=lambda q: q[0] * d[0] + q[1] * d[1])
        q0, q1 = qs[0], qs[-1]; nx, ny = -d[1] * 0.12, d[0] * 0.12
        q0 = (q0[0] - d[0] * L_ / 2, q0[1] - d[1] * L_ / 2); q1 = (q1[0] + d[0] * L_ / 2, q1[1] + d[1] * L_ / 2)
        prism(L(k), 'prop', 'Pipes', [(q0[0] + nx, q0[1] + ny), (q1[0] + nx, q1[1] + ny), (q1[0] - nx, q1[1] - ny), (q0[0] - nx, q0[1] - ny)], z + 2.75, z + 2.95, col=False)
for n0 in ROOMS:
    f = FUNC[n0]
    if f in ('alley', 'hall'): continue
    ci = COMP_ROOM.get(n0); what = floor_what(n0); bunked = bunk_plan(n0)[0] if f == 'dorm' else []
    if f == 'plant':
        if (n0[0], n0[2]) not in PLANT_DONE: PLANT_DONE.add((n0[0], n0[2])); plant_floor(n0, what, ci)
        continue
    for bi, n in enumerate(bays(n0)):
        tris = room_tris(n)
        if ci is not None and COMPOUNDS[ci].get('air') and what in ('CO2 scrubbers', 'electrolysers, O2 tanks'):
            kit = AIR_KIT[ci]
            if what == 'CO2 scrubbers':      # skids: up to four in a full room, one in a half room, as many as the plant needs
                spots = ((2.0, -2.5), (2.0, 1.1), (3.6, -1.6), (3.6, 0.3)) if len(tris) == 2 else ((3.2, -0.7),)
                spots = spots[:LEFT[ci]['scrub']]; LEFT[ci]['scrub'] -= len(spots)
                if not spots: put(n, 2.2, 3.4, -1.8, 1.8, 1.4); continue      # spares and filter cartridges
                for u, w in spots:
                    put(n, u, u + 1.3, w, w + 1.4, 2.4, 'Machine'); put(n, u + 0.2, u + 1.1, w + 0.2, w + 1.2, 2.9, 'Pipes')
                    kit['scrubbers'].append(room_pt(n, u + 0.65, w + 0.7))
            else:                            # two electrolyser stacks and, in the first room of the floor, the LOX reserve tank
                spots = ((2.1, -2.2), (2.1, 1.0)) if len(tris) == 2 else ((3.0, -0.6),)
                spots = spots[:LEFT[ci]['stack']]; LEFT[ci]['stack'] -= len(spots)
                for u, w in spots:
                    put(n, u, u + 1.6, w, w + 1.2, 2.0, 'Machine'); kit['stacks'].append(room_pt(n, u + 0.8, w + 0.6))
                if len(tris) == 2 and not kit['tanks']:
                    kit['tanks'].append(tank(n, 4.3, 0.0, 0.95, 3.1))
            continue
        if len(tris) < 2 and f == 'dorm' and bi in bunked:      # one double bunk along the spoke wall
            c_, (ux_, uy_), (wx_, wy_), _ = room_frame(n); x_, y_, _ = room_centroid(*n)
            sg = 1 if (x_ - c_[0]) * wx_ + (y_ - c_[1]) * wy_ > 0 else -1
            put(n, 2.0, 2.9, sg * 0.5, sg * 2.0, 1.7, 'Bunk'); continue
        if is_wet_bay(n, n0): continue       # the bathroom (built with the walls)
        if len(tris) < 2:
            x, y, z = room_centroid(*n)
            prism(L(n[2]), 'prop', 'Prop', [(x - 0.5, y - 0.5), (x + 0.5, y - 0.5), (x + 0.5, y + 0.5), (x - 0.5, y + 0.5)], z, z + 0.9)
            continue
        if f == 'living':
            if bi == 0:
                put(n, 3.4, 5.0, 0.6, 2.2, 0.55); put(n, 1.9, 3.4, -2.5, -1.85, 0.9); put(n, 2.5, 3.3, 0.2, 1.0, 0.75)
                put(n, 4.4, 4.6, -1.8, -0.9, 1.3, 'Screen')               # every home has a TV
            else: put(n, 3.4, 5.0, -0.8, 0.8, 0.55); put(n, 2.0, 2.6, -2.2, -1.4, 1.8)
        elif f == 'food':
            put(n, 3.9, 4.5, -2.4, 2.4, 1.05, 'Counter'); put(n, 4.6, 5.0, -1.6, 1.6, 1.0, 'Counter')
            for w in (-2.3, -0.4, 1.5):
                put(n, 2.0, 2.8, w, w + 0.8, 0.75, 'Table')
        elif f == 'shop':
            put(n, 2.2, 4.6, 1.8, 2.25, 2.0); put(n, 2.2, 4.6, -2.25, -1.8, 2.0); put(n, 1.9, 2.3, -0.8, 0.8, 1.0, 'Counter')
        elif f in ('work', 'server'):
            if f == 'server':
                for w in (-2.2, -0.6, 1.0):
                    put(n, 2.2, 4.6, w, w + 0.7, 2.3, 'Glass')
            else:
                put(n, 2.0, 4.6, -2.6, -1.8, 0.95); put(n, 2.6, 3.8, 1.0, 2.2, 1.5, 'Machine'); put(n, 4.2, 4.8, -0.8, 0.8, 1.8)
        elif f == 'office':
            for u in (2.0, 3.6):
                put(n, u, u + 0.8, -1.8, -0.4, 0.78); put(n, u, u + 0.8, 0.4, 1.8, 0.78)
        elif f == 'clinic':
            put(n, 3.6, 5.0, -2.0, -1.0, 0.7); put(n, 3.6, 5.0, 0.6, 1.6, 0.7); put(n, 1.9, 2.3, -0.8, 0.8, 1.0, 'Counter')
        elif f == 'dorm':      # a bunk diamond: two double bunks and a locker wall (four beds); the rest is the common room
            if bi in bunked:
                for u0 in (2.0, 3.5):
                    put(n, u0, u0 + 0.9, -2.6 + (u0 - 2.0) * 0.13, -0.6, 1.7, 'Bunk')
                put(n, 4.9, 5.3, -0.7, 0.7, 1.9)
                if bi == bunked[0]: put(n, 2.4, 3.4, 1.0, 1.6, 0.75, 'Table'); put(n, 2.7, 3.1, 1.45, 1.55, 1.15, 'Screen')    # the shared computer
            else: put(n, 2.6, 3.6, -0.8, 0.8, 0.75, 'Table')
        elif f == 'farm' and what == 'fish tanks':     # two big round tanks and a feed bench
            if len(tris) == 2:
                tank(n, 2.9, -1.3, 1.05, 1.3, 'Vat'); tank(n, 2.9, 1.3, 1.05, 1.3, 'Vat'); put(n, 4.6, 5.1, -1.0, 1.0, 0.9)
            else: tank(n, 3.2, 0.0, 0.9, 1.3, 'Vat')
        elif f == 'farm':      # rows of vats or racks
            for u0 in (2.1, 3.6):
                for w in (-2.3, -0.7, 0.9):
                    put(n, u0, u0 + 0.8, w, w + 1.2, 1.6, 'Vat')
        elif f == 'warehouse':  # pallet racks along the walls, crates on the floor
            put(n, 2.0, 4.8, -2.5, -1.7, 2.6, 'Machine'); put(n, 2.0, 4.8, 1.7, 2.5, 2.6, 'Machine')
            put(n, 2.6, 3.6, -0.9, 0.1, 1.2, 'Crate'); put(n, 3.9, 4.6, 0.2, 0.9, 0.8, 'Crate')
        elif f == 'plant':     # big machines and pipe runs
            put(n, 2.0, 4.5, -2.4, -0.5, 2.6, 'Machine'); put(n, 2.0, 4.5, 0.6, 1.1, 2.9, 'Pipes'); put(n, 2.4, 3.6, 1.5, 2.6, 1.8, 'Machine')
        elif f == 'leisure':   # tables and a bar
            for u0, w in ((2.2, -2.0), (2.2, 1.2), (3.8, -0.4)):
                put(n, u0, u0 + 0.8, w, w + 0.8, 0.75, 'Table')
            put(n, 4.8, 5.2, -1.0, 1.0, 1.05, 'Counter')
# street and plaza dressing: stalls along the avenues, benches and planters in the plazas
for n in STREETS:
    x, y = tri_centroid(n[1], n[2]); z = ZF(n[3])
    if ttype(n[1], n[2], n[3]) == 'plaza':
        if random.random() < 0.35: prism(L(n[3]), 'prop', 'Planter', [(x + 0.7 * math.cos(a * math.pi / 3), y + 0.7 * math.sin(a * math.pi / 3)) for a in range(6)], z, z + 0.7)
        elif random.random() < 0.3: prism(L(n[3]), 'prop', 'Table', [(x - 1.0, y - 0.25), (x + 1.0, y - 0.25), (x + 1.0, y + 0.25), (x - 1.0, y + 0.25)], z, z + 0.45)
    elif random.random() < 0.12:
        prism(L(n[3]), 'prop', 'Counter', [(x - 0.6, y - 0.6), (x + 0.6, y - 0.6), (x + 0.6, y + 0.6), (x - 0.6, y + 0.6)], z, z + 1.1)


# ------------------------------------------------------------------ the metro tube and station, north-south, from tiles
def band_tris(x0, x1, y0, y1):
    # the whole tiles of a band between two lattice lines, by centroid
    out = []
    for c in CELLS:
        for t in range(6):
            cx_, cy_ = tri_centroid(c, t)
            if x0 < cx_ < x1 and y0 < cy_ < y1: out.append(tri_pts(c, t))
    return out
for pts in band_tris(-TUBE_HW, 0, -TY, TY): prism('Metro', 'tube', 'Tube', pts, TUBE_Z0 - 0.5, TUBE_Z0)               # the pit floor under the track
for pts in band_tris(-TUBE_HW, TUBE_HW, -TY, TY): prism('Metro', 'tuberoof', 'Tube', pts, TUBE_Z1, TUBE_Z1 + 0.5)       # the roof
for pts in band_tris(0, TUBE_HW, PLAT[2], PLAT[3]): prism('Metro', 'platform', 'Platform', pts, TUBE_Z0, 0.0)           # the platform
for pts in band_tris(0, TUBE_HW, -TY, PLAT[2]) + band_tris(0, TUBE_HW, PLAT[3], TY): prism('Metro', 'tube', 'Tube', pts, TUBE_Z0 - 0.5, TUBE_Z0)
box('Metro', 'platform', 'Stairs', 0.0, 0.3, PLAT[2], PLAT[3], -0.02, 0.02, col=False)                              # the edge line
# merge the gate spans and cut them into the east wall
spans = sorted((max(a, PLAT[2] + 0.5), min(b, PLAT[3] - 0.5)) for a, b, n in STATION_GATES)
merged = []
for a, b in spans:
    if merged and a <= merged[-1][1] + 0.5: merged[-1] = (merged[-1][0], max(merged[-1][1], b))
    else: merged.append((a, b))
GATES = merged
owall('Metro', 'tube', 'Tube', (TUBE_HW, -TY), (TUBE_HW, TY), TUBE_Z0, TUBE_Z1 - TUBE_Z0, [((a + b) / 2 + TY, b - a, 2.0, 4.8) for a, b in GATES], 0.4)
owall('Metro', 'tube', 'Tube', (-TUBE_HW, -TY), (-TUBE_HW, TY), TUBE_Z0, TUBE_Z1 - TUBE_Z0, [((a + b) / 2 + TY, b - a, 2.0, 5.0) for a, b in DOCK_DOORS], 0.4)
for a, b in DOCK_DOORS:     # the dock edge and a buffer kerb at each door
    box('Metro', 'platform', 'Bulkhead', -TUBE_HW - 0.55, -TUBE_HW - 0.25, a, b, -0.02, 0.02, col=False)
for y_ in (DOCK[2], DOCK[3]):    # the customs line: a fence across the lane with a checkpoint gate
    owall(L(0), 'railing', 'Railing', (DOCK[0] + 0.1, y_), (DOCK[1] - 0.25, y_), 0.0, 1.2, [((DOCK[1] - DOCK[0]) / 2, 2.4, 0.0, 9.0)], 0.12)
for c, x_, y_, up_, lo_ in LIFTS:      # goods lifts: a cage on each floor
    for kk in (-1, 0):
        z_ = ZF(kk)
        for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            box(L(kk), 'lift', 'LiftCage', x_ + sx * 0.95 - 0.06, x_ + sx * 0.95 + 0.06, y_ + sy * 0.95 - 0.06, y_ + sy * 0.95 + 0.06, z_, z_ + SH - SLAB)
        box(L(kk), 'lift', 'LiftCage', x_ - 0.95, x_ + 0.95, y_ - 0.95, y_ + 0.95, z_, z_ + 0.12)
for x_ in (-TUBE_HW / 2 - 0.72, -TUBE_HW / 2 + 0.72):
    box('Metro', 'track', 'Rail', x_ - 0.06, x_ + 0.06, -TY, TY, TUBE_Z0, TUBE_Z0 + 0.15, col=False)
for sy in (-1, 1):
    y = sy * TY
    box('Metro', 'bulkhead', 'Bulkhead', -TUBE_HW, TUBE_HW, y - 0.6, y + 0.6, TUBE_Z0, TUBE_Z1)
    box('Metro', 'bulkhead', 'Bulkhead', -TUBE_HW - 0.6, -TUBE_HW + 0.6, y - 0.9, y + 0.9, TUBE_Z0, TUBE_Z1 + 0.6)
    box('Metro', 'bulkhead', 'Bulkhead', TUBE_HW - 0.6, TUBE_HW + 0.6, y - 0.9, y + 0.9, TUBE_Z0, TUBE_Z1 + 0.6)

# ------------------------------------------------------------------ bridges over the light wells
for vc, d, k, ma, mb in BRIDGES:
    obox(L(k), 'bridge', 'Bridge', ma, mb, 1.4, ZF(k) - 0.25, ZF(k))
    dx, dy = mb[0] - ma[0], mb[1] - ma[1]; Ln = math.hypot(dx, dy); nx, ny = -dy / Ln * 0.7, dx / Ln * 0.7
    for s in (1, -1):
        obox(L(k), 'bridge', 'Bridge', (ma[0] + s * nx, ma[1] + s * ny), (mb[0] + s * nx, mb[1] + s * ny), 0.05, ZF(k), ZF(k) + 1.0, col=False)

# ------------------------------------------------------------------ liner (single-sided, faces into the pocket)
def liner():
    NT, NP = 128, 64
    bm = bmesh.new()
    def pt(th, ph):
        s = 1 + (0.018 * math.sin(3 * th + 1.3) * math.cos(2 * ph) + 0.012 * math.sin(7 * th) * math.sin(3 * ph + 0.5)) * math.cos(ph) ** 2
        return (A * math.cos(ph) * math.cos(th) * s, B * math.cos(ph) * math.sin(th) * s, ZC + C * math.sin(ph) * s)
    rings = [[bm.verts.new(pt(2 * math.pi * i / NT, -math.pi / 2 + math.pi * j / NP)) for i in range(NT)] for j in range(1, NP)]
    bot = bm.verts.new((0, 0, ZC - C)); top = bm.verts.new((0, 0, ZC + C))
    for j in range(len(rings) - 1):
        for i in range(NT):
            bm.faces.new((rings[j][i], rings[j][(i + 1) % NT], rings[j + 1][(i + 1) % NT], rings[j + 1][i]))
    for i in range(NT):
        bm.faces.new((rings[0][(i + 1) % NT], rings[0][i], bot)); bm.faces.new((rings[-1][i], rings[-1][(i + 1) % NT], top))
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces)); bmesh.ops.reverse_faces(bm, faces=list(bm.faces))
    me = bpy.data.meshes.new('PocketLiner-col'); bm.to_mesh(me); bm.free()
    for p in me.polygons: p.use_smooth = True
    me.materials.append(MATS['Liner'])
    o = bpy.data.objects.new('PocketLiner-col', me); o['level'] = 'Liner'; o['kind'] = 'liner'
    o['note'] = 'insulating concrete liner: single-sided, faces into the pocket; the ice is behind it'
    return o

# ------------------------------------------------------------------ write the accumulated meshes
C_LEVEL = bpy.data.collections.new('Level'); scene.collection.children.link(C_LEVEL)
C_PLAY = bpy.data.collections.new('Gameplay'); scene.collection.children.link(C_PLAY)
C_LAB = bpy.data.collections.new('Labels'); scene.collection.children.link(C_LAB)
ALL = []
lo = liner(); C_LEVEL.objects.link(lo); ALL.append(lo)
for (level, kind, m, col), (V, F) in ACC.items():
    name = f'{level}_{kind}_{m}' + ('-colonly' if col == 'only' else '-col' if col else '_detail')
    me = bpy.data.meshes.new(name); me.from_pydata(V, [], F); me.validate(); me.update()
    me.materials.append(MATS[m])
    o = bpy.data.objects.new(name, me); o['level'] = level; o['kind'] = kind
    if col == 'only':
        o.hide_render = True; o.display_type = 'WIRE'
        me.polygons.foreach_set('use_smooth', [True] * len(me.polygons))     # lets the exporter share vertices
    C_LEVEL.objects.link(o); ALL.append(o)
print('level meshes', len(ACC) + 1, 'faces', sum(len(f) for v, f in ACC.values()))

# ------------------------------------------------------------------ gameplay markers on the door graph
def tagp(o, level, kind):
    o['level'] = level; o['kind'] = kind; C_PLAY.objects.link(o); ALL.append(o); return o
def cyl(name, x, y, z, r, h, m, level, kind, segs=12):
    bm = bmesh.new(); bmesh.ops.create_cone(bm, cap_ends=True, segments=segs, radius1=r, radius2=r, depth=h)
    for v in bm.verts: v.co.z += h / 2
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); me.materials.append(MATS[m])
    o = bpy.data.objects.new(name, me); o.location = (x, y, z); return tagp(o, level, kind)
def octa(name, x, y, z, s, m, level, kind):
    bm = bmesh.new()
    vs = [bm.verts.new(v) for v in ((s, 0, 0), (-s, 0, 0), (0, s, 0), (0, -s, 0), (0, 0, s * 1.4), (0, 0, -s * 1.4))]
    for a, b, c in ((0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4), (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5)): bm.faces.new((vs[a], vs[b], vs[c]))
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); me.materials.append(MATS[m])
    o = bpy.data.objects.new(name, me); o.location = (x, y, z); return tagp(o, level, kind)
def guard(name, x, y, z, level, role, squad):
    o = cyl(name, x, y, z, 0.35, 1.8, 'Guard', level, 'guard'); o['role'] = role; o['squad'] = squad
    cyl(name + '_head', x, y, z + 1.8, 0.22, 0.32, 'Guard', level, 'guard')
def empty(name, x, y, z, level, kind, **props):
    e = bpy.data.objects.new(name, None); e.location = (x, y, z); e.empty_display_size = 0.5
    for k_, v_ in props.items(): e[k_] = v_
    return tagp(e, level, kind)

USED = set(SPECIAL)
PLAT_ROOT = find('PLATFORM')
def room_near(x, y, k, func=None, public=None, comp=False):
    pool = [n for n in ROOMS if n[2] == k and n not in USED and n[0] not in STAIRS and find(n) == PLAT_ROOT and (comp or n not in COMP_ROOM) and FUNC[n] not in ('alley', 'hall')
            and (func is None or FUNC[n] in func) and (public is None or bool(PUBLIC_ADJ[n]) == public)]
    return min(pool, key=lambda n: (node_pos(n)[0] - x) ** 2 + (node_pos(n)[1] - y) ** 2)
def street_near(x, y, k, plaza=None):
    pool = [n for n in STREETS if n[3] == k and find(n) == PLAT_ROOT and (plaza is None or (ttype(n[1], n[2], k) == 'plaza') == plaza)]
    return min(pool, key=lambda n: (node_pos(n)[0] - x) ** 2 + (node_pos(n)[1] - y) ** 2)
def edge_point(e, frm):
    kind, data = e[2], e[3]
    if kind in ('open', 'door', 'front'): return [(data[2][0], data[2][1], ZF(data[1]))]
    if kind == 'passage':        # along the passage: the door point on its seam, then the street at its mouth
        d_ = PASS_DOOR.get(data[3], data[2]); return [(d_[0], d_[1], ZF(data[1]))]
    if kind == 'bridge': vc, d, k, ma, mb = data; return [(ma[0], ma[1], ZF(k)), (mb[0], mb[1], ZF(k))] if frm == e[0] else [(mb[0], mb[1], ZF(k)), (ma[0], ma[1], ZF(k))]
    if kind == 'stair': cell = data[0]; cx, cy = CELLS[cell]; return [(cx + 0.8, cy, node_pos(frm)[2])]
    if kind == 'cstair': cx, cy = CELLS[data[0]]; return [(cx + 0.6, cy, node_pos(frm)[2])]
    if kind == 'ladder': x_, y_ = tri_centroid(data[0], data[1]); return [(x_, y_, node_pos(frm)[2])]
    if kind == 'gate': return [(data[0], data[1], 0.0)]
    return []
def route(a, b, allow=lambda n: True):
    prev = {a: None}; q = deque([a])
    while q:
        u = q.popleft()
        if u == b: break
        for v, e in ADJ[u]:
            if v in prev or not allow(v): continue
            prev[v] = (u, e); q.append(v)
    if b not in prev: return None
    pts = [node_pos(b)]; u = b
    while prev[u]:
        p, e = prev[u]; pts = edge_point(e, p) + pts; pts.insert(0, node_pos(p)); u = p
    out = []
    for p in pts:
        if not out or math.dist(out[-1], p) > 0.05: out.append(p)
    return out
def same_level(k): return lambda n: n != 'PLATFORM' and (n[3] if n[0] == 'S' else n[2]) == k

ROUTES = []
def patrol(name, pts, level, squad, guards, loop=False):
    ROUTES.append(dict(name=name, level=level, squad=squad, pts=[list(p) for p in pts], loop=loop))
    for i, (x, y, z) in enumerate(pts):
        empty(f'{name}_WP{i + 1:02d}', x, y, z, level, 'waypoint', squad=squad, order=i + 1, loop=loop)
    for i, (p, q) in enumerate(zip(pts, pts[1:])):
        if abs(p[2] - q[2]) > 0.1: continue
        Ln = math.dist(p[:2], q[:2])
        if Ln < 0.05: continue
        nx, ny = -(q[1] - p[1]) / Ln * 0.2, (q[0] - p[0]) / Ln * 0.2
        bm = bmesh.new()
        vs = [bm.verts.new((p[0] - nx, p[1] - ny, p[2] + 0.05)), bm.verts.new((q[0] - nx, q[1] - ny, q[2] + 0.05)),
              bm.verts.new((q[0] + nx, q[1] + ny, q[2] + 0.05)), bm.verts.new((p[0] + nx, p[1] + ny, p[2] + 0.05))]
        bm.faces.new(vs); me = bpy.data.meshes.new(f'{name}_line{i}'); bm.to_mesh(me); bm.free(); me.materials.append(MATS['PatrolLine'])
        tagp(bpy.data.objects.new(f'{name}_line{i}', me), level, 'route')
    seg = [math.dist(p, q) for p, q in zip(pts, pts[1:])]; total = sum(seg)
    for g in range(guards):
        d = total * (g + 0.5) / guards
        for (p, q), Ls in zip(zip(pts, pts[1:]), seg):
            if d <= Ls and Ls > 0:
                t = d / Ls; guard(f'Guard_{squad}_{g + 1:02d}', p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t, level, 'patrol', squad); break
            d -= Ls

# player start on the platform, west end
SPAWN_XY = (1.3, 25.5)          # on the platform by the north gate, 1.3 m from the edge
cyl('PlayerStart', *SPAWN_XY, 0.0, 0.5, 0.2, 'PlayerStart', 'Metro', 'player_start', 3)
empty('PlayerStart_Spawn', *SPAWN_XY, 0.0, 'Metro', 'player_start')
# police: a pair at the street gates, a beat pair on the platform, a desk pair in an office above the east exit
gx = [((a + b) / 2) for a, b in GATES] or [0.0]
guard('Guard_Police_Gate1', TUBE_HW - 0.8, GATE_SPANS[0][0] - 0.8, 0.0, 'Metro', 'post', 'Police')   # the north gate
guard('Guard_Police_Gate2', TUBE_HW - 0.8, GATE_SPANS[1][0] - 0.8, 0.0, 'Metro', 'post', 'Police')   # the main gate
east_exit = max(EXITS, key=lambda c: CELLS[c][1])        # the north exit
kd = min(k for k in LEVELS_OF[east_exit] if k >= 2)
desk = room_near(CELLS[east_exit][0] + 6, CELLS[east_exit][1], kd); USED.add(desk); FUNC_NOTE = {desk: 'police desk'}
dx, dy, dz = node_pos(desk)
guard('Guard_Police_Desk1', dx - 0.8, dy, dz, L(kd), 'post', 'Police'); guard('Guard_Police_Desk2', dx + 0.8, dy, dz, L(kd), 'post', 'Police')

# the bidder and the crew boss, level +4
bx, by, bz = node_pos(BIDDER)
octa('Objective_Bidder', bx, by, bz + 1.6, 0.45, 'Objective', L(KB), 'objective')['objective'] = 'Katabatic bidder: eliminate'
hq_room = next((n for n, e in ADJ[BIDDER] if n != 'PLATFORM' and n[0] != 'S' and n[2] == KB and n not in USED and n not in COMP_ROOM), BIDDER); USED.add(hq_room)
hx, hy, hz = node_pos(hq_room)
o = cyl('HQ_CrewBoss', hx + 0.8, hy, hz, 0.45, 0.9, 'HQ', L(KB), 'hq', 4); o['role'] = 'radio hub: every report and check-in goes here'
cyl('HQ_CrewBoss_antenna', hx + 0.8, hy, hz + 0.9, 0.05, 1.1, 'HQ', L(KB), 'hq', 6)
dg = 0
for n, e in ADJ[BIDDER]:
    if dg >= 2: break
    for p in edge_point(e, BIDDER):
        guard(f'Guard_CrewA_Door{dg + 1}', p[0], p[1], p[2], L(KB), 'post', 'CrewA'); dg += 1; break
# crew A office patrol: out from the boss's room along the nearest street and back
st4 = street_near(bx, by, KB)
r_office = route(hq_room, st4, same_level(KB)) or [node_pos(hq_room), node_pos(st4)]
far = max((n for n in STREETS if n[3] == KB and find(n) == PLAT_ROOT and math.dist(node_pos(n)[:2], node_pos(st4)[:2]) < 22), key=lambda n: math.dist(node_pos(n)[:2], node_pos(st4)[:2]))
r2 = route(st4, far, same_level(KB)) or []
patrol('Patrol_CrewA_Office', r_office + r2[1:], L(KB), 'CrewA', 3)
# lookout on a roof terrace near the top
best = None
for cell, t, k in TERRACE_DOORS:
    n = neighbour(cell, t)
    x_, y_ = tri_centroid(n, (t + 3) % 6)
    score = k * 10 - math.dist((x_, y_), (bx, by)) * 0.3
    if best is None or score > best[0]: best = (score, x_, y_, k)
if best is None: best = (0, bx, by + 3, KB + 1)
_, lx, ly, lk = best
guard('Guard_CrewA_Lookout', lx, ly, ZF(lk), L(lk), 'post', 'CrewA')
# the mainframe, level -4
mx, my, mz = node_pos(MAINFRAME)
octa('Objective_Mainframe', mx, my, mz + 1.6, 0.45, 'Objective', L(KM), 'objective')['objective'] = 'Mainframe: data'
for i, (ox, oy) in enumerate(((-1.4, 0.6), (1.4, -0.6))):
    guard(f'Guard_CrewA_Mainframe{i + 1}', mx + ox, my + oy, mz, L(KM), 'post', 'CrewA')
# crew B: round the market court and out along the avenue, level -2
mc = [c for (c, kk), v in PLAZA_AT.items() if v == 'MARKET COURT']
mcx = sum(CELLS[c][0] for c in mc) / len(mc); mcy = sum(CELLS[c][1] for c in mc) / len(mc)
a_ = street_near(mcx - 8, mcy, -2, plaza=True); b_ = street_near(mcx + 30, mcy - 6, -2, plaza=False)
r_mk = route(a_, b_, same_level(-2)) or route(a_, b_)
patrol('Patrol_CrewB_Market', r_mk, L(-2), 'CrewB', 4)
# contact spots (one used per run)
def contact(name, n, who):
    x, y, z = node_pos(n); USED.add(n)
    o = cyl(name, x, y, z, 0.4, 1.7, 'Contact', L(n[2]), 'contact_spot'); o['contact'] = who
    cyl(name + '_ring', x, y, z + 0.01, 0.9, 0.05, 'Civilian', L(n[2]), 'contact_spot', 24)
contact('ContactSpot_InfoBroker', room_near(15.0, 10.0, 0, func=('food',), comp=True), 'Info broker (noodle bar on the station plaza, level 0)')
contact('ContactSpot_Fixer', room_near(-24.0, -22.0, 2, func=('living',)), 'Fixer (flat, level +2)')
contact('ContactSpot_Medic', CLINIC, 'Medic (street clinic, level -2)')
# civilians: diners and shoppers, people in the plazas and streets, residents at home, travellers
civ = 0
def civ_at(x, y, z, level, role='awake'):
    global civ
    civ += 1; o = cyl(f'Civilian_{civ:02d}', x, y, z, 0.3, 1.7, 'Civilian', level, 'civilian'); o['role'] = role
pool = [n for n in ROOMS if n not in USED and n[0] not in STAIRS and find(n) == PLAT_ROOT]
random.shuffle(pool)
for f, cnt in ((('food',), 10), (('shop',), 5), (('living',), 6), (('work',), 3), (('leisure',), 4), (('farm', 'plant'), 3)):
    for n in [n for n in pool if FUNC[n] in f][:cnt]:
        x, y, z = node_pos(n); civ_at(x - 0.6, y + 0.4, z, L(n[2]))
for n in [n for n in pool if FUNC[n] == 'dorm'][:10]:      # off-shift workers asleep in the bunks: they wake to noise
    x, y, z = node_pos(n); civ_at(x + 0.5, y - 0.3, z, L(n[2]), 'asleep (off shift)')
sp = [n for n in STREETS if find(n) == PLAT_ROOT]; random.shuffle(sp)
for n in [n for n in sp if ttype(n[1], n[2], n[3]) == 'plaza'][:8] + [n for n in sp if ttype(n[1], n[2], n[3]) == 'road'][:6]:
    x, y, z = node_pos(n); civ_at(x, y, z, L(n[3]))
for x in (-12.0, 4.0, 20.0): civ_at(x, 4.0, 0.0, 'Metro')

# ------------------------------------------------------------------ police: a beat team of two on every level, walking a loop of its streets
def beat(k):
    sts = [n for n in STREETS if n[3] == k and find(n) == PLAT_ROOT and ttype(n[1], n[2], k) == 'road']
    if k == 0:
        pts = [(AP / 2, -28.0, 0.0), (AP / 2, 28.0, 0.0), (AP / 2, -28.0, 0.0)]          # the station beat walks the platform
    else:
        if len(sts) < 3: print('no beat on', k, len(sts)); return
        # walk only the biggest part of this level that is joined up on this level (the tube splits -1..+1 north and south)
        seen = set(); parts = []
        for st in sts:
            if st in seen: continue
            comp_ = {st}; q = deque([st])
            while q:
                u = q.popleft()
                for v, e in ADJ[u]:
                    if v not in comp_ and same_level(k)(v) and (v[0] == 'S' or v in ALLEYS): comp_.add(v); q.append(v)
            seen |= comp_; parts.append([n for n in sts if n in comp_])
        sts = max(parts, key=len)
        Wn = [n for n in sts if node_pos(n)[0] < -8]; En = [n for n in sts if node_pos(n)[0] > 8]
        if not Wn or not En: Wn = En = sts
        def y(n): return node_pos(n)[1]
        anchors = [max(Wn, key=y), min(Wn, key=y), min(En, key=y), max(En, key=y)]
        pub_ = lambda n: same_level(k)(n) and (n[0] == 'S' or n in ALLEYS)
        pts = []
        for a, b in zip(anchors, anchors[1:] + anchors[:1]):
            if a == b: continue
            r = route(a, b, pub_) or route(a, b, same_level(k)) or []
            pts += r if not pts else r[1:]
        if len(pts) < 2: print('no beat route on', k, anchors); return
    patrol(f'Patrol_Police_Beat_L{k:+d}' if k else 'Patrol_Police_Beat_L0', pts, L(k) if k else 'Metro', 'Police', 0, loop=True)
    (x0, y0, z0), (x1, y1, _) = pts[0], pts[1]; Ln = math.hypot(x1 - x0, y1 - y0) or 1
    nx, ny = -(y1 - y0) / Ln * 0.45, (x1 - x0) / Ln * 0.45
    for i, sgn in enumerate((1, -1)):
        guard(f'Guard_Police_Beat{k:+d}_{i + 1}', x0 + nx * sgn, y0 + ny * sgn, z0, L(k) if k else 'Metro', 'beat', 'Police')
for k in range(KMIN, KMAX + 1): beat(k)

# ------------------------------------------------------------------ staff posts: the people who are always (or in business hours) at work
def in_tri(p, a, b, c):
    def sd(p1, p2, p3): return (p1[0] - p3[0]) * (p2[1] - p3[1]) - (p2[0] - p3[0]) * (p1[1] - p3[1])
    d1, d2, d3 = sd(p, a, b), sd(p, b, c), sd(p, c, a)
    return not ((d1 < 0 or d2 < 0 or d3 < 0) and (d1 > 0 or d2 > 0 or d3 > 0))
STAFF_ROLES = {'warehouse': [('warehouse hand', (3.2, -0.8), 'day')], 'food': [('cook', (5.3, 0.0), 'always'), ('server', (3.3, 1.8), 'day')], 'shop': [('shopkeeper', (2.8, 0.0), 'day')],
               'work': [('worker', (3.3, -1.3), 'day')], 'office': [('clerk', (2.4, -2.4), 'day')], 'clinic': [('medic', (2.9, 0.0), 'always')],
               'leisure': [('bartender', (5.5, 0.0), 'always')], 'plant': [('plant operator', (3.0, 2.4), 'always')], 'farm': [('farm hand', (3.0, 2.4), 'always')]}
def staff_spot(n, target, taken, clear=0.45):
    cell, r, k = n; c, (ux, uy), (wx, wy), z = room_frame(n); rmin = max(1.3, rin(cell, k) + 0.6)
    tris = [tri_pts(cell, t) for t in room_tris(n)]
    def xy(u, w): return (c[0] + ux * u + wx * w, c[1] + uy * u + wy * w)
    best = None
    for i in range(20):
        for j in range(26):
            u, w = 1.2 + i * 0.25, -3.2 + j * 0.25; p = xy(u, w)
            if math.dist(p, c) < rmin: continue
            if not all(any(in_tri((p[0] + dx, p[1] + dy), *t) for t in tris) for dx, dy in ((0.4, 0), (-0.4, 0), (0, 0.4), (0, -0.4))): continue
            bad = False
            for pr in PROPS[n]:
                if pr[0] == 'box' and pr[1] - clear < u < pr[2] + clear and pr[3] - clear < w < pr[4] + clear: bad = True; break
                if pr[0] == 'disc' and math.hypot(u - pr[1], w - pr[2]) < pr[3] + clear: bad = True; break
            if bad or any(math.dist(p, q) < 0.8 for q in taken): continue
            if any(o.distance(SPoint(p)) < clear for o in OBST[(cell, k)]): continue
            d = (u - target[0]) ** 2 + (w - target[1]) ** 2
            if best is None or d < best[0]: best = (d, p)
    return best[1] if best else None
STAFF = []
done_floor = set()
for n in ROOMS:
    f = FUNC[n]
    if f not in STAFF_ROLES or n in USED or find(n) != PLAT_ROOT: continue
    b = bays(n)[0]                 # staff stand in the unit's main bay
    if len(room_tris(b)) < 2 and not any(pr[0] == 'disc' for pr in PROPS[b]):     # a one-tile bay: keep clear of its prop block
        c_, (ux_, uy_), (wx_, wy_), _ = room_frame(b); x_, y_, _ = room_centroid(*b)
        PROPS[b].append(('disc', (x_ - c_[0]) * ux_ + (y_ - c_[1]) * uy_, (x_ - c_[0]) * wx_ + (y_ - c_[1]) * wy_, 0.75))
    ci = COMP_ROOM.get(n); what = floor_what(n)
    if f in ('plant', 'farm'):             # one operator per plant or farm floor
        if (ci, n[2]) in done_floor: continue
        done_floor.add((ci, n[2]))
    taken = []
    for role, target, shift in STAFF_ROLES[f]:
        p = staff_spot(b, target, taken)
        if not p: continue
        taken.append(p); cx_, cy_, z = room_centroid(*b)
        yaw = math.atan2(cy_ - p[1], cx_ - p[0]) if math.dist((cx_, cy_), p) > 0.5 else 0.0
        label_ = role + (f' ({what})' if what and ci is not None else '')
        STAFF.append((p[0], p[1], z, n, label_, shift, yaw, f))
for i, (x, y, z, n, role, shift, yaw, f) in enumerate(STAFF):
    o = cyl(f'Staff_{i + 1:03d}', x, y, z, 0.3, 1.7, 'Staff', L(n[2]), 'staff'); o['role'] = role; o['shift'] = shift; o['yaw'] = yaw; o['room'] = f
o = cyl('Staff_FreightChecker', -TUBE_HW - 1.2, sum(DOCK_DOORS[1]) / 2, 0.0, 0.3, 1.7, 'Staff', L(0), 'staff')
o['role'] = 'freight checker (dock)'; o['shift'] = 'always'; o['yaw'] = 0.0; o['room'] = 'dock'
for i, y_ in enumerate((DOCK[3] + 0.9, DOCK[2] - 0.9)):
    o = cyl(f'Staff_Customs{i + 1}', (DOCK[0] + DOCK[1]) / 2 + 1.6, y_, 0.0, 0.3, 1.7, 'Staff', L(0), 'staff')
    o['role'] = 'customs officer (dock ' + ('north' if i == 0 else 'south') + ' checkpoint)'; o['shift'] = 'always'; o['yaw'] = 0.0; o['room'] = 'dock'
print('staff posts', len(STAFF), dict(Counter(s[5] for s in STAFF)))

assert all(v['scrub'] <= 0 and v['stack'] <= 0 for v in LEFT.values()), ('not enough plant floor space', LEFT)
# life support: an empty per machine so the game can run the air (capacity, plant, and what breaks if it stops)
for ci, kit in AIR_KIT.items():
    cp = COMPOUNDS[ci]; tag = cp['air']
    for i, (x, y, z) in enumerate(kit['scrubbers']):
        empty(f'LS_{tag}_Scrubber_{i + 1:02d}', x, y, z + 1.2, L(round(z / SH)), 'life_support', unit='co2_scrubber', plant=tag, kg_co2_per_day=SCRUB_KG)
    for i, (x, y, z) in enumerate(kit['stacks']):
        empty(f'LS_{tag}_Electrolyser_{i + 1:02d}', x, y, z + 1.0, L(round(z / SH)), 'life_support', unit='electrolyser', plant=tag, kg_o2_per_day=STACK_KG, kw=STACK_KW)
    for i, (x, y, z) in enumerate(kit['tanks']):
        empty(f'LS_{tag}_LOXTank', x, y, z + 1.5, L(round(z / SH)), 'life_support', unit='lox_tank', plant=tag, tonnes_o2=LOX_T)

# labels (renders only)
def label(text, x, y, z, level, size=1.6):
    cu = bpy.data.curves.new('lab', 'FONT'); cu.body = text; cu.size = size; cu.align_x = 'CENTER'; cu.align_y = 'CENTER'
    o = bpy.data.objects.new('Label_' + text[:20], cu); o.location = (x, y, z + 0.15); cu.materials.append(MATS['Label'])
    o['level'] = level; o['kind'] = 'label'; C_LAB.objects.link(o); ALL.append(o)
label('STATION', 0.0, 4.6, 0.0, 'Metro', 1.8)
label('BIDDER', bx, by + 2.2, bz, L(KB), 1.2)
label('MAINFRAME', mx, my + 2.2, mz, L(KM), 1.2)
label('CLINIC', node_pos(CLINIC)[0], node_pos(CLINIC)[1] + 2.0, ZF(-2), L(-2), 1.0)
for name, k0, cs in PLAZA_LIST:
    x = sum(CELLS[c][0] for c in cs) / len(cs); y = sum(CELLS[c][1] for c in cs) / len(cs)
    label(name, x, y, ZF(k0), L(k0) if k0 else 'Metro', 1.6 if len(cs) > 1 else 1.1)

# ------------------------------------------------------------------ stats for the sheet
stats = dict(rooms=len(ROOMS), street_tiles=len(STREETS), reachable=comp[find('PLATFORM')], nodes=len(NODES), stairs=len(STAIR_SPANS),
             voids=len(VOIDS), bridges=len(BRIDGES), gates=len(GATES), functions=dict(Counter(FUNC.values())),
             levels={L(k): sum(1 for n in ROOMS if n[2] == k) for k in range(KMIN, KMAX + 1)},
             guards=sum(1 for o in ALL if o.get('kind') == 'guard' and not o.name.endswith('_head')), civilians=civ,
             lookout_level=L(lk), police_desk_level=L(kd), alleys=len(ALLEYS), back_stairs=len(LADDERS), staff_always=sum(1 for s_ in STAFF if s_[5] == 'always'), staff_day=sum(1 for s_ in STAFF if s_[5] == 'day'), unreachable=len(comp_unreach), compounds=len(COMPOUNDS), compound_rooms=len(COMP_ROOM))
stats['homes'] = sum(1 for n in ROOMS if FUNC[n] == 'living'); stats['dorm_rooms'] = sum(1 for n in ROOMS if FUNC[n] == 'dorm')
stats['dorm_beds'] = sum(beds(n) for n in ROOMS)
stats['home_people'] = sum(household(n) for n in ROOMS); stats['residents'] = stats['home_people'] + stats['dorm_beds']
stats['home_sizes'] = dict(sorted(Counter(len(room_tiles(n)) for n in ROOMS if FUNC[n] == 'living').items()))
stats['unit_sizes'] = dict(sorted(Counter(len(room_tiles(n)) for n in ROOMS).items()))
_hs = [tiles_sqft(n) / household(n) for n in ROOMS if FUNC[n] == 'living']; _ds = [tiles_sqft(n) / beds(n) for n in ROOMS if FUNC[n] == 'dorm']
stats['sqft_per_person'] = dict(homes=[round(min(_hs)), round(sum(_hs) / len(_hs)), round(max(_hs))], dorms=[round(min(_ds)), round(sum(_ds) / len(_ds)), round(max(_ds))])
stats['smallest_unit_tiles'] = min(len(room_tiles(n)) for n in ROOMS); stats['street_nooks'] = len(NOOK)
_hn = {n for e in CHOSEN for a_, b_ in ((e[0], e[1]), (e[1], e[0])) if a_ in ROOMS and FUNC.get(a_) == 'living' and b_ in HALLS}
_on = {n for e in CHOSEN for a_, b_ in ((e[0], e[1]), (e[1], e[0])) if a_ in ROOMS and FUNC.get(a_) == 'living' and (b_ in HALLS or b_[0] == 'S' or b_ in ALLEYS) for n in [a_]}
_hn = {n for e in CHOSEN for a_, b_ in ((e[0], e[1]), (e[1], e[0])) if a_ in ROOMS and FUNC.get(a_) == 'living' and b_ in HALLS for n in [a_]}
stats['halls'] = len(HALLS); stats['hallway_seams'] = sum(len(v) for v in HALLWAY.values()); stats['homes_on_hallway'] = len(HW_HOMES); stats['homes_on_hall'] = len(_hn); stats['homes_own_door'] = len(_on); stats['residents_stairs'] = [(h['k0'], h['k1']) for h in HS]
stats['bathrooms'] = len(WET); stats['bathroom_tiers'] = dict(_C(w['tier'] for w in WET)); stats['hand_basins'] = len(BASINS); stats['utility_sinks'] = len(SINKS); stats['buildings'] = len(ENTR); stats['buildings_two_entrances'] = sum(1 for v in ENTR.values() if v >= 2); stats['compounds_two_street_doors'] = sum(1 for cp in COMPOUNDS if cp.get('entrance2')); stats['plazas'] = len(PLAZA_LIST); stats['home_zones'] = len(set(HOME_ZONE.values()))
stats['units'] = len(ROOMS); stats['premises'] = len(MERGED_UNITS); stats['merged_units'] = sum(1 for u, c in MERGED_UNITS.items() if c > 1); stats['rooms_in_merged_units'] = sum(c for c in MERGED_UNITS.values() if c > 1)
stats['compound_types'] = dict(Counter(cp['type'] for cp in COMPOUNDS))
print('plant floors', [(c, k, w, n) for c, k, w, n, *_ in PLANT_LOG])
json.dump(stats, open(os.path.join(OUT, 'stats.json'), 'w'), indent=1)
print(json.dumps(stats))
# ------------------------------------------------------------------ map data for the labelled atlas
STAIR_IDS = {c: i + 1 for i, c in enumerate(sorted(STAIR_SPANS, key=lambda c: (-CELLS[c][1], CELLS[c][0])))}
WELL_IDS = {c: i + 1 for i, c in enumerate(sorted(VOIDS, key=lambda c: (-CELLS[c][1], CELLS[c][0])))}
streets = defaultdict(lambda: defaultdict(list))
for n in STREETS:
    if ttype(n[1], n[2], n[3]) == 'road':
        streets[n[3]][road_id(n[1], n[2], n[3])].append(tri_centroid(n[1], n[2]))
marks = []
for o in ALL:
    if o.users_collection and o.users_collection[0].name == 'Gameplay' and o.get('kind') in ('guard', 'civilian', 'staff', 'contact_spot', 'objective', 'hq', 'player_start'):
        if o.name.endswith(('_head', '_ring', '_antenna')) or o.type != 'MESH': continue
        marks.append(dict(name=o.name, kind=o['kind'], level=o['level'], x=o.location.x, y=o.location.y, z=o.location.z,
                          squad=o.get('squad', ''), role=o.get('role', ''), shift=o.get('shift', ''), what=o.get('objective', o.get('contact', ''))))
fcount = {lv: dict(Counter(FUNC[n] for n in ROOMS if n[2] == lv)) for lv in range(KMIN, KMAX + 1)}
# ---- the air budget: demand from the people who live and work here, capacity from the machines actually placed
pop_lo = pop_hi = stats['residents']
pop = round(pop_hi * (1 + VISIT))
dem = dict(people=pop, o2_nominal=pop * O2_PP, co2_nominal=pop * CO2_PP, o2_peak=pop * O2_PP * PEAK, co2_peak=pop * CO2_PP * PEAK)
plants = []
for ci in AIR:
    kit = AIR_KIT[ci]; cp = COMPOUNDS[ci]
    plants.append(dict(id=cp['air'], comp=None, ci=ci, k0=cp['k0'], k1=cp['k1'], x=CELLS[cp['cell']][0], y=CELLS[cp['cell']][1],
                       scrubbers=len(kit['scrubbers']), co2=len(kit['scrubbers']) * SCRUB_KG, stacks=len(kit['stacks']), o2=len(kit['stacks']) * STACK_KG,
                       kw=len(kit['stacks']) * STACK_KW, lox=len(kit['tanks']) * LOX_T))
co2_all = sum(p['co2'] for p in plants); o2_all = sum(p['o2'] for p in plants)
co2_n1 = co2_all - max(p['co2'] for p in plants); o2_n1 = o2_all - max(p['o2'] for p in plants)
AIRVOL = 4 / 3 * math.pi * A * B * C * 0.85             # free air: the ellipsoid less about 15 % for buildings
co2_rise = dem['co2_nominal'] / 1.96 / AIRVOL * 100     # % per day if every scrubber stops
lox = sum(p['lox'] for p in plants)
air = dict(demand=dem, plants=plants, co2_all=co2_all, o2_all=o2_all, co2_n1=co2_n1, o2_n1=o2_n1, air_m3=AIRVOL, co2_rise_pct_day=co2_rise,
           days_to_1pct=(1.0 - 0.04) / co2_rise, days_to_3pct=(3.0 - 0.04) / co2_rise, lox_t=lox, lox_days=lox * 1000 / dem['o2_nominal'],
           water_t_day=dem['o2_nominal'] / 0.889 / 1000, power_kw=dem['o2_nominal'] / 8 / 24 * 52, installed_kw=sum(p['kw'] for p in plants),
           unit=dict(scrub_kg=SCRUB_KG, stack_kg=STACK_KG, stack_kw=STACK_KW, lox_t=LOX_T), pop_lo=pop_lo, pop_hi=pop_hi)
print('AIR demand', {k: round(v) for k, v in dem.items()}, 'co2 all/n-1', co2_all, co2_n1, 'o2 all/n-1', o2_all, o2_n1)
assert co2_n1 >= dem['co2_peak'] and o2_n1 >= dem['o2_peak'], 'air plants undersized'
COMP_IDS = {ci: i + 1 for i, ci in enumerate(sorted(range(len(COMPOUNDS)), key=lambda ci: (-CELLS[COMPOUNDS[ci]['cell']][1], CELLS[COMPOUNDS[ci]['cell']][0], COMPOUNDS[ci]['k0'])))}
compounds = []
for ci, cp in enumerate(COMPOUNDS):
    c = CELLS[cp['cell']]
    compounds.append(dict(id=COMP_IDS[ci], x=c[0], y=c[1], k0=cp['k0'], k1=cp['k1'], type=cp['type'], air=cp.get('air'), landing_deg=round(math.degrees(COMP_LAND[ci])), landing_span=60, verts=[list(hv(c, t)) for t in range(6)],
                          floors=[dict(k=cp['k0'] + i, func=f_, what=w_) for i, (f_, w_) in enumerate(cp['floors'])],
                          entrance=dict(k=cp['entrance'][0], x=cp['entrance'][1][0], y=cp['entrance'][1][1]),
                          back=dict(k=cp['back'][0], x=cp['back'][1][0], y=cp['back'][1][1], to=cp['back'][2]) if cp['back'] else None,
                          roof=cp.get('roof'), beds=sum(beds(n) for n, i_ in COMP_ROOM.items() if i_ == ci), homes=sum(1 for n, i_ in COMP_ROOM.items() if i_ == ci and FUNC[n] == 'living')))
housing = {str(lv): dict(homes=sum(1 for n in ROOMS if n[2] == lv and FUNC[n] == 'living'), dorms=sum(1 for n in ROOMS if n[2] == lv and FUNC[n] == 'dorm'),
                         beds=sum(beds(n) for n in ROOMS if n[2] == lv), people=sum(household(n) for n in ROOMS if n[2] == lv)) for lv in range(KMIN, KMAX + 1)}
alleys = defaultdict(list)
for n in ALLEYS: alleys[str(n[2])].append(list(room_centroid(*n)[:2]))
for p_ in plants: p_['comp'] = COMP_IDS[p_.pop('ci')]
ladders = [dict(x=tri_centroid(ld['cell'], ld['t'])[0], y=tri_centroid(ld['cell'], ld['t'])[1], k0=ld['k0'], k1=ld['k1'], comp=COMP_IDS[ld['comp']] if ld['comp'] is not None else None) for ld in LADDERS]
for o in ALL:
    if o.get('kind') == 'civilian' and o.get('role') == 'asleep (off shift)':
        for m_ in marks:
            if m_['name'] == o.name: m_['role'] = 'asleep'
mapdata = dict(
    levels=list(range(KMIN, KMAX + 1)), storey=SH, A=A, B=B,
    streets={str(k): {rid: pts for rid, pts in v.items()} for k, v in streets.items()},
    plazas=[dict(name=nm, k0=k_, k1=k_, x=sum(CELLS[c][0] for c in cs) / len(cs), y=sum(CELLS[c][1] for c in cs) / len(cs), hexes=len(cs)) for nm, k_, cs in PLAZA_LIST],
    home_zones=[dict(k=k_, zone=i, units=sum(1 for z in HOME_ZONE.values() if z == (k_, i)),
                     x=sum(node_pos(u)[0] for u, z in HOME_ZONE.items() if z == (k_, i)) / max(1, sum(1 for z in HOME_ZONE.values() if z == (k_, i))),
                     y=sum(node_pos(u)[1] for u, z in HOME_ZONE.items() if z == (k_, i)) / max(1, sum(1 for z in HOME_ZONE.values() if z == (k_, i))))
                for k_ in range(KMIN, KMAX + 1) for i in range(2) if (k_, i) in set(HOME_ZONE.values())],
    stairs=[dict(id=STAIR_IDS[c], x=CELLS[c][0], y=CELLS[c][1], k0=STAIR_SPANS[c][0], k1=STAIR_SPANS[c][1], exit=c in EXITS, landing_deg=round(math.degrees(LAND_A[c])), landing_span=90) for c in STAIR_SPANS],
    wells=[dict(id=WELL_IDS[c], x=CELLS[c][0], y=CELLS[c][1]) for c in VOIDS],
    bridges=[dict(k=k, a=list(ma), b=list(mb), well=WELL_IDS[vc]) for vc, d, k, ma, mb in BRIDGES],
    gates=[list(g) for g in GATES], gate_names=[[a, b, n] for a, b, n in GATE_SPANS], platform=list(PLAT), tube_hw=TUBE_HW, tube_len=TY, tube_axis='ns',
    named=[dict(name=nm, k=n[2], x=room_centroid(*n)[0], y=room_centroid(*n)[1]) for n, nm in NAMED.items()],
    bathrooms=WET, basins=BASINS, sinks=SINKS,
    hallways=[dict(k=k_, zone=z_, seams=[[[round(v, 2) for v in a], [round(v, 2) for v in b]] for a, b in l]) for (k_, z_), l in sorted(HALLWAY.items())],
    hallway_doors=HW_DOORS,
    passages=[dict(k=k, pts=[(round(x, 3), round(y, 3)) for x, y in list(g.exterior.coords)[:-1]], holes=[[(round(x, 3), round(y, 3)) for x, y in list(r.coords)[:-1]] for r in g.interiors])
              for k in range(KMIN, KMAX + 1) if PASS.get(lvtag(k)) is not None and not PASS[lvtag(k)].is_empty
              for g in (getattr(PASS[lvtag(k)], 'geoms', None) or [PASS[lvtag(k)]]) if g.geom_type == 'Polygon'],
    passage_doors=PASS_DOORS, passage_width=PASS_W,
    merged=[dict(k=v[2], into=str(v), tiles=len(UNITS[v])) for u, v in MERGED if v in UNITS], streets_kept={str(k): len(v) for k, v in STREET_KEPT.items()},
    hallway_floor=[dict(k=k, pts=[(round(x, 3), round(y, 3)) for x, y in list(g.exterior.coords)[:-1]], holes=[[(round(x, 3), round(y, 3)) for x, y in list(r.coords)[:-1]] for r in g.interiors])
                   for k in range(KMIN, KMAX + 1) if CORR.get(lvtag(k)) is not None and not CORR[lvtag(k)].is_empty
                   for g in (getattr(CORR[lvtag(k)], 'geoms', None) or [CORR[lvtag(k)]]) if g.geom_type == 'Polygon'],
    hall_lobbies=[dict(k=k_, x=round(CELLS[c][0], 2), y=round(CELLS[c][1], 2), r=r_) for (c, k_), r_ in sorted(LOBBY.items())],
    hall_homes=[dict(k=u[2], zone=HOME_ZONE[u][1], x=round(room_centroid(*u)[0], 2), y=round(room_centroid(*u)[1], 2)) for u in sorted(HW_HOMES, key=str) if FUNC.get(u) == 'living'],
    halls=[dict(k=n[2], zone=HALL_ZONE[n][1], x=round(room_centroid(*n)[0], 2), y=round(room_centroid(*n)[1], 2), tiles=len(room_tiles(n))) for n in sorted(HALLS, key=str)],
    home_stairs=[dict(zone=h['zone'], x=round(CELLS[h['cell']][0], 2), y=round(CELLS[h['cell']][1], 2), k0=h['k0'], k1=h['k1'], landing_deg=round(math.degrees(h['A']))) for h in HS],
    bathroom_tiers=dict(BWS='basin + WC + shower', BW='basin + WC', B='hand basin on a wall (not a room)', SINK='utility sink in an open corner (not a bathroom)'),
    dock=dict(x0=DOCK[0], x1=DOCK[1], y0=DOCK[2], y1=DOCK[3], doors=[list(d_) for d_ in DOCK_DOORS],
              warehouses=[dict(x=CELLS[c][0], y=CELLS[c][1]) for c in sorted(WARE_CELLS)], lifts=[dict(x=x_, y=y_, k0=-1, k1=0) for c, x_, y_, u_, l_ in LIFTS]),
    marks=marks, routes=ROUTES, functions=fcount, compounds=compounds, housing=housing, totals=stats, alleys=alleys, ladders=ladders, unreachable=comp_unreach, air=air,
    rooms={str(k): sum(1 for n in ROOMS if n[2] == k) for k in range(KMIN, KMAX + 1)},
    pois=dict(bidder=list(node_pos(BIDDER)), hq=list(node_pos(hq_room)), mainframe=list(node_pos(MAINFRAME)), clinic=list(node_pos(CLINIC)),
              police_desk=list(node_pos(desk)), lookout=[lx, ly, ZF(lk)]))
json.dump(mapdata, open(os.path.join(OUT, 'mapdata.json'), 'w'))
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, 'map01_pocket.blend'))
for o in bpy.data.objects: o.select_set(False)
for o in ALL:
    if o.get('kind') != 'label': o.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, 'map01_pocket.glb'), export_format='GLB', use_selection=True, export_extras=True, export_yup=True)
for o in bpy.data.objects: o.select_set(o in C_LEVEL.objects[:] and o.get('kind') != 'prop')   # the level alone: architecture and colliders, no furniture blocks
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, 'map01_pocket_level.glb'), export_format='GLB', use_selection=True, export_extras=True, export_yup=True)
print('exported')

# every tile of every level, for detail diagrams: (level, cell, tile, kind, unit, use, home zone, people in that home)
_uid = {n: i for i, n in enumerate(ROOMS)}; _tl = []
for cell in CELLS:
    for k in LEVELS_OF[cell]:
        for t in range(6):
            ty = ttype(cell, t, k)
            if ty is None: continue
            n = UNIT_OF.get((cell, t, k)); n = n if n in _uid else None
            _tl.append(dict(k=k, cell=list(cell), t=t, kind=ty, unit=_uid.get(n), use=FUNC.get(n) if n else ty,
                            zone=HOME_ZONE[n][1] if n in HOME_ZONE else HALL_ZONE[n][1] if n in HALL_ZONE else None, people=household(n) if n and FUNC.get(n) == 'living' else 0,
                            pts=[[round(a, 3), round(b, 3)] for a, b in tri_pts(cell, t)]))
json.dump(dict(tiles=_tl, R=R), open(os.path.join(OUT, 'tiles.json'), 'w'))
print('tiles.json', len(_tl))
