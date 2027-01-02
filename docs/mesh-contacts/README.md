# Regenerate the contact examples

The documentation embeds the two checked-in pages from
`docs/src/public/mesh-contacts/`. A normal docs build needs no simulation
or Python. To regenerate the figures, use the Rubi export `organes.jsonl`
from the accompanying example archive (SHA-256
`1fb3b3f68e52a1db7391177d4f072591b4285473fb49cca3b1532fc55d1be577`).
It contains the 2,618 blade and 603 cherry meshes after the first petiole
and pedicel adjustments. The 29 blade pairs in this export define the common
starting point of every run. Positions are in metres.

In a Kaimon session at the PlantGeom project root, choose a temporary
directory for the results and run the following.

```julia
include("docs/mesh-contacts/generate.jl")
out = mktempdir()
ContactExamples.generate("organes.jsonl", out)
out
```

The two outputs are `canopy.json` (324 tree configurations) and `tips.json`
(35 tip stiffness and bending combinations). Each tree fit has its own
contact indices. The script rechecks triangle intersections, movement limits,
edge strain, pivot bounds and the final score. The tip example also checks
the measured displacements at both stiffness extremes.

From the same project root, replace RUNS with the directory above and use
Python 3 with its standard library.

```sh
python3 -B docs/mesh-contacts/build.py organes.jsonl RUNS docs/src/public/mesh-contacts
```

Add `--french OUTPUT` for two standalone pages in French. The views share
the same runs. The local close-ups use the full meshes. The whole tree
samples 23 points per blade at 0.1 mm resolution and shows the cherries
as spheres. Its highlights and statistics use the full mesh tests.
`rubi.json` preserves the earlier, fixed Rubi example from the tip viewer.
