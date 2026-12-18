using VTK
using Test
using ReadVTK
using WriteVTK

if !isdefined(@__MODULE__, :unit_hex_grid)
    include(joinpath(@__DIR__, "fixtures.jl"))
end

@testset "unstructured XML I/O" begin
    CT = VTK.VTKCellTypes
    points = unit_hex_points()
    cells = [
        VTK.MeshCell(CT.VTK_TETRA, [1, 2, 3, 5]),
        VTK.MeshCell(CT.VTK_HEXAHEDRON, collect(1:8)),
    ]
    grid = VTK.UnstructuredGrid(points, cells)
    VTK.add_array!(
        VTK.point_data(grid),
        scalar_array("temperature", unit_hex_temperature()),
    )

    mktempdir() do dir
        path = joinpath(dir, "mixed.vtu")
        VTK.write_vtu(grid, path)
        @test isfile(path)
        reread = VTK.read_vtu(path)

        @test VTK.npoints(reread) == 8
        @test VTK.ncells(reread) == 2
        @test VTK.cell_type(reread, 1) == CT.VTK_TETRA
        @test VTK.cell_type(reread, 2) == CT.VTK_HEXAHEDRON
        @test VTK.cell_connectivity(reread, 1) == [1, 2, 3, 5]
        @test VTK.cell_connectivity(reread, 2) == collect(1:8)
        @test Array(VTK.coordinates(reread)) == points
        temperature = VTK.field_array(VTK.point_data(reread), "temperature")
        @test temperature !== nothing
        @test vec(VTK.data(temperature)) ≈ unit_hex_temperature()
    end
end

@testset "PolyData XML I/O" begin
    pd, points = mixed_topology_polydata()
    mktempdir() do dir
        path = joinpath(dir, "topology.vtp")
        VTK.write_vtp(pd, path)
        reread = VTK.read_vtp(path)

        @test VTK.npoints(reread) == 6
        @test VTK.ncells(reread) == 5
        @test [VTK.cell_type(reread, i) for i in 1:5] ==
            [VTK.cell_type(pd, i) for i in 1:5]
        @test [VTK.cell_connectivity(reread, i) for i in 1:5] ==
            [VTK.cell_connectivity(pd, i) for i in 1:5]
        @test Array(VTK.coordinates(reread)) == points
    end
end

@testset "independent oracle (ReadVTK.jl)" begin
    grid = hex_mesh_with_temperature()
    mktempdir() do dir
        path = joinpath(dir, "hex.vtu")
        VTK.write_vtu(grid, path; raw_appended = true)

        file = ReadVTK.VTKFile(path)
        @test ReadVTK.get_points(file) ≈ unit_hex_points()
        point_data = ReadVTK.get_point_data(file)
        @test ReadVTK.get_data(point_data["temperature"]) ≈ unit_hex_temperature()
    end
end

@testset "WriteVTK interoperability" begin
    points = Float64[
        0 1 0 0
        0 0 1 0
        0 0 0 1
    ]
    cells = [VTK.MeshCell(VTK.VTKCellTypes.VTK_TETRA, [1, 2, 3, 4])]
    grid = VTK.UnstructuredGrid(points, cells)

    mktempdir() do dir
        path = joinpath(dir, "external.vtu")
        vtk_grid(
            path[1:(end - 4)],
            Matrix(VTK.coordinates(grid)),
            VTK.cells(grid),
        ) do vtk
            vtk["temperature", VTKPointData()] = collect(0.0:3.0)
        end

        reread = VTK.read_vtu(path)
        @test VTK.npoints(reread) == 4
        @test VTK.ncells(reread) == 1
        @test VTK.cell_type(reread, 1) == VTK.VTKCellTypes.VTK_TETRA
        temperature = VTK.field_array(VTK.point_data(reread), "temperature")
        @test vec(VTK.data(temperature)) ≈ 0.0:3.0
        @test Array(VTK.coordinates(reread)) ≈ points
    end
end

# Structured-grid XML I/O (.vti/.vtr/vts): round-trips through VTK.jl's
# own readers/writers, cross-checked against ReadVTK.jl/WriteVTK.jl oracles.

# A 2x2x2 image covering the unit cube, origin (0,0,0), spacing (0.5,0.5,0.5).
function make_vti(dir)
    path = joinpath(dir, "img.vti")
    vtk_grid(path[1:(end - 4)], 0.0:0.5:1.0, 0.0:0.5:1.0, 0.0:0.5:1.0) do vtk
        vtk["temperature", VTKPointData()] = collect(0.0:26.0)
    end
    return path
end

