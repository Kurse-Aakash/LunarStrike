import json, math, cairocffi as cairo
from shapely.geometry import Point as _Pt, Polygon as _Pg
D = json.load(open('/home/claude/blk/pocket/out3/tiles.json')); T = D['tiles']; R = D['R']
for t in T:
    if t['use'] not in ('living', 'hall'): t['zone'] = None          # home-zone units cut into alleys are alleys
M = json.load(open('/home/claude/blk/pocket/out3/mapdata.json'))
COL = dict(living='#e2d3b8', dorm='#d4a5c9', food='#e7a46a', shop='#a7c98c', work='#9db2c8', office='#9db2c8', leisure='#c3aee6',
           farm='#5fb39b', plant='#c7bd5a', clinic='#e9eef2', warehouse='#a9746e', storage='#a89f91', server='#9db2c8',
           road='#6d6a66', alley='#7b6a55', plaza='#d8cd9c')
HOME = '#f0c987'
def hexc(h):
    h = '#' + ''.join(ch * 2 for ch in h[1:]) if len(h) == 4 else h
    return tuple(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))
zone = [t for t in T if t['zone'] == 0]
xs = [p[0] for t in zone for p in t['pts']]; ys = [p[1] for t in zone for p in t['pts']]
X0, X1, Y0, Y1 = min(xs) - 4, max(xs) + 4, min(ys) - 4, max(ys) + 4
S = 8.6; PW, PH = (X1 - X0) * S + 20, (Y1 - Y0) * S + 70; COLS = 4; TOP = 150
levels = list(range(6, -7, -1))
W = int(COLS * PW + 40); H = int(TOP + 4 * PH + 30)
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H); c = cairo.Context(surf); c.set_source_rgb(1, 1, 1); c.paint()
c.set_source_rgb(*hexc('#2d2b28')); c.rectangle(0, 0, W, 112); c.fill()
c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(40); c.set_source_rgb(1, 1, 1); c.move_to(30, 55); c.show_text('Homes West: the whole block, level by level')
c.select_font_face('DejaVu Sans', 0, 0); c.set_font_size(20); c.set_source_rgb(*hexc('#e6e1d6')); c.move_to(30, 92)
c.show_text('the west neighbourhood of homes on each of the 13 levels, same frame on every level (the hex grid stacks straight up); number = people in that flat  ·  north up')
tot_h = tot_p = 0; rows = []
for i, k in enumerate(levels):
    col, row = i % COLS, i // COLS; ox = 20 + col * PW; oy = TOP + row * PH
    def P(x, y): return ox + 10 + (x - X0) * S, oy + 46 + (Y1 - y) * S
    c.save(); c.rectangle(ox + 10, oy + 46, (X1 - X0) * S, (Y1 - Y0) * S); c.clip()
    c.set_source_rgb(*hexc('#4c4a46')); c.paint()
    lv = [t for t in T if t['k'] == k]
    for t in lv:
        fill = ('#c9b48f' if t['use'] == 'hall' else HOME) if t['zone'] == 0 else COL.get(t['use'], '#cccccc')
        c.move_to(*P(*t['pts'][0]))
        for q in t['pts'][1:]: c.line_to(*P(*q))
        c.close_path(); c.set_source_rgb(*hexc(fill)); c.fill_preserve()
        c.set_source_rgba(0, 0, 0, 0.12); c.set_line_width(0.6); c.stroke()
        if t['zone'] != 0 and t['kind'] == 'room' and t['use'] != 'alley':      # fade everything that is not the block
            c.move_to(*P(*t['pts'][0]))
            for q in t['pts'][1:]: c.line_to(*P(*q))
            c.close_path(); c.set_source_rgba(1, 1, 1, 0.35); c.fill()
    # unit outlines: an edge is drawn where the neighbouring tile belongs to another unit (or nothing)
    from collections import defaultdict
    edges = defaultdict(list)
    for t in lv:
        if t['unit'] is None: continue
        for a in range(3):
            p0, p1 = t['pts'][a], t['pts'][(a + 1) % 3]; key = tuple(sorted([(round(p0[0], 1), round(p0[1], 1)), (round(p1[0], 1), round(p1[1], 1))]))
            edges[key].append(t)
    for key, ts in edges.items():
        us = {t['unit'] for t in ts}
        if len(ts) == 2 and len(us) == 1: continue
        if not any(t['zone'] == 0 for t in ts): continue
        c.move_to(*P(*key[0])); c.line_to(*P(*key[1])); c.set_source_rgb(*hexc('#2d2b28')); c.set_line_width(2.6); c.stroke()
    # the residents' hallway and the residents' stair
    from shapely.geometry import LineString as _Ls
    wsegs = [_Ls(sg) for h in M.get('hallways', []) if h['k'] == k and h['zone'] == 0 for sg in h['seams']]
    for hf in M.get('hallway_floor', []):           # the hallway floor as built
        if hf['k'] != k or not any(_Pg(hf['pts']).buffer(0.05).intersects(sg) for sg in wsegs): continue
        c.move_to(*P(*hf['pts'][0]))
        for q in hf['pts'][1:]: c.line_to(*P(*q))
        c.close_path(); c.set_source_rgb(*hexc('#c9b48f')); c.fill()
        for d in M.get('hallway_doors', []):
            if d['k'] == k and d['to'] == 'street' and _Pg(hf['pts']).buffer(0.3).contains(_Pt(d['x'], d['y'])):
                x, y = P(d['x'], d['y']); c.arc(x, y, max(3.0, 0.5 * S), 0, 2 * math.pi); c.set_source_rgb(*hexc('#2e7d4f')); c.fill()
    for sg in wsegs:
        (a, b) = list(sg.coords); c.move_to(*P(*a)); c.line_to(*P(*b)); c.set_source_rgb(*hexc('#8a7350')); c.set_line_width(1.0); c.stroke()
    for l in M.get('hall_lobbies', []):
        if l['k'] == k and any(t['zone'] == 0 and abs(t['pts'][0][0] - l['x']) < 0.1 and abs(t['pts'][0][1] - l['y']) < 0.1 for t in lv):
            x, y = P(l['x'], l['y']); c.arc(x, y, l['r'] * S, 0, 2 * math.pi); c.set_source_rgb(*hexc('#c9b48f')); c.fill()
    for hs in M.get('home_stairs', []):
        if hs['zone'] == 0 and hs['k0'] <= k <= hs['k1']:
            x, y = P(hs['x'], hs['y']); c.arc(x, y, 1.6 * S, 0, 2 * math.pi); c.set_source_rgb(*hexc('#6f5aa8')); c.fill()
    # bathrooms of the block
    units = defaultdict(list)
    for t in lv:
        if t['zone'] == 0: units[t['unit']].append(t)
    for b in M['bathrooms']:
        from shapely.geometry import Point as _Pt, Polygon as _Pg
        if b['k'] == k and b['func'] == 'living' and any(_Pg(t['pts']).buffer(0.05).contains(_Pt(b['x'], b['y'])) for t in lv if t['zone'] == 0):
            x, y = P(b['x'], b['y']); c.arc(x, y, 3.2, 0, 2 * math.pi); c.set_source_rgb(*hexc('#3d8fa0')); c.fill()
    # stairs and compounds in frame
    for s in M['stairs']:
        if s['k0'] <= k <= s['k1'] and X0 < s['x'] < X1 and Y0 < s['y'] < Y1:
            x, y = P(s['x'], s['y']); c.arc(x, y, 1.6 * S, 0, 2 * math.pi); c.set_source_rgb(*hexc('#e39a3b')); c.fill()
            c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(13); c.set_source_rgb(*hexc('#3a2208'))
            e = c.text_extents(f"S{s['id']}"); c.move_to(x - e[2] / 2, y + 5); c.show_text(f"S{s['id']}")
    people = 0
    for u, ts in units.items():
        if ts[0]['use'] != 'living': continue
        n = ts[0]['people']; people += n
        cx = sum(q[0] for t in ts for q in t['pts']) / (3 * len(ts)); cy = sum(q[1] for t in ts for q in t['pts']) / (3 * len(ts))
        x, y = P(cx, cy); c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(14); c.set_source_rgb(*hexc('#3a2a10'))
        e = c.text_extents(str(n)); c.move_to(x - e[2] / 2, y + 5); c.show_text(str(n))
    c.restore()
    nh = sum(1 for ts in units.values() if ts[0]['use'] == 'living'); tot_h += nh; tot_p += people; rows.append((k, nh, people))
    c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(22); c.set_source_rgb(*hexc('#111')); c.move_to(ox + 10, oy + 34)
    c.show_text(f"Level {k:+d}" if k else 'Level 0  (metro)')
    c.select_font_face('DejaVu Sans', 0, 0); c.set_font_size(17); c.set_source_rgb(*hexc('#444'))
    txt = f"{nh} homes · {people} people"; e = c.text_extents(txt); c.move_to(ox + 10 + (X1 - X0) * S - e[2], oy + 34); c.show_text(txt)
