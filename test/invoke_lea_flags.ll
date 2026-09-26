; `icmp eq %sum, 0` reuses the flags of the `add` that computes %sum, which
; instruction selection had first selected to a LEA. Converting the LEA to an
; `add` has to update the value map too: uses of %sum selected later must find
; the `add`, not the LEA that no longer exists.

define i64 @lea_flags(i64 %n, ptr %p) personality ptr null {
entry:
  br label %loop

loop:
  %r = invoke ptr %p(i64 0)
          to label %latch unwind label %lpad

latch:
  %sum = add i64 %n, 1
  store i64 %sum, ptr %p, align 8
  br i1 false, label %exit, label %loop

lpad:
  %lp = landingpad { ptr, i32 }
          cleanup
  ret i64 0

exit:
  %zero = icmp eq i64 %sum, 0
  br i1 %zero, label %store, label %done

done:
  %v = phi i64 [ %sum, %exit ]
  %l = load ptr, ptr %p, align 8
  %c = call ptr %p(i64 0)
  ret i64 0

store:
  store i32 0, ptr %p, align 4
  %m = load ptr, ptr %p, align 8
  ret i64 0
}
