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
    set_block!(mb, i, grid)

Set block `i` (1-based) of a multiblock dataset. VTK retains its own reference
to `grid`, so the caller does not need to preserve the original handle. The
container and handle continue to refer to the same mutable object.
"""
function set_block!(mb, i::Integer, grid)
    1 <= i <= nblocks(mb) || throw(BoundsError(mb, i))
    SetBlockByIndex(mb, i - 1, grid)
    return mb
end

function MultiBlockDataSet(n::Integer)
    n >= 0 || throw(ArgumentError("number of blocks must be nonnegative, got $n"))
    _drain_vtk_deletions_if_serial()
    mb = MultiBlockDataSet_new()
    SetNumberOfBlocks(mb, n)
    return mb
end
