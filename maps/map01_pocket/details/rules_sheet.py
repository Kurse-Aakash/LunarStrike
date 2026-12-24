import sys, math, textwrap, cairocffi as cairo
sys.path.insert(0, '/home/claude/blk/dorm')
import matrix as M
from kit import *
S = 27.0; PW = 420; LW = 330; TOP = 600; PH = 470
W = LW + len(M.VARIANTS) * PW + 30; H = TOP + 2 * PH + 40
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H); ctx = cairo.Context(surf); ctx.set_source_rgb(1, 1, 1); ctx.paint()
def T(s, x, y, size=18, bold=False, col='#222'):
    ctx.select_font_face('DejaVu Sans', 0, 1 if bold else 0); ctx.set_font_size(size); ctx.set_source_rgb(*hexc(col)); ctx.move_to(x, y); ctx.show_text(s)
ctx.set_source_rgb(*hexc('#2d2b28')); ctx.rectangle(0, 0, W, 120); ctx.fill()
T('Stair rules: inside the unit, outside it, or none', 40, 62, 46, True, '#ffffff')
T('when a unit gets its own stair, where it goes, and the door clearance check  ·  LunarStrike map 1', 40, 100, 22, False, '#e6e1d6')
shop = [t for t in M.TYPES if t[0] == 'shop'][0][2]
# draw the panels first so the check counts are known for the text
rows = [('single', 'On one floor', 'Most units. No stair of its own: entered from its level’s street or alley; the public stairs (S#) do the climbing.'),
        ('multi', 'On several floors', 'A compound: one business or household stacked. A private stair: inside if 4+ tiles, on the avenue if 3; none round a public stair.')]
for i, (mode, name, cap) in enumerate(rows):
    y0 = TOP + i * PH
    ctx.set_source_rgb(*hexc('#f4f1ea' if i == 0 else '#ffffff')); ctx.rectangle(0, y0, W, PH); ctx.fill()
    T(name, 30, y0 + 60, 26, True, '#111')
    for k, ln in enumerate(textwrap.wrap(cap, 30)): T(ln, 30, y0 + 96 + 22 * k, 16, False, '#333')
    for j, (vkey, vname, v) in enumerate(M.VARIANTS):
        ox = LW + j * PW + PW / 2; oy = y0 + 210
        if i == 0: T(vname, LW + j * PW + 20, TOP - 30, 20, True, '#111')
        p = Panel(ctx, ox, oy, S); cap_, area = M.draw_floor(p, v, shop, vkey, mode)
        if mode == 'multi' and vkey == 'public': note = 'never a compound: one floor'
        elif mode == 'multi': note = 'private stair outside the unit' if v['core'] != 'spiral' and v['core'].get('outside') else 'private stair inside the unit'
        else: note = 'no stair: public stair S# serves it' if vkey != 'public' else 'the public stair is beside it'
        ctx.select_font_face('DejaVu Sans', 0, 0); ctx.set_font_size(15); ctx.set_source_rgb(*hexc('#333'))
        xb, yb, ew, eh, _, _ = ctx.text_extents(note); ctx.move_to(ox - ew / 2, y0 + PH - 40); ctx.show_text(note)
st = M.STATS
rules = [('1  One floor', "A unit on one floor has no stair. Every level has its own streets, so it is entered from its level's street or alley, and people change levels on the public stairs (S#) out on the avenues."),
         ('2  Several floors', 'A unit stacked over several floors (a compound: one business or household) gets a private stair that only it uses:'),
         ('   a', '4 tiles or more: inside the unit, the switchback core on a spoke beside the riser, open: a 1.1 m balustrade round the well and the landing open to the room (walls and doors only where two flats share it).'),
         ('   b', '3 tiles (a half hexagon): outside the unit, on the avenue against its wall, one door into the unit and one onto the avenue; only beside a full avenue band, leaving 3.4 m clear.'),
         ('   c', 'A 3-tile unit beside an alley or a one-tile street stays on one floor; so does any unit in a hexagon with a public stair (S#).'),
         ('3  Doors', f"Every door keeps a zone 0.9 m deep and as wide as the door clear on both sides: no walls, stair flights or furniture. A street door that fails slides along its wall in 0.25 m steps; a core gets doors only on sides that pass."),
         ('', f"Check on these sheets: {st['doors']} doors on this page, {st['bad']} blocked (a red ring marks any). The five-tile floor's core loses its east door, which opened into the street wall.")]
y = 160
for head, body in rules:
    if head: T(head, 40, y, 20, True, '#111')
    for k, ln in enumerate(textwrap.wrap(body, 150)): T(ln, 260, y + 26 * k, 19, False, '#222')
    y += 26 * max(1, len(textwrap.wrap(body, 150))) + 14
surf.write_to_png('/home/claude/blk/stair rules.png'); print('ok', st)
