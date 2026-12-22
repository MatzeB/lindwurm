; Blocks no path from the entry reaches, as LLVM IR allows them: the
; transfer removes them (mir/unreachable.py), with their edges into blocks
; that stay. unreachable_blocks_check.ll runs the functions.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i64 @twice(i64)
declare i32 @personality(...)

; A dead block feeds a phi of a live one.
define i64 @dead_phi_input(i64 %a, i64 %b) #0 {
entry:
  %x = call i64 @twice(i64 %a)
  br label %live
dead:
  %y = call i64 @twice(i64 %b)
  br label %live
live:
  %p = phi i64 [ %x, %entry ], [ %y, %dead ]
  %q = call i64 @twice(i64 %p)
  %r = add i64 %q, %b
  ret i64 %r
}

; A dead loop with calls that leaves into a live block.
define i64 @dead_loop(i64 %a, i64 %b) #0 {
entry:
  %x = call i64 @twice(i64 %a)
  %s = add i64 %x, %b
  br label %out
dead:
  %d = phi i64 [ %e, %dead2 ]
  %e0 = call i64 @twice(i64 %d)
  br label %dead2
dead2:
  %e = add i64 %e0, 1
  %c = icmp eq i64 %e, 0
  br i1 %c, label %dead, label %out
out:
  %r = phi i64 [ %s, %entry ], [ %e, %dead2 ]
  ret i64 %r
}

; A dead block whose address is taken, but that no indirectbr reaches: its
; label is still defined.
define ptr @dead_address(i64 %a) #0 {
entry:
  ret ptr blockaddress(@dead_address, %dead)
dead:
  ret ptr null
}

; A dead switch, invoke and callbr, each into live blocks.
define i64 @dead_terminators(i64 %a) #0 personality ptr @personality {
entry:
  %x = call i64 @twice(i64 %a)
  br label %join
dead_switch:
  switch i64 %a, label %join [ i64 1, label %dead_invoke
                               i64 2, label %dead_callbr ]
dead_invoke:
  %y = invoke i64 @twice(i64 %a) to label %join unwind label %pad
pad:
  %lp = landingpad { ptr, i32 } cleanup
  br label %join
dead_callbr:
  callbr void asm "jmp ${0:l}", "!i"() to label %join [label %join]
join:
  %p = phi i64 [ %x, %entry ], [ %a, %dead_switch ], [ %y, %dead_invoke ], [ 0, %pad ], [ 1, %dead_callbr ], [ 1, %dead_callbr ]
  ret i64 %p
}

; After allocation, a copy of the return goes into the entry through the
; jump-only block between them, which tail duplication then removes too.
define i64 @forwarded_return(i64 %a) #0 {
entry:
  br label %middle
middle:
  br label %done
done:
  ret i64 %a
}

attributes #0 = { nounwind "target-cpu"="haswell" "tune-cpu"="znver4" }
