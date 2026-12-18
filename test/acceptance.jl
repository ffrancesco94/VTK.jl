# Stage 1 acceptance gate (stage_1_plan.md, Exercise 12).
#
# End-to-end workflows expressed only with public, user-level names
# (`public` in src/VTK.jl). Generated raw bindings never need `_cp` here;
# the single raw setter in the pipeline block reconfigures a retained
# algorithm, which is the documented advanced path.
#
# No `storage = :adopt` example: Julia-buffer adoption is deferred beyond
# Stage 1 (Exercise 5); `:copy` is the only supported storage mode.

using VTK
using Test

if !isdefined(@__MODULE__, :unit_hex_grid)
    include(joinpath(@__DIR__, "fixtures.jl"))
end

@testset "acceptance: construction → fields → filter → save/load" begin
    # Generated temporary data instead of a checked-in case.vtu.
    coords = Float32[
        0 1 1 0 0 1 1 0;
        0 0 1 1 0 0 1 1;
        0 0 0 0 1 1 1 1
    ]
    hex = [VTK.MeshCell(VTK.VTKCellTypes.VTK_HEXAHEDRON, 1:8)]

    grid = VTK.UnstructuredGrid(coords, hex)
    VTK.point_data(grid)["temperature"] = Float32.(0:7)
    VTK.point_data(grid)["velocity"] = repeat(Float32[1, 0, 0], 1, 8)
    VTK.activate!(grid, "temperature"; association = :point, attribute = :scalars)

    @test VTK.npoints(grid) == 8
    @test VTK.ncells(grid) == 1
    @test VTK.bounds(grid) == (0.0, 1.0, 0.0, 1.0, 0.0, 1.0)
    @test VTK.array_range(VTK.point_data(grid)["temperature"]) == (0.0f0, 7.0f0)

    cut = VTK.slice(
        grid,
        VTK.plane((0.5, 0.0, 0.0), (1.0, 0.0, 0.0));
        generate_triangles = true,
    )
    @test VTK.npoints(cut) == 4   # unit square at x = 0.5

    mktempdir() do dir
        input_path = joinpath(dir, "input.vtu")
        output_path = joinpath(dir, "slice.vtp")

        VTK.save(grid, input_path; data_mode = :appended, compression = :zlib)
        reread = VTK.load(input_path)
        @test VTK.npoints(reread) == 8
        @test haskey(VTK.point_data(reread), "temperature")

        writer = VTK.Writer(
            output_path;
            data_mode = :appended,
            compression = :none,
            encode_appended = false,
        )
        VTK.save(writer, cut)

        result = VTK.read(VTK.Reader(output_path))
        @test VTK.npoints(result) > 0
    end
end

@testset "acceptance: persistent pipeline with parameter change" begin
    grid = hex_mesh_with_temperature()
    VTK.activate!(grid, "temperature"; association = :point, attribute = :scalars)

    p = VTK.pipeline(VTK.ContourFilter_new())
    @test p isa VTK.Pipeline
    VTK.set_input!(p, grid)
    VTK.SetContourValue(p.algorithm, 0, 1.5)   # raw setter: reconfigure retained algo
    @test VTK.update!(p) === p

    out = VTK.output(p)
    @test VTK.npoints(out) > 0
    @test VTK.noutputs(p) == 1

    # Detached snapshot keeps the old result after re-execution.
    snap = VTK.output(p; copy = true)
    VTK.SetContourValue(p.algorithm, 0, 0.5)
    VTK.update!(p)

    function level(g)
        cs = VTK.data(VTK.points_array(VTK.points(g)))
        return cs[1, :] .+ cs[2, :] .+ cs[3, :]
    end
    @test all(isapprox.(level(VTK.output(p)), 0.5; atol = 1.0e-8))
    @test all(isapprox.(level(snap), 1.5; atol = 1.0e-8))
    @test 0.0 <= VTK.progress(p) <= 1.0
end

@testset "acceptance: named recursive multiblock access" begin
    g1 = unit_hex_grid()
    VTK.add_array!(VTK.point_data(g1), scalar_array("p", collect(0.0:7.0)))
    g2 = unit_hex_grid()
    VTK.add_array!(VTK.point_data(g2), scalar_array("p", collect(10.0:17.0)))

    inner = VTK.MultiBlockDataSet(1)
    VTK.set_block!(inner, 1, g2; name = "leaf2")
    mb = VTK.MultiBlockDataSet(2)
    VTK.set_block!(mb, 1, g1; name = "fluid")
    VTK.set_block!(mb, 2, inner; name = "solid")

    # Dictionary-like and path-based addressing.
    @test VTK.npoints(mb["fluid"]) == 8
    @test VTK.npoints(mb["solid", "leaf2"]) == 8
    @test VTK.block_name(mb, 2) == "solid"
    @test haskey(mb, "fluid") && !haskey(mb, "missing")

    leaves = collect(VTK.eachleaf(mb))
    @test [leaf.indices for leaf in leaves] == [(1,), (2, 1)]
    @test [leaf.names for leaf in leaves] == [("fluid",), ("solid", "leaf2")]

    # Names survive a .vtm round trip; snapshots stay valid after the
    # container handle is gone.
    mktempdir() do dir
        path = joinpath(dir, "case.vtm")
        VTK.save(mb, path; data_mode = :ascii, compression = :none)
        reread = VTK.load(path)
        @test VTK.block_name(reread, 1) == "fluid"
        @test VTK.npoints(VTK.block(reread, "solid", "leaf2")) == 8
        kept = collect(VTK.eachleaf(reread))
        reread = nothing
        GC.gc(true)
        @test vec(VTK.data(VTK.field_array(VTK.point_data(kept[2].block), "p"))) ≈ 10.0:17.0
    end
end
