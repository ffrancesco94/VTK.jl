# filters.jl — Julian conveniences over the wrapped VTK filters.

"""
    plane(origin, normal) -> vtkPlane

Implicit plane through `origin` with `normal`.
"""
function plane(origin, normal)
    p = Plane_new()
    SetOrigin(p, _coordinates3(origin, "origin")...)
    SetNormal(p, _coordinates3(normal, "normal")...)
    return p
end

# ---- @vtk_filter macro -------------------------------------------------------
#
# Declarative filter wrapper generation. Eliminates the repetitive
# factory → configure → update! → downcast boilerplate.
#
# Usage:
#   @vtk_filter name(FactoryClass → output; kwargs...) begin
#       # config block: has access to `f` (filter), `grid`, and all kwargs
#   end
#
# For multiple positional arguments, list them before the arrow:
#   @vtk_filter name(grid, implicitfn, FactoryClass → output; kwargs...) begin
#       # config block: has access to `f`, `grid`, `implicitfn`, and kwargs
#   end
#
# Output annotations:
#   → pass_through   : recover the concrete output type with generic downcast
#   → vtkPolyData    : fixed output type (uses PolyData(...))
#   → auto           : generic downcast (same as pass_through)
#
# The macro generates:
#   function name(grid; kwargs...)
#       f = FactoryClass_new()
#       SetInputData(f, grid)
#       # config block
#       update!(f)
#       return OutputConstructor(checked_output(f))
#   end

"""
    @vtk_filter(name(args..., Factory → output; kwargs...) begin ... end)

Generate a standard VTK filter wrapper function. The config block has access
to `f` (the filter object), all positional arguments, and all keyword arguments.

# Examples

```julia
# Single input, no extra configuration
@vtk_filter cell_to_point(grid, CellDataToPointData → pass_through) begin
    # no extra configuration
end

# Two positional args, with kwargs and a fixed output type
@vtk_filter clip(grid, implicitfn, TableBasedClipDataSet → vtkUnstructuredGrid;
                insideout=false) begin
    SetClipFunction(f, implicitfn)
    SetInsideOut(f, insideout)
end

# Fixed output type, with kwargs
@vtk_filter contour(grid, values, ContourFilter → vtkPolyData;
                   scalars=nothing) begin
    scalars === nothing || SetInputArrayToProcess(
        _cp(vtkAlgorithm, f), 0, 0, 0, 0, String(scalars))
    for (i, v) in enumerate(values)
        SetContourValue(f, i - 1, v)
    end
end
```
"""
macro vtk_filter(sig, config)
    # Parse: name(arg1, arg2, ..., Factory → output; kwargs...)
    sig.head == :call || error("@vtk_filter: expected name(args..., Factory → output; kwargs...)")

    fname = sig.args[1]

    # Find parameters block (kwargs) and arrow expression
    params_idx = findfirst(a -> isa(a, Expr) && a.head == :parameters, sig.args)
    arrow_idx = findfirst(a -> isa(a, Expr) && a.head == :call && a.args[1] == :→, sig.args)

    arrow_idx === nothing && error("@vtk_filter: expected Factory → Output")

    factory = sig.args[arrow_idx].args[2]
    output = sig.args[arrow_idx].args[3]

    # Positional args are Symbols between fname and arrow (skip parameters block)
    pos_args = Symbol[]
    for i in 2:(arrow_idx - 1)
        if isa(sig.args[i], Symbol)
            push!(pos_args, sig.args[i])
        end
    end
    isempty(pos_args) && push!(pos_args, :grid)  # default

    # Extract kwargs from parameters block
    kwargs = Pair{Symbol, Any}[]
    if params_idx !== nothing
        for kw in sig.args[params_idx].args
            if isa(kw, Expr) && kw.head == :kw
                push!(kwargs, kw.args[1] => kw.args[2])
            end
        end
    end

    # Build kwarg signature
    kwarg_sig = Expr(:parameters, [Expr(:kw, k, v) for (k, v) in kwargs]...)

    # Determine output constructor
    output_str = string(output)
    output_expr = if output_str == "pass_through" || output_str == "auto"
        :(output(p))
    else
        # Strip vtk prefix for the Julia constructor (e.g. vtkPolyData → PolyData)
        ctor_name = replace(output_str, r"^vtk" => "")
        :($(Symbol(ctor_name))(output(p)))
    end

    # Build the function body
    # Note: config is NOT escaped — it runs inside the function where `f` is defined
    factory_str = string(factory)
    body = quote
        f = $(Symbol(factory_str, "_new"))()::CxxWrap.CxxWrapCore.SmartPointer{$(Symbol("vtk" * factory_str))}
        p = Pipeline(f)
        set_input!(p, $(pos_args[1]))
        $config
        update!(p)
        return $(output_expr)
    end

    # Assemble the function definition
    # Julia requires: name(; kwargs...) where parameters is the SECOND argument
    func_sig = if isempty(kwargs)
        Expr(:call, esc(fname), esc.(pos_args)...)
    else
        # Parameters block must come right after the function name
        Expr(:call, esc(fname), kwarg_sig, esc.(pos_args)...)
    end

    return Expr(:function, func_sig, body)
