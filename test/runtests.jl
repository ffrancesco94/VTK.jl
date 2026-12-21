using VTK
using Test

@testset "VTK.jl" begin
    include("arrays.jl")
    include("bindings_validation.jl")
    include("construction_cells.jl")
    include("construction_structured.jl")
    include("fields_metadata.jl")
    include("filters.jl")
    include("polydata.jl")
    include("pipeline.jl")
    include("ownership.jl")
    include("io_xml.jl")
    include("io_cfd.jl")
    include("io_legacy.jl")
    include("diagnostics.jl")
    include("concurrency.jl")
    #include("acceptance.jl")
    include("extensions.jl")
    include("geometrybasics.jl")
end
