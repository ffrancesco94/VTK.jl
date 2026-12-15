# Implementation of a persistent pipeline that is updated when input ports change.

mutable struct Pipeline{A}
    algorithm::A
    inputs::Vector{Any}
    progress_observer::Any
end

Pipeline(algorithm) = Pipeline(algorithm, Any[], nothing)
pipeline(algorithm) = Pipeline(algorithm)

function _port_number(port::Integer, count::Integer, kind::String)
    1 <= port <= count || throw(BoundsError(1:count, port))
    return Int(port - 1)
end

function set_input!(
        p::Pipeline,
        data::VTKSmartPointer{<:vtkDataObject};
        port::Integer = 1
    )
    native_port = _port_number(port, GetNumberOfInputPorts(p.algorithm), "input")
    SetInputDataObject(p.algorithm, native_port, data)
    push!(p.inputs, data)
    return p
end

function connect!(
        p::Pipeline,
        upstream::Pipeline;
        input_port::Integer = 1,
        output_port::Integer = 1,
        append::Bool = false
    )
    in_port = _port_number(input_port, GetNumberOfInputPorts(p.algorithm), "input")
    out_port = _port_number(output_port, noutputs(upstream), "output")
    native_output = GetOutputPort(upstream.algorithm, out_port)

    if append
        AddInputConnection(p.algorithm, in_port, native_output)
    else
        SetInputConnection(p.algorithm, in_port, native_output)
    end
    push!(p.inputs, upstream)
    return p
end
