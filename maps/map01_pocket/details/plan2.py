import math, sys, importlib, cairocffi as cairo
sys.path.insert(0, '/home/claude/blk/dorm')
M = importlib.import_module(sys.argv[1]); from common import *
S = 62.0; W_, H_ = 1900, 1180; OX, OY = 950, 610
def P(x, y): return (OX + x * S, OY - y * S)
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, W_, H_); c = cairo.Context(surf)
def hexc(h):
    h = h.lstrip('#'); h = ''.join(ch * 2 for ch in h) if len(h) == 3 else h
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
def poly(pts, fill=None, stroke=None, lw=1.5, dash=None, alpha=1.0):
    c.new_path(); c.move_to(*P(*pts[0]))
    for p in pts[1:]: c.line_to(*P(*p))
    c.close_path()
    if fill:
        c.set_source_rgba(*hexc(fill), alpha)
        if stroke: c.fill_preserve()
        else: c.fill()
    if stroke: c.set_source_rgb(*hexc(stroke)); c.set_line_width(lw); c.set_dash(dash or []); c.stroke(); c.set_dash([])
def line(a, b, col='#222', lw=2.0, dash=None):
    c.new_path(); c.move_to(*P(*a)); c.line_to(*P(*b)); c.set_source_rgb(*hexc(col)); c.set_line_width(lw); c.set_dash(dash or []); c.stroke(); c.set_dash([])
def text(s, x, y, size=17, bold=False, col='#222', anchor='l', bg=None):
    c.select_font_face('DejaVu Sans', 0, 1 if bold else 0); c.set_font_size(size)
    X, Y = P(x, y); xb, yb, ew, eh, _, _ = c.text_extents(s)
    if anchor == 'm': X -= ew / 2 + xb
    elif anchor == 'r': X -= ew + xb
    if bg: c.set_source_rgb(*hexc(bg)); c.rectangle(X + xb - 4, Y + yb - 4, ew + 8, eh + 8); c.fill()
    c.set_source_rgb(*hexc(col)); c.move_to(X, Y); c.show_text(s)
c.set_source_rgb(1, 1, 1); c.paint()
for sx in (-1, 1):
    poly([(sx * AP, -9), (sx * (AP + 5.4), -9), (sx * (AP + 5.4), 9), (sx * AP, 9)], fill='#c9c6c0')
    text('STREET', sx * (AP + 2.7), 7.6, 20, True, '#5a5752', 'm')
for t in (0, 1, 3, 4):
    a, b = edge(t); dx, dy = b[0] - a[0], b[1] - a[1]; Lq = math.hypot(dx, dy); nx, ny = -dy / Lq, dx / Lq
    nx, ny = (nx, ny) if (nx * (a[0] + b[0]) + ny * (a[1] + b[1])) > 0 else (-nx, -ny)
    poly([a, b, (b[0] + nx * 1.8, b[1] + ny * 1.8), (a[0] + nx * 1.8, a[1] + ny * 1.8)], fill='#e3e0da')
text('alley', -3.9, 6.55, 16, False, '#6d6a66', 'm'); text('alley', 3.9, 6.55, 16, False, '#6d6a66', 'm')
text('neighbouring building', -3.9, -6.9, 15, False, '#8d8a86', 'm'); text('neighbouring building', 3.9, -6.9, 15, False, '#8d8a86', 'm')
poly(HEX, fill='#e9ddc8')
for t in range(6): line((0, 0), V(t), '#cdbfa6', 1.0, [6, 5])
for k, pts, z0, z1 in M.I:
    if k == 'hood': poly(pts, stroke='#4f5a66', lw=1.5, dash=[7, 4]); continue
    poly(pts, fill=M.COL[k], stroke=None if k in ('kitchen', 'rug', 'wet') else '#333', lw=1.1)
def wall(a, b, th, gaps=(), col='#2d2b28', glass=False, arcs=None):
    L = math.dist(a, b); dx, dy = (b[0] - a[0]) / L, (b[1] - a[1]) / L; nx, ny = -dy * th / 2, dx * th / 2
    cuts = sorted((p * L - w / 2, p * L + w / 2) for p, w in gaps); t = 0.0; segs = []
    for g0, g1 in cuts: segs.append((t, g0)); t = g1
    segs.append((t, L))
    for s0, s1 in segs:
        p0 = (a[0] + dx * s0, a[1] + dy * s0); p1 = (a[0] + dx * s1, a[1] + dy * s1)
        q = [(p0[0] + nx, p0[1] + ny), (p1[0] + nx, p1[1] + ny), (p1[0] - nx, p1[1] - ny), (p0[0] - nx, p0[1] - ny)]
        if glass: poly(q, fill='#9fc7d6', stroke='#2d2b28', lw=1.0)
        else: poly(q, fill=col)
    for p, w in (gaps if arcs is None else arcs):
        hx, hy = a[0] + dx * (p * L - w / 2), a[1] + dy * (p * L - w / 2); cx, cy = P(hx, hy); ang = math.atan2(-dy, dx)
        c.new_path(); c.arc(cx, cy, w * S, ang, ang + math.pi / 2); c.set_source_rgb(*hexc('#777')); c.set_line_width(1.0); c.set_dash([4, 3]); c.stroke(); c.set_dash([])
