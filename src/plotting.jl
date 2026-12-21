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
