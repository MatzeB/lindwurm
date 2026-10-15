; A landing pad's phi takes the start of a loop's pointer from an invoke
; behind the loop (7zip's ThrowError), and strength reduction rewrites that
; phi operand. It expands the value in front of the invoke: the unwind edge
; stays unsplit, as a landing block must be the destination of its invokes.

declare ptr @make(i64)
declare void @throw(ptr)
declare i32 @__gxx_personality_v0(...)

define void @scan(i1 %c) personality ptr @__gxx_personality_v0 {
entry:
  %start = invoke ptr @make(i64 0)
          to label %pre unwind label %pad

pre:
  br label %loop

loop:
  %p = phi ptr [ %next, %loop ], [ %start, %pre ]
  %next = getelementptr i8, ptr %p, i64 4
  %v = load volatile i32, ptr %p, align 4
  br i1 %c, label %exit, label %loop

exit:
  invoke void @throw(ptr null)
          to label %dead unwind label %pad

dead:
  unreachable

pad:
  %owned = phi ptr [ null, %entry ], [ %start, %exit ]
  %lp = landingpad { ptr, i32 }
          cleanup
  store i32 0, ptr %owned, align 4
  ret void
}
