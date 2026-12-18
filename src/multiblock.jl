# multiblock.jl — multiblock dataset construction and block access.

"""
    nblocks(mb) 

Return the number of blocks in a vtkMultiBlockDataSet. 
"""
nblocks(mb) = GetNumberOfBlocks(mb)

"""
    block(mb, i) -> vtkDataObject (typed via the downcast registry)

Return block `i` (1-based) of a multiblock dataset, downcast to its nearest
registered type. The returned handle owns a VTK reference and can outlive
`mb`; it is not a detached copy.
"""
function block(mb, i::Integer)
    1 <= i <= nblocks(mb) || throw(BoundsError(mb, i))
    obj = GetBlockByIndex(mb, i - 1)
    return downcast(obj)
end

"""
    block(mb, name::AbstractString)

Return a block by its name. Throws if more than one block has the same name. 
"""
function block(mb, name::AbstractString)
    matches = Int[]
    for i in 1:nblocks(mb)
        block_name(mb, i) == name && push!(matches, i)
    end
    isempty(matches) && throw(KeyError(String(name)))
    length(matches) == 1 || throw(
        ArgumentError(
            "Block name '$name' is ambiguous at indices $matches"
        )
    )
    return block(mb, only(matches))
end

function block(mb, first, rest...)
    child = first isa Integer ? block(mb, first) : block(mb, String(first))
    isempty(rest) && return child
    child isa VTKSmartPointer{<:vtkMultiBlockDataSet} || throw(
        ArgumentError(
            "Cannot descend through a non-multiblock child"
        )
    )
    return block(child, rest...)
end

function _collect_leaves!(out, mb, indices = (), names = ())
    for i in 1:nblocks(mb)
        child = block(mb, i)
        child_name = block_name(mb, i)
        next_indices = (indices..., i)
        next_names = (names..., child_name)
        if child isa VTKSmartPointer{<:vtkMultiBlockDataSet}
            _collect_leaves!(out, child, next_indices, next_names)
        else
            push!(
                out, (
                    indices = next_indices,
                    names = next_names,
                    block = child,
                )
            )
        end
    end
    return out
end

""" 
    eachleaf(mb)

Return a generator over all the (sub)blocks (leaves) of a vtkMultiBlockDataSet. 
"""
function eachleaf(mb)
    entries = _collect_leaves!(NamedTuple[], mb)
    return (entry for entry in entries)
end

# Dictionary-like access: `mb[i]`, `mb["name"]`, and `mb["group", 2, "leaf"]`
# forward to `block`. The one-argument `mb[]` smart-pointer dereference from
# CxxWrap is unaffected (different arity). Duplicate names are not unique keys,
# so this is getindex/haskey/keys sugar, not a full AbstractDict.
Base.getindex(mb::VTKSmartPointer{<:vtkMultiBlockDataSet}, i::Integer) = block(mb, i)
Base.getindex(mb::VTKSmartPointer{<:vtkMultiBlockDataSet}, name::AbstractString) = block(mb, name)
Base.getindex(mb::VTKSmartPointer{<:vtkMultiBlockDataSet}, name::Symbol) = block(mb, String(name))
Base.getindex(mb::VTKSmartPointer{<:vtkMultiBlockDataSet}, first, rest...) = block(mb, first, rest...)

Base.haskey(mb::VTKSmartPointer{<:vtkMultiBlockDataSet}, i::Integer) = 1 <= i <= nblocks(mb)
function Base.haskey(mb::VTKSmartPointer{<:vtkMultiBlockDataSet}, name::AbstractString)
    return count(i -> block_name(mb, i) == name, 1:nblocks(mb)) == 1
end
Base.haskey(mb::VTKSmartPointer{<:vtkMultiBlockDataSet}, name::Symbol) = haskey(mb, String(name))

function Base.keys(mb::VTKSmartPointer{<:vtkMultiBlockDataSet})
    return [
        let name = block_name(mb, i)
            name === nothing ? i : String(name)
        end for i in 1:nblocks(mb)
    ]
end

"""
    set_block!(mb, i, grid)

Set block `i` (1-based) of a multiblock dataset. VTK retains its own reference
to `grid`, so the caller does not need to preserve the original handle. The
container and handle continue to refer to the same mutable object.
"""
function set_block!(mb, i::Integer, grid; name = nothing)
    1 <= i <= nblocks(mb) || throw(BoundsError(mb, i))
    SetBlockByIndex(mb, i - 1, grid)
    name === nothing || SetBlockName(mb, i - 1, String(name))
    return mb
end

"""
    block_name(mb, i)

Return the name of block `i` (Julian, so starting from 1).
"""
function block_name(mb, i::Integer)
    1 <= i <= nblocks(mb) || throw(BoundsError(mb, i))
    value = GetBlockName(mb, i - 1)
    return isempty(value) ? nothing : value
end


"""
    MultiBlockDataSet(n)

Construct a vtkMultiBlockDataSet with `n` blocks. 
"""
function MultiBlockDataSet(n::Integer)
    n >= 0 || throw(ArgumentError("number of blocks must be nonnegative, got $n"))
    _drain_vtk_deletions_if_serial()
    mb = MultiBlockDataSet_new()
    SetNumberOfBlocks(mb, n)
    return mb
end
