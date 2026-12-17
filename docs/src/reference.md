# API reference

The supported high-level API is documented below, grouped by area. These are
the names declared `public` in `src/VTK.jl`: stable, qualified as `VTK.<name>`
(the package exports nothing). Generated raw VTK methods remain available for
advanced use but are unstable raw bindings and do not acquire the high-level
ownership and diagnostics guarantees merely because they are registered.

Particle tracing is quarantined under `VTK.Experimental.particle_tracer`. Its
execution path is unsupported until the static-grid crash and temporal
pipeline behavior have been validated; use `stream_tracer` for static fields.

## Arrays

```@docs
VTK.VTKDataArray
VTK.DataAssociation
VTK.data_array
VTK.data
VTK.raw_data
VTK.name
VTK.name!
VTK.refresh!
VTK.scalar_type
VTK.field_array
VTK.array_range
```

## Datasets and cells

```@docs
VTK.Points
VTK.UnstructuredGrid
VTK.PolyData
VTK.ImageData
VTK.RectilinearGrid
VTK.StructuredGrid
VTK.points
VTK.points_array
VTK.set_points!
VTK.coordinates
VTK.cell
VTK.cells
VTK.cell_type
VTK.cell_connectivity
VTK.eachcell
VTK.eachpoint
VTK.npoints
VTK.ncells
VTK.bounds
VTK.center
VTK.dimensions
VTK.extent
VTK.origin
VTK.spacing
VTK.direction
VTK.downcast
VTK.MeshCell
VTK.VTKCellTypes
```

## Fields and active attributes

```@docs
VTK.point_data
VTK.cell_data
VTK.field_data
VTK.set_array!
VTK.remove_array!
VTK.activate!
VTK.activate_point_data!
VTK.activate_cell_data!
VTK.active_array
```

## I/O

```@docs
VTK.Reader
VTK.Writer
VTK.read
VTK.load
VTK.save
VTK.register_format!
```

## Filters

```@docs
VTK.plane
VTK.clip
VTK.slice
VTK.contour
VTK.extract_surface
VTK.cell_to_point
VTK.point_to_cell
VTK.calculator
VTK.gradient
VTK.threshold
VTK.line_source
VTK.sample_over_line
VTK.stream_tracer
VTK.Experimental.particle_tracer
```

## Pipelines

```@docs
VTK.Pipeline
VTK.pipeline
VTK.set_input!
VTK.connect!
VTK.update!
VTK.output
VTK.outputs
VTK.noutputs
VTK.progress
VTK.cancel!
VTK.VTKCancelledError
```

## Diagnostics

```@docs
VTK.VTKError
VTK.VTKTypeError
VTK.VTKUnsupportedTypeError
```

## Composite and temporal data

```@docs
VTK.MultiBlockDataSet
VTK.nblocks
VTK.block
VTK.block_name
VTK.set_block!
VTK.eachleaf
VTK.VTKTemporalReader
VTK.EnSightReader
VTK.CGNSReader
VTK.timesteps
VTK.read_timestep
VTK.read_at
VTK.eachstep
```
