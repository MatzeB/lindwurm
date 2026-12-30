; A pipeline test from LLVM IR. MIR captures start after strength reduction.
target triple = "aarch64-unknown-linux-gnu"

@bias = external global [4 x i32]

define void @nodes(ptr %base) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %p = getelementptr inbounds [3 x i64], ptr %base, i64 %i, i64 1
  store i64 0, ptr %p
  %next = add nuw nsw i64 %i, 1
  %end = icmp eq i64 %next, 100
  br i1 %end, label %exit, label %loop
exit:
  ret void
}

define i32 @column(ptr %a, ptr %b) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %p = getelementptr inbounds i32, ptr %a, i64 %i
  %q = getelementptr inbounds i32, ptr %b, i64 %i
  %x = load i32, ptr %p
  %y = load i32, ptr %q
  %z = add i32 %x, %y
  %next = add nuw nsw i64 %i, 1
  %end = icmp eq i32 %z, 0
  br i1 %end, label %exit, label %loop
exit:
  %r = trunc i64 %i to i32
  ret i32 %r
}

define void @repeat(i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  store volatile i32 1, ptr getelementptr ([4 x i32], ptr @bias, i64 0, i64 1)
  %next = add nuw i32 %i, 1
  %end = icmp eq i32 %next, %n
  br i1 %end, label %exit, label %loop
exit:
  ret void
}
