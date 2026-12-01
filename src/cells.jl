# cells.jl — cell type registry (VTKBase vocabulary), cell/point iterators,
# and conversion to/from plain Julia mesh descriptions (VTKBase MeshCell),
# which interop directly with WriteVTK/ReadVTK.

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
    eachcell(grid)

Lazily iterate over the cells of `grid` as `MeshCell`s.
"""
eachcell(grid) = (cell(grid, i) for i in 1:ncells(grid))

"""
    eachpoint(grid)

Lazily iterate over point coordinates as `(x, y, z)` tuples.
"""
eachpoint(grid) = (point_coordinates(grid, i) for i in 1:npoints(grid))

"""
    coordinates(grid) -> VTKDataArray{T}

Zero-copy typed `3×n` view of the grid's point coordinates (component-fastest,
i.e. `coordinates(grid)[1, j]` is the x of point j).
"""
coordinates(grid) = points_array(points(grid))

"""
    UnstructuredGrid(points, cells) -> vtkUnstructuredGrid

Construct an unstructured grid from a `3×n` coordinate matrix and a vector of
VTKBase `MeshCell`s (e.g. from `cells(grid)`), with 1-based connectivity —
the inverse of `cells`/`coordinates`.
"""
function UnstructuredGrid(
        pts::AbstractMatrix{<:Real},
        cl::AbstractVector{<:MeshCell};
        storage::Symbol = :copy
    )
    size(pts, 1) == 3 || throw(
        ArgumentError(
            "points must be a 3×n coordinate matrix, got $(size(pts, 1))×$(size(pts, 2))"
        )
    )
    grid = UnstructuredGrid()
    set_points!(grid, pts; storage = storage)
    types, offsets, connectivity = _normalise_meshcells(cl, size(pts, 2))
    allocate!(grid, length(types))
    SetUnstructuredGridCells(
        grid,
        CxxWrap.StdLib.StdVector(types),
        CxxWrap.StdLib.StdVector(offsets),
        CxxWrap.StdLib.StdVector(connectivity),
    )
    return grid
end

# PolyData constructor

function PolyData(
        values::AbstractMatrix{<:Real};
        verts = (), lines = (), polys = (), strips = (),
        storage::Symbol = :copy
    )
    pd = PolyData_new()
    set_points!(pd, values; storage = storage)
    np = size(values, 2)

    for (input, minimum, label, setter) in (
            (verts, 1, "vertex", SetVerts),
            (lines, 2, "line", SetLines),
            (polys, 3, "polygon", SetPolys),
            (strips, 3, "triangle strip", SetStrips),
        )
        offsets, connectivity = _normalise_polycells(input, np, minimum, label)
        cells = MakeCellArray(
            CxxWrap.StdLib.StdVector(offsets),
            CxxWrap.StdLib.StdVector(connectivity),
        )
        setter(pd, cells)
    end

    BuildCells(pd)
    return pd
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