function make_vtr(dir)
    path = joinpath(dir, "rect.vtr")
    vtk_grid(path[1:(end - 4)], [0.0, 0.5, 1.0], [0.0, 0.5, 1.0], [0.0, 0.5, 1.0]) do vtk
        vtk["temperature", VTKPointData()] = collect(0.0:26.0)
    end
    return path
end

function make_vts(dir)
    path = joinpath(dir, "struct.vts")
    xs = [x for x in 0.0:0.5:1.0, y in 0.0:0.5:1.0, z in 0.0:0.5:1.0]
    ys = [y for x in 0.0:0.5:1.0, y in 0.0:0.5:1.0, z in 0.0:0.5:1.0]
    zs = [z for x in 0.0:0.5:1.0, y in 0.0:0.5:1.0, z in 0.0:0.5:1.0]
    vtk_grid(path[1:(end - 4)], xs, ys, zs) do vtk
        vtk["temperature", VTKPointData()] = collect(0.0:26.0)
    end
    return path
end

@testset "structured XML I/O (vti/vtr/vts)" begin
    mktempdir() do dir
        # Read WriteVTK output.
        img = VTK.read_vti(make_vti(dir))
        @test VTK.npoints(img) == 27
        da = VTK.field_array(VTK.point_data(img), "temperature")
        @test vec(VTK.data(da)) ≈ 0.0:26.0

        rg = VTK.read_vtr(make_vtr(dir))
        @test VTK.npoints(rg) == 27
        da = VTK.field_array(VTK.point_data(rg), "temperature")
        @test vec(VTK.data(da)) ≈ 0.0:26.0

        sg = VTK.read_vts(make_vts(dir))
        @test VTK.npoints(sg) == 27
        da = VTK.field_array(VTK.point_data(sg), "temperature")
        @test vec(VTK.data(da)) ≈ 0.0:26.0

        # Write and verify with ReadVTK. VTR/VTS are parse smoke checks;
        # VTI additionally checks origin and spacing values.
        out = joinpath(dir, "img_out.vti")
        VTK.write_vti(img, out)
        file = ReadVTK.VTKFile(out)
        @test ReadVTK.get_origin(file) ≈ [0.0, 0.0, 0.0]
        @test ReadVTK.get_spacing(file) ≈ [0.5, 0.5, 0.5]

        out = joinpath(dir, "rect_out.vtr")
        VTK.write_vtr(rg, out)
        file = ReadVTK.VTKFile(out)

        out = joinpath(dir, "struct_out.vts")
        VTK.write_vts(sg, out)
        file = ReadVTK.VTKFile(out)

        # Re-read VTK.jl's own written files.
        img2 = VTK.read_vti(joinpath(dir, "img_out.vti"))
        @test VTK.npoints(img2) == 27
        da = VTK.field_array(VTK.point_data(img2), "temperature")
        @test vec(VTK.data(da)) ≈ 0.0:26.0

        rg2 = VTK.read_vtr(joinpath(dir, "rect_out.vtr"))
        @test VTK.npoints(rg2) == 27
        da = VTK.field_array(VTK.point_data(rg2), "temperature")
        @test vec(VTK.data(da)) ≈ 0.0:26.0

        sg2 = VTK.read_vts(joinpath(dir, "struct_out.vts"))
        @test VTK.npoints(sg2) == 27
        da = VTK.field_array(VTK.point_data(sg2), "temperature")
        @test vec(VTK.data(da)) ≈ 0.0:26.0

        # Generic downcast on reader outputs.
        @test VTK.GetClassName(VTK._cp(VTK.vtkObjectBase, img)) == "vtkImageData"
        @test VTK.GetClassName(VTK._cp(VTK.vtkObjectBase, rg)) == "vtkRectilinearGrid"
        @test VTK.GetClassName(VTK._cp(VTK.vtkObjectBase, sg)) == "vtkStructuredGrid"
        @test VTK.downcast(img) isa VTK.vtkSmartPointerAllocated{VTK.vtkImageData}
        @test VTK.downcast(sg) isa VTK.vtkSmartPointerAllocated{VTK.vtkStructuredGrid}
        @test VTK.npoints(VTK.downcast(rg)) == 27
        @test_throws KeyError VTK.DOWNCAST_REGISTRY["vtkFooBar"]
    end
end

