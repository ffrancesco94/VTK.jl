import Base: read
# ---- XML I/O ----

# Array selection
function _apply_array_selection!(algo, selection, get_n, get_name, set_status; enable_all = nothing, disable_all = nothing)
    # XML and EngSight readers have all arrays on as default, CNGS instead needs them enabled manually. This line does that
    selection === :all && (enable_all === nothing || enable_all(algo); return nothing)
    n = Int(get_n(algo))
    names = [String(get_name(algo, i)) for i in 0:(n - 1)]
    if disable_all === nothing
        foreach(nm -> set_status(algo, nm, 0), names)
    else
        disable_all(algo)
    end
    selection === :none && return nothing
    for wanted in selection
        nm = String(wanted)
        nm in names || throw(ArgumentError("Unknown array '$nm'; available $names"))
        set_status(algo, nm, 1)
    end
    return nothing
end


function _read_xml(reader_new, wrap, path; point_arrays = :all, cell_arrays = :all, time_step = nothing)
    reader = reader_new()
    SetFileName(reader, String(path))
    if point_arrays !== :all || cell_arrays !== :all
        update_information!(reader; filename = path)
        _apply_array_selection!(reader, point_arrays, GetNumberOfPointArrays, GetPointArrayName, SetPointArrayStatus)
        _apply_array_selection!(reader, cell_arrays, GetNumberOfCellArrays, GetCellArrayName, SetCellArrayStatus)
    end
    time_step === nothing || SetTimeStep(reader, Int(time_step))
    update!(reader; filename = path)
    return wrap(checked_output(reader; filename = path))
end

"""
    read_vtu(path) -> vtkUnstructuredGrid
    read_vtp(path) -> vtkPolyData
    read_vti(path) -> vtkImageData
    read_vtr(path) -> vtkRectilinearGrid
    read_vts(path) -> vtkStructuredGrid
    read_vtm(path) -> vtkMultiBlockDataSet
    read_pvtp(path) -> vtkPolyData
"""
read_vtu(path; kwargs...) = _read_xml(XMLUnstructuredGridReader_new, UnstructuredGrid, path; kwargs...)
read_vtp(path; kwargs...) = _read_xml(XMLPolyDataReader_new, PolyData, path; kwargs...)
read_vti(path; kwargs...) = _read_xml(XMLImageDataReader_new, ImageData, path; kwargs...)
read_vtr(path; kwargs...) = _read_xml(XMLRectilinearGridReader_new, RectilinearGrid, path; kwargs...)
read_vts(path; kwargs...) = _read_xml(XMLStructuredGridReader_new, StructuredGrid, path; kwargs...)
read_vtm(path; kwargs...) = _read_xml(XMLMultiBlockDataReader_new, MultiBlockDataSet, path; kwargs...)
read_pvtp(path; kwargs...) = _read_xml(XMLPPolyDataReader_new, PolyData, path; kwargs...)

# ---- legacy VTK I/O (.vtk format) ----

"""
    read_legacy_vtk(path) -> vtkDataObject (downcast to access)

Read a legacy VTK file (`.vtk`). The output type depends on the dataset
type stored in the file (unstructured grid, poly data, structured grid,
rectilinear grid, or image data). Use `downcast` on the result or access
it through the generic `vtkDataObject` API.
"""
function read_legacy_vtk(path)
    reader = GenericDataObjectReader_new()
    SetFileName(reader, String(path))
    update!(reader; filename = path)
    return downcast(checked_output(reader; filename = path))
end

# Generic reader

struct FormatHandler
    reader::Union{Nothing, Function}
    writer::Union{Nothing, Function}
end

const FORMAT_REGISTRY = Dict{String, FormatHandler}()
const FORMAT_REGISTRY_LOCK = ReentrantLock()

struct Reader{F, O}
    path::String
    callback::F
    options::O
end

struct Writer{F, O}
    path::String
    callback::F
    options::O
end

_extension(path) = lowercase(splitext(String(path))[2])

function _format_handler(path, operation::Symbol)
    ext = _extension(path)
    handler = lock(FORMAT_REGISTRY_LOCK) do
        get(FORMAT_REGISTRY, ext, nothing)
    end
    handler === nothing && throw(ArgumentError("No VTK format registered for '$ext'"))
    callback = operation === :read ? handler.reader : handler.writer
    callback === nothing && throw(ArgumentError("Format '$ext' does not support $operation"))
    return callback
end

"""
    Reader(path; kwargs...) 

Given a `path`, return the reader for its format (based on file extension). 
"""
function Reader(path; kwargs...)
    return Reader(String(path), _format_handler(path, :read), values(kwargs))
end

"""
    Writer(path; kwargs...) 

Given a destination `path`, return the writer for its format (based on file extension). 
"""
function Writer(path; kwargs...)
    return Writer(String(path), _format_handler(path, :write), values(kwargs))
end

""" 
    read(reader::Reader) 

read a dataset with reader `reader`. 
"""
read(reader::Reader) = reader.callback(reader.path; reader.options...)

""" 
    save(writer::Writer, data) 

Save `data` with `writer`. 
"""
save(writer::Writer, data) = writer.callback(data, writer.path; writer.options...)

""" 
    load(path, kwargs...)

Read the dataset at `path` by calling the approriate `Reader` based on the extension. Highest-level entry point. 
"""
load(path; kwargs...) = read(Reader(path; kwargs...))


""" 
    save(data, path; kwargs...) 

Save `data` at `path` with a writer based on the file extension. Highest-level writing API. 
"""
save(data, path; kwargs...) = save(Writer(path; kwargs...), data)


