define float @fast_math_cast_select(i32 %i, float %a, double %b, i1 %choose) {
entry:
  %float = sitofp nnan i32 %i to float
  %unsigned = uitofp ninf nneg i32 %i to float
  %wide = fpext nsz float %float to double
  %narrow = fptrunc fast double %b to float
  %integer = fptosi float %narrow to i32
  %selected = select nnan i1 %choose, float %a, float %unsigned
  ret float %selected
}
