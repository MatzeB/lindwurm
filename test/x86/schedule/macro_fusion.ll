target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; ks: the next-pointer load originally follows the floating select. It must
; stay after the diamond, allowing both fusion and in-place pointer advancement.
define float @list_sum(ptr %start, i64 %key, float %weight) #0 {
entry:
  %empty = icmp eq ptr %start, null
  br i1 %empty, label %exit, label %loop
loop:
  %p = phi ptr [ %start, %entry ], [ %next, %loop ]
  %sum = phi float [ 0.0, %entry ], [ %chosen, %loop ]
  %field = getelementptr i8, ptr %p, i64 8
  %value = load i64, ptr %field
  %matches = icmp eq i64 %value, %key
  %added = fadd float %sum, %weight
  %chosen = select i1 %matches, float %added, float %sum
  %next = load ptr, ptr %p
  %done = icmp eq ptr %next, null
  br i1 %done, label %exit, label %loop
exit:
  %result = phi float [ 0.0, %entry ], [ %chosen, %loop ]
  ret float %result
}

; drop3: a byte loaded for the next iteration must not split the old byte's
; TEST/Jcc pair. The old/new byte overlap is affordable in this small loop.
define i32 @byte_flags(ptr %start, i64 %count, i32 %initial) #0 {
entry:
  br label %loop
loop:
  %p = phi ptr [ %start, %entry ], [ %nextp, %latch ]
  %left = phi i64 [ %count, %entry ], [ %remaining, %latch ]
  %old = phi i32 [ %initial, %entry ], [ %new, %latch ]
  %sum = phi i32 [ 0, %entry ], [ %chosen, %latch ]
  %bit = and i32 %old, 1
  %set = icmp ne i32 %bit, 0
  %byte = load i8, ptr %p
  %new = zext i8 %byte to i32
  br i1 %set, label %yes, label %no
yes:
  %added = add i32 %sum, %new
  br label %latch
no:
  br label %latch
latch:
  %chosen = phi i32 [ %added, %yes ], [ %sum, %no ]
  %nextp = getelementptr i8, ptr %p, i64 1
  %remaining = add i64 %left, -1
  %done = icmp eq i64 %remaining, 0
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %chosen
}

attributes #0 = { "target-cpu"="x86-64" "target-features"="+macrofusion" }
