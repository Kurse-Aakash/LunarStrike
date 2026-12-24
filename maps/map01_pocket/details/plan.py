import math, sys, cairocffi as cairo
sys.path.insert(0, '/home/claude/blk/dorm')
from dorm_layout import *
STAIR = 'stair' in sys.argv
S = 62.0; W_, H_ = 1900, 1180; OX, OY = 950, 610          # px per metre; canvas; hexagon centre on the canvas
def P(x, y): return (OX + x * S, OY - y * S)
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, W_, H_); c = cairo.Context(surf)
def hexc(h):
    h = h.lstrip('#'); h = ''.join(ch * 2 for ch in h) if len(h) == 3 else h
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
def poly(pts, fill=None, stroke=None, lw=1.5, dash=None):
    c.new_path(); c.move_to(*P(*pts[0]))
    for p in pts[1:]: c.line_to(*P(*p))
    c.close_path()
    if fill: c.set_source_rgb(*hexc(fill)); c.fill_preserve() if stroke else c.fill()
    if stroke:
        c.set_source_rgb(*hexc(stroke)); c.set_line_width(lw); c.set_dash(dash or []); c.stroke(); c.set_dash([])
def line(a, b, col='#222', lw=2.0, dash=None):
    c.new_path(); c.move_to(*P(*a)); c.line_to(*P(*b)); c.set_source_rgb(*hexc(col)); c.set_line_width(lw); c.set_dash(dash or []); c.stroke(); c.set_dash([])
def text(s, x, y, size=17, bold=False, col='#222', anchor='l', px=False, bg=None):
    c.select_font_face('DejaVu Sans', 0, 1 if bold else 0); c.set_font_size(size)
    X, Y = (x, y) if px else P(x, y); xb, yb, ew, eh, _, _ = c.text_extents(s)
    if anchor == 'm': X -= ew / 2 + xb
    elif anchor == 'r': X -= ew + xb
    if bg:
        c.set_source_rgb(*hexc(bg)); c.rectangle(X + xb - 4, Y + yb - 4, ew + 8, eh + 8); c.fill()
    c.set_source_rgb(*hexc(col)); c.move_to(X, Y); c.show_text(s)
c.set_source_rgb(1, 1, 1); c.paint()
# context: streets west and east, alleys north and south
ap = R * math.sqrt(3) / 2
for sx in (-1, 1):
    poly([(sx * ap, -9), (sx * (ap + 5.4), -9), (sx * (ap + 5.4), 9), (sx * ap, 9)], fill='#c9c6c0')
    text('STREET', sx * (ap + 2.7), 7.6, 20, True, '#5a5752', 'm')
for a, b in ((V(1), V(2)), (V(0), V(1)), (V(3), V(4)), (V(4), V(5))):
    dx, dy = b[0] - a[0], b[1] - a[1]; L = math.hypot(dx, dy); nx, ny = -dy / L, dx / L
    o = 1.0 if (a[1] + b[1]) > 0 else -1.0
    nx, ny = (nx, ny) if (nx * (a[0] + b[0]) + ny * (a[1] + b[1])) > 0 else (-nx, -ny)
    poly([a, b, (b[0] + nx * 1.8, b[1] + ny * 1.8), (a[0] + nx * 1.8, a[1] + ny * 1.8)], fill='#e3e0da')
text('alley', -3.9, 6.55, 16, False, '#6d6a66', 'm'); text('alley', 3.9, 6.55, 16, False, '#6d6a66', 'm')
text('neighbouring building', -3.9, -6.9, 15, False, '#8d8a86', 'm'); text('neighbouring building', 3.9, -6.9, 15, False, '#8d8a86', 'm')
# floor and the faint tile grid
poly(HEX, fill='#e9ddc8')
for t in range(6): line((0, 0), V(t), '#cdbfa6', 1.0, [6, 5])
# furniture
for side, k, pts, z0, z1, lab in items(STAIR):
    poly(pts, fill=COL[k], stroke='#333' if k not in ('curtain',) else None, lw=1.2)
