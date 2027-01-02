"""Build the bilingual, offline Rubi explorer from a complete PlantGeom sweep."""
import base64
import itertools
import struct
from build_canopy import build_canopy
import json
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent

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

PARAMETERS = ("pivot", "bend", "cap", "strain", "weight")
METRICS = ("hits", "fruits", "moved", "rotated", "bent", "peak", "rms", "actual_strain", "fraction", "penalty")
# Each frame and its profile view stay unchanged as parameters change.
SCENES = [
    ("voisinage", [20862,20883,18913], [-107,21,-49,14]),
    ("rotation",  [20862,20883],       [-120,25,95,21]),
    ("flexion",   [14690,16367],       [-111,22,44,12]),
]

def pair_set(pairs):
    return {tuple(sorted(pair)) for pair in pairs}

def build_data(sweep, organs):
    initial = pair_set(sweep["initial"])
    if len(initial)!=29:
        raise ValueError(f"Expected 29 original Rubi contacts, got {len(initial)}")
    rows=sweep["runs"]
    ticks = [sorted({r[k] for r in rows}) for k in PARAMETERS]
    keys = [tuple(r[k] for k in PARAMETERS) for r in rows]
    if len(set(keys))!=len(keys) or set(keys)!=set(itertools.product(*ticks)):
        raise ValueError("Missing or repeated combination in the supplied grid")
    leaves=sorted({i for _,ids,_ in SCENES for i in ids})
    originals={}
    n_leaf=n_fruit=0
    with organs.open() as stream:
        for line in stream:
            organ=json.loads(line)
            if organ["type"]=="Leaf":
                n_leaf+=1
                if organ["id"] in leaves:
                    originals[organ["id"]]=organ
            if organ["type"]=="Fruit": n_fruit+=1
    if n_leaf!=2618 or n_fruit!=603:
        raise ValueError((n_leaf,n_fruit))
    faces=originals[leaves[0]]["faces"]
    for i in leaves:
        m=originals[i]
        if len(m["verts"])!=171 or m["faces"]!=faces:
            raise ValueError(f"Unexpected Rubi topology on {i}")
    # Deduplicate exact IEEE 754 coordinates. JS only decodes stored positions.
    poses=[]
    lookup={}
    def pose(v):
        if len(v)!=171 or any(len(x)!=3 or not all(map(math.isfinite,x)) for x in v):
            raise ValueError("Invalid vertex array")
        key=struct.pack('<513d',*itertools.chain.from_iterable(v))
        if key not in lookup:
            lookup[key]=len(poses)
            poses.append([[x*100 for x in p] for p in v])
        return lookup[key]
    base=[pose(originals[i]["verts"]) for i in leaves]
    traces=[]
    cache={}
    def local_traces(which,hits):
        by_id=dict(zip(leaves,which))
        answer=[]
        for _,ids,_ in SCENES:
            local=[]
            for a,b in itertools.combinations(ids,2):
                k=by_id[a],by_id[b]
                if k not in cache:
                    parts=[dict(before=poses[j],faces=faces,role='blade') for j in k]
                    lines=segments(parts,'before')
                    cache[k]=-1
                    if lines:
                        cache[k]=len(traces)
                        traces.append(lines)
                t=cache[k]
                hit=tuple(sorted((a,b))) in hits
                if hit != (t>=0):
                    raise ValueError(f'Contact and trace disagree on {a}, {b} for poses {k}')
                if hit:local.append(t)
            answer.append(local)
        return answer
    first=local_traces(base,initial)
    states=[]
    for row in sorted(rows,key=lambda x:tuple(x[k] for k in PARAMETERS)):
        hits=pair_set(row["remaining"])
        if len(hits)!=row["hits"] or not hits<=initial:
            raise ValueError("Inconsistent remaining pairs")
        moved={o["id"]:o["verts"] for o in row["meshes"]}
        indices=[pose(moved[i]) if i in moved else orig for i,orig in zip(leaves,base)]
        states.append(dict(params=[row[k] for k in PARAMETERS],poses=indices,lines=local_traces(indices,hits),
                           **{k:row[k] for k in METRICS}))
    scenes=[]
    for name,ids,(az,el,az2,el2) in SCENES:
        scenes.append(dict(id=name,ids=ids,camera=dict(az=az,el=el,profile=[az2,el2])))
    print(f'{len(states)} exact runs, {len(poses)} unique meshes, {len(traces)} distinct traces')
    return dict(scenes=scenes,parameterNames=PARAMETERS,ticks=ticks,states=states,leaves=leaves,
                initial=len(initial),base=base,faces=faces,first=first,traces=traces,
                blob=base64.b64encode(b"".join(lookup)).decode("ascii"))

def add_canopy(data,organs,canopy):
    data['canopy']=build_canopy(organs,canopy)
    if len(data['states'])!=len(data['canopy']['runs']):
        raise ValueError('Run count mismatch between the local and tree views')
    for s,(params,hits,moved) in zip(data['states'],data['canopy']['runs']):
        if s['params']!=list(params) or len(hits)!=s['hits'] or len(moved)!=s['moved']:
            raise ValueError('Inconsistent whole-tree overview')
    return (HERE/'canopy.js').read_text()

def page(data,lang,canopy_js=''):
    fr=lang=='fr'
    js='\n'.join([(HERE/'controls.js').read_text(),canopy_js,(HERE/'view.js').read_text()])
    serial=json.dumps(data,ensure_ascii=False,separators=(',',':'),allow_nan=False).replace('<','\\u003c')
    return ((HERE/'template.html').read_text().replace('@LANG@',lang)
        .replace('@CLASS@','standalone' if fr else 'embed')
        .replace('@TITLE@','Quel déplacement pour éviter les contacts ?' if fr else 'Leaf movement and contact avoidance')
        .replace('@CSS@',(HERE/'view.css').read_text()).replace('@JS@',js).replace('@SCENES@',serial))
