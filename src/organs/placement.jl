struct _AttachedOrgan{R<:RefMesh} <: AbstractMeshPrototype
    ref_mesh::R
    anchor::SVector{3,Float64}
    frame::SMatrix{3,3,Float64,9}
    length::Float64
    width::Float64
end

function _attachment_vector(v)
    length(v) == 3 && all(isfinite, v) ||
        throw(ArgumentError("Attachment vectors must have three finite coordinates"))
    return _svec3(v)
end

"""
    organ_prototype(name; kwargs...)
    organ_prototype(ref::RefMesh; anchor=(0,0,0), tangent=(1,0,0), up=(0,0,1),
                    reference_length=nothing, reference_width=nothing)

Choose a reusable prototype for MTG reconstruction in the AMAP convention.
For example, use `Dict(:Leaf => organ_prototype(:cereal; bend=30, twist=12))`.
Read a drawing with [`reference_mesh`](@ref) or browse [`mesh_catalogue`](@ref).

* For `:cereal` and `:broadleaf`, `Length` is distance along the midrib and
  `Width` the maximum blade width. Positive `bend` angles in degrees turn the
  tip toward local −Z. `twist` rotates sections around the midrib. Alternatively,
  set `rest_bend` and optionally a uniform line `load` and flexural `rigidity`
  (EI) in consistent units. This small-deflection model assumes world −Z gravity.
* For a fixed drawing the specified anchor stays at the node origin. The
  tangent and upper side define local +X and +Z. Reference length and width
  default to projected spans in that frame. Pass measured dimensions to
  override these estimates. Z relief scales with length, independently of
  tissue thickness. Historical drawings carry no assumed unloaded state.
* `:internode` constructs a procedural tube with `n_sides` and `cap_ends`.
  The node attribute `BaseDiameterRatio` sets the basal to distal ratio.
"""
function organ_prototype(ref::RefMesh; anchor=(0,0,0), tangent=(1,0,0), up=(0,0,1),
                         reference_length=nothing, reference_width=nothing)
    origin = _attachment_vector(anchor)
    x = _attachment_vector(tangent)
    norm(x) > 0 || throw(ArgumentError("The attachment tangent cannot vanish"))
    x /= norm(x)
    y = cross(_attachment_vector(up), x)
    norm(y) > 1e-12 || throw(ArgumentError("The upper side must be independent of the tangent"))
    y /= norm(y)
    basis = hcat(x, y, cross(x, y))
    vertices = GeometryBasics.coordinates(ref.mesh)
    isempty(vertices) && throw(ArgumentError("An attached mesh requires vertices"))
    function span(axis, supplied)
        supplied === nothing || return Float64(supplied)
        lo, hi = extrema(p -> dot(_svec3(p), axis), vertices)
        return hi - lo
    end
    len = span(x, reference_length)
    wid = span(y, reference_width)
    isfinite(len) && isfinite(wid) && len > 0 && wid > 0 ||
        throw(ArgumentError("Provide positive reference_length and reference_width for this drawing"))
    _AttachedOrgan(ref, origin, basis, len, wid)
end

function _internode_prototype(; n_sides::Integer=8, cap_ends::Bool=false)
    n_sides >= 3 || throw(ArgumentError("An internode needs at least three sides"))
    ExtrusionPrototype(
        (params, _) -> ExtrudedTubeGeometry(
            [(0.0, 0.0, 0.0), (1.0, 0.0, 0.0)];
            n_sides=Int(n_sides), radii=[params.base_diameter_ratio, 1.0],
            torsion=false, cap_ends,
        );
        defaults=(base_diameter_ratio=1.0,),
        attr_aliases=(base_diameter_ratio=(:BaseDiameterRatio,),),
    )
end

function organ_prototype(name::Union{Symbol,AbstractString}; kwargs...)
    key = String(name)
    if key == "cereal" || key == "broadleaf"
        return _leaf_prototype(Symbol(key); kwargs...)
    elseif key == "internode"
        return _internode_prototype(; kwargs...)
    end
    organ_prototype(reference_mesh(key); kwargs...)
end

function _geometry_from_prototype(
    node, proto::_AttachedOrgan, params, convention::GeometryConvention,
    rot::SMatrix{3,3,Float64,9}, base::SVector{3,Float64},
    len::Float64, width::Float64, thickness::Float64;
    dUp::Real=1.0, dDwn::Real=1.0, warn_missing::Bool=false,
)
    convention.length_axis === :x ||
        throw(ArgumentError("An attached organ requires the AMAP convention with length along +X"))
    scale = len / proto.length
    lin = rot * _scale_linear(:x, scale, width / proto.width, scale) * transpose(proto.frame)
    pose = AffineMap(Matrix(lin), base - lin * proto.anchor)
    Geometry(ref_mesh=proto.ref_mesh, transformation=pose, dUp=dUp, dDwn=dDwn)
end
