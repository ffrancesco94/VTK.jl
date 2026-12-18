using Test
using VTK

if !isdefined(@__MODULE__, :unit_hex_grid)
    include(joinpath(@__DIR__, "fixtures.jl"))
end

@testset "cells" begin
    # Unit hex + an interior-diagonal tetrahedron, constructed incrementally.
    grid = VTK.UnstructuredGrid()
    VTK.allocate!(grid, 2)
    pts = VTK.Points()
    VTK.npoints!(pts, 8)
    corners = unit_hex_corners()
    for (i, c) in enumerate(corners)
        pts[i] = c
    end
    VTK.set_points!(grid, pts)
    VTK.insert_cell!(grid, VTK.VTKCellTypes.VTK_HEXAHEDRON, 0:7)
    VTK.insert_cell!(grid, VTK.VTKCellTypes.VTK_TETRA, [0, 1, 2, 4])

    # registry: ids and names come from VTKBase
    @test VTK.cell_type(grid, 1) == VTK.VTKCellTypes.VTK_HEXAHEDRON
    @test VTK.cell_type(grid, 2) == VTK.VTKCellTypes.VTK_TETRA
    @test VTK.cell_type(grid, 1).vtk_id == 12
    @test VTK.cell_type(grid, 2).vtk_id == 10

    # connectivity is 1-based (WriteVTK convention)
    @test VTK.cell_connectivity(grid, 2) == [1, 2, 3, 5]

    # MeshCell has no == (struct equality falls back to ===); compare fields
    c1 = VTK.cell(grid, 1)
    @test c1 isa VTK.MeshCell
    @test c1.ctype == VTK.VTKCellTypes.VTK_HEXAHEDRON
    @test c1.connectivity == [1, 2, 3, 4, 5, 6, 7, 8]
    @test [c.ctype for c in VTK.eachcell(grid)] == [c.ctype for c in VTK.cells(grid)]
    @test [c.connectivity for c in VTK.eachcell(grid)] ==
        [c.connectivity for c in VTK.cells(grid)]
    @test length(VTK.cells(grid)) == VTK.ncells(grid)

    # points (vtkPoints stores coordinates as Float32 by default)
    @test collect(VTK.eachpoint(grid)) == corners
    coords = VTK.coordinates(grid)
    @test coords isa VTK.VTKDataArray{Float32}
    @test size(coords) == (3, 8)
    @test coords[1, 2] == 1.0
    @test coords[3, 5] == 1.0

    # VTKDataArray point input is accepted by the inverse constructor.
    grid2 = VTK.UnstructuredGrid(VTK.coordinates(grid), VTK.cells(grid))
    @test VTK.ncells(grid2) == 2
    @test VTK.npoints(grid2) == 8
    @test [c.ctype for c in VTK.cells(grid2)] == [c.ctype for c in VTK.cells(grid)]
    @test [c.connectivity for c in VTK.cells(grid2)] == [c.connectivity for c in VTK.cells(grid)]
    @test collect(VTK.eachpoint(grid2)) == corners

    # wrong point-matrix shape is rejected
    @test_throws ArgumentError VTK.UnstructuredGrid(zeros(2, 8), VTK.cells(grid))
end

@testset "cell normalization" begin
    CT = VTK.VTKCellTypes
    input = [
        VTK.MeshCell(CT.VTK_TETRA, [1, 2, 3, 5]),
        VTK.MeshCell(CT.VTK_HEXAHEDRON, collect(1:8)),
    ]

    types, offsets, connectivity = VTK._normalise_meshcells(input, 8)

    @test types == Int64[10, 12]
    @test offsets == Int64[0, 4, 12]
    @test connectivity == Int64[
        0, 1, 2, 4,
        0, 1, 2, 3, 4, 5, 6, 7,
    ]

    offsets, connectivity = VTK._normalise_polycells(
        [[1, 2, 3], [1, 2, 3, 4]],
        4,
        3,
        "polygon",
    )

    @test offsets == Int64[0, 3, 7]
    @test connectivity == Int64[0, 1, 2, 0, 1, 2, 3]

    types, offsets, connectivity = VTK._normalise_meshcells(VTK.MeshCell[], 0)

    @test isempty(types)
    @test offsets == Int64[0]
    @test isempty(connectivity)
end

@testset "bulk UnstructuredGrid construction" begin
    CT = VTK.VTKCellTypes
    points = unit_hex_points()
    hex = VTK.MeshCell(CT.VTK_HEXAHEDRON, collect(1:8))
    tet = VTK.MeshCell(CT.VTK_TETRA, [1, 2, 3, 5])

    # Matrix input, mixed cell ordering, and connectivity are preserved.
    mixed = VTK.UnstructuredGrid(points, [tet, hex])

    @test VTK.npoints(mixed) == 8
    @test VTK.ncells(mixed) == 2
    @test VTK.cell_type(mixed, 1) == CT.VTK_TETRA
    @test VTK.cell_type(mixed, 2) == CT.VTK_HEXAHEDRON
    @test VTK.cell_connectivity(mixed, 1) == [1, 2, 3, 5]
    @test VTK.cell_connectivity(mixed, 2) == collect(1:8)
    @test Array(VTK.coordinates(mixed)) == points