""" 
    register_format!(extension::AbstractString; reader, writer, replace)

Entry-point for package developers to add their formats to VTK.jl. Providing a
reader and a writer, they can add a format for I/O with VTK.jl
"""
function register_format!(
        extension::AbstractString;
        reader = nothing,
        writer = nothing,
        replace::Bool = false
    )
    reader === nothing && writer === nothing && throw(ArgumentError("Register at least a reader or a writer"))
    ext = lowercase(startswith(extension, ".") ? extension : "." * extension)
    lock(FORMAT_REGISTRY_LOCK) do
        if haskey(FORMAT_REGISTRY, ext) && !replace
            throw(ArgumentError("Format '$ext' is already registered"))
        end
        FORMAT_REGISTRY[ext] = FormatHandler(reader, writer)
    end
    return ext
end


# ---- Common helper for XML writers ----

function _configure_xml_writer!(
        writer;
        data_mode::Symbol = :appended,
        compression::Symbol = :zlib,
        compression_level::Integer = 5,
        encode_appended::Bool = true,
        header_type::Symbol = :uint32
    )
    0 <= compression_level <= 9 || throw(
        ArgumentError(
            "Compression level must be between 0 and 9"
        )
    )
    data_mode in (:ascii, :binary, :appended) || throw(
        ArgumentError(
            "`data_mode` must be :ascii, :binary or :appended"
        )
    )
    header_type in (:uint32, :uint64) || throw(
        ArgumentError(
            "`header_type` must be :uint32 or :uint64"
        )
    )

    data_mode === :ascii && SetDataModeToAscii(writer)
    data_mode === :binary && SetDataModeToBinary(writer)
    data_mode === :appended && SetDataModeToAppended(writer)

    compression in (:none, :zlib, :lz4, :lzma) || throw(
        ArgumentError(
            "Unsupported compression $(repr(compression))"
        )
    )
    compression === :none && SetCompressorTypeToNone(writer)
    compression === :zlib && SetCompressorTypeToZLib(writer)
    compression === :lz4 && SetCompressorTypeToLZ4(writer)
    compression === :lzma && SetCompressorTypeToLZMA(writer)

    SetCompressionLevel(writer, compression_level)
    SetEncodeAppendedData(writer, encode_appended)

    header_type === :uint32 && SetHeaderTypeToUInt32(writer)
    header_type === :uint64 && SetHeaderTypeToUInt64(writer)

    return writer
end

function _write_xml(factory, grid, path; kwargs...)
    writer = factory()
    _configure_xml_writer!(writer; kwargs...)
    SetInputData(writer, grid)
    SetFileName(writer, String(path))
    checked_write(writer, path)
    return path
end


"""
    write_vtp(polydata, path)
    write_vti(imagedata, path)
    write_vtr(rectilineargrid, path)
    write_vts(structuredgrid, path)
    write_vtm(multiblock, path)
    write_vtu(grid, path; raw_appended)
"""
write_vtp(polydata, path; kwargs...) = _write_xml(XMLPolyDataWriter_new, polydata, path; kwargs...)
write_vti(img, path; kwargs...) = _write_xml(XMLImageDataWriter_new, img, path; kwargs...)
write_vtr(rg, path; kwargs...) = _write_xml(XMLRectilinearGridWriter_new, rg, path; kwargs...)
write_vts(sg, path; kwargs...) = _write_xml(XMLStructuredGridWriter_new, sg, path; kwargs...)
write_vtm(mb, path; kwargs...) = _write_xml(XMLMultiBlockDataWriter_new, mb, path; kwargs...)
function write_vtu(grid, path; raw_appended::Bool = false, kwargs...)
    if raw_appended
        preset = (;
            data_mode = :appended,
            compression = :none,
            encode_appended = false,
        )
        kwargs = merge(preset, values(kwargs))
    end
    return _write_xml(XMLUnstructuredGridWriter_new, grid, path; kwargs...)
end


"""
    write_legacy_vtk(grid, path)

Write any dataset to a legacy VTK file (`.vtk`). The format is chosen
automatically based on the concrete type of `grid`.
"""
function write_legacy_vtk(grid, path; binary::Bool = false)
    writer = GenericDataObjectWriter_new()
    if binary
        SetFileTypeToBinary(writer)
    else
        SetFileTypeToASCII(writer)
    end
    SetInputData(writer, grid)
    SetFileName(writer, String(path))
    checked_write(writer, path)
    return path
end


# ---- Built-in format registrations -----------------------------------------
# Registered with replace = true so module reloads re-seed the registry;
# third-party packages use the public register_format! without replace.
function _register_builtin_formats!()
    register_format!(".vtu"; reader = read_vtu, writer = write_vtu, replace = true)
    register_format!(".vtp"; reader = read_vtp, writer = write_vtp, replace = true)
    register_format!(".vti"; reader = read_vti, writer = write_vti, replace = true)
    register_format!(".vtr"; reader = read_vtr, writer = write_vtr, replace = true)
    register_format!(".vts"; reader = read_vts, writer = write_vts, replace = true)
    register_format!(".vtm"; reader = read_vtm, writer = write_vtm, replace = true)
    register_format!(".vtk"; reader = read_legacy_vtk, writer = write_legacy_vtk, replace = true)
    register_format!(".pvtp"; reader = read_pvtp, replace = true)
    register_format!(".case"; reader = read_ensight, replace = true)
    register_format!(".cgns"; reader = read_cgns, replace = true)
    return nothing
end
