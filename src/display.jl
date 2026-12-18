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

# Bounded recursive tree for multiblock datasets. The depth limit and line
# budget keep display cheap for enormous containers.
const _MULTIBLOCK_TREE_MAX_DEPTH = 5
const _MULTIBLOCK_TREE_MAX_LINES = 64

function Base.show(io::IO, mb::VTKSmartPointer{<:vtkMultiBlockDataSet})
    return print(io, "vtkMultiBlockDataSet(blocks=", nblocks(mb), ")")
end

function _multiblock_leaf_label(child)
    desc = String(GetClassName(child))
    if child isa VTKSmartPointer{<:vtkDataSet}
        desc *= " — $(npoints(child)) points, $(ncells(child)) cells"
    end
    return desc
end

# Returns false when the line budget ran out before all blocks were printed.
function _show_block_tree!(io, mb, prefix, depth, budget)
    n = nblocks(mb)
    for i in 1:n
        budget[] <= 0 && return false
        budget[] -= 1
        child = block(mb, i)
        name = block_name(mb, i)
        label = name === nothing ? "#$i" : String(name)
        last = i == n
        connector = last ? "└── " : "├── "
        if child isa VTKSmartPointer{<:vtkMultiBlockDataSet}
            println(io, prefix, connector, label, "/")
            child_prefix = prefix * (last ? "    " : "│   ")
            if depth >= _MULTIBLOCK_TREE_MAX_DEPTH
                budget[] -= 1
                println(io, child_prefix, "└── … (depth limit $_MULTIBLOCK_TREE_MAX_DEPTH)")
            else
                _show_block_tree!(io, child, child_prefix, depth + 1, budget)
            end
        else
            println(io, prefix, connector, label, " :: ", _multiblock_leaf_label(child))
        end
    end
    return budget[] > 0
end

function Base.show(
        io::IO,
        ::MIME"text/plain",
        mb::VTKSmartPointer{<:vtkMultiBlockDataSet},
    )
    n = nblocks(mb)
    println(io, "vtkMultiBlockDataSet with $n ", n == 1 ? "block" : "blocks", ":")
    budget = Ref(_MULTIBLOCK_TREE_MAX_LINES)
    complete = _show_block_tree!(io, mb, "", 1, budget)
    complete || println(io, "… (output truncated)")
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
