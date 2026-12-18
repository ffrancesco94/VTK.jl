using VTK
using Test

if !isdefined(@__MODULE__, :unit_hex_grid)
    include(joinpath(@__DIR__, "fixtures.jl"))
end

@testset "polydata topology views" begin
    pd, _ = mixed_topology_polydata()

    # each topology exposes well-formed 0-based offsets/connectivity views
    for (top, ncells) in ((:verts, 2), (:lines, 1), (:polys, 1), (:strips, 1))
        offsets, connectivity = VTK.poly_connectivity(pd, top)
        @test offsets isa AbstractVector{Int64}
        @test connectivity isa AbstractVector{Int64}
        @test eltype(offsets) == Int64 && eltype(connectivity) == Int64
        @test length(offsets) == ncells + 1
        @test offsets[1] == 0
        @test offsets[end] == length(connectivity)
    end

    _, polys = VTK.poly_connectivity(pd, :polys)
    @test polys == [0, 1, 2, 3, 4]  # 0-based, as stored in VTK
    _, strips = VTK.poly_connectivity(pd, :strips)
    @test strips == [0, 1, 2, 3]

    # invalid topology
    @test_throws ArgumentError VTK.poly_connectivity(pd, :triangles)

    # empty topology yields empty vectors
    pd_polys_only = VTK.PolyData(
        Float64[0 1 1 0; 0 0 1 1; 0 0 0 0]; polys = ([1, 2, 3, 4],)
    )
    o, c = VTK.poly_connectivity(pd_polys_only, :lines)
    @test isempty(o) && isempty(c)

    # zero-copy write-through: editing the connectivity view lands in VTK
    # memory (PolyData caches cell links, so rebuild them before reading back
    # through the generic cell API; verts occupy cells 1:2, the line is cell 3)
    _, lines = VTK.poly_connectivity(pd, :lines)
    lines[1] = 2  # 0-based point id 2 == 1-based point 3
    VTK.BuildCells(pd)
    @test VTK.cell_connectivity(pd, 3) == [3, 2, 3]

    # views survive collection of the dataset handle
    _, conn = VTK.poly_connectivity(pd, :polys)
    pd = nothing
    GC.gc()
    @test conn == [0, 1, 2, 3, 4]
end

@testset "triangulate" begin
    # a single quad becomes two triangles, points preserved
    quad = VTK.PolyData(
        Float64[0 1 1 0; 0 0 1 1; 0 0 0 0]; polys = ([1, 2, 3, 4],)
    )
    tri = VTK.triangulate(quad)
    @test VTK.ncells(tri) == 2
    @test VTK.npoints(tri) == 4
    @test all(Int(VTK.cell_type(tri, i).vtk_id) == 5 for i in 1:2)  # VTK_TRIANGLE

    # a 4-point triangle strip becomes two triangles
    strip = VTK.PolyData(
        Float64[0 1 1 0; 0 0 1 1; 0 0 0 0]; strips = ([1, 2, 3, 4],)
    )
    tri_s = VTK.triangulate(strip)
    @test VTK.ncells(tri_s) == 2

    # the surface of the unit hex (6 quads) becomes 12 triangles
    surf = VTK.extract_surface(unit_hex_grid())
    @test VTK.ncells(surf) == 6
    tsurf = VTK.triangulate(surf)
    @test VTK.ncells(tsurf) == 12
    @test VTK.npoints(tsurf) == 8
    # all triangle vertices lie on the unit cube surface
    cs = VTK.data(VTK.points_array(VTK.points(tsurf)))
    @test all(c -> c in (0.0, 1.0), vec(cs))
end

@testset "clean" begin
    # two triangles sharing an edge, stored with duplicated coincident points:
    # A=(0,0) B=(1,0) C=(1,1) D=(0,1), plus A'==A and C'==C as points 5 and 6
    pts = Float64[
        0 1 1 0 0 1
        0 0 1 1 0 1
        0 0 0 0 0 0
    ]
    pd = VTK.PolyData(pts; polys = ([1, 2, 3], [5, 3, 4]))
    @test VTK.npoints(pd) == 6
    cleaned = VTK.clean(pd)
    @test VTK.npoints(cleaned) == 4
    @test VTK.ncells(cleaned) == 2
    @test VTK.bounds(cleaned) == (0.0, 1.0, 0.0, 1.0, 0.0, 0.0)

    # explicit tolerance path runs and keeps the geometry
    cleaned2 = VTK.clean(pd; tolerance = 1.0e-12)
    @test VTK.npoints(cleaned2) == 4
    cleaned3 = VTK.clean(pd; absolute_tolerance = 1.0e-12, tolerance_is_absolute = true)
    @test VTK.npoints(cleaned3) == 4

    # degenerate poly collapses to a line with convert_polys_to_lines
    deg = VTK.PolyData(
        Float64[0 1 2; 0 0 0; 0 0 0]; polys = ([1, 2, 3],)
    )
    cl = VTK.clean(deg; convert_polys_to_lines = true, convert_lines_to_points = true)
    @test VTK.ncells(cl) >= 1
    @test all(Int(VTK.cell_type(cl, i).vtk_id) != 7 for i in 1:VTK.ncells(cl))  # no VTK_POLYGON left
end
