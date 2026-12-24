"""Shared geometry for the hexagon detail sheets (metres; hexagon centre at 0,0; north +y; pointy-top like the map)."""
import math
R = 6.5; AP = R * math.sqrt(3) / 2
def V(t): a = math.radians(30 + 60 * (t % 6)); return (R * math.cos(a), R * math.sin(a))
HEX = [V(t) for t in range(6)]
# outer walls by edge: 0 NE (V0-V1), 1 NW (V1-V2), 2 W (V2-V3), 3 SW (V3-V4), 4 SE (V4-V5), 5 E (V5-V0)
def edge(t): return V(t), V(t + 1)
def rect(cx, cy, w, h, ang=0.0):
    c, s = math.cos(math.radians(ang)), math.sin(math.radians(ang))
    return [(cx + x * c - y * s, cy + x * s + y * c) for x, y in ((-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2))]
def box(x0, x1, y0, y1): return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
def along_wall(t, s, off):
    """A point s metres along outer edge t from its first corner, off metres in from the wall."""
    a, b = edge(t); d = ((b[0] - a[0]) / R, (b[1] - a[1]) / R); n = (-d[1], d[0])
    return (a[0] + d[0] * s + n[0] * off, a[1] + d[1] * s + n[1] * off), math.degrees(math.atan2(d[1], d[0]))
def on_wall(t, s0, s1, depth, gap=0.05):
    """A rectangle against outer edge t, from s0 to s1 along it, depth metres deep."""
    (cx, cy), ang = along_wall(t, (s0 + s1) / 2, gap + depth / 2); return rect(cx, cy, s1 - s0, depth, ang)
def wall_y(t, y):
    """x where outer edge t crosses the line y (for checking fits)."""
    a, b = edge(t); return a[0] + (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1])
WT, IW, SH = 0.25, 0.12, 3.5
BASECOL = dict(floor='#e9ddc8', wet='#9ec9cf', wc='#f4f4f4', shower='#bfe3ea', basin='#f4f4f4', riser='#4f6d7a',
               table='#b07a4e', chair='#6f4a30', stool='#6f4a30', counter='#8a5a3c', fridge='#c9cfd4', rack='#6f7a86')
