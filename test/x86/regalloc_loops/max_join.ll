; A carried maximum with a four-step chain. Stores between steps retain
; observable update order when the input arrays alias the output word.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @llvm.smax.i32(i32, i32)

define void @max_join(ptr %left, ptr %right, i64 %groups, i32 %initial, ptr %out) {
entry:
  %empty = icmp eq i64 %groups, 0
  br i1 %empty, label %done, label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %old = phi i32 [%initial, %entry], [%m3, %loop]
  %base = shl i64 %i, 2
  %a0p = getelementptr i32, ptr %left, i64 %base
  %b0p = getelementptr i32, ptr %right, i64 %base
  %a0 = load i32, ptr %a0p, align 4
  %b0 = load i32, ptr %b0p, align 4
  %c0 = add i32 %a0, %b0
  %m0 = call i32 @llvm.smax.i32(i32 %old, i32 %c0)
  store i32 %m0, ptr %out, align 4
  %i1 = add i64 %base, 1
  %a1p = getelementptr i32, ptr %left, i64 %i1
  %b1p = getelementptr i32, ptr %right, i64 %i1
  %a1 = load i32, ptr %a1p, align 4
  %b1 = load i32, ptr %b1p, align 4
  %c1 = add i32 %a1, %b1
  %m1 = call i32 @llvm.smax.i32(i32 %m0, i32 %c1)
  store i32 %m1, ptr %out, align 4
  %i2 = add i64 %base, 2
  %a2p = getelementptr i32, ptr %left, i64 %i2
  %b2p = getelementptr i32, ptr %right, i64 %i2
  %a2 = load i32, ptr %a2p, align 4
  %b2 = load i32, ptr %b2p, align 4
  %c2 = add i32 %a2, %b2
  %m2 = call i32 @llvm.smax.i32(i32 %m1, i32 %c2)
  store i32 %m2, ptr %out, align 4
  %i3 = add i64 %base, 3
  %a3p = getelementptr i32, ptr %left, i64 %i3
  %b3p = getelementptr i32, ptr %right, i64 %i3
  %a3 = load i32, ptr %a3p, align 4
  %b3 = load i32, ptr %b3p, align 4
  %c3 = add i32 %a3, %b3
  %m3 = call i32 @llvm.smax.i32(i32 %m2, i32 %c3)
  store i32 %m3, ptr %out, align 4
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %groups
  br i1 %more, label %loop, label %done
done:
  ret void
}

; The previous group maximum remains live after the new maximum is chosen.
define void @max_join_live(ptr %left, ptr %right, i64 %groups, i32 %initial, ptr %out, ptr %history) {
entry:
  %empty = icmp eq i64 %groups, 0
  br i1 %empty, label %done, label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %old = phi i32 [%initial, %entry], [%m3, %loop]
  %base = shl i64 %i, 2
  %a0p = getelementptr i32, ptr %left, i64 %base
  %b0p = getelementptr i32, ptr %right, i64 %base
  %a0 = load i32, ptr %a0p, align 4
  %b0 = load i32, ptr %b0p, align 4
  %c0 = add i32 %a0, %b0
  %m0 = call i32 @llvm.smax.i32(i32 %old, i32 %c0)
  store i32 %m0, ptr %out, align 4
  %i1 = add i64 %base, 1
  %a1p = getelementptr i32, ptr %left, i64 %i1
  %b1p = getelementptr i32, ptr %right, i64 %i1
  %a1 = load i32, ptr %a1p, align 4
  %b1 = load i32, ptr %b1p, align 4
  %c1 = add i32 %a1, %b1
  %m1 = call i32 @llvm.smax.i32(i32 %m0, i32 %c1)
  store i32 %m1, ptr %out, align 4
  %i2 = add i64 %base, 2
  %a2p = getelementptr i32, ptr %left, i64 %i2
  %b2p = getelementptr i32, ptr %right, i64 %i2
  %a2 = load i32, ptr %a2p, align 4
  %b2 = load i32, ptr %b2p, align 4
  %c2 = add i32 %a2, %b2
  %m2 = call i32 @llvm.smax.i32(i32 %m1, i32 %c2)
  store i32 %m2, ptr %out, align 4
  %i3 = add i64 %base, 3
  %a3p = getelementptr i32, ptr %left, i64 %i3
  %b3p = getelementptr i32, ptr %right, i64 %i3
  %a3 = load i32, ptr %a3p, align 4
  %b3 = load i32, ptr %b3p, align 4
  %c3 = add i32 %a3, %b3
  %m3 = call i32 @llvm.smax.i32(i32 %m2, i32 %c3)
  store i32 %m3, ptr %out, align 4
  store i32 %old, ptr %history, align 4
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %groups
  br i1 %more, label %loop, label %done
done:
  ret void
}
