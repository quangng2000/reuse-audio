# Does tiling change the rows seen by offline inference?

The Apple offline model splits a convolution into tiles of up to 32 output rows
to limit temporary GPU memory. An output near the edge of a tile can still
need input from beyond that edge. A one-row error in the slice can silently
change the tensor shape or omit a kernel tap. The standard and optimized model
paths share this slicing code, so comparing their outputs alone can miss a
shared error. [Offline convolution](../apple/Sources/ReuseAudio/ModelConvolution.swift)

One of the dense-block configurations uses a three-tap time kernel, dilation 2
and stride 1. Take 97 input rows. Padding adds two rows on each side, giving
101 padded rows and 97 outputs. Outputs 64 through 95 use the input slice
`64..<100`. Output 96 needs rows 96, 98 and 100, so the final slice must be
`96..<101`. The input slices overlap while each output belongs to exactly
one tile. [Dense-block convolution](../apple/Sources/ReuseAudio/ModelLayers.swift)

## What the proof covers

The inputs are a padded time dimension `N`, an effective kernel width `R`,
and a stride `S`. The premises are `1 ≤ R ≤ N` and `S ≥ 1`. All three are
64-bit Swift integers. The planner proves that `C = 1 + floor((N - R) / S)`
is the exact output count. The receptive field for row `C - 1` fits, and the
one for row `C` would run past the input. [Verified Swift source](../apple/Sources/ReuseAudio/ConvolutionTile.swift)

- **Progress.** Starting at any output row `a` with `0 ≤ a < C`, the next tile
  ends at `b = min(a + 32, C)` in mathematical notation. The Swift arithmetic
  also works when `a` is near `Int.max`.
- **Input bounds.** The slice begins at `a × S` and ends just after the last
  receptive field at `(b - 1) × S + R`. Both endpoints lie in `0...N`.
- **Row correspondence.** Local output row `i` starts at input offset `i × S`
  within the tile. Its absolute start is `(a + i) × S`, precisely where the
  untiled convolution would start. Its full receptive field fits in the slice.
- **Whole traversal.** A Dafny harness calls the translated Swift planner in
  a loop, starting at zero and advancing to each tile's exclusive output end,
  just as the inference loop does. For an arbitrary target row it proves one
  visit inside `0..<C` and zero visits outside that range. The number of rows
  remaining strictly decreases, which proves termination. [Traversal proof](../apple/Verification/ConvolutionTiles/Partition.dfy)

## Evidence from this run

Dafny verified the contracts generated from Swift and the traversal proof.
Its audit reported zero findings across the two files. As a negative control,
the runner asked Dafny to prove that the last tile in the 97-output example
could end at or before 100. Dafny rejected that postcondition. The exclusive
end is 101. Shortening the returned input slice by one row in a temporary copy
also produced two failed postconditions, and the native reference check failed.

The native Swift check independently enumerated the kernel taps of an untiled
convolution and compared their order and absolute indices with the production
planner's slices. It matched 191,837 output windows in 7,715 small geometries
and checked five more cases at `Int.max`. These boundary cases exercise Swift
integer arithmetic. [Native reference check](../apple/Verification/ConvolutionTiles/NativeCheck.swift)

The complete Apple offline Swift target, including the changed MLX call site,
typechecked for the arm64 iOS Simulator with Xcode 16.4, Swift 6.1.2 and the
package's pinned MLX Swift 0.29.1. GPU inference was outside this run.

## Where verification stops

The [pain-point report](PAINPOINT.md) records the arithmetic hints this proof
needed and the parts of the MLX caller that still need review when it changes.

LemmaSwift translates the integer methods and stored fields of the planner.
The original arithmetic was inside a method that slices an `MLXArray`, so this
branch moves it into an internal value type. The shipping loop passes its
returned endpoints directly to the MLX subscript. This keeps one implementation
of the arithmetic for inference and verification.

One practical obstacle was the combination of division and multiplication by
a variable stride. Expressing the quotient and remainder bounds gave Dafny
intermediate facts it could check under Swift's overflow rules.

The proof starts after MLX supplies the dimensions and Swift computes
`R = (kernelRows - 1) × dilation + 1`. Their validity is a caller premise.
The proof covers time-axis indexing. MLX execution, padding values, FP32
accumulation, and enhanced-audio quality need separate evidence.

## Reproduce the study

The baseline is [reuse-audio at 1dafc11](https://github.com/quangng2000/reuse-audio/tree/1dafc11fc057d0453300a5d8863ec558e1d6387b).
The unchanged tile study also passed on [LemmaSwift’s brownfield-ios branch at 40046d8](https://github.com/midspiral/LemmaSwift/tree/40046d877f0357615e356dfcc13d4670429c19bc).
From this case-study checkout on macOS, use the verifier’s installer to select the
same Dafny 4.11.0 and Z3 4.14.1 pair. The check builds its generated Dafny
file and native executable in a temporary directory.

```sh
verifier_dir=$(mktemp -d)
git clone https://github.com/midspiral/LemmaSwift.git "$verifier_dir"
git -C "$verifier_dir" checkout --detach 40046d877f0357615e356dfcc13d4670429c19bc
swift build --package-path "$verifier_dir/tools" --product lemmaswift
sh "$verifier_dir/scripts/install-dafny.sh" "$verifier_dir/dafny-tools"
export LEMMASWIFT_DAFNY="$verifier_dir/dafny-tools/bin/dafny"
LEMMASWIFT="$(swift build --package-path "$verifier_dir/tools" --show-bin-path)/lemmaswift" \
  bash apple/Verification/ConvolutionTiles/check.sh
```
