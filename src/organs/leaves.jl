# The template is a material grid, with u = distance along the midrib / length.
# Its local +X, +Y and +Z are the insertion tangent, width and upper face.
const _LEAF_SEGMENTS = 48

struct _LeafPrototype{R<:RefMesh,D<:NamedTuple} <: AbstractParametricPrototype
    ref_mesh::R
    defaults::D
end

_prototype_aliases(::_LeafPrototype) = (
    bend=(:LeafBend,), twist=(:LeafTwist,), rest_bend=(:LeafRestBend,),
    load=(:LeafLoad,), rigidity=(:LeafRigidity,),
)

_prototype_metadata(::_LeafPrototype) = (
    bend="Prescribed tip angle in degrees, positive towards local -Z",
    twist="Progressive rotation around the midrib in degrees",
    rest_bend="Unloaded tip angle in degrees, positive towards local -Z",
    load="Uniform weight per unit midrib length along world -Z",
    rigidity="Flexural rigidity EI in force times length squared",
)

# Two illustrative outlines, independent of the historical drawing collection.
# Each row contains both margins and a midrib vertex. The two single endpoints
# avoid the collapsed triangles of a rectangular grid pinched into a leaf.
function _leaf_grid(name::Symbol)
    name in (:cereal, :broadleaf) || throw(ArgumentError("Unknown leaf shape: $name"))
    n = _LEAF_SEGMENTS
    widths = map(1:n-1) do i
        u = i / n
        name === :cereal ? u^0.24 * (1 - u)^0.8 : sinpi(u)^0.8
    end
    widths ./= maximum(widths)
    pts = _Point3[point3(0, 0, 0)]
    faces = Face3[face3(1, 2, 3), face3(1, 3, 4)]
    for (i, w) in enumerate(widths)
        for v in (-0.5w, 0.0, 0.5w)
            push!(pts, point3(i / n, v, 0))
        end
        if i > 1
            a = length(pts) - 5
            for j in a:a+1
                push!(faces, face3(j, j+3, j+4), face3(j, j+4, j+1))
            end
        end
    end
    push!(pts, point3(1, 0, 0))
    k = length(pts)
    push!(faces, face3(k-3, k, k-2), face3(k-2, k, k-1))
    return RefMesh(String(name), _mesh(pts, faces), RGB(0.16, 0.55, 0.22))
end

function _check_leaf_params(p)
    for (key, value) in pairs(p)
        key in (:load, :rigidity, :bend) && isnothing(value) && continue
        value isa Real && isfinite(Float64(value)) ||
            throw(ArgumentError("Leaf $key must be a finite number"))
    end
    isnothing(p.load) == isnothing(p.rigidity) ||
        throw(ArgumentError("Supply both load and flexural rigidity"))
    if !isnothing(p.load)
        p.load >= 0 && p.rigidity > 0 ||
            throw(ArgumentError("Leaf load must be nonnegative and rigidity positive"))
    end
    if !isnothing(p.bend) && (!isnothing(p.load) || !iszero(p.rest_bend))
        throw(ArgumentError("Use bend alone for a prescribed curve or rest_bend with optional load and rigidity"))
    end
    return p
end

"""
    _leaf_prototype(name; bend=nothing, twist=0, rest_bend=0, load=nothing, rigidity=nothing)

Attach an illustrative cereal or broadleaf blade to its insertion frame.
Angles are degrees relative to the base. Positive bending curves towards
local -Z. Positive twist follows the right-hand rule about the midrib.

Choose a prescribed final bend or an unloaded rest bend, optionally subject
to a uniform line load along world -Z. Supply load and constant isotropic
flexural rigidity EI in consistent units, for example N/m and N m² with
lengths in metres. Only small additional deflections are represented.
"""
function _leaf_prototype(name::Symbol; bend=nothing, twist=0.0, rest_bend=0.0,
                         load=nothing, rigidity=nothing)
    defaults = _check_leaf_params((; bend, twist, rest_bend, load, rigidity))
    return _LeafPrototype(_leaf_grid(name), defaults)
