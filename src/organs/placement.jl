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
    organ_prototype(ref::RefMesh; skeleton, assume_unloaded=false, kwargs...)

Choose a reusable prototype for MTG reconstruction in the AMAP convention.
For example, use `Dict(:Leaf => organ_prototype(:cereal; bend=30, twist=12))`.
Read a drawing with [`reference_mesh`](@ref) or browse [`mesh_catalogue`](@ref).

* For `:cereal`, `:broadleaf` and `:lobed`, `Length` is distance along the midrib and
  `Width` the maximum blade width. Positive `bend` angles in degrees turn the
  tip toward local −Z. `twist` rotates sections around the midrib. Alternatively,
  set `rest_bend` and optionally a uniform line `load` and flexural `rigidity`
  (EI) in consistent units. This small-deflection model assumes world −Z gravity.
* For `:pinnate`, `:bipinnate` and `:palmate`, `bend` and `twist` act on the rachis or
  petiole. `leaflet_bend` and `leaflet_twist` take a scalar angle or one
  per leaflet. To define a layout, set `carrier` to the support's fraction
  of leaf length and pass a vector of `leaflets`. Each record specifies
  insertion fraction `u`, tip offsets `dx` and `dy` in fractions of length
  and width, and blade `halfwidth` as a fraction of width. Replace `halfwidth`
  with a nested `leaflets` list for an intermediate support. Each attachment
  uses its parent's local frame. `branch_bend` and `branch_twist` control these
  supports. Vector angles follow depth-first order within each type.
* Set `skeleton="feujaca.skeleton.json"` to use a gallery file with the matching
  drawing. The main and side axes accept prescribed angles in degrees.
* For a measured blade, supply `skeleton` as a midrib polyline from the origin
  with strictly increasing X in the XZ plane, spanning the drawing. For example,
  `skeleton=[(0,0,0), (0.5,0,0), (1,0,-0.1)]`. The first segment stays fixed.
  Angles add to the existing shape. `Length` scales the developed midrib
  and relief, and `Width` scales the original Y span. Only use a mechanical
  load if the drawing represents the unloaded blade (`assume_unloaded=true`).
* For a fixed drawing the specified anchor stays at the node origin. The
  tangent and upper side define local +X and +Z. Reference length and width
  default to projected spans in that frame. Pass measured dimensions to
  override these estimates. Z relief scales with length, independently of
  tissue thickness. Historical drawings carry no assumed unloaded state.
* `:internode` constructs a procedural tube with `n_sides` and `cap_ends`.
  The node attribute `BaseDiameterRatio` sets the basal to distal ratio.
"""
function organ_prototype(ref::RefMesh; skeleton=nothing, kwargs...)
    if isnothing(skeleton) && !any(k -> haskey(kwargs, k),
        (:bend, :twist, :leaflet_bend, :leaflet_twist, :rest_bend, :load, :rigidity,
         :assume_unloaded))
        return _attached_organ(ref; kwargs...)
    end
    return _guided_prototype(ref, skeleton; kwargs...)
end

function _guided_prototype(ref, skeleton; kwargs...)
    if skeleton isa AbstractString
        return _drawing_prototype(ref, _read_skeleton(skeleton, ref); kwargs...)
    elseif isnothing(skeleton)
        if _guide_kind(ref.name) === :compound
            return _drawing_prototype(ref, _estimate_guide(ref, :compound); kwargs...)
        end
        skeleton = _drawing_midrib(ref)
    end
    return _leaf_prototype(ref; midrib=skeleton, kwargs...)
end

function _attached_organ(ref::RefMesh; anchor=(0,0,0), tangent=(1,0,0), up=(0,0,1),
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
    if key in ("cereal", "broadleaf", "lobed")
        return _leaf_prototype(Symbol(key); kwargs...)
    elseif key in ("pinnate", "palmate", "bipinnate")
        return _compound_prototype(Symbol(key); kwargs...)
    elseif key == "internode"
        return _internode_prototype(; kwargs...)
    end
    return organ_prototype(reference_mesh(key); kwargs...)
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
