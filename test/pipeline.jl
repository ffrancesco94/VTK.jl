using VTK
using Test

if !isdefined(@__MODULE__, :unit_hex_grid)
    include(joinpath(@__DIR__, "fixtures.jl"))
end

@testset "persistent pipeline: construct, update, extract" begin
    ug = hex_mesh_with_temperature()

    p = VTK.pipeline(VTK.ContourFilter_new())
    @test p isa VTK.Pipeline
    @test VTK.Pipeline(VTK.ContourFilter_new()) isa VTK.Pipeline

    VTK.set_input!(p, ug)
    VTK._select_array!(p.algorithm, "temperature")
    VTK.SetContourValue(p.algorithm, 0, 1.5)
    @test VTK.update!(p) === p

    out = VTK.output(p)
    @test VTK.GetClassName(VTK._cp(VTK.vtkObjectBase, out)) == "vtkPolyData"
    cs = VTK.data(VTK.points_array(VTK.points(out)))
    @test all(isapprox.(cs[1, :] .+ cs[2, :] .+ cs[3, :], 1.5; atol = 1.0e-8))

    @test VTK.noutputs(p) == 1
    outs = VTK.outputs(p)
    @test length(outs) == 1
    @test VTK.npoints(outs[1]) == VTK.npoints(out)

    # 1-based public ports; conversion to 0-based happens at the boundary
    @test_throws BoundsError VTK.output(p, 0)
    @test_throws BoundsError VTK.output(p, 2)
    @test_throws BoundsError VTK.set_input!(p, ug; port = 2)
end

@testset "pipeline re-execution and snapshot semantics" begin
    ug = hex_mesh_with_temperature()
    p = VTK.pipeline(VTK.ContourFilter_new())
    VTK.set_input!(p, ug)
    VTK._select_array!(p.algorithm, "temperature")
    VTK.SetContourValue(p.algorithm, 0, 2.5)
    VTK.update!(p)

    snap = VTK.output(p; copy = true)

    # change a parameter on the retained algorithm and re-execute; no reconnect
    VTK.SetContourValue(p.algorithm, 0, 0.5)
    VTK.update!(p)
    live = VTK.output(p)
    cl = VTK.data(VTK.points_array(VTK.points(live)))
    @test all(isapprox.(cl[1, :] .+ cl[2, :] .+ cl[3, :], 0.5; atol = 1.0e-8))

    # the copy = true snapshot still holds the previous result
    cs = VTK.data(VTK.points_array(VTK.points(snap)))
    @test all(isapprox.(cs[1, :] .+ cs[2, :] .+ cs[3, :], 2.5; atol = 1.0e-8))
end

@testset "pipeline connections and retention" begin
    ug = hex_mesh_with_temperature()
    VTK.add_array!(VTK.point_data(ug), vector_array("velocity", repeat([1.0, 0.0, 0.0], 1, 8)))

    function line_pipeline(res)
        s = VTK.pipeline(VTK.LineSource_new())
        VTK.SetPoint1(s.algorithm, 0.5, 0.5, 0.0)
        VTK.SetPoint2(s.algorithm, 0.5, 0.5, 1.0)
        VTK.SetResolution(s.algorithm, res)
        return s
    end

    # dataset on port 1 + upstream pipeline on port 2 (the seed source)
    tr = VTK.pipeline(VTK.StreamTracer_new())
    VTK.set_input!(tr, ug)
    src = line_pipeline(10)
    VTK.connect!(tr, src; input_port = 2)
    VTK._select_array!(tr.algorithm, "velocity")
    VTK.update!(tr)
    @test VTK.npoints(VTK.output(tr)) == 11

    # set_input! accepts an upstream pipeline through the same entry point
    tr2 = VTK.pipeline(VTK.StreamTracer_new())
    VTK.set_input!(tr2, ug)
    VTK.set_input!(tr2, line_pipeline(4); port = 2)
    VTK._select_array!(tr2.algorithm, "velocity")
    VTK.update!(tr2)
    @test VTK.npoints(VTK.output(tr2)) == 5

    # output_port selection is bounds-checked against the upstream
    @test_throws BoundsError VTK.connect!(tr, src; input_port = 2, output_port = 2)

    # append = true adds a connection instead of replacing it. Check the
    # connection count without re-executing: vtkStreamTracer's seed port is not
    # repeatable in VTK, so execution would reject the second seed connection.
    VTK.connect!(tr, line_pipeline(3); input_port = 2, append = true)
    @test VTK.GetNumberOfInputConnections(tr.algorithm, 1) == 2

    # dropping the Julia reference to an upstream pipeline must not invalidate
    # the downstream graph (p.inputs retains it)
    tr3 = VTK.pipeline(VTK.StreamTracer_new())
    VTK.set_input!(tr3, ug)
    let upstream = line_pipeline(10)
        VTK.connect!(tr3, upstream; input_port = 2)
    end
    GC.gc()
    VTK._select_array!(tr3.algorithm, "velocity")
    VTK.update!(tr3)
    @test VTK.npoints(VTK.output(tr3)) == 11
