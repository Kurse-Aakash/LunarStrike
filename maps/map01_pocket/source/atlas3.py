"""Labelled level-by-level atlas of the pocket city: a cover page and one page per level.
Reads $OUT/mapdata.json (written by build_pocket3.py) and the plan renders $OUT/a_level_*.png."""
import json, math, os
OUTD = os.environ.get('OUT', 'out3')
from PIL import Image, ImageDraw, ImageFont

D = json.load(open(f'{OUTD}/mapdata.json'))
F = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'; FB = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
def f(s, b=False): return ImageFont.truetype(FB if b else F, s)
PW, PH = 3300, 2550                 # 11 x 8.5 in at 300 dpi, landscape
MW, MH = 2400, 1850                 # plan render size
MX, MY = 60, 250                    # where the plan sits on the page
S = MW / 118.0                      # pixels per metre (ortho scale 118 m across)
def P(x, y): return (MX + MW / 2 + x * S, MY + MH / 2 - y * S)
def lvname(k): return 'Level 0' if k == 0 else f'Level {k:+d}'
def lvtag(k): return 'L0' if k == 0 else f'L{k:+d}'
ROAD = {'ns-5': 'West Avenue', 'ns0': 'Central Avenue', 'ns5': 'East Avenue', 'd30': 'Lantern Street', 'd150': 'Pump Street', 'stn': 'Station Road', 'lane': 'Tube Lane', 'dock': 'Freight dock'}
FN = [('food', 'restaurants', '#e7a46a'), ('shop', 'shops', '#a7c98c'), ('work', 'workshops', '#9db2c8'), ('office', 'offices', '#9db2c8'),
      ('leisure', 'bars, baths, halls, brothels', '#c3aee6'), ('farm', 'farm floors', '#5fb39b'), ('plant', 'utility plant', '#c7bd5a'),
      ('clinic', 'clinic', '#e9eef2'), ('warehouse', 'warehouses and bulk stores', '#a9746e'), ('living', 'homes', '#e2d3b8'), ('dorm', 'staff dorms', '#d4a5c9'), ('storage', 'low storage (under the dome)', '#a89f91'), ('alley', 'alley passages', '#7b6a55')]