gaps = {t: [] for t in range(6)}
for d_ in M.DOORS: gaps[d_[0]].append((d_[1], d_[2]))
for t, pos, w in getattr(M, 'WINDOWS', []): gaps[t].append((pos, -w))
for t in range(6): wall(*edge(t), WT, [(p_, w_) for p_, w_ in gaps[t] if w_ > 0] + [(p_, -w_) for p_, w_ in gaps[t] if w_ < 0], arcs=[(p_, w_) for p_, w_ in gaps[t] if w_ > 0])
for t, pos, w in getattr(M, 'WINDOWS', []):          # glazing in the gap
    a, b = edge(t); L_ = math.dist(a, b); dx, dy = (b[0] - a[0]) / L_, (b[1] - a[1]) / L_
    p0 = (a[0] + dx * (pos * L_ - w / 2), a[1] + dy * (pos * L_ - w / 2)); p1 = (a[0] + dx * (pos * L_ + w / 2), a[1] + dy * (pos * L_ + w / 2))
    nx, ny = -dy * 0.05, dx * 0.05
    poly([(p0[0] + nx, p0[1] + ny), (p1[0] + nx, p1[1] + ny), (p1[0] - nx, p1[1] - ny), (p0[0] - nx, p0[1] - ny)], fill='#9fc7d6', stroke='#2d2b28', lw=1.0)
for i, (a, b, th, g) in enumerate(M.WALLS): wall(a, b, th, g, glass=i in getattr(M, 'GLASS', []))
rx, ry = M.RISER; poly([(rx + 0.12 * math.cos(i * math.pi / 3), ry + 0.12 * math.sin(i * math.pi / 3)) for i in range(6)], fill='#4f6d7a')
def callout(xy, txy, s, size=15):
    line(xy, txy, '#555', 1.0); text(s, txy[0] + (0.12 if txy[0] >= xy[0] else -0.12), txy[1] - 0.08, size, False, '#222', 'l' if txy[0] >= xy[0] else 'r', bg='#ffffff')
for xy, txy, s in M.L: callout(xy, txy, s)
for d_ in M.DOORS:
    t, pos, w, lab = d_[:4]; a, b = edge(t); p = (a[0] + (b[0] - a[0]) * pos, a[1] + (b[1] - a[1]) * pos)
    callout(p, (-8.8 if p[0] < 0 else 8.8, d_[4] if len(d_) > 4 else p[1] + (0.9 if t == 2 else 0.5 if pos > 0.5 else -0.4)), lab)
callout(M.RISER, (8.8, getattr(M, 'RISER_LY', M.RISER[1] + 0.4)), 'riser (water, waste, vent)')
for (x, y), a_, b_ in M.ZONES:
    text(a_, x, y, 18, True, '#5a3f6e', 'm'); text(b_, x, y - 0.5, 14, False, '#5a3f6e', 'm')
line((7.6, -6.5), (7.6, 6.5), '#111', 1.5); line((7.4, 6.5), (7.8, 6.5), '#111', 1.5); line((7.4, -6.5), (7.8, -6.5), '#111', 1.5)
text('13.0 m', 7.75, 6.0, 15, True, '#111')
line((-AP, -7.6), (AP, -7.6), '#111', 1.5); line((-AP, -7.4), (-AP, -7.8), '#111', 1.5); line((AP, -7.4), (AP, -7.8), '#111', 1.5)
text('11.26 m across flats', 0, -8.15, 15, True, '#111', 'm')
for i in range(5): poly(box(-11.5 + i, -10.5 + i, -8.6, -8.4), fill='#111' if i % 2 == 0 else '#ffffff', stroke='#111', lw=1)
text('0', -11.5, -8.85, 13, False, '#111', 'm'); text('5 m', -6.5, -8.85, 13, False, '#111', 'm')
text('N', 13.5, 8.3, 24, True, '#111', 'm'); poly([(13.5, 7.9), (13.15, 6.9), (13.85, 6.9)], fill='#111')
surf.write_to_png(f'/home/claude/blk/dorm/plan_{sys.argv[1]}.png'); print('ok')
