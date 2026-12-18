# Implementation of a persistent pipeline that is updated when input ports change.

mutable struct Pipeline{A}
    algorithm::A
    inputs::Vector{Any}
    progress_observer::Any
end


function Pipeline(algorithm)
    observer = PipelineProgressObserver_new(algorithm)
    return Pipeline(algorithm, Any[], observer)
end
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
    native_output = GetOutputPort(_cp(vtkAlgorithm, upstream.algorithm), out_port)

    if append
        AddInputConnection(_cp(vtkAlgorithm, p.algorithm), in_port, native_output)
    else
        SetInputConnection(_cp(vtkAlgorithm, p.algorithm), in_port, native_output)
    end
    push!(p.inputs, upstream)
    return p
end

set_input!(
    p::Pipeline,
    upstream::Pipeline;
    port::Integer = 1,
    output_port::Integer = 1,
    append::Bool = false
) = connect!(
    p,
    upstream;
    input_port = port,
    output_port = output_port,
    append = append
)

noutputs(p::Pipeline) = Int(GetNumberOfOutputPorts(p.algorithm))

function output(p::Pipeline, port::Integer = 1; copy::Bool = false)
    native_port = _port_number(port, noutputs(p), "output")
    _drain_vtk_deletions_if_serial()
    result = try
        GetOutputOwned(p.algorithm, native_port)
    catch exception
        detail = strip(sprint(showerror, exception))
        throw(_vtk_output_error(p.algorithm, :GetOutput, nothing, detail))
    end
    result === nothing && throw(_vtk_output_error(p.algorithm, :GetOutput, nothing, "null output"))
    copy && (result = DeepCopyDataObject(result))
    return downcast(result)
end

outputs(p::Pipeline; copy::Bool = false) = map(i -> output(p, i; copy = copy), 1:noutputs(p))

progress(p::Pipeline) = p.progress_observer === nothing ? 0.0 : Float64(GetObservedProgress(p.progress_observer))

function cancel!(p::Pipeline)
    p.progress_observer === nothing && return p
    RequestPipelineCancellation(p.progress_observer)
    return p
end

struct VTKCancelledError <: Exception
    message::String
end

Base.showerror(io::IO, err::VTKCancelledError) = print(io, "VTK pipeline update cancelled: ", err.message)

function update!(p::Pipeline)
    observer = p.progress_observer
    if observer !== nothing
        ResetPipelineProgress(observer)
        AbortExecuteOff(p.algorithm)
    end

    update!(p.algorithm)

    aborted = GetAbortExecute(p.algorithm) != 0
    aborted && AbortExecuteOff(p.algorithm)
    aborted && throw(VTKCancelledError("Pipeline update was cancelled"))

    return p
end
