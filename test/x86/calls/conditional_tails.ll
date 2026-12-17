; Conditional tail jumps: a branch to a block that holds only a direct tail
; jump names the callee, and the block goes when nothing else leads to it.
; Every callee returns its number plus its argument (conditional_tails_check.ll).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @one(i64, ptr)
declare i64 @two(i64, ptr)
declare dso_local i64 @three(i64, ptr)
declare void @touch(i64, ptr)

; HHVM's dispatch: the address compared is an argument.
define i64 @dispatch(i64 %a, ptr %f) {
  %c1 = icmp eq ptr %f, @one
  br i1 %c1, label %t1, label %n1, !prof !0
t1:
  %r1 = musttail call i64 @one(i64 %a, ptr %f)
  ret i64 %r1
n1:
  %c2 = icmp eq ptr %f, @two
  br i1 %c2, label %t2, label %n2, !prof !1
t2:
  %r2 = musttail call i64 @two(i64 %a, ptr %f)
  ret i64 %r2
n2:
  %r3 = musttail call i64 %f(i64 %a, ptr %f)
  ret i64 %r3
}

; Tail jumps on both sides.
define i64 @both(i64 %a, ptr %f) {
  %c = icmp slt i64 %a, 0
  br i1 %c, label %t, label %e
t:
  %r1 = tail call i64 @one(i64 %a, ptr %f)
  ret i64 %r1
e:
  %r2 = tail call i64 @three(i64 %a, ptr %f)
  ret i64 %r2
}

; Two branches to one tail jump.
define i64 @shared(i64 %a, ptr %f) {
  %c = icmp eq i64 %a, 10
  br i1 %c, label %t, label %n
n:
  %x = load i64, ptr %f
  %d = icmp eq i64 %x, 7
  br i1 %d, label %t, label %e
t:
  %r = tail call i64 @three(i64 %a, ptr %f)
  ret i64 %r
e:
  ret i64 -1
}

; Optimized for size two short branches and one jump are shorter.
define i64 @shared_size(i64 %a, ptr %f) optsize {
  %c = icmp eq i64 %a, 10
  br i1 %c, label %t, label %n
n:
  %x = load i64, ptr %f
  %d = icmp eq i64 %x, 7
  br i1 %d, label %t, label %e
t:
  %r = tail call i64 @three(i64 %a, ptr %f)
  ret i64 %r
e:
  ret i64 -1
}

; Two flags to test: unequal or unordered, and equal and ordered.
define i64 @unequal(i64 %a, ptr %f, double %x, double %y) {
  %c = fcmp une double %x, %y
  br i1 %c, label %t, label %e
t:
  %r = tail call i64 @three(i64 %a, ptr %f)
  ret i64 %r
e:
  ret i64 -1
}

define i64 @equal(i64 %a, ptr %f, double %x, double %y) {
  %c = fcmp oeq double %x, %y
  br i1 %c, label %t, label %e, !prof !1
t:
  %r = tail call i64 @three(i64 %a, ptr %f)
  ret i64 %r
e:
  ret i64 -1
}

; The way out in front of the frame names the callee. The other one first
; takes the frame down.
define i64 @framed(i64 %a, ptr %f) {
  %c = icmp eq ptr %f, null
  br i1 %c, label %t, label %n
t:
  %r1 = tail call i64 @one(i64 %a, ptr %f)
  ret i64 %r1
n:
  call void @touch(i64 %a, ptr %f)
  %x = load i64, ptr %f
  %d = icmp eq i64 %x, 7
  br i1 %d, label %u, label %e
u:
  %r2 = tail call i64 @two(i64 %a, ptr %f)
  ret i64 %r2
e:
  ret i64 %x
}

; The jump table needs the block, the branch does not.
define i64 @table(i64 %a, ptr %f, i32 %s) {
  %c = icmp eq ptr %f, null
  br i1 %c, label %t, label %n
n:
  switch i32 %s, label %d [
    i32 0, label %t
    i32 1, label %v1
    i32 2, label %v2
    i32 3, label %v3
    i32 4, label %v4
    i32 5, label %v5
  ]
t:
  %r = tail call i64 @three(i64 %a, ptr %f)
  ret i64 %r
v1:
  %x1 = mul i64 %a, 3
  ret i64 %x1
v2:
  %x2 = xor i64 %a, 85
  ret i64 %x2
v3:
  %x3 = load i64, ptr %f
  ret i64 %x3
v4:
  %x4 = lshr i64 %a, 1
  ret i64 %x4
v5:
  %x5 = sub i64 0, %a
  ret i64 %x5
d:
  ret i64 -1
}

; Registers are zeroed in front of the jump.
define i64 @zeroed(i64 %a, ptr %f) "zero-call-used-regs"="used-gpr" {
  %x = load i64, ptr %f
  %q = getelementptr i64, ptr %f, i64 1
  %z = load volatile i64, ptr %q
  %c = icmp eq i64 %x, 7
  br i1 %c, label %t, label %e
t:
  %r = tail call i64 @three(i64 %a, ptr %f)
  ret i64 %r
e:
  %y = mul i64 %x, %z
  %w = add i64 %y, %z
  %v = add i64 %w, %a
  ret i64 %v
}

; Out of a loop.
define i64 @leave_loop(i64 %a, ptr %f) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %latch ]
  %p = getelementptr i64, ptr %f, i64 %i
  %x = load i64, ptr %p
  %c = icmp eq i64 %x, %a
  br i1 %c, label %t, label %latch
latch:
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 4
  br i1 %more, label %loop, label %e
t:
  %r = tail call i64 @three(i64 %a, ptr %f)
  ret i64 %r
e:
  ret i64 -1
}

!0 = !{!"branch_weights", i32 3, i32 2}
!1 = !{!"branch_weights", i32 1, i32 9}
