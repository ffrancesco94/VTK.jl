using VTK
using Test

@testset "vtkDataArray core" begin
    # typed creation and zero-copy roundtrip
    da = VTK.DoubleArray_new(1)
    VTK.resize!(da, 5)
    @test VTK.ntuples(da) == 5
    @test VTK.ncomponents(da) == 1
    @test size(da) == (1, 5)

    v = VTK.raw_data(da)
    @test eltype(v) == Float64
    @test length(v) == 5
    v[3] = 42.0
    # zero-copy: mutation visible through the VTK component API (0-based)
    @test VTK.GetComponent(VTK._cp(VTK.vtkDataArray, da), 2, 0) == 42.0
    VTK.SetComponent(VTK._cp(VTK.vtkDataArray, da), 4, 0, -1.5)
    @test v[5] == -1.5

    # multi-component arrays reshape to (ncomp, ntuples)
    pts = VTK.FloatArray_new(3)
    VTK.resize!(pts, 7)
    @test size(pts) == (3, 7)
    m = VTK.data(pts)
    m[:, 2] = [1.0f0, 2.0f0, 3.0f0]
    @test VTK.GetComponent(VTK._cp(VTK.vtkDataArray, pts), 1, 2) == 3.0f0

    # names
    VTK.name!(da, "temperature")
    @test VTK.name(da) == "temperature"

    # Int arrays are supported with correct element type
    ia = VTK.IntArray_new(1)
    VTK.resize!(ia, 3)
    @test eltype(VTK.raw_data(ia)) == Int32
end

@testset "VTKDataArray{T} typed wrapper" begin
    # typed factory, resize, indexing, zero-copy visibility
    a = VTK.data_array(Float64, 3)
    @test eltype(a) == Float64
    @test size(a) == (3, 0)
    VTK.resize!(a, 4)
    @test size(a) == (3, 4)
    a[:, 2] = [1.0, 2.0, 3.0]
    @test a[2, 2] == 2.0
    @test vec(a[:, 2]) == [1.0, 2.0, 3.0]
    # writes through to the VTK storage
    @test VTK.GetComponent(VTK._cp(VTK.vtkDataArray, a.obj), 1, 2) == 3.0

    # type-stable indexing
    @inferred a[1, 1]
    @inferred eltype(a)

    # setindex! is visible through the typed view (component 3 1-based -> 0-based index 2)
    a[3, 4] = -7.5
    @test VTK.GetComponent(VTK._cp(VTK.vtkDataArray, a.obj), 3, 2) == -7.5

    # type mismatches are rejected
    @test_throws ArgumentError VTK.VTKDataArray{Float32}(a.obj)

    # discovery from an untyped factory smart pointer
    sp = VTK.FloatArray_new(2)
    VTK.resize!(sp, 3)
    ta = VTK.VTKDataArray(sp)
    @test eltype(ta) == Float32
    @test size(ta) == (2, 3)

    # all common CFD scalar types
    for T in (Float32, Float64, Int32, Int64, UInt8)
        arr = VTK.data_array(T)
        VTK.resize!(arr, 2)
        arr[1, 2] = T == UInt8 ? 0x2a : T(42)
        @test arr[1, 2] == (T == UInt8 ? 0x2a : T(42))
    end

    # resize refreshes the view; values survive reallocation. The grown
    # region is NOT zero-initialized by VTK, so zero it explicitly before
    # summing (a heap-dependent NaN/garbage flake otherwise).
    VTK.resize!(a, 6)
    a[:, 1] .= 0
    a[:, 3] .= 0
    a[:, 5] .= 0
    a[2:3, 6] .= 0
    @test size(a) == (3, 6)
    a[1, 6] = 99.0
    @test a[1, 6] == 99.0
    @test sum(a) ≈ 1.0 + 2.0 + 3.0 - 7.5 + 99.0

    # Structural changes through raw VTK calls and other wrappers invalidate
    # the cached buffer. The original wrapper must refresh before using it.
    VTK.resize!(a.obj, 7)
    VTK.SetComponent(a.obj, 6, 0, 12.5)
    @test a[1, 7] == 12.5
    @test size(a) == (3, 7)

    second = VTK.VTKDataArray(a.obj)
    VTK.resize!(second, 8)
    a[1, 8] = 42.25
    @test second[1, 8] == 42.25
    @test size(a) == (3, 8)

    VTK.resize!(second, 9)
    @test VTK.ntuples(a) == 9
    @test VTK.ncomponents(a) == 3
    VTK.resize!(second, 10)
    @test size(Array(a)) == (3, 10)
    VTK.resize!(second, 11)
    @test length(VTK.raw_data(a)) == 33

    # Explicit refresh is also available after a raw structural change.
    VTK.resize!(a.obj, 12)
    VTK.refresh!(a)
    @test size(a) == (3, 12)
    @test_throws ArgumentError VTK.resize!(a, -1)
    @test size(a) == (3, 12)
    @inferred a[1, 1]

    # field_array returns the typed wrapper
    ug = VTK.UnstructuredGrid()
    pts = VTK.Points()
    VTK.npoints!(pts, 2)
    pts[1] = (0.0, 0.0, 0.0)
    pts[2] = (1.0, 0.0, 0.0)
    VTK.set_points!(ug, pts)
    VTK.allocate!(ug, 1)
    VTK.insert_cell!(ug, VTK.VTK_HEXAHEDRON, [0, 0, 0, 0, 1, 1, 1, 1])
    da = VTK.data_array(Float64, 1)
    VTK.name!(da, "p")
    VTK.resize!(da, 2)
    da[1, 1] = 3.25
    da[1, 2] = 6.5
    VTK.add_array!(VTK.point_data(ug), da.obj)
    p = VTK.field_array(VTK.point_data(ug), "p")
    @test p isa VTK.VTKDataArray{Float64}
    @test p[1, 2] == 6.5
    p[1, 2] = -1.0
    @test da[1, 2] == -1.0
end
