define i32 @float_casts(i32 %i, float %f, double %d) {
entry:
  %as_float = uitofp nneg i32 %i to float
  %signed = sitofp i32 %i to double
  %widened = fpext float %f to double
  %narrowed = fptrunc double %d to float
  %unsigned = fptoui float %as_float to i32
  %integer = fptosi double %signed to i32
  %result = add i32 %unsigned, %integer
  ret i32 %result
}
define <2 x i32> @vector_float_casts(<2 x i32> %i, <2 x float> %f) {
entry:
  %floating = uitofp <2 x i32> %i to <2 x float>
  %integer = fptosi <2 x float> %f to <2 x i32>
  ret <2 x i32> %integer
}