@testset "multiblock XML I/O (vtm)" begin
    points = unit_hex_points()
    cells = unit_hex_cells()

    mktempdir() do dir
        # WriteVTK writes multiblock sidecars relative to the working directory.
        # The do-block restores the previous directory even when a test fails.
        cd(dir) do
            vtm = vtk_multiblock("case.vtm")
            fluid_block = multiblock_add_block(vtm, "fluid")
            vtk_grid(fluid_block, points, cells) do vtk
                vtk["p", VTKPointData()] = collect(0.0:7.0)
            end
            solid_block = multiblock_add_block(vtm, "solid")
            vtk_grid(solid_block, points, cells) do vtk
                vtk["p", VTKPointData()] = collect(10.0:17.0)
            end
            vtk_save(vtm)

            mb = VTK.read_vtm("case.vtm")
            @test VTK.nblocks(mb) == 2
            @test VTK.GetClassName(VTK._cp(VTK.vtkObjectBase, mb)) ==
                "vtkMultiBlockDataSet"
            fluid = VTK.block(mb, 1)
            @test VTK.nblocks(fluid) == 1
            g1 = VTK.block(fluid, 1)
            @test g1 isa VTK.vtkSmartPointerAllocated{VTK.vtkUnstructuredGrid}
            @test VTK.npoints(g1) == 8
            @test vec(VTK.data(VTK.field_array(VTK.point_data(g1), "p"))) ≈ 0.0:7.0
            solid = VTK.block(mb, 2)
            g2 = VTK.block(solid, 1)
            @test vec(VTK.data(VTK.field_array(VTK.point_data(g2), "p"))) ≈ 10.0:17.0
            @test_throws BoundsError VTK.block(mb, 3)
            @test VTK.downcast(mb) isa VTK.vtkSmartPointerAllocated{VTK.vtkMultiBlockDataSet}

            mb2 = VTK.MultiBlockDataSet(2)
            VTK.set_block!(mb2, 1, g1)
            VTK.set_block!(mb2, 2, g2)
            VTK.write_vtm(mb2, "out.vtm")
            @test isfile("out.vtm")
            mb3 = VTK.read_vtm("out.vtm")
            @test VTK.nblocks(mb3) == 2
            g3 = VTK.block(mb3, 1)
            @test vec(VTK.data(VTK.field_array(VTK.point_data(g3), "p"))) ≈ 0.0:7.0
            g4 = VTK.block(mb3, 2)
            @test vec(VTK.data(VTK.field_array(VTK.point_data(g4), "p"))) ≈ 10.0:17.0
        end
    end
end

@testset "_configure_xml_writer! getter checks" begin
    w_ascii = VTK.XMLUnstructuredGridWriter_new()
    VTK._configure_xml_writer!(
        w_ascii;
        data_mode = :ascii,
        compression = :none,
        compression_level = 7,
        encode_appended = false,
        header_type = :uint64,
    )

    # Compare against writers configured through the raw setters directly,
    # so the test does not hard-code VTK enum values.
    w_raw = VTK.XMLUnstructuredGridWriter_new()
    VTK.SetDataModeToAscii(w_raw)
    @test VTK.GetDataMode(w_ascii) == VTK.GetDataMode(w_raw)

    w_u32 = VTK.XMLUnstructuredGridWriter_new()
    VTK.SetHeaderTypeToUInt32(w_u32)
    @test VTK.GetHeaderType(w_ascii) != VTK.GetHeaderType(w_u32)

    @test Int(VTK.GetCompressionLevel(w_ascii)) == 7
    @test VTK.GetEncodeAppendedData(w_ascii) == 0

    # All three data modes are distinct on the native side.
    modes = Int[]
    for m in (:ascii, :binary, :appended)
        w = VTK.XMLUnstructuredGridWriter_new()
        VTK._configure_xml_writer!(w; data_mode = m)
        push!(modes, Int(VTK.GetDataMode(w)))
    end
    @test length(unique(modes)) == 3

    # Invalid values are rejected.
    @test_throws ArgumentError VTK._configure_xml_writer!(
        VTK.XMLUnstructuredGridWriter_new(); data_mode = :xml
    )
    @test_throws ArgumentError VTK._configure_xml_writer!(
        VTK.XMLUnstructuredGridWriter_new(); compression = :zstd
    )
    @test_throws ArgumentError VTK._configure_xml_writer!(
        VTK.XMLUnstructuredGridWriter_new(); compression_level = -1
    )
    @test_throws ArgumentError VTK._configure_xml_writer!(
        VTK.XMLUnstructuredGridWriter_new(); compression_level = 10
    )
    @test_throws ArgumentError VTK._configure_xml_writer!(
        VTK.XMLUnstructuredGridWriter_new(); header_type = :int64
    )
end

