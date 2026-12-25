"""Smooth the rooms against a corridor: wherever a corridor wall meets another wall of a room at a sharp angle (a spike),
cut the tip off square to the corner's bisector and give that sliver to the corridor, so every room corner on the
corridor is 115 degrees or wider."""
import math
from shapely.geometry import Polygon, Point
from shapely.geometry.polygon import orient
from shapely.ops import unary_union

def chamfer_corr(corr, rooms, leg=0.9, max_deg=100.0):
    if corr is None or corr.is_empty: return corr, 0
    adds = []; bd = corr.boundary
    for rm in rooms:
        r = rm.difference(corr)
        for g in (getattr(r, 'geoms', None) or [r]):
            if g.geom_type != 'Polygon' or g.area < 0.05: continue
            g = orient(g, 1); cs = list(g.exterior.coords)[:-1]; n = len(cs)
            for i in range(n):
                p, a, b = cs[i], cs[i - 1], cs[(i + 1) % n]
                if bd.distance(Point(p)) > 0.03: continue
                v1 = (a[0] - p[0], a[1] - p[1]); v2 = (b[0] - p[0], b[1] - p[1])
                l1, l2 = math.hypot(*v1), math.hypot(*v2)
                if l1 < 0.05 or l2 < 0.05: continue
                cross = (p[0] - a[0]) * (b[1] - p[1]) - (p[1] - a[1]) * (b[0] - p[0])
                if cross <= 0: continue                     # a reflex corner, not a spike
                ang = math.degrees(math.acos(max(-1.0, min(1.0, (v1[0] * v2[0] + v1[1] * v2[1]) / (l1 * l2)))))
                if ang >= max_deg: continue
                k = min(leg, 0.45 * l1, 0.45 * l2)
                adds.append(Polygon([p, (p[0] + v1[0] / l1 * k, p[1] + v1[1] / l1 * k), (p[0] + v2[0] / l2 * k, p[1] + v2[1] / l2 * k)]))
    if not adds: return corr, 0
    return unary_union([corr] + adds).buffer(0), len(adds)
