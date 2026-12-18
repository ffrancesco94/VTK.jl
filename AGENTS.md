# AGENTS.md — agent-facing notes for VTK.jl

This file complements README/STATUS with durable, agent-focused
implementation details and gotchas. Keep it current when the build pipeline or
workflow changes.

## Project shape

- Julia bindings for a subset of VTK 9.x, via CxxWrap. By default the C++
  wrapper comes from `VTK_julia_jll`; `VTKJL_LIB` overrides it with a local
  build. The wrapper sources are WrapIt-generated + merged shim, rebuilt by
  `julia --project=. gen/build_wrapper.jl`
  (driver: `gen/wrapit/build.jl`). It registers generic base-class methods
  (e.g. `GetOutput` on `vtkAlgorithm`) via the hand shim (`shim_vtkjl.cpp`)
  plus a generated auto-shim (`build/cxx/shim_auto.cpp`, produced by
  `gen/wrapit/auto_shim.jl` from VTK headers, factories + macro accessors
  like `InsideOutOn`). `gen/wrapit/smartptr_wrappers.jl` also generates
  `src/generated_methods.jl`, smart-pointer overloads that forward to the
  raw-pointer bindings through `_cp`; regenerate it after binding changes.
  The legacy hand-written CMake wrapper was removed 2026-10-29.
- Test counts: **996/996 serial**, **998/998** with `JULIA_NUM_THREADS=4` and
  `--gcthreads=2` (the two extra assertions exercise multithread-only drains).
  The suite ends with the Stage 1 acceptance gate (`test/acceptance.jl`):
  public-API-only end-to-end workflows, no user-level `_cp`.
- Docs: main-page snippets are executable `@example` blocks and
  `docs/make.jl` runs with `doctest = true` (build locally with
  `julia --project=docs docs/make.jl`; `VTKJL_LIB` selects the local wrapper,
  otherwise the published `VTK_julia_jll` is used). `warnonly = true` stays on
  because some `public` names still lack docstrings. Note the CI split:
  branch/PR **test** CI builds the wrapper and exports `VTKJL_LIB` (same as
  local dev), while the **Documenter** workflow uses the published JLL — docs
  examples that need wrapper features newer than the last release tag (e.g.
  the `GetBlockName`/`SetBlockName` shim) only pass once the next
  `VTK_julia_jll` is registered.
