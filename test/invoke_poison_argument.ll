; The `poison` argument and the operands on the edge to the landing pad are
; the one IMPLICIT_DEF of their register class. The call reads it in rdx on
; every iteration of the loop; the edge to the landing pad has to go on
; passing the IMPLICIT_DEF itself, whose operands only say that the unwinder
; sets rax and rdx. (It used to be carried around the loop in rdx, and the
; allocator then replaced those operands with the carried value.)

define void @poison_argument(ptr %f) personality ptr null {
entry:
  br label %loop

loop:
  invoke void %f(ptr null, ptr null, i32 poison)
          to label %loop unwind label %lpad

lpad:
  %lp = landingpad { ptr, i32 }
          cleanup
  ret void
}
