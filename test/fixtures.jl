using VTK

# Shared input fixtures. Keep analytic expected results in the tests themselves.
function unit_hex_corners()
    return [
        (0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0),
        (0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1),
    ]
end

function unit_hex_points(::Type{T} = Float64) where {T <: Real}
    return T[
        0 1 1 0 0 1 1 0
        0 0 1 1 0 0 1 1
        0 0 0 0 1 1 1 1
    ]
end

function unit_hex_cells()
    return [VTK.MeshCell(VTK.VTKCellTypes.VTK_HEXAHEDRON, 1:8)]
end

function unit_hex_grid(::Type{T} = Float64) where {T <: Real}
    return VTK.UnstructuredGrid(unit_hex_points(T), unit_hex_cells())
end

function unit_hex_temperature()
    return [0.0, 1.0, 2.0, 1.0, 1.0, 2.0, 3.0, 2.0]
end

function scalar_array(name, values)
    array = VTK.data_array(Float64, 1)
    VTK.name!(array, name)
    VTK.resize!(array, length(values))
    vec(VTK.data(array)) .= values
    return array
end

function vector_array(name, values)
    array = VTK.data_array(Float64, size(values, 1))
    VTK.name!(array, name)
    VTK.resize!(array, size(values, 2))
    VTK.data(array) .= values
    return array
end

# A unit-cube hex mesh with the linear field T = x + y + z at its points.
function hex_mesh_with_temperature()
    grid = unit_hex_grid()
    VTK.add_array!(
        VTK.point_data(grid),
        scalar_array("temperature", unit_hex_temperature()),
    )
    return grid
end

function mixed_topology_polydata()
    points = Float32[
        0 1 2 3 4 5
        0 1 0 1 0 1
        0 0 1 1 2 2
    ]
    pd = VTK.PolyData(
        points;
        verts = ([1], [2, 3]),
        lines = ([1, 2, 3],),
        polys = ([1, 2, 3, 4, 5],),
        strips = ([1, 2, 3, 4],),
    )
    return pd, points
end

function field_snapshot(data)
    return Dict(
        String(name) => copy(vec(VTK.data(VTK.field_array(data, name))))
            for name in VTK.field_array_names(data)
    )
end
