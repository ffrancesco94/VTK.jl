# dataset.jl — high-level construction of concrete VTK datasets.

function UnstructuredGrid()
    _drain_vtk_deletions_if_serial()
    return UnstructuredGrid_new()
end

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

"""
    PolyData(values::AbstractMatrix; verts, lines, polys, strips, storage::Symbol) -> vtkPolyData

Build a vtkPolyData based on a matrix of `values`; optionally include a tuple
of vertices, lines, polygons or triangle strips.
`storage` can only be `:copy` for now. 
"""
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

"""
    ImageData(dims; origin, spacing, direction) -> vtkImageData 

Build a vtkImageData given the dimensions and optionally origin, spacing and direction. 
"""
function ImageData(
        dims;
        origin = (0.0, 0.0, 0.0),
        spacing = (1.0, 1.0, 1.0),
        direction = nothing
    )
    nx, ny, nz = _dimensions3(dims)
    image = ImageData_new()
    SetDimensions(image, nx, ny, nz)
    SetOrigin(image, _coordinates3(origin, "origin")...)
    SetSpacing(image, _coordinates3(spacing, "spacing")...)

    if direction !== nothing
        size(direction) == (3, 3) || throw(ArgumentError("Direction must be a 3x3 matrix"))
        all(x -> x isa Real && isfinite(x), direction) ||
            throw(ArgumentError("Direction must contain finite real values"))
        # VTK's nine-scalar overload is row-major; Julia iterations are column-major
        row_major = permutedims(Matrix{Float64}(direction))
        SetDirectionMatrix(image, row_major...)
    end
    return image
end

"""
    Rectilineargrid(x, y, z; storage) -> vtkRectilinearGrid 

Builds a vtkRectilinearGrid based on the x, y, z vectors. Only `storage =
:copy` is supported; `:adopt` is not yet implemented and throws `ArgumentError`. 
"""
function RectilinearGrid(x, y, z; storage::Symbol = :copy)
    all(v -> v isa AbstractVector{<:Real}, (x, y, z)) ||
        throw(ArgumentError("Rectilinear coordinates must be real vectors"))
    grid = RectilinearGrid_new()
    SetDimensions(grid, length(x), length(y), length(z))
    SetXCoordinates(grid, _array_for_storage(x, storage).obj)
    SetYCoordinates(grid, _array_for_storage(y, storage).obj)
    SetZCoordinates(grid, _array_for_storage(z, storage).obj)
    return grid
end

"""
    StructuredGrid(values, dims; storage) -> vtkStructuredGrid 

Create a vtkStructuredGrid given the matrix of points and the dimensions. Only
`storage = :copy` is supported; `:adopt` is not yet implemented and throws
`ArgumentError`. 
"""
function StructuredGrid(
        values::AbstractMatrix{<:Real},
        dims;
        storage::Symbol = :copy
    )
    nx, ny, nz = _dimensions3(dims)
    nx * ny * nz == size(values, 2) || throw(
        DimensionMismatch(
            "Dimensions $((nx, ny, nz)) require $(nx * ny * nz) points, got $(size(values, 2))"
        )
    )
    grid = StructuredGrid_new()
    SetDimensions(grid, nx, ny, nz)
    set_points!(grid, values; storage = storage)
    return grid
end
