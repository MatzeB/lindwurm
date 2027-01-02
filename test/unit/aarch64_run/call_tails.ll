target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Blocks in loops whose ends call the same function share those ends: the
; arguments that differ come first, the others and the call once. Arms
; without a call keep their copies (@stores_in_loop), as does the loop body
; that runs most often (@hot_body). `note` hashes its arguments.

@text = external global [8 x i8]
@other = external global [8 x i8]
declare void @note(ptr, ptr, i64, i64, i64)

define i64 @errors_in_loop(i64 %a, i64 %b) {
entry:
  %n = and i64 %a, 15
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %latch ]
  %s = phi i64 [ 0, %entry ], [ %s1, %latch ]
  %m = mul i64 %i, %b
  %k = and i64 %m, 7
  switch i64 %k, label %latch [
    i64 1, label %e1
    i64 2, label %e2
    i64 3, label %e3
  ]
e1:
  call void @note(ptr @text, ptr @other, i64 21, i64 %i, i64 %b)
  br label %latch
e2:
  call void @note(ptr @text, ptr @other, i64 24, i64 %i, i64 %b)
  br label %latch
e3:
  call void @note(ptr @text, ptr @other, i64 26, i64 %i, i64 %b)
  br label %latch
latch:
  %s1 = add i64 %s, %k
  %i1 = add i64 %i, 1
  %c = icmp ult i64 %i1, %n
  br i1 %c, label %loop, label %out
out:
  ret i64 %s1
}

define i64 @varied_args(i64 %a, i64 %b) {
entry:
  %n = and i64 %a, 31
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %latch ]
  %x = xor i64 %i, %b
  %t = trunc i64 %x to i2
  switch i2 %t, label %latch [
    i2 1, label %e1
    i2 -2, label %e2
    i2 -1, label %e3
  ]
e1:
  %y1 = mul i64 %i, 3
  call void @note(ptr @text, ptr @other, i64 %y1, i64 %i, i64 %b)
  br label %latch
e2:
  call void @note(ptr @other, ptr @other, i64 7, i64 %i, i64 %b)
  br label %latch
e3:
  %y3 = add i64 %i, %a
  call void @note(ptr @text, ptr @other, i64 %y3, i64 %i, i64 %b)
  br label %latch
latch:
  %i1 = add i64 %i, 1
  %c = icmp ult i64 %i1, %n
  br i1 %c, label %loop, label %out
out:
  ret i64 %i1
}

define i64 @stores_in_loop(i64 %a, i64 %b) {
entry:
  %cell = alloca [4 x i64]
  store i64 0, ptr %cell
  %p1 = getelementptr i64, ptr %cell, i64 1
  store i64 0, ptr %p1
  %p2 = getelementptr i64, ptr %cell, i64 2
  store i64 1, ptr %p2
  %n = and i64 %a, 31
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %latch ]
  %x = xor i64 %i, %b
  %k = and i64 %x, 3
  switch i64 %k, label %latch [
    i64 1, label %e1
    i64 2, label %e2
  ]
e1:
  %v1 = load i64, ptr %cell
  %w1 = add i64 %v1, 11
  store i64 %w1, ptr %cell
  %u1 = load i64, ptr %p1
  %z1 = xor i64 %u1, %i
  store i64 %z1, ptr %p1
  %t1 = load i64, ptr %p2
  %m1 = mul i64 %t1, %z1
  %q1 = add i64 %m1, %b
  store i64 %q1, ptr %p2
  br label %latch
e2:
  %v2 = load i64, ptr %cell
  %w2 = add i64 %v2, 13
  store i64 %w2, ptr %cell
  %u2 = load i64, ptr %p1
  %z2 = xor i64 %u2, %i
  store i64 %z2, ptr %p1
  %t2 = load i64, ptr %p2
  %m2 = mul i64 %t2, %z2
  %q2 = add i64 %m2, %b
  store i64 %q2, ptr %p2
  br label %latch
latch:
  %i1 = add i64 %i, 1
  %c = icmp ult i64 %i1, %n
  br i1 %c, label %loop, label %out
out:
  %r0 = load i64, ptr %cell
  %r1 = load i64, ptr %p1
  %rt = load i64, ptr %p2
  %r3 = add i64 %r0, %r1
  %r = add i64 %r3, %rt
  ret i64 %r
}

define i64 @hot_body(i64 %a, i64 %b) {
entry:
  %n = and i64 %a, 63
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %latch ]
  %rare = icmp eq i64 %i, %b
  br i1 %rare, label %cold, label %body, !prof !0
cold:
  call void @note(ptr @text, ptr @other, i64 1, i64 %i, i64 %b)
  br label %latch
body:
  call void @note(ptr @text, ptr @other, i64 2, i64 %i, i64 %b)
  br label %latch
latch:
  %i1 = add i64 %i, 1
  %c = icmp ult i64 %i1, %n
  br i1 %c, label %loop, label %out
out:
  ret i64 %i1
}

define i64 @nested_calls(i64 %a, i64 %b) {
entry:
  %n = and i64 %a, 7
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i1, %outer_next ]
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j1, %inner_latch ]
  %x = add i64 %i, %j
  %k = and i64 %x, 3
  %c1 = icmp eq i64 %k, %b
  br i1 %c1, label %e1, label %inner_latch
e1:
  call void @note(ptr @text, ptr @other, i64 5, i64 %j, i64 %b)
  br label %inner_latch
inner_latch:
  %j1 = add i64 %j, 1
  %cj = icmp ult i64 %j1, %n
  br i1 %cj, label %inner, label %outer_latch
outer_latch:
  %c2 = icmp eq i64 %i, %b
  br i1 %c2, label %e2, label %outer_next
e2:
  call void @note(ptr @text, ptr @other, i64 6, i64 %i, i64 %b)
  br label %outer_next
outer_next:
  %i1 = add i64 %i, 1
  %ci = icmp ult i64 %i1, %n
  br i1 %ci, label %outer, label %out
out:
  ret i64 %i1
}

!0 = !{!"branch_weights", i32 1, i32 1000}
