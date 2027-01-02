"""Generate the self-contained bending example from PlantGeom results.

    python3 build_tips.py tips.json
    python3 build_tips.py tips.json --lang fr --standalone -o Rubi-Elasticite-3D.html

Keep tips.html, tips.css, tips.js and rubi.json beside this script.
All coordinates are in centimetres. The input file records the two meshes
and their peak displacements for each stiffness and angular limit.
"""

import argparse
import base64
import json
import math
from pathlib import Path
import struct

HERE = Path(__file__).resolve().parent
RATIOS = [0.1, 0.3, 1, 3, 10]
ANGLES = [0, 5, 10, 20, 30, 45, 60]
COLUMNS = 9


def pack_tail(points, original):
    """Reuse the unmodified base and keep every changed vertex at full precision."""
    start = next((i for i, p in enumerate(points) if p != original[i]), len(points))
    raw = b''.join(struct.pack('<3d', *p) for p in points[start:])
    return base64.b64encode(raw).decode('ascii')


def faces(n):
    if n < COLUMNS * 2 or n % COLUMNS:
        raise ValueError('Expected complete rows of nine vertices')
    return [[i + d for d in tri]
            for i in range(n - COLUMNS) if i % COLUMNS != COLUMNS - 1
            for tri in ((0, COLUMNS, 1), (1, COLUMNS, COLUMNS + 1))]


# The original mesh viewer uses edge/triangle intersections for the red trace.
def sub(a,b):
    return (a[0]-b[0], a[1]-b[1], a[2]-b[2])

def cross(a,b):
    return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])

def dot(a,b):
    return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]

def box(p):
    x,y,z=zip(*p)
    return min(x),max(x),min(y),max(y),min(z),max(z)

def touches(a,b):
    return a[0]<=b[1] and b[0]<=a[1] and a[2]<=b[3] and b[2]<=a[3] and a[4]<=b[5] and b[4]<=a[5]

def cross_edges(a,b):
    # Möller–Trumbore intersections with an interior or boundary edge segment.
    p,q,r=b
    u,v=sub(q,p),sub(r,p)
    eps=1e-10
    for i,x in enumerate(a):
        d=sub(a[i-1],x)
        h=cross(d,v)
        det=dot(u,h)
        if abs(det)<1e-15:continue
        rel=sub(x,p)
        w=dot(rel,h)/det
        if w < -eps or w > 1+eps:continue
        h2=cross(rel,u)
        z=dot(d,h2)/det
        if z < -eps or w+z>1+eps:continue
        t=dot(v,h2)/det
        if -eps<=t<=1+eps:
            yield [x[j]+t*d[j] for j in range(3)]

def mesh(o,k):
    v=o.get(k,o['before'])
    triangles=[[v[i] for i in f] for f in o['faces']]
    return box(v),[(box(t),t) for t in triangles]

def segments(organs,k):
    # Intersections are shown for the focal surfaces only. Background organs
    # affect occlusion but do not participate in this diagnostic.
    parts=[(o['role'],*mesh(o,k)) for o in organs if o['role']!='context']
    lines=[]
    for i,(role1,b1,t1) in enumerate(parts):
        for role2,b2,t2 in parts[:i]:
            if role1==role2=='fruit':continue
            if not touches(b1,b2):continue
            local=[t for t in t2 if touches(t[0],b1)]
            for a,x in t1:
                if not touches(a,b2):continue
                for b,y in local:
                    if not touches(a,b):continue
                    p=list(cross_edges(x,y))+list(cross_edges(y,x))
                    if len(p)<2:continue
                    m=max((math.dist(v,w),v,w) for j,v in enumerate(p) for w in p[:j])
                    if m[0]>1e-7:lines.append([m[1],m[2]])
    return lines


def make_grid(data):
    runs = {(t['ratio'], t['angle']): t for t in data['runs']}
    if len(runs) != len(data['runs']) or set(runs) != {(r, a) for r in RATIOS for a in ANGLES}:
        raise ValueError('Expected one result per stiffness and angle')
    original = runs[RATIOS[0], 0]['verts']
    if len(original) != 2 or len(original[0]) != len(original[1]):
        raise ValueError('The example needs two blades with matching grid sizes')
    triangles = faces(len(original[0]))

    def trace(vertices):
        return segments([dict(role='blade', before=v, faces=triangles) for v in vertices], 'before')

    # Share both the topology and any repeated PlantGeom solutions across runs.
    tails, states = {}, []
    initial = trace(original)
    if not initial:
        raise ValueError('The undeformed blades should intersect')
    for ratio in RATIOS:
        for angle in ANGLES:
            run = runs[ratio, angle]
            verts = run['verts']
            if angle == 0 and verts != original:
                raise ValueError('All zero-angle runs need to have the original geometry')
            if len(verts) != 2 or len(run['mm']) != 2 or run['hits'] not in (0, 1):
                raise ValueError('Unexpected fields in run %s' % ((ratio, angle),))
            ids = []
            for v, base, mm in zip(verts, original, run['mm']):
                if len(v) != len(base) or any(len(p) != 3 or not all(map(math.isfinite, p)) for p in v):
                    raise ValueError('Invalid mesh geometry')
                peak = 10 * max(math.dist(p, q) for p, q in zip(v, base))
                if not math.isclose(peak, mm, abs_tol=1e-8):
                    raise ValueError('Displacement does not match mesh geometry')
                key = pack_tail(v, base)
                ids.append(tails.setdefault(key, len(tails)))
            state = dict(ratio=ratio, angle=angle, hits=run['hits'], mm=run['mm'], shapes=ids)
            if verts != original:
                lines = trace(verts)
                if bool(lines) != bool(run['hits']):
                    raise ValueError('Check the intersection at %s' % ((ratio, angle),))
                if lines:
                    state['lines'] = lines
            elif not run['hits']:
                raise ValueError('The original surfaces intersect')
            states.append(state)
    return dict(ratios=RATIOS, angles=ANGLES, original=original, lines=initial,
                faces=triangles, cols=COLUMNS, tails=list(tails), states=states)


def render(data, lang, standalone):
    rubi = json.loads((HERE / 'rubi.json').read_text(encoding='utf-8'))
    for part in [rubi, *rubi['organs']]:
        for key in ('label', 'caption'):
            if key in part:
                part[key] = part[key][lang]
    payload = json.dumps(dict(grid=make_grid(data), rubi=rubi),
                         ensure_ascii=False, separators=(',', ':'), allow_nan=False)
    title = 'Flexion locale des limbes' if lang == 'fr' else 'Local bending of leaf blades'
    return ((HERE / 'tips.html').read_text(encoding='utf-8')
            .replace('@LANG@', lang).replace('@TITLE@', title)
            .replace('@CLASS@', 'standalone' if standalone else 'embed')
            .replace('@CSS@', (HERE / 'tips.css').read_text(encoding='utf-8'))
            .replace('@JS@', (HERE / 'tips.js').read_text(encoding='utf-8'))
            .replace('@DATA@', payload.replace('<', r'\u003c')))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('-o', '--output', type=Path, default=Path('index.html'))
    parser.add_argument('--lang', choices=('en', 'fr'), default='en')
    parser.add_argument('--standalone', action='store_true')
    args = parser.parse_args()
    source = json.loads(args.source.read_text(encoding='utf-8'))
    args.output.write_text(render(source, args.lang, args.standalone), encoding='utf-8')
