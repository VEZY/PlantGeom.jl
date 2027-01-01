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

For a forward axis in one vertical plane, call `bend_axis` directly.
It recomputes the moment of every weight on the deformed shape until
the whole axis is in static balance. For a drawing with a known path,
skip the mechanics and use [profile extrusion](procedural_geometry.md).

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
(beam.s[end], beam.points[end], rad2deg(beam.twist[end]), beam.equilibrium.residual)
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

## Interpreting the physical calculation

The axis starts at the clamp, then moves forward in the vertical plane
defined by the origin and the station with the largest horizontal radius.
Vertical intervals are allowed. The material can roll about the tangent.
The model omits bending out of the plane and explicit warping.

The default calculation evaluates the full load at each iteration.
Forces and moments accumulate from the free end. Each model interval
is split at the measured stations to preserve the input mass. At every
cut, the weights farther along the axis act with their current horizontal
lever arms. Two-point Gauss quadrature integrates bending and twist
curvatures from the clamp. These rotations apply to the **unloaded**
tangent and roll. Damping changes how quickly the shape moves towards
the solution while the stopping criterion tests the undamped correction.

Inspect `beam.equilibrium.residual` for the maximum absolute angular
residual in radians, and `beam.equilibrium.iterations` for the number of
evaluations. A failure to reach `tolerance` within `maxiter` iterations
throws an error. Check units, initial geometry and section sizes before
increasing the iteration budget. A small residual establishes balance
on the chosen grid. Refine `npoints` separately to check spatial resolution.
Convergence alone cannot establish biological validity or uniqueness.

The solver adapts the complete
[VPalm bending kernel](https://github.com/PalmStudio/XPalm.jl/tree/101d03b2869d03cd205324eb4a09c800fdee0212/src/vpalm/biomechanics/complete)
from XPalm.jl under the MIT license. It uses numerical cross-section
moments from triangular, rectangular, inverted triangular, elliptical and
circular sections (codes 1 through 5). The circle diameter is the smaller
input dimension. The orientation-dependent second moment of area is updated
at each iteration. The polar moment is the sum of the two
centroidal moments. Its use as the torsion constant is an approximation for
noncircular sections.

## Estimating interval masses

If you have cross-sections and a fresh tissue density estimate, use
[`axis_interval_volumes`](@ref) to construct the axial loads.

```@example axis_bending
stations = [(0.35, 0., 0.35), (0.7, 0., 0.7)]
sizes = (; sections=[2,4], width=[0.036,0.013], height=[0.023,0.012])
volumes = axis_interval_volumes(stations; sizes...)
trial = bend_axis(stations; sizes..., mass=800 .* volumes,
                  elastic_modulus=2e9, shear_modulus=7e7)
trial.equilibrium
```

The example density is illustrative. The volume uses trapezoidal
integration of the same cross-sectional areas as the bending model.
The interval from the clamp to the first station uses the first area.
Supply lateral masses separately. Account for applied loads separately
when estimating tissue density from a mass measurement.

## Reproducing earlier calculations

The numerical default has changed. Recheck fitted stiffness and load
parameters before comparing with earlier shapes. Increasing the number
of load steps in an incremental calculation leaves previously applied
weights at their former moment arms.

| Earlier call | Explicit reproduction |
|---|---|
| Former `mode=:gravity` with incremental loading | `mode=:gravity, solver=:incremental` |
| Former default with segment-wise projection | `mode=:balanced` |
| VPalm conventions from XPalm.jl revision 101d03b | `mode=:vpalm` |

These compatibility settings use `steps` increments and report capped
rotations in `clipped`. The current default uses `clipped` only to report
iteration updates shortened by the angular limit. Full-load equilibrium
is independent of `steps`.

With the mode omitted, an input path that turns back or leaves a single
vertical plane triggers a warning and uses the legacy `:balanced`
approximation. To reject such paths in a batch simulation, specify
`mode=:gravity`. A request for equilibrium, a rest elevation function or
nonzero centroid offsets also requires a forward planar path. The model
never changes on failure to converge.
