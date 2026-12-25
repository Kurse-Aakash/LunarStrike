"""Level 0 as rebuilt: Homes West laid out as a cluster round its residents' stair, furnished with the same rules as the
tile-variation sheet and the cluster diagram, with the streets, stairs and buildings round it as they are in the map."""
import sys, math, json, os
sys.path.insert(0, '/home/claude/blk/dorm')
import matrix as M
import cairocffi as cairo
from kit import Panel, V, hexc
from shapely.geometry import Polygon, Point
from shapely import affinity
from collections import defaultdict

SRC = sys.argv[1] if len(sys.argv) > 1 else '/home/claude/blk/pocket/out3'
OUT = sys.argv[2] if len(sys.argv) > 2 else '/home/claude/blk/level 0 homes west cluster.png'
K = 0; ZONE = 0
T = [t for t in json.load(open(os.path.join(SRC, 'tiles.json')))['tiles'] if t['k'] == K]
MD = json.load(open(os.path.join(SRC, 'mapdata.json')))
R = M.R; AP = R * math.sqrt(3) / 2
spec = [t for t in M.TYPES if t[0] == 'living_hall'][0][2]
CLOSED = [(-1, 0, (0, 3, 4, 5))]          # street tiles closed for the cluster on this level (see CLUSTER_AT in the build)

cells = defaultdict(dict)
for t in T: cells[tuple(t['cell'])][t['t']] = t
def centre(cell):
    ts = cells[cell]; t0 = next(iter(ts.values())); return tuple(t0['pts'][0])
hs = [h for h in MD['home_stairs'] if h['zone'] == ZONE][0]
hs_cell = min(cells, key=lambda c: math.dist(centre(c), (hs['x'], hs['y'])))
mine = sorted({tuple(t['cell']) for t in T if t['use'] in ('living', 'hall') and t['zone'] == ZONE})
C0 = centre(hs_cell)
corr_all = [Polygon(h['pts'], h['holes']) for h in MD['hallway_floor'] if h['k'] == K]
corr_all = [g for g in corr_all if g.distance(Point(C0)) < 15]

S = 34.0; VIEW = 21.0
X0, X1 = C0[0] - VIEW - 3, C0[0] + VIEW + 3; Y0, Y1 = C0[1] - VIEW + 2, C0[1] + VIEW - 2
PADT = 110; LEG = 600
W = int((X1 - X0) * S) + LEG; H = int((Y1 - Y0) * S) + PADT + 30
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H); ctx = cairo.Context(surf); ctx.set_source_rgb(1, 1, 1); ctx.paint()
OX, OY = -X0 * S, PADT + Y1 * S
def P(q): return (OX + q[0] * S, OY - q[1] * S)
def path(pts):
    ctx.new_path(); ctx.move_to(*P(pts[0]))
    for q in pts[1:]: ctx.line_to(*P(q))
    ctx.close_path()
# the floor round the cluster: streets, plazas, other buildings by use (kept inside the plan's frame)
ctx.save(); ctx.rectangle(0, PADT - 14, (X1 - X0) * S, H); ctx.clip()
COL = dict(road='#cac6bd', plaza='#ddd5c3', alley='#bdb4a6')
for t in T:
    c = tuple(t['cell'])
    if c in mine: continue
    if not (X0 - 7 < t['pts'][0][0] < X1 + 7 and Y0 - 7 < t['pts'][0][1] < Y1 + 7): continue
    path(t['pts']); ctx.set_source_rgb(*hexc(COL.get(t['use'], '#efe9dc'))); ctx.fill_preserve()
    ctx.set_source_rgba(0.45, 0.42, 0.38, 0.35); ctx.set_line_width(0.6); ctx.stroke()
units = defaultdict(list)
for t in T:
    if t['unit'] is not None and tuple(t['cell']) not in mine and t['use'] not in ('road', 'plaza'): units[t['unit']].append(t)
ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(13); ctx.set_source_rgb(0.4, 0.37, 0.33)
for u, ts in units.items():
    x = sum(sum(p[0] for p in t['pts']) / 3 for t in ts) / len(ts); y = sum(sum(p[1] for p in t['pts']) / 3 for t in ts) / len(ts)
    if X0 < x < X1 and Y0 < y < Y1:
        lab = ts[0]['use']; e = ctx.text_extents(lab); X, Y = P((x, y)); ctx.move_to(X - e[2] / 2, Y + 4); ctx.show_text(lab)
