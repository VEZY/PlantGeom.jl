# Directional preview in world coordinates. Each horizontal receiver level
# shares a binary coverage mask. Overlapping casters never darken it twice.
const SHADOW_STEPS = 128

function _shade_triangle!(mask, a, b, c)
    ax, ay = a
    bx, by = b
    cx, cy = c
    area = (bx-ax)*(cy-ay) - (by-ay)*(cx-ax)
    iszero(area) && return
    xlo = ceil(Int, clamp(min(ax,bx,cx), 1, size(mask,1)))
    xhi = floor(Int, clamp(max(ax,bx,cx), 1, size(mask,1)))
    ylo = ceil(Int, clamp(min(ay,by,cy), 1, size(mask,2)))
    yhi = floor(Int, clamp(max(ay,by,cy), 1, size(mask,2)))
    for y in ylo:yhi, x in xlo:xhi
        mask[x,y] && continue
        u = (x-ax)*(cy-ay) - (y-ay)*(cx-ax)
        v = (bx-ax)*(y-ay) - (by-ay)*(x-ax)
        if area > 0 ? (u >= 0 && v >= 0 && u+v <= area) :
                      (u <= 0 && v <= 0 && u+v >= area)
            mask[x,y] = true
        end
    end
end

function _shadow_map(points, faces, casters, x0, y0, span, z)
    scale = 3SHADOW_STEPS / span
    mask = falses(3SHADOW_STEPS + 7, 3SHADOW_STEPS + 7)
    function project(p)
        h = p[3] - z
        return (4 + scale*(p[1]-x0+0.34h), 4 + scale*(p[2]-y0-0.24h))
    end
    # Clip triangles crossing the plane. Buried parts must not cast a shadow.
    clipped = NTuple{2,Float64}[]
    for k in casters
        a, b, c = faces[k]
        pa, pb, pc = points[a], points[b], points[c]
        max(pa[3],pb[3],pc[3]) <= z && continue
        if min(pa[3],pb[3],pc[3]) >= z
            _shade_triangle!(mask, project(pa), project(pb), project(pc))
            continue
        end
        empty!(clipped)
        for (u,v) in ((pa,pb),(pb,pc),(pc,pa))
            u[3] >= z && push!(clipped, project(u))
            if (u[3] < z) != (v[3] < z)
                push!(clipped, project(u + ((z-u[3])/(v[3]-u[3]))*(v-u)))
            end
        end
        for i in 3:length(clipped)
            _shade_triangle!(mask, clipped[1], clipped[i-1], clipped[i])
        end
    end
    return (; mask, scale, x0, y0)
end

function _illumination(s, p)
    # A small box filter smooths the edge of the projected silhouette.
    i = 4 + round(Int, clamp((p[1]-s.x0)*s.scale, 0, 3SHADOW_STEPS))
    j = 4 + round(Int, clamp((p[2]-s.y0)*s.scale, 0, 3SHADOW_STEPS))
    return 1f0 - (0.28f0/49) * count(@view s.mask[i-3:i+3, j-3:j+3])
end

# The neutral plane is only used for an MTG without any ground cells. It
# contributes neither to the plant's camera bounds nor to geometry picking.
Makie.@recipe(PreviewGround, surface) do _
    Makie.Attributes()
end
Makie.boundingbox(::PreviewGround, ::Symbol=:data) = Makie.Rect3d()
Makie.data_limits(::PreviewGround) = Makie.Rect3d()

function Makie.plot!(plot::PreviewGround)
    Makie.map!(plot.attributes, :surface, [:vertices, :triangles, :colors]) do floor
        return floor.vertices, floor.triangles, floor.colors
    end
    mesh = Makie.mesh!(plot, plot[:vertices], plot[:triangles]; color=plot[:colors],
        shading=Makie.NoShading, inspectable=false, visible=plot[:visible])
    Makie.translate!(mesh, 0, 0, -eps(Float32))
    return plot
end

function _preview_ground(points, faces, background)
    vertices = Makie.Point3f[]
    triangles = Makie.GLTriangleFace[]
    colors = Makie.RGBf[]
    surface = (; vertices, triangles, colors)
    isempty(points) && return surface
    xmin,xmax = extrema(p -> p[1], points)
    ymin,ymax = extrema(p -> p[2], points)
    zmax = maximum(p -> p[3], points)
    side = 1.8max(xmax-xmin, ymax-ymin, zmax)
    isfinite(side) && side > 0 || return surface
    x0 = (xmin+xmax-side)/2 + 0.17max(0.,zmax)
    y0 = (ymin+ymax-side)/2 - 0.12max(0.,zmax)
    s = _shadow_map(points, faces, eachindex(faces), x0, y0, side, 0.)
    bg = Makie.RGBf(background)
    n = SHADOW_STEPS + 1
    for j in 1:n, i in 1:n
        u, v = (i-1)/(n-1), (j-1)/(n-1)
        p = Makie.Point3f(x0 + side*u, y0 + side*v, 0)
        edge = clamp(10min(u,v,1-u,1-v), 0., 1.)
        dim = _illumination(s, p)
        mix(a,b) = (1-edge)*a + edge*dim*b
        push!(colors, Makie.RGBf(mix(bg.r,0.92), mix(bg.g,0.90), mix(bg.b,0.86)))
        push!(vertices,p)
        if i>1 && j>1
            k = length(vertices)
            push!(triangles, Makie.GLTriangleFace(k-n-1,k-n,k),
                             Makie.GLTriangleFace(k-n-1,k,k-1))
        end
    end
    return surface
