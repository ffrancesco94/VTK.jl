# Stubs for plotting extensions

"""
    gb_points(grid; copy = false) 

Points of `grid` as GeometryBasics `Point{3, T}`. vectors. 
Requires `using GeometryBasics`.
"""
function gb_points end

gb_points(args...; kwargs...) = throw(ArgumentError("gb_points() requires the GeometryBasics extension. Run `using GeometryBasics` first."))

"""
    gb_faces(pd; kwargs...)

Return the faces of a vtkPolyData as GeometryBasics face vectors. 
Requires `using GeometryBasics`. 
"""
function gb_faces end
gb_faces(args...; kwargs...) = throw(ArgumentError("gb_faces() requires the GeometryBasics extension. Run `using GeometryBasics` first."))

"""
    gb_mesh(pd; kwargs...)

Return a GeometryBasics `Mesh` from a vtkPolyData. 
Requires `using GeometryBasics`.
"""

function gb_mesh end
gb_mesh(args...; kwargs...) = throw(ArgumentError("gb_mesh() requires the GeometryBasics extension. Run `using GeometryBasics` first."))


abstract type AbstractPlotGeometry end

"""
    struct TopologyPart
        kind::Symbol # :verts, :lines, :polys, :strips 
        offsets::Vector{Int64} # length ncells + 1, 0-based 
        connectivity::Vector{Int64} # 0-based point ids 
        cell_range::UnitRange{Int} # 1-based globall cell ids, for cell fields 
    end
One topology part of a vtkPolyData, as a copied 0-based snapshot with the global cell-id range it occupies. 
The VTK order is verts, lines, polys and strips. 
"""
struct TopologyPart
    kind::Symbol # :verts, :lines, :polys, :strips
    offsets::Vector{Int64} # length ncells + 1, 0-based
    connectivity::Vector{Int64} # 0-based point ids
    cell_range::UnitRange{Int} # 1-based globall cell ids, for cell fields
end

struct SurfaceGeometry <: AbstractPlotGeometry
    source::VTK.VTKSmartPointer # keeps the dataset alive
    points::VTK.VTKDataArray # (3, n) owner wrapper
    parts::Vector{TopologyPart}
    point_fields::Dict{String, VTK.VTKDataArray}
    cell_fields::Dict{String, VTK.VTKDataArray}
    label::Union{Nothing, String} # Multiblock name path, if any
end

const _POLY_TOPOLOGIES = (:verts, :lines, :polys, :strips)


function plot_geometry(
        pd::VTK.VTKSmartPointer{<:vtkPolyData}; point_fields = String[], cell_fields = String[],
        triangulate::Bool = false, label = nothing
    )
    pd = triangulate ? VTK.triangulate(pd) : pd
    parts = TopologyPart[]
    first_cell = 1
    for topo in _POLY_TOPOLOGIES
        offsets, connectivity = VTK.poly_connectivity(pd, topo)
        isempty(connectivity) && continue
        n = length(offsets) - 1
        push!(parts, TopologyPart(topo, collect(offsets), collect(connectivity), first_cell:(first_cell + n - 1)))
        first_cell += n
    end
    return [
        SurfaceGeometry(
            pd, VTK.coordinates(pd),
            parts, field_arrays(point_data(pd), point_fields),
            field_arrays(cell_data(pd), cell_fields), label
        ),
    ]
end
