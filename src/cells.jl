# cells.jl — VTKBase cell vocabulary, cell access, validation, and mutation.

using VTKBase: MeshCell, VTKBase, VTKCellTypes

# VTKBase's cell type registry: names <-> VTK ids, e.g. VTKCellTypes.VTK_HEXAHEDRON.
const VTKCellType = VTKCellTypes.VTKCellType

"""
    cell_type(grid, i) -> VTKCellType

Type of the i-th cell (1-based) as a VTKBase `VTKCellType` (has `.vtk_id`
and `VTKCellTypes.name`).
"""
function cell_type(grid, i::Integer)
    1 <= i <= ncells(grid) || throw(BoundsError(grid, i))
    return VTKCellTypes.VTKCellType(GetCellTypeId(grid, i - 1))
end

"""
    cell_connectivity(grid, i) -> Vector{Int}

1-based point indices of the i-th cell (1-based), following WriteVTK's
connectivity convention.
"""
function cell_connectivity(grid, i::Integer)
    1 <= i <= ncells(grid) || throw(BoundsError(grid, i))
    return Int.(GetCellPointIds(grid, i - 1)) .+ 1
end

"""
    cell(grid, i) -> MeshCell

The i-th cell as a VTKBase `MeshCell` (1-based connectivity).
"""
cell(grid, i::Integer) = MeshCell(cell_type(grid, i), cell_connectivity(grid, i))

"""
    cells(grid) -> Vector{MeshCell}

All cells of the grid as VTKBase `MeshCell`s, directly consumable by
`WriteVTK.vtk_grid(filename, points, cells)`.
"""
cells(grid) = [cell(grid, i) for i in 1:ncells(grid)]

"""
    poly_connectivity(pd, topology::Symbol) -> (offsets, connectivity)

Zero-copy views of one PolyData topology's storage, where `topology` is one
of `:verts`, `:lines`, `:polys`, `:strips`. Returns the VTK-native 0-based
`offsets` and `connectivity` as `Vector{Int64}` views that keep the
underlying VTK storage alive even if `pd` is dropped (add 1 for Julia
1-based indexing when feeding e.g. GeometryBasics). An empty topology
yields two empty `Int64` vectors. Writes through the views modify the VTK
storage; note that `vtkPolyData` caches its cell links, so call
`BuildCells(pd)` before reading such edits back through `cell`/`cells`.
"""
function poly_connectivity(pd::VTKSmartPointer{<:vtkPolyData}, topology::Symbol)
    getter = topology === :verts ? GetVertsOwned :
             topology === :lines ? GetLinesOwned :
             topology === :polys ? GetPolysOwned :
             topology === :strips ? GetStripsOwned :
             throw(ArgumentError(
                 "topology must be one of :verts, :lines, :polys, :strips; " *
                 "got $(repr(topology))"
             ))
    cell_array = getter(pd)
    offsets = _as_dataarray_sp(GetCellArrayOffsetsOwned(cell_array))
    connectivity = _as_dataarray_sp(GetCellArrayConnectivityOwned(cell_array))
    GetNumberOfTuples(connectivity) == 0 && return Int64[], Int64[]
    return raw_data(offsets), raw_data(connectivity)
end

"""
    eachcell(grid)

Lazily iterate over the cells of `grid` as `MeshCell`s.
"""
eachcell(grid) = (cell(grid, i) for i in 1:ncells(grid))

const VTK_HEXAHEDRON = 12
const VTK_TETRA = 10

# Fixed arities for the standard linear and quadratic cells. Variable-size
# cells have a minimum arity instead. Other cell families need a dedicated
# connectivity representation and are rejected rather than passed blindly to
# vtkUnstructuredGrid::InsertNextCell.
const VTK_FIXED_CELL_ARITY = Dict{Int, Int}(
    0 => 0, 1 => 1, 3 => 2, 5 => 3, 8 => 4, 9 => 4,
    10 => 4, 11 => 8, 12 => 8, 13 => 6, 14 => 5, 15 => 10, 16 => 12,
    21 => 3, 22 => 6, 23 => 8, 24 => 10, 25 => 20, 26 => 15,
    27 => 13, 28 => 9, 29 => 27, 30 => 6, 31 => 12, 32 => 18,
    33 => 24, 34 => 7, 35 => 4,
)
const VTK_VARIABLE_CELL_MIN_ARITY = Dict{Int, Int}(
    2 => 1, 4 => 2, 6 => 3, 7 => 3, 36 => 3,
)

