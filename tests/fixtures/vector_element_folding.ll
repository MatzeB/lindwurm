@a = global i32 extractelement (<2 x i32> <i32 11, i32 22>, i129 add (i129 0, i129 1))
@b = global i32 extractelement (<2 x i32> insertelement (<2 x i32> poison, i32 add (i32 40, i32 2), i8 1), i64 1)
@v = global <2 x i32> insertelement (<2 x i32> <i32 1, i32 2>, i32 9, i129 0)
define <4 x i32> @f(<2 x i32> %a) {
entry:
  %r = shufflevector <2 x i32> %a, <2 x i32> poison, <4 x i32> insertelement (<4 x i32> zeroinitializer, i32 extractelement (<1 x i32> <i32 3>, i8 0), i64 1)
  ret <4 x i32> %r
}
