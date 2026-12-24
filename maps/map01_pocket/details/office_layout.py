from common import *
TITLE = 'Office hexagon'; SUB = "one firm's floor: a hiring agency, a freight forwarder or a data broker"
OUT = 'office hexagon detail'
COL = dict(BASECOL, desk='#c8b28e', glass='#9fc7d6', cabinet='#5d6f7f', printer='#3f4a52', sofa='#7d8a6a', rug='#d6cbb5', safe='#3a3a3a')
I = []; L = []
# the two bathrooms at the centre, back to back on the riser (as in the dorm)
for sx in (-1, 1):
    I.append(('wet', [(0.0, 0.0), (sx * 2.598, -1.5), (0.0, -3.0)], 0.0, 0.03))
    I.append(('wc', box(min(0, sx * 0.42), max(0, sx * 0.42), -1.0, -0.45), 0.0, 0.45))
    I.append(('basin', rect(sx * 1.78, -1.5, 0.45, 0.35, -30 * sx), 0.75, 0.9))
L.append(((-0.8, -1.4), (-8.8, -1.4), 'two WCs back to back on the riser'))
# reception by the front door
I.append(('counter', box(-4.6, -4.0, -0.9, 0.5), 0.0, 1.05)); I.append(('chair', rect(-3.6, -0.2, 0.45, 0.45), 0.0, 0.45))
L.append(((-4.3, -0.2), (-8.8, 0.15), 'reception'))
I.append(('sofa', on_wall(2, 0.2, 1.2, 0.7), 0.0, 0.45))
L.append(((-5.2, 2.55), (-8.8, 2.9), 'waiting bench'))
# open plan: two clusters of four desks, two desks along the south-east wall
def cluster(cx, cy):
    for dx in (-0.7, 0.7):
        for dy, cdy in ((-0.35, -0.95), (0.35, 0.95)):
            I.append(('desk', box(cx + dx - 0.7, cx + dx + 0.7, cy + dy - 0.35, cy + dy + 0.35), 0.0, 0.74)); I.append(('chair', rect(cx + dx, cy + cdy, 0.45, 0.45), 0.0, 0.45))
cluster(-1.9, 1.7); cluster(1.9, 1.7)
L.append(((-1.9, 1.7), (-8.8, 1.7), 'open plan: desks in fours'))
for s0 in (2.2, 3.8):
    I.append(('desk', on_wall(4, s0, s0 + 1.4, 0.7), 0.0, 0.74))
    (cx, cy), ang = along_wall(4, s0 + 0.7, 1.15); I.append(('chair', rect(cx, cy, 0.45, 0.45, ang), 0.0, 0.45))
L.append((along_wall(4, 3.6, 0.4)[0], (8.8, -6.0), 'two desks on the back wall'))
# records and the printer along the south-west wall, the safe in the corner
I.append(('cabinet', on_wall(3, 1.0, 3.4, 0.5), 0.0, 1.9)); I.append(('printer', on_wall(3, 3.6, 4.4, 0.6), 0.0, 1.0)); I.append(('safe', on_wall(3, 4.6, 5.3, 0.6), 0.0, 1.2))
L.append((along_wall(3, 2.2, 0.3)[0], (-8.8, -5.2), 'records cabinets'))
L.append((along_wall(3, 4.0, 0.3)[0], (-8.8, -6.2), 'printer'))
L.append((along_wall(3, 4.95, 0.3)[0], (-8.8, -7.2), 'safe: cash, chips, contracts'))
# kitchenette on the east wall
I.append(('counter', box(AP - 0.65, AP - 0.05, -2.6, -0.9), 0.0, 0.9)); I.append(('fridge', box(AP - 0.65, AP - 0.05, -0.8, -0.2), 0.0, 1.4))
L.append(((AP - 0.35, -1.75), (8.8, -2.3), 'kitchenette and fridge'))
# the boss's office and the meeting room behind glass, in the north corner
GY = 3.65
I.append(('rug', box(-2.4, -0.4, GY + 0.2, 4.9), 0.0, 0.01))
I.append(('desk', box(-2.6, -1.0, GY + 0.55, GY + 1.3), 0.0, 0.74)); I.append(('chair', rect(-1.8, GY + 1.65, 0.5, 0.5), 0.0, 0.5))
I.append(('chair', rect(-2.2, GY + 0.25, 0.45, 0.45), 0.0, 0.45)); I.append(('chair', rect(-1.4, GY + 0.25, 0.45, 0.45), 0.0, 0.45))
L.append(((-1.8, GY + 0.9), (-8.8, 4.6), "the boss's office"))
I.append(('table', box(0.5, 1.9, GY + 0.4, GY + 1.1), 0.0, 0.74))
for x_ in (0.85, 1.55):
    for dy in (0.1, 1.4): I.append(('chair', rect(x_, GY + dy, 0.42, 0.42), 0.0, 0.45))
L.append(((1.2, GY + 0.75), (8.8, 4.6), 'meeting room for four'))
DOORS = [(2, 0.30, 1.1, 'front door (street)'), (5, 0.70, 1.0, 'second door (east street)')]
WALLS = [((wall_y(1, GY), GY), (0.0, GY), 0.08, [(0.25, 0.9)]), ((0.0, GY), (wall_y(0, GY), GY), 0.08, [(0.2, 0.9)]),
         ((0.0, GY), (0.0, 6.5), 0.1, []), ((-2.598, -1.5), (0.0, -3.0), IW, [(0.5, 0.75)]), ((2.598, -1.5), (0.0, -3.0), IW, [(0.5, 0.75)]),
         ((0.0, 0.0), (0.0, -3.0), IW, [])]
GLASS = [0, 1, 2]                      # these walls are glazed
L.append(((-AP + 2.2, GY), (-8.8, 3.75), 'glass partitions'))
RISER = (0.0, -0.25)
ZONES = [((-3.4, -2.6), 'OPEN PLAN', '11 desks · 1,181 sq ft floor')]
NOTES = ["One firm on a whole hexagon floor: 109.8 m² (1,181 sq ft) for 11 people, about 107 sq ft a head.",
         'Reception and a waiting bench by the street door; a second door on the other street.',
         'Open plan in the middle: two clusters of four desks and two desks on the back wall.',
         "In the north corner, behind glass: the boss's office and a meeting room for four. Partitions here ignore the tile grid.",
         'Records cabinets, a printer and a safe along the south-west wall: what a raid on a data broker or a hiring agency is after.',
         'Two WCs back to back on the riser at the centre, and a kitchenette on the east wall.',
         'The same plan suits a freight forwarder, a mining company office, a notary or a moneylender.']