# last panel: totals and key
col, row = 13 % COLS, 13 // COLS; ox = 20 + col * PW + 20; oy = TOP + row * PH + 20
c.select_font_face('DejaVu Sans', 0, 1); c.set_font_size(26); c.set_source_rgb(*hexc('#111')); c.move_to(ox, oy + 20); c.show_text('The block')
c.select_font_face('DejaVu Sans', 0, 0); c.set_font_size(19); c.set_source_rgb(*hexc('#222'))
mx = max(r[1] for r in rows); top = [r[0] for r in rows if r[1] == mx]
lines = [f"{tot_h} flats, {tot_p} people on 13 levels", 'about 150 sq ft a person, 3-5 tiles a flat', 'each flat: its own BWS bathroom (blue dot)',
         f"most flats on level{'s' if len(top) > 1 else ''} " + ' and '.join(f'{k:+d}' if k else '0' for k in top) + f' ({mx} each)',
         'purple: the residents\u2019 stair, every level;', 'tan: the residents\u2019 hallway; green dot: its street door']
for j, ln in enumerate(lines): c.move_to(ox, oy + 58 + 28 * j); c.show_text(ln)
ky = oy + 58 + 28 * len(lines) + 22
for j, (fill, lab) in enumerate([(HOME, 'flat in Homes West (thick line: walls between flats)'), ('#c9b48f', "residents' stair hall and hallway"), ('#6f5aa8', "residents' stair (every level)"), ('#6d6a66', 'street'), ('#7b6a55', 'alley'),
                                 ('#d8cd9c', 'plaza'), ('#e39a3b', 'public spiral stair'), ('#dcdcd6', 'other buildings (faded)')]):
    y = ky + 32 * j; c.rectangle(ox, y, 24, 22); c.set_source_rgb(*hexc(fill)); c.fill_preserve(); c.set_source_rgb(0.3, 0.3, 0.3); c.set_line_width(0.8); c.stroke()
    c.move_to(ox + 36, y + 17); c.set_source_rgb(*hexc('#222')); c.show_text(lab)
surf.write_to_png('/home/claude/blk/homes west block.png'); print(W, H, rows, tot_h, tot_p)
