@testset "Mesh surface contacts" begin
    GB = PlantGeom.GeometryBasics
    point(p) = GB.Point{3,Float64}(p...)
    face = GB.TriangleFace{Int}(1, 2, 3)
    triangle(a, b, c) = GB.Mesh([point(a), point(b), point(c)], [face])
    segment(a, b) = triangle(a, a, b)
    hit(a, b) = PlantGeom.mesh_contacts([a], [b]) == [(1, 1)]
    a = triangle((0, 0, 0), (2, 0, 0), (0, 2, 0))
    cut = triangle((0.5, 0.5, -1), (0.5, 0.5, 1), (0.5, 3, 0))
    miss = triangle((1.5, 1.5, -1), (1.5, 1.5, 1), (1.5, 3, 0))
    @test hit(a, cut)
    @test hit(cut, a)
    @test !hit(a, miss) # overlapping boxes alone are insufficient
    @test hit(a, triangle((1, 1, 0), (2, 2, 2), (1, 2, 2)))
    @test hit(a, triangle((2, 0, 0), (3, 0, 0), (2, 1, 0)))
    @test hit(a, triangle((0, 0, 0), (2, 0, 0), (1, -1, 0)))
    @test hit(a, triangle((0.1, 0.1, 0), (0.1, 0.3, 0), (0.3, 0.1, 0)))
    @test !hit(a, triangle((1.1, 1.1, 0), (3, 1.1, 0), (1.1, 3, 0)))
    @test !hit(a, triangle((0, 0, 1e-10), (2, 0, 1e-10), (0, 2, 1e-10)))

    @testset "Oblique and scaled surfaces" begin
        for s in (1e-12, 1.0, 1e12)
            tilted(x, y, d=0) = (s*x, s*y, s*(x+y+d))
            flat(d) = triangle(tilted(0, 0, d), tilted(2, 0, d), tilted(0, 2, d))
            @test !hit(flat(0), flat(1e-8))
            @test !hit(flat(0), triangle(tilted(1.2, 1.2), tilted(1.5, 1.2), tilted(1.2, 1.5)))
            @test hit(flat(0), triangle(tilted(0.5, 1.5), tilted(1.5, 0.5), tilted(2, 2)))
        end
    end

    @testset "Degenerate triangles" begin
        p = (0.5, 0.5, 0)
        q = (1.5, 1.5, 0)
        @test hit(a, segment(p, p))
        @test !hit(a, segment(q, q))
        @test hit(a, segment((-1, 1, 0), (2, 1, 0)))
        @test !hit(a, segment((0.5, 2, 0), (2, 0.5, 0)))
        diagonal = segment((0, 0, 0), (2, 2, 0))
        @test hit(diagonal, segment(p, p))
        @test !hit(diagonal, segment((1, 0, 0), (1, 0, 0)))
        @test hit(diagonal, segment((0, 2, 0), (2, 0, 0)))
        @test !hit(diagonal, segment((0, 1, 0), (1, 2, 0)))
        @test !hit(diagonal, segment((0, 1, 0), (2, 1.5, 0.5)))
        @test !hit(diagonal, segment((0, 1, 0), (0.5, 2, 0)))
        @test hit(segment(p, p), segment(p, p))
    end

    @testset "Surface semantics, ordering and uniqueness" begin
        points = [point((0, 0, 0)), point((3, 0, 0)), point((0, 3, 0)), point((0, 0, 3))]
        tetra = GB.Mesh(points, [face, GB.TriangleFace{Int}(1, 2, 4),
            GB.TriangleFace{Int}(2, 3, 4), GB.TriangleFace{Int}(3, 1, 4)])
        inner = triangle((0.2, 0.2, 0.2), (0.5, 0.2, 0.2), (0.2, 0.5, 0.2))
        @test !hit(tetra, inner)
        empty_mesh = GB.Mesh(points, GB.TriangleFace{Int}[])
        gl = GB.Mesh(GB.Point3f.(points), [GB.GLTriangleFace(1, 2, 3)])
        @test PlantGeom.mesh_contacts([cut, empty_mesh, tetra], [a, gl, cut]) ==
            [(1, 1), (1, 2), (1, 3), (3, 1), (3, 2), (3, 3)]
        @test PlantGeom.mesh_contacts([], [a]) == Tuple{Int,Int}[]
        @test PlantGeom.mesh_contacts([a], []) isa Vector{Tuple{Int,Int}}
        @test isempty(PlantGeom.mesh_contacts([empty_mesh], [a]))
        bad = triangle((NaN, 0, 0), (0, 0, 1), (1, 0, 0))
        @test_throws ArgumentError PlantGeom.mesh_contacts([bad], [a])
    end

    @testset "Mesh and face indices survive sorting" begin
        far = triangle((4, 0, 0), (6, 0, 0), (4, 2, 0))
        points = vcat(GB.coordinates(far), GB.coordinates(a))
        # Store faces in the opposite order to the sweep. Only the second hits.
        two = GB.Mesh(points, [face, GB.TriangleFace{Int}(4, 5, 6)])
        @test (@inferred PlantGeom.mesh_contacts([two], [cut])) == [(1, 1)]
        gl = GB.Mesh(GB.Point3f.(GB.coordinates(a)), [GB.GLTriangleFace(1, 2, 3)])
        mixed = GB.Mesh[far, cut, gl]
        @test PlantGeom.mesh_contacts(mixed, [two, a]) ==
            [(1, 1), (2, 1), (2, 2), (3, 1), (3, 2)]
        # Unused points may enlarge the mesh box but cannot create contacts.
        first_only = GB.Mesh(points, [face])
        @test !hit(first_only, a)
        # Reusing a mesh after editing it must not reuse stale face boxes.
        copyto!(GB.coordinates(first_only), 1, GB.coordinates(a), 1, 3)
        @test hit(first_only, a)
    end