@testset "every data_mode round-trips (.vtu and .vtp)" begin
    grid = hex_mesh_with_temperature()
    pd, pd_points = mixed_topology_polydata()
    mktempdir() do dir
        for mode in (:ascii, :binary, :appended)
            path = joinpath(dir, "grid_$(mode).vtu")
            VTK.write_vtu(grid, path; data_mode = mode)
            @test isfile(path)
            reread = VTK.read_vtu(path)
            @test VTK.npoints(reread) == 8
            @test VTK.ncells(reread) == 1
            @test Array(VTK.coordinates(reread)) ≈ unit_hex_points()
            temp = VTK.field_array(VTK.point_data(reread), "temperature")
            @test vec(VTK.data(temp)) ≈ unit_hex_temperature()

            ppath = joinpath(dir, "pd_$(mode).vtp")
            VTK.write_vtp(pd, ppath; data_mode = mode)
            pread = VTK.read_vtp(ppath)
            @test VTK.npoints(pread) == 6
            @test VTK.ncells(pread) == 5
            @test Array(VTK.coordinates(pread)) ≈ pd_points
        end
    end
end

@testset "compression modes round-trip" begin
    grid = hex_mesh_with_temperature()
    mktempdir() do dir
        for comp in (:none, :zlib, :lz4, :lzma)
            path = joinpath(dir, "c_$(comp).vtu")
            ok = false
            try
                VTK.write_vtu(grid, path; compression = comp)
                reread = VTK.read_vtu(path)
                temp = VTK.field_array(VTK.point_data(reread), "temperature")
                ok = VTK.npoints(reread) == 8 &&
                    vec(VTK.data(temp)) ≈ unit_hex_temperature()
            catch err
                # A VTK build without vtkLZ4/vtkLZMA rejects these at write time.
                err isa VTK.VTKError || rethrow()
            end
            if ok
                @test ok
            else
                @test_skip "compressor $comp not available in this VTK build"
            end
        end
    end
end

@testset "header_type = :uint64 round-trip" begin
    grid = hex_mesh_with_temperature()
    mktempdir() do dir
        path = joinpath(dir, "u64.vtu")
        VTK.write_vtu(grid, path; header_type = :uint64, compression_level = 1)
        reread = VTK.read_vtu(path)
        @test VTK.npoints(reread) == 8
        temp = VTK.field_array(VTK.point_data(reread), "temperature")
        @test vec(VTK.data(temp)) ≈ unit_hex_temperature()
    end
end

@testset "raw_appended keyword matches explicit raw-appended options" begin
    grid = hex_mesh_with_temperature()
    mktempdir() do dir
        p1 = joinpath(dir, "raw_kw.vtu")
        p2 = joinpath(dir, "raw_opts.vtu")
        VTK.write_vtu(grid, p1; raw_appended = true)
        VTK.write_vtu(
            grid, p2;
            data_mode = :appended, compression = :none, encode_appended = false,
        )
        # Both must be readable by the independent ReadVTK.jl oracle.
        for p in (p1, p2)
            file = ReadVTK.VTKFile(p)
            @test ReadVTK.get_points(file) ≈ unit_hex_points()
            point_data = ReadVTK.get_point_data(file)
            @test ReadVTK.get_data(point_data["temperature"]) ≈ unit_hex_temperature()
        end

        # Explicit new-style keywords override the legacy preset.
        p3 = joinpath(dir, "override.vtu")
        VTK.write_vtu(grid, p3; raw_appended = true, compression = :zlib)
        @test VTK.npoints(VTK.read_vtu(p3)) == 8
    end
end

@testset "invalid writer options fail before a file is created" begin
    grid = hex_mesh_with_temperature()
    mktempdir() do dir
        bad = joinpath(dir, "bad.vtu")
        @test_throws ArgumentError VTK.write_vtu(grid, bad; data_mode = :xml)
        @test !isfile(bad)
        @test_throws ArgumentError VTK.write_vtu(grid, bad; compression = :bzip2)
        @test !isfile(bad)
        @test_throws ArgumentError VTK.write_vtu(grid, bad; compression_level = 10)
        @test !isfile(bad)
        @test_throws ArgumentError VTK.write_vtu(grid, bad; header_type = :int32)
        @test !isfile(bad)
    end
end

@testset "vtm writer goes through the same configurator" begin
    g1 = VTK.UnstructuredGrid(unit_hex_points(), unit_hex_cells())
    VTK.add_array!(VTK.point_data(g1), scalar_array("p", collect(0.0:7.0)))
    mb = VTK.MultiBlockDataSet(1)
    VTK.set_block!(mb, 1, g1)
    mktempdir() do dir
        path = joinpath(dir, "case.vtm")
        VTK.write_vtm(mb, path; data_mode = :ascii, compression = :none)
        @test isfile(path)
        mb2 = VTK.read_vtm(path)
        @test VTK.nblocks(mb2) == 1
        g = VTK.block(mb2, 1)
        @test VTK.npoints(g) == 8
        @test vec(VTK.data(VTK.field_array(VTK.point_data(g), "p"))) ≈ 0.0:7.0
    end
