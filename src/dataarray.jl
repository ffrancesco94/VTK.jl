# dataarray.jl — untyped interface to the vtkDataArray family.
#
# The C++ side exposes a zero-copy view of the underlying AOS storage at the
# target dimensionality (flat vector or (ncomponents, ntuples) matrix),
# created directly as plain jl_array_t. Component-fastest layout is exactly
# column-major for the matrix shape.

ntuples(da) = GetNumberOfTuples(da)
ncomponents(da) = GetNumberOfComponents(da)

Base.size(da::VTKSmartPointer{<:vtkDataArray}) = (ncomponents(da), ntuples(da))
Base.length(da::VTKSmartPointer{<:vtkDataArray}) = ncomponents(da) * ntuples(da)

"""
    name(da)

Return the name of a vtkDataArray. 
"""
name(da) = GetArrayName(da)

"""
    name!(da, s)

Sets the name of a vtkDataArray to `s`.
"""
name!(da, s) = SetArrayName(da, String(s))

"""
    resize!(da, ntuples)

Set the number of tuples. Call before writing through a `data`/`raw_data` view.
"""
function Base.resize!(da::CxxWrap.CxxWrapCore.SmartPointer{<:vtkDataArray}, n::Integer)
    n >= 0 || throw(ArgumentError("number of tuples must be nonnegative, got $n"))
    SetNumberOfTuples(da, n)
    return da
end
