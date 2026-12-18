# common.jl — shared CxxWrap pointer utilities.

# Convert a wrapped object (smart pointer) to a raw C++ pointer of the
# requested static type, for calling low-level methods that take T*.
_cp(::Type{T}, x) where {T} = CxxPtr{T}(x[])
_cp(::Type{T}, x::CxxWrap.CxxWrapCore.CxxPtr) where {T} =
    CxxPtr{T}(x.cpp_object)

const VTKSmartPointer = CxxWrap.CxxWrapCore.SmartPointer