end

# Convert the VTK associations to symbol: 0 => point, 1 => cell
function _association_id(association::Symbol)
    association === :point && return 0
    association === :cell && return 1
    throw(ArgumentError("Association must be :point or :cell"))
end

# Wrap around SetInputArrayToProcess in a more Julian fashion
function _select_array!(filter, array_name; association::Symbol = :point, component = nothing)
    association_id = _association_id(association)
    name = String(array_name)
    if component === nothing
        SetInputArrayToProcess(_cp(vtkAlgorithm, filter), 0, 0, 0, association_id, name)
    else
        component isa Integer && component >= 0 ||
            throw(ArgumentError("Component must be a nonnegative zero-basd integer"))
        SetInputArrayToProcess(_cp(vtkAlgorithm, filter), 0, 0, 0, association_id, name, component)
    end
    return filter
end

_names(value) = value === nothing ? () : (value isa AbstractString || value isa Symbol) ? (value,) : value


# ---- filters ----------------------------------------------------------------

"""
    clip(grid, implicitfn; insideout=false) -> vtkUnstructuredGrid

Clip `grid` by an implicit function (see `plane`). Keeps the region where the
function evaluates negative unless `insideout=true`. The output is always an
unstructured grid, regardless of the input grid type.
"""
@vtk_filter clip(
    grid, implicitfn, TableBasedClipDataSet → vtkUnstructuredGrid;
    insideout = false
) begin
    SetClipFunction(f, implicitfn)
    SetInsideOut(f, insideout)
end

"""
    slice(grid, implicitfn) -> vtkPolyData

Cross-section of `grid` where the implicit function evaluates to zero.
"""
@vtk_filter slice(
    grid, implicitfn, Cutter → vtkPolyData;
    values = nothing, generate_triangles = nothing, generate_cut_scalars = nothing
) begin
    if !isnothing(values)
        for (i, v) in enumerate(values)
            SetValue(f, i - 1, v)
        end
    end
    generate_triangles !== nothing && SetGenerateTriangles(f, generate_triangles ? 1 : 0)
    generate_cut_scalars !== nothing && SetGenerateCutScalars(f, generate_cut_scalars ? 1 : 0)
    SetCutFunction(f, implicitfn)
end

"""
    cell_to_point(grid; pass_data=false, arrays=nothing) -> vtkDataObject
    point_to_cell(grid; pass_data=false, arrays=nothing) -> vtkDataObject

Interpolate cell data to points and vice versa. The output type matches the
input grid type.

Keywords:
- `pass_data`: pass the input field data through to the output (default false)
- `arrays`: process only these arrays (default all). Disables `ProcessAllArrays`.
"""
@vtk_filter cell_to_point(
    grid, CellDataToPointData → pass_through;
    pass_data = false, arrays = nothing
) begin
    if pass_data
        PassCellDataOn(f)
    end
    if arrays !== nothing
        ProcessAllArraysOff(f)
        for name in arrays
            AddCellDataArray(f, String(name))
        end
    end
