using Test
using VTK

@testset "ImageData construction" begin
    default_image = VTK.ImageData((2, 3, 4))

    @test VTK.npoints(default_image) == 24
    @test VTK.origin(default_image) == (0.0, 0.0, 0.0)
    @test VTK.spacing(default_image) == (1.0, 1.0, 1.0)
    @test VTK.direction(default_image) == Float64[
        1 0 0
        0 1 0
        0 0 1
    ]

    input_direction = [
        1.0 2.0 3.0
        0.0 4.0 5.0
        0.0 0.0 6.0
    ]
    expected_direction = copy(input_direction)
    image = VTK.ImageData(
        [2, 3, 4];
        origin = (1.0, -2.0, 0.5),
        spacing = (0.5, 0.25, 2.0),
        direction = input_direction,
    )

    @test VTK.npoints(image) == 24
    @test VTK.origin(image) == (1.0, -2.0, 0.5)
    @test VTK.spacing(image) == (0.5, 0.25, 2.0)
    @test VTK.direction(image) == expected_direction

    input_direction[1, 2] = 99.0
    @test VTK.direction(image) == expected_direction
end

@testset "ImageData construction validation" begin
    @test_throws ArgumentError VTK.ImageData((2, 3))
    @test_throws ArgumentError VTK.ImageData((2, 3, -4))
    @test_throws ArgumentError VTK.ImageData((2, 3, 4.5))
    @test_throws ArgumentError VTK.ImageData((2, 3, 4); origin = (0, 0))
    @test_throws ArgumentError VTK.ImageData((2, 3, 4); spacing = (1, 1, "1"))
    @test_throws ArgumentError VTK.ImageData((2, 3, 4); direction = ones(2, 3))
    @test_throws ArgumentError VTK.ImageData((2, 3, 4); direction = fill(NaN, 3, 3))
end

@testset "RectilinearGrid construction" begin
    x = Float32[0.0, 1.0, 3.0]
    y = Float64[-1.0, 1.0]
    z = Float32[0.0, 0.5]
    expected_x, expected_y, expected_z = copy(x), copy(y), copy(z)

    grid = VTK.RectilinearGrid(x, y, z)

    @test VTK.npoints(grid) == 12
    x_array = VTK.zero_copy_matrix(VTK.GetXCoordinates(grid))
    y_array = VTK.zero_copy_matrix(VTK.GetYCoordinates(grid))
    z_array = VTK.zero_copy_matrix(VTK.GetZCoordinates(grid))
    @test eltype(x_array) == Float32
    @test eltype(y_array) == Float64
    @test eltype(z_array) == Float32
    @test vec(x_array) == expected_x
    @test vec(y_array) == expected_y
    @test vec(z_array) == expected_z

    x[1] = 99.0
    y[1] = 99.0
    z[1] = 99.0
    @test vec(x_array) == expected_x
    @test vec(y_array) == expected_y
    @test vec(z_array) == expected_z

    @test_throws ArgumentError VTK.RectilinearGrid(zeros(2, 2), y, z)
    @test_throws ArgumentError VTK.RectilinearGrid(x, "not coordinates", z)
    @test_throws ArgumentError VTK.RectilinearGrid(x, y, z; storage = :adopt)
    @test_throws ArgumentError VTK.RectilinearGrid(x, y, z; storage = :unknown)
end

@testset "StructuredGrid construction" begin
    points = Float32[
        0 1 0 1 0 1 0 1
        0 0 1 1 0 0 1 1
        0 0 0 0 1 1 1 1
    ]
    expected_points = copy(points)
    grid = VTK.StructuredGrid(points, (2, 2, 2))

    @test VTK.npoints(grid) == 8
    @test VTK.dimensions(grid) == (2, 2, 2)
    @test VTK.extent(grid) == (0, 1, 0, 1, 0, 1)
    coordinates = VTK.coordinates(grid)
    @test eltype(coordinates) == Float32
    @test Array(coordinates) == expected_points

    points[1, 1] = 99.0
    @test Array(coordinates) == expected_points

    @test_throws DimensionMismatch VTK.StructuredGrid(zeros(3, 7), (2, 2, 2))
    @test_throws ArgumentError VTK.StructuredGrid(zeros(2, 8), (2, 2, 2))
    @test_throws ArgumentError VTK.StructuredGrid(zeros(3, 8), (2, 2))
    @test_throws ArgumentError VTK.StructuredGrid(points, (2, 2, 2); storage = :adopt)
    @test_throws ArgumentError VTK.StructuredGrid(points, (2, 2, 2); storage = :unknown)
end

function detached_structured_coordinates()
    points = reshape(Float64.(1:24), 3, 8)
    grid = VTK.StructuredGrid(points, (2, 2, 2))
    return VTK.coordinates(grid)
end

@testset "constructed coordinate ownership" begin
    coordinates = detached_structured_coordinates()
    GC.gc()

    @test Array(coordinates) == reshape(Float64.(1:24), 3, 8)
end
