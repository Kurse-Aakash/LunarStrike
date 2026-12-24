from PIL import Image, ImageDraw, ImageFont, ImageChops
import textwrap, sys, importlib
sys.path.insert(0, '/home/claude/blk/dorm')
name = sys.argv[1]; M = importlib.import_module(name)
F = lambda s, b=False: ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans%s.ttf' % ('-Bold' if b else ''), s)
plan = Image.open(f'plan_{name}.png'); iso = Image.open(f'iso_{name}.png')
bb = ImageChops.difference(iso.convert('RGB'), Image.new('RGB', iso.size, 'white')).getbbox(); iso = iso.crop(bb)
IW_ = 1000; iso = iso.resize((IW_, int(iso.height * IW_ / iso.width)), Image.LANCZOS)
W, H = plan.width + IW_ + 40, 1800
sh = Image.new('RGB', (W, H), 'white'); d = ImageDraw.Draw(sh)
d.rectangle((0, 0, W, 110), fill='#2d2b28')
d.text((50, 26), M.TITLE, font=F(52, True), fill='white')
d.text((60 + d.textlength(M.TITLE, font=F(52, True)) + 30, 46), M.SUB + '  ·  LunarStrike map 1', font=F(30), fill='#e6e1d6')
sh.paste(plan, (0, 130)); d.text((50, 140), 'Plan', font=F(34, True), fill='#111')
x0 = plan.width + 20
sh.paste(iso, (x0, 175)); d.text((x0 + 20, 135), 'Cutaway, walls cut at 2.2 m', font=F(34, True), fill='#111')
y = 175 + iso.height + 10
for n in M.NOTES:
    for i, ln in enumerate(textwrap.wrap(n, 80)):
        d.text((x0 + 20, y), ('·  ' if i == 0 else '    ') + ln, font=F(22), fill='#222'); y += 31
    y += 6
sh = sh.crop((0, 0, W, max(130 + plan.height + 20, y + 20)))
sh.save(f'/home/claude/blk/{M.OUT}.png'); print(sh.size)
