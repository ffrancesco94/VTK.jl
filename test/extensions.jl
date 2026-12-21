using GeometryBasics, Makie

@testset "Extension activation" begin
    @test Base.get_extension(VTK, :VTKGeometryBasicsExt) !== nothing
    @test Base.get_extension(VTK, :VTKMakieExt) !== nothing

    # Try in a fresh process - without extensions, I should get exceptions
    cmd = `$(Base.julia_cmd()) --project=$(dirname(@__DIR__)) -e '
        using VTK 
        @assert Base.get_extension(VTK, :VTKGeometryBasicsExt) === nothing 
        @assert Base.get_extension(VTK, :VTKMakieExt) === nothing 
        try 
            VTK.gb_points(nothing)
            error("expected an ArgumentError")
        catch e 
            @assert e isa ArgumentError 
        end 
        '`
    @test success(run(cmd))
end
