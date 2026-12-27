# VPalm solver fixture

These numerical fixtures document the historical mode of `bend_axis`. They
come from XPalm.jl [revision 101d03b](https://github.com/PalmStudio/XPalm.jl/tree/101d03b2869d03cd205324eb4a09c800fdee0212)
under the MIT license. See [LICENSE-XPalm](../../../LICENSE-XPalm).

The input is the living leaf of rank 17 in the standalone simulation using
[`vpalm-parameter_file.yml`](https://github.com/PalmStudio/XPalm.jl/blob/101d03b2869d03cd205324eb4a09c800fdee0212/test/references/vpalm-parameter_file.yml)
and `VPalm.build_mockup(parameters; merge_scale=:none, rng=nothing)`. No
stochastic deviation or coupling to external biomass was used. The files
describe a simulation and serve as a numerical regression test.

- `stations.csv` records the five actual arguments by station at the
  [boundary of the bending solver](https://github.com/PalmStudio/XPalm.jl/blob/101d03b2869d03cd205324eb4a09c800fdee0212/src/vpalm/architecture/compute_properties_rachis.jl#L296-L305).
  Coordinates, section dimensions and lever arms are in m, masses in kg,
  twist in rad and moduli in Pa. The base is implicit. The first input
  station is at one ten-millionth of the total length.
- `vpalm.csv` contains all 100 outputs of
  [`VPalm.bend`](https://github.com/PalmStudio/XPalm.jl/blob/101d03b2869d03cd205324eb4a09c800fdee0212/src/vpalm/biomechanics/complete/bend.jl)
  before any mesh conversion. The index is one-based. Arc length `s` is the
  cumulative sum of the returned segment lengths in m. Coordinates are in m
  and all three angles are in rad. The last torsion is the raw tip value.

To regenerate the reference in XPalm, read the columns of `stations.csv`
into a table called `data` and use the following call in its test environment.
The regression test in PlantGeom reads both CSVs using Julia Base.

```julia
using XPalm, Unitful
const VP = XPalm.VPalm
reference = VP.bend(
    data.section, data.width * u"m", data.height * u"m",
    rad2deg.(data.initial_twist) * u"°",
    data.x * u"m", data.y * u"m", data.z * u"m",
    data.mass * u"kg", data.mass_right * u"kg", data.mass_left * u"kg",
    data.lever_arm * u"m",
    data.elastic_modulus[1] / 1e6 * u"MPa", data.shear_modulus[1] / 1e6 * u"MPa",
    3.847796015326346u"m" / 99, 100, 15;
    all_points=true, angle_max=21u"°", verbose=false,
)
```
