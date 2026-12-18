# Capability matrix

This page tracks VTK.jl's current feature coverage at four different layers.
It is a manually maintained snapshot of the repository on **2026-12-18**
(Stage 1 complete except the deferred `:adopt` storage mode), not
a claim of PyVista feature parity.

| Symbol | Meaning |
|---|---|
| ✅ | Present for the currently advertised scope |
| ◐ | Partial, indirect, experimental, or with important caveats |
| — | Absent, or no dedicated coverage |
| N/A | Not applicable to this layer |

The columns have deliberately strict meanings:

- **Raw binding**: the required classes/methods are registered in the current
  WrapIt-generated + shim `libvtk_julia`. A class merely being present in
  `VTK_jll` does not count.
- **High-level API**: a supported Julian convenience in `src/*.jl`. Calling a
  generated VTK method or using `_cp` does not count as high-level coverage.
- **Tested**: direct automated behavioral coverage in `test/`. Class
  registration and indirect use alone do not count; ◐ indicates smoke,
  indirect, or incomplete option/type coverage.
- **Documented**: a user-facing tutorial or public API documentation. A
  roadmap entry or an implementation-only note does not count as full user
  documentation.

The matrix should be updated in the same change as the corresponding binding,
Julian API, tests, or documentation. The authoritative sources are
`gen/wrapit/VTK.wit.in` and the generated/shim sources for raw coverage,
`src/*.jl` for high-level coverage, `test/*.jl` for tests, and `docs/src` for
documentation. The follow-up plan is in
[`STATUS.md`](https://github.com/ffrancesco94/VTK.jl/blob/main/STATUS.md#7-recommended-sequence--toward-a-julian-pyvista).

## Data model and arrays

| Capability | Raw binding | High-level API | Tested | Documented | Current scope / next gap |
|---|:---:|:---:|:---:|:---:|---|
| Numeric array factories and scalar-type discovery | ✅ | ✅ | ✅ | ✅ | `vtkDataArray` plus concrete numeric factories; `data_array(T, ncomp)` and `VTKDataArray{T}` cover VTK's numeric scalar types. |
| VTK-memory → Julia zero-copy AOS views | ✅ | ✅ | ✅ | ✅ | `data`, `raw_data`, typed indexing, and GC-retention tests. Wrappers resynchronize after aliased/raw structural changes; old derived views still dangle after reallocation and growth is uninitialized. |
| Existing Julia-buffer → VTK zero-copy adoption | — | — | — | — | Zero-copy currently runs only VTK→Julia. Stage 1 constructors copy by default and reject `:adopt`; reverse-direction adoption is deferred beyond Stage 1 until the ownership/lifetime protocol (`stage_1_plan.md` Exercise 5) is implemented and stress-tested. |
| SOA/variant storage and string arrays | ◐ | — | — | ◐ | The abstract array API exists, but typed views are numeric host-side AOS only; concrete `vtkStringArray`/`vtkVariantArray` support is not wrapped. |
| Unstructured-grid construction from Julia data | ✅ | ✅ | ✅ | ✅ | `UnstructuredGrid(points, cells)` validates sizes, fixed/variable cell arity, and point bounds, with a bulk precision-preserving points path (`storage = :copy`; `:adopt` is rejected — deferred beyond Stage 1). |
| PolyData topology construction | ✅ | ✅ | ✅ | ◐ | `PolyData(points; verts, lines, polys, strips)` with normalized 1-based connectivity; tested with mixed topologies. |
| ImageData construction and metadata | ✅ | ✅ | ✅ | ✅ | `ImageData(dims; origin, spacing, direction)` plus `dimensions`/`extent`/`origin`/`spacing`/`direction` accessors, tested and used in the I/O tutorial. |
| RectilinearGrid construction | ✅ | ✅ | ✅ | ✅ | `RectilinearGrid(x, y, z; storage = :copy)` with validated real vectors; round-trip tested. |
| StructuredGrid construction | ✅ | ✅ | ✅ | ✅ | `StructuredGrid(points, dims; storage = :copy)` with dimension validation; round-trip tested. |
| Cell/point iterators and VTKBase `MeshCell` conversion | ✅ | ✅ | ✅ | ✅ | `cell(s)`, `eachcell`, `eachpoint`, `coordinates`, and WriteVTK-compatible connectivity. High-order/polyhedral conveniences remain limited. |
| PolyData topology storage (`vtkCellArray` offsets/connectivity) | ✅ | ✅ | ✅ | ◐ | `poly_connectivity(pd, :verts/:lines/:polys/:strips)` returns zero-copy 0-based `Int64` views kept alive independently of the dataset handle; write-through and GC-retention tested. `vtkIdTypeArray`/`vtkUnsignedCharArray` are registered `vtkDataArray` types with the same zero-copy path. |
| Bounds, center, dimensions, extent, origin, spacing, ranges | ✅ | ✅ | ✅ | ✅ | `bounds`, `center`, `npoints`/`ncells`, `dimensions`/`extent` (structured grids), `origin`/`spacing`/`direction` (image data), `array_range`; tested for image, rectilinear, and structured grids. |
| Point/cell/general field data and active attributes | ✅ | ✅ | ✅ | ✅ | `point_data`/`cell_data`/`field_data` are `DataAssociation` dictionaries (`grid["name"]`, `haskey`, `keys`, `setindex!`); all five active attribute kinds via `activate!`/`active_array`. Nonnumeric arrays fail deliberately in numeric accessors. |
| Downcast, null handling, and shallow/deep copy | ✅ | ◐ | ✅ | ✅ | Hierarchy-aware downcast covers six registered types, returns an owning generic fallback, and reports null/invalid forced downcasts deliberately. Deep-copy snapshots are exposed mainly through temporal readers. |
| Tabular data (`vtkTable`) | — | — | — | — | Wrap `vtkTable`/`vtkTableAlgorithm` and necessary abstract-array support for native tabular datasets, Tables.jl integration, probe results, and charts. VTK 9.7 has no `vtkTableData` class. |

## Readers, writers, and file formats

| Capability | Raw binding | High-level API | Tested | Documented | Current scope / next gap |
|---|:---:|:---:|:---:|:---:|---|
| XML unstructured grid (`.vtu`) | ✅ | ✅ | ✅ | ✅ | Round trips, WriteVTK/ReadVTK interoperability, compressed output, and raw-appended output. |
| XML PolyData (`.vtp`) | ✅ | ✅ | — | ✅ | `read_vtp`/`write_vtp` exist but lack a dedicated XML round-trip/oracle test. |
| XML image/rectilinear/structured grids (`.vti/.vtr/.vts`) | ✅ | ✅ | ✅ | ✅ | Read and VTK round trips are tested. Independent write-side assertions are uneven, especially for `.vtr`/`.vts`. |
| XML multiblock (`.vtm`) | ✅ | ✅ | ✅ | ✅ | Flat, named (`block(mb, "name")`, `mb["name"]`), and recursive path (`block(mb, "a", 2, "b")`) access; names round-trip through `.vtm`. |
| Legacy VTK (`.vtk`) | ✅ | ✅ | ◐ | ✅ | Generic reader/writer tested with unstructured grids only; high-level output is ASCII and other dataset types need coverage. |
| EnSight Gold and CGNS readers | ✅ | ✅ | ✅ | ✅ | Steady and transient reads, out-of-order steps, and time lookup. Snapshot/option coverage is not identical for both formats. |
| EnSight/CGNS writers | — | — | — | — | Reader-only at present. |
| Parallel PolyData summary (`.pvtp`) | ✅ | ✅ | ✅ | ✅ | Serial reader merges pieces into one `PolyData`; this is not distributed execution. |
| Other parallel XML and `.pvd` collections | — | — | — | — | Add `.pvtu`/`.pvti`/`.pvtr`/`.pvts`, parallel writers, and general time-series collections. |
| Generic extension-dispatching read/save | N/A | ✅ | ✅ | ✅ | `Reader`/`Writer`/`load`/`save` dispatch on the lowercase extension through a thread-safe registry; built-ins registered for `.vtu/.vtp/.vti/.vtr/.vts/.vtm/.vtk/.pvtp/.case/.cgns`; third-party formats via `register_format!`. Exercised by the Stage 1 acceptance tests. |
| Uniform encoding/compression/binary controls | ✅ | ✅ | ✅ | ✅ | All XML writers share `data_mode`/`compression`/`compression_level`/`encode_appended` (plus `raw_appended` on `write_vtu`); legacy writer has `binary = true`. |
| STL/PLY/OBJ, XDMF/VTKHDF, OpenFOAM/Exodus/Fluent/Gmsh | — | — | — | — | Prioritize by workflow demand after the common I/O frontend exists. |

## Filters, sources, and pipelines

| Capability | Raw binding | High-level API | Tested | Documented | Current scope / next gap |
|---|:---:|:---:|:---:|:---:|---|
| Implicit plane, clip, and slice | ✅ | ✅ | ✅ | ✅ | Analytic unit-hex checks exist. Clip deliberately returns `vtkUnstructuredGrid` for every input type. |
| Contour and external-surface extraction | ✅ | ✅ | ✅ | ✅ | Analytic paths work. Contour selects arrays via `scalars=` without changing input active scalars; `extract_surface` covers boundary extraction. Only part of the raw configuration is exposed. |
| Cell ↔ point conversion | ✅ | ✅ | ◐ | ✅ | Constant/linear analytic checks exist; `arrays=`, pass-data, and input-type combinations need broader tests. |
| Calculator, gradient, and threshold | ✅ | ✅ | ✅ | ✅ | Shared `scalars=`/`arrays=` selection (association/component) without mutating input state; calculator variables by name; gradient preserves the input dataset type; threshold has range/`invert` and does not mutate active attributes. Broader raw options remain open. |
| Static stream tracing | ✅ | ◐ | ✅ | ✅ | A constant-vector streamline is tested. Directions are validated and vector selection does not mutate input state; broader integration controls and seed variants remain open. |
| Particle/path tracing | ✅ | ◐ | — | ◐ | Quarantined under `VTK.Experimental.particle_tracer`: a static-grid execution crashed and there is no validated execution example. |
| Line source and line probing | ✅ | ◐ | ✅ | ✅ | Line generation works. Probe tests include numerical values, input nonmutation, and `scalars` allowlists with validity-mask preservation. |
| Persistent/lazy pipelines, connections, and ports | ✅ | ✅ | ✅ | ✅ | `Pipeline`/`pipeline` with `set_input!`/`connect!` (data, algorithms, ports), `update!`, `output(s)` with `copy = true` snapshots, `progress`, and cooperative `cancel!`; eager `@vtk_filter` wrappers run through the same layer. |
| General geometry sources beyond lines | — | — | — | — | Add sphere, box/cube, plane, cylinder, cone, arrow, point-cloud, and structured sources. |
| Transforms, connectivity, extraction, cleanup, and merging | — | — | — | — | Add translate/rotate/scale/reflect, feature edges, connected regions, point/cell subsets, clean/merge, append, and triangulation. |
| Triangulation (`vtkTriangleFilter`) | ✅ | ✅ | ✅ | ◐ | `triangulate(grid) -> vtkPolyData` tessellates quads/n-gons/strips into triangles (oracles: quad→2, strip→2, hex surface→12). | 
| Clean / coincident-point merging (`vtkCleanPolyData`) | ✅ | ✅ | ✅ | ◐ | `clean(grid; tolerance, absolute_tolerance, tolerance_is_absolute, convert_*)` merges duplicate points and collapses degenerate cells. |
| Surface processing and analysis | ◐ | ◐ | ◐ | — | Triangulate/clean landed; normals, smoothing, decimation, subdivision, shrink, extrusion, tube/glyph, cell sizes/quality, integration, and warp remain. |

## Composite and temporal data

| Capability | Raw binding | High-level API | Tested | Documented | Current scope / next gap |
|---|:---:|:---:|:---:|:---:|---|
| Flat multiblock construction and numeric indexing | ✅ | ✅ | ✅ | ✅ | `MultiBlockDataSet(n)`, `nblocks`, `block`, and `set_block!` have validated indices and tested reference-counted parent/child lifetime contracts. |
| Named blocks and recursive composite traversal | ✅ | ✅ | ✅ | ✅ | `set_block!(...; name)`, `block_name`, named lookup (`KeyError` on missing, `ArgumentError` on ambiguous), mixed name/index paths, `eachleaf` depth-first `(indices, names, block)`, dictionary-like `getindex`/`haskey`/`keys`, and a depth/line-bounded tree `show`; temporal snapshots traversed recursively in tests. |
| EnSight/CGNS temporal reader interface | ✅ | ✅ | ✅ | ✅ | `timesteps`, `read_timestep`, `read_at`, and `eachstep` return detached snapshots by default, retain filename context, isolate timestep metadata, and test collected-step retention; `copy=false` explicitly selects borrowed pipeline contents. Collected multiblock snapshots are traversed recursively (`eachleaf`, named paths) after later reader updates. |
| General temporal readers/writers and temporal filters | — | — | — | — | Generalize beyond EnSight/CGNS to XML/PVD/file series and reusable temporal pipelines. |
| Partitioned datasets, DataAssembly, and AMR collections | — | — | — | — | Later modern-composite data-model work. |

## Plotting, interoperability, and execution

| Capability | Raw binding | High-level API | Tested | Documented | Current scope / next gap |
|---|:---:|:---:|:---:|:---:|---|
| Native Julia plotting with Makie | N/A | — | — | — | Preferred plotting direction. Start with GeometryBasics conversion and optional Makie recipes; add static/interactive backends and off-screen tests. |
| Native VTK rendering bindings | — | — | — | — | No renderer/window/actor/mapper/camera classes are wrapped. Deferred while Makie is the preferred path; reconsider only for capabilities Makie cannot provide. |
| GeometryBasics conversion | N/A | ◐ | ◐ | — | Stage 2 C++ primitives are wrapped and tested: zero-copy PolyData connectivity (`poly_connectivity`), tessellation (`triangulate`), point merging (`clean`) on top of `coordinates`/field arrays. The GeometryBasics/Makie conversion itself lands as a Stage 2 package extension; copy-vs-zero-copy and mixed-cell rules still to be defined there. |
| Meshes.jl conversion | N/A | — | — | — | Complementary to GeometryBasics, not a strict Makie prerequisite. Requires a target representation for mixed-cell grids. |
| Tables.jl and tabular results | N/A | — | — | — | Field/probe arrays can get a Tables.jl adapter early; native VTK table round trips also require `vtkTable` wrapping. |
| ReadVTK/WriteVTK interoperability | N/A | ✅ | ✅ | ✅ | VTKBase cells and coordinate arrays support direct WriteVTK use; independent file oracles run in both directions where formats permit. |
| Scoped, severity-aware diagnostics | ✅ | ✅ | ✅ | ✅ | Per-operation observers collect severity and algorithm/file context. Warnings are nonfatal, actual failures throw `VTKError`, raw calls remain unchecked, and stale/concurrent/writer/null-output paths are tested. |
| MPI-aware distributed pipelines | — | — | — | ◐ | MPI libraries are preloaded for `VTK_jll`, but controllers, rank-aware pipelines, ghost exchange, and multi-rank tests are not exposed. |
