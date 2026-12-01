using VTK
using Test

if !isdefined(@__MODULE__, :unit_hex_grid)
    include(joinpath(@__DIR__, "fixtures.jl"))
end

@testset "generated smart-pointer overloads" begin
    pts = VTK.Points_new()
    VTK.SetNumberOfPoints(pts, 1)
    VTK.SetPoint(pts, 0, 1.0, 2.0, 3.0)
    @test VTK.GetPoint(pts, 0) == (1.0, 2.0, 3.0)

    grid = VTK.UnstructuredGrid_new()
    VTK.SetPoints(grid, pts)
    @test VTK.npoints(grid) == 1

    # Raw-pointer calls remain supported for low-level users and downcasts.
    @test VTK.GetNumberOfPoints(VTK._cp(VTK.vtkPointSet, grid)) == 1

    plane = VTK.plane((1.0, 0.0, 0.0), (1.0, 0.0, 0.0))
    clip = VTK.TableBasedClipDataSet_new()
    VTK.SetInputData(clip, grid)
    VTK.SetClipFunction(clip, plane)
    VTK.SetInsideOut(clip, true)
    VTK.Update(clip)
    @test VTK.GetOutput(clip) isa VTK.CxxWrap.CxxWrapCore.SmartPointer

    VTK.InsideOutOff(clip)
    @test VTK.GetInsideOut(clip) == 0
    VTK.InsideOutOn(clip)
    @test VTK.GetInsideOut(clip) == 1
end

@testset "public VTK parent chains" begin
    @test VTK.vtkImageData <: VTK.vtkDataSet
    @test VTK.vtkRectilinearGrid <: VTK.vtkDataSet
    @test VTK.vtkMultiBlockDataSet <: VTK.vtkDataObject
    @test VTK.vtkIdTypeArray <: VTK.vtkDataArray
    @test VTK.vtkXMLMultiBlockDataReader <: VTK.vtkXMLReader
    @test VTK.vtkXMLMultiBlockDataWriter <: VTK.vtkXMLWriter
end

struct NotAVTKHandle end

@testset "low-level input validation" begin
    pts = VTK.Points()
    @test_throws ArgumentError VTK.data_array(Float64, 0)
    @test_throws ArgumentError VTK.data_array(Float64, -1)
    @test_throws ArgumentError VTK.npoints!(pts, -1)
    VTK.npoints!(pts, 4)
    for (i, xyz) in enumerate(((0, 0, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1)))
        pts[i] = xyz
    end
    @test_throws BoundsError pts[0] = (0, 0, 0)
    @test_throws BoundsError pts[5] = (0, 0, 0)
    @test_throws ArgumentError pts[1] = (0, 0)
    @test_throws ArgumentError pts[1] = (0, 0, "bad")

    grid = VTK.UnstructuredGrid()
    VTK.set_points!(grid, pts)
    @test_throws ArgumentError VTK.allocate!(grid, -1)
    VTK.allocate!(grid, 1)
    @test_throws ArgumentError VTK.insert_cell!(grid, VTK.VTK_TETRA, [0, 1, 2])
    @test_throws ArgumentError VTK.insert_cell!(grid, VTK.VTK_TETRA, [0, 1, 2, 4])
    @test_throws ArgumentError VTK.insert_cell!(grid, VTK.VTK_TETRA, [0, 1, 2, -1])
    @test_throws ArgumentError VTK.insert_cell!(grid, 999, [0, 1, 2, 3])
    @test VTK.ncells(grid) == 0
    VTK.insert_cell!(grid, VTK.VTK_TETRA, [0, 1, 2, 3])
    @test VTK.ncells(grid) == 1
    @test_throws BoundsError VTK.point_coordinates(grid, 0)
    @test_throws BoundsError VTK.point_coordinates(grid, 5)
    @test_throws BoundsError VTK.cell_type(grid, 0)
    @test_throws BoundsError VTK.cell_connectivity(grid, 2)

    @test_throws ArgumentError VTK.MultiBlockDataSet(-1)
    mb = VTK.MultiBlockDataSet(1)
    @test_throws BoundsError VTK.set_block!(mb, 0, grid)
    @test_throws BoundsError VTK.set_block!(mb, 2, grid)

    @test_throws MethodError size(NotAVTKHandle())
    @test_throws MethodError length(NotAVTKHandle())
    @test_throws MethodError NotAVTKHandle()[1] = (0, 0, 0)

    @test_throws ArgumentError VTK.plane((0, 0), (1, 0, 0))
    @test_throws ArgumentError VTK.plane((0, 0, 0), (1, 0))
    @test_throws ArgumentError VTK.line_source((0, 0), (1, 1, 1))
    @test_throws ArgumentError VTK.line_source((0, 0, 0), (1, 1, 1); resolution = 0)
    @test_throws ArgumentError VTK.sample_over_line(
        grid, (0, 0, 0), (1, 1, 1); resolution = -1
    )
    @test !isdefined(VTK, :particle_tracer)
    @test isdefined(VTK.Experimental, :particle_tracer)
