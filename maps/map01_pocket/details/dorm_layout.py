"""A dorm hexagon: two 3-tile dorm units (591 sq ft each), four beds apiece, mirrored across the party wall.
Coordinates in metres, hexagon centre at (0, 0), pointy-top as in the map generator (north is +y)."""
import math
R = 6.5
def V(t): a = math.radians(30 + 60 * t); return (R * math.cos(a), R * math.sin(a))
HEX = [V(t) for t in range(6)]
def rect(cx, cy, w, h, ang=0.0):
    c, s = math.cos(math.radians(ang)), math.sin(math.radians(ang))
    return [(cx + x * c - y * s, cy + x * s + y * c) for x, y in ((-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2))]
def box(x0, x1, y0, y1): return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
def mirror(poly): return [(-x, y) for x, y in poly][::-1]

COL = dict(pcdesk='#c8b28e', screen='#1f2a33', floor='#e9ddc8', wet='#9ec9cf', bunk='#7d6a8a', mattress='#d9d2e6', locker='#5d6f7f', counter='#8a5a3c', fridge='#c9cfd4',
           table='#b07a4e', stool='#6f4a30', wc='#f4f4f4', shower='#bfe3ea', basin='#f4f4f4', riser='#4f6d7a', rack='#6f7a86', curtain='#a58fb8')

def west_unit(stair=False):
    """Items of the west unit: (kind, polygon, z0, z1, label or None). With stair=True the hexagon has a stair core on the
    party wall north of the bathrooms, so the kitchenette moves to the street wall and the table steps west."""
    it = []
    sw0, sw1 = V(3), V(4)                                  # the south-west wall, bunks along it
    d = ((sw1[0] - sw0[0]) / R, (sw1[1] - sw0[1]) / R); n = (-d[1], d[0])     # along the wall, and inward
    def along(s, off): return (sw0[0] + d[0] * s + n[0] * off, sw0[1] + d[1] * s + n[1] * off)
    ang = math.degrees(math.atan2(d[1], d[0]))
    for i, (s0, s1) in enumerate(((0.35, 2.35), (2.6, 4.6))):
        cx, cy = along((s0 + s1) / 2, 0.5)
        it.append(('bunk', rect(cx, cy, 2.0, 0.9, ang), 0.0, 1.75, 'double bunk, 2 beds' if i == 0 else None))
        cx2, cy2 = along((s0 + s1) / 2, 0.5)
        it.append(('mattress', rect(cx2, cy2, 1.9, 0.8, ang), 1.75, 1.85, None))
        cx3, cy3 = along((s0 + s1) / 2, 1.0)
        it.append(('curtain', rect(cx3, cy3, 2.0, 0.06, ang), 0.2, 1.9, 'privacy curtains' if i == 1 else None))
    # wet corner: the 3 m triangle at the centre of the hexagon, cut off by a wall with a door
    it.append(('wet', [(0.0, 0.0), (-2.598, -1.5), (0.0, -3.0)], 0.0, 0.03, 'wet corner: WC, basin, shower (3.9 m², 42 sq ft)'))
    it.append(('shower', box(-0.8, -0.02, -2.0, -1.15), 0.0, 0.08, None))
    it.append(('wc', box(-0.42, -0.02, -1.0, -0.45), 0.0, 0.45, None))
    it.append(('basin', rect(-1.78, -1.5, 0.45, 0.35, -30), 0.75, 0.9, None))
    # lockers along the party wall, south of the wet corner
    for j in range(4):
        y0 = -5.05 + 0.5 * j
        it.append(('locker', box(-0.55, -0.05, y0 + 0.02, y0 + 0.48), 0.0, 1.9, 'four lockers' if j == 0 else None))
    if not stair:
        # kitchenette along the party wall, north of the wet corner
        it.append(('counter', box(-0.65, -0.05, 0.3, 2.3), 0.0, 0.9, 'kitchenette: sink, hotplate'))
        it.append(('fridge', box(-0.65, -0.05, 2.4, 3.0), 0.0, 1.4, None))
        tx = -2.4
    else:
        # kitchenette along the street wall, south of the front door
        it.append(('counter', box(-5.5, -4.9, -2.15, -0.45), 0.0, 0.9, 'kitchenette: sink, hotplate'))
        it.append(('fridge', box(-5.5, -4.9, -0.35, 0.25), 0.0, 1.4, None))
        tx = -2.9
    # table and stools in the common room, coat rack by the front door
    it.append(('table', box(tx - 0.6, tx + 0.6, 2.5, 3.25), 0.0, 0.75, 'table for four'))
    for sx, sy in ((tx - 0.9, 2.88), (tx + 0.9, 2.88), (tx, 2.2), (tx, 3.55)):
        it.append(('stool', rect(sx, sy, 0.36, 0.36), 0.0, 0.45, None))
    it.append(('rack', box(-5.5, -5.15, 2.35, 3.0), 0.0, 1.7, 'coats and boots'))
    # a shared computer on the alley wall (the north-west wall), clear of the side door
    it.append(('pcdesk', rect(-4.025, 3.77, 1.1, 0.6, 30), 0.0, 0.75, 'shared computer'))
    it.append(('screen', rect(-4.14, 3.97, 0.5, 0.08, 30), 0.75, 1.15, None))
    it.append(('stool', rect(-3.775, 3.34, 0.4, 0.4, 30), 0.0, 0.45, None))
    return it
