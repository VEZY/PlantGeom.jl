_needs_taper(dUp, dDwn) = dUp != 1.0 && dDwn != 1.0 && !isnan(dUp) && !isnan(dDwn)

function _tapered_points(mesh, dUp, dDwn)
    points = GeometryBasics.coordinates(mesh)
    xmin, xmax = extrema(p -> p[1], points)
    deltaX = xmax - xmin
    delta = dDwn - dUp
    return Iterators.map(points) do p
        factor = dDwn - delta * ((p[1] - xmin) / deltaX)
        point3(p[1], p[2] * factor, p[3] * factor)
    end
end

"""
Returns a tapered mesh using dDwn and dUp based on the geometry of an input mesh.
Tapering a mesh transforms it into a tapered version (*i.e.* pointy) or enlarged object,
*e.g.* make a cone from a cylinder.
"""
function taper(mesh, dUp, dDwn)
    _needs_taper(dUp, dDwn) || return mesh
    return _mesh(collect(_tapered_points(mesh, dUp, dDwn)), GeometryBasics.faces(mesh))
end
