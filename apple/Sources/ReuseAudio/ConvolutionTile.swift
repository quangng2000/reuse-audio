// Offline convolution geometry for the NVIDIA-NemotronLabs-RE-USE Apple adaptation.
// SPDX-License-Identifier: OpenMDW-1.1

/// Half-open time-axis bounds used to slice the padded input for one convolution tile.
struct ConvolutionTile {
    let outputEnd: Int
    let inputStart: Int
    let inputEnd: Int

    /// Counts the receptive fields that fit when the kernel advances by `stride` rows.
    //@ verify
    //@ requires 1 <= receptive && receptive <= inputRows && 1 <= stride
    //@ ensures 1 <= \result && \result <= inputRows
    //@ ensures (\result - 1) * stride + receptive <= inputRows
    //@ ensures \result == (inputRows - receptive) / stride + 1
    //@ ensures inputRows < \result * stride + receptive
    static func outputCount(inputRows: Int, receptive: Int, stride: Int) -> Int {
        let span = inputRows - receptive
        //@ assert 0 <= span
        let last = span / stride
        //@ assert 0 <= last
        //@ assert 0 <= span % stride && span % stride < stride
        //@ assert span == last * stride + span % stride
        //@ assert forall(a: int, forall(b: int, 0 <= a && 0 <= b ==> 0 <= a * b))
        //@ assert 0 <= last * (stride - 1)
        return last + 1
    }

    /// Maps up to 32 consecutive outputs to their exact input interval.
    //@ verify
    //@ requires receptive >= 1 && stride >= 1
    //@ requires 0 <= outputStart && outputStart < outputCount
    //@ requires (outputCount - 1) * stride + receptive <= inputRows
    //@ ensures outputStart < \result.outputEnd && \result.outputEnd <= outputCount
    //@ ensures \result.outputEnd - outputStart <= 32
    //@ ensures \result.outputEnd < outputCount ==> \result.outputEnd - outputStart == 32
    //@ ensures 0 <= \result.inputStart && \result.inputStart < \result.inputEnd && \result.inputEnd <= inputRows
    //@ ensures \result.inputStart == outputStart * stride
    //@ ensures \result.inputEnd == (\result.outputEnd - 1) * stride + receptive
    //@ ensures forall(i: int, 0 <= i && i < \result.outputEnd - outputStart ==> \result.inputStart + i * stride == (outputStart + i) * stride)
    //@ ensures forall(i: int, 0 <= i && i < \result.outputEnd - outputStart ==> 0 <= i * stride && i * stride + receptive <= \result.inputEnd - \result.inputStart)
    static func next(outputStart: Int, outputCount: Int, inputRows: Int,
                     receptive: Int, stride: Int) -> ConvolutionTile {
        let remaining = outputCount - outputStart
        let rows = remaining < 32 ? remaining : 32
        let end = outputStart + rows
        //@ assert forall(a: int, forall(b: int, forall(d: int, 0 <= d && a <= b ==> a * d <= b * d)))
        //@ assert 0 <= outputStart * stride
        //@ assert outputStart <= end - 1 && end - 1 <= outputCount - 1
        //@ assert outputStart * stride <= (end - 1) * stride
        //@ assert (end - 1) * stride <= (outputCount - 1) * stride
        return ConvolutionTile(outputEnd: end, inputStart: outputStart * stride,
                               inputEnd: (end - 1) * stride + receptive)
    }
}
