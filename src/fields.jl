# fields.jl — dataset field associations, array assignment, and attributes.

# We get our cell_data and point_data wrappers to use a DataAssociation struct to have visibility into the owning dataset
"""
    DataAssociation

Internal owner-aware view of a dataset's point or cell data.
The users can obtain it through `point_data(grid)` or `cell_data(grid)`.
"""
struct DataAssociation{H, D} <: AbstractDict{String, Any}
    handle::H
    dataset::D
    kind::Symbol
end

_names(value) = value === nothing ? () : (value isa AbstractString || value isa Symbol) ? (value,) : value
_point_data_handle(grid) = GetPointData(grid)
_cell_data_handle(grid) = GetCellData(grid)

function _association_view(grid::VTKSmartPointer{<:vtkDataSet}, association::Symbol)
    association === :point && return DataAssociation(GetPointData(grid), grid, :point)
    association === :cell && return DataAssociation(GetCellData(grid), grid, :cell)
    association === :field && return DataAssociation(GetFieldDataOwned(grid), grid, :field)

    throw(ArgumentError("Association must be :point or :cell"))
end

"""
    point_data(grid) -> DataAssociation

Dictionary-like access to the grid's point-associated arrays. Ordinary Julia
arrays into this association are copied. Existing VTK arrays are attached
without another copy.
"""
point_data(grid::VTKSmartPointer{<:vtkDataSet}) = _association_view(grid, :point)

"""
    cell_data(grid) -> DataAssociation

Dictionary-like access to the grid's cell-associated arrays.  Ordinary Julia
arrays into this association are copied. Existing VTK arrays are attached
without another copy.
"""
cell_data(grid::VTKSmartPointer{<:vtkDataSet}) = _association_view(grid, :cell)

"""
    field_data(grid) -> DataAssociation

Dictionary-like access to the grid's field data.
"""
field_data(grid::VTKSmartPointer{<:vtkDataSet}) = _association_view(grid, :field)

# Base overrides needed for dictionary-like access

Base.length(data::DataAssociation) = Int(GetNumberOfArrays(data.handle))
Base.haskey(data::DataAssociation, name::AbstractString) = HasArray(data.handle, String(name))

function Base.keys(data::DataAssociation)
    return [
        String(GetArrayNameOf(data.handle, i)) for i in 0:(length(data) - 1)
    ]
end

function Base.getindex(data::DataAssociation, name::AbstractString)
    haskey(data, name) || throw(KeyError(String(name)))
    return field_array(data.handle, name)
end

function Base.iterate(data::DataAssociation, state::Int = 0)
    state >= length(data) && return nothing

    name = String(GetArrayNameOf(data.handle, state))
    return (name => data[name]), state + 1
end

function Base.get(data::DataAssociation, name::AbstractString, default)
    return haskey(data, name) ? data[name] : default
end

function Base.delete!(data::DataAssociation, name::AbstractString)
    haskey(data, name) || return data
    RemoveArray(data.handle, String(name))
    return data
end

# Make sure nothing breaks with existing Julian helpers

field_array(data::DataAssociation, name) = haskey(data, name) ? field_array(data.handle, name) : nothing

field_array_raw(data::DataAssociation, name) = haskey(data, name) ? field_array_raw(data.handle, name) : nothing

field_array_names(data::DataAssociation) = keys(data)

field_array_names(fd) =
    [GetArrayNameOf(fd, i) for i in 0:(GetNumberOfArrays(fd) - 1)]

function _numeric_field_array(fd, name)
    abstract_array = GetAbstractArray(fd, String(name))
    IsA(abstract_array, "vtkDataArray") != 0 || throw(VTKUnsupportedTypeError(GetClassName(abstract_array)))
    return GetArray(fd, String(name))
end

"""
    field_arrays(data::DataAssociation, names) -> Dict{String, VTKDataArray}

Collect the named arrays of `data` (`point_data`/`cell_data`/`field_data` views) 
into a dictionary keyed by array name. `names` may be a single name, a collection of names, or `nothing`. 
Unknown names throw `ArgumentError` listing the available arrays. 
"""
function field_arrays(data::DataAssociation, names)
    fields = Dict{String, VTKDataArray}
    for name in _names(names)
        key = String(name)
        haskey(data, key) || throw(
            ArgumentError(
                "Array '$key' not found in $(data.kind) data; available: $(sort(collect(keys(data))))"
            )
        )
        fields[key] = field_array(data, key)
    end
    return fields
end

"""
    field_array(fd, name) -> VTKDataArray{T} or nothing

Typed zero-copy view of the named array in field data `fd`.
"""
function field_array(fd, name)
    HasArray(fd, String(name)) || return nothing
    return VTKDataArray(_numeric_field_array(fd, name))
end

"""
    field_array_raw(fd, name) -> vtkDataArray smart pointer or nothing

Untyped variant of `field_array`.
"""
function field_array_raw(fd, name)
    HasArray(fd, String(name)) || return nothing
    return _numeric_field_array(fd, name)
end

function add_array!(fd, da)
    AddArray(fd, da)
    return da
end

add_array!(fd, a::VTKDataArray) = add_array!(fd, a.obj)

function add_array!(
        data::DataAssociation,
        array::VTKDataArray
    )
    array_name = name(array)
    isempty(array_name) && throw(ArgumentError("An array added with add_array! must have a name"))
    # Attach directly: unlike dictionary assignment, add_array! does not
    # validate the tuple count against the owning dataset.
    AddArray(data.handle, array.obj)
    return array
end

# This lets stuff like `add_array!(point_data(grid), da.obj` work
function add_array!(
        data::DataAssociation,
        array::VTKSmartPointer{<:vtkDataArray}
    )
    return add_array!(data, VTKDataArray(array))
