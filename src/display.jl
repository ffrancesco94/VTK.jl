# display.jl — compact and detailed dataset displays.

function Base.show(io::IO, grid::VTKSmartPointer{<:vtkDataSet})
    return print(
        io,
        GetClassName(grid),
        "(points=", npoints(grid),
        ", cells=", ncells(grid), ")"
    )
end

function Base.show(
        io::IO,
        ::MIME"text/plain",
        grid::VTKSmartPointer{<:vtkDataSet},
    )
    println(io, GetClassName(grid))
    println(io, "  points: ", npoints(grid))
    println(io, "  cells:  ", ncells(grid))
    println(io, "  bounds: ", bounds(grid))

    for (label, association) in (
            ("point", point_data(grid)),
            ("cell", cell_data(grid)),
            ("field", field_data(grid)),
        )
        names = keys(association)
        println(
            io, "  $label arrays: ",
            isempty(names) ? "none" : join(names, ", ")
        )
    end

    for (label, association) in ((:point, :point), (:cell, :cell))
        active = active_array(
            grid;
            association = association,
            attribute = :scalars,
        )
        println(
            io, "  active $label scalars: ",
            active === nothing ? "none" : name(active)
        )
    end
    return
end