if STAIR:
    for k, pts, z0, z1, lab in core_items():
        poly(pts, fill=COL[k], stroke='#5a3d12' if k.startswith('tread') else '#333', lw=1.0)
    # the cut line and the walking direction arrows
    line((CORE[0] + 0.05, 2.6), (-0.05, 2.9), '#111', 1.5, [8, 4])
    for xa, ya, yb in ((-0.55, 1.4, 3.5), (0.55, 3.5, 1.4)):
        line((xa, ya), (xa, yb), '#111', 1.5); poly([(xa, yb + (0.25 if yb < ya else -0.25) * -1), (xa - 0.15, yb - (0.25 if yb > ya else -0.25)), (xa + 0.15, yb - (0.25 if yb > ya else -0.25))], fill='#111')
    text('UP', -0.55, 1.0, 13, True, '#111', 'm')
# walls with door gaps
def wall(a, b, th, gaps=(), col='#2d2b28'):
    L = math.dist(a, b); dx, dy = (b[0] - a[0]) / L, (b[1] - a[1]) / L; nx, ny = -dy * th / 2, dx * th / 2
    cuts = sorted((p * L - w / 2, p * L + w / 2) for p, w in gaps); t = 0.0; segs = []
    for g0, g1 in cuts: segs.append((t, g0)); t = g1
    segs.append((t, L))
    for s0, s1 in segs:
        p0 = (a[0] + dx * s0, a[1] + dy * s0); p1 = (a[0] + dx * s1, a[1] + dy * s1)
        poly([(p0[0] + nx, p0[1] + ny), (p1[0] + nx, p1[1] + ny), (p1[0] - nx, p1[1] - ny), (p0[0] - nx, p0[1] - ny)], fill=col)
    for p, w in gaps:      # door swing
        hx, hy = a[0] + dx * (p * L - w / 2), a[1] + dy * (p * L - w / 2)
        c.new_path(); cx, cy = P(hx, hy); ang = math.atan2(-dy, dx)
        inward = -1 if (nx * -hx + ny * -hy) < 0 else 1
        c.arc_negative(cx, cy, w * S, ang, ang - inward * math.pi / 2) if inward > 0 else c.arc(cx, cy, w * S, ang, ang + math.pi / 2)
        c.set_source_rgb(*hexc('#777')); c.set_line_width(1.0); c.set_dash([4, 3]); c.stroke(); c.set_dash([])
doors = {}
for a, b, pos, w, lab in DOORS_W:
    doors.setdefault((a, b), []).append((pos, w)); doors.setdefault(((-b[0], b[1]), (-a[0], a[1])), []).append((1 - pos, w))
for t in range(6):
    a, b = V(t), V(t + 1); g = doors.get((a, b)) or [(1 - p, w) for p, w in doors.get((b, a), [])]
    wall(a, b, WT, g)
if STAIR:
    wall(V(4), (0, CORE[2]), IW); wall((0, CORE[3]), V(1), IW)
    for a_, b_, th_, g_ in CORE_WALLS: wall(a_, b_, th_, g_)
else:
    wall(V(4), V(1), IW)                               # the party wall between the two units
a, b, pos, w = DOOR_WET
wall(a, b, IW, [(pos, w)]); wall((-a[0], a[1]), (-b[0], b[1]), IW, [(pos, w)])
poly([(0.12 * math.cos(i * math.pi / 3), -0.25 + 0.12 * math.sin(i * math.pi / 3)) for i in range(6)], fill=COL['riser'])
# labels with leaders
def callout(xy, txy, s, size=15):
    line(xy, txy, '#555', 1.0); text(s, txy[0] + (0.12 if txy[0] >= xy[0] else -0.12), txy[1] - 0.08, size, False, '#222', 'l' if txy[0] >= xy[0] else 'r', bg='#ffffff')
