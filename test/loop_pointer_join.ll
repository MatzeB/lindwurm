; The increment is needed both as a pointer value and by a cold load. Keep
; that load based on the increment, and read the old pointer before defining
; its replacement. The replacement reaches the loop header through a join.
target triple = "x86_64-unknown-linux-gnu"

define ptr @loop_pointer_join(ptr %start, ptr %out) {
entry:
  br label %loop
loop:
  %p = phi ptr [ %start, %entry ], [ %joined, %join ]
  %ch = load i8, ptr %p
  %next = getelementptr i8, ptr %p, i64 1
  %cold = icmp ugt i8 %ch, -65
  br i1 %cold, label %decode, label %join
decode:
  store volatile ptr %next, ptr %out
  %continuation = load i8, ptr %next
  %extra = zext i8 %continuation to i64
  %decoded = getelementptr i8, ptr %next, i64 %extra
  br label %join
join:
  %joined = phi ptr [ %next, %loop ], [ %decoded, %decode ]
  store volatile ptr %joined, ptr %out
  %done = icmp eq i8 %ch, 0
  br i1 %done, label %exit, label %loop
exit:
  ret ptr %joined
}
