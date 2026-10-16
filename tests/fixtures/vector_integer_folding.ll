@wrap = global <4 x i8> add (<4 x i8> <i8 127, i8 -1, i8 undef, i8 poison>, <4 x i8> <i8 1, i8 1, i8 3, i8 0>)
@cast = global <4 x i32> trunc (<4 x i129> <i129 4294967297, i129 4294967295, i129 undef, i129 poison> to <4 x i32>)
@packed = global <4 x i32> bitcast (<2 x i64> <i64 1, i64 2> to <4 x i32>)
define <4 x i32> @fixed(<2 x i32> %a) {
entry:
  %r = shufflevector <2 x i32> %a, <2 x i32> poison, <4 x i32> add (<4 x i32> <i32 0, i32 1, i32 undef, i32 poison>, <4 x i32> <i32 0, i32 1, i32 0, i32 0>)
  ret <4 x i32> %r
}
define <vscale x 4 x i32> @sv(<vscale x 2 x i32> %a) {
entry:
  %r = shufflevector <vscale x 2 x i32> %a, <vscale x 2 x i32> poison, <vscale x 4 x i32> sub (<vscale x 4 x i32> splat (i32 5), <vscale x 4 x i32> splat (i32 5))
  ret <vscale x 4 x i32> %r
}
