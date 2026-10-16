@r = global <4 x i32> shufflevector (<2 x i32> <i32 10, i32 20>, <2 x i32> <i32 30, i32 40>, <4 x i32> <i32 0, i32 3, i32 poison, i32 1>)
@all = global <2 x i32> shufflevector (<2 x i32> <i32 10, i32 20>, <2 x i32> zeroinitializer, <2 x i32> <i32 undef, i32 poison>)
@e = global i32 extractelement (<2 x i32> shufflevector (<2 x i32> <i32 10, i32 20>, <2 x i32> <i32 30, i32 40>, <2 x i32> <i32 2, i32 1>), i129 add (i129 0, i129 1))
define <4 x i32> @f(<2 x i32> %a) {
entry:
  %r = shufflevector <2 x i32> %a, <2 x i32> poison, <4 x i32> shufflevector (<2 x i32> <i32 0, i32 1>, <2 x i32> <i32 2, i32 3>, <4 x i32> <i32 0, i32 3, i32 1, i32 2>)
  ret <4 x i32> %r
}
define <vscale x 4 x i32> @sv(<vscale x 2 x i32> %a) {
entry:
  %r = shufflevector <vscale x 2 x i32> %a, <vscale x 2 x i32> poison, <vscale x 4 x i32> shufflevector (<vscale x 1 x i32> insertelement (<vscale x 1 x i32> poison, i32 0, i32 0), <vscale x 1 x i32> poison, <vscale x 4 x i32> zeroinitializer)
  ret <vscale x 4 x i32> %r
}
