# VTK.jl

Julia bindings for a CFD-oriented subset of [VTK](https://vtk.org) 9.7. There is the data model, some common formats for I/O (VTK XML formats, CGNS, EnSight) and some manipulation filters.
It is built on [`VTK_jll`](https://github.com/JuliaBinaryWrappers/VTK_jll.jl)
(binaries) and [`CxxWrap.jl`](https://github.com/JuliaInterop/CxxWrap.jl)
(bindings) via [`VTK_julia_jll`](https://github.com/JuliaBinaryWrappers/VTK_julia_jll.jl). At the moment there are is no visualisation pipeline, nor a MPI-aware pipeline.

```@example index
using VTK

# Build a small input file in a temporary directory (cleaned up at exit).
dir = mktempdir()
coords = Float32[0 1 1 0 0 1 1 0; 0 0 1 1 0 0 1 1; 0 0 0 0 1 1 1 1]
cells = [VTK.MeshCell(VTK.VTKCellTypes.VTK_HEXAHEDRON, 1:8)]
seed = VTK.UnstructuredGrid(coords, cells)
VTK.point_data(seed)["p"] = Float32.(0:7)
VTK.write_vtu(seed, joinpath(dir, "case.vtu"))

ug = VTK.read_vtu(joinpath(dir, "case.vtu"))
p  = VTK.field_array(VTK.point_data(ug), "p")   # VTKDataArray{Float32}
p[1, 1:8] .= 0.0                                 # zero-copy write-through

plane = VTK.plane((0.5, 0, 0), (1, 0, 0))
clipped = VTK.clip(ug, plane)                    # vtkUnstructuredGrid
VTK.write_vtu(clipped, joinpath(dir, "clipped.vtu"))  # zlib-compressed XML
```

## What works

- **Data model**: points, unstructured grids, poly data, image data, with VTK's
inheritance mirrored on the Julia side (`vtkUnstructuredGrid <: vtkPointSet <:
vtkDataSet`).
- **Zero-copy arrays**: typed `VTKDataArray{T}` views of VTK's C++ objects
- **I/O**: `.vtu`/`.vtp`/`.vti`/`.vtr`/`.vts`/`.vtm`, legacy `.vtk`, CGNS and
EnSight — including time-dependent (transient) cases, stepped through with
`EnSightReader`/`CGNSReader` + `read_timestep`/`read_at`; generic
`Reader`/`Writer`/`load`/`save` dispatch by file extension, extensible via
`register_format!`; interop with ReadVTK.jl and WriteVTK.jl in both directions.
- **Filters**: clip, slice, cell↔point data conversion, contour, surface
extraction, line probes, calculator/gradient/threshold, stream tracing, plus
the plane implicit function — eager wrappers or retained `Pipeline`s with
progress and cooperative cancellation.
- **Composite data**: multiblock `.vtm` containers with flat, named
(`mb["fluid"]`), and recursive path (`mb["solid", 2]`) access, `eachleaf`
traversal, and a bounded tree display.
- **Cells**: VTKBase cell-type registry, iterators, and `MeshCell` conversion
straight into `WriteVTK.vtk_grid`.

## Where to go next

| I want to… | Go to |
|---|---|
| Install and build | [Getting started](getting_started.md) |
| Check raw/high-level/tested/documented feature coverage | [Capability matrix](capability_matrix.md) |
| Build a grid from Julia data | [Tutorial: building a mesh](tutorials/mesh.md) |
| Work with fields and arrays | [Tutorial: data arrays](tutorials/arrays.md) |
| Exchange files with the outside world | [Tutorial: I/O](tutorials/io.md) |
| Run filter pipelines | [Tutorial: filters](tutorials/filters.md) |
| Understand how it works | [Implementation notes](implementation/architecture.md) |
| Look up a function | [API reference](reference.md) |

## Status

Early development. The living roadmap is
[`STATUS.md`](https://github.com/ffrancesco94/VTK.jl/blob/main/STATUS.md) in
the repository; the [capability matrix](capability_matrix.md) separates raw
bindings, high-level APIs, tests, and documentation. The long-term goal is a
maintained binding-generation pipeline ([WrapIt driver](implementation/wrapit.md))
under an idiomatic Julian layer, with native Julia plotting through Makie.
