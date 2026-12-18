"""Recompute the display groups from the installed AMAPsim SMB directory.

Run python3 dev/check_aliases.py /path/to/installed/drawings.
Uses only the Python standard library. No drawing or metadata is modified.
"""
import argparse
import csv
import math
import struct
from collections import Counter, defaultdict
from pathlib import Path


def f32(x):
    return struct.unpack("f", struct.pack("f", x))[0]


def nondegenerate(a, b, c):
    # Match the Float32 zero-area test used in src/organs/smb.jl.
    u = [f32(x - y) for x, y in zip(b, a)]
    v = [f32(x - y) for x, y in zip(c, a)]
    return any(f32(u[i] * v[j]) != f32(u[j] * v[i]) for i, j in ((0, 1), (1, 2), (2, 0)))


def read_mesh(path):
    data = path.read_bytes()
    nf, nv = map(abs, struct.unpack_from(">ii", data))
    offset, faces = 8, []
    for _ in range(nf):
        n = struct.unpack_from(">i", data, offset)[0]
        offset += 8
        if n <= 0 or offset + n * 10 + nv * 36 > len(data):
            raise ValueError(f"{path}: invalid polygon")
        ids = [abs(struct.unpack_from(">i", data, offset + 10*i + 4)[0]) for i in range(n)]
        offset += 10 * n
        faces.extend((ids[0], b, c) for b, c in zip(ids[1:], ids[2:]))
    if data[offset + nv * 36:] not in (b"", b"\xff"):
        raise ValueError(f"{path}: unexpected trailing bytes")
    points = [struct.unpack_from(">fff", data, offset + 36*i + 12) for i in range(nv)]
    faces = [t for t in faces if nondegenerate(*(points[i] for i in t))]
    if not faces or not all(math.isfinite(x) for p in points for x in p):
        raise ValueError(f"{path}: invalid drawing")
    return points, faces


def surface(points, faces):
    # Allow reindexing and cyclic corner permutations, but preserve winding
    # and repeated triangles. Use the original SMB attachment coordinates.
    vertices = sorted(set(points))
    index = {p: i for i, p in enumerate(vertices)}
    ids = [index[p] for p in points]
    triangles = []
    for face in faces:
        a, b, c = (ids[i] for i in face)
        triangles.append(min((a, b, c), (b, c, a), (c, a, b)))
    return vertices, sorted(triangles)


def equivalent(a, b):
    if surface(*a) == surface(*b):
        return "identical"
    if a[1] != b[1]:
        return None
    # Approximate agreement is accepted only with unchanged face indices.
    p, q = ([x for xyz in mesh[0] for x in xyz] for mesh in (a, b))
    s, t = max(map(abs, p)), max(map(abs, q))
    if max(abs(x / s - y / t) for x, y in zip(p, q)) < f32(1e-6):
        return "uniform scale" if s != t else "rounding"
    return None


def check(directory, catalogue):
    with catalogue.open(encoding="utf-8", newline="") as stream:
        rows = list(csv.DictReader(stream, delimiter="\t"))
    if len({r["name"] for r in rows}) != len(rows):
        raise ValueError("Duplicate catalogue name")
    groups, counts, errors = defaultdict(list), Counter(), []
    # Prefer documented use, then a taxon, then the shortest name.
    def priority(r):
        return r["confidence"] != "linked", not r["species"], len(r["name"]), r["name"]

    for row in sorted(rows, key=priority):
        name = row["name"]
        expected = "-"
        if row["decision"] == "keep":
            mesh = read_mesh(directory / (name + ".smb"))
            bucket = groups[row["organ"], len(mesh[0]), len(mesh[1])]
            for candidate, other in bucket:
                match = equivalent(mesh, other)
                if match:
                    counts[match] += 1
                    expected = candidate
                    break
            else:
                counts["representatives"] += 1
                expected = name
                bucket.append((name, mesh))
        if row["representative"] != expected:
            errors.append(f"{name}: expected {expected}, found {row['representative']}")
    if errors:
        raise SystemExit("\n".join(errors))
    print(", ".join(f"{n} {label}" for label, n in counts.items()))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="directory containing the .smb files")
    parser.add_argument("--catalogue", type=Path,
                        default=Path(__file__).resolve().parents[1] / "data" / "amapsim.tsv")
    args = parser.parse_args()
    check(args.directory, args.catalogue)