end

# Small-deflection discrete cantilever. At each joint, evaluate moments on
# the *unloaded* midrib, using one weight per segment at its midpoint.
# arm sums the downstream midpoint offsets in segment-length units.
# A segment weighs q ds, so bending rotation M ds / EI scales as q ds³ / EI.
# Axial loads and torques around the midrib do not produce bending here.
function _leaf_flexion(tangents, gravity, coefficient)
    n = length(tangents)
    turns = fill(_ZERO3, n)
    iszero(coefficient) && return turns
    arm = _ZERO3
    for i in n:-1:2
        t = tangents[i]
        arm += (n - i + 0.5) * t
        moment = cross(arm, gravity)
        turns[i] = coefficient * (moment - dot(moment, t) * t)
    end
    return turns
end

function _leaf_map(p, rot, len, width)
    _check_leaf_params(p) # Node values and call overrides can change the regime.
    isfinite(len) && isfinite(width) && len >= 0 && width >= 0 ||
        throw(ArgumentError("Leaf length and width must be finite and nonnegative"))
    bend = deg2rad(Float64(something(p.bend, p.rest_bend)))
    twist = deg2rad(Float64(p.twist))
    if iszero(bend) && iszero(twist) && iszero(something(p.load, 0.0))
        return _point_map_scale(:x, len, width, 1.0)
    end
    n = _LEAF_SEGMENTS
    ds = len / n
    tangents = [RotY(bend * (i / (n - 1))) * _unit_axis(:x) for i in 0:n-1]
    gravity = transpose(rot) * (-_unit_axis(:z))
    coefficient = isnothing(p.load) ? 0.0 : Float64(p.load) * ds^3 / Float64(p.rigidity)
    isfinite(coefficient) || throw(ArgumentError("Invalid load, length or rigidity scale"))
    turns = _leaf_flexion(tangents, gravity, coefficient)

    # Integrate unit tangents with a fixed step. A change in projected length
    # never stretches the midrib. Twist rotates the section, not the centreline.
    midrib = fill(_ZERO3, n + 1)
    lateral = fill(_ZERO3, n + 1)
    flex = _I3
    for i in 1:n
        angle = norm(turns[i])
        if !iszero(angle)
            flex = flex * _axis_angle_world_rotation(turns[i], angle)
        end
        tangent = tangents[i]
        midrib[i+1] = midrib[i] + ds * (flex * tangent)
        s, c = sincos(twist * ((i - 1) / n))
        side = _unit_axis(:y)
        lateral[i] = width * (flex * (c * side + s * cross(tangent, side)))
    end
    # Every reference vertex lies on an exact sample row. The tip has v=0.
    return function (point)
        row = round(Int, point[1] * n) + 1
        midrib[row] + point[2] * lateral[row]
    end
end

function _geometry_from_prototype(
    node, proto::_LeafPrototype, params, convention::GeometryConvention,
    rot::SMatrix{3,3,Float64,9}, base::SVector{3,Float64},
    len::Float64, width::Float64, thickness::Float64;
    dUp::Real=1.0, dDwn::Real=1.0, warn_missing::Bool=false,
)
    convention.length_axis === :x ||
        throw(ArgumentError("Leaf blades require the AMAP convention with length along +X"))
    # Thickness belongs to the tissue. It must not scale out-of-plane deflection.
    map = _leaf_map(params, rot, len, width)
    return PointMappedGeometry(proto.ref_mesh, map; transformation=_frame_transform(rot, base))
end

function _leaf_mesh(name::Symbol; length=1.0,
                    width=length * (name === :cereal ? 0.10 : 0.47), kwargs...)
    proto = _leaf_prototype(name; kwargs...)
    map = _leaf_map(proto.defaults, _I3, Float64(length), Float64(width))
    return geometry_to_mesh(PointMappedGeometry(proto.ref_mesh, map))
end

function _leaf_reference(name::Symbol; kwargs...)
    return RefMesh(String(name), _leaf_mesh(name; kwargs...), RGB(0.16, 0.55, 0.22))
end
