; The invoke's result lives across the calls of the loop behind it, so the
; allocator spills it. Its definition is the call that ends %entry, with
; nothing behind it; the store goes at the top of the block that splitting
; gives the edge to %loop, which has another predecessor.

define void @result_spill(ptr %f, ptr %g) personality ptr null {
entry:
  %r = invoke ptr %f(i64 0)
          to label %loop unwind label %lpad

loop:
  %c = call i1 %g()
  br i1 %c, label %exit, label %loop

lpad:
  %lp = landingpad { ptr, i32 }
          cleanup
  ret void

exit:
  call void %g(ptr %r)
  ret void
}
