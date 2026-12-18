using VTK
using Test

if !isdefined(@__MODULE__, :unit_hex_grid)
    include(joinpath(@__DIR__, "fixtures.jl"))
end

@testset "filters" begin
    ug = hex_mesh_with_temperature()

    # clip: keep x+y+z <= 1 with insideout -> tetrahedron of volume 1/6
    p = VTK.plane((1.0, 0.0, 0.0), (1.0, 1.0, 1.0))
    clipped = VTK.clip(ug, p; insideout = true)
    @test clipped isa VTK.vtkSmartPointerAllocated{VTK.vtkUnstructuredGrid}
    @test VTK.ncells(clipped) == 1
    @test VTK.npoints(clipped) == 4
    c = VTK.data(VTK.points_array(VTK.points(clipped)))
    @test maximum(c[1, :] .+ c[2, :] .+ c[3, :]) <= 1.0 + 1.0e-12

    # the default side keeps the complement (contains the (1,1,1) vertex)
    other = VTK.clip(ug, p)
    c2 = VTK.data(VTK.points_array(VTK.points(other)))
    @test maximum(c2[1, :] .+ c2[1, :] .* 0 .+ c2[2, :] .+ c2[3, :]) ≈ 3.0

    # cell data -> point data of a constant field is constant
    cd = VTK.DoubleArray_new(1)
    VTK.name!(cd, "constant")
    VTK.resize!(cd, 1)
    vec(VTK.data(cd))[:] .= 2.5
    ugc = hex_mesh_with_temperature()
    VTK.add_array!(VTK.cell_data(ugc), cd)
    c2p = VTK.cell_to_point(ugc)
    arr = VTK.field_array(VTK.point_data(c2p), "constant")
    @test all(==(2.5), vec(VTK.data(arr)))

    # point data -> cell data of the linear field averages to 1.5 on the hex
    p2c = VTK.point_to_cell(ug)
    carr = VTK.field_array(VTK.cell_data(p2c), "temperature")
    @test vec(VTK.data(carr))[] ≈ 1.5

    # slice at x = 0.5: square cross-section
    pl = VTK.plane((0.5, 0.0, 0.0), (1.0, 0.0, 0.0))
    sl = VTK.slice(ug, pl)
    @test VTK.npoints(sl) == 4

    # contour of T at 1.5 (within [1,3] range, cuts the hex interior)
    surf = VTK.contour(ug, [1.5]; scalars = "temperature")
    @test VTK.npoints(surf) > 0
    cs = VTK.data(VTK.points_array(VTK.points(surf)))
    @test all(isapprox.(cs[1, :] .+ cs[2, :] .+ cs[3, :], 1.5; atol = 1.0e-8))

    # external surface of the hex
    ext = VTK.extract_surface(ug)
    @test VTK.npoints(ext) == 8

    # calculator: double the temperature field
    calc = VTK.calculator(
        ug; scalars = "temperature",
        expression = "temperature * 2", result = "T2"
    )
    arr = VTK.field_array(VTK.point_data(calc), "T2")
    @test arr !== nothing
    @test vec(VTK.data(arr)) ≈ 2 .* [0, 1, 2, 1, 1, 2, 3, 2]

    # gradient of linear field T = x+y+z is constant (1,1,1)
    grad = VTK.gradient(ug; scalars = "temperature", result = "grad_T")
    @test grad isa VTK.vtkSmartPointerAllocated{VTK.vtkUnstructuredGrid}
    garr = VTK.field_array(VTK.point_data(grad), "grad_T")
    @test garr !== nothing
    gdata = VTK.data(garr)
    @test size(gdata) == (3, 8)
    @test all(isapprox.(gdata[1, :], 1.0; atol = 1.0e-6))
    @test all(isapprox.(gdata[2, :], 1.0; atol = 1.0e-6))
    @test all(isapprox.(gdata[3, :], 1.0; atol = 1.0e-6))

    # threshold: keep cells where all points have T in [1.5, 3.0]
    # The hex has points with T < 1.5, so this should be empty
    thresh = VTK.threshold(ug; scalars = "temperature", lower = 1.5, upper = 3.0)
    @test VTK.ncells(thresh) == 0

    # threshold with wider range should keep the hex
    thresh2 = VTK.threshold(ug; scalars = "temperature", lower = 0.0, upper = 3.0)
    @test VTK.ncells(thresh2) == 1

    # line_source: resolution=N gives N+1 points (N segments)
    line = VTK.line_source((0.0, 0.0, 0.0), (1.0, 1.0, 1.0); resolution = 5)
    @test VTK.npoints(line) == 6

    # sample_over_line: sample temperature along a line
    profile = VTK.sample_over_line(ug, (0.0, 0.0, 0.0), (1.0, 1.0, 1.0); resolution = 5)
    @test VTK.npoints(profile) == 6
    # sampled values should be close to x+y+z along the diagonal
    parr = VTK.field_array(VTK.point_data(profile), "temperature")
    @test parr !== nothing
    @test isapprox(vec(VTK.data(parr)), [0.0, 0.6, 1.2, 1.8, 2.4, 3.0]; atol = 1.0e-6)
    mask = VTK.field_array(VTK.point_data(profile), "vtkValidPointMask")
    @test mask !== nothing
    @test all(==(1), vec(VTK.data(mask)))

    # stream_tracer: vectors= selects VTK's vectors without activating them
    velocity = VTK.data_array(Float64, 3)
    VTK.resize!(velocity, 8)
    for i in 1:8
        velocity[:, i] = [1.0, 0.0, 0.0]
    end
    VTK.name!(velocity, "velocity")
    VTK.add_array!(VTK.point_data(ug), velocity)
    seeds = VTK.line_source((0.5, 0.5, 0.0), (0.5, 0.5, 1.0); resolution = 10)
    stream = VTK.stream_tracer(ug, seeds; vectors = "velocity")
    @test VTK.npoints(stream) == 11

