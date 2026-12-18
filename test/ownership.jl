using VTK
using Test

if !isdefined(@__MODULE__, :unit_hex_grid)
    include(joinpath(@__DIR__, "fixtures.jl"))
end

@testset "array storage survives unrelated allocations and GC" begin
    raw = VTK.DoubleArray_new(1)
    VTK.resize!(raw, 2)
    raw_view = VTK.raw_data(raw)
    raw_view[1] = 7.0

    typed = VTK.data_array(Float64, 1)
    VTK.resize!(typed, 3)
    typed[1, 2] = 123.0

    for _ in 1:1000
        temporary_grid = VTK.UnstructuredGrid()
        temporary_array = VTK.data_array(Float64, 1)
        VTK.resize!(temporary_array, 4)
    end
    GC.gc(true)

    @test raw_view[1] == 7.0
    @test VTK.ntuples(raw) == 2
    @test typed[1, 2] == 123.0
end

function detached_field_view()
    grid = VTK.UnstructuredGrid(zeros(Float64, 3, 3), VTK.MeshCell[])
    array = VTK.data_array(Float64, 1)
    VTK.resize!(array, 3)
    array[1, :] = [5.0, 6.0, 7.0]
    VTK.name!(array, "myvals")
    VTK.add_array!(VTK.point_data(grid), array)
    return VTK.data(VTK.field_array_raw(VTK.point_data(grid), "myvals"))
end

@testset "views own their storage (wrapper-owns)" begin
    # Views handed out by data()/raw_data() are derived from an owning
    # VTKDataArray wrapper, so dropping direct owner references must not
    # invalidate them.
    da = VTK.data_array(Float64, 1)
    VTK.resize!(da, 4)
    da[1, :] = [1.0, 2.0, 3.0, 4.0]
    flat = VTK.raw_data(da.obj)
    mat = VTK.data(da.obj)
    da = nothing
    for _ in 1:3
        GC.gc(true)
    end
    @test flat == [1.0, 2.0, 3.0, 4.0]
    @test mat == [1.0 2.0 3.0 4.0]

    a = VTK.data_array(Float64, 1)
    VTK.resize!(a, 2)
    a[1, :] = [10.0, 20.0]
    v = VTK.raw_data(a)
    a = nothing
    for _ in 1:3
        GC.gc(true)
    end
    @test v == [10.0, 20.0]

    # Both the grid and the attached array wrapper leave scope before GC.
    view_of_grid = detached_field_view()
    for _ in 1:3
        GC.gc(true)
    end
    @test view_of_grid == [5.0 6.0 7.0]
end

function bulk_gc_unstructured()
    points = Float32[
        0 1 0 0
        0 0 1 0
        0 0 0 1
    ]
    input_cells = [
        VTK.MeshCell(VTK.VTKCellTypes.VTK_TETRA, [1, 2, 3, 4]),
    ]

    grid = VTK.UnstructuredGrid(points, input_cells)
    coordinate_view = VTK.coordinates(grid)

    return grid, coordinate_view, copy(points)
end

function bulk_gc_polydata()
    points = Float32[
        0 1 0
        0 0 1
        0 0 0
    ]
    polygons = [[1, 2, 3]]

    pd = VTK.PolyData(points; polys = polygons)
    coordinate_view = VTK.coordinates(pd)

    return pd, coordinate_view, copy(points)
end

@testset "bulk construction GC stress" begin
    ug, ug_coordinates, expected_ug = bulk_gc_unstructured()
    pd, pd_coordinates, expected_pd = bulk_gc_polydata()

    for _ in 1:3
        GC.gc(true)
    end

    @test Array(ug_coordinates) == expected_ug
    @test Array(pd_coordinates) == expected_pd
    @test VTK.cell_connectivity(ug, 1) == [1, 2, 3, 4]
    @test VTK.cell_connectivity(pd, 1) == [1, 2, 3]

    # The extracted coordinate views must remain valid without their grids.
    ug = nothing
    pd = nothing

    for _ in 1:3
        GC.gc(true)
    end
    VTK.drain_vtk_deletions(force = true)

    @test Array(ug_coordinates) == expected_ug
    @test Array(pd_coordinates) == expected_pd
end

function detached_active_array()
    grid = unit_hex_grid()
    VTK.point_data(grid)["temperature"] = collect(1.0:8.0)
    VTK.activate!(grid, "temperature"; attribute = :scalars)
    return VTK.active_array(grid; attribute = :scalars)
end

@testset "active-array ownership" begin
    active = detached_active_array()
    GC.gc(true)

    @test VTK.name(active) == "temperature"
    @test vec(VTK.data(active)) == collect(1.0:8.0)

    active[1, 1] = 20.0
    @test active[1, 1] == 20.0
end

@testset "multiblock ownership" begin
    grid = VTK.UnstructuredGrid(zeros(Float64, 3, 1), VTK.MeshCell[])
    child = VTK.block(
        let parent = VTK.MultiBlockDataSet(1)
            VTK.set_block!(parent, 1, grid)
            parent
        end,
        1,
    )
    grid = nothing
    for _ in 1:3
        GC.gc(true)
    end
    @test VTK.npoints(child) == 1

    parent = VTK.MultiBlockDataSet(1)
    VTK.set_block!(parent, 1, child)
    child = nothing
    for _ in 1:3
        GC.gc(true)
    end
    @test VTK.npoints(VTK.block(parent, 1)) == 1
end

@testset "pipeline survivors under GC pressure" begin
    grid = hex_mesh_with_temperature()
    plane = VTK.plane((1.0, 0.0, 0.0), (1.0, 1.0, 1.0))
    for _ in 1:50
        temporary = hex_mesh_with_temperature()
        VTK.clip(temporary, plane; insideout = true)
    end
    GC.gc(true)
    @test VTK.npoints(grid) == 8
end
