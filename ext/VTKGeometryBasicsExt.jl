module VTKGeometryBasicsExt
using GeometryBasics
using VTK

import VTK: gb_points, vtkPointSet

const GBPoint{T} = GeometryBasics.Point{3, T}

function VTK.gb_points(grid::VTK.VTKSmartPointer{<:vtkPointSet}; copy::Bool = false)
    coords = VTK.coordinates(grid) # VTKDataArray{T}, (3, n)
    T = eltype(coords)
    copy && return [GeometryBasics.Point{3, T}(Tuple(coords[:, j])) for j in axes(coords, 2)]
    return reinterpret(reshape, GeometryBasics.Point{3, T}, coords)
end

end
