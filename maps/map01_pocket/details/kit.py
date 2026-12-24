"""Drawing kit for the hexagon catalog sheets: a Panel draws one hexagon floor plan at its own place on a cairo surface,
optionally rotated about the hexagon centre (so a design drawn with its stair core to the north can be turned)."""
import math, cairocffi as cairo
from common import *
def hexc(h):
    h = h.lstrip('#'); h = ''.join(ch * 2 for ch in h) if len(h) == 3 else h
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
C = dict(floor='#e9ddc8', street='#c9c6c0', alley='#e3e0da', wet='#9ec9cf', wall='#2d2b28', glass='#9fc7d6', core='#d9d4c7',
         tread='#e39a3b', tread2='#c77a2a', land='#c77a2a', riser='#4f6d7a', table='#b07a4e', chair='#6f4a30', counter='#8a5a3c',
         bed='#d9d2e6', bunk='#7d6a8a', sofa='#7d8a6a', desk='#c8b28e', shelf='#8d8a86', steel='#aeb7bf', machine='#4f5a66',
         fridge='#c9cfd4', cooler='#c3d3dc', rack='#6f7a86', crate='#a07a4a', locker='#5d6f7f', wc='#f4f4f4', shower='#bfe3ea',
         kitchen='#d7dde0', bar='#6b4226', felt='#3f7a52', medbed='#e9eef2', lift='#3f4a52', unitA='#efe3cc', unitB='#e3ead6',
         street_unit='#c9c6c0', spiral='#e39a3b', void='#4c4a46', ward='#dfe8ee', rug='#d6cbb5', plant='#5f7d4f')
