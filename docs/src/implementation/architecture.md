# Architecture & layering

VTK.jl has three layers. Knowing where a piece lives explains most design
decisions — and most error messages.

```
┌────────────────────────────────────────────────────────┐
│ Julian layer (src/*.jl)                                 │
│   typed wrappers, iterators, do-the-right-thing helpers │
├────────────────────────────────────────────────────────┤
│ C++ binding module (libvtk_julia.so)                    │
│   WrapIt-generated code + automatic and hand-written    │
│   shims: CxxWrap types, methods, and factories          │
├────────────────────────────────────────────────────────┤
│ VTK 9.7 (VTK_jll artifacts)                             │
│   libvtkCommon*, libvtkFilters*, libvtkIOXML, ...       │
└────────────────────────────────────────────────────────┘
```

## The C++ binding module

The C++ surface is generated from VTK headers by
[WrapIt](https://github.com/grasph/wrapit) and compiled into one merged
`libvtk_julia.so` with two companion shims:

- **WrapIt-generated bindings** register the bulk of the classes, inheritance,
  and methods. The post-processing step repairs hierarchy edges WrapIt cannot
  infer, so Julia subtype conversion mirrors VTK up-casts. Concrete AOS arrays
  (`vtkFloatArray`, …) are registered beneath `vtkDataArray`.
- **The automatic shim** (`gen/wrapit/auto_shim.jl` → `shim_auto.cpp`) adds
  owning `X_new` factories and accessors declared through VTK macros.
- **The hand-written shim** (`gen/wrapit/shim_vtkjl.cpp`) handles behavior that
  requires a human decision: smart-pointer ownership, generic algorithm input
  and output, downcasts, error capture, and zero-copy workers.

Factories and owning getters return `vtkSmartPointer<T>`. CxxWrap's custom
smart-pointer traits ensure that Julia holds a real VTK reference and releases
it when the Julia object is finalized. Methods generally accept raw `T*`
pointers; the Julia forwarding layer described below makes ordinary calls work
directly with smart pointers.

By default, VTK.jl loads the merged library from `VTK_julia_jll`. To build a
local development version against the VTK artifacts, run:

```sh
julia --project=. gen/build_wrapper.jl
```

Set `VTKJL_LIB` to the resulting library to use it instead of the JLL. Clear
VTK.jl's precompile cache when switching libraries, because that cache does not
track `VTKJL_LIB` or changes to the shared library's contents. See [The WrapIt
driver](wrapit.md) for the complete generation pipeline.

## The Julian layer

`src/*.jl` turns the raw surface into something pleasant. Files are separated
by responsibility:

| file | contents |
|---|---|
| `common.jl` | CxxWrap pointer conversion and the shared smart-pointer alias |
| `dataarray.jl` | Untyped array cardinality, names, and resizing |
| `typedarray.jl` | `VTKDataArray{T}`, typed zero-copy views, array factories, storage policy, and array ranges |
| `validation.jl` | Shared coordinate and dimension validators |
| `downcast.jl` | Forced typed handles, the downcast registry, and generic hierarchy-aware downcasting |
| `metadata.jl` | Dataset point/cell counts and geometric metadata |
| `points.jl` | Point construction, mutation, coordinate access, and iteration |
| `cells.jl` | VTKBase cell conversion, topology validation, connectivity normalization, and cell insertion |
| `dataset.jl` | High-level `UnstructuredGrid`, `PolyData`, `ImageData`, `RectilinearGrid`, and `StructuredGrid` constructors |
| `multiblock.jl` | Multiblock construction and block access |
| `fields.jl` | Dictionary-like point/cell/field associations and active attributes |
| `display.jl` | Compact and detailed dataset display methods |
| `ownership.jl` | Deferred native smart-pointer destruction |
| `diagnostics.jl` | Diagnostic/exception types and checked algorithm, output, and writer operations |
| `filters.jl` | Implicit functions, sources, the filter-wrapper macro, and high-level filters |
| `io.jl` | XML, parallel XML, and legacy file I/O |
| `temporal.jl` | Temporal readers, timestep access, and temporal iteration |

The package exports **nothing** on purpose: all names are used qualified
(`VTK.read_vtu`), which avoids collisions with VTKBase/WriteVTK/ReadVTK in
the same session. The `public` declarations in `src/VTK.jl` identify the
intended stable high-level API; generated raw bindings remain available but
are not thereby promoted to that API.

## Generated smart-pointer overloads

C++ methods are registered with raw-pointer arguments. The build reads those
registrations and generates `src/generated_methods.jl`, which adds Julia
overloads accepting CxxWrap smart pointers. Each overload converts its VTK
arguments via:

```julia
_cp(::Type{T}, x) where {T} = CxxPtr{T}(x[])   # CxxPtr of static type T
```

and calls the original raw-pointer method. Generic base-class shim APIs also
get hierarchy-independent fallbacks for classes whose Julia parent chain is
incomplete. Thus ordinary code is simply `SetInputData(filter, grid)` or
`Update(reader)`, with no hand-written cast. The original methods remain
available as `Update(_cp(vtkAlgorithm, reader))` for low-level use.

Why not register by-value smart-pointer arguments? CxxWrap's by-value
smart-pointer path dispatches on `Type{Dereferenced{T}}`, and Julia's
`Type` is *invariant* — the dispatch is impossible to hit for custom smart
pointers. Raw pointers plus generated forwarding overloads sidestep this.
This is recorded as design debt §4.2 in `STATUS.md`.

## Errors

High-level operations attach scoped `vtkCommand` observers and diagnostic
collectors to individual algorithms. `update!`, `update_information!`,
`update_time!`, and `checked_write` convert native failures into `VTKError`
with algorithm, operation, and optional filename context; warnings are logged
without failing the operation. `checked_output` separately verifies that an
owning, non-null output handle can be acquired.

This diagnostics state is operation-local rather than process-global, so
independent algorithms can execute concurrently. Raw generated `Update` and
`Write` calls intentionally remain unchecked.

## Generated sources

Both `shim_auto.cpp` and `src/generated_methods.jl` are regenerated by the
wrapper build. Edit their generators or the hand-written shim—not the generated
artifacts—when changing the bindings. The low-level integration test and the
main package suite then verify the rebuilt library at the CxxWrap and high-level
Julia layers, respectively.
