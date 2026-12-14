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

function _callback_label(f::Function)
    return string(nameof(f))
end

function _show_options(io::IO, options::NamedTuple)
    isempty(options) && return nothing
    print(io, " with options ")
    for (i, (k, v)) in enumerate(pairs(options))
        i > 1 && print(io, ", ")
        r = repr(v)
        print(io, k, " = ", length(r) <= 40 ? r : string(first(r, 37), "..."))
    end
    return nothing
end

function Base.show(io::IO, r::Reader)
    print(io, "Reader(", repr(r.path), ", callback = ", _callback_label(r.callback), ")")
    _show_options(io, r.options)
    return nothing
end

function Base.show(io::IO, w::Writer)
    print(io, "Writer(", repr(w.path), ", callback = ", _callback_label(w.callback), ")")
    _show_options(io, w.options)
    return nothing
end
