module VTK

using Libdl
using CxxWrap
using VTK_jll
using VTK_julia_jll

# Location of the compiled C++ binding module. Override with ENV["VTKJL_LIB"]
# to use a local development build instead of the JLL artifact.
const libvtk_julia = get(ENV, "VTKJL_LIB", VTK_julia_jll.libvtk_julia)

function load_vtk_libraries()
    # VTK_jll is built against MPI; load its flavor's shared library first.
    mpi_lib = if isdefined(VTK_jll, :MPICH_jll)
        VTK_jll.MPICH_jll.libmpi
    elseif isdefined(VTK_jll, :OpenMPI_jll)
        VTK_jll.OpenMPI_jll.libmpi
    elseif isdefined(VTK_jll, :MPIABI_jll) && isdefined(VTK_jll.MPIABI_jll, :libmpi)
        VTK_jll.MPIABI_jll.libmpi
    else
        nothing
    end
    mpi_lib === nothing || Libdl.dlopen(mpi_lib, Libdl.RTLD_GLOBAL)

    # Relocatable JLL builds do not embed VTK_jll's artifact path. Load the
    # linked VTK components before @initcxx dlopens libvtk_julia.
    for component in (
            "CommonCore",
            "CommonDataModel",
            "CommonExecutionModel",
            "FiltersCore",
            "FiltersGeneral",
            "FiltersFlowPaths",
            "FiltersSources",
            "IOXML",
            "IOEnSight",
            "IOCGNSReader",
            "IOLegacy",
        )
        lib = joinpath(
            VTK_jll.artifact_dir, "lib",
            "libvtk$(component)-9.7.$(Libdl.dlext)"
        )
        Libdl.dlopen(lib, Libdl.RTLD_GLOBAL)
    end
    return nothing
end

# Needed while precompiling (@wrapmodule inspects the library), and again in
# __init__ because dlopen state is not preserved in precompile caches.
load_vtk_libraries()
@wrapmodule(() -> libvtk_julia)

function __init__()
    load_vtk_libraries()
    @initcxx
    return _init_downcast_registry!()
end

# Include low-level infrastructure first, followed by arrays, data-object
# abstractions, and finally high-level operations.
include("common.jl")
include("generated_methods.jl")
include("ownership.jl")
include("diagnostics.jl")
include("dataarray.jl")
include("typedarray.jl")
include("validation.jl")
include("downcast.jl")
include("metadata.jl")
include("points.jl")
include("cells.jl")
include("dataset.jl")
include("multiblock.jl")
include("fields.jl")
include("pipeline.jl")
include("filters.jl")
include("io.jl")
include("temporal.jl")
include("display.jl")
include("plotting.jl")

# Built-in format registry entries (needs read_ensight/read_cgns from temporal.jl).
_register_builtin_formats!()

# (Hopefully) stable, high-level API
public DataAssociation, VTKDataArray, VTKTemporalReader
public MeshCell, VTKCellTypes
public data, data_array, name, name!, raw_data, refresh!, scalar_type
public ImageData, Points, PolyData, UnstructuredGrid
public MultiBlockDataSet, RectilinearGrid, StructuredGrid
public downcast, points, points_array, set_points!
public cell_data, field_array, field_data, point_data, remove_array!, set_array!
public activate!, activate_cell_data!, activate_point_data!, active_array
public cell, cell_connectivity, cell_type, cells, coordinates, eachcell, eachpoint
public poly_connectivity
public bounds, center, dimensions, extent, ncells, npoints
public array_range, direction, origin, spacing
public Reader, Writer, load, read, register_format!, save
public CGNSReader, EnSightReader, eachstep, read_at, read_timestep, timesteps
public calculator, clean, clip, contour, gradient, plane, slice, threshold, triangulate
public cell_to_point, extract_surface, point_to_cell
public line_source, sample_over_line, stream_tracer
public Pipeline, connect!, noutputs, output, outputs, pipeline, set_input!, update!, VTKCancelledError
public cancel!, progress
public block, block_name, eachleaf, nblocks, set_block!

end
