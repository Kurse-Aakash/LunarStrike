from PIL import Image, ImageDraw, ImageFont
import textwrap
F = lambda s, b=False: ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans%s.ttf' % ('-Bold' if b else ''), s)
plan = Image.open('plan.png'); iso = Image.open('iso.png')
from PIL import ImageChops
bb = ImageChops.difference(iso.convert('RGB'), Image.new('RGB', iso.size, 'white')).getbbox(); iso = iso.crop(bb)
IW_ = 1000; iso = iso.resize((IW_, int(iso.height * IW_ / iso.width)), Image.LANCZOS)
W, H = plan.width + IW_ + 40, 1800
sh = Image.new('RGB', (W, H), 'white'); d = ImageDraw.Draw(sh)
d.rectangle((0, 0, W, 110), fill='#2d2b28')
d.text((50, 26), 'Staff dorm hexagon', font=F(52, True), fill='white')
d.text((640, 46), 'detail view: two 4-bed dorm units in one hexagon floor  ·  LunarStrike map 1', font=F(30), fill='#e6e1d6')
sh.paste(plan, (0, 130)); d.text((50, 140), 'Plan', font=F(34, True), fill='#111')
x0 = plan.width + 20
sh.paste(iso, (x0, 175)); d.text((x0 + 20, 135), 'Cutaway, walls cut at 2.2 m', font=F(34, True), fill='#111')
y = 175 + iso.height + 10
notes = ['Hexagon: 6 tiles, 109.8 m² (1,181 sq ft); 13.0 m across corners, 11.26 m across flats; storey 3.5 m, 3.15 m clear.',
         'Two dorm units, mirror images either side of a party wall; each is 3 tiles, 54.9 m² (591 sq ft).',
         'Four beds a unit in two double bunks with privacy curtains: about 148 sq ft a bed.',
         'Two entrances a unit: a front door on the street, a side door on the alley.',
         'Wet corner: the 3 m triangle at the hexagon centre (3.9 m², 42 sq ft): WC, basin, 0.8 m shower, vacuum drain. The two bathrooms sit back to back on one riser (waste, water, exhaust to the air plant).',
         'Four lockers, a 2 m kitchenette with sink and hotplate, a fridge, a table for four, coats and boots.',
         'The map builds its dorms on this split and wet corner, with simpler graybox furniture.']
for n in notes:
    for i, ln in enumerate(textwrap.wrap(n, 80)):
        d.text((x0 + 20, y), ('·  ' if i == 0 else '    ') + ln, font=F(22), fill='#222'); y += 31
    y += 6
sh = sh.crop((0, 0, W, max(130 + plan.height + 20, y + 20)))
sh.save('/home/claude/blk/dorm hexagon detail.png'); print(sh.size, y)