CT = '#0b6e6e'     # compound colour
COMPS = D['compounds']
try: LINER = json.load(open(f'{OUTD}/liner_sections.json'))      # the liner's outline at each level (liner_sections.py)
except FileNotFoundError: LINER = {}
LC = '#e8eaec'      # concrete
def ctitle(c): return c['type'][0].upper() + c['type'][1:]
def grid(x, y):
    c = min(11, max(0, int((x + 60) // 10))); r = min(8, max(0, int((45 - y) // 10)))
    return f'{chr(65 + c)}{r + 1}'
def lvl_of_mark(m):
    t = m['level']; return 0 if t == 'Metro' else int(t[1:])

def halo_text(d, xy, s, font, fill='#111', halo='#ffffff', anchor='la', w=4):
    d.text(xy, s, font=font, fill=fill, anchor=anchor, stroke_width=w, stroke_fill=halo)

def rotated_label(img, cx, cy, s, font, angle, fill='#ffffff', halo='#3a3833'):
    tmp = Image.new('RGBA', (1400, 120), (0, 0, 0, 0)); td = ImageDraw.Draw(tmp)
    td.text((700, 60), s, font=font, fill=fill, anchor='mm', stroke_width=4, stroke_fill=halo)
    bb = tmp.getbbox(); tmp = tmp.crop(bb).rotate(angle, expand=True, resample=Image.BICUBIC)
    img.paste(tmp, (int(cx - tmp.width / 2), int(cy - tmp.height / 2)), tmp)
    return (cx - tmp.width / 2, cy - tmp.height / 2, cx + tmp.width / 2, cy + tmp.height / 2)

class Boxes:
    def __init__(self): self.b = []
    def free(self, r, pad=6): return all(r[2] + pad < o[0] or r[0] - pad > o[2] or r[3] + pad < o[1] or r[1] - pad > o[3] for o in self.b)
    def add(self, r): self.b.append(r)

def callout(d, boxes, x, y, text, sub=None, color='#111', mapclip=True):
    """Label with a leader line, placed in the first free direction."""
    px, py = P(x, y)
    ft, fs = f(30, True), f(24)
    tw = max(d.textlength(text, font=ft), d.textlength(sub, font=fs) if sub else 0) + 24
    th = 44 + (32 if sub else 0)
    for dist in (90, 140, 200, 260):
        for ang in (35, -35, 145, -145, 0, 180, 90, -90, 60, -60, 120, -120):
            a = math.radians(ang); ex, ey = px + math.cos(a) * dist, py - math.sin(a) * dist
            bx0 = ex if math.cos(a) >= 0 else ex - tw; by0 = ey - th / 2
            r = (bx0, by0, bx0 + tw, by0 + th)
            if mapclip and (r[0] < MX + 10 or r[2] > MX + MW - 10 or r[1] < MY + 10 or r[3] > MY + MH - 10): continue
            if boxes.free(r):
                d.line((px, py, ex, ey), fill=color, width=4)
                d.rounded_rectangle(r, radius=10, fill='#ffffff', outline=color, width=4)
                d.text((r[0] + 12, r[1] + 6), text, font=ft, fill=color)
                if sub: d.text((r[0] + 12, r[1] + 44), sub, font=fs, fill='#333')
                boxes.add(r); return r
    return None

def legend(d, x, y, cols=1, colw=760, rowh=40, fs=25):
    d.text((x, y), 'Legend', font=f(34, True), fill='#111'); y += 52
    rows = [('box', '#e7a46a', 'Restaurant'), ('box', '#a7c98c', 'Shop'), ('box', '#9db2c8', 'Workshop / office'), ('box', '#c3aee6', 'Bar, bathhouse, card hall, brothel'),
            ('box', '#5fb39b', 'Farm (vats, racks)'), ('box', '#c7bd5a', 'Utility plant (air, water, heat)'), ('box', '#e9eef2', 'Clinic'),
            ('box', '#a9746e', 'Warehouse / bulk store'), ('box', '#9ec9cf', 'BWS bathroom: basin, WC, shower'), ('box', '#cfe6e2', 'BW toilet: basin, WC (B: hand basin outside)'), ('box', '#97a2a8', 'Utility sink, open corner (not a bathroom)'), ('box', '#e2d3b8', 'Home (3+ tiles)'), ('box', '#c9b48f', "Residents' hall and hallway (homes only)"), ('box', '#7b6a55', 'Public passage, indoor, 2.4 m (level 0)'), ('box', '#6f5aa8', "Residents' stair (HW, HE)"), ('box', '#d4a5c9', 'Staff dorm (bunks)'), ('box', '#a89f91', 'Low storage (under 2.4 m headroom)'),
            ('box', '#6d6a66', 'Street (covered)'), ('box', '#7b6a55', 'Alley (covered passage)'), ('box', '#d8cd9c', 'Plaza'),
            ('box', '#9c978d', 'Roof of a lower stack'), ('box', '#4c4a46', 'Open below / the liner'), ('lin', LC, 'Liner: inner face at waist height'), ('lind', '#f4c430', 'Liner at the floor (dashed yellow)'), ('lind', '#8fd3ff', 'Liner at the ceiling (dashed blue)'),
            ('disc', '#e39a3b', 'Public spiral stair (S#)'), ('box', '#c77a2a', 'Stair landing (flush with the floor)'), ('hex', CT, 'Compound C#: one business, 2-4 floors'), ('pdisc', '#a8571c', 'Private stair inside a compound'),
            ('cin', CT, 'Compound street door (lowest floor)'), ('cout', CT, 'Compound back door (top floor)'),
            ('bstair', '#e39a3b', 'Back stair (straight flight)'), ('lift', '#3f4a52', 'Goods lift (warehouse to bulk store)'),
            ('guard', '#d14b3c', 'Guard (A crew A, B crew B, P police)'), ('line', '#d14b3c', 'Patrol route'),
            ('dia', '#2f6fd1', 'Objective'), ('sq', '#7b4fc9', 'Crew boss HQ (radio hub)'), ('ring', '#111', 'Contact spot (one of three per run)'),
            ('stA', '#f2b632', 'Staff post, always filled'), ('stD', '#ffffff', 'Staff post, business hours'), ('civ', '#fff', 'Civilian (passer-by, customer)'), ('civz', '#fff', 'Civilian asleep (off shift)'), ('tri', '#2e9e5b', 'Player start')]
    per = -(-len(rows) // cols); y0 = y; x0 = x
    for i, (kind, c, t) in enumerate(rows):
        x = x0 + (i // per) * colw; y = y0 + (i % per) * rowh
        cx, cy = x + 22, y + 16
        if kind == 'box': d.rectangle((cx - 16, cy - 14, cx + 16, cy + 14), fill=c, outline='#555', width=2)
        elif kind == 'disc': d.ellipse((cx - 16, cy - 16, cx + 16, cy + 16), fill=c)
        elif kind == 'guard': d.ellipse((cx - 14, cy - 14, cx + 14, cy + 14), fill=c, outline='#111', width=3)
        elif kind == 'line': d.line((cx - 18, cy, cx + 18, cy), fill=c, width=6)
        elif kind == 'dia': d.polygon([(cx, cy - 17), (cx + 17, cy), (cx, cy + 17), (cx - 17, cy)], fill=c)
        elif kind == 'sq': d.rectangle((cx - 13, cy - 13, cx + 13, cy + 13), fill=c)
        elif kind == 'lift': d.rectangle((cx - 14, cy - 14, cx + 14, cy + 14), fill=c, outline='#fff', width=2); d.text((cx, cy), 'L', font=f(18, True), fill='#fff', anchor='mm')
        elif kind == 'ring': d.ellipse((cx - 17, cy - 17, cx + 17, cy + 17), fill='#111'); d.ellipse((cx - 12, cy - 12, cx + 12, cy + 12), fill='white'); d.ellipse((cx - 6, cy - 6, cx + 6, cy + 6), fill='#111')
        elif kind == 'civ': d.ellipse((cx - 10, cy - 10, cx + 10, cy + 10), fill='white', outline='#111', width=3)
        elif kind == 'tri': d.polygon([(cx + 16, cy), (cx - 10, cy - 14), (cx - 10, cy + 14)], fill=c)
        elif kind == 'hex': d.polygon([(cx + 18 * math.cos(math.radians(30 + 60 * j)), cy + 18 * math.sin(math.radians(30 + 60 * j))) for j in range(6)], outline=c, width=5)
        elif kind == 'bstair':
            for j in range(4): d.rectangle((cx - 16 + j * 8, cy - 8, cx - 10 + j * 8, cy + 8), fill=c)
        elif kind in ('stA', 'stD'): d.rectangle((cx - 12, cy - 12, cx + 12, cy + 12), fill='#111'); d.rectangle((cx - 7, cy - 7, cx + 7, cy + 7), fill=c)
        elif kind == 'lin': d.line((cx - 20, cy, cx + 20, cy), fill='#1b1d20', width=11); d.line((cx - 20, cy, cx + 20, cy), fill=c, width=5)
        elif kind == 'lind':
            for xx in (-20, -2, 16): d.line((cx + xx, cy, cx + xx + 10, cy), fill=c, width=4)
        elif kind == 'pdisc': d.ellipse((cx - 11, cy - 11, cx + 11, cy + 11), fill=c)
        elif kind == 'cin': d.ellipse((cx - 12, cy - 12, cx + 12, cy + 12), fill=c, outline='white', width=3)
        elif kind == 'cout': d.ellipse((cx - 12, cy - 12, cx + 12, cy + 12), fill='white', outline=c, width=5)
        elif kind == 'civz': d.ellipse((cx - 10, cy - 10, cx + 10, cy + 10), fill='white', outline='#111', width=3); d.text((cx + 12, cy - 22), 'z', font=f(22, True), fill='#111')
        d.text((x + 56, y + 2), t, font=f(fs), fill='#222')
    return y0 + per * rowh

def stack_diagram(d, x, y, k_now):
    d.text((x, y), 'Where this level sits', font=f(30, True), fill='#111'); y += 46
    for k in range(6, -7, -1):
        on = k == k_now
        d.rectangle((x, y, x + 300, y + 26), fill='#d14b3c' if on else ('#5d6166' if k == 0 else '#d9d4c9'), outline='#555')
        d.text((x + 312, y - 1), lvname(k) + ('  metro' if k == 0 else ''), font=f(22, on), fill='#111')
        y += 29
    return y

LV_NOTE = {4: "The bidder's office and the crew boss", 2: 'Police desk above the north exit; the fixer',
           0: 'The station and its gates, the freight dock and warehouses', -1: 'Bulk stores under the warehouses', -2: 'The street clinic', -4: 'The mainframe'}
_lk = round(D['pois']['lookout'][2] / D['storey'])
LV_NOTE[_lk] = (LV_NOTE[_lk] + '; crew A lookout on a roof terrace') if _lk in LV_NOTE else 'Crew A lookout on a roof terrace'
def comp_note(k):
    from collections import Counter
    c = Counter(cp['type'] for cp in COMPS if cp['k0'] <= k <= cp['k1'])
    def pl(t, n): return t if n == 1 else ({'water works': 'water works', 'heat exchange': 'heat exchanges', 'data broker': 'data brokers', 'electronics repair': 'electronics repairers',
                                            'suit repair': 'suit repairers', 'street clinic': 'street clinics', 'bathhouse': 'bathhouses', 'noodle works': 'noodle works'}.get(t, t + 's'))
    return ', '.join((f'{n} ' if n > 1 else '') + pl(t, n) for t, n in c.most_common(4))
def note(k): return LV_NOTE.get(k) or ('Compounds: ' + comp_note(k) if comp_note(k) else 'Homes, shops and workshops along the avenues')

def level_page(k):
    img = Image.new('RGB', (PW, PH), 'white'); d = ImageDraw.Draw(img)
    plan = Image.open(f'{OUTD}/a_level_{k:+d}.png').convert('RGB'); img.paste(plan, (MX, MY))
    boxes = Boxes()
    # title bar
    d.rectangle((0, 0, PW, 200), fill='#2d2b28')
    d.text((MX, 28), f'{lvname(k)}', font=f(84, True), fill='#ffffff')
    d.text((MX + 520, 40), f'floor at {k * D["storey"]:+.1f} m from the metro platform  ·  {D["rooms"][str(k)]} units', font=f(40), fill='#e6e1d6')
    d.text((MX + 520, 100), note(k), font=f(40, True), fill='#f1c27a')
    d.text((PW - 60, 40), 'LunarStrike · map 1 · Discrete locale', font=f(34), fill='#bdb7aa', anchor='ra')
    d.text((PW - 60, 100), 'the pocket city (graybox)', font=f(30), fill='#bdb7aa', anchor='ra')
    # grid (10 m), labels on the border
    ov = Image.new('RGBA', (PW, PH), (0, 0, 0, 0)); od = ImageDraw.Draw(ov)
    for i in range(13):
        x = -60 + i * 10; px, _ = P(x, 0)
        if MX <= px <= MX + MW: od.line((px, MY, px, MY + MH), fill=(255, 255, 255, 70), width=2)
    for j in range(10):
        y = 45 - j * 10; _, py = P(0, y)
        if MY <= py <= MY + MH: od.line((MX, py, MX + MW, py), fill=(255, 255, 255, 70), width=2)
    img.paste(Image.alpha_composite(img.convert('RGBA'), ov).convert('RGB')); d = ImageDraw.Draw(img)
    for i in range(12):
        px, _ = P(-55 + i * 10, 0)
        if MX < px < MX + MW: d.text((px, MY - 8), chr(65 + i), font=f(30, True), fill='#555', anchor='mb'); d.text((px, MY + MH + 8), chr(65 + i), font=f(30, True), fill='#555', anchor='mt')
    for j in range(9):
        _, py = P(0, 40 - j * 10)
        if MY < py < MY + MH: d.text((MX - 12, py), str(j + 1), font=f(30, True), fill='#555', anchor='rm')
    d.rectangle((MX, MY, MX + MW, MY + MH), outline='#2d2b28', width=4)
    # the concrete liner: where its inner face cuts this level, at waist height (thick), at the floor and at the ceiling (thin, dashed)
    sec = LINER.get(str(k), {})
    def dashed(pts, col, w, on=14, off=10):
        acc = 0.0
        for a, b in zip(pts, pts[1:]):
            L_ = math.dist(a, b); t0 = 0.0
            while t0 < L_:
                ph = (acc + t0) % (on + off); seg = min(L_ - t0, (on - ph) if ph < on else (on + off - ph))
                if ph < on: d.line((a[0] + (b[0] - a[0]) * t0 / L_, a[1] + (b[1] - a[1]) * t0 / L_, a[0] + (b[0] - a[0]) * (t0 + seg) / L_, a[1] + (b[1] - a[1]) * (t0 + seg) / L_), fill=col, width=w)
                t0 += max(seg, 0.5)
            acc += L_
    for nm_, w_ in (('floor', 3), ('ceiling', 3)):
        for loop in sec.get(nm_, []):
            dashed([P(*q) for q in loop + loop[:1]], '#f4c430' if nm_ == 'floor' else '#8fd3ff', w_)
    for loop in sec.get('waist', []):
        pts = [P(*q) for q in loop + loop[:1]]
        d.line(pts, fill='#1b1d20', width=13, joint='curve'); d.line(pts, fill=LC, width=7, joint='curve')
        top = min(loop, key=lambda q: -q[1])                    # name it once, at its northern edge
        cx, cy = P(top[0] - 14, top[1] - 1.5); halo_text(d, (cx, cy), 'insulated concrete liner', f(24, True), anchor='mm', fill='#1b1d20', halo='#e8eaec', w=4)
        boxes.add((cx - 160, cy - 18, cx + 160, cy + 18))
    TK = (MX + 14, MY + 14, MX + 14 + 530, MY + 14 + 330); boxes.add(TK)     # tile key goes here, drawn last
    # plazas
    for pl in D['plazas']:
        if pl['k0'] == k:
            fs = 44 if pl.get('hexes', 3) >= 3 else 34 if pl.get('hexes', 3) == 2 else 28
            cx, cy = P(pl['x'], pl['y']); halo_text(d, (cx, cy), pl['name'], f(fs, True), anchor='mm', w=6)
            hw_ = d.textlength(pl['name'], font=f(fs, True)) / 2 + 6; boxes.add((cx - hw_, cy - fs * 0.7, cx + hw_, cy + fs * 0.7))
    for hz in D.get('home_zones', []):       # the two neighbourhoods of homes
        if hz['k'] == k:
            cx, cy = P(hz['x'], hz['y']); lab = 'HOMES ' + ('WEST' if hz['zone'] == 0 else 'EAST')
            if k == 0: lab = 'HOMES ' + ('WEST' if hz['zone'] == 0 else 'SOUTH-EAST')
            halo_text(d, (cx, cy), lab, f(30, True), anchor='mm', fill='#6b4f2a', w=6)
            hw_ = d.textlength(lab, font=f(30, True)) / 2 + 6; boxes.add((cx - hw_, cy - 22, cx + hw_, cy + 22))
        elif pl['k0'] < k <= pl['k1']:
            cx, cy = P(pl['x'], pl['y']); halo_text(d, (cx, cy), f"open to {pl['name'].lower()} below", f(32, True), anchor='mm', fill='#5a4b1c', w=5)
            boxes.add((cx - 250, cy - 25, cx + 250, cy + 25))
    # station, tube, bulkheads
    HW, TL = D['tube_hw'], D['tube_len']
    if k == 0:       # the metro runs north-south: track pit west of x = 0, platform east of it
        cx, cy = P(HW / 2, -6); rotated_label(img, cx, cy, 'STATION PLATFORM', f(34, True), 90); boxes.add((cx - 22, cy - 190, cx + 22, cy + 190))
        cx, cy = P(-HW / 2, 18); rotated_label(img, cx, cy, 'TRACK (METRO LINE)', f(26, True), 90); d = ImageDraw.Draw(img); boxes.add((cx - 20, cy - 170, cx + 20, cy + 170))
        for a, b, gn in D.get('gate_names', []):
            cx, cy = P(HW + 0.2, (a + b) / 2); w_ = d.textlength(gn.upper(), font=f(22, True)) / 2 + 8
            bb = (cx - w_, cy - 15, cx + w_, cy + 15); d.rounded_rectangle(bb, 6, fill='#e3f1e6', outline='#1d4f2f', width=2)
            d.text((cx, cy), gn.upper(), font=f(22, True), fill='#1d4f2f', anchor='mm'); boxes.add(bb)
    dk = D.get('dock')
    if dk and k == 0:
        x0, x1 = dk['x0'], dk['x1']
        cx, cy = P((x0 + x1) / 2, (dk['y0'] + dk['y1']) / 2 + 3); rotated_label(img, cx, cy, 'FREIGHT DOCK', f(32, True), 90); d = ImageDraw.Draw(img)
        boxes.add((cx - 22, cy - 130, cx + 22, cy + 130))
        for i, (a, b) in enumerate(dk['doors']):
            cx, cy = P(-HW - 0.2, (a + b) / 2); lab = f'CARGO DOOR {i + 1}'; w_ = d.textlength(lab, font=f(20, True)) / 2 + 8
            bb = (cx - w_, cy - 14, cx + w_, cy + 14); d.rounded_rectangle(bb, 6, fill='#f6e7c8', outline='#7a5a10', width=2)
            d.text((cx, cy), lab, font=f(20, True), fill='#6a4a08', anchor='mm'); boxes.add(bb)
        for yy, lab in ((dk['y1'], 'CUSTOMS LINE (checkpoint)'), (dk['y0'], 'CUSTOMS LINE (checkpoint)')):
            cx, cy = P((x0 + x1) / 2, yy); w_ = d.textlength(lab, font=f(20, True)) / 2 + 8
            off = 22 if yy == dk['y1'] else -22
            bb = (cx - w_, cy - off - 14, cx + w_, cy - off + 14); d.rounded_rectangle(bb, 6, fill='#fde3dc', outline='#9a2b1c', width=2)
            d.text((cx, cy - off), lab, font=f(20, True), fill='#8a2b1c', anchor='mm'); boxes.add(bb)
    if dk and k in (0, -1):
        for lf in dk['lifts']:
            cx, cy = P(lf['x'], lf['y']); d.rectangle((cx - 16, cy - 16, cx + 16, cy + 16), fill='#3f4a52', outline='#fff', width=3)
            d.text((cx, cy), 'L', font=f(22, True), fill='#fff', anchor='mm'); boxes.add((cx - 18, cy - 18, cx + 18, cy + 18))
            halo_text(d, (cx, cy + 32), 'goods lift', f(20, True), anchor='mm', fill='#2b3338', w=4)
        if k == -1:
            for wh in dk['warehouses']:
                cx, cy = P(wh['x'], wh['y'] + 3.6); halo_text(d, (cx, cy), 'BULK STORE', f(22, True), anchor='mm', fill='#5a2f28', w=4)
    if k in (-1, 0, 1):
        for sy, nm in ((1, 'N'), (-1, 'S')):
            cx, cy = P(0, sy * (TL - 2.2)); halo_text(d, (cx, cy), f'bulkhead {nm} (line continues)', f(22, True), anchor='mm', fill='#6a5410', w=4)
            boxes.add((cx - 150, cy - 16, cx + 150, cy + 16))
        if k != 0:
            cx, cy = P(0, -12); rotated_label(img, cx, cy, 'METRO TUBE ' + ('ROOF BELOW' if k == 1 else 'ABOVE'), f(26, True), 90); d = ImageDraw.Draw(img)
    # light wells and bridges
    for w in D['wells']:
        cx, cy = P(w['x'], w['y']); halo_text(d, (cx, cy - 60), f"W{w['id']}", f(34, True), anchor='mm', fill='#ffffff', halo='#222', w=5)
    for b in D['bridges']:
        if b['k'] == k:
            cx, cy = P((b['a'][0] + b['b'][0]) / 2, (b['a'][1] + b['b'][1]) / 2); halo_text(d, (cx, cy + 34), 'bridge', f(24, True), anchor='mm', fill='#5a3d22', w=4)
    # stairs
    for s in D['stairs']:
        if s['k0'] <= k <= s['k1']:
            cx, cy = P(s['x'], s['y'])
            lab = f"S{s['id']}"; sub = f"{s['k0']:+d} to {s['k1']:+d}" + (', exit' if s['exit'] else '')
            halo_text(d, (cx + 62, cy - 18), lab, f(34, True), anchor='lm', fill='#7a4a08', w=5)
            halo_text(d, (cx + 62, cy + 16), sub, f(22, True), anchor='lm', fill='#7a4a08', w=4)
            boxes.add((cx - 55, cy - 55, cx + 66 + max(d.textlength(lab, font=f(34, True)), d.textlength(sub, font=f(22, True))), cy + 34))
    for hs in D.get('home_stairs', []):        # the residents' stairs of the two neighbourhoods
        if hs['k0'] <= k <= hs['k1']:
            cx, cy = P(hs['x'], hs['y']); lab = 'HW' if hs['zone'] == 0 else 'HE'
            halo_text(d, (cx + 34, cy - 14), lab, f(30, True), anchor='lm', fill='#4b3a86', w=5)
            halo_text(d, (cx + 34, cy + 16), "residents", f(20, True), anchor='lm', fill='#4b3a86', w=4)
            boxes.add((cx - 30, cy - 34, cx + 140, cy + 30))
    # named rooms
    for nr in D.get('named', []):
        if nr['k'] != k: continue
        cx, cy = P(nr['x'], nr['y']); w_ = d.textlength(nr['name'], font=f(21, True)) / 2 + 6
        for oy in (0, -26, 26):
            bb = (cx - w_, cy + oy - 14, cx + w_, cy + oy + 14)
            if boxes.free(bb, 1) or oy == 26: break
        d.rounded_rectangle(bb, 6, fill='#fffdf5', outline='#5a4b1c', width=2)
        d.text(((bb[0] + bb[2]) / 2, (bb[1] + bb[3]) / 2), nr['name'], font=f(21, True), fill='#3a2f12', anchor='mm'); boxes.add(bb)
    # compounds: outline, id, floor number, street door and back door
    here = [c for c in COMPS if c['k0'] <= k <= c['k1']]
    ov = Image.new('RGBA', (PW, PH), (0, 0, 0, 0)); od = ImageDraw.Draw(ov)
    for c in here:
        pts = [P(*v) for v in c['verts']]
        od.line(pts + [pts[0]], fill=(255, 255, 255, 200), width=11, joint='curve'); od.line(pts + [pts[0]], fill=(11, 110, 110, 255), width=6, joint='curve')
    img.paste(Image.alpha_composite(img.convert('RGBA'), ov).convert('RGB')); d = ImageDraw.Draw(img)
    for c in here:      # the id sits beside the private stair, in the first spot clear of other labels
        for ox, oy in ((0, 2.5), (0, -2.5), (2.7, 1.3), (-2.7, 1.3), (2.7, -1.3), (-2.7, -1.3), (0, 3.9), (0, -3.9), (1.8, 3.6), (1.8, -3.6), (0, 0)):
            cx, cy = P(c['x'] + ox, c['y'] + oy); bb = (cx - 54, cy - 32, cx + 54, cy + 34)
            if boxes.free(bb, 2) or (ox, oy) == (0, 0): break
        halo_text(d, (cx, cy - 10), f"C{c['id']}", f(28, True), anchor='mm', fill=CT, w=5)
        halo_text(d, (cx, cy + 20), f"floor {k - c['k0'] + 1}/{c['k1'] - c['k0'] + 1}", f(19, True), anchor='mm', fill=CT, w=4)
        boxes.add(bb)
        if c['entrance']['k'] == k:
            ex, ey = P(c['entrance']['x'], c['entrance']['y']); d.ellipse((ex - 13, ey - 13, ex + 13, ey + 13), fill=CT, outline='white', width=3)
        if c['back'] and c['back']['k'] == k:
            ex, ey = P(c['back']['x'], c['back']['y']); d.ellipse((ex - 13, ey - 13, ex + 13, ey + 13), fill='white', outline=CT, width=5)
    AP_ = {p['id']: p for p in D['air']['plants']}
    for c in here:
        if not c.get('air'): continue
        p = AP_[c['air']]; what = c['floors'][k - c['k0']]['what']
        if what == 'CO2 scrubbers': sub = f"CO2 scrubbers: {p['scrubbers']} skids, {p['co2'] / 1000:.2f} t CO2/day"
        elif what.startswith('electrolysers'): sub = f"{p['stacks']} electrolysers, {p['o2'] / 1000:.2f} t O2/day; {p['lox']:.0f} t LOX tank"
        else: sub = 'shift crew bunks'
        callout(d, boxes, c['x'], c['y'], f"AIR PLANT {c['air']} (C{c['id']})", sub + '  ·  ' + grid(c['x'], c['y']), '#1f5f8f')
    for ld in D['ladders']:
        if k in (ld['k0'], ld['k1']):
            cx, cy = P(ld['x'], ld['y'])
            t = (f"back stair up to {ld['k1']:+d}" if k == ld['k0'] else f"back stair down to {ld['k0']:+d}") + (f" (C{ld['comp']})" if ld['comp'] else '')
            callout(d, boxes, ld['x'], ld['y'], 'BACK STAIR', t + '  ·  ' + grid(ld['x'], ld['y']), '#7a4a08')
    for g in D.get('passages', []):     # indoor public passages
        if g['k'] != k: continue
        from shapely.geometry import Polygon as _Pg
        pg = _Pg(g['pts']); q = pg.representative_point(); cx, cy = P(q.x, q.y); bb = (cx - 50, cy - 16, cx + 50, cy + 16)
        if boxes.free(bb, 2): halo_text(d, (cx, cy), 'passage', f(22, True), anchor='mm', fill='#3d3428', w=4); boxes.add(bb)
    lab = []
    for a in D['alleys'].get(str(k), []):
        if all(math.dist(a, b) > 9 for b in lab):
            cx, cy = P(*a); bb = (cx - 38, cy - 16, cx + 38, cy + 16)
            if boxes.free(bb, 2): halo_text(d, (cx, cy), 'alley', f(22, True), anchor='mm', fill='#3d3428', w=4); boxes.add(bb); lab.append(a)
    # streets (placed after stairs, wells, plazas and compounds so the names avoid them)
    placed = []
    def label_box(cx, cy, text, ang):
        w = d.textlength(text, font=f(30, True)) + 12; h = 44
        if ang == 90: return (cx - h / 2, cy - w / 2, cx + h / 2, cy + w / 2)
        c, s_ = abs(math.cos(math.radians(ang))), abs(math.sin(math.radians(ang)))
        W2, H2 = (w * c + h * s_) / 2, (w * s_ + h * c) / 2
        return (cx - W2 * 0.75, cy - H2 * 0.75, cx + W2 * 0.75, cy + H2 * 0.75)
    for rid, pts in D['streets'].get(str(k), {}).items():
        if len(pts) < 3: continue
        mx_ = sorted(p[0] for p in pts)[len(pts) // 2]; my_ = sorted(p[1] for p in pts)[len(pts) // 2]
        cand = sorted(pts, key=lambda p: (p[0] - mx_) ** 2 + (p[1] - my_) ** 2)
        if rid == 'dock' or rid not in ROAD: continue          # the dock is drawn with the station; street nooks have no name
        ang = 90 if (rid.startswith('ns') or rid in ('stn', 'lane')) else (30 if rid == 'd30' else -30)
        for p in cand:
            if abs(p[0]) < D['tube_hw'] and k in (-1, 0, 1): continue
            cx, cy = P(*p); bb = label_box(cx, cy, ROAD[rid].upper(), ang)
            if all(math.dist(p, q) > 12 for q in placed) and boxes.free(bb, 2):
                rotated_label(img, cx, cy, ROAD[rid].upper(), f(30, True), ang)
                placed.append(p); boxes.add(bb); break
    d = ImageDraw.Draw(img)
    # markers: squad letters on guards, callouts for the key ones
    marks = [m for m in D['marks'] if lvl_of_mark(m) == k and m['level'] != 'Liner']
    for m in marks:
        if m['kind'] == 'guard':
            cx, cy = P(m['x'], m['y']); letter = {'CrewA': 'A', 'CrewB': 'B', 'Police': 'P'}.get(m['squad'], '?')
            d.ellipse((cx + 14, cy - 44, cx + 46, cy - 12), fill='#111'); d.text((cx + 30, cy - 28), letter, font=f(24, True), fill='white', anchor='mm')
            boxes.add((cx - 22, cy - 46, cx + 48, cy + 22))
        elif m['kind'] == 'civilian' and m['role'].startswith('asleep'):
            cx, cy = P(m['x'], m['y']); halo_text(d, (cx + 14, cy - 30), 'z', f(24, True), w=3)
        elif m['kind'] in ('objective', 'hq', 'contact_spot', 'player_start'):
            cx, cy = P(m['x'], m['y']); boxes.add((cx - 30, cy - 30, cx + 30, cy + 30))
    for m in marks:
        if m['kind'] == 'objective':
            callout(d, boxes, m['x'], m['y'], 'OBJECTIVE: ' + m['what'].split(':')[0].upper(), m['what'].split(':')[1].strip() + '  ·  ' + grid(m['x'], m['y']), '#2f6fd1')
        elif m['kind'] == 'hq':
            callout(d, boxes, m['x'], m['y'], 'CREW BOSS HQ', 'radio hub: every check-in goes here  ·  ' + grid(m['x'], m['y']), '#7b4fc9')
        elif m['kind'] == 'contact_spot':
            callout(d, boxes, m['x'], m['y'], 'CONTACT SPOT', m['what'] + '  ·  ' + grid(m['x'], m['y']), '#111')
        elif m['kind'] == 'player_start':
            callout(d, boxes, m['x'], m['y'], 'PLAYER START', 'arrive by metro  ·  ' + grid(m['x'], m['y']), '#2e9e5b')
    gnames = {'Guard_Police_Desk1': ('POLICE DESK', 'two officers, 4 min check-ins'), 'Guard_CrewA_Lookout': ('LOOKOUT', 'crew A, roof terrace'),
              'Guard_CrewA_Mainframe1': ('MAINFRAME GUARDS', 'crew A pair'), 'Guard_CrewA_Door1': ('DOOR GUARDS', "crew A, the bidder's doors"),
              'Guard_Police_Gate1': ('GATE POLICE', 'north gate'), 'Guard_Police_Gate2': ('GATE POLICE', 'main gate')}
    for m in marks:
        if m['name'] in gnames:
            t, sub = gnames[m['name']]; callout(d, boxes, m['x'], m['y'], t, sub + '  ·  ' + grid(m['x'], m['y']), '#b23a2e')
    for r in D['routes']:
        if (0 if r['level'] == 'Metro' else int(r['level'][1:])) == k and r['pts']:
            p = r['pts'][len(r['pts']) // 3]
            sq = {'CrewA': 'Crew A', 'CrewB': 'Crew B', 'Police': 'Police'}[r['squad']]
            if 'Beat' in r['name']: callout(d, boxes, p[0], p[1], 'POLICE BEAT', 'two officers walk the red loop together', '#b23a2e')
            else: callout(d, boxes, p[0], p[1], f'{sq.upper()} PATROL', 'walks the red line and back', '#b23a2e')
    # north arrow and scale bar
    ax, ay = MX + MW - 110, MY + 120
    d.polygon([(ax, ay - 70), (ax - 30, ay + 20), (ax, ay), (ax + 30, ay + 20)], fill='#ffffff', outline='#111')
    halo_text(d, (ax, ay - 100), 'N', f(40, True), anchor='mm', w=5)
    sx0, sy0 = MX + 60, MY + MH - 70
    d.rectangle((sx0 - 14, sy0 - 50, sx0 + 20 * S + 14, sy0 + 26), fill='#ffffff')
    for i in range(2):
        d.rectangle((sx0 + i * 10 * S, sy0, sx0 + (i + 1) * 10 * S, sy0 + 14), fill='#111' if i == 0 else '#ffffff', outline='#111', width=2)
    for v in (0, 10, 20): d.text((sx0 + v * S, sy0 - 8), f'{v} m', font=f(24, True), fill='#111', anchor='mb')
    # tile key: every tile is the same equilateral triangle
    x0, y0, x1, y1 = TK
    d.rounded_rectangle(TK, 10, fill='#ffffff', outline='#2d2b28', width=3)
    d.text((x0 + 16, y0 + 10), 'Tile sizes', font=f(28, True), fill='#111')
    hx, hy, hr = x0 + 112, y0 + 190, 82
    V = [(hx + hr * math.cos(math.radians(30 + 60 * i)), hy - hr * math.sin(math.radians(30 + 60 * i))) for i in range(6)]
    d.polygon(V, fill='#f1efea', outline='#555')
    for i in range(6): d.line((hx, hy, *V[i]), fill='#999', width=1)
    d.polygon([(hx, hy), V[1], V[2], V[3], V[4]], fill='#e2d3b8', outline='#333')           # the smallest unit: three tiles
    d.polygon([(hx, hy), V[4], V[5]], fill='#e7a46a', outline='#333')
    for i in (2, 3): d.line((hx, hy, *V[i]), fill='#bbb', width=1)
    # dimension: across corners (vertical) and across flats (horizontal)
    d.line((hx + hr + 14, hy - hr, hx + hr + 14, hy + hr), fill='#111', width=2)
    for yy in (hy - hr, hy + hr): d.line((hx + hr + 8, yy, hx + hr + 20, yy), fill='#111', width=2)
    d.text((hx + hr + 22, hy), '13.0 m', font=f(18, True), fill='#111', anchor='lm')
    ap = hr * math.sqrt(3) / 2
    d.line((hx - ap, hy + hr + 16, hx + ap, hy + hr + 16), fill='#111', width=2)
    for xx in (hx - ap, hx + ap): d.line((xx, hy + hr + 10, xx, hy + hr + 22), fill='#111', width=2)
    d.text((hx, hy + hr + 20), '11.26 m', font=f(18, True), fill='#111', anchor='mt')
    tx = x0 + 290; ty = y0 + 54
    for col, head, lines in (('#e7a46a', 'Tile', ['equilateral, 6.5 m sides', '5.63 m high', '18.3 m² (197 sq ft)']),
                             ('#e2d3b8', 'Smallest unit: 3 tiles', ['54.9 m² (591 sq ft)', 'half a hexagon']),
                             ('#f1efea', 'Hexagon: 6 tiles', ['109.8 m², two units', 'storey 3.5 m']),):
        d.rectangle((tx, ty + 5, tx + 18, ty + 23), fill=col, outline='#333'); d.text((tx + 26, ty), head, font=f(20, True), fill='#111'); ty += 27
        for ln in lines: d.text((tx + 26, ty), ln, font=f(17), fill='#333'); ty += 22
        ty += 6
    # right panel
    x = MX + MW + 60; y = MY
    d.text((x, y), 'On this level', font=f(38, True), fill='#111'); y += 56
    fc = D['functions'].get(str(k), {})
    for key, nm, c in FN:
        n = fc.get(key, 0)
        if n:
            d.rectangle((x, y + 4, x + 28, y + 28), fill=c, outline='#555'); d.text((x + 42, y), f'{n} {nm}', font=f(26), fill='#222'); y += 35
    hs = D['housing'][str(k)]
    d.text((x, y + 4), f"Housing: {hs['homes']} homes for {hs.get('people', 0)} people, {hs['beds']} dorm bunks", font=f(26, True), fill='#222'); y += 38
    pz = [pl['name'].title() for pl in D['plazas'] if pl['k0'] == k]
    if pz: d.text((x, y + 4), 'Plazas: ' + ' and '.join(pz), font=f(26, True), fill='#222'); y += 38
    st = [m for m in D['marks'] if m['kind'] == 'staff' and lvl_of_mark(m) == k]
    wt = [w for w in D.get('bathrooms', []) if w['k'] == k]; nb_ = sum(1 for w in D.get('basins', []) if w['k'] == k); ns_ = sum(1 for w in D.get('sinks', []) if w['k'] == k)
    hh = [u for u in D.get('halls', []) if u['k'] == k]
    d.text((x, y + 4), f"Residents' halls: {len(hh)}, homes on the hallway: {sum(1 for u in D.get('hall_homes', []) if u['k'] == k)}", font=f(26, True), fill='#222'); y += 38
    d.text((x, y + 4), f"Wet corners: {sum(1 for w in wt if w.get('tier') == 'BWS')} BWS, {sum(1 for w in wt if w.get('tier') == 'BW')} BW, {ns_} sinks, {nb_} hand basins", font=f(26, True), fill='#222'); y += 38
    d.text((x, y + 4), f"Staff posts: {sum(1 for m in st if m['shift'] == 'always')} always, {sum(1 for m in st if m['shift'] == 'day')} business hours", font=f(26, True), fill='#222'); y += 44
    sp = [s for s in D['stairs'] if s['k0'] <= k <= s['k1']]
    y += 14; d.text((x, y), 'Stairs here', font=f(30, True), fill='#111'); y += 42
    for s in sorted(sp, key=lambda s: s['id']):
        d.text((x, y), f"S{s['id']}  {grid(s['x'], s['y'])}   levels {s['k0']:+d} to {s['k1']:+d}" + ('  (exit)' if s['exit'] else ''), font=f(25), fill='#222'); y += 34
    bw = [b for b in D['bridges'] if b['k'] == k]
    if bw:
        y += 8; d.text((x, y), 'Bridges here', font=f(30, True), fill='#111'); y += 42
        for b in bw:
            d.text((x, y), f"over W{b['well']}  {grid((b['a'][0] + b['b'][0]) / 2, (b['a'][1] + b['b'][1]) / 2)}", font=f(25), fill='#222'); y += 34
    gq = {}
    for m in marks:
        if m['kind'] == 'guard': gq[m['squad']] = gq.get(m['squad'], 0) + 1
    if gq:
        y += 8; d.text((x, y), 'Guards here', font=f(30, True), fill='#111'); y += 42
        for sq, n in gq.items():
            d.text((x, y), f"{ {'CrewA': 'Crew A', 'CrewB': 'Crew B', 'Police': 'Police'}[sq] }: {n}", font=f(25), fill='#222'); y += 34
    if here:
        y += 8; d.text((x, y), f'Compounds here ({len(here)})', font=f(30, True), fill=CT); y += 42
        for c in sorted(here, key=lambda c: c['id']):
            fl = c['floors'][k - c['k0']]['what']
            tag = '  · street door' if c['entrance']['k'] == k else ('  · back door' if c['back'] and c['back']['k'] == k else '')
            d.text((x, y), f"C{c['id']}", font=f(22, True), fill=CT)
            d.text((x + 66, y), f"{grid(c['x'], c['y'])}  {ctitle(c)} {c['k0']:+d}..{c['k1']:+d}: {fl}{tag}", font=f(21), fill='#222'); y += 29
    y += 16
    y = stack_diagram(d, x, y, k)
    legend(d, MX, MY + MH + 56, cols=5, colw=530, rowh=37, fs=21)
    return img

def cover():
    img = Image.new('RGB', (PW, PH), 'white'); d = ImageDraw.Draw(img)
    d.rectangle((0, 0, PW, 200), fill='#2d2b28')
    d.text((MX, 28), 'Map 1 · Discrete locale', font=f(84, True), fill='#ffffff')
    d.text((MX + 1200, 46), 'the pocket city: level-by-level atlas', font=f(44), fill='#e6e1d6')
    d.text((PW - 60, 40), 'LunarStrike', font=f(34), fill='#bdb7aa', anchor='ra')
    out = Image.open(f'{OUTD}/p_outside.png').crop((200, 150, 1500, 1020)); out = out.resize((1500, int(out.height * 1500 / out.width)))
    img.paste(out, (MX, 240)); d.text((MX, 240 + out.height + 10), 'From outside, front of the liner removed', font=f(28, True), fill='#111')
    lng = Image.open(f'{OUTD}/p_long.png').crop((60, 30, 1760, 920)); lng = lng.resize((1600, int(lng.height * 1600 / lng.width)))
    img.paste(lng, (MX + 1580, 240)); d.text((MX + 1580, 240 + lng.height + 10), 'Long section along the metro line: 13 levels, the tube at level 0', font=f(28, True), fill='#111')
    y = 240 + max(out.height, lng.height) + 70
    notes = ['A drained elliptical pocket under the ice, about 112 x 88 m and 56 m tall, sealed by an insulating concrete liner.',
             'The metro crosses it north to south at level 0 in a concrete tube, the only way in or out; thermal bulkheads close both ends.',
             'Every level is a solid plate of one base tile (a 6.5 m triangle) out to the liner, 6 below the metro and 6 above, 3.5 m storeys; under the dome, low storage.',
             'Covered streets: West, Central and East Avenue on every level; Lantern Street (diagonal SW to NE) on even levels, Pump Street (SE to NW) on odd.',
             f"Two plazas and two neighbourhoods of homes on every level, trade round them. Public stairs S1 to S{len(D['stairs'])}, never at the open edge.",
             f"Each neighbourhood stacks round its residents' stair (HW, HE, every level); a residents' hallway runs from its stair hall in the seams between hexagons to {len(D.get('hall_homes', []))} homes.",
             f"{len(COMPS)} compounds (C1 to C{len(COMPS)}): a business stacked 2 to 4 floors in one hexagon with its staff quarters on top, joined by a private spiral stair.",
             f"No unit is smaller than 3 adjacent tiles (591 sq ft): {D['totals']['units']:,} units, most a half hexagon. Neighbouring units of the same trade in one hexagon share one open floor.",
             f"Homes and dorms are sized to about 150 sq ft a person: {D['totals']['homes']} homes for {D['totals']['home_people']} people, {D['totals']['dorm_beds']} dorm bunks.",
             f"Bathrooms: {sum(1 for w in D['bathrooms'] if w.get('tier') == 'BWS')} BWS where people sleep or wash, {sum(1 for w in D['bathrooms'] if w.get('tier') == 'BW')} BW in trades, {len(D.get('basins', []))} hand basins, {len(D.get('sinks', []))} utility sinks.",
             'Freight: the west side of the track is the freight dock, with three cargo doors, warehouses behind it, goods lifts to bulk stores on -1, and a customs line at each end.',
             f"Every building has two entrances from a street, plaza or alley on every floor; {D['totals']['alleys']} units are covered passages (alleys) into the inner blocks.",
             f"Level 0: only the avenues stay open-air; buildings without a street open onto public passages, {D.get('passage_width', 2.4):g} m wide, in the seams ({len(D.get('passage_doors', []))} buildings).",
             f"Air: three air plants (A1 to A3), sized so any two carry the peak load for about {D['air']['demand']['people']:,} people; page 3 has the sums.",
             'Grid squares are 10 m; letters run west to east, numbers north to south. North is up on every page. Page 2 lists every compound.']
    for n in notes: d.text((MX, y), '·  ' + n, font=f(27), fill='#222'); y += 39
    y += 20
    d.text((MX, y), 'Level index', font=f(38, True), fill='#111'); y += 56
    cols = [(MX, 'Level'), (MX + 190, 'Units'), (MX + 320, 'Homes'), (MX + 470, 'Bunks'), (MX + 600, 'Compounds'), (MX + 830, 'What is there')]
    for cx, t in cols: d.text((cx, y), t, font=f(28, True), fill='#555')
    y += 40
    for k in range(6, -7, -1):
        bits = [note(k)]
        g = [m for m in D['marks'] if m['kind'] == 'guard' and lvl_of_mark(m) == k]
        if g: bits.append(f'{len(g)} guard' + ('s' if len(g) > 1 else ''))
        sp = [s for s in D['stairs'] if s['k0'] <= k <= s['k1']]
        bits.append(f'{len(sp)} stairs')
        hs = D['housing'][str(k)]; nc = sum(1 for c in COMPS if c['k0'] <= k <= c['k1'])
        d.text((MX, y), lvname(k), font=f(28, True), fill='#111')
        for cx, v in ((MX + 190, D['rooms'][str(k)]), (MX + 320, hs['homes']), (MX + 470, hs['beds']), (MX + 600, nc)): d.text((cx, y), str(v), font=f(28), fill='#222')
        d.text((MX + 830, y), '  ·  '.join(b for b in bits if b), font=f(26), fill='#222'); y += 37
    T = D['totals']
    d.text((MX, y + 6), f"Total: {sum(D['rooms'].values())} units, {T['homes']} homes ({T['home_people']} people) and {T['dorm_rooms']} staff dorms with {T['dorm_beds']} bunks: {T['residents']:,} residents.",
           font=f(28, True), fill='#111')
    legend(d, MX + 2560, 240 + lng.height + 70, rowh=28, fs=21)
    return img

def directory():
    img = Image.new('RGB', (PW, PH), 'white'); d = ImageDraw.Draw(img)
    d.rectangle((0, 0, PW, 200), fill='#2d2b28')
    d.text((MX, 28), 'Compound directory', font=f(84, True), fill='#ffffff')
    d.text((MX + 1080, 46), f'{len(COMPS)} businesses and tenements with their own stairs', font=f(44), fill='#e6e1d6')
    d.text((PW - 60, 40), 'LunarStrike · map 1', font=f(34), fill='#bdb7aa', anchor='ra')
    y = 230
    d.text((MX, y), 'Each compound fills one hexagon for 2 to 4 floors. Its floors share a private spiral stair at the centre of the hexagon; the staff or the owner\'s family live on the top floor.', font=f(28), fill='#222'); y += 42
    d.text((MX, y), 'Only two doors lead out: the street door on the lowest floor and the back door on the top floor. Off-shift workers asleep in the bunks wake to noise.', font=f(28), fill='#222'); y += 60
    cols = [(MX, 'ID'), (MX + 100, 'Grid'), (MX + 200, 'Floors'), (MX + 390, 'Business'), (MX + 760, 'What each floor is, lowest to top'), (MX + 2330, 'Street door'), (MX + 2620, 'Back door')]
    for cx, t in cols: d.text((cx, y), t, font=f(26, True), fill='#555')
    y += 38; d.line((MX, y, PW - 60, y), fill='#999', width=2); y += 8
    rh = min(38, (PH - 80 - y) / max(1, len(COMPS)))
    for i, c in enumerate(sorted(COMPS, key=lambda c: c['id'])):
        if i % 2 == 0: d.rectangle((MX - 10, y - 3, PW - 50, y + rh - 5), fill='#f1efea')
        fl = []
        for fr in c['floors']:
            if fl and fl[-1][0] == fr['what']: fl[-1][1] += 1
            else: fl.append([fr['what'], 1])
        fls = ' / '.join(w + (f' x{n}' if n > 1 else '') for w, n in fl) + (f"  + roof terrace at {c['roof']:+d} by a back stair" if c.get('roof') is not None else '')
        e = c['entrance']; b = c['back']
        row = [(MX, f"C{c['id']}", True, CT), (MX + 100, grid(c['x'], c['y']), False, '#222'), (MX + 200, f"{c['k0']:+d} to {c['k1']:+d}", False, '#222'),
               (MX + 390, ctitle(c), True, '#222'), (MX + 760, fls, False, '#222'), (MX + 2330, f"{e['k']:+d}  {grid(e['x'], e['y'])}", False, '#222'),
               (MX + 2620, (f"{b['k']:+d}  {grid(b['x'], b['y'])}  to a {b['to']}" if b else 'none'), False, '#222')]
        for cx, t, bold, col in row: d.text((cx, y), t, font=f(23, bold), fill=col)
        y += rh
    return img

def life_support():
    A_ = D['air']; dm = A_['demand']; img = Image.new('RGB', (PW, PH), 'white'); d = ImageDraw.Draw(img)
    d.rectangle((0, 0, PW, 200), fill='#2d2b28')
    d.text((MX, 28), 'Life support: the air', font=f(84, True), fill='#ffffff')
    d.text((MX + 1060, 46), 'three air plants sized for this pocket', font=f(44), fill='#e6e1d6')
    d.text((PW - 60, 40), 'LunarStrike · map 1', font=f(34), fill='#bdb7aa', anchor='ra')
    y = 240; B = '#1f5f8f'
    def h(t):
        nonlocal y; d.text((MX, y), t, font=f(38, True), fill=B); y += 56
    def line(t, bold=False, x=MX):
        nonlocal y; d.text((x, y), t, font=f(28, bold), fill='#222'); y += 42
    h('Demand')
    line(f"Design population {dm['people']:,}: {A_['pop_hi']:,} residents (homes at about 150 sq ft a person, dorm bunks 1 each), plus 10% for metro visitors and shift crews.")
    line(f"Each person breathes in about 0.84 kg of oxygen a day and breathes out about 1.0 kg of CO2 (NASA planning figures). Peak = 1.3 x, for heavy work and crowds.")
    line(f"Oxygen: {dm['o2_nominal'] / 1000:.2f} t/day normally, {dm['o2_peak'] / 1000:.2f} t/day at peak.     CO2 to remove: {dm['co2_nominal'] / 1000:.2f} t/day normally, {dm['co2_peak'] / 1000:.2f} t/day at peak.", True)
    y += 20; h('Plants (rule: with any one plant down, the other two carry the peak)')
    cols = [(MX, 'Plant'), (MX + 140, 'Compound'), (MX + 330, 'Grid'), (MX + 450, 'Levels'), (MX + 640, 'Scrubber skids'), (MX + 900, 'CO2 removed'),
            (MX + 1170, 'Electrolysers'), (MX + 1420, 'O2 made'), (MX + 1650, 'Power (installed)'), (MX + 1960, 'LOX reserve')]
    for cx, t in cols: d.text((cx, y), t, font=f(27, True), fill='#555')
    y += 42; d.line((MX, y, MX + 2200, y), fill='#999', width=2); y += 10
    def row(vals, bold=False, fill=None):
        nonlocal y
        if fill: d.rectangle((MX - 10, y - 4, MX + 2210, y + 38), fill=fill)
        for (cx, _), v in zip(cols, vals): d.text((cx, y), v, font=f(27, bold), fill='#222')
        y += 46
    for i, p in enumerate(A_['plants']):
        row([p['id'], f"C{p['comp']}", grid(p['x'], p['y']), f"{p['k0']:+d} to {p['k1']:+d}", str(p['scrubbers']), f"{p['co2'] / 1000:.2f} t/day", str(p['stacks']),
             f"{p['o2'] / 1000:.2f} t/day", f"{p['kw']:.0f} kW", f"{p['lox']:.0f} t"], fill='#f1efea' if i % 2 == 0 else None)
    row(['All three', '', '', '', str(sum(p['scrubbers'] for p in A_['plants'])), f"{A_['co2_all'] / 1000:.2f} t/day", str(sum(p['stacks'] for p in A_['plants'])),
         f"{A_['o2_all'] / 1000:.2f} t/day", f"{A_['installed_kw']:.0f} kW", f"{A_['lox_t']:.0f} t"], True)
    ok1 = A_['co2_n1'] >= dm['co2_peak']; ok2 = A_['o2_n1'] >= dm['o2_peak']
    row(['One down', '', '', '', '', f"{A_['co2_n1'] / 1000:.2f} t/day " + ('OK' if ok1 else 'SHORT'), '', f"{A_['o2_n1'] / 1000:.2f} t/day " + ('OK' if ok2 else 'SHORT'), '', ''], True, '#e3efe5')
    row(['Peak need', '', '', '', '', f"{dm['co2_peak'] / 1000:.2f} t/day", '', f"{dm['o2_peak'] / 1000:.2f} t/day", f"{A_['power_kw']:.0f} kW average use", ''])
    u = A_['unit']
    line(f"Units: a scrubber skid (a pair of regenerating amine beds) removes {u['scrub_kg']:.0f} kg CO2/day; an electrolyser stack draws {u['stack_kw']:.0f} kW and makes {u['stack_kg']:.0f} kg O2/day.", x=MX)
    y += 20; h('If it fails')
    line(f"All scrubbers stop: CO2 climbs about {A_['co2_rise_pct_day']:.2f}% a day in the pocket's ~{A_['air_m3'] / 1000:.0f},000 m3 of air: headaches at 1% after {A_['days_to_1pct']:.1f} days, dangerous at 3% after {A_['days_to_3pct']:.0f} days.")
    line(f"All electrolysers stop: the three LOX tanks ({A_['lox_t']:.0f} t) cover {A_['lox_days']:.1f} days; after that oxygen falls slowly, about two weeks to the 16% where people struggle.")
    line("So the scrubbers are the weak point: a mission that knocks out two plants starts a clock of a few days, not minutes.")
    y += 20; h('What the plants depend on')
    line(f"Water: electrolysis splits about {A_['water_t_day']:.2f} t of meltwater a day, from the water works.     Power: about {A_['power_kw']:.0f} kW on average, {A_['installed_kw']:.0f} kW installed.")
    line("Hydrogen: about 150 kg a day comes off the electrolysers; a Sabatier reactor combines it with scrubbed CO2 to get back about half of that water, with methane drawn off as a by-product.")
    line("Algae farms take up some CO2 and give off some oxygen, and feed the fish farms; fish tanks need dissolved oxygen too, a few per cent of the town's load, inside the margin.")
    line("In the .glb each machine is an empty named LS_<plant>_<machine> with its capacity (kg_co2_per_day, kg_o2_per_day, kw, tonnes_o2), so the game can simulate the air.")
    return img

pages = [cover(), directory(), life_support()] + [level_page(k) for k in range(6, -7, -1)]
for i, p in enumerate(pages):
    p.save(f'{OUTD}/atlas_{i:02d}.png')
pages[0].save(f'{OUTD}/map01_pocket_atlas.pdf', save_all=True, append_images=pages[1:], resolution=300)
print('pages', len(pages))