end

@testset "PolyData construction" begin
    CT = VTK.VTKCellTypes
    pd, points = mixed_topology_polydata()

    @test VTK.npoints(pd) == 6
    @test VTK.ncells(pd) == 5
    @test [VTK.cell_type(pd, i) for i in 1:5] == [
        CT.VTK_VERTEX,
        CT.VTK_POLY_VERTEX,
        CT.VTK_POLY_LINE,
        CT.VTK_POLYGON,
        CT.VTK_TRIANGLE_STRIP,
    ]
    @test [VTK.cell_connectivity(pd, i) for i in 1:5] == [
        [1],
        [2, 3],
        [1, 2, 3],
        [1, 2, 3, 4, 5],
        [1, 2, 3, 4],
    ]
    @test eltype(VTK.coordinates(pd)) == Float32
    @test Array(VTK.coordinates(pd)) == points
end

@testset "empty topology" begin
    ug = VTK.UnstructuredGrid(zeros(Float64, 3, 0), VTK.MeshCell[])

    @test VTK.npoints(ug) == 0
    @test VTK.ncells(ug) == 0
    @test isempty(VTK.cells(ug))

    pd = VTK.PolyData(zeros(Float32, 3, 4))

    @test VTK.npoints(pd) == 4
    @test VTK.ncells(pd) == 0
    @test isempty(VTK.cells(pd))
    @test Array(VTK.coordinates(pd)) == zeros(Float32, 3, 4)

    empty_pd = VTK.PolyData(zeros(Float32, 3, 0))
    @test VTK.npoints(empty_pd) == 0
    @test VTK.ncells(empty_pd) == 0
end

@testset "bulk constructor validation" begin
    CT = VTK.VTKCellTypes
    points = Float64[
        0 1 0 0
        0 0 1 0
        0 0 0 1
    ]

    # VTKBase.MeshCell enforces fixed arities before this constructor is
    # called. Variable-arity cells still need their minimum checked here.
    @test_throws ArgumentError VTK.UnstructuredGrid(
        points,
        [VTK.MeshCell(CT.VTK_POLY_LINE, [1])],
    )

    # Public connectivity is 1-based.
    @test_throws ArgumentError VTK.UnstructuredGrid(
        points,
        [VTK.MeshCell(CT.VTK_TETRA, [0, 2, 3, 4])],
    )
    @test_throws ArgumentError VTK.UnstructuredGrid(
        points,
        [VTK.MeshCell(CT.VTK_TETRA, [1, 2, 3, 5])],
    )

    # PolyData family-specific minimum arities.
    @test_throws ArgumentError VTK.PolyData(points; verts = (Int[],))
    @test_throws ArgumentError VTK.PolyData(points; lines = ([1],))
    @test_throws ArgumentError VTK.PolyData(points; polys = ([1, 2],))
    @test_throws ArgumentError VTK.PolyData(points; strips = ([1, 2],))

    # Bounds and noninteger PolyData IDs.
    @test_throws ArgumentError VTK.PolyData(points; verts = ([1, 5],))
    @test_throws ArgumentError VTK.PolyData(points; lines = ([0, 2],))
    @test_throws ArgumentError VTK.PolyData(points; polys = ([1, 2.0, 3],))

    # Each cell must itself be an iterable collection, not a scalar/string.
    @test_throws ArgumentError VTK.PolyData(points; verts = (1,))
    @test_throws ArgumentError VTK.PolyData(points; lines = ("ab",))

    @test_throws ArgumentError VTK.UnstructuredGrid(
        unit_hex_points(),
        unit_hex_cells();
        storage = :adopt,
    )
end

@testset "constructor precision and copy semantics" begin
    CT = VTK.VTKCellTypes
    ug_points = Float32[
        0 1 0 0
        0 0 1 0
        0 0 0 1
    ]
    expected_ug_points = copy(ug_points)
    input_cells = [VTK.MeshCell(CT.VTK_TETRA, [1, 2, 3, 4])]

    ug = VTK.UnstructuredGrid(ug_points, input_cells)
    ug_coordinates = VTK.coordinates(ug)

    @test eltype(ug_coordinates) == Float32
    @test Array(ug_coordinates) == expected_ug_points

    ug_points[1, 1] = 99
    input_cells[1].connectivity[1] = 2

    @test Array(ug_coordinates) == expected_ug_points
    @test VTK.cell_connectivity(ug, 1) == [1, 2, 3, 4]

    pd_points = Float32[
        0 1 0
        0 0 1
        0 0 0
    ]
    expected_pd_points = copy(pd_points)
    polygons = [[1, 2, 3]]

    pd = VTK.PolyData(pd_points; polys = polygons)
    pd_coordinates = VTK.coordinates(pd)

    @test eltype(pd_coordinates) == Float32
    @test Array(pd_coordinates) == expected_pd_points

    pd_points[1, 1] = 99
    polygons[1][1] = 3

    @test Array(pd_coordinates) == expected_pd_points
    @test VTK.cell_connectivity(pd, 1) == [1, 2, 3]
end