end

"""
    cell_to_point(grid; pass_data=false, arrays=nothing) -> vtkDataObject
    point_to_cell(grid; pass_data=false, arrays=nothing) -> vtkDataObject

Interpolate cell data to points and vice versa. The output type matches the
input grid type.

Keywords:
- `pass_data`: pass the input field data through to the output (default false)
- `arrays`: process only these arrays (default all). Disables `ProcessAllArrays`.
"""
@vtk_filter point_to_cell(
    grid, PointDataToCellData → pass_through;
    pass_data = false, arrays = nothing
) begin
    if pass_data
        PassPointDataOn(f)
    end
    if arrays !== nothing
        ProcessAllArraysOff(f)
        for name in arrays
            AddPointDataArray(f, String(name))
        end
    end
end

"""
    contour(grid, values; scalars=nothing) -> vtkPolyData

Isosurface(s) of the active scalar at the given value(s). Pass `scalars` to
select the point-data array by name without changing the input's active scalar.
"""
@vtk_filter contour(
    grid, values, ContourFilter → vtkPolyData;
    scalars = nothing,
    association = :point,
    component = nothing,
    compute_normals = nothing,
    compute_gradients = nothing,
    compute_scalars = nothing,
    generate_triangles = nothing
) begin
    scalars === nothing || _select_array!(f, scalars; association, component)
    compute_normals !== nothing && SetComputeNormals(f, compute_normals ? 1 : 0)
    compute_gradients !== nothing && SetComputeGradients(f, compute_gradients ? 1 : 0)
    compute_scalars !== nothing && SetComputeScalars(f, compute_scalars ? 1 : 0)
    generate_triangles !== nothing && SetGenerateTriangles(f, generate_triangles ? 1 : 0)
    for (i, v) in enumerate(values)
        SetContourValue(f, i - 1, v)
    end
end

"""
    extract_surface(grid) -> vtkPolyData

External surface of a dataset as polydata.
"""
@vtk_filter extract_surface(grid, DataSetSurfaceFilter → vtkPolyData) begin
    # no extra configuration
end

"""
    triangulate(grid) -> vtkPolyData

Triangulate every polygonal cell (quads, n-gons, triangle strips) of a
polydata input into triangles — the tessellation GeometryBasics/Makie-style
consumers expect. Points and field data pass through unchanged.

# Example

```julia
tris = VTK.triangulate(VTK.extract_surface(grid))
```
"""
@vtk_filter triangulate(grid, TriangleFilter → vtkPolyData) begin
    # no extra configuration
end

"""
    clean(grid; tolerance=nothing, absolute_tolerance=nothing, ...) -> vtkPolyData

Merge coincident points and drop degenerate cells. `tolerance` is a
fraction of the bounding-box diagonal (default 0, i.e. exact matches only);
use `absolute_tolerance` with `tolerance_is_absolute=true` for an absolute
distance instead. The `convert_*` keywords additionally collapse degenerate
lines/polys/strips into lower-dimensional cells.
"""
@vtk_filter clean(
    grid, CleanPolyData → vtkPolyData;
    tolerance = nothing,
    absolute_tolerance = nothing,
    tolerance_is_absolute = nothing,
    convert_lines_to_points = nothing,
    convert_polys_to_lines = nothing,
    convert_strips_to_polys = nothing
) begin
    tolerance !== nothing && SetTolerance(f, Float64(tolerance))
    absolute_tolerance !== nothing && SetAbsoluteTolerance(f, Float64(absolute_tolerance))
    tolerance_is_absolute !== nothing && SetToleranceIsAbsolute(f, tolerance_is_absolute ? 1 : 0)
    convert_lines_to_points !== nothing && SetConvertLinesToPoints(f, convert_lines_to_points ? 1 : 0)
    convert_polys_to_lines !== nothing && SetConvertPolysToLines(f, convert_polys_to_lines ? 1 : 0)
    convert_strips_to_polys !== nothing && SetConvertStripsToPolys(f, convert_strips_to_polys ? 1 : 0)
