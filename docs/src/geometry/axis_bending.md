# Bending and twisting an axis

```@meta
CurrentModule = PlantGeom
```

Use [`bend_axis`](@ref) to construct a loaded centreline from measured
sections of a rachis, petiole or similar cantilever. The calculation uses
the current geometry and masses. It has no growth clock. If a plant model
supplies updated masses or dimensions, call the solver on that new
**unloaded** geometry. Reusing the previous loaded shape as input would
apply gravity again.

## From measurements to a mesh

The following example uses illustrative dimensions for an inclined axis.
The base is fixed at the origin and positive Z points upwards. Each input
point marks the end of one interval. The first interval starts at the
implicit origin. Enter the mass **of each interval** in kg, excluding
separate right and left loads. Dimensions and coordinates are in metres,
angles in radians and moduli in pascals. A scalar is repeated for every
station, including when it represents a mass.

```@example axis_bending
using PlantGeom

beam = bend_axis(
    [(0.30, 0.0, 0.40), (0.60, 0.0, 0.80)];
    sections=[2, 4], width=[0.036, 0.026], height=[0.028, 0.020],
    mass=[0.31, 0.19], mass_left=[0.10, 0.06], mass_right=[0.09, 0.04],
    lever_arm=[0.10, 0.07], initial_twist=deg2rad(4),
    elastic_modulus=2.2e9, shear_modulus=6.8e7,
)
(beam.s[end], beam.points[end], rad2deg(beam.twist[end]), beam.clipped)
```

The solution includes the base, so 100 points give 99 intervals. The
`station_indices` field identifies the nearest output point to each
measurement by arc length. The three columns of each right-handed frame
give tangent, transverse and normal directions. The incoming segment sets
the tangent at a point. Use the transverse direction as the axis for
the first coordinate of the extrusion profile. The following ellipse is
an illustrative drawing, independent of the mechanical section labels.

```@example axis_bending
profile = circle_section_profile(12; radius=0.5)
path_normals = [frame[:, 2] for frame in beam.frames]
widths = [0.036 - 0.010 * max(0, 2s - 1) for s in beam.s]
heights = [0.028 - 0.008 * max(0, 2s - 1) for s in beam.s]
mesh = extrude_profile_mesh(profile, beam.points;
    widths, heights, path_normals, torsion=true, close_section=true)
(PlantGeom.nvertices(mesh), PlantGeom.nelements(mesh))
```

An attachment at arc length `s` belongs between adjacent points bracketing
`s` in `beam.s`. Interpolating there avoids inventing another tip segment.
A placement transform applied afterwards should preserve the gravity
direction. If the base tilts, first rotate the input stations into their
world orientation.

## Mechanics and conventions

The solver adapts the complete
[VPalm bending kernel](https://github.com/PalmStudio/XPalm.jl/tree/101d03b2869d03cd205324eb4a09c800fdee0212/src/vpalm/biomechanics/complete)
from XPalm.jl under the MIT license. It uses numerical cross-section
moments from triangular, rectangular, inverted triangular, elliptical and
circular sections (codes 1 through 5). The circle diameter is the smaller
input dimension. The orientation-dependent second moment of area is updated
at each equal increment of weight. The polar moment is the sum of the two
centroidal moments. Its use as the torsion constant is an approximation for
noncircular sections.

### Balanced distributed loads

The default `mode=:balanced` spreads each interval mass uniformly over
its measured length. Every computational segment is split at intervening
measurement stations when integrating loads. For interval length `L`,
elevation `e`, mid-piece roll `a`, lateral offset `r` and gravity increment
`g`, the transverse force per metre and axial couple per metre are

```math
q = (m + m_L + m_R) g \cos(e) / L, \qquad
t = (m_L - m_R) g r \cos(e) \cos(a) / L.
```

Here positive torque is assigned to the left load. Equal loads give zero
additional torque and leave the prescribed material twist in place.
Shear, bending moment and internal torque accumulate from a free tip.
Two-point Gauss quadrature integrates the bending and twisting curvatures
`M/(E I)` and `T/(G J)` on each piece. Incremental rotations start at zero
at the base. Segment lengths are restored after each deformation.

For a horizontal axis with uniform twist loading `t` and constant `G J`,
the one-step small-deflection solution is
`twist(s) = t * (L*s - s^2/2) / (G*J)`. The tests check this result and
invariance to splitting a uniform load into unequal input intervals.

### Historical VPalm comparison

Select `mode=:vpalm` to reproduce the original numerical conventions.
For direct comparison use the same local input frame and set `npoints`
to one plus the rounded ratio of length to the original target step.
The original solver interpolates the station load densities and the local
interval couples and uses rectangular sums. The torque selects the left
load at positive twist, the right at negative twist and neither at zero.
It projects these weights with the first station-count segment directions.
The original initial interpolation uses a negative azimuth for intervals
after the first. These conventions are retained only in this mode.

The numerical test compares all 100 samples of a rank-17 VPalm example
before conversion to drawing segments. The raw tip twist in this example
exceeds 90 degrees. Both modes apply `angle_limit` to individual increments.
Inspect `beam.clipped` for the number of load steps that exceeded the cap.
A clipped solution warrants a convergence check with more steps. Agreement
with the historical example establishes numerical reproducibility. Field
measurements are required to assess either convention as a biological model.
