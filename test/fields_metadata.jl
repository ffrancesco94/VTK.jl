using VTK
using Test

if !isdefined(@__MODULE__, :unit_hex_grid)
    include(joinpath(@__DIR__, "fixtures.jl"))
end

function check_idempotent_delete!(association, name)
    delete!(association, name)
    @test !haskey(association, name)
    delete!(association, name)
    @test !haskey(association, name)
end

@testset "dictionary-like point and cell data" begin
    coordinates = Float64[
        0 1 0 0;
        0 0 1 0;
        0 0 0 1
    ]
    cells = [
        VTK.MeshCell(VTK.VTKCellTypes.VTK_TETRA, [1, 2, 3, 4])
    ]
    grid = VTK.UnstructuredGrid(coordinates, cells)

    # Association-oriented assignment copies ordinary Julia arrays.
    temperature = Float32[1, 2, 3, 4]
    VTK.point_data(grid)["temperature"] = temperature

    stored_temperature = VTK.point_data(grid)["temperature"]
    @test stored_temperature isa VTK.VTKDataArray{Float32}
    @test size(stored_temperature) == (1, 4)
    @test Array(stored_temperature) == reshape(temperature, 1, :)

    # Confirm that ordinary assignment copied the input.
    temperature[1] = 99
    @test stored_temperature[1, 1] == 1

    # Both lookup forms refer to the same mutable VTK storage.
    stored_temperature[1, 1] = 5
    @test grid["temperature", :point][1, 1] == 5

    grid["temperature", :point][1, 2] = 6
    @test VTK.point_data(grid)["temperature"][1, 2] == 6

    # Grid-oriented assignment also copies ordinary arrays.
    pressure = Float64[10, 20, 30, 40]
    grid["pressure", :point] = pressure
    pressure[1] = -1

    @test VTK.point_data(grid)["pressure"][1, 1] == 10
    @test VTK.point_data(grid)["pressure"] isa VTK.VTKDataArray{Float64}

    # Cell-data assignment validates against ncells(grid).
    VTK.cell_data(grid)["density"] = [1.25]
    @test size(VTK.cell_data(grid)["density"]) == (1, 1)
    @test grid["density", :cell][1, 1] == 1.25

    grid["cell_id", :cell] = Int32[7]
    @test VTK.cell_data(grid)["cell_id"] isa VTK.VTKDataArray{Int32}
    @test VTK.cell_data(grid)["cell_id"][1, 1] == 7

    # Both assignment forms replace an existing name through the same path.
    VTK.point_data(grid)["dual"] = [1.0, 2.0, 3.0, 4.0]
    grid["dual", :point] = [5.0, 6.0, 7.0, 8.0]
    @test vec(VTK.data(VTK.point_data(grid)["dual"])) ==
          [5.0, 6.0, 7.0, 8.0]

    # Attaching an existing VTK array does not add another data copy.
    attached = VTK.data_array(Float64)
    VTK.resize!(attached, 4)
    attached[1, :] .= [1.0, 2.0, 3.0, 4.0]

    VTK.point_data(grid)["attached"] = attached
    @test VTK.name(attached) == "attached"

    attached[1, 1] = 42
    @test VTK.point_data(grid)["attached"][1, 1] == 42

    VTK.point_data(grid)["attached"][1, 2] = 43
    @test attached[1, 2] == 43

    # Existing VTK arrays can also be attached through grid indexing.
    attached_grid = VTK.data_array(Int32)
    VTK.resize!(attached_grid, 4)
    attached_grid[1, :] .= Int32[4, 3, 2, 1]

    grid["attached_grid", :point] = attached_grid
    attached_grid[1, 4] = 99
    @test VTK.point_data(grid)["attached_grid"][1, 4] == 99

    # Existing add_array! compatibility, including raw smart pointers.
    compatible = VTK.data_array(Float64)
    VTK.name!(compatible, "compatible")
    VTK.resize!(compatible, 4)
    compatible[1, :] .= [4.0, 5.0, 6.0, 7.0]

    returned = VTK.add_array!(VTK.point_data(grid), compatible.obj)
    @test returned isa VTK.VTKDataArray{Float64}
    @test VTK.point_data(grid)["compatible"][1, 3] == 6.0

    compatible[1, 3] = 60
    @test VTK.point_data(grid)["compatible"][1, 3] == 60

    # Existing field-array conveniences continue to work.
    @test VTK.field_array(VTK.point_data(grid), "temperature")[1, 1] == 5
    @test VTK.field_array(VTK.point_data(grid), "missing") === nothing
    @test VTK.name(VTK.field_array_raw(
        VTK.point_data(grid), "temperature")) == "temperature"
    @test Set(VTK.field_array_names(VTK.point_data(grid))) ==
          Set(keys(VTK.point_data(grid)))

    # Dictionary behavior.
    @test haskey(VTK.point_data(grid), "temperature")
    @test !haskey(VTK.point_data(grid), "missing")
    @test get(VTK.point_data(grid), "missing", nothing) === nothing
    @test_throws KeyError VTK.point_data(grid)["missing"]
    @test_throws KeyError grid["missing", :point]

    @test length(VTK.point_data(grid)) == length(keys(VTK.point_data(grid)))
    @test length(collect(VTK.point_data(grid))) == length(VTK.point_data(grid))

    for (name, array) in VTK.point_data(grid)
        @test name isa String
        @test array isa VTK.VTKDataArray
        # The final expression intentionally avoids identity assumptions about
        # separately constructed VTKDataArray wrappers. Check values instead.
        @test VTK.ntuples(array) == 4
    end

    # Tuple-count failures happen before the array is attached.
    @test_throws DimensionMismatch (
        VTK.point_data(grid)["too_short"] = [1.0, 2.0]
    )
    @test !haskey(VTK.point_data(grid), "too_short")

    @test_throws DimensionMismatch (
        grid["too_long", :point] = [1.0, 2.0, 3.0, 4.0, 5.0]
    )
    @test !haskey(VTK.point_data(grid), "too_long")

    @test_throws DimensionMismatch (
        VTK.cell_data(grid)["bad_cell_data"] = [1.0, 2.0]
    )
    @test !haskey(VTK.cell_data(grid), "bad_cell_data")

    @test_throws ArgumentError (
        grid["invalid", :face] = [1.0, 2.0, 3.0, 4.0]
    )
    @test_throws ArgumentError VTK.set_array!(
        grid, "invalid", [1.0, 2.0, 3.0, 4.0]; association=:face)

    # add_array! requires a name because it cannot infer one from a key.
    unnamed = VTK.data_array(Float64)
    VTK.resize!(unnamed, 4)
    @test_throws ArgumentError VTK.add_array!(VTK.point_data(grid), unnamed)

    check_idempotent_delete!(VTK.point_data(grid), "pressure")
