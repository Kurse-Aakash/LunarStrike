"""Refresh the slicer's data.json from the map's tiles.json and mapdata.json (tile uses, units, zones, people; the
residents' hallways and doors; the public passages and their doors)."""
import json, sys
from shapely.geometry import Polygon, LineString
R = sys.argv[1] if len(sys.argv) > 1 else '/home/claude/lunarstrike/maps/map01_pocket/'
OUT = sys.argv[2] if len(sys.argv) > 2 else '/home/claude/blk/iso/data.json'
d = json.load(open(OUT)); T = json.load(open(R + 'tiles.json'))['tiles']; M = json.load(open(R + 'mapdata.json'))
uses = d['uses']
assert len(T) == len(d['tiles'])
for i, t in enumerate(T):
    assert d['tiles'][i][0] == t['k'] and d['tiles'][i][2] == t['t']
    if t['use'] not in uses: uses.append(t['use'])
    d['tiles'][i][3] = uses.index(t['use']); d['tiles'][i][4] = t['unit'] if t['unit'] is not None else -1
    d['tiles'][i][5] = t['zone'] if t['zone'] is not None else -1; d['tiles'][i][6] = t['people']
d['uses'] = uses
fl = []
for h in M['hallway_floor']:
    g = Polygon(h['pts'], h['holes'])
    for hh in [x for x in M['hallways'] if x['k'] == h['k']]:
        sg = [s for s in hh['seams'] if g.buffer(0.05).intersects(LineString(s))]
        if sg: fl.append([h['k'], hh['zone'], sg, h['pts'], h['holes']])
d['hallfloor'] = fl
d['halls'] = [[h['k'], h['zone'], h['seams']] for h in M['hallways']]
d['lobbies'] = [[l['k'], l['x'], l['y'], l['r']] for l in M['hall_lobbies']]
d['hall_homes'] = [[h['k'], h['x'], h['y']] for h in M['hall_homes']]
d['zones'] = [[z['k'], z['zone'], round(z['x'], 2), round(z['y'], 2)] for z in M['home_zones']]
d['hwdoors'] = [[x['k'], x['x'], x['y'], 1 if x['to'] == 'street' else 0, 1.2 if x['to'] == 'street' else 0.9] for x in M['hallway_doors'] if x['to'] != 'hall']
d['passages'] = [[g['k'], g['pts'], g['holes']] for g in M.get('passages', [])]
d['pdoors'] = [[x['k'], x['x'], x['y']] for x in M.get('passage_doors', [])]
json.dump(d, open(OUT, 'w'), separators=(',', ':'))
print('slicer data: hallway floors', len(fl), 'passages', len(d['passages']), 'passage doors', len(d['pdoors']))