end

@testset "Mesh contacts within one collection and local replacements" begin
    GB = PlantGeom.GeometryBasics
    face = GB.TriangleFace{Int}(1, 2, 3)
    point(x, y, z) = GB.Point{3,Float64}(x, y, z)
    patch(x) = GB.Mesh([point(x, 0, 0), point(x + 2, 0, 0), point(x, 2, 0)], [face])
    a, far = patch(0), patch(6)
    gl = GB.Mesh(GB.Point3f.(GB.coordinates(a)), [GB.GLTriangleFace(1, 2, 3)])
    empty_mesh = GB.Mesh(GB.coordinates(a), GB.TriangleFace{Int}[])
    cut = GB.Mesh([point(0.5, 0.5, -1), point(0.5, 0.5, 1), point(0.5, 3, 0)], [face])
    miss = GB.Mesh([point(1.5, 1.5, -1), point(1.5, 1.5, 1), point(1.5, 3, 0)], [face])
    source = GB.Mesh[far, a, cut, empty_mesh, gl, miss, a]
    pairs_for(v) = [(i, j) for (i, j) in PlantGeom.mesh_contacts(v, v) if i < j]
    expected = [(2, 3), (2, 5), (2, 7), (3, 5), (3, 7), (5, 7)]
    @test (@inferred PlantGeom.mesh_contacts(source)) == expected == pairs_for(source)
    @test isempty(PlantGeom.mesh_contacts([a]))
    @test PlantGeom.mesh_contacts(GB.Mesh[]) isa Vector{Tuple{Int,Int}}
    @test PlantGeom.mesh_contacts([patch(2), a, far]) == [(1, 2)]

    index = PlantGeom.MeshContactIndex(source)
    @test length(index) == length(source)
    @test (@inferred PlantGeom.mesh_contacts(index)) == expected
    @test (@inferred PlantGeom.mesh_contacts(index, cut)) == [2, 3, 5, 7]
    @test PlantGeom.mesh_contacts(index, cut; skip=3) == [2, 5, 7]
    for limit in 1:5
        @test PlantGeom.mesh_contacts(index, cut; skip=3, max_contacts=limit) ==
            first([2, 5, 7], limit)
    end
    for limit in (0, -1, true, 1.5)
        @test_throws ArgumentError PlantGeom.mesh_contacts(index, cut; max_contacts=limit)
    end
    @test PlantGeom.has_mesh_contact(index, cut; skip=3, allowed=(2, 5))
    @test !PlantGeom.has_mesh_contact(index, cut; skip=3, allowed=Set([2, 5, 7]))
    @test PlantGeom.has_mesh_contact(index, cut; allowed=[2, 5, 7])
    @test !PlantGeom.has_mesh_contact(index, far; skip=1)
    @test isempty(PlantGeom.mesh_contacts(index, empty_mesh))
    @test !PlantGeom.has_mesh_contact(PlantGeom.MeshContactIndex(GB.Mesh[]), a)
    @test_throws BoundsError PlantGeom.mesh_contacts(index, a; skip=length(index) + 1)
    @test_throws BoundsError index[0] = a

    # Compare every update against a fresh two-vector calculation. Include
    # cached slots, empty slots, growth/shrinkage, and changed face indices.
    current = copy(source)
    for (i, replacement) in ((3, far), (4, cut), (2, empty_mesh), (7, gl), (1, patch(2)))
        prior = PlantGeom.mesh_contacts(index, replacement; skip=i)
        index[i] = replacement
        current[i] = replacement
        @test index[i] === replacement
        @test PlantGeom.mesh_contacts(index) == pairs_for(current)
        neighbors = [j for (_, j) in PlantGeom.mesh_contacts([replacement], current) if j != i]
        @test prior == neighbors == PlantGeom.mesh_contacts(index, replacement; skip=i)
        @test !PlantGeom.has_mesh_contact(index, replacement; skip=i, allowed=neighbors)
    end
    @test source[3] === cut
    invalid = patch(NaN)
    @test_throws ArgumentError index[3] = invalid
    @test PlantGeom.mesh_contacts(index) == pairs_for(current)
end

@testset "Face hierarchy agrees with exhaustive triangle pairs" begin
    GB = PlantGeom.GeometryBasics
    # Deliberately shuffle spatial order and use non-power-of-two tree sizes.
    function tiles(xs, vertical)
        points = GB.Point{3,Float64}[]
        faces = GB.TriangleFace{Int}[]
        for x in xs
            offset = length(points)
            triangle = vertical ? ((x,0.2,-1), (x,0.2,1), (x,1.2,0)) :
                                  ((x,0,0), (x+1,0,0), (x,1,0))
            append!(points, GB.Point{3,Float64}.(triangle))
            push!(faces, GB.TriangleFace{Int}(offset+1, offset+2, offset+3))
        end
        GB.Mesh(points, faces)
    end
    a = tiles([4,8,-2,10,0,2,6], false)
    for n in (1, 2, 3, 5, 8, 11), shift in (0.25, 1.25)
        b = tiles([2 * mod(5i, 11) + shift for i in 1:n], true)
        indices = Tuple{Int,Int}[]
        PlantGeom._contact_face_pairs(PlantGeom._contact_faces(a), PlantGeom._contact_faces(b)) do x, y
            push!(indices, (x.index, y.index))
            false
        end
        expected = [(i,j) for i in eachindex(GB.faces(a)) for j in eachindex(GB.faces(b))
                    if 0 <= GB.coordinates(b)[3j-2][1] - GB.coordinates(a)[3i-2][1] <= 1]
        @test sort(indices) == expected
        @test isempty(PlantGeom.mesh_contacts([b], [a])) == isempty(expected)
    end
end