end

@testset "named filter selection preserves input attributes" begin
    ug = hex_mesh_with_temperature()
    tvals = [0.0, 1.0, 2.0, 1.0, 1.0, 2.0, 3.0, 2.0]
    VTK.add_array!(VTK.point_data(ug), scalar_array("other", 10 .* tvals))
    VTK.add_array!(
        VTK.point_data(ug),
        vector_array("velocity", repeat([1.0, 0.0, 0.0], 1, 8))
    )
    VTK.add_array!(
        VTK.point_data(ug),
        vector_array("cross_velocity", repeat([0.0, 1.0, 0.0], 1, 8))
    )
    VTK.activate_point_data!(ug, "other")
    VTK.SetActiveVectors(VTK.GetPointData(ug), "cross_velocity")
    point_arrays_before = field_snapshot(VTK.point_data(ug))

    # Selection is local to each algorithm; the decoy active scalar is retained.
    surf = VTK.contour(ug, [1.5]; scalars = "temperature")
    cs = VTK.data(VTK.points_array(VTK.points(surf)))
    @test VTK.npoints(surf) > 0
    @test all(isapprox.(cs[1, :] .+ cs[2, :] .+ cs[3, :], 1.5; atol = 1.0e-8))
    @test VTK.name(VTK.GetScalars(VTK.GetPointData(ug))) == "other"

    thresh = VTK.threshold(ug; scalars = "temperature", lower = 0.0, upper = 3.0)
    @test VTK.ncells(thresh) == 1
    @test VTK.name(VTK.GetScalars(VTK.GetPointData(ug))) == "other"

    # The selected x-velocity leaves y fixed even though y-velocity is active.
    seeds = VTK.line_source((0.5, 0.5, 0.0), (0.5, 0.5, 1.0); resolution = 2)
    for direction in ("forward", "backward", "both")
        stream = VTK.stream_tracer(
            ug, seeds; vectors = "velocity",
            integration_direction = direction
        )
        @test VTK.npoints(stream) > 0
        @test VTK.name(VTK.GetVectors(VTK.GetPointData(ug))) == "cross_velocity"
        if direction == "forward"
            stream_coords = VTK.data(VTK.points_array(VTK.points(stream)))
            @test all(isapprox.(stream_coords[2, :], 0.5; atol = 1.0e-8))
        end
    end
    @test_throws ArgumentError VTK.stream_tracer(
        ug, seeds; vectors = "velocity", integration_direction = "sideways"
    )

    @test VTK.name(VTK.GetScalars(VTK.GetPointData(ug))) == "other"
    @test VTK.name(VTK.GetVectors(VTK.GetPointData(ug))) == "cross_velocity"
    @test field_snapshot(VTK.point_data(ug)) == point_arrays_before
end