end

# ---- shared assignment ----

_assignment_array(values::VTKDataArray) = values
_assignment_array(values::VTKSmartPointer{<:vtkDataArray}) = VTKDataArray(values)
_assignment_array(values::AbstractArray) = data_array(values)
_assignment_array(values) = throw(ArgumentError("Field assignments expects an AbstractArray or VTKDataArray. Got $(typeof(values))"))

"""
    set_array!(grid, name, values; association=:point) -> VTKDataArray

Attach `values` to the grid's point or cell data. Ordinary Julia arrays are
copied into a VTK array, otherwise existing VTK arrays are attached without
being copied. The assigned name becomes the VTK array name.

Point arrays must have `npoints(grid)` tuples and cell arrays must have `ncells(grid)` tuples.
"""
function set_array!(grid::VTKSmartPointer{<:vtkDataSet}, name::AbstractString, values; association::Symbol = :point)
    data = _association_view(grid, association)
    array = _assignment_array(values)
    expected = if data.kind === :point
        npoints(grid)
    elseif data.kind === :cell
        ncells(grid)
    elseif data.kind === :field
        nothing
    else
        error("Internal error: unknown association $(data.kind)")
    end

    if expected !== nothing && ntuples(array) != expected
        throw(
            DimensionMismatch(
                "$(data.kind) array '$name' has $(ntuples(array)) tuples; expected $expected"
            )
        )
    end

    name!(array, name)
    AddArray(data.handle, array.obj)
    return array
end

# Now the cool part: association-oriented assignment
# point_data(grid)["temperature"] = values
# cell_data(grid)["density"] = values
function Base.setindex!(
        data::DataAssociation,
        values,
        name::AbstractString
    )
    set_array!(data.dataset, name, values; association = data.kind)
    return data
end

# Even cooler: grid lookup and assignment
# grid["temperature", :point]
# grid["density", :cell]
function Base.getindex(
        grid::VTKSmartPointer{<:vtkDataSet},
        name::AbstractString,
        association::Symbol
    )
    return _association_view(grid, association)[name]
end

# grid["temperature", :point] = values
# grid["density", :cell] = values
function Base.setindex!(
        grid::vtkSmartPointer{<:vtkDataSet},
        values,
        name::AbstractString,
        association::Symbol
    )
    set_array!(grid, name, values; association)
    return grid
end


"""
    remove_array!(grid, name; point=true, cell=true)

Remove the named array from point data, cell data, or both. Searches point
data first, then cell data. Throws an error if the array is not found.
"""
function remove_array!(grid, name; point = true, cell = true)
    point || cell || throw(ArgumentError("At least one of point or cell must be true"))
    name = String(name)
    removed = false

    point_association = point_data(grid)
    cell_association = cell_data(grid)

    if point && haskey(point_association, name)
        delete!(point_association, name)
        removed = true
    end

    if cell && haskey(cell_association, name)
        delete!(cell_association, name)
        removed = true
    end

    removed && return grid

    error(
        "Array '$name' not found in " *
            (point && cell ? "point or cell data" : point ? "point data" : "cell data")
    )
end

# ---- DataSet attributes ----

const ATTRIBUTE_IDS = Dict{Symbol, Int}(
    :scalars => 0,
    :vectors => 1,
    :normals => 2,
    :tcoords => 3,
    :tensors => 4
)

function _attribute_id(attribute::Symbol)
    haskey(ATTRIBUTE_IDS, attribute) || throw(
        ArgumentError(
            "The attribute has to be one of :scalars, :vectors, :normals, :tcoords or :tensors"
        )
    )
    return ATTRIBUTE_IDS[attribute]
end

function _attribute_association(grid, association::Symbol)
    association in (:point, :cell) || throw(
        ArgumentError(
            "Active attributes require :point or :cell association."
        )
    )
    return _association_view(grid, association)
end

"""
    activate!(grid, name; association, attribute)

Activate array `name` in `grid` for processing. Optionally pass the
association (`:point`, `:cell`, etc.) and attribute (`:scalars`,
`:vectors`, `:normals`, `:tcoords` or `:tensors`).
"""
function activate!(
        grid::VTKSmartPointer{<:vtkDataSet},
        name::AbstractString;
        association::Symbol = :point,
        attribute::Symbol = :scalars
    )
    data = _attribute_association(grid, association)
    haskey(data, name) || throw(KeyError(String(name)))

    status = SetActiveAttribute(
        data.handle,
        String(name),
        _attribute_id(attribute)
    )
    status < 0 && error("VTK could not activate '$name' as $association attribute")
    return grid
end

"""
    activate_point_data!(grid, name)

Mark a field-data array as the active scalar for filters like `contour`.
"""
activate_point_data!(grid, name) =
    activate!(grid, name; association = :point, attribute = :scalars)

""" 
    activate_cell_data!(grid, name)

Mark a field-data array as the active scalar for filters like `contour`.
"""
activate_cell_data!(grid, name) =
    activate!(grid, name; association = :cell, attribute = :scalars)

""" 
    active_array(grid; association, attribute) 

Return the active array for processing of `grid`. `association` is `:point` or `cell`. 
Attribute is `:scalars`, `:vectors`, `:normals`, `:tcoords` or `:tensors`.
"""
function active_array(
        grid::VTKSmartPointer{<:vtkDataSet};
        association::Symbol = :point,
        attribute::Symbol = :scalars
    )
    data = _attribute_association(grid, association)
    id = _attribute_id(attribute)

    HasAttributeArray(data.handle, id) || return nothing
    return VTKDataArray(GetAttributeArrayOwned(data.handle, id))
end