callout((-4.2, -3.9), (-8.6, -5.6), 'double bunk: 2 beds, drawers under')
callout((-2.3, -4.8), (-8.6, -6.6), 'privacy curtains')
callout((-1.3, -1.9), (-8.6, -1.6), 'wet corner: WC, basin, shower')
callout((-0.3, -4.6), (-8.6, -7.6), '4 lockers')
if STAIR:
    callout((-5.2, -1.3), (-8.6, -2.6), 'kitchenette: sink, hotplate')
    callout((-5.2, 0.0), (-8.6, 0.6), 'fridge')
    callout((-2.9, 2.9), (-8.6, 4.4), 'table for four')
else:
    callout((-0.35, 1.3), (-8.6, 0.6), 'kitchenette: sink, hotplate')
    callout((-0.35, 2.7), (-8.6, 1.6), 'fridge')
    callout((-2.4, 2.9), (-8.6, 4.4), 'table for four')
callout((-5.3, 2.7), (-8.6, 3.4), 'coats and boots')
callout((-5.63, 1.3), (-8.6, -0.4), 'front door (street)')
callout((-4.1, 3.9), (-8.6, 6.6), 'shared computer')
callout((-2.815, 4.875), (-8.6, 5.6), 'side door (alley)')
callout((0.0, -0.25), (8.6, -0.25), 'shared riser (waste, water, vent)')
if STAIR:
    callout((0.0, 5.6), (8.6, 5.6), 'party wall between the two units')
    callout((0.6, 4.3), (8.6, 4.6), 'half landing, +1.75 m')
    callout((0.6, 2.4), (8.6, 3.5), 'flight up to the next floor (east side)')
    callout((-0.6, 2.4), (8.6, 2.5), 'flight up from this floor (west side)')
    callout((0.6, 0.7), (8.6, 1.5), 'vestibule: a door into each unit')
    callout((-1.1, 0.66), (-8.6, 1.9), 'door to the stair')
else:
    callout((0.0, 3.8), (8.6, 3.8), 'party wall between the two units')
callout((1.3, -2.25), (8.6, -1.4), 'bathroom doors, back to back')
# dimensions
line((7.6, -6.5), (7.6, 6.5), '#111', 1.5); line((7.4, 6.5), (7.8, 6.5), '#111', 1.5); line((7.4, -6.5), (7.8, -6.5), '#111', 1.5)
text('13.0 m across corners', 7.75, -5.4, 15, True, '#111')
line((-ap, -7.6), (ap, -7.6), '#111', 1.5); line((-ap, -7.4), (-ap, -7.8), '#111', 1.5); line((ap, -7.4), (ap, -7.8), '#111', 1.5)
text('11.26 m across flats', 0, -8.15, 15, True, '#111', 'm')
text('WEST UNIT', -2.9, 0.1, 18, True, '#5a3f6e', 'm'); text('4 beds · 591 sq ft', -2.9, -0.45, 14, False, '#5a3f6e', 'm')
text('EAST UNIT', 2.9, 0.1, 18, True, '#5a3f6e', 'm'); text('4 beds · 591 sq ft', 2.9, -0.45, 14, False, '#5a3f6e', 'm')
# scale bar and north
for i in range(5):
    poly(box(-11.5 + i, -10.5 + i, -8.6, -8.4), fill='#111' if i % 2 == 0 else '#ffffff', stroke='#111', lw=1)
text('0', -11.5, -8.85, 13, False, '#111', 'm'); text('5 m', -6.5, -8.85, 13, False, '#111', 'm')
text('N', 13.5, 8.3, 24, True, '#111', 'm'); poly([(13.5, 7.9), (13.15, 6.9), (13.85, 6.9)], fill='#111')
surf.write_to_png('/home/claude/blk/dorm/plan_stair.png' if STAIR else '/home/claude/blk/dorm/plan.png'); print('ok')