class Panel:
    def __init__(self, ctx, ox, oy, S, rot=0.0):
        self.c, self.ox, self.oy, self.S, self.rot, self.mx = ctx, ox, oy, S, math.radians(rot), 1
    def R(self, p):
        x, y = p; x *= self.mx; c, s = math.cos(self.rot), math.sin(self.rot); return (x * c - y * s, x * s + y * c)
    def P(self, p):
        x, y = self.R(p); return (self.ox + x * self.S, self.oy - y * self.S)
    def poly(self, pts, fill=None, stroke=None, lw=1.0, dash=None, raw=False):
        c = self.c; c.new_path(); f = (lambda q: (self.ox + q[0] * self.S, self.oy - q[1] * self.S)) if raw else self.P
        c.move_to(*f(pts[0]))
        for q in pts[1:]: c.line_to(*f(q))
        c.close_path()
        if fill:
            c.set_source_rgb(*hexc(C.get(fill, fill)))
            if stroke: c.fill_preserve()
            else: c.fill()
        if stroke: c.set_source_rgb(*hexc(stroke)); c.set_line_width(lw); c.set_dash(dash or []); c.stroke(); c.set_dash([])
    def line(self, a, b, col='#222', lw=1.5, dash=None):
        c = self.c; c.new_path(); c.move_to(*self.P(a)); c.line_to(*self.P(b)); c.set_source_rgb(*hexc(col)); c.set_line_width(lw); c.set_dash(dash or []); c.stroke(); c.set_dash([])
    def text(self, s, p, size=13, bold=False, col='#222', anchor='m', bg=None, upright=True):
        c = self.c; c.select_font_face('DejaVu Sans', 0, 1 if bold else 0); c.set_font_size(size)
        X, Y = self.P(p); xb, yb, ew, eh, _, _ = c.text_extents(s)
        X -= (ew / 2 + xb) if anchor == 'm' else (ew + xb) if anchor == 'r' else 0; Y -= (eh / 2 + yb) if anchor == 'm' else 0
        if bg: c.set_source_rgb(*hexc(bg)); c.rectangle(X + xb - 3, Y + yb - 3, ew + 6, eh + 6); c.fill()
        c.set_source_rgb(*hexc(col)); c.move_to(X, Y); c.show_text(s)
    def wall(self, a, b, th, gaps=(), col='#2d2b28', glass=False, arcs=True):
        L = math.dist(a, b); dx, dy = (b[0] - a[0]) / L, (b[1] - a[1]) / L; nx, ny = -dy * th / 2, dx * th / 2
        cuts = sorted((p * L - w / 2, p * L + w / 2) for p, w in gaps); t = 0.0; segs = []
        for g0, g1 in cuts: segs.append((t, g0)); t = g1
        segs.append((t, L))
        for s0, s1 in segs:
            if s1 - s0 < 0.01: continue
            p0 = (a[0] + dx * s0, a[1] + dy * s0); p1 = (a[0] + dx * s1, a[1] + dy * s1)
            q = [(p0[0] + nx, p0[1] + ny), (p1[0] + nx, p1[1] + ny), (p1[0] - nx, p1[1] - ny), (p0[0] - nx, p0[1] - ny)]
            self.poly(q, fill='glass' if glass else col, stroke='#2d2b28' if glass else None, lw=0.8)
        if arcs:
            for p, w in gaps:
                h = (a[0] + dx * (p * L - w / 2), a[1] + dy * (p * L - w / 2)); e = (a[0] + dx * (p * L + w / 2), a[1] + dy * (p * L + w / 2))
                self.line(h, e, '#999', 0.8, [3, 3])
    # ---- furniture
    def box(self, x0, x1, y0, y1, k, stroke='#333'): self.poly(box(x0, x1, y0, y1), fill=k, stroke=stroke, lw=0.8)
    def rect(self, cx, cy, w, h, k, ang=0.0): self.poly(rect(cx, cy, w, h, ang), fill=k, stroke='#333', lw=0.8)
    def table4(self, cx, cy, sq=False):
        w = 0.9 if sq else 1.2; self.box(cx - w / 2, cx + w / 2, cy - 0.4 - (0.05 if sq else 0), cy + 0.4 + (0.05 if sq else 0), 'felt' if sq else 'table')
        for dx, dy in (((-0.3, -0.62), (0.3, -0.62), (-0.3, 0.62), (0.3, 0.62)) if not sq else ((0, -0.7), (0, 0.7), (-0.7, 0), (0.7, 0))):
            self.rect(cx + dx, cy + dy, 0.38, 0.38, 'chair')
    def table2(self, cx, cy):
        self.box(cx - 0.35, cx + 0.35, cy - 0.35, cy + 0.35, 'table')
        for dy in (-0.55, 0.55): self.rect(cx, cy + dy, 0.38, 0.38, 'chair')
    def on_wall(self, t, s0, s1, depth, k, gap=0.05): self.poly(on_wall(t, s0, s1, depth, gap), fill=k, stroke='#333', lw=0.8)
# ---- standard pieces, drawn with the core on the north spoke
CORE = (-1.1, 1.1, 0.2, 4.85)
def hex_floor(p, fill='floor'): p.poly(HEX, fill=fill)
def grid(p):
    for t in range(6): p.line((0, 0), V(t), '#cdbfa6', 0.7, [4, 4])
def outer_walls(p, doors=(), windows=(), skip=()):
    g = {t: [] for t in range(6)}; w = {t: [] for t in range(6)}
    for t, pos, wd in doors: g[t].append((pos, wd))
    for t, pos, wd in windows: w[t].append((pos, wd))
    for t in range(6):
        if t in skip: continue
        a, b = edge(t); p.wall(a, b, WT, g[t] + w[t], arcs=False)
        for pos, wd in w[t]:
            L_ = R; dx, dy = (b[0] - a[0]) / L_, (b[1] - a[1]) / L_; nx, ny = -dy * 0.05, dx * 0.05
            p0 = (a[0] + dx * (pos * L_ - wd / 2), a[1] + dy * (pos * L_ - wd / 2)); p1 = (a[0] + dx * (pos * L_ + wd / 2), a[1] + dy * (pos * L_ + wd / 2))
            p.poly([(p0[0] + nx, p0[1] + ny), (p1[0] + nx, p1[1] + ny), (p1[0] - nx, p1[1] - ny), (p0[0] - nx, p0[1] - ny)], fill='glass', stroke='#2d2b28', lw=0.6)