end

"""
    calculator(grid; scalars, expression, result="result") -> vtkDataObject

Evaluate a mathematical expression on field data arrays. Variables are
referenced by name; use `scalars` to select the input array (default: active
scalars). The result is stored as a new point-data array named `result`.

# Example

```julia
grid2 = VTK.calculator(grid; scalars="temperature", expression="temperature * 2", result="T2")
```
"""
@vtk_filter calculator(
    grid, ArrayCalculator → pass_through;
    scalars = nothing, expression = "", result = "result",
    vectors = nothing, coordinate_variables = nothing,
    coordinate_results = nothing, ignore_missing = nothing,
    association = :point
) begin
    expression == "" && throw(ArgumentError("`expression` must be non-empty!"))
    SetAttributeType(f, _association_id(association))
    for name in _names(scalars)
        AddScalarVariable(f, String(name), String(name))
    end
    for name in _names(vectors)
        AddVectorVariable(f, String(name), String(name))
    end
    if coordinate_variables in (:scalar, :both)
        AddCoordinateScalarVariable(f, "x", 0)
        AddCoordinateScalarVariable(f, "y", 1)
        AddCoordinateScalarVariable(f, "z", 2)
    end
    coordinate_variables in (:vector, :both) && AddCoordinateVectorVariable(f, "coords", 0, 1, 2)
    coordinate_results === nothing || CoordinateResultsOn(f)
    ignore_missing === nothing || SetIgnoreMissingArrays(f, ignore_missing ? 1 : 0)
    SetFunction(f, String(expression))
    SetResultArrayName(f, String(result))
end

"""
    gradient(grid; scalars, result="Gradients") -> vtkDataObject

Compute the gradient of a scalar field. Pass `scalars` to select the input
array by name (default: active scalars). The result is stored as a new
point-data array named `result` (3-component vectors). The concrete output
type is recovered with generic downcast.

# Example

```julia
grid2 = VTK.gradient(grid; scalars="temperature", result="grad_T")
```
"""
@vtk_filter gradient(
    grid, GradientFilter → pass_through;
    scalars = nothing, result = "Gradients",
    association = :point, component = nothing, compute_gradient = true,
    compute_divergence = nothing, compute_vorticity = nothing, compute_qcriterion = nothing,
    divergence_name = "Divergence", vorticity_name = "Vorticity",
    qcriterion_name = "Q-criterion"
) begin
    scalars === nothing || SetInputScalars(f, 0, String(scalars))
    if association !== :point || component !== nothing
        _select_array!(f, scalars; association, component)
    end
    enabled = (compute_gradient, compute_divergence, compute_vorticity, compute_qcriterion) .=== true
    if !any(enabled)
        throw(ArgumentError("At least one of compute_gradient, compute_divergence, compute_vorticity and compute_qcriterion has to be true"))
    end
    SetComputeGradient(f, compute_gradient ? 1 : 0)
    compute_divergence !== nothing && SetComputeDivergence(f, compute_divergence ? 1 : 0)
    compute_vorticity !== nothing && SetComputeVorticity(f, compute_vorticity ? 1 : 0)
    compute_qcriterion !== nothing && SetComputeQCriterion(f, compute_qcriterion ? 1 : 0)
    SetResultArrayName(f, String(result))
    SetDivergenceArrayName(f, String(divergence_name))
    SetVorticityArrayName(f, String(vorticity_name))
    SetQCriterionArrayName(f, String(qcriterion_name))
end

