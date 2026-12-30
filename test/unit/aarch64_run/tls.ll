target triple = "aarch64-linux-gnu"
@counter = thread_local global i64 7, align 64
@sum = thread_local global i64 0, align 32
@hidden = private thread_local global i64 11
@other = thread_local alias i64, ptr @counter
declare ptr @llvm.threadlocal.address.p0(ptr)

define i64 @walk(i64 %n, i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g) {
entry:
  br label %loop
loop:
  %i = phi i64 [ %n, %entry ], [ %next, %loop ]
  %x = call ptr @llvm.threadlocal.address.p0(ptr @counter)
  %y = call ptr @llvm.threadlocal.address.p0(ptr @sum)
  %val = load i64, ptr %x
  %total = load i64, ptr %y
  %new = add i64 %val, %i
  %acc = add i64 %new, %total
  store i64 %new, ptr @counter
  store i64 %acc, ptr @sum
  %next = sub i64 %i, 1
  %more = icmp ne i64 %next, 0
  br i1 %more, label %loop, label %out
out:
  %r1 = add i64 %acc, %a
  %r2 = add i64 %r1, %b
  %r3 = add i64 %r2, %c
  %r4 = add i64 %r3, %d
  %r5 = add i64 %r4, %e
  %r6 = add i64 %r5, %f
  %r7 = add i64 %r6, %g
  ret i64 %r7
}

define ptr @alias_addr() {
  ret ptr @other
}

define ptr @private_addr() {
  ret ptr @hidden
}
