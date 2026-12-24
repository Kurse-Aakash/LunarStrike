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

COL = dict(floor='#e9ddc8', wet='#9ec9cf', bunk='#7d6a8a', mattress='#d9d2e6', locker='#5d6f7f', counter='#8a5a3c', fridge='#c9cfd4',
           table='#b07a4e', stool='#6f4a30', wc='#f4f4f4', shower='#bfe3ea', basin='#f4f4f4', riser='#4f6d7a', rack='#6f7a86', curtain='#a58fb8')

def west_unit():
    """Items of the west unit: (kind, polygon, z0, z1, label or None)."""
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
    # kitchenette along the party wall, north of the wet corner
    it.append(('counter', box(-0.65, -0.05, 0.3, 2.3), 0.0, 0.9, 'kitchenette: sink, hotplate'))
    it.append(('fridge', box(-0.65, -0.05, 2.4, 3.0), 0.0, 1.4, None))
    # table and stools in the common room, coat rack by the front door
    it.append(('table', box(-3.0, -1.8, 2.5, 3.25), 0.0, 0.75, 'table for four'))
    for sx, sy in ((-3.3, 2.88), (-1.5, 2.88), (-2.4, 2.2), (-2.4, 3.55)):
        it.append(('stool', rect(sx, sy, 0.36, 0.36), 0.0, 0.45, None))
    it.append(('rack', box(-5.5, -5.15, 2.35, 3.0), 0.0, 1.7, 'coats and boots'))
    return it
WALL_H, WT, IW = 3.15, 0.25, 0.12
# doors: (wall from, wall to, position along the wall 0..1, width, label)
DOORS_W = [(V(2), V(3), 0.30, 1.0, 'front door (street)'), (V(1), V(2), 0.5, 1.0, 'side door (alley)')]
DOOR_WET = ((-2.598, -1.5), (0.0, -3.0), 0.5, 0.75)
def items():
    out = []
    for k, poly, z0, z1, lab in west_unit():
        out.append(('W', k, poly, z0, z1, lab))
        out.append(('E', k, mirror(poly), z0, z1, None))
    return out