"""
    threshold(grid; scalars, lower=nothing, upper=nothing, invert=false) -> vtkUnstructuredGrid

Extract cells where the scalar value is within [lower, upper]. Pass `scalars`
to select the input array by name without changing the input's active scalar
(default: active scalars). Set `invert=true` to extract cells *outside* the range.

# Example

```julia
hot = VTK.threshold(grid; scalars="temperature", lower=1.5, upper=3.0)
```
"""
@vtk_filter threshold(
    grid, Threshold → vtkUnstructuredGrid;
    scalars = nothing, lower = nothing, upper = nothing, invert = false,
    association = :point, component_mode = :selected, component = nothing,
    continuous = nothing
) begin
    scalars === nothing || _select_array!(f, scalars; association, component)
    if component_mode === :selected
        SetComponentModeToUseSelected(f)
        component === nothing || SetSelectedComponent(f, component)
    elseif component_mode === :any
        SetComponentModeToUseAny(f)
    elseif component_mode === :all
        SetComponentModeToUseAll(f)
    else
        throw(ArgumentError("`component_mode` has to be one of (:selected, :any, :all)"))
    end
    lower === nothing || SetLowerThreshold(f, lower)
    upper === nothing || SetUpperThreshold(f, upper)
    continuous === nothing || SetUseContinuousCellRange(f, continuous ? 1 : 0)
    SetInvert(f, invert)
end

"""
    stream_tracer(grid, seeds; vectors, integration_direction="forward") -> vtkPolyData

Trace streamlines through a vector field. `seeds` is a vtkDataSet with seed
points (e.g. from `line_source`). Pass `vectors` to select the vector array
by name without changing the input's active vectors (default: active vectors).
`integration_direction` must be `"forward"`, `"backward"`, or `"both"`.

# Example

```julia
seeds = VTK.line_source((0.5, 0.5, 0.0), (0.5, 0.5, 1.0); resolution=10)
lines = VTK.stream_tracer(grid, seeds; vectors="velocity")
```
"""
@vtk_filter stream_tracer(
    grid, seeds, StreamTracer → vtkPolyData;
    vectors = nothing, integration_direction = "forward",
    association = :point, integrator = nothing, initial_step = nothing,
    minimum_step = nothing, maximum_step = nothing, max_steps = nothing,
    max_propagation = nothing, max_error = nothing, terminal_speed = nothing,
    compute_vorticity = nothing, rotation_scale = nothing
) begin
    if integration_direction == "forward"
        SetIntegrationDirection(f, 1)
    elseif integration_direction == "backward"
        SetIntegrationDirection(f, 0)
    elseif integration_direction == "both"
        SetIntegrationDirection(f, 2)
    else
        throw(
            ArgumentError(
                "integration_direction must be \"forward\", \"backward\", or \"both\"; " *
                    "got $(repr(integration_direction))"
            )
        )
    end
    vectors === nothing || _select_array!(f, vectors; association)
    if !isnothing(initial_step)
        SetInitialIntegrationStep(f, _positive_finite(initial_step, "initial_step"))
    end
    if !isnothing(minimum_step)
        SetMinimumIntegrationStep(f, _positive_finite(minimum_step, "minimum_step"))
    end
    if !isnothing(maximum_step)
        SetMaximumIntegrationStep(f, _positive_finite(maximum_step, "maximum_step"))
    end
    if !isnothing(max_propagation)
        SetMaximumPropagation(f, _positive_finite(max_propagation, "max_propagation"))
    end
    if !isnothing(max_error)
        SetMaximumError(f, _nonnegative_finite(max_error, "max_error"))
    end
    if !isnothing(terminal_speed)
        SetTerminalSpeed(f, _nonnegative_finite(terminal_speed, "terminal_speed"))
    end
    if !isnothing(max_steps)
        (max_steps isa Integer && max_steps > 0) ? SetMaximumNumberOfSteps(f, max_steps) : throw(
                ArgumentError(
                    "max_steps must be a positive integer"
                )
            )
    end
    compute_vorticity !== nothing && SetComputeVorticity(f, compute_vorticity ? 1 : 0)
    rotation_scale !== nothing && SetRotationScale(f, Float64(rotation_scale))
    if integrator !== nothing
        int = _as_symbol(integrator)
        if int === :rk2
            SetIntegratorTypeToRungeKutta2(f)
        elseif int === :rk4
            SetIntegratorTypeToRungeKutta4(f)
        elseif int === :rk45
            SetIntegratorTypeToRungeKutta45(f)
        else
            throw(ArgumentError("Integrator must be rk2, rk4 or rk45 (as string or symbol), got $(repr(integrator))"))
        end
    end
    SetSourceData(f, seeds)
