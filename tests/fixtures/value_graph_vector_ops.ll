define i32 @vector(<4 x i32> %a, <4 x i32> %b, i32 %index, i32 %value) {
entry:
  %first = extractelement <4 x i32> %a, i32 %index
  %inserted = insertelement <4 x i32> %a, i32 %value, i32 1
  %shuffled = shufflevector <4 x i32> %inserted, <4 x i32> %b, <2 x i32> <i32 0, i32 5>
  %second = extractelement <2 x i32> %shuffled, i32 1
  ret i32 %second
}