@testset "sample_over_line scalar allowlist" begin
    ug = hex_mesh_with_temperature()
    tvals = [0.0, 1.0, 2.0, 1.0, 1.0, 2.0, 3.0, 2.0]
    VTK.add_array!(VTK.point_data(ug), scalar_array("other", 2 .* tvals))
    VTK.add_array!(VTK.cell_data(ug), scalar_array("cell_constant", [7.0]))
    VTK.activate_point_data!(ug, "other")
    point_arrays_before = field_snapshot(VTK.point_data(ug))
    cell_arrays_before = field_snapshot(VTK.cell_data(ug))
    has_sampled_array = (output, name) ->
    haskey(VTK.point_data(output), name) || VTK.haskey(VTK.cell_data(output), name)

    profile = VTK.sample_over_line(
        ug, (0.0, 0.0, 0.0), (1.0, 1.0, 1.0);
        resolution = 4, scalars = "temperature"
    )
    @test sort(VTK.field_array_names(VTK.point_data(profile))) ==
        ["temperature", "vtkValidPointMask"]
    @test isapprox(
        vec(VTK.data(VTK.field_array(VTK.point_data(profile), "temperature"))),
        [0.0, 0.75, 1.5, 2.25, 3.0]; atol = 1.0e-6
    )
    @test all(
        ==(1), vec(
            VTK.data(
                VTK.field_array(VTK.point_data(profile), "vtkValidPointMask")
            )
        )
    )
    @test !has_sampled_array(profile, "other")
    @test !has_sampled_array(profile, "cell_constant")

    # Collections retain every requested array while still removing the rest.
    multi = VTK.sample_over_line(
        ug, (0.0, 0.0, 0.0), (1.0, 1.0, 1.0);
        resolution = 2, scalars = ("temperature", "other")
    )
    @test sort(VTK.field_array_names(VTK.point_data(multi))) ==
        ["other", "temperature", "vtkValidPointMask"]
    @test isapprox(
        vec(VTK.data(VTK.field_array(VTK.point_data(multi), "temperature"))),
        [0.0, 1.5, 3.0]; atol = 1.0e-6
    )
    @test isapprox(
        vec(VTK.data(VTK.field_array(VTK.point_data(multi), "other"))),
        [0.0, 3.0, 6.0]; atol = 1.0e-6
    )
    @test !has_sampled_array(multi, "cell_constant")

    # A cell-data-only name is valid, and the validity mask survives filtering.
    cell_only = VTK.sample_over_line(
        ug, (0.0, 0.0, 0.0), (1.0, 1.0, 1.0);
        resolution = 2, scalars = ["cell_constant"]
    )
    @test has_sampled_array(cell_only, "vtkValidPointMask")
    @test !has_sampled_array(cell_only, "temperature")

    # Omitting scalars preserves the existing pass-all behavior.
    pass_all = VTK.sample_over_line(
        ug, (0.0, 0.0, 0.0), (1.0, 1.0, 1.0);
        resolution = 2
    )
    @test has_sampled_array(pass_all, "temperature")
    @test has_sampled_array(pass_all, "other")
    @test has_sampled_array(pass_all, "vtkValidPointMask")

    @test_throws ArgumentError VTK.sample_over_line(
        ug, (0.0, 0.0, 0.0), (1.0, 1.0, 1.0); scalars = "absent"
    )
    @test VTK.name(VTK.GetScalars(VTK.GetPointData(ug))) == "other"
    @test field_snapshot(VTK.point_data(ug)) == point_arrays_before
    @test field_snapshot(VTK.cell_data(ug)) == cell_arrays_before
end

@testset "gradient and clip concrete output types" begin
    line = VTK.line_source((0.0, 0.0, 0.0), (1.0, 0.0, 0.0); resolution = 2)
    VTK.add_array!(VTK.point_data(line), scalar_array("temperature", [0.0, 0.5, 1.0]))

    grad = VTK.gradient(line; scalars = "temperature")
    @test grad isa VTK.vtkSmartPointerAllocated{VTK.vtkPolyData}
    @test VTK.GetClassName(VTK._cp(VTK.vtkObjectBase, grad)) == "vtkPolyData"
    @test VTK.npoints(grad) == 3

    clipped = VTK.clip(line, VTK.plane((0.25, 0.0, 0.0), (1.0, 0.0, 0.0)))
    @test clipped isa VTK.vtkSmartPointerAllocated{VTK.vtkUnstructuredGrid}
    @test VTK.GetClassName(VTK._cp(VTK.vtkObjectBase, clipped)) == "vtkUnstructuredGrid"
    @test VTK.npoints(clipped) > 0
end

