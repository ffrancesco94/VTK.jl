# metadata.jl — dataset cardinality and geometric metadata.

"""
    ncells(grid) -> Integer 

Return the number of cells in a dataset. 
"""
ncells(grid) = GetNumberOfCells(grid)

"""
    npoints(grid) -> Integer 

Return the number of points in a dataset. 
"""
npoints(grid) = GetNumberOfPoints(grid)

"""
    bounds(grid) -> Tuple 

Return bounding box values of the dataset. 
"""
bounds(grid::VTKSmartPointer{<:vtkDataSet}) =
    Tuple(collect(GetBoundsValues(grid)))

"""
    center(grid) -> Tuple 

Return the centre of the dataset geometry as the mean of the bounding box. 
"""
function center(grid::VTKSmartPointer{<:vtkDataSet})
    xmin, xmax, ymin, ymax, zmin, zmax = bounds(grid)
    return (
        (xmin + xmax) / 2,
        (ymin + ymax) / 2,
        (zmin + zmax) / 2,
    )
end

"""
    dimensions(grid) -> Tuple 

Return the dimensions of a structured grid. 
"""
dimensions(grid::VTKSmartPointer{<:vtkStructuredGrid}) = Tuple(Int.(collect(GetDimensionsValues(grid))))


"""
    extent(grid) -> Tuple 

Return the extents of a structured grid. 
"""
extent(grid::VTKSmartPointer{<:vtkStructuredGrid}) = Tuple(Int.(collect(GetExtentValues(grid))))

"""
    origin(image) -> Tuple 

Return the origin of a vtkImageData dataset. 
"""
origin(image::VTKSmartPointer{<:vtkImageData}) = Tuple(collect(GetOriginValues(image)))

"""
    spacing(image) -> Tuple 

Return the spacing of a vtkImageData dataset. 
"""
spacing(image::VTKSmartPointer{<:vtkImageData}) = Tuple(collect(GetSpacingValues(image)))

"""
    direction(image)

Return the directions of a vtkImageData dataset. 
"""
function direction(image::VTKSmartPointer{<:vtkImageData})
    values = collect(GetDirectionValues(image))

    # The original matrix is row-major
    return permutedims(reshape(values, 3, 3))
end
