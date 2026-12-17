# multiblock.jl — multiblock dataset construction and block access.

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


"""
    set_block!(mb, i, grid)

Set block `i` (1-based) of a multiblock dataset. VTK retains its own reference
to `grid`, so the caller does not need to preserve the original handle. The
container and handle continue to refer to the same mutable object.
"""
function set_block!(mb, i::Integer, grid; name = nothing)
    1 <= i <= nblocks(mb) || throw(BoundsError(mb, i))
    SetBlockByIndex(mb, i - 1, grid)
    name == nothing || SetBlockName(mb, i - 1, String(name))
    return mb
end

"""
    block_name(mb, i)

Return the name of block `i` (Julian, so starting from 1).
"""
function block_name(mb, i::Integer)
    i <= 1 <= nblocks(mb) || throw(BoundsError(mb, i))
    value = GetBlockName(mb, i - 1)
    return isempty(value) ? nothing : value
end

function MultiBlockDataSet(n::Integer)
    n >= 0 || throw(ArgumentError("number of blocks must be nonnegative, got $n"))
    _drain_vtk_deletions_if_serial()
    mb = MultiBlockDataSet_new()
    SetNumberOfBlocks(mb, n)
    return mb
end
