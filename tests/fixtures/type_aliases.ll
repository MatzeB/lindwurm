%I = type i32
%F = type float
%V = type <2 x %F>
%A = type [2 x %I]
%S = type { %I, %V }
%P = type ptr
@g = global %A [%I 1, i32 2]
@s = global %S { %I 3, %V <float 1.0, %F 2.0> }
@cast = global %I ptrtoint (%P @g to %I)
@sum = global %I add (%I 1, i32 2)
@cmp = global i1 icmp eq (%I 1, i32 2)
@vec = global %V splat (%F 1.0)
@gep = global %P getelementptr (%A, ptr @g, i64 0, i32 1)
declare %V @callee(%V)
define %V @f(%V %v, %I %i) {
entry:
  %x = fadd %V %v, <float 1.0, float 2.0>
  %y = call %V @callee(%V %x)
  %z = insertelement %V %y, %F 3.0, %I %i
  ret %V %z
}
!0 = !{%I 7, %A [%I 1, i32 2], %S {i32 3, %V zeroinitializer}}
