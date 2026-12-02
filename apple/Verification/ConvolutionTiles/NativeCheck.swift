// SPDX-License-Identifier: OpenMDW-1.1
@main
struct NativeCheck {
    struct Kernel {
        let taps: Int
        let dilation: Int
        var receptive: Int { 1 + (taps - 1) * dilation }

        // Enumerate the rows a convolution actually reads; no tile-planner formulas.
        func windows(in rows: Range<Int>, stride: Int) -> [[Int]] {
            var windows = [[Int]]()
            var first = rows.lowerBound
            while first + receptive <= rows.upperBound {
                windows.append((0..<taps).map { first + $0 * dilation })
                first += stride
            }
            return windows
        }
    }

    static func check(rows: Int, kernel: Kernel, stride: Int) {
        let whole = kernel.windows(in: 0..<rows, stride: stride)
        let count = ConvolutionTile.outputCount(inputRows: rows, receptive: kernel.receptive, stride: stride)
        let shape = "rows=\(rows), taps=\(kernel.taps), dilation=\(kernel.dilation), stride=\(stride)"
        precondition(count == whole.count, "Wrong output count for \(shape)")
        var start = 0
        while start < count {
            let tile = ConvolutionTile.next(outputStart: start, outputCount: count, inputRows: rows,
                                            receptive: kernel.receptive, stride: stride)
            let end = min(start + 32, count)
            let expected = whole[start..<end]
            precondition(tile.outputEnd == end, "Wrong tile length at output \(start), \(shape)")
            precondition(tile.inputStart == expected.first!.first! && tile.inputEnd == expected.last!.last! + 1,
                         "Wrong halo at output \(start), \(shape)")
            let actual = kernel.windows(in: tile.inputStart..<tile.inputEnd, stride: stride)
            precondition(actual.elementsEqual(expected), "Changed receptive fields at output \(start), \(shape)")
            start = tile.outputEnd
        }
    }

    // Fixed expectations avoid overflowing the small-shape enumeration near Int.max.
    static func checkLimit(receptive: Int, stride: Int, start: Int, expected: (Int, Int, Int, Int)) {
        let count = ConvolutionTile.outputCount(inputRows: .max, receptive: receptive, stride: stride)
        let tile = ConvolutionTile.next(outputStart: start, outputCount: count, inputRows: .max,
                                        receptive: receptive, stride: stride)
        precondition((count, tile.outputEnd, tile.inputStart, tile.inputEnd) == expected,
                     "Wrong Int.max geometry for receptive=\(receptive), stride=\(stride), start=\(start)")
    }

    static func main() {
        var shapes = 0
        for taps in [1, 2, 3, 5] {
            for dilation in [1, 2, 4, 8] {
                let kernel = Kernel(taps: taps, dilation: dilation)
                for rows in Array(1...100) + [128, 257, 640] where rows >= kernel.receptive {
                    for stride in [1, 2, 3, 4, 11] {
                        check(rows: rows, kernel: kernel, stride: stride)
                        shapes += 1
                    }
                }
            }
        }
        let m = Int.max
        checkLimit(receptive: 1, stride: 1, start: m - 33, expected: (m, m - 1, m - 33, m - 1))
        checkLimit(receptive: 1, stride: 1, start: m - 1, expected: (m, m, m - 1, m))
        checkLimit(receptive: m, stride: m, start: 0, expected: (1, 1, 0, m))
        checkLimit(receptive: 1, stride: m, start: 0, expected: (1, 1, 0, 1))
        checkLimit(receptive: 1, stride: m / 2, start: 0, expected: (3, 3, 0, m))
        print("Native convolution checks passed for \(shapes) small geometries and 5 Int.max cases.")
    }
}
