# Tutorial: an end-to-end CFD workflow

Read a mesh, inspect its fields, slice it, and write the slice — the
smallest realistic VTK.jl pipeline. Everything below is runnable as-is
(adapt the file paths).

## 1. Read the mesh and look around

```@example pipeline
using VTK

dir = mktempdir()  # temporary output directory, cleaned up at exit

# Create the input file used below.
coords = Float32[0 1 1 0 0 1 1 0; 0 0 1 1 0 0 1 1; 0 0 0 0 1 1 1 1]
cells = [VTK.MeshCell(VTK.VTKCellTypes.VTK_HEXAHEDRON, 1:8)]
seed = VTK.UnstructuredGrid(coords, cells)
VTK.point_data(seed)["p"] = Float32.(0:7)
VTK.write_vtu(seed, joinpath(dir, "case.vtu"))

grid = VTK.read_vtu(joinpath(dir, "case.vtu"))  # owning handle; stays alive while you use it
VTK.npoints(grid), VTK.ncells(grid)

# What fields are on the points / cells?
pd = VTK.point_data(grid)
VTK.field_array_names(pd)

p = VTK.field_array(pd, "p")        # typed zero-copy view, or nothing if absent
size(p)                             # (ncomponents, ntuples) = (1, npoints)
```

`field_array` returns a `VTKDataArray{T}` — an `AbstractMatrix{T}` backed
directly by VTK's memory. Indexing `p[1, i]` reads the pressure at point
`i`; `p[:, i]` is the vector at point `i` for vector fields. No copies.

## 2. Slice the mesh

`slice` cuts a grid with an implicit plane and returns the cut surface as
poly data:

```@example pipeline
plane = VTK.plane((0.5, 0.0, 0.0),   # origin: x = 0.5
                  (1.0, 0.0, 0.0))   # normal: along x
surf = VTK.slice(grid, plane)        # vtkPolyData
VTK.npoints(surf), VTK.ncells(surf)
```

The slice inherits the input's point data — the pressure field is already
there:

```@example pipeline
sp = VTK.field_array(VTK.point_data(surf), "p")
```

Other one-liners in the same spirit: `clip` (volume clipped by a plane),
`contour` (isosurface of a scalar), `extract_surface` (boundary faces).
See the [filter pipelines](filters.md) tutorial.

## 3. Write the result

```@example pipeline
VTK.write_vtp(surf, joinpath(dir, "slice_x05.vtp"))   # zlib-compressed, ParaView-ready
```

Or keep it in a multiblock together with the original mesh:

```@example pipeline
mb = VTK.MultiBlockDataSet(2)
VTK.set_block!(mb, 1, grid; name = "volume")
VTK.set_block!(mb, 2, surf; name = "cut")
VTK.write_vtm(mb, joinpath(dir, "case_with_slice.vtm"))  # writes .vtm + sidecars
```

Reading multiblock back: `mb = VTK.read_vtm(joinpath(dir, "case_with_slice.vtm"))`.
Blocks are addressable by index, by name, or by a mixed path, and
`VTK.eachleaf` walks the whole tree depth-first:

```@example pipeline
mb = VTK.read_vtm(joinpath(dir, "case_with_slice.vtm"))
VTK.block(mb, 1)                 # block 1, downcast to its concrete type
VTK.block(mb, "cut")             # named lookup
mb["volume"]                     # dictionary-like getindex
VTK.npoints(mb["cut"])

for leaf in VTK.eachleaf(mb)     # (indices = (2,), names = ("cut",), block = ...)
    println(leaf.indices, " ", leaf.names, " -> ", VTK.npoints(leaf.block), " points")
end
```

## 4. Interop with the pure-Julia ecosystem

- `VTK.cells(grid)` returns VTKBase `MeshCell`s — feed them straight to
  `WriteVTK.vtk_grid` if a colleague wants a file from a script that does
  not build VTK.
- Conversely, `VTK.read_vtu` reads anything `WriteVTK` (or ParaView, or
  CFD solvers) emit in `.vtu`.
- The test suite cross-validates both directions against ReadVTK.jl and
  WriteVTK.jl, so a file VTK.jl writes is one any tool reads.

## Recap

```@example pipeline
grid = VTK.read_vtu(joinpath(dir, "case.vtu"))
surf = VTK.slice(grid, VTK.plane((0.5, 0, 0), (1, 0, 0)))
VTK.write_vtp(surf, joinpath(dir, "slice_x05.vtp"))
```

Three lines: read → filter → write. To wrap a new filter so it joins this
pipeline, see [Extending the bindings](../implementation/extending.md).
