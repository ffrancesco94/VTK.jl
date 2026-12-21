module VTKGeometryBasicsExt
using GeometryBasics
using VTK

import VTK: gb_faces, gb_mesh, gb_points, vtkPointSet, vtkPolyData

const GBPoint{T} = GeometryBasics.Point{3, T}

function VTK.gb_points(grid::VTK.VTKSmartPointer{<:vtkPointSet}; copy::Bool = false)
    coords = VTK.coordinates(grid) # VTKDataArray{T}, (3, n)
    T = eltype(coords)
    copy && return [GeometryBasics.Point{3, T}(Tuple(coords[:, j])) for j in axes(coords, 2)]
    return reinterpret(reshape, GeometryBasics.Point{3, T}, coords)
end

function VTK.gb_faces(pd::VTK.VTKSmartPointer{<:vtkPolyData}, topology::Symbol; triangulate::Bool = false)
    pd = triangulate ? VTK.triangulate(pd) : pd
    offsets, connectivity = VTK.poly_connectivity(pd, topology)
    isempty(connectivity) && return GeometryBasics.NgonFace{3, Int63}[]
    conn1 = collect(connectivity) .+ 1
    ncells = length(offsets) - 1
    arities = [offsets[i + 1] - offsets[i] for i in 1:ncells]
    if all(==(3), arities)
        #uniform triangles - free reinterpret
        return collect(reinterpret(GeometryBasics.TriangleFace{Int64}, conn1))
    elseif all(==(2), arities)
        return collect(reinterpret(GeometryBasics.LineFace{Int64}, conn1))
    elseif all(==(1), arities)
        return [[GeometryBasics.NgonFace{1, Int64}((c,)) for c in conn1]...]
    end
    # mixed arity: terrible because it's type-unstable
    # If you want uniformity you should pass triangulate = true
    return map(1:ncells) do i
        ids = conn1[(offsets[i] + 1):offsets[1 + 1]]
        GeometryBasics.NgonFace{length(ids), Int64}(Tuple(ids))
    end
end

"""
    gb_mesh(pd; triangulate, point_fields)

Create a GeometryBasics `mesh` from the `vtkPolyData`. `GeometryBasics.mesh` has no per-face attribute slot, it only has vertex attributes. 
Cell-associated fields are handled via vertex duplication. 
"""
function VTK.gb_mesh(pd::VTK.VTKSmartPointer{<:vtkPolyData}; triangulate::Bool = false, point_fields = String[])
    pd = triangulate ? VTK.triangulate(pd) : pd
    pts = VTK.gb_points(pd)
    faces = VTK.gb_faces(pd, :polys)
    isempty(faces) && throw(
        ArgumentError(
            "gb_mesh: no polygon cells; triangulate=true or extract a surface first"
        )
    )
    attrs = NamedTuple{Tuple(Symbol(f) for f in point_fields)}(
        Tuple(vec(VTK.data(VTK.field_array(VTK.point_data(pd), f))) for f in point_fields)
    )
    return GeometryBasics.mesh(pts, faces; attrs...)
end

end
