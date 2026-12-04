target triple = "x86_64-unknown-linux-gnu"

declare i128 @llvm.vector.reduce.add.v4i128(<4 x i128>)

define i128 @accumulate(ptr %left, ptr %right, i64 %count) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %a = phi <4 x i128> [ zeroinitializer, %entry ], [ %a.next, %loop ]
  %b = phi <4 x i128> [ zeroinitializer, %entry ], [ %b.next, %loop ]
  %lp = getelementptr <4 x i64>, ptr %left, i64 %i
  %rp = getelementptr <4 x i64>, ptr %right, i64 %i
  %lv = load <4 x i64>, ptr %lp, align 8
  %rv = load <4 x i64>, ptr %rp, align 8
  %lw = zext <4 x i64> %lv to <4 x i128>
  %rw = zext <4 x i64> %rv to <4 x i128>
  %a.next = add <4 x i128> %a, %lw
  %b.next = add <4 x i128> %b, %rw
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %count
  br i1 %done, label %exit, label %loop

exit:
  %sum = add <4 x i128> %a.next, %b.next
  %reduced = call i128 @llvm.vector.reduce.add.v4i128(<4 x i128> %sum)
  ret i128 %reduced
}