end

function metadata_tests_image()
    image = VTK.ImageData_new()
    VTK.SetOrigin(image, 1.0, -2.0, 0.5)
    VTK.SetSpacing(image, 0.5, 0.25, 2.0)

    # Deliberately nonsymmetric, to detect row/column-order mistakes.
    VTK.SetDirectionMatrix(
        image,
        1.0, 2.0, 3.0,
        0.0, 4.0, 5.0,
        0.0, 0.0, 6.0,
    )
    return image
end

@testset "general field-data associations" begin
    grid = unit_hex_grid()

    @test VTK.npoints(grid) == 8
    @test VTK.ncells(grid) == 1

    # These tuple counts deliberately match neither points nor cells.
    VTK.field_data(grid)["time"] = [2.5]
    grid["history", :field] = [0.0, 0.5, 1.0, 1.5]
    grid["matrix_metadata", :field] = reshape(1.0:10.0, 2, 5)

    @test haskey(VTK.field_data(grid), "time")
    @test haskey(VTK.field_data(grid), "history")
    @test haskey(VTK.field_data(grid), "matrix_metadata")

    @test VTK.field_data(grid)["time"][1, 1] == 2.5
    @test grid["time", :field][1, 1] == 2.5
    @test vec(VTK.data(VTK.field_data(grid)["history"])) ==
        [0.0, 0.5, 1.0, 1.5]
    @test size(VTK.field_data(grid)["matrix_metadata"]) == (2, 5)

    # Both assignment paths have copying behavior.
    history = [1.0, 2.0, 3.0]
    VTK.field_data(grid)["copied_history"] = history
    history[1] = 99.0
    @test VTK.field_data(grid)["copied_history"][1, 1] == 1.0

    # Existing VTK arrays are attached without another data copy.
    attached = VTK.data_array(Float64)
    VTK.resize!(attached, 2)
    attached[1, :] .= [4.0, 5.0]

    VTK.field_data(grid)["attached"] = attached
    attached[1, 1] = 40.0
    @test VTK.field_data(grid)["attached"][1, 1] == 40.0

    VTK.field_data(grid)["attached"][1, 2] = 50.0
    @test attached[1, 2] == 50.0

    # Point, cell, and general field associations are independent.
    VTK.point_data(grid)["shared_name"] = fill(1.0, 8)
    VTK.cell_data(grid)["shared_name"] = fill(2.0, 1)
    VTK.field_data(grid)["shared_name"] = [3.0, 4.0, 5.0]

    @test VTK.point_data(grid)["shared_name"][1, 1] == 1.0
    @test VTK.cell_data(grid)["shared_name"][1, 1] == 2.0
    @test VTK.field_data(grid)["shared_name"][1, 1] == 3.0

    returned = VTK.set_array!(
        grid,
        "set_array_field",
        [7.0, 8.0];
        association = :field,
    )
    @test returned isa VTK.VTKDataArray
    @test VTK.field_data(grid)["set_array_field"][1, 2] == 8.0

    @test_throws ArgumentError (
        grid["invalid", :faces] = [1.0]
    )

    check_idempotent_delete!(VTK.field_data(grid), "history")

    # Nonnumeric arrays remain discoverable but are not numeric values.
    VTK.AddStringArrayForTesting(
        VTK.GetFieldDataOwned(grid),
        "label",
    )
    @test haskey(VTK.field_data(grid), "label")
    @test "label" in keys(VTK.field_data(grid))
    @test_throws VTK.VTKUnsupportedTypeError VTK.field_data(grid)["label"]
