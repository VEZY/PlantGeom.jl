# AMAPSim symbol library

The original SMB drawings in `amapsim.tar` are from the **AMAPSim symbol
library, AMAP (CIRAD)**. They are distributed under the
[Creative Commons Attribution 4.0 International licence](https://creativecommons.org/licenses/by/4.0/).
The licence covers these drawings and their gallery representations.
The [MIT licence](https://github.com/VEZY/PlantGeom.jl/blob/main/LICENSE) covers PlantGeom code and its procedural examples.

The archive contains the 908 retained SMB files from `AmapSimEnv/symboles`
under their original names, with their original bytes. The accompanying
`amapsim.tsv` records the selection, identifications and display groups.
PlantGeom triangulates polygons, discards degenerate triangles and can bend
or twist a drawing for display and export. These are adaptations.

When sharing a drawing, retain its name, credit, licence link and an
indication of any changes. An exported cherry leaf could carry this credit.

> feumeri, AMAPSim symbol library, AMAP (CIRAD).
> https://creativecommons.org/licenses/by/4.0/
> Triangulated and exported to OBJ with https://github.com/VEZY/PlantGeom.jl

To reproduce the archive, run
`python3 dev/pack_drawings.py /path/to/AmapSimEnv/symboles` at the repository root.
