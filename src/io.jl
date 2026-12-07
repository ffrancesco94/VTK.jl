# io.jl — XML and legacy VTK file I/O.

# ---- XML I/O ----

"""
    read_vtu(path) -> vtkUnstructuredGrid
    read_vtp(path) -> vtkPolyData
    read_vti(path) -> vtkImageData
    read_vtr(path) -> vtkRectilinearGrid
    read_vts(path) -> vtkStructuredGrid
"""
function read_vtu(path)
    reader = XMLUnstructuredGridReader_new()
    SetFileName(reader, String(path))
    update!(reader; filename = path)
    return UnstructuredGrid(checked_output(reader; filename = path))
end

function read_vtp(path)
    reader = XMLPolyDataReader_new()
    SetFileName(reader, String(path))
    update!(reader; filename = path)
    return PolyData(checked_output(reader; filename = path))
end

function read_vti(path)
    reader = XMLImageDataReader_new()
    SetFileName(reader, String(path))
    update!(reader; filename = path)
    return ImageData(checked_output(reader; filename = path))
end

function read_vtr(path)
    reader = XMLRectilinearGridReader_new()
    SetFileName(reader, String(path))
    update!(reader; filename = path)
    return RectilinearGrid(checked_output(reader; filename = path))
end

function read_vts(path)
    reader = XMLStructuredGridReader_new()
    SetFileName(reader, String(path))
    update!(reader; filename = path)
    return StructuredGrid(checked_output(reader; filename = path))
end

# ---- Common helper for XML writers ----

function _configure_xml_writer!(
        writer;
        data_mode::Symbol = :appended,
        compression::Symbol = :zlib,
        compression_level::Integer = 5,
        encoded_appended::Bool = true,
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
    write_vtu(grid, path)
    write_vtp(polydata, path)
    write_vti(imagedata, path)
    write_vtr(rectilineargrid, path)
    write_vts(structuredgrid, path)
"""
function write_vtu(grid, path; raw_appended = false)
    writer = XMLUnstructuredGridWriter_new()
    if raw_appended
        SetRawAppendedData(writer)
    else
        EnableCompression(writer)
    end
    SetInputData(writer, grid)
    SetFileName(writer, String(path))
    checked_write(writer, path)
    return path
end

function write_vtp(pd, path)
    writer = XMLPolyDataWriter_new()
    EnableCompression(writer)
    SetInputData(writer, pd)
    SetFileName(writer, String(path))
    checked_write(writer, path)
    return path
end

function write_vti(img, path)
    writer = XMLImageDataWriter_new()
    EnableCompression(writer)
    SetInputData(writer, img)
    SetFileName(writer, String(path))
    checked_write(writer, path)
    return path
end

function write_vtr(rg, path)
    writer = XMLRectilinearGridWriter_new()
    EnableCompression(writer)
    SetInputData(writer, rg)
    SetFileName(writer, String(path))
    checked_write(writer, path)
    return path
end

function write_vts(sg, path)
    writer = XMLStructuredGridWriter_new()
    EnableCompression(writer)
    SetInputData(writer, sg)
    SetFileName(writer, String(path))
    checked_write(writer, path)
    return path
end

"""
    read_vtm(path) -> vtkMultiBlockDataSet

Read a multiblock XML file (`.vtm`, a container referencing `.vtu`/`.vtp`/
… blocks). Access blocks with `nblocks`/`block(mb, i)`. Returned blocks own a
VTK reference and may outlive the multiblock handle; parent and child still
refer to the same mutable VTK object.
"""
function read_vtm(path)
    reader = XMLMultiBlockDataReader_new()
    SetFileName(reader, String(path))
    update!(reader; filename = path)
    return MultiBlockDataSet(checked_output(reader; filename = path))
end


# ---- parallel XML readers ----

"""
    read_pvtp(path) -> vtkPolyData

Read a parallel PVTK XML PolyData summary file (`.pvtp`), which references
per-piece `.vtp` files. Returns the merged poly data.
"""
function read_pvtp(path)
    reader = XMLPPolyDataReader_new()
    SetFileName(reader, String(path))
    update!(reader; filename = path)
    return PolyData(checked_output(reader; filename = path))
end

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

"""
    write_legacy_vtk(grid, path)

Write any dataset to a legacy VTK file (`.vtk`). The format is chosen
automatically based on the concrete type of `grid`.
"""
function write_legacy_vtk(grid, path)
    writer = GenericDataObjectWriter_new()
    SetInputData(writer, grid)
    SetFileName(writer, String(path))
    checked_write(writer, path)
    return path
end

"""
    write_vtm(mb, path)

Write a multiblock dataset (`.vtm` + its block files).
"""
function write_vtm(mb, path)
    writer = XMLMultiBlockDataWriter_new()
    EnableCompression(writer)
    SetInputData(writer, mb)
    SetFileName(writer, String(path))
    checked_write(writer, path)
    return path
end
