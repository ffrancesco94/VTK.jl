using GeometryBasics

@testset "gb_points" begin
    grid = unit_hex_grid()                       # from fixtures.jl
    pts = VTK.gb_points(grid)
    @test length(pts) == 8
    @test eltype(pts) == GeometryBasics.Point{3, Float64}
    @test Tuple(pts[2]) == (1.0, 0.0, 0.0)

    # write-through
    pts[1] = GeometryBasics.Point{3, Float64}((5.0, 6.0, 7.0))
    @test VTK.point_coordinates(grid, 1) == (5.0, 6.0, 7.0)

    # GC retention: owner chain keeps VTK storage alive
    pts2 = VTK.gb_points(grid)
    grid = nothing
    GC.gc()
    @test Tuple(pts2[2]) == (1.0, 0.0, 0.0)

    # copy mode detaches completely
    grid2 = unit_hex_grid()
    cpts = VTK.gb_points(grid2; copy = true)
    @test cpts isa Vector
    grid2 = nothing
    GC.gc()
    @test Tuple(cpts[1]) == (0.0, 0.0, 0.0)

    # Float32 preservation
    pd32, _ = mixed_topology_polydata()          # Float32 points fixture
    @test eltype(VTK.gb_points(pd32)) == GeometryBasics.Point{3, Float32}
end
