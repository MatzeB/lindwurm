target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i64 @search_unsigned(ptr %p, i64 %needle) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %addr = getelementptr i64, ptr %p, i64 %i
  %v = load volatile i64, ptr %addr, align 8
  %next = add i64 %i, 1
  %less = icmp ult i64 %v, %needle
  br i1 %less, label %loop, label %done
done:
  %eq = icmp eq i64 %v, %needle
  %result = select i1 %eq, i64 %i, i64 -1
  ret i64 %result
}

define i64 @search_signed(ptr %p, i64 %needle) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %addr = getelementptr i64, ptr %p, i64 %i
  %v = load volatile i64, ptr %addr, align 8
  %next = add i64 %i, 1
  %less = icmp slt i64 %v, %needle
  br i1 %less, label %loop, label %done
done:
  %eq = icmp eq i64 %v, %needle
  %result = select i1 %eq, i64 %i, i64 -1
  ret i64 %result
}
