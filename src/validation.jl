# validation.jl — shared validators for high-level constructors and filters.

function _coordinates3(value, label)
    values = try
        Tuple(value)
    catch
        throw(ArgumentError("$label must contain exactly three real coordinates"))
    end
    length(values) == 3 || throw(
        ArgumentError(
            "$label must contain exactly three coordinates, got $(length(values))"
        )
    )
    all(x -> x isa Real, values) ||
        throw(ArgumentError("$label coordinates must be real numbers"))
    return Float64.(values)
end

function _dimensions3(value)
    dims = Tuple(value)
    length(dims) == 3 || throw(ArgumentError("Dimensions must have three entries"))
    all(x -> x isa Integer && x >= 0, dims) || throw(ArgumentError("Dimensions must be non-negative integers"))
    return Int.(dims)
end

function _positive_finite(x, label)
    (x isa Real && isfinite(x) && x > 0) || throw(ArgumentError("$label must be positive and finite, got $(repr(x))"))
    return x
end

function _nonnegative_finite(x, label)
    return (x isa Real && isfinite(x) && x >= 0) || throw(ArgumentError("$label must be non-negative and finite, got $(repr(x))"))
end

_as_symbol(value) = value isa Symbol ? value : Symbol(lowercase(string(value)))