end

@testset "pipeline input replacement" begin
    ug = hex_mesh_with_temperature()
    th = VTK.pipeline(VTK.Threshold_new())
    VTK.set_input!(th, ug)
    VTK._select_array!(th.algorithm, "temperature")
    VTK.SetLowerThreshold(th.algorithm, 0.0)
    VTK.SetUpperThreshold(th.algorithm, 1.5)
    VTK.update!(th)
    @test VTK.ncells(VTK.output(th)) == 0   # point 7 has T = 3.0, outside [0, 1.5]

    replacement = unit_hex_grid()
    VTK.add_array!(
        VTK.point_data(replacement), scalar_array("temperature", fill(0.5, 8))
    )
    VTK.set_input!(th, replacement)         # same port, new dataset
    VTK.update!(th)
    @test VTK.ncells(VTK.output(th)) == 1   # all points 0.5 in [0, 1.5]
end

@testset "eager filters are conveniences over Pipeline" begin
    ug = hex_mesh_with_temperature()

    eager = VTK.contour(ug, [1.5]; scalars = "temperature")
    p = VTK.pipeline(VTK.ContourFilter_new())
    VTK.set_input!(p, ug)
    VTK._select_array!(p.algorithm, "temperature")
    VTK.SetContourValue(p.algorithm, 0, 1.5)
    VTK.update!(p)
    manual = VTK.output(p)

    @test VTK.npoints(eager) == VTK.npoints(manual)
    @test VTK.GetClassName(VTK._cp(VTK.vtkObjectBase, eager)) == "vtkPolyData"
    ce = VTK.data(VTK.points_array(VTK.points(eager)))
    cm = VTK.data(VTK.points_array(VTK.points(manual)))
    @test ce ≈ cm

    # fixed output constructors are retained through the pipeline layer
    clipped = VTK.clip(ug, VTK.plane((1.0, 0.0, 0.0), (1.0, 1.0, 1.0)); insideout = true)
    @test clipped isa VTK.vtkSmartPointerAllocated{VTK.vtkUnstructuredGrid}
    @test VTK.ncells(clipped) == 1
end

@testset "pipeline progress and cancellation" begin
    ug = hex_mesh_with_temperature()
    p = VTK.pipeline(VTK.ContourFilter_new())
    @test p.progress_observer !== nothing          # installed at construction
    VTK.set_input!(p, ug)
    VTK._select_array!(p.algorithm, "temperature")
    VTK.SetContourValue(p.algorithm, 0, 1.5)

    # deterministic progress events: progress(p) observes the latest value
    @test VTK.progress(p) == 0.0
    VTK.EmitTestProgress(p.algorithm, VTK.CxxWrap.StdLib.StdVector([0.25, 0.5, 0.75]))
    @test VTK.progress(p) == 0.75

    # a clean update returns the pipeline and leaves no abort flag
    @test VTK.update!(p) === p
    @test VTK.npoints(VTK.output(p)) == 6
    @test VTK.GetAbortExecute(p.algorithm) == 0

    # cancellation plus a progress event sets the algorithm's abort flag
    VTK.cancel!(p)
    VTK.EmitTestProgress(p.algorithm, VTK.CxxWrap.StdLib.StdVector([0.9]))
    @test VTK.GetAbortExecute(p.algorithm) != 0

    # the next update! resets stale cancellation state and succeeds
    @test VTK.update!(p) === p
    @test VTK.GetAbortExecute(p.algorithm) == 0
    @test VTK.npoints(VTK.output(p)) == 6

    # the cancellation error is distinct from VTKError and prints usefully
    @test !(VTK.VTKCancelledError("x") isa VTK.VTKError)
    @test occursin("cancelled", sprint(showerror, VTK.VTKCancelledError("test msg")))
end

@testset "pipeline observer lifetime under GC" begin
    for _ in 1:50
        p = VTK.pipeline(VTK.ContourFilter_new())
        VTK.EmitTestProgress(p.algorithm, VTK.CxxWrap.StdLib.StdVector([0.5]))
        @test VTK.progress(p) == 0.5
    end
    GC.gc(true)
    VTK.drain_vtk_deletions(force = true)   # quiescent point, both threading modes

    # a fresh pipeline still works after the churn
    ug = hex_mesh_with_temperature()
    p = VTK.pipeline(VTK.ContourFilter_new())
    VTK.set_input!(p, ug)
    VTK._select_array!(p.algorithm, "temperature")
    VTK.SetContourValue(p.algorithm, 0, 1.5)
    VTK.update!(p)
    @test VTK.npoints(VTK.output(p)) == 6
end
