define <4 x i32> @splat(i32 noundef %x) {
  %v = insertelement <4 x i32> poison, i32 %x, i32 0
  %a = shufflevector <4 x i32> %v, <4 x i32> poison, <4 x i32> zeroinitializer
  %b = shufflevector <4 x i32> %a, <4 x i32> undef, <4 x i32> <i32 1, i32 5, i32 poison, i32 2>
  ret <4 x i32> %b
}

define <4 x i32> @maybe_poison(i32 %x) {
  %v = insertelement <4 x i32> poison, i32 %x, i32 0
  %a = shufflevector <4 x i32> %v, <4 x i32> poison, <4 x i32> zeroinitializer
  %b = shufflevector <4 x i32> %a, <4 x i32> undef, <4 x i32> <i32 1, i32 5, i32 poison, i32 2>
  ret <4 x i32> %b
}
