from common import *
TITLE = 'Restaurant hexagon'; SUB = 'a noodle bar on one whole hexagon floor: kitchen to the back, dining to the front'
OUT = 'restaurant hexagon detail'
COL = dict(BASECOL, kitchen='#d7dde0', line='#4f5a66', hood='#4f5a66', steel='#aeb7bf', cooler='#c3d3dc', shelf='#8d8a86', bar='#6b4226',
           host='#8a5a3c', planter='#5f7d4f', window='#9fc7d6')
KY = -1.6                                  # the kitchen wall runs east-west at y = KY
I = []                                     # (kind, polygon, z0, z1)
L = []                                     # callouts: (point, label point, text)
# kitchen floor and equipment
I.append(('kitchen', [(-AP, KY), (AP, KY), V(5), V(4), V(3)], 0.0, 0.02))
for s0, s1, lab in ((0.4, 1.4, None), (1.5, 2.5, None), (2.6, 3.6, None), (3.7, 4.7, None)):
    I.append(('line', on_wall(3, s0, s1, 0.85), 0.0, 0.9))            # wok burners and the range along the south-west wall
I.append(('hood', on_wall(3, 0.3, 4.8, 1.0, 0.0), 2.2, 2.6))
L.append((along_wall(3, 2.5, 0.5)[0], (-8.8, -5.4), 'cook line: wok burners and range, hood over'))
I.append(('steel', on_wall(4, 2.2, 5.4, 0.75), 0.0, 0.9))                # prep tables along the south-east wall
L.append((along_wall(4, 3.8, 0.4)[0], (8.8, -6.0), 'prep tables'))
I.append(('cooler', box(-1.0, 1.0, -5.4, -3.8), 0.0, 2.4))                # walk-in cold room at the back
L.append(((0.0, -4.6), (8.8, -7.0), 'walk-in cold room (fish, broth, noodles)'))
I.append(('steel', box(-0.7, 0.6, -2.45, -1.75), 0.0, 0.9)); I.append(('steel', box(0.7, 1.9, -2.45, -1.75), 0.0, 0.9))
L.append(((0.0, -2.1), (8.8, -3.0), 'sink and dish station on the riser'))
I.append(('shelf', on_wall(4, 5.55, 6.4, 0.5), 0.0, 2.0))      # dry store by the service door
L.append((along_wall(4, 6.0, 0.3)[0], (8.8, -4.6), 'dry store'))
# the counter on the kitchen wall: a bar to the west, the pass to the east
I.append(('bar', box(-4.8, -1.2, KY, KY + 0.6), 0.0, 1.05))
for i in range(5): I.append(('stool', rect(-4.4 + 0.75 * i, KY + 1.05, 0.38, 0.38), 0.0, 0.75))
L.append(((-3.0, KY + 0.3), (-8.8, -0.9), 'noodle bar: 5 stools at the counter'))
I.append(('steel', box(1.4, 3.4, KY - 0.15, KY + 0.15), 1.0, 1.1))
L.append(((2.4, KY), (8.8, -1.2), 'the pass, heat lamps over'))
# customer WC on the riser, opening to the dining room
I.append(('wet', box(-0.95, 0.95, KY + 0.06, 0.4), 0.0, 0.03)); I.append(('wc', box(-0.45, 0.0, KY + 0.15, KY + 0.75), 0.0, 0.45))
I.append(('basin', box(0.35, 0.85, -0.6, -0.25), 0.75, 0.9))
L.append(((-0.5, -0.2), (-8.8, 0.3), 'customer WC on the shared riser'))
# dining room
def table4(cx, cy):
    I.append(('table', box(cx - 0.6, cx + 0.6, cy - 0.4, cy + 0.4), 0.0, 0.75))
    for dx, dy in ((-0.3, -0.62), (0.3, -0.62), (-0.3, 0.62), (0.3, 0.62)): I.append(('chair', rect(cx + dx, cy + dy, 0.4, 0.4), 0.0, 0.45))
def table2(cx, cy):
    I.append(('table', box(cx - 0.35, cx + 0.35, cy - 0.35, cy + 0.35), 0.0, 0.75))
    for dy in (-0.55, 0.55): I.append(('chair', rect(cx, cy + dy, 0.4, 0.4), 0.0, 0.45))
for x_, y_ in ((-2.7, 1.5), (2.7, 1.5), (0.0, 2.3)): table4(x_, y_)
for x_, y_ in ((-3.1, 3.75), (-1.4, 4.75), (3.1, 3.75), (1.4, 4.75)): table2(x_, y_)
L.append(((-2.7, 1.5), (-8.8, 2.2), 'dining: 3 tables for four, 4 for two'))
I.append(('host', box(-5.1, -4.6, 2.3, 3.0), 0.0, 1.1))
L.append(((-4.85, 2.65), (-8.8, 3.2), 'host stand and the menu board'))
L.append(((-AP, -0.3), (-8.8, -1.6), 'street window: noodles served out to the street'))
I.append(('planter', box(-0.6, 0.6, 5.4, 5.7), 0.0, 0.6))
# doors in the outer walls: (edge, position 0..1 along it, width, label)
DOORS = [(2, 0.30, 1.1, 'front door (street)', 1.2), (5, 0.70, 1.1, 'second door (east street)', 1.8), (5, 0.17, 1.2, 'service door: deliveries, staff, bins', -2.4)]
WINDOWS = [(2, 0.63, 1.8)]
RISER_LY = -0.5
# inner walls: (from, to, thickness, [(position 0..1, width)])
WALLS = [((-AP, KY), (-4.95, KY), IW, []), ((-1.1, KY), (1.2, KY), IW, []), ((3.6, KY), (AP, KY), IW, [(0.55, 0.9)]),
         ((-0.95, KY + 0.06), (-0.95, 0.4), IW, []), ((0.95, KY + 0.06), (0.95, 0.4), IW, [(0.75, 0.7)]), ((-0.95, 0.4), (0.95, 0.4), IW, [])]
L.append(((4.4, KY), (8.8, 0.2), 'swing door, kitchen to dining'))
RISER = (0.0, KY + 0.12)
ZONES = [((0.0, 3.75), 'DINING', '28 seats · 720 sq ft'), ((-3.0, -2.8), 'KITCHEN', '400 sq ft')]
NOTES = ['One restaurant on a whole hexagon floor (two units of the same trade share one open floor): 109.8 m² (1,181 sq ft).',
         'Kitchen at the back, about a third of the floor, on the riser at the centre: sink, dish station and the customer WC share it.',
         'Cook line of wok burners and a range along the south-west wall under a hood; the hood draws through grease filters into the riser’s exhaust duct, on to the air plant.',
         'Walk-in cold room for fish from the farms, broth and fresh noodles; dry store by the service door.',
         'Two customer doors on the two streets and a service door for deliveries, staff and bins: every door at street level.',
         'Dining: a 5-stool noodle bar on the kitchen wall, 3 tables for four and 4 for two: 28 seats, about 2.5 m² a seat.',
         'A street window serves noodles straight out to passers-by, the classic stall front of the avenues.']
