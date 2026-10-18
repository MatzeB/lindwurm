; Nearby offsets merge; signed32 spans can split otherwise identical address groups.
define void @offsets(ptr %base, i1 %again) {
entry:
  br label %loop
loop:
  %p = phi ptr [ %base, %entry ], [ %next, %loop ]
  %a = getelementptr i8, ptr %p, i64 -2147483648
  %la = load i8, ptr %a
  %b = getelementptr i8, ptr %p, i64 2147483647
  %lb = load i32, ptr %b, align 1
  %c = getelementptr i8, ptr %p, i64 7
  %lc = load i64, ptr %c, align 1
  %d = getelementptr i8, ptr %p, i64 -4
  %ld = load i16, ptr %d, align 1
  %e = getelementptr i8, ptr %p, i64 2147483648
  %le = load i8, ptr %e
  store ptr %c, ptr %c, align 1
  %next = getelementptr i8, ptr %p, i64 1
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
