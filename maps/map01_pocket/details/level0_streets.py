"""Level 0 before and after: streets and alleys (grey) against buildings, then the same floor with only the avenues open-air
and the indoor public passages (brown) reaching the buildings that lost their street."""
import sys, json, math, subprocess
import cairocffi as cairo
from shapely.geometry import Polygon

BEFORE = json.loads(subprocess.check_output(['git', '-C', '/home/claude/lunarstrike', 'show', 'd85c0a0:maps/map01_pocket/tiles.json']))['tiles']
AFTER = json.load(open('/home/claude/blk/pocket/out3/tiles.json'))['tiles']
MD = json.load(open('/home/claude/blk/pocket/out3/mapdata.json'))
OUT = sys.argv[1] if len(sys.argv) > 1 else '/home/claude/blk/level 0 streets before and after.png'
K = 0
def hexc(h): return tuple(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))
COL = {'road': '#a7a29a', 'plaza': '#c7c0b1', 'alley': '#7b6a55', 'living': '#e2d3b8', 'hall': '#c9b48f', 'dorm': '#d4a5c9', 'warehouse': '#a9746e'}
B = [t for t in BEFORE if t['k'] == K]; A = [t for t in AFTER if t['k'] == K]
xs = [p[0] for t in A + B for p in t['pts']]; ys = [p[1] for t in A + B for p in t['pts']]
X0, X1, Y0, Y1 = min(xs) - 2, max(xs) + 2, min(ys) - 2, max(ys) + 2
S = 11.0; PW = (X1 - X0) * S; PH = (Y1 - Y0) * S; GAP = 70; TOP = 150; BOT = 260
W = int(2 * PW + 3 * GAP); H = int(PH + TOP + BOT)
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H); c = cairo.Context(surf); c.set_source_rgb(1, 1, 1); c.paint()
c.set_source_rgb(*hexc('#2d2b28')); c.rectangle(0, 0, W, 96); c.fill()
c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(34); c.set_source_rgb(1, 1, 1); c.move_to(30, 50); c.show_text('Level 0 (metro): streets before and after, buildings merged inward')
c.select_font_face('DejaVu Sans', 0, 0); c.set_font_size(18); c.set_source_rgb(*hexc('#e6e1d6')); c.move_to(30, 82)
c.show_text('only the avenues stay open-air: Tube Lane and the dock, Station Road, the two outer avenues; a building left without a street merges into the one beside it')
def panel(ox, tiles, title, passages):
    def P(q): return (ox + (q[0] - X0) * S, TOP + (Y1 - q[1]) * S)
    for t in tiles:
        c.new_path(); c.move_to(*P(t['pts'][0]))
        for q in t['pts'][1:]: c.line_to(*P(q))
        c.close_path(); c.set_source_rgb(*hexc(COL.get(t['use'], '#efe7d6'))); c.fill_preserve()
        c.set_source_rgba(0.3, 0.28, 0.25, 0.25); c.set_line_width(0.5); c.stroke()
    from shapely.ops import unary_union
    from collections import defaultdict as _dd
    units = _dd(list)
    for t in tiles:
        if t['unit'] is not None and t['use'] not in ('road', 'plaza'): units[t['unit']].append(t)
    for u, ts in units.items():         # each building's outline; buildings over more than one hexagon drawn heavier
        g = unary_union([Polygon(t['pts']) for t in ts]).buffer(0.01)
        multi = len({tuple(t['cell']) for t in ts}) > 1 and passages is not None
        for gg in (getattr(g, 'geoms', None) or [g]):
            cs = list(gg.exterior.coords); c.new_path(); c.move_to(*P(cs[0]))
            for q in cs[1:]: c.line_to(*P(q))
            c.close_path()
            if multi: c.set_source_rgb(*hexc('#0b6e6e')); c.set_line_width(3.2)
            else: c.set_source_rgb(0.25, 0.23, 0.2); c.set_line_width(1.1)
            c.stroke()
    for g in MD['hallway_floor'] if passages is not None else []:
        if g['k'] != K: continue
        c.new_path(); c.move_to(*P(g['pts'][0]))
        for q in g['pts'][1:]: c.line_to(*P(q))
        c.close_path(); c.set_source_rgb(*hexc('#c9b48f')); c.fill()
    c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(24); c.set_source_rgb(*hexc('#111111')); c.move_to(ox, TOP - 18); c.show_text(title)
def street_area(tiles):
    n = sum(1 for t in tiles if t['use'] in ('road', 'alley')); return n, n / len(tiles)
nb, fb = street_area(B); na, fa = street_area(A)
panel(GAP, B, f'Before: streets and alley rooms {nb} tiles ({fb:.0%} of the floor)', None)
panel(2 * GAP + PW, A, f'After: streets {na} tiles ({fa:.0%} of the floor), no passages', [])
y = TOP + PH + 40
items = [('#a7a29a', 'open-air street'), ('#c7c0b1', 'plaza'), ('#7b6a55', 'alley room (before only)'), ('#e2d3b8', 'home'),
         ('#c9b48f', 'residents\u2019 stair hall and hallway'), ('#efe7d6', 'other building'), ('#a9746e', 'warehouse')]
c.select_font_face('DejaVu Sans', 0, 0); c.set_font_size(17)
for i, (col, lab) in enumerate(items):
    x = GAP + (i % 4) * 520; yy = y + (i // 4) * 32
    c.rectangle(x, yy, 26, 20); c.set_source_rgb(*hexc(col)); c.fill_preserve(); c.set_source_rgb(0.3, 0.3, 0.3); c.set_line_width(0.8); c.stroke()
    c.move_to(x + 36, yy + 16); c.set_source_rgb(0.15, 0.15, 0.15); c.show_text(lab)
freed = nb - na
c.rectangle(GAP + 3 * 520, y + 32, 26, 20); c.set_source_rgb(*hexc('#0b6e6e')); c.set_line_width(3.2); c.stroke()
c.select_font_face('DejaVu Sans', 0, 0); c.set_font_size(17); c.move_to(GAP + 3 * 520 + 36, y + 48); c.set_source_rgb(0.15, 0.15, 0.15); c.show_text('building over more than one hexagon (merged)')
c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(19); c.set_source_rgb(0.1, 0.1, 0.1)
c.move_to(GAP, y + 100); c.show_text(f'{freed} tiles ({freed * 197:,} sq ft) of street and alley go back to buildings; every building still opens onto a street or plaza.')
c.select_font_face('DejaVu Sans', 0, 0); c.set_font_size(17); c.set_source_rgb(0.25, 0.25, 0.25)
c.move_to(GAP, y + 130); c.show_text('The avenues are most of what is left: on this floor they carry the station, the freight dock and the public stairs.')
surf.write_to_png(OUT); print(OUT, nb, na, freed)