- Multiblock navigation lives in `src/multiblock.jl` (`block` by index/name/
  mixed path, `eachleaf`, `getindex`/`haskey`/`keys` sugar; two-arg `getindex`
  never conflicts with CxxWrap's one-arg smart-pointer dereference) and the
  bounded tree `show` in `src/display.jl`. Built-in format registration for
  `Reader`/`Writer`/`load`/`save` happens in `_register_builtin_formats!()`
  called from `src/VTK.jl` after all includes (it needs `read_ensight`/
  `read_cgns` from `temporal.jl`).
- WrapIt is built **from source** from upstream `grasph/wrapit` (main), not
  from WrapIt_jll; see `gen/wrapit/wrapit_src.jl`. `VTKJL_WRAPIT_REPO` and
  `VTKJL_WRAPIT_REF` override the source; changing either triggers a rebuild.

## Gotchas (learned the hard way)

- **Local WrapIt builds on Ubuntu: Ubuntu splits LLVM into versioned dirs.**
  `libclang.so` lives in `/usr/lib/llvm-*/lib` (outside CMake's default
  `find_library` path) and the debs ship only *versioned*
  `libclang-cpp`/`libLLVM` — wrapit's CMake wants unversioned names. Derive
  `VTKJL_CLANG_PREFIX` from `clang -print-resource-dir`, symlink the versioned
  libs, and link both `include` (for `clang-c/Index.h`) and `lib/clang` (for
  `*/include/stddef.h`). Validated on ubuntu-latest with clang 21. Branch/PR CI builds
  the wrapper and needs this toolchain; tag CI and documentation builds use
  `VTK_julia_jll` instead.

- **Precompile cache does not track `VTKJL_LIB` or the .so content.** Always
  `rm -rf ~/.julia/compiled/v1.12/VTK` when switching libraries, or Julia may
  keep method tables from the previous lib.
- **`gen/wrapit/build/` and `wrapper/build/` are gitignored.** A stale
  shipped lib there does not reflect the committed driver; when test results
  disagree with the notes, rebuild from the entry point and diff artifacts
  (`build/cxx/shim_auto.cpp` must exist and `jlVTKGen.cxx` must call
  `register_auto_shim_methods`).
- **Downcast registry is automated**: `DOWNCAST_REGISTRY` (src/dataset.jl) is
  built at module load from `DOWNCAST_SOURCES` triples, filtered by what the
  loaded library actually registers. Adding a grid type = header in
  VTK.wit.in + `downcast_foo` shim binding + typed constructor —
  no registry edit. Only extend `DOWNCAST_SOURCES` for a genuinely new kind
  of type.
- The wrapit generation was validated with clang 13 (jll) and clang 22
  (system); other libclang versions may behave differently.
- **CI and release builds pin WrapIt**: `gen/wrapit/wrapit.pin` holds the full
  commit SHA, exported as `VTKJL_WRAPIT_REF` by the CI and PublishWrapper workflows.
  `wrapit_src.jl` fetches SHAs directly (`git clone -b` only accepts
  branches/tags). The publish workflow also drops the not-yet-registered
  `VTK_julia_jll` compat bound for the `VTKJL_LIB` test run only (restored
  via trap), since the resolver cannot satisfy it before the JLL registers.
- **CxxWrap maps C++ `long long` to its own `CxxLongLong` Julia type, not
  `Int64`** — a zero-copy view of a `vtkIdTypeArray` would silently convert
  (copy) when stored in the `VTKDataArray{T}` wrapper. The shim's zero-copy
  workers remap `long long`/`unsigned long long` to `long`/`unsigned long`
  (Int64/UInt64 on LP64) so views stay aliased; keep that mapping if the
  workers change.
- **Never destroy VTK smart pointers directly in finalizers.** The specialized
  CxxWrap finalizer queues them; serial high-level calls drain automatically,
  while multithreaded/raw batches need `drain_vtk_deletions(force=true)` at a
  verified quiescent point. Do not bypass the queue with `UnRegister`/`delete`.
- **Diagnostics are scoped, not global.** High-level operations use
  `ScopedUpdate`/`ScopedWrite` etc. and per-algorithm `vtkCommand` observers;
  raw generated `Update`/`Write` calls intentionally remain unchecked. Do not
  reintroduce a process-global output-window buffer.
- **Native sanitizers:** `VTKJL_SANITIZE=address,undefined` forwards sanitizer
  flags to the wrapper compile/link. See
  `docs/src/implementation/sanitizers.md` for the required `LD_PRELOAD` test
  invocation. Clear the VTK precompile cache when replacing that library.
- Kaimon MCP Julia sessions are optional for this repo, but should be used
  when possible; plain `julia --project=...` works for builds/tests.

## Quick commands

```sh
# Build the wrapper (full pipeline incl. wrapit build, long)
julia --project=. gen/build_wrapper.jl

# Test (mind the precompile cache!)
rm -rf ~/.julia/compiled/v1.12/VTK
julia --project=test test/runtests.jl

# Low-level integration test for the generated module
julia --project=gen/wrapit gen/wrapit/generated_library_integration.jl

# Release the wrapper: (1) on main, commit the release prep — bump `version`
# and [compat] VTK_julia_jll in Project.toml to the new version (and update
# gen/wrapit/wrapit.pin if advancing wrapit); (2) tag that commit and push
# only the tag. The PublishWrapper workflow builds from the tag with wrapit
# pinned, requires a clean tracked tree after generation, tests against the
# fresh library (VTKJL_LIB), and pushes the generated sources to VTK_cxxwrap
# under the same tag via gen/publish_wrapper.jl (needs VTK_CXXWRAP_TOKEN);
# (3) point Yggdrasil's V/VTK_julia at the new commit and open the PR.
# Users: release tags get the prebuilt JLL; on main, build locally + VTKJL_LIB.
git tag v0.2.0 && git push origin v0.2.0
```