@testset "shared selection helpers" begin
    @test VTK._association_id(:point) == 0
    @test VTK._association_id(:cell) == 1
    @test_throws ArgumentError VTK._association_id(:face)

    ug = hex_mesh_with_temperature()
    # component must be a nonnegative 0-based integer
    @test_throws ArgumentError VTK.contour(ug, [1.5]; scalars = "temperature", component = -1)
    # association must be :point or :cell
    @test_throws ArgumentError VTK.threshold(ug; scalars = "temperature", association = :volume)
end

@testset "calculator option groups" begin
    ug = hex_mesh_with_temperature()

    # x + 2y + 3z at the 8 corners: (0,0,0),(1,0,0),(1,1,0),(0,1,0),(0,0,1),(1,0,1),(1,1,1),(0,1,1)
    calc = VTK.calculator(
        ug; expression = "x + 2*y + 3*z", coordinate_variables = :scalar, result = "p"
    )
    @test vec(VTK.data(VTK.field_array(VTK.point_data(calc), "p"))) ≈ [0, 1, 3, 2, 3, 4, 6, 5]

    # magnitude of a constant vector (1,2,2) is 3 everywhere
    VTK.add_array!(VTK.point_data(ug), vector_array("vmag", repeat([1.0, 2.0, 2.0], 1, 8)))
    m = VTK.calculator(ug; vectors = "vmag", expression = "mag(vmag)", result = "m")
    @test all(≈(3.0), vec(VTK.data(VTK.field_array(VTK.point_data(m), "m"))))

    # expression is required to be nonempty
    @test_throws ArgumentError VTK.calculator(ug; expression = "")
end

@testset "gradient analytic outputs" begin
    ug = hex_mesh_with_temperature()
    calc = VTK.calculator(
        ug; expression = "x + 2*y + 3*z", coordinate_variables = :scalar, result = "p"
    )

    # grad p = (1, 2, 3) at every point
    g = VTK.gradient(calc; scalars = "p", result = "grad_p")
    gd = VTK.data(VTK.field_array(VTK.point_data(g), "grad_p"))
    @test size(gd) == (3, 8)
    @test all(≈(1.0), gd[1, :]) && all(≈(2.0), gd[2, :]) && all(≈(3.0), gd[3, :])

    # v = (x, 2y, 3z): divergence = 6, vorticity = 0
    vlin = [0 1 1 0 0 1 1 0; 0 0 2 2 0 0 2 2; 0 0 0 0 3 3 3 3]
    VTK.add_array!(VTK.point_data(ug), vector_array("vlin", vlin))
    g2 = VTK.gradient(
        ug; scalars = "vlin", compute_gradient = false, compute_divergence = true, compute_vorticity = true,
        divergence_name = "div", vorticity_name = "vort"
    )
    @test all(≈(6.0), vec(VTK.data(VTK.field_array(VTK.point_data(g2), "div"))))
    @test all(≈(0.0; atol = 1.0e-12), vec(VTK.data(VTK.field_array(VTK.point_data(g2), "vort"))))

    # v = (-y, x, 0) is solid-body rotation: Q-criterion = 1 everywhere
    xrow = [0 1 1 0 0 1 1 0]; yrow = [0 0 1 1 0 0 1 1]
    VTK.add_array!(VTK.point_data(ug), vector_array("vrot", [-yrow; xrow; zeros(1, 8)]))
    g3 = VTK.gradient(
        ug; scalars = "vrot", compute_gradient = false, compute_qcriterion = true,
        qcriterion_name = "q"
    )
    @test all(≈(1.0), vec(VTK.data(VTK.field_array(VTK.point_data(g3), "q"))))

    # at least one output must be enabled
    @test_throws ArgumentError VTK.gradient(
        ug; scalars = "vlin", compute_gradient = false,
        compute_divergence = false, compute_vorticity = false, compute_qcriterion = false
    )
end