function _validate_cell(celltype::Int, ids, np::Integer)
    if haskey(VTK_FIXED_CELL_ARITY, celltype)
        expected = VTK_FIXED_CELL_ARITY[celltype]
        length(ids) == expected || throw(
            ArgumentError(
                "VTK cell type $celltype requires $expected point ids, got $(length(ids))"
            )
        )
    elseif haskey(VTK_VARIABLE_CELL_MIN_ARITY, celltype)
        minimum = VTK_VARIABLE_CELL_MIN_ARITY[celltype]
        length(ids) >= minimum || throw(
            ArgumentError(
                "VTK cell type $celltype requires at least $minimum point ids, got $(length(ids))"
            )
        )
    else
        throw(ArgumentError("unsupported VTK cell type $celltype"))
    end
    all(id -> id isa Integer, ids) ||
        throw(ArgumentError("cell point ids must be integers"))
    for id in ids
        0 <= id < np || throw(
            ArgumentError(
                "cell point id $id is outside the valid 0-based range 0:$(np - 1)"
            )
        )
    end
    return nothing
end

"""
    insert_cell!(grid, celltype, point_ids)

Insert a cell of `celltype` (e.g. `VTK_HEXAHEDRON`) referencing 0-based
integer `point_ids`. Connectivity and cell arity are validated before VTK is
called.
"""
function insert_cell!(
        grid::VTKSmartPointer{<:vtkUnstructuredGrid},
        celltype::Integer, point_ids
    )
    ids = collect(point_ids)
    _validate_cell(Int(celltype), ids, npoints(grid))
    native_ids = CxxWrap.StdLib.StdVector(Int64.(ids))
    InsertNextCell(grid, celltype, native_ids)
    return grid
end

function allocate!(grid::VTKSmartPointer{<:vtkUnstructuredGrid}, n::Integer)
    n >= 0 || throw(ArgumentError("cell allocation must be nonnegative, got $n"))
    Allocate(grid, n)
    return grid
end

# Helpers for bulk insertion of cells

function _normalise_connectivity(input, np::Integer, label)
    message = "$label cell connectivity must be a collection of integer point ids"
    if input isa Union{Real, AbstractString, AbstractChar} || !applicable(iterate, input)
        throw(ArgumentError(message))
    end

    input_ids = collect(input)
    all(id -> id isa Integer, input_ids) || throw(ArgumentError(message))
    for id in input_ids
        1 <= id <= np || throw(
            ArgumentError("$label point id $id is outside 1:$np")
        )
    end
    return Int64.(input_ids) .- 1
end

function _normalise_meshcells(input::AbstractVector{<:MeshCell}, np::Integer)
    offsets = Int64[0]
    connectivity = Int64[]
    types = Int64[]

    for item in input
        ids = _normalise_connectivity(item.connectivity, np, "cell")
        type_id = Int(item.ctype.vtk_id)
        _validate_cell(type_id, ids, np)
        push!(types, type_id)
        append!(connectivity, ids)
        push!(offsets, length(connectivity))
    end

    return types, offsets, connectivity
end

function _normalise_polycells(input, np::Integer, minimum::Integer, label)
    offsets = Int64[0]
    connectivity = Int64[]

    for cell in input
        ids = _normalise_connectivity(cell, np, label)
        length(ids) >= minimum || throw(
            ArgumentError(
                "$label cells need at least $minimum point ids, got $(length(ids))"
            )
        )
        append!(connectivity, ids)
        push!(offsets, length(connectivity))
    end
    return offsets, connectivity
end

# Accept VTKCellType directly in insert_cell! (uses the VTKBase vocabulary).
insert_cell!(grid, celltype::VTKCellTypes.VTKCellType, point_ids) =
    insert_cell!(grid, Int(celltype.vtk_id), point_ids)
