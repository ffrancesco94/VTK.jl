# downcast.jl — typed data-object handles and hierarchy-aware downcasting.

const VTKDataObjectHandle = Union{
    CxxWrap.CxxWrapCore.SmartPointer,
    CxxWrap.CxxWrapCore.CxxPtr{<:vtkDataObject},
}

function _forced_downcast(obj, expected, fn)
    try
        return fn(obj)
    catch exception
        actual = if obj isa CxxWrap.CxxWrapCore.CxxPtr && obj.cpp_object == C_NULL
            "null"
        else
            try
                GetClassName(obj)
            catch
                "invalid VTK object"
            end
        end
        throw(VTKTypeError(expected, actual))
    end
end

UnstructuredGrid(obj::VTKDataObjectHandle) = _forced_downcast(
    obj, "vtkUnstructuredGrid", downcast_unstructuredgrid
)
PolyData(obj::VTKDataObjectHandle) = _forced_downcast(
    obj, "vtkPolyData", downcast_polydata
)
ImageData(obj::VTKDataObjectHandle) = _forced_downcast(
    obj, "vtkImageData", downcast_imagedata
)
RectilinearGrid(obj::VTKDataObjectHandle) = _forced_downcast(
    obj, "vtkRectilinearGrid", downcast_rectilineargrid
)
StructuredGrid(obj::VTKDataObjectHandle) = _forced_downcast(
    obj, "vtkStructuredGrid", downcast_structuredgrid
)
MultiBlockDataSet(obj::VTKDataObjectHandle) = _forced_downcast(
    obj, "vtkMultiBlockDataSet", downcast_multiblock
)

# ---- generic hierarchy-aware downcast --------------------------------------
# DOWNCAST_REGISTRY maps exact VTK class names to typed constructors. The
# IsA fallback handles derived classes; unknown data objects remain available
# through an owning vtkDataObject handle instead of failing with KeyError.
const DOWNCAST_SOURCES = [
    (:vtkUnstructuredGrid, "vtkUnstructuredGrid", :downcast_unstructuredgrid),
    (:vtkPolyData, "vtkPolyData", :downcast_polydata),
    (:vtkImageData, "vtkImageData", :downcast_imagedata),
    (:vtkRectilinearGrid, "vtkRectilinearGrid", :downcast_rectilineargrid),
    (:vtkStructuredGrid, "vtkStructuredGrid", :downcast_structuredgrid),
    (:vtkMultiBlockDataSet, "vtkMultiBlockDataSet", :downcast_multiblock),
]

const DOWNCAST_REGISTRY = Dict{String, Function}()

function _init_downcast_registry!()
    for (Tname, name, fn) in DOWNCAST_SOURCES
        isdefined(@__MODULE__, Tname) || continue   # type not in this library
        isdefined(@__MODULE__, fn) || continue      # no downcast binding
        DOWNCAST_REGISTRY[name] = obj -> getfield(@__MODULE__, fn)(obj)
    end
    return nothing
end

"""
    downcast(obj) -> typed grid or vtkDataObject

Recover the nearest registered grid type from a generic `vtkDataObject`.
Derived VTK classes are recognized through `IsA`. An unregistered class is
returned as an owning generic `vtkDataObject` handle. Null objects and invalid
forced downcasts are errors; a non-null dataset with zero points/cells is not.
"""
function downcast(obj::VTKDataObjectHandle)
    owned = try
        TakeRefDataObject(_cp(vtkDataObject, obj))
    catch
        actual = obj isa CxxWrap.CxxWrapCore.CxxPtr && obj.cpp_object == C_NULL ?
            "null" : "invalid VTK object"
        throw(VTKTypeError("non-null vtkDataObject", actual))
    end
    name = GetClassName(owned)
    haskey(DOWNCAST_REGISTRY, name) && return DOWNCAST_REGISTRY[name](owned)
    for (_, base_name, fn) in DOWNCAST_SOURCES
        isdefined(@__MODULE__, fn) || continue
        IsA(owned, base_name) != 0 || continue
        return getfield(@__MODULE__, fn)(owned)
    end
    return owned
end