@testset "threshold component modes" begin
    ug = hex_mesh_with_temperature()
    two = VTK.data_array(Float64, 2)
    VTK.name!(two, "two")
    VTK.resize!(two, 8)
    d = VTK.data(two)
    d[1, :] .= 0.5     # component 0 inside [0, 1]
    d[2, :] .= 100.0   # component 1 outside
    VTK.add_array!(VTK.point_data(ug), two)

    # :any keeps the cell (component 0 qualifies), :all drops it (component 1 fails)
    @test VTK.ncells(VTK.threshold(ug; scalars = "two", lower = 0.0, upper = 1.0, component_mode = :any)) == 1
    @test VTK.ncells(VTK.threshold(ug; scalars = "two", lower = 0.0, upper = 1.0, component_mode = :all)) == 0
    # :selected + component picks one component explicitly (0-based)
    @test VTK.ncells(VTK.threshold(ug; scalars = "two", lower = 0.0, upper = 1.0, component_mode = :selected, component = 0)) == 1
    @test VTK.ncells(VTK.threshold(ug; scalars = "two", lower = 0.0, upper = 1.0, component_mode = :selected, component = 1)) == 0

    # cell association works through _association_id(:cell)
    VTK.add_array!(VTK.cell_data(ug), scalar_array("cellT", [2.0]))
    @test VTK.ncells(VTK.threshold(ug; scalars = "cellT", association = :cell, lower = 1.0, upper = 3.0)) == 1
end

@testset "contour and slice options" begin
    ug = hex_mesh_with_temperature()

    # compute_normals = false must really turn the default off (three-state nothing/true/false)
    surf_on = VTK.contour(ug, [1.5]; scalars = "temperature")
    @test VTK.field_array(VTK.point_data(surf_on), "Normals") !== nothing
    surf_off = VTK.contour(ug, [1.5]; scalars = "temperature", compute_normals = false)
    @test VTK.field_array(VTK.point_data(surf_off), "Normals") === nothing

    # cutter values give two sections of the unit cube at x = 0.25 and x = 0.75
    pl = VTK.plane((0.0, 0.0, 0.0), (1.0, 0.0, 0.0))
    two_sections = VTK.slice(ug, pl; values = [0.25, 0.75])
    @test VTK.npoints(two_sections) == 8
end

@testset "stream_tracer integrator and step validation" begin
    ug = hex_mesh_with_temperature()
    VTK.add_array!(VTK.point_data(ug), vector_array("velocity", repeat([1.0, 0.0, 0.0], 1, 8)))
    seeds = VTK.line_source((0.5, 0.5, 0.0), (0.5, 0.5, 1.0); resolution = 10)

    full = VTK.stream_tracer(ug, seeds; vectors = "velocity", max_steps = 1000, initial_step = 0.05)
    short = VTK.stream_tracer(ug, seeds; vectors = "velocity", max_steps = 2, initial_step = 0.05)
    @test VTK.npoints(short) < VTK.npoints(full)
    # still on the same analytic line y = 0.5
    sc = VTK.data(VTK.points_array(VTK.points(short)))
    @test all(isapprox.(sc[2, :], 0.5; atol = 1.0e-8))

    # symbols and strings both accepted for integrator
    @test VTK.npoints(VTK.stream_tracer(ug, seeds; vectors = "velocity", integrator = :rk45)) > 0
    @test VTK.npoints(VTK.stream_tracer(ug, seeds; vectors = "velocity", integrator = "rk4")) > 0
    @test_throws ArgumentError VTK.stream_tracer(ug, seeds; vectors = "velocity", integrator = :rk9)
    @test_throws ArgumentError VTK.stream_tracer(ug, seeds; vectors = "velocity", max_steps = 0)
    @test_throws ArgumentError VTK.stream_tracer(ug, seeds; vectors = "velocity", max_propagation = -1.0)
end

@testset "selection never mutates the input's active arrays" begin
    ug = hex_mesh_with_temperature()
    VTK.add_array!(VTK.point_data(ug), scalar_array("other", 10 .* unit_hex_temperature()))
    VTK.add_array!(VTK.point_data(ug), vector_array("velocity", repeat([1.0, 0.0, 0.0], 1, 8)))
    VTK.activate_point_data!(ug, "other")
    before = field_snapshot(VTK.point_data(ug))
    active_before = VTK.name(VTK.GetScalars(VTK.GetPointData(ug)))

    VTK.contour(ug, [1.5]; scalars = "temperature", component = 0)
    VTK.threshold(ug; scalars = "temperature", component_mode = :any, lower = 0.0, upper = 3.0)
    VTK.gradient(ug; scalars = "temperature")
    seeds = VTK.line_source((0.5, 0.5, 0.0), (0.5, 0.5, 1.0); resolution = 2)
    VTK.stream_tracer(ug, seeds; vectors = "velocity", integrator = :rk2)

    @test VTK.name(VTK.GetScalars(VTK.GetPointData(ug))) == active_before
    @test field_snapshot(VTK.point_data(ug)) == before
end
