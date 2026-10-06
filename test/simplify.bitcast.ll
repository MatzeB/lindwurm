; Bitcast simplification: constant folding, identity and cancellation.

define i32 @constant() {
  %r = bitcast float 1.0 to i32
  ret i32 %r
}

define i32 @vector_constant() {
  %r = bitcast <2 x i16> <i16 1, i16 2> to i32
  ret i32 %r
}

define i32 @identity(i32 %x) {
  %r = bitcast i32 %x to i32
  ret i32 %r
}

define i64 @pair(i64 %x) {
  %v = bitcast i64 %x to <2 x float>
  %r = bitcast <2 x float> %v to i64
  ret i64 %r
}

define float @kept(i32 %x) {
  %r = bitcast i32 %x to float
  ret float %r
}
