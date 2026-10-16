define <4 x i1> @vector_compare(<4 x i32> %a, <4 x i32> %b) {
entry:
  %less = icmp slt <4 x i32> %a, %b
  %picked = select <4 x i1> %less, <4 x i32> %a, <4 x i32> %b
  %again = icmp eq <4 x i32> %picked, %b
  ret <4 x i1> %again
}
define i1 @same_sign(i32 %a, i32 %b) {
entry:
  %less = icmp samesign ult i32 %a, %b
  ret i1 %less
}