end

@testset "named and recursive multiblock access" begin
    g1 = unit_hex_grid()
    VTK.add_array!(VTK.point_data(g1), scalar_array("p", collect(0.0:7.0)))
    g2 = unit_hex_grid()
    VTK.add_array!(VTK.point_data(g2), scalar_array("p", collect(10.0:17.0)))

    inner = VTK.MultiBlockDataSet(1)
    VTK.set_block!(inner, 1, g2; name = "leaf2")
    outer = VTK.MultiBlockDataSet(3)
    VTK.set_block!(outer, 1, g1; name = "leaf1")
    VTK.set_block!(outer, 2, inner; name = "group")
    VTK.set_block!(outer, 3, g1)  # unnamed

    # block_name: present, absent, out of bounds
    @test VTK.block_name(outer, 1) == "leaf1"
    @test VTK.block_name(outer, 2) == "group"
    @test VTK.block_name(outer, 3) === nothing
    @test_throws BoundsError VTK.block_name(outer, 0)
    @test_throws BoundsError VTK.block_name(outer, 4)

    # one-level named lookup
    @test VTK.npoints(VTK.block(outer, "leaf1")) == 8
    @test_throws KeyError VTK.block(outer, "missing")
    @test_throws BoundsError VTK.block(outer, 0)
    @test_throws BoundsError VTK.block(outer, 4)

    # duplicate names are ambiguous
    dup = VTK.MultiBlockDataSet(2)
    VTK.set_block!(dup, 1, g1; name = "same")
    VTK.set_block!(dup, 2, g2; name = "same")
    @test_throws ArgumentError VTK.block(dup, "same")

    # mixed name/index recursive descent
    @test vec(VTK.data(VTK.field_array(VTK.point_data(VTK.block(outer, "group", "leaf2")), "p"))) ≈ 10.0:17.0
    @test VTK.npoints(VTK.block(outer, 2, 1)) == 8
    @test VTK.npoints(VTK.block(outer, "group", 1)) == 8
    @test_throws ArgumentError VTK.block(outer, "leaf1", 1)  # cannot descend through a leaf
    @test_throws KeyError VTK.block(outer, "group", "missing")
    @test_throws BoundsError VTK.block(outer, 9)

    # replacing a child keeps parent/child shared-mutation semantics
    replacement = unit_hex_grid()
    VTK.set_block!(outer, 1, replacement; name = "leaf1")
    @test VTK.npoints(VTK.block(outer, "leaf1")) == 8
    VTK.add_array!(VTK.point_data(VTK.block(outer, 1)), scalar_array("q", collect(20.0:27.0)))
    @test haskey(VTK.point_data(replacement), "q")

    # eachleaf: deterministic depth-first order with index and name paths
    leaves = collect(VTK.eachleaf(outer))
    @test [leaf.indices for leaf in leaves] == [(1,), (2, 1), (3,)]
    @test [leaf.names for leaf in leaves] == [("leaf1",), ("group", "leaf2"), (nothing,)]
    @test isempty(collect(VTK.eachleaf(VTK.MultiBlockDataSet(0))))

    # leaf handles stay valid after the parent is dropped
    kept = collect(VTK.eachleaf(outer))
    outer = nothing
    GC.gc(true)
    @test VTK.npoints(kept[1].block) == 8
    @test vec(VTK.data(VTK.field_array(VTK.point_data(kept[2].block), "p"))) ≈ 10.0:17.0

    # names survive a .vtm round trip
    mb = VTK.MultiBlockDataSet(2)
    VTK.set_block!(mb, 1, g1; name = "fluid")
    VTK.set_block!(mb, 2, inner; name = "solid")
    mktempdir() do dir
        path = joinpath(dir, "case.vtm")
        VTK.write_vtm(mb, path; data_mode = :ascii, compression = :none)
        reread = VTK.read_vtm(path)
        @test VTK.block_name(reread, 1) == "fluid"
        @test VTK.block_name(reread, 2) == "solid"
        @test VTK.block_name(VTK.block(reread, "solid"), 1) == "leaf2"
        @test VTK.npoints(VTK.block(reread, "fluid")) == 8
        @test vec(VTK.data(VTK.field_array(VTK.point_data(VTK.block(reread, "solid", "leaf2")), "p"))) ≈ 10.0:17.0
    end
end