end

@testset "dataset-wide field removal" begin
    grid = VTK.UnstructuredGrid(zeros(Float64, 3, 1), VTK.MeshCell[])
    for association in (VTK.point_data(grid), VTK.cell_data(grid))
        array = VTK.data_array(Float64)
        VTK.name!(array, "shared")
        VTK.resize!(array, 1)
        array[1, 1] = 2.0
        VTK.add_array!(association, array)
    end
    VTK.remove_array!(grid, "shared")
    @test VTK.field_array(VTK.point_data(grid), "shared") === nothing
    @test VTK.field_array(VTK.cell_data(grid), "shared") === nothing
    @test_throws ArgumentError VTK.remove_array!(grid, "shared"; point = false, cell = false)
end

@testset "active point and cell attributes" begin
    grid = unit_hex_grid()

    values = Dict{Symbol, Any}(
        :scalars => collect(1.0:8.0),
        :vectors => reshape(collect(1.0:24.0), 3, 8),
        :normals => reshape(collect(25.0:48.0), 3, 8),
        :tcoords => reshape(collect(1.0:16.0), 2, 8),
        :tensors => reshape(collect(1.0:72.0), 9, 8),
    )

    for (attribute, array_values) in values
        array_name = String(attribute)
        VTK.point_data(grid)[array_name] = array_values

        returned = VTK.activate!(
            grid,
            array_name;
            association = :point,
            attribute = attribute,
        )
        @test returned === grid

        active = VTK.active_array(
            grid;
            association = :point,
            attribute = attribute,
        )

        @test active isa VTK.VTKDataArray
        @test VTK.name(active) == array_name
        # Array(::VTKDataArray) is always a (ncomponents, ntuples) matrix.
        @test Array(active) == reshape(array_values, :, 8)
    end

    # Activating one kind of attribute must not deactivate the others.
    for attribute in keys(values)
        @test VTK.name(
            VTK.active_array(
                grid;
                association = :point,
                attribute = attribute,
            )
        ) == String(attribute)
    end

    # Existing active-scalar conveniences delegate to the same mechanism.
    VTK.point_data(grid)["pressure"] = collect(11.0:18.0)
    VTK.activate_point_data!(grid, "pressure")

    @test VTK.name(
        VTK.active_array(
            grid;
            association = :point,
            attribute = :scalars,
        )
    ) == "pressure"

    @test VTK.name(
        VTK.active_array(
            grid;
            association = :point,
            attribute = :vectors,
        )
    ) == "vectors"

    # Point and cell active attributes are independent.
    VTK.cell_data(grid)["cell_temperature"] = [3.0]
    VTK.activate_cell_data!(grid, "cell_temperature")

    @test VTK.name(
        VTK.active_array(
            grid;
            association = :cell,
            attribute = :scalars,
        )
    ) == "cell_temperature"

    @test VTK.name(
        VTK.active_array(
            grid;
            association = :point,
            attribute = :scalars,
        )
    ) == "pressure"

    # General field data has no active dataset attributes.
    VTK.field_data(grid)["time"] = [0.0]

    @test_throws ArgumentError VTK.activate!(
        grid,
        "time";
        association = :field,
        attribute = :scalars,
    )
    @test_throws ArgumentError VTK.active_array(
        grid;
        association = :field,
        attribute = :scalars,
    )

    @test_throws KeyError VTK.activate!(
        grid,
        "missing";
        association = :point,
        attribute = :scalars,
    )
    @test_throws ArgumentError VTK.activate!(
        grid,
        "pressure";
        association = :point,
        attribute = :unknown,
    )
    @test_throws ArgumentError VTK.active_array(
        grid;
        association = :point,
        attribute = :unknown,
    )

    # A grid without active arrays returns nothing.
    empty_grid = unit_hex_grid()
    @test VTK.active_array(
        empty_grid;
        association = :point,
        attribute = :scalars,
    ) === nothing
