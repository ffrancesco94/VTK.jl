# Tutorial: reading & writing files

VTK.jl speaks the VTK XML formats: unstructured (`.vtu`), poly data (`.vtp`),
image data (`.vti`), rectilinear (`.vtr`), and structured (`.vts`) grids. At
the same time, it interops cleanly with the pure-Julia ecosystem.

## Reading VTK files

```@example io
using VTK

dir = mktempdir()  # temporary files, cleaned up at exit

# Create the input files used below: a unit hex with a scalar field "p",
# plus one structured dataset per structured XML format.
coords = Float32[0 1 1 0 0 1 1 0; 0 0 1 1 0 0 1 1; 0 0 0 0 1 1 1 1]
cells = [VTK.MeshCell(VTK.VTKCellTypes.VTK_HEXAHEDRON, 1:8)]
ug = VTK.UnstructuredGrid(coords, cells)
VTK.point_data(ug)["p"] = Float32.(0:7)
VTK.write_vtu(ug, joinpath(dir, "case.vtu"))
VTK.write_vti(VTK.ImageData((4, 4, 4)), joinpath(dir, "input.vti"))
VTK.write_vtr(VTK.RectilinearGrid(0.0:3.0, 0.0:3.0, 0.0:3.0), joinpath(dir, "input.vtr"))
sg_pts = reduce(hcat, vec([Float64[x, y, z] for x in 0:1, y in 0:1, z in 0:1]))  # 3×8
VTK.write_vts(VTK.StructuredGrid(sg_pts, (2, 2, 2)), joinpath(dir, "input.vts"))

ug = VTK.read_vtu(joinpath(dir, "case.vtu"))   # vtkUnstructuredGrid (owning ref)
VTK.npoints(ug), VTK.ncells(ug)

pd = VTK.point_data(ug)
names = VTK.field_array_names(pd)
p = VTK.field_array(pd, "p")         # typed zero-copy view, or nothing
```

`read_vtp` does the same for poly data; `read_vti`/`read_vtr`/`read_vts`
read image, rectilinear, and curvilinear structured grids; `read_vtm`
reads multiblock containers (see below).  For CFD workflows,
`read_ensight` reads EnSight Gold case files, `read_cgns` reads CGNS
files, and `read_pvtp` reads parallel PVTK poly-data summaries — all
returning `vtkMultiBlockDataSet` (or `vtkPolyData` for `read_pvtp`).
`read_legacy_vtk` reads legacy VTK files (`.vtk`) of any dataset type.
Readers return owning smart pointers, so the grid stays alive as long as
you hold it. Files with a time series (transient EnSight/CGNS) can also
be stepped through explicitly — see *Time-dependent CFD data* below.

## Writing VTK files

```@example io
poly = VTK.extract_surface(ug)
img = VTK.read_vti(joinpath(dir, "input.vti"))  # structured-grid inputs
rg = VTK.read_vtr(joinpath(dir, "input.vtr"))
sg = VTK.read_vts(joinpath(dir, "input.vts"))
mb = VTK.MultiBlockDataSet(1)
VTK.set_block!(mb, 1, ug; name = "hex")

VTK.write_vtu(ug, joinpath(dir, "out.vtu"))                      # zlib-compressed appended
VTK.write_vtu(ug, joinpath(dir, "out_raw.vtu"); raw_appended = true)  # uncompressed appended
VTK.write_vtp(poly, joinpath(dir, "surf.vtp"))
VTK.write_vti(img, joinpath(dir, "img.vti"))                     # structured formats
VTK.write_vtr(rg, joinpath(dir, "rg.vtr"))
VTK.write_vts(sg, joinpath(dir, "sg.vts"))
VTK.write_vtm(mb, joinpath(dir, "case.vtm"))                     # multiblock container
VTK.write_legacy_vtk(ug, joinpath(dir, "hex.vtk"))               # legacy VTK format

# The generic frontend dispatches on the file extension:
VTK.save(ug, joinpath(dir, "generic.vtu"); data_mode = :appended, compression = :zlib)
VTK.load(joinpath(dir, "generic.vtu")) |> VTK.npoints             # 8
```

