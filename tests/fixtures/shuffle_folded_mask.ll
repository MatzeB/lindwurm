@g = global <4 x i32> shufflevector (<2 x i32> <i32 10, i32 20>, <2 x i32> poison, <4 x i32> <i32 add (i32 0, i32 1), i32 sub (i32 3, i32 0), i32 add (i32 undef, i32 1), i32 trunc (i64 poison to i32)>)
define <4 x i32> @fixed(<2 x i32> %a) {
entry:
  %r = shufflevector <2 x i32> %a, <2 x i32> poison, <4 x i32> <i32 add (i32 0, i32 1), i32 sub (i32 3, i32 0), i32 add (i32 undef, i32 1), i32 trunc (i64 poison to i32)>
  ret <4 x i32> %r
}
define <vscale x 4 x i32> @scalable(<vscale x 2 x i32> %a) {
entry:
  %r = shufflevector <vscale x 2 x i32> %a, <vscale x 2 x i32> poison, <vscale x 4 x i32> splat (i32 sub (i32 1, i32 1))
  ret <vscale x 4 x i32> %r
}