for s in MD['stairs']:
    if X0 - 3 < s['x'] < X1 + 3 and Y0 - 3 < s['y'] < Y1 + 3 and s['k0'] <= K <= s['k1']:
        X, Y = P((s['x'], s['y'])); ctx.new_path(); ctx.arc(X, Y, 2.6 * S, 0, 2 * math.pi); ctx.set_source_rgb(*hexc('#e39a3b')); ctx.fill()
        ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(16); ctx.set_source_rgb(1, 1, 1); e = ctx.text_extents(f"S{s['id']}"); ctx.move_to(X - e[2] / 2, Y + 6); ctx.show_text(f"S{s['id']}")
ctx.restore()
xs_ = [t['pts'][0][0] for t in T]
gap = [x for x in sorted({round(p[0], 1) for t in T for p in t['pts']}) if X0 < x < X1]
ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(20); ctx.set_source_rgb(0.55, 0.55, 0.55)
X_, Y_ = P((max(gap) + 2.2, C0[1])); ctx.save(); ctx.translate(X_, Y_); ctx.rotate(-math.pi / 2); e = ctx.text_extents('METRO LINE (no floor here)'); ctx.move_to(-e[2] / 2, 0); ctx.show_text('METRO LINE (no floor here)'); ctx.restore()
# the cluster, hexagon by hexagon
flats = 0; cap_tot = {}
for cell in mine:
    c = centre(cell); ts = cells[cell]
    by_unit = defaultdict(list)
    for t, tt in ts.items():
        if tt['use'] in ('living',): by_unit[tt['unit']].append(t)
    uts = [tuple(sorted(v, key=lambda t: (t - min(v)) % 6)) for v in by_unit.values()]
    def run(v):            # tiles of a unit in order round the hexagon
        v = sorted(v)
        for s0 in v:
            seq = [(s0 + i) % 6 for i in range(len(v))]
            if set(seq) == set(v): return tuple(seq)
        return tuple(v)
    uts = [run(v) for v in by_unit.values()]
    street = tuple(t for t, tt in ts.items() if tt['use'] in ('road', 'plaza', 'alley'))
    hall = tuple(t for t, tt in ts.items() if tt['use'] == 'hall')
    v = dict(units=uts, street=street, core=None, wet=[u[len(u) // 2] for u in uts], doors=[])
    if len(uts) == 2: v['party_spokes'] = (uts[0][0], uts[1][0])
    if hall:
        v.update(core='hspiral', hall_tiles=hall, wet_r0=1.9,
                 doors=[((0.0, -(1.75 + 0.55 * (R - 1.75))), math.pi, 'h', 0.9)])        # the hall's own door onto the avenue, spoke 4
    corr = None
    for g in corr_all:
        gl = affinity.translate(g, -c[0], -c[1]).intersection(M.HEXP).buffer(0)
        if not gl.is_empty: corr = gl if corr is None else corr.union(gl)
    if corr is not None and not corr.is_empty: v.update(corr=corr, corr_full=corr, corr_given=True, hdoor_mid=True)
    p = Panel(ctx, OX + c[0] * S, OY - c[1] * S, S)
    cap, area = M.draw_floor(p, v, spec, 'public' if hall else 'whole', 'single')
    for k_, n in cap.items(): cap_tot[k_] = cap_tot.get(k_, 0) + n
    flats += len(uts)
# the closed street tiles, outlined
for (cx, cy, tlist) in CLOSED:
    for t in tlist:
        tt = cells.get((cx, cy), {}).get(t)
        if tt: path(tt['pts']); ctx.set_source_rgb(*hexc('#2e6fb0')); ctx.set_line_width(2.2); ctx.set_dash([7, 5]); ctx.stroke(); ctx.set_dash([])
# street doors of the hallway
for d in MD['hallway_doors']:
    if d['k'] == K and d['to'] == 'street' and math.dist((d['x'], d['y']), C0) < 15:
        X, Y = P((d['x'], d['y'])); ctx.new_path(); ctx.arc(X, Y, 9, 0, 2 * math.pi); ctx.set_source_rgb(*hexc('#2e7d4f')); ctx.fill()
# frame, title, notes
ctx.set_source_rgb(*hexc('#2d2b28')); ctx.rectangle(0, 0, W, 96); ctx.fill()
ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(34); ctx.set_source_rgb(1, 1, 1); ctx.move_to(30, 48)
ctx.show_text('Level 0 (metro), rebuilt: Homes West as a cluster')
ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(18); ctx.set_source_rgb(*hexc('#e6e1d6')); ctx.move_to(30, 80)
ctx.show_text('the residents\u2019 stair and its hall, the homes round it, the hallway in the seams between them; streets and buildings round it as built')
RX = int(P((max(gap) + 4.2, 0))[0]) + 10; ny = 150
ctx.select_font_face('DejaVu Sans', 0, 1); ctx.set_font_size(22); ctx.set_source_rgb(*hexc('#111')); ctx.move_to(RX, ny); ctx.show_text('What changed on this floor')
ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(16); ctx.set_source_rgb(*hexc('#333'))
hd = [d for d in MD['hallway_doors'] if d['k'] == K and math.dist((d['x'], d['y']), C0) < 15]
notes = [f'{flats} flats, {cap_tot.get("beds", 0)} beds; every one opens onto the hallway.',
         'The hallway now runs only in the seams between',
         'hexagons, never through one: no lobbies.',
         'Each hexagon of two flats is split along the line',
         'that puts both flats on it.',
         'Four street tiles east of the stair were closed',
         '(dashed blue) so the two hexagons there are solid',
         'and share a seam with the stair hall.',
         f'Residents\u2019 street doors (green): {sum(1 for d in hd if d["to"] == "street")}, where the hallway',
         'meets a street; the stair hall also opens straight',
         'onto the avenue beside it.', '',
         'The stair hexagon\u2019s other half is the avenue on',
         'this floor, with public stairs to its north-west and',
         'south-west, so the cluster can only grow east: two',
         'hexagons, four flats, instead of five hexagons.',
         'Homes East could not be rebuilt this way: its stair',
         'sits between the Station Plaza, a station exit and',
         'two public stairs, so no street tile round it can',
         'close. It keeps its earlier hallway.']
for i, ln in enumerate(notes): ctx.move_to(RX, ny + 34 + 23 * i); ctx.show_text(ln)
ky = ny + 34 + 23 * len(notes) + 24
for j, (fill, lab) in enumerate([('#e8dcc4', 'flat in the cluster'), ('#d9bf8e', 'stair hall and hallway'), ('#8f7cc8', 'residents\u2019 stair'),
                                  ('#e39a3b', 'public stair'), ('#cac6bd', 'street'), ('#efe9dc', 'other building (its use)'), ('#2e7d4f', 'residents\u2019 street door')]):
    y = ky + 30 * j; ctx.rectangle(RX, y, 24, 20); ctx.set_source_rgb(*hexc(fill)); ctx.fill_preserve(); ctx.set_source_rgb(0.3, 0.3, 0.3); ctx.set_line_width(0.8); ctx.stroke()
    ctx.move_to(RX + 36, y + 15); ctx.set_source_rgb(*hexc('#222')); ctx.show_text(lab)
y = ky + 30 * 7 + 10; ctx.set_source_rgb(*hexc('#2e6fb0')); ctx.set_line_width(2.2); ctx.set_dash([7, 5]); ctx.rectangle(RX, y, 24, 20); ctx.stroke(); ctx.set_dash([])
ctx.move_to(RX + 36, y + 15); ctx.set_source_rgb(*hexc('#222')); ctx.show_text('street tile closed for the cluster')
# scale and north
sx, sy = 30, H - 40
ctx.set_source_rgb(0.2, 0.2, 0.2); ctx.set_line_width(3); ctx.move_to(sx, sy); ctx.line_to(sx + 10 * S, sy); ctx.stroke()
ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(15); ctx.move_to(sx, sy - 8); ctx.show_text('10 m   \u00b7   north up')
surf.write_to_png(OUT); print(OUT, W, H, flats, cap_tot, M.STATS, hs_cell, mine)