The default mode writes zlib-compressed appended data. The `raw_appended` mode
is byte-compatible with what
[ReadVTK.jl](https://github.com/JuliaVTK/ReadVTK.jl) parses; the test suite
cross-validates in both directions, so a file written by VTK.jl is verified by
an independent pure-Julia reader (and vice versa).

## Multiblock files (.vtm)

A `.vtm` file groups several grids (mixed types) into one assembly; VTK
writes the container plus one sidecar file per block:

```@example io
mb = VTK.read_vtm(joinpath(dir, "case.vtm"))
VTK.nblocks(mb)                  # number of blocks
g1 = VTK.block(mb, 1)            # block 1, downcast to its concrete type
VTK.npoints(g1)
VTK.block(mb, "hex")             # named lookup (names survive the round trip)
mb["hex"]                        # dictionary-like getindex

mb2 = VTK.MultiBlockDataSet(2)   # assemble: 2 empty slots
VTK.set_block!(mb2, 1, ug; name = "grid")    # fill them (1-based)
VTK.set_block!(mb2, 2, poly; name = "surface")
VTK.write_vtm(mb2, joinpath(dir, "out.vtm"))
```

Nested containers are addressable by a mixed name/index path —
`VTK.block(mb, "outer", 2, "leaf")` — and `VTK.eachleaf(mb)` yields every
non-multiblock leaf as `(indices, names, block)` in depth-first order.

Blocks own a VTK reference and can outlive the multiblock handle. They are not
detached copies: parent and child handles still refer to the same mutable
object. Likewise, `set_block!` retains the child, so its original handle need
not be kept alive. Note that files written by other tools may nest
blocks one level deeper than expected (e.g. WriteVTK puts each named group in
its own sub-block); `nblocks`/`block` compose, so just descend until you reach
a data grid.

## Time-dependent CFD data (transient cases)

EnSight Gold and CGNS files can carry a time series. The one-shot
`read_ensight`/`read_cgns` above return the reader's current output; to step
through time explicitly, open the file as a *temporal reader*:

```@example io
# A minimal transient EnSight Gold case: one hex part, two timesteps.
function write_ensight_transient(dir)
    geo = joinpath(dir, "hex.geo")
    open(geo, "w") do io
        println(io, "EnSight Gold Geometry File")
        println(io, "generated by the VTK.jl docs")
        println(io, "node id ignore")
        println(io, "element id ignore")
        println(io, "part"); println(io, "1"); println(io, "hex part")
        println(io, "coordinates"); println(io, 8)
        for v in [0, 1, 1, 0, 0, 1, 1, 0]; println(io, v); end
        for v in [0, 0, 1, 1, 0, 0, 1, 1]; println(io, v); end
        for v in [0, 0, 0, 0, 1, 1, 1, 1]; println(io, v); end
        println(io, "hexa8"); println(io, 1)
        println(io, "1 2 3 4 5 6 7 8")
    end
    for (name, values) in (("s.0000", 0.0:7.0), ("s.0001", 10.0:17.0))
        open(joinpath(dir, name), "w") do io
            println(io, "s per node"); println(io, "part"); println(io, 1)
            println(io, "coordinates")
            for v in values; println(io, v); end
        end
    end
    case = joinpath(dir, "transient.case")
    open(case, "w") do io
        println(io, "FORMAT"); println(io, "type: ensight gold"); println(io)
        println(io, "GEOMETRY"); println(io, "model: hex.geo"); println(io)
        println(io, "VARIABLE"); println(io, "scalar per node: 1 s s.****"); println(io)
        println(io, "TIME"); println(io, "time set: 1")
        println(io, "number of steps: 2")
        println(io, "filename numbers: 0 1")
        println(io, "time values: 0.0 0.5")
    end
    return case
end

reader = VTK.EnSightReader(write_ensight_transient(dir))   # or VTK.CGNSReader("case.cgns")

VTK.timesteps(reader)        # time values stored in the file, e.g. [0.0, 0.5]
length(reader)               # number of available timesteps

mb2 = VTK.read_timestep(reader, 2)   # 1-based index; steps can be read in any order
mb0 = VTK.read_timestep(reader, 1)

mb = VTK.read_at(reader, 0.5)        # lookup by time value
```

Each call returns the reader's output downcast to its concrete type (a
`vtkMultiBlockDataSet` for both formats), exactly like `read_ensight`/
`read_cgns`. Two things to know:

- Results are detached deep copies by default and survive later reads. Pass
  `copy = false` only for a borrowed pipeline result that you consume before
  the next update:

  ```@example io
  snapshot = VTK.read_timestep(reader, 1)
  VTK.read_timestep(reader, 2)        # `snapshot` is unaffected
  current = VTK.read_timestep(reader, 2; copy = false)  # borrowed
  ```

- `read_at(reader, t; atol=0, rtol=0)` matches `t` approximately and throws an
  `ArgumentError` if it is missing or matches several timesteps — use
  `read_timestep(reader, i)` in those cases. `read_timestep` throws a
  `BoundsError` for an out-of-range index. Iterate over all steps with
  `VTK.eachstep(reader; copy = true)`.

Steady files work through the same interface: a steady EnSight case reports
no timesteps (`isempty(VTK.timesteps(r))`), while a static CGNS file reports
a single step (`VTK.timesteps(r) == [0.0]`).

## Interop with WriteVTK.jl

The cell/ point accessors return VTKBase's `MeshCell`, which can be reused
seamlessly by WriteVTK.

WriteVTK.jl is not part of the docs environment, so this snippet is
illustrative (add `WriteVTK` to your own project to run it):

```julia
using VTK, WriteVTK

grid = VTK.read_vtu(joinpath(dir, "case.vtu"))

WriteVTK.vtk_grid("copy", Matrix(VTK.coordinates(grid)), VTK.cells(grid)) do vtk
    WriteVTK.vtk_save(vtk)
end
```

and the round trip back:

```@example io
grid = VTK.read_vtu(joinpath(dir, "case.vtu"))
rebuilt = VTK.UnstructuredGrid(VTK.coordinates(grid), VTK.cells(grid))
VTK.ncells(rebuilt) == VTK.ncells(grid)   # true
```

`UnstructuredGrid(points, cells)` accepts any `3×n` real matrix (or the
zero-copy `VTKDataArray` view) and a vector of `MeshCell`s; connectivity is
1-based, following WriteVTK's convention.

## Cell type registry

Cell types are [VTKBase](https://github.com/JuliaVTK/VTKBase.jl)'s
`VTKCellTypes` singletons:

```@example io
VTK.cell_type(grid, 1)                    # VTKCellType("VTK_HEXAHEDRON", 0x0c, 8)
VTK.cell_type(grid, 1).vtk_id             # 12
VTK.VTKCellTypes.VTKCellType(12)          # reverse lookup by id
```

Custom cell insertion uses the same vocabulary:

```@example io
VTK.insert_cell!(grid, VTK.VTKCellTypes.VTK_TETRA, [0, 1, 3, 4])
```

## What is *not* covered (yet)

Parallel unstructured-grid readers (`.pvtu`) are unwrapped — see the
roadmap in `STATUS.md`.  For structured data, the pragmatic path today is
going through WriteVTK/ReadVTK and converting via the constructors above.

Next: [filter pipelines](filters.md).