end

# Refine each visible receiver triangle in place in the *display* mesh.
# Retain the original diagonal, vertex colours, alpha, and face ownership.
# Even a single add_ground! cell needs samples away from its four corners.
function _receiver!(out, vertices, colors, face, owner, s, max_steps)
    a, b, c = face
    pa, pb, pc = vertices[a], vertices[b], vertices[c]
    ca, cb, cc = colors[a], colors[b], colors[c]
    width = max(pa[1],pb[1],pc[1]) - min(pa[1],pb[1],pc[1])
    height = max(pa[2],pb[2],pc[2]) - min(pa[2],pb[2],pc[2])
    n = clamp(ceil(Int, max(width,height)*s.scale/3), 1, max_steps)
    previous, row = Vector{Int}(undef,n+1), Vector{Int}(undef,n+1)
    for i in 0:n
        for j in 0:(n-i)
            u, v, w = (n-i-j)/n, j/n, i/n
            p = u*pa + v*pb + w*pc
            light = _illumination(s, p)
            mix(x,y,z) = u*x + v*y + w*z
            color = Makie.RGBAf(light*mix(ca.r,cb.r,cc.r), light*mix(ca.g,cb.g,cc.g),
                                light*mix(ca.b,cb.b,cc.b), mix(ca.alpha,cb.alpha,cc.alpha))
            corner = i==n ? c : j==n ? b : i==j==0 ? a : 0
            if iszero(corner)
                push!(out.vertices, p)
                push!(out.colors, color)
                row[j+1] = length(out.vertices)
            else
                out.colors[corner] = color
                row[j+1] = corner
            end
        end
        if i > 0
            for j in 1:(n-i+1)
                push!(out.faces, (previous[j], previous[j+1], row[j]))
                if j <= n-i
                    push!(out.faces, (row[j], previous[j+1], row[j+1]))
                end
            end
        end
        row, previous = previous, row
    end
    append!(out.owners, Iterators.repeated(owner, n*n))
end

function _ground_ids(mtg)
    ids = Set{Int}()
    MultiScaleTreeGraph.traverse!(mtg; filter_fun=PlantGeom._is_ground_node) do node
        push!(ids, MultiScaleTreeGraph.node_id(node))
    end
    return ids
end

function _shade_receivers(ids, vertices, faces, owners, colors)
    levels = Dict{Float64,Vector{Int}}()
    casters = Int[]
    for k in eachindex(faces)
        if owners[k] in ids
            z = vertices[first(faces[k])][3]
            push!(get!(Vector{Int}, levels, z), k)
        else
            push!(casters,k)
        end
    end
    if isempty(levels) || isempty(casters)
        return vertices, faces, owners, colors
    end
    out = (vertices=copy(vertices), faces=faces[casters], owners=owners[casters],
           colors=copy(colors))
    for (z, cells) in levels
        xmin,xmax = extrema(vertices[i][1] for k in cells for i in faces[k])
        ymin,ymax = extrema(vertices[i][2] for k in cells for i in faces[k])
        span = max(xmax-xmin, ymax-ymin)
        if !(isfinite(span) && span > 0) || !any(k -> any(i -> vertices[i][3] > z, faces[k]), casters)
            append!(out.faces, view(faces,cells))
            append!(out.owners, view(owners,cells))
            continue
        end
        s = _shadow_map(vertices, faces, casters, xmin, ymin, span, z)
        # Bound subdivisions on highly rectangular grids (e.g. 1 × 1000).
        max_steps = ceil(Int, SHADOW_STEPS * sqrt(2 / length(cells)))
        for k in cells
            _receiver!(out, vertices, colors, faces[k], owners[k], s, max_steps)
        end
    end
    return out.vertices, out.faces, out.owners, out.colors
end

function plot_ground_shadows!(plot, mtg_name)
    # Decide whether a ground exists before filtering. A hidden ground must
    # not be replaced by a synthetic one when the user selects only leaves.
    Makie.map!(plot.attributes, mtg_name, :ground_ids) do mtg
        _ground_ids(mtg)
    end
    Makie.map!(plot.attributes, [:ground_ids, :vertices, :faces, :face2node, :vertex_colors],
               [:render_vertices, :render_faces, :render_face2node, :render_colors]) do ids, v, f, owners, colors
        # A filter may remove all receivers or all casters. Keep Makie's
        # output type stable, including when a single colour was supplied.
        rgba = colors isa Colorant ? fill(Makie.RGBAf(colors),length(v)) : Makie.RGBAf.(colors)
        isempty(ids) && return (v, f, owners, rgba)
        return _shade_receivers(ids, v, f, owners, rgba)
    end
    Makie.mesh!(plot, Makie.Attributes(plot), plot[:render_vertices], plot[:render_faces],
                color=plot[:render_colors], colormap=plot[:colormap_resolved],
                colorrange=plot[:colorrange_resolved])
    if isempty(Makie.to_value(plot[:ground_ids]))
        background = Makie.parent_scene(plot).backgroundcolor[]
        Makie.map!(plot.attributes, [:vertices, :faces, :ground_ids], :preview_floor) do v, f, ids
            return _preview_ground(isempty(ids) ? v : (), f, background)
        end
        previewground!(plot, plot[:preview_floor]; visible=plot[:visible])
    end
    return plot
end