def door_marks(p, doors):
    for t, pos, wd in doors:
        a, b = edge(t); m = (a[0] + (b[0] - a[0]) * pos, a[1] + (b[1] - a[1]) * pos); n = (m[0] * 1.12, m[1] * 1.12)
        p.poly([(m[0] * 1.03, m[1] * 1.03), (n[0] - m[1] * 0.04, n[1] + m[0] * 0.04), (n[0] + m[1] * 0.04, n[1] - m[0] * 0.04)], fill='#1d6e3a')
def core(p, doors='both', up=True, label=True, rot=0.0, shift=0.0, dx=0.0):
    p.rot += math.radians(rot); R0 = p.R
    if shift or dx:
        p.R = lambda q, R0=R0: (lambda r: (r[0] + dx * p.mx, r[1]))(R0((q[0], q[1] + shift)))
    try: _core(p, doors, up, label)
    finally: p.rot -= math.radians(rot); p.R = R0
def _core(p, doors='both', up=True, label=True):
    """The switchback stair core on the north spoke: vestibule at the centre end, a flight up on the west side to the half
    landing, a flight up on the east side to the next floor."""
    x0, x1, y0, y1 = CORE
    p.box(x0, x1, y0, 1.2, 'core', None)
    go = (3.75 - 1.2) / 10
    for i in range(10): p.box(x0 + 0.05, -0.05, 1.2 + go * i, 1.2 + go * (i + 1), 'tread', '#7a4a10')
    if up:
        for i in range(10): p.box(0.05, x1 - 0.05, 3.75 - go * (i + 1), 3.75 - go * i, 'tread2', '#7a4a10')
    else: p.box(0.05, x1 - 0.05, 1.2, 3.75, 'core', None)
    p.box(x0 + 0.05, x1 - 0.05, 3.75, y1, 'land', '#7a4a10')
    p.line((-0.55, 1.4), (-0.55, 3.3), '#111', 1.2); p.poly([(-0.55, 3.55), (-0.7, 3.25), (-0.4, 3.25)], fill='#111')
    gw = [(0.1, 0.85)]; ds = doors.split('+')
    p.wall((x0, y0), (x0, y1), 0.15, gw if ('both' in ds or 'west' in ds) else [])
    p.wall((x1, y0), (x1, y1), 0.15, gw if ('both' in ds or 'east' in ds) else [])
    p.wall((x0, y1), (x1, y1), 0.15); p.wall((x0, y0), (x1, y0), 0.15, [(0.5, 0.9)] if 'south' in ds else [])
    if label: p.text('UP', (-0.55, 0.72), 10, True)
def wet(p, side, fixtures='wc+shower', door=True):
    sx = -1 if side == 'W' else 1
    tri = [(0.0, 0.0), (sx * 2.598, -1.5), (0.0, -3.0)]; p.poly(tri, fill='wet')
    if 'shower' in fixtures: p.box(min(0, sx * 0.8), max(0, sx * 0.8), -2.0, -1.15, 'shower')
    if 'wc' in fixtures: p.box(min(0, sx * 0.42), max(0, sx * 0.42), -1.0, -0.45, 'wc')
    if 'sink' in fixtures: p.box(min(0, sx * 0.9), max(0, sx * 0.9), -2.1, -1.2, 'steel')
    p.wall((sx * 2.598, -1.5), (0.0, -3.0), IW, [(0.5, 0.75)] if door else [])
def riser(p, at=(0.0, -0.25)): p.poly([(at[0] + 0.12 * math.cos(i * math.pi / 3), at[1] + 0.12 * math.sin(i * math.pi / 3)) for i in range(6)], fill='riser')
def party(p, north=True, south=True):
    if south: p.wall((0, -3.0), (0, -6.5), IW)
    if north: p.wall((0, CORE[3]), (0, 6.5), IW)
    p.wall((0, 0), (0, -3.0), IW)
