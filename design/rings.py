import math,json
from shapely.geometry import Polygon
def bez(p0,p1,p2,p3,n=120):
    return [tuple((1-t)**3*a+3*(1-t)**2*t*b+3*(1-t)*t*t*c+t**3*d for a,b,c,d in zip(p0,p1,p2,p3)) for t in [i/n for i in range(n)]]
R=[((512,352),(556,252),(650,196),(744,204)),((744,204),(872,216),(946,330),(924,462)),((924,462),(898,622),(716,756),(512,884))]
right=[p for s in R for p in bez(*s)]+[(512,884)]
left=[(1024-x,y) for x,y in reversed(right)][1:-1]
P=Polygon(right+left)
def ring(d):
    q=P.buffer(-d,quad_segs=48,join_style=1)
    # soften the cleft and tip a little so every band has the same corner feel
    q=q.buffer(-10,quad_segs=48).buffer(20,quad_segs=48).buffer(-10,quad_segs=48)
    c=list(q.exterior.coords)[:-1]
    if q.exterior.is_ccw: pass
    # start at the cleft: point on x≈512 with the smallest y
    k=min((i for i in range(len(c)) if abs(c[i][0]-512)<6),key=lambda i:c[i][1],default=min(range(len(c)),key=lambda i:abs(c[i][0]-512)+ (0 if c[i][1]<600 else 1e4)))
    c=c[k:]+c[:k]
    if c[40][0]<512: c=[c[0]]+c[:0:-1]
    return 'M'+'L'.join(f'{x:.1f} {y:.1f}' for x,y in c)+'Z'
def small(k,cx,cy):
    q=right+left
    return 'M'+'L'.join(f'{cx+(x-512)*k:.1f} {cy+(y-540)*k:.1f}' for x,y in q)+'Z'
json.dump({'a':ring(0),'b':ring(108),'c':small(.205,512,606)},open('rings.json','w'))