WALL_H, WT, IW = 3.15, 0.25, 0.12
# doors: (wall from, wall to, position along the wall 0..1, width, label)
DOORS_W = [(V(2), V(3), 0.30, 1.0, 'front door (street)'), (V(1), V(2), 0.5, 1.0, 'side door (alley)')]
DOOR_WET = ((-2.598, -1.5), (0.0, -3.0), 0.5, 0.75)
# the stair core (stair configuration): a switchback stair on the party wall, north of the bathrooms, shared by both units.
# A vestibule at floor level opens into each unit; flight 1 climbs north on the west side to a half landing, flight 2
# climbs south on the east side to the next floor's vestibule. 20 risers of 175 mm a storey, 250 mm goings, 1.0 m flights.
CORE = (-1.1, 1.1, 0.2, 4.85)                 # x0, x1, y0, y1
VEST = (0.2, 1.2)                             # the vestibule, y0..y1
LAND = (3.75, 4.85)                           # the half landing, y0..y1
SH, NR = 3.5, 20
def core_items():
    x0, x1, y0, y1 = CORE; it = []
    it.append(('vest', box(x0, x1, VEST[0], VEST[1]), 0.0, 0.03, 'stair vestibule'))
    rh = SH / NR; go = (LAND[0] - VEST[1]) / (NR // 2)
    for i in range(NR // 2):          # flight 1: west half, up northwards
        ya = VEST[1] + go * i
        it.append(('tread', box(x0 + 0.05, -0.05, ya, ya + go + 0.02), rh * i, rh * (i + 1), 'flight up (10 risers)' if i == 4 else None))
    it.append(('landing', box(x0 + 0.05, x1 - 0.05, LAND[0], LAND[1]), SH / 2 - 0.15, SH / 2, 'half landing (+1.75 m)'))
    for i in range(NR // 2):          # flight 2: east half, up southwards from the landing
        ya = LAND[0] - go * (i + 1)
        it.append(('tread2', box(0.05, x1 - 0.05, ya - 0.02, ya + go), SH / 2 + rh * i, SH / 2 + rh * (i + 1), 'flight up to the next floor' if i == 4 else None))
    it.append(('newel', box(-0.05, 0.05, VEST[1], LAND[0]), 0.0, SH, None))
    return it
# core walls: (from, to, thickness, door gaps [(position 0..1, width)])
CORE_WALLS = [((CORE[0], CORE[2]), (CORE[0], CORE[3]), 0.15, [(0.1, 0.85)]), ((CORE[1], CORE[2]), (CORE[1], CORE[3]), 0.15, [(0.1, 0.85)]),
              ((CORE[0], CORE[3]), (CORE[1], CORE[3]), 0.15, []), ((CORE[0], CORE[2]), (CORE[1], CORE[2]), 0.15, [])]
COL.update(vest='#d9d4c7', tread='#e39a3b', tread2='#c77a2a', landing='#c77a2a', newel='#56534e')
def items(stair=False):
    out = []
    for k, poly, z0, z1, lab in west_unit(stair):
        out.append(('W', k, poly, z0, z1, lab))
        out.append(('E', k, mirror(poly), z0, z1, None))
    return out
