; Result types that depend on the operands, and the two predicates only fcmp has.
define <4 x i1> @vector_compare(<4 x i32> %a, <4 x i32> %b, <4 x float> %f) {
  %less = icmp slt <4 x i32> %a, %b
  %ordered = fcmp ord <4 x float> %f, %f
  %both = and <4 x i1> %less, %ordered
  %picked = select <4 x i1> %both, <4 x i32> %a, <4 x i32> %b
  %again = icmp eq <4 x i32> %picked, %b
  ret <4 x i1> %again
}

define <2 x ptr> @vector_gep(ptr %p, <2 x ptr> %ps, <2 x i64> %is) {
  %from_indices = getelementptr i32, ptr %p, <2 x i64> %is
  %from_base = getelementptr i8, <2 x ptr> %from_indices, i64 1
  %both = getelementptr inbounds i16, <2 x ptr> %ps, <2 x i64> <i64 1, i64 2>
  %first = extractelement <2 x ptr> %both, i32 0
  %res = insertelement <2 x ptr> %from_base, ptr %first, i32 1
  ret <2 x ptr> %res
}

; Only the instruction takes a scalable element type.
define ptr @scalable_element(ptr %p) {
  %q = getelementptr <vscale x 2 x i32>, ptr %p, i64 1
  ret ptr %q
}

define i1 @fcmp_constants(float %f) {
  %always = fcmp true float %f, 1.0
  %never = fcmp false float %f, 1.0
  %unordered_less = fcmp ult float %f, 2.0
  %a = and i1 %always, %never
  %res = or i1 %a, %unordered_less
  ret i1 %res
}

; A label may look like a negative number; it is a name then, not a number.
define void @negative_label() {
  br label %-3

-3:
  br label %-N-

-N-:
  br label %"1st"

1st:
  ret void
}

@scalar = global i128 bitcast (<2 x i64> <i64 1, i64 2> to i128)
@vector = global <4 x i32> bitcast (i128 5 to <4 x i32>)
