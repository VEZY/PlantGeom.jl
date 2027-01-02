module ContactExamples

using LinearAlgebra, PlantGeom
import PlantGeom: GeometryBasics as GB, JSON

# Rubi positions in metres, zero-based face indices in the export.
function read_organs(path)
    blades, fruits = GB.Mesh{3}[], GB.Mesh{3}[]
    ids = Int[]
    insertions = GB.Point{3,Float64}[]
    for line in eachline(path)
        obj = JSON.parse(line)
        kind = obj["type"]
        kind in ("Leaf", "Fruit") || continue
        points = GB.Point{3,Float64}[GB.Point{3,Float64}(p...) for p in obj["verts"]]
        faces = GB.TriangleFace{Int}[GB.TriangleFace{Int}(i+1, j+1, k+1)
                                     for (i,j,k) in obj["faces"]]
        mesh = GB.Mesh(points, faces)
        if kind == "Leaf"
            push!(blades, mesh)
            push!(ids, obj["id"])
            push!(insertions, GB.Point{3,Float64}(obj["base"]...))
        else
            push!(fruits, mesh)
        end
    end
    (; blades, fruits, ids, insertions)
end

coffee_pairs(ids, pairs) = [minmax(ids[i], ids[j]) for (i,j) in pairs]
function audit_motion(a, b)
    p, q = GB.coordinates(a), GB.coordinates(b)
    @assert GB.faces(a) == GB.faces(b)
    dmax = dsum = strain = 0.
    for i in eachindex(p)
        d = norm(p[i] - q[i])
        dmax = max(dmax, d)
        dsum += d^2
    end
    for (i,j,k) in GB.faces(a), (x,y) in ((i,j),(i,k),(j,k))
        old = norm(p[x]-p[y])
        new = norm(q[x]-q[y])
        if iszero(old)
            @assert new < 1e-12
        else
            strain = max(strain, abs(new/old - 1))
        end
    end
    return dmax, dsum, strain
end

function rubi_case(data, pivot, bend, cap, strain, weight)
    (; blades, fruits, ids, insertions) = data
    index = MeshContactIndex(blades)
    obstacles = MeshContactIndex(fruits)
    pivots = [OrganPivot(p; limit_deg=pivot) for p in insertions]
    fit = avoid_collisions!(index, pivots; samples_per_section=9,
        max_angle=deg2rad(bend), max_strain=strain/100, max_displacement=cap/100,
        movement_weight=weight, stiffness=(_, s) -> (1 - 11s/12)^4,
        admissible=(_, trial) -> !has_mesh_contact(obstacles, trial))
    @assert length(fit.initial)==29 && issubset(fit.remaining,fit.initial)
    @assert fit.remaining == mesh_contacts(index)
    @assert all(a -> hypot(a...) <= pivot + 1e-9, fit.angles_deg)
    fruit_count = length(mesh_contacts(fruits, [index[i] for i in eachindex(blades)]))
    @assert fruit_count == 0
    peak = squared = penalty = actual_strain = fraction = 0.
    meshes = NamedTuple[]
    for i in fit.moved
        dmax, dsum, delta = audit_motion(blades[i],index[i])
        len = lamina_metrics(blades[i];samples_per_section=9).midrib_length
        fraction = max(fraction, dmax/len)
        actual_strain = max(actual_strain, delta)
        peak = max(peak, 1000dmax)
        squared += dsum
        penalty += weight * (dmax/len)^2
        push!(meshes,(;id=ids[i], verts=Tuple.(GB.coordinates(index[i]))))
    end
    @assert actual_strain <= strain/100 + 1e-7 && fraction <= cap/100 + 1e-10
    @assert length(fit.remaining)+penalty <= length(fit.initial)+1e-9
    rms = 1000sqrt(squared/sum(m->length(GB.coordinates(m)),blades))
    (;pivot,bend,cap,strain,weight,hits=length(fit.remaining),fruits=fruit_count,
      moved=length(fit.moved),rotated=length(fit.rotated),bent=length(fit.bent),peak,rms,
      actual_strain,fraction,penalty,remaining=coffee_pairs(ids, fit.remaining),meshes)
end

function rubi_sweep(data, path; grid=collect(Iterators.product(
        [0,10,28],[0,20,60],[3,15,100],[1,5,25],[0,10,100,1000]))[:])
    initial = coffee_pairs(data.ids,mesh_contacts(MeshContactIndex(data.blades)))
    @assert length(data.blades)==2618 && length(data.fruits)==603
    @assert isempty(mesh_contacts(data.fruits, data.blades))
    runs = Vector{NamedTuple}(undef,length(grid))
    done = Threads.Atomic{Int}(0)
    Threads.@threads :dynamic for i in eachindex(grid)
        runs[i] = rubi_case(data,grid[i]...)
        n = Threads.atomic_add!(done,1)+1
        n % 40 == 0 && @info "Verified Rubi configurations" n
    end
    open(path,"w") do io
        JSON.json(io, (;initial, runs))
    end
    length(runs)
end

function tip_sweep(path)
    function blade(base, elevation, len, width, drop)
        builder = OrganMeshBuilder()
        add_lamina!(builder, base, 0.0, elevation, len, width; steps=24, across=4, drop)
        to_geometrybasics(builder)
    end
    ref = [blade((0,0,2), 0.05, 11., 4., 0.42),
           blade((6.3,0,-4.6),deg2rad(82),7.,3.,0.05)]
    runs = NamedTuple[]
    for ratio in (0.1, 0.3, 1., 3., 10.), angle in (0, 5, 10, 20, 30, 45, 60)
        index = MeshContactIndex(ref)
        stiffness(i, s) = (i == 1 ? 1.0 : 0.75^4 * ratio^s) * (1 - 11s/12)^4
        fit = relax_laminae!(index; samples_per_section=9, stiffness, max_angle=deg2rad(angle))
        @assert mesh_contacts(index) == fit.remaining
        mm = [10maximum(norm, GB.coordinates(index[i]) .- GB.coordinates(ref[i])) for i in 1:2]
        verts = [Tuple.(GB.coordinates(index[i])) for i in 1:2]
        push!(runs, (;ratio, angle, hits=length(fit.remaining), mm, verts))
    end
    @assert round.(runs[7].mm; digits=2) == [4.31,18.11]
    @assert round.(runs[end].mm; digits=2) == [15.98,2.84]
    write(path, JSON.json((;runs)))
    length(runs)
end

function generate(source, output)
    data = read_organs(source)
    mkpath(output)
    rubi = rubi_sweep(data, joinpath(output, "canopy.json"))
    tips = tip_sweep(joinpath(output, "tips.json"))
    return (; rubi, tips)
end

end
