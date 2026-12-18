# points.jl — vtkPoints construction, mutation, access, and iteration.

function Points()
    _drain_vtk_deletions_if_serial()
    return Points_new()
end

"""
    Points(values, storage)

Constructor for `Points` given a `3×n` matrix. Only `storage = :copy` is
supported; `:adopt` is not yet implemented and throws `ArgumentError`.
"""
function Points(values::AbstractMatrix{T}; storage::Symbol = :copy) where {T <: Real}
    size(values, 1) == 3 || throw(
        ArgumentError(
            "`values` must be a 3xn matrix, got $(size(values, 1))x$(size(values, 2))"
        )
    )
    array = _array_for_storage(values, storage)
    ncomponents(array) == 3 || error("Internal error: point array does not have 3 components")
    result = Points()
    SetData(result, array.obj)
    return result
end

"""
    set_points!(grid, values, storage) -> grid

Replaces the point set in a `vtkPointSet` with the given values and returns it.
"""
function set_points!(
        grid::VTKSmartPointer{<:vtkPointSet},
        values::AbstractMatrix{<:Real};
        storage::Symbol = :copy
    )
    SetPoints(grid, Points(values; storage = storage))
    return grid
end

function Base.setindex!(pts::VTKSmartPointer{<:vtkPoints}, coord, i::Integer)
    1 <= i <= npoints(pts) || throw(BoundsError(pts, i))
    values = Tuple(coord)
    length(values) == 3 || throw(
        ArgumentError(
            "a point needs exactly three coordinates, got $(length(values))"
        )
    )
    all(x -> x isa Real, values) ||
        throw(ArgumentError("point coordinates must be real numbers"))
    SetPoint(pts, i - 1, values...)
    return pts
end

function npoints!(pts::VTKSmartPointer{<:vtkPoints}, n::Integer)
    n >= 0 || throw(ArgumentError("number of points must be nonnegative, got $n"))
    SetNumberOfPoints(pts, n)
    return pts
end

set_points!(grid::VTKSmartPointer{<:vtkPointSet}, pts::VTKSmartPointer{<:vtkPoints}) = SetPoints(grid, pts)

function point_coordinates(grid, i::Integer)
    1 <= i <= npoints(grid) || throw(BoundsError(grid, i))
    return GetPointCoordinates(grid, i - 1)
end

npoints(pts::VTKSmartPointer{<:vtkPoints}) = ntuples(GetPointData(pts))

"""
    points(grid) -> vtkPoints (owning reference)

The points object of a point set.
"""
points(grid) = GetPoints(grid)

"""
    points_array(pts) -> VTKDataArray{T}

The coordinate array of a vtkPoints object (3 components).
"""
function points_array(pts)
    array = VTKDataArray(GetPointData(pts))
    ncomponents(array) == 3 || throw(
        ArgumentError(
            "point coordinates must have three components, got $(ncomponents(array))"
        )
    )
    return array
end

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
