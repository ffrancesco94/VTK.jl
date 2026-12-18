using VTK
using Test

if !isdefined(@__MODULE__, :unit_hex_grid)
    include(joinpath(@__DIR__, "fixtures.jl"))
end

# Legacy VTK format I/O (.vtk). Round-trips through VTK.jl's own
# reader/writer; the writer emits ASCII legacy format.

@testset "legacy VTK I/O" begin
    mktempdir() do dir
        # ---- unstructured grid round-trip ----
        ug = hex_mesh_with_temperature()

        path = joinpath(dir, "hex.vtk")
        VTK.write_legacy_vtk(ug, path)
        @test isfile(path)

        ug2 = VTK.read_legacy_vtk(path)
        @test ug2 isa VTK.vtkSmartPointerAllocated{VTK.vtkUnstructuredGrid}
        @test VTK.npoints(ug2) == 8
        @test VTK.ncells(ug2) == 1
        @test VTK.cell_type(ug2, 1).vtk_id == 12  # VTK_HEXAHEDRON

        da2 = VTK.field_array(VTK.point_data(ug2), "temperature")
        @test da2 !== nothing
        @test vec(VTK.data(da2)) ≈ [0, 1, 2, 1, 1, 2, 3, 2]

        # coordinates preserved
        c = VTK.data(VTK.points_array(VTK.points(ug2)))
        @test c[:, 1] == [0, 0, 0]
        @test c[:, 7] == [1, 1, 1]

        # XML PolyData roundtrips are covered in io_xml.jl.

        # ---- missing file error ----
        @test_throws VTK.VTKError VTK.read_legacy_vtk(joinpath(dir, "nonexistent.vtk"))
    end
end