end

@testset "dataset metadata" begin
    grid = unit_hex_grid()

    @test VTK.bounds(grid) == (
        0.0, 1.0,
        0.0, 1.0,
        0.0, 1.0,
    )
    @test VTK.center(grid) == (0.5, 0.5, 0.5)

    image = metadata_tests_image()

    # dimensions/extent are structured-grid metadata; origin/spacing/direction
    # are image metadata.
    sgrid = VTK.StructuredGrid_new()
    VTK.SetDimensions(sgrid, 2, 3, 4)

    @test VTK.dimensions(sgrid) == (2, 3, 4)
    @test VTK.extent(sgrid) == (0, 1, 0, 2, 0, 3)
    @test VTK.origin(image) == (1.0, -2.0, 0.5)
    @test VTK.spacing(image) == (0.5, 0.25, 2.0)

    expected_direction = [
        1.0 2.0 3.0;
        0.0 4.0 5.0;
        0.0 0.0 6.0
    ]
    @test VTK.direction(image) == expected_direction

    # Metadata is copied into ordinary Julia values.
    image_bounds = VTK.bounds(image)
    @test image_bounds isa NTuple{6, Float64}
    @test VTK.origin(image) isa NTuple{3, Float64}
    @test VTK.dimensions(sgrid) isa NTuple{3, Int}
end

@testset "array ranges" begin
    scalar = VTK.data_array([3.0, -2.0, 7.0, 1.0])
    @test VTK.array_range(scalar) == (-2.0, 7.0)
    @test VTK.array_range(scalar; component = 0) == (-2.0, 7.0)

    vectors = VTK.data_array(
        [
            1.0 4.0;
            -2.0 8.0;
            3.0 0.0
        ]
    )
    @test VTK.array_range(vectors; component = 0) == (1.0, 4.0)
    @test VTK.array_range(vectors; component = 1) == (-2.0, 8.0)
    @test VTK.array_range(vectors; component = 2) == (0.0, 3.0)

    nonfinite = VTK.data_array([1.0, NaN, Inf, -Inf, 3.0])
    @test VTK.array_range(nonfinite; finite = true) == (1.0, 3.0)

    @test_throws BoundsError VTK.array_range(scalar; component = -2)
    @test_throws BoundsError VTK.array_range(scalar; component = 1)
    @test_throws BoundsError VTK.array_range(vectors; component = 3)
end

@testset "dataset show methods" begin
    grid = unit_hex_grid()

    VTK.point_data(grid)["temperature"] = collect(1.0:8.0)
    VTK.cell_data(grid)["material"] = [4.0]
    VTK.field_data(grid)["time"] = [0.0]
    VTK.activate_point_data!(grid, "temperature")
    VTK.activate_cell_data!(grid, "material")

    compact = sprint(show, grid)
    @test compact == "vtkUnstructuredGrid(points=8, cells=1)"

    detailed = sprint(show, MIME("text/plain"), grid)

    @test occursin("vtkUnstructuredGrid", detailed)
    @test occursin("points: 8", detailed)
    @test occursin("cells:  1", detailed)
    @test occursin("bounds:", detailed)

    @test occursin("point arrays:", detailed)
    @test occursin("temperature", detailed)
    @test occursin("cell arrays:", detailed)
    @test occursin("material", detailed)
    @test occursin("field arrays:", detailed)
    @test occursin("time", detailed)

    @test occursin("active point scalars: temperature", detailed)
    @test occursin("active cell scalars: material", detailed)

    # Nonnumeric arrays are listed by name without numeric indexing.
    VTK.AddStringArrayForTesting(
        VTK.GetFieldDataOwned(grid),
        "label",
    )
    detailed_with_label = sprint(show, MIME("text/plain"), grid)
    @test occursin("label", detailed_with_label)
end