end

@testset "downcast and unsupported-type policy" begin
    generic = VTK.GenericDataObjectForTesting()
    fallback = VTK.downcast(generic)
    @test VTK.GetClassName(fallback) == "vtkDataObject"
    @test fallback isa VTK.CxxWrap.CxxWrapCore.SmartPointer

    derived = VTK.DerivedPolyDataForTesting()
    @test VTK.GetClassName(derived) == "vtkJuliaDerivedPolyData"
    @test VTK.downcast(derived) isa VTK.vtkSmartPointerAllocated{VTK.vtkPolyData}
    @test_throws VTK.VTKTypeError VTK.downcast(VTK.NullDataObjectForTesting())
    @test_throws VTK.VTKTypeError VTK.PolyData(VTK.UnstructuredGrid())

    grid = VTK.UnstructuredGrid()
    VTK.AddStringArrayForTesting(VTK.GetPointData(grid), "labels")
    @test haskey(VTK.point_data(grid), "labels")
    @test_throws VTK.VTKUnsupportedTypeError VTK.field_array(VTK.point_data(grid), "labels")
    @test_throws VTK.VTKUnsupportedTypeError VTK.field_array_raw(VTK.point_data(grid), "labels")

end

# Auto-generated shim (gen/wrapit/auto_shim.jl): factories and macro
# accessors derived from the VTK headers.
@testset "auto-generated shim accessors and factories" begin
    ug = hex_mesh_with_temperature()
    f = VTK.TableBasedClipDataSet_new()
    VTK.SetInputData(VTK._cp(VTK.vtkAlgorithm, f), VTK._cp(VTK.vtkDataObject, ug))
    p = VTK.plane((1.0, 0.0, 0.0), (1.0, 1.0, 1.0))
    VTK.SetClipFunction(
        VTK._cp(VTK.vtkTableBasedClipDataSet, f),
        VTK._cp(VTK.vtkImplicitFunction, p)
    )
    # vtkBooleanMacro: On/Off + typed getter
    VTK.InsideOutOn(VTK._cp(VTK.vtkTableBasedClipDataSet, f))
    @test VTK.GetInsideOut(VTK._cp(VTK.vtkTableBasedClipDataSet, f)) == 1
    VTK.InsideOutOff(VTK._cp(VTK.vtkTableBasedClipDataSet, f))
    @test VTK.GetInsideOut(VTK._cp(VTK.vtkTableBasedClipDataSet, f)) == 0
    # vtkBooleanMacro with a C++ bool
    VTK.SetUseValueAsOffset(VTK._cp(VTK.vtkTableBasedClipDataSet, f), true)
    @test VTK.GetUseValueAsOffset(VTK._cp(VTK.vtkTableBasedClipDataSet, f)) == true
    # vtkSetFilePathMacro/vtkGetFilePathMacro on the XML base classes
    mktempdir() do dir
        path = joinpath(dir, "x.vtu")
        w = VTK.XMLUnstructuredGridWriter_new()
        VTK.SetFileName(VTK._cp(VTK.vtkXMLWriterBase, w), path)
        @test VTK.GetFileName(VTK._cp(VTK.vtkXMLWriterBase, w)) == path
    end
    # auto-generated factory for a class without a hand-written one
    pd = VTK.PolyData_new()
    @test VTK.ncells(pd) == 0
    @test VTK.npoints(pd) == 0
end
