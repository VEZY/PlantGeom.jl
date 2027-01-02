"""Pack the overview of Rubi from triangular meshes and measured contacts.

Run with Python 3 and the standard library only:
    python3 build_canopy.py organes.jsonl canopy.json canopy-data.json

The reduced surfaces are for drawing only. All movement and contact flags
come from the corresponding full-resolution PlantGeom runs.
"""

import argparse
import base64
import json
import math
from pathlib import Path
import struct

PARAMS = ('pivot', 'bend', 'cap', 'strain', 'weight')
UNIT = 10_000  # 0.1 mm per unit with coordinates in metres
AGES = {'young': 0, 'blade': 1, 'old': 2}


def sample_grid():
    """Keep both margins and the midrib. Base and tip taper to one point."""
    chosen = [4]
    triangles = [[0, 1, 2], [0, 2, 3]]
    for row in (2, 4, 6, 8, 10, 12, 15):
        first = len(chosen)
        chosen.extend(9 * row + k for k in (0, 4, 8))
        if first > 1:
            for i in (first - 3, first - 2):
                triangles.extend(([i, i + 3, i + 1], [i + 1, i + 3, i + 4]))
    n = len(chosen)
    triangles.extend(([n - 3, n, n - 2], [n - 2, n, n - 1]))
    chosen.append(166)
    return chosen, triangles


def pack(values):
    coords = [round(x * UNIT) for x in values]
    return struct.pack('<%dh' % len(coords), *coords)


def build_canopy(organes, canopy):
    """Return a JSON-serializable overview from the source paths."""
    chosen, triangles = sample_grid()
    unique = {}
    leaves, fruit = {}, bytearray()
    ages = []

    def store(mesh):
        v = mesh['verts']
        if len(v) != 171 or any(len(p) != 3 for p in v):
            raise ValueError(f"Expected a grid of 19 by 9 points for leaf {mesh['id']}")
        packed = pack(x for i in chosen for x in v[i])
        return unique.setdefault(packed, len(unique))

    with Path(organes).open(encoding='utf-8') as stream:
        for line in stream:
            obj = json.loads(line)
            if obj['type'] == 'Leaf':
                if obj['id'] in leaves:
                    raise ValueError('Duplicate leaf identifier')
                leaves[obj['id']] = store(obj)
                ages.append(AGES[obj['material']])
            elif obj['type'] == 'Fruit':
                pts = obj['verts']
                center = [sum(v)/len(v) for v in zip(*pts)]
                radius = sum(math.dist(p, center) for p in pts) / len(pts)
                fruit.extend(pack([*center, radius if obj['material'] == 'redfruit' else -radius]))
    if (len(leaves), len(fruit)) != (2618, 603 * 8):
        raise ValueError('Expected 2,618 leaf blades and 603 cherries for Rubi')
    slot = {key: i for i, key in enumerate(leaves)}

    def pairs(ids):
        answer = sorted({tuple(sorted((slot[i], slot[j]))) for i, j in ids})
        if len(answer) != len(ids) or any(i == j for i, j in answer):
            raise ValueError('Invalid leaf pairs')
        return answer

    sweep = json.loads(Path(canopy).read_text(encoding='utf-8'))
    initial = pairs(sweep['initial'])
    runs = []
    seen = set()
    for trial in sorted(sweep['runs'], key=lambda t: tuple(t[k] for k in PARAMS)):
        key = tuple(trial[k] for k in PARAMS)
        if key in seen:
            raise ValueError(f'Duplicate parameter set {key}')
        seen.add(key)
        modified = {slot[m['id']]: store(m) for m in trial['meshes']}
        remaining = pairs(trial['remaining'])
        if len(modified) != trial['moved'] or len(remaining) != trial['hits']:
            raise ValueError(f'Inconsistent trial counts at {key}')
        if not set(remaining).issubset(initial):
            raise ValueError(f'Unexpected new leaf contact at {key}')
        hits = [j for j, pair in enumerate(initial) if pair in remaining]
        runs.append([key, hits, sorted(modified.items())])

    def encode(blob):
        return base64.b64encode(blob).decode('ascii')

    return dict(scale=100 / UNIT, samples=len(chosen), faces=triangles,
                ids=list(leaves), base=list(leaves.values()), ages=ages,
                initial=initial, runs=runs, leaves=encode(b''.join(unique)),
                fruit=encode(fruit))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('organes', type=Path)
    parser.add_argument('canopy', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    data = build_canopy(args.organes, args.canopy)
    args.output.write_text(json.dumps(data, separators=(',', ':'), allow_nan=False),
                           encoding='utf-8')
    print(f"{len(data['runs'])} runs, {args.output.stat().st_size} bytes")
