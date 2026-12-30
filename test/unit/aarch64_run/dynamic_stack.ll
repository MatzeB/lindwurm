target triple = "aarch64-unknown-linux-gnu"

declare ptr @llvm.stacksave.p0()
declare void @llvm.stackrestore.p0(ptr)
declare i64 @consume(ptr, ptr, i64, i64, i64, i64, i64, i64, i64)

; Restoring the stack must free each iteration's array, including padding.
; The ninth argument must be below both arrays, even in a large fixed frame.
define i64 @repeat(i64 %count, i32 %dirty) uwtable {
entry:
  %fixed = alloca [640 x i64], align 16
  %aligned = alloca i64, align 64
  store volatile i64 77, ptr %aligned
  %n = trunc i32 %dirty to i8
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %total, %loop ]
  %save = call ptr @llvm.stacksave.p0()
  store volatile i64 %i, ptr %fixed
  %array = alloca i64, i8 %n, align 32
  %last = getelementptr i64, ptr %array, i64 199
  store volatile i64 %i, ptr %last
  ; Keep enough values live to reach a distant spill through X16
  ; while the outgoing argument area is open.
  %x0 = load volatile i64, ptr %fixed
  %x1 = load volatile i64, ptr %fixed
  %x2 = load volatile i64, ptr %fixed
  %x3 = load volatile i64, ptr %fixed
  %x4 = load volatile i64, ptr %fixed
  %x5 = load volatile i64, ptr %fixed
  %x6 = load volatile i64, ptr %fixed
  %v = call i64 @consume(ptr %array, ptr %aligned, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 %i)
  %got = load volatile i64, ptr %last
  %z0 = add i64 %v, %got
  %z1 = add i64 %z0, %x0
  %z2 = add i64 %z1, %x1
  %z3 = add i64 %z2, %x2
  %z4 = add i64 %z3, %x3
  %z5 = add i64 %z4, %x4
  %z6 = add i64 %z5, %x5
  %z7 = add i64 %z6, %x6
  %total = add i64 %z7, %sum
  call void @llvm.stackrestore.p0(ptr %save)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %count
  br i1 %done, label %exit, label %loop
exit:
  store volatile i64 %total, ptr %fixed
  %result = load volatile i64, ptr %fixed
  ret i64 %result
}
