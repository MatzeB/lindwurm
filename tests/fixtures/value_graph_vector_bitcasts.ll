@scalar = global i128 bitcast (<2 x i64> <i64 1, i64 2> to i128)
@vector = global <4 x i32> bitcast (i128 5 to <4 x i32>)
define i128 @regroup(<2 x i64> %bits) {
entry:
  %scalar = bitcast <2 x i64> %bits to i128
  %back = bitcast i128 %scalar to <4 x i32>
  %again = bitcast <4 x i32> %back to i128
  ret i128 %again
}