end

"""
    _particle_tracer(grid, seed_source; vectors) -> vtkPolyData

Internal implementation for `Experimental.particle_tracer`. `seed_source` must
be a VTK algorithm, not the `PolyData` returned by `line_source`.
"""
@vtk_filter _particle_tracer(
    grid, seed_source, ParticleTracer → vtkPolyData;
    vectors = nothing
) begin
    vectors === nothing || _select_array!(f, vectors)
    AddSourceConnection(_cp(vtkParticleTracerBase, f), GetOutputPort(seed_source))
end

module Experimental
    using ..VTK: _particle_tracer

    """
        Experimental.particle_tracer(args...; kwargs...)

    Unvalidated particle-tracer execution. This API is explicitly experimental:
    the static-grid crash is unresolved and no temporal execution path is
    advertised. Use `VTK.stream_tracer` for static vector fields.
    """
    particle_tracer(args...; kwargs...) = _particle_tracer(args...; kwargs...)
end

"""
    line_source(p1, p2; resolution=100) -> vtkPolyData

Generate a line of points from `p1` to `p2` with `resolution` segments. Useful
as seed points for `stream_tracer` or as a probe line for `sample_over_line`.

# Example

```julia
line = VTK.line_source((0.5, 0.5, 0.0), (0.5, 0.5, 1.0); resolution=50)
```
"""
function line_source(p1, p2; resolution = 100)
    resolution isa Integer && resolution >= 1 || throw(
        ArgumentError(
            "resolution must be a positive integer, got $(repr(resolution))"
        )
    )
    src = LineSource_new()
    SetPoint1(src, _coordinates3(p1, "p1")...)
    SetPoint2(src, _coordinates3(p2, "p2")...)
    SetResolution(src, resolution)
    update!(src)
    return PolyData(checked_output(src))
end

"""
    sample_over_line(grid, p1, p2; resolution=100, scalars=nothing) -> vtkDataSet

Sample a dataset along a line from `p1` to `p2` with `resolution` points.
Returns a dataset with the sampled values. This is the VTK equivalent of
ParaView's "Plot Over Line".

`scalars` may be one point- or cell-data array name, or a collection of names,
to retain only those sampled arrays. Every selected name must exist in the
source. `vtkValidPointMask` is always retained. By default all arrays are
passed through. Array selection never modifies the source dataset.

# Example

```julia
profile = VTK.sample_over_line(grid, (0.5, 0.5, 0.0), (0.5, 0.5, 1.0); resolution=50)
```
"""
function sample_over_line(grid, p1, p2; resolution = 100, scalars = nothing)
    selected = Set{String}()
    if scalars !== nothing
        names = (scalars isa AbstractString || scalars isa Symbol) ? (scalars,) : scalars
        for name in names
            name = String(name)
            if !haskey(point_data(grid), name) && !haskey(cell_data(grid), name)
                throw(ArgumentError("array '$name' not found in source point or cell data"))
            end
            push!(selected, name)
        end
    end

    line = line_source(p1, p2; resolution = resolution)
    probe = ProbeFilter_new()
    SetInputData(probe, line)   # points to probe at
    SetSourceData(probe, grid)  # dataset to probe from
    update!(probe)
    output = downcast(checked_output(probe))

    if scalars !== nothing
        for data in (point_data(output), cell_data(output))
            for name in keys(data)
                if name != "vtkValidPointMask" && !(name in selected)
                    delete!(data, name)
                end
            end
        end
    end
    return output
end
