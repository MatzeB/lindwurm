target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls the functions of tail_marker_frames.ll, whose `tail` calls jump
; with allocas in the caller, also past a lifetime end, and reports a
; wrong result by name.

declare i32 @puts(ptr)
declare i64 @fill(i64)
declare i64 @local(i64)
declare i64 @dynamic(i64, i64)
declare i64 @aligned(i64)
declare i64 @kept(i64)
declare i64 @ended(i64)
declare i64 @ended_kept(i64)

@aligned_low = external global i64

@n_local = private constant [6 x i8] c"local\00"
@n_dynamic = private constant [8 x i8] c"dynamic\00"
@n_aligned = private constant [8 x i8] c"aligned\00"
@n_kept = private constant [5 x i8] c"kept\00"
@n_ended = private constant [6 x i8] c"ended\00"
@n_ended_kept = private constant [11 x i8] c"ended_kept\00"

; p[i] = 3 * i + 1
define void @scribble(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %q = getelementptr i64, ptr %p, i64 %i
  %t = mul i64 %i, 3
  %v = add i64 %t, 1
  store i64 %v, ptr %q
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %out, label %loop
out:
  ret void
}

; Uses the stack below its caller's frame before it reads %p.
define i64 @read_first(ptr %p) {
  %f = call i64 @fill(i64 3)
  %v = load i64, ptr %p
  ret i64 %v
}

define i32 @check(i64 %got, i64 %want, ptr %name) {
  %same = icmp eq i64 %got, %want
  br i1 %same, label %ok, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
ok:
  ret i32 0
}

define i32 @main() {
entry:
  br label %loop
loop:
  %x = phi i64 [ -5, %entry ], [ %x.next, %loop ]
  %bad = phi i32 [ 0, %entry ], [ %bad4, %loop ]
  %a1 = call i64 @local(i64 %x)
  %w1.0 = add i64 %x, 16
  %w1 = mul i64 %w1.0, 2017
  %c1 = call i32 @check(i64 %a1, i64 %w1, ptr @n_local)
  ; n = 9 + x mod 4 elements, the last 3 * (n - 1) + 1
  %m = and i64 %x, 3
  %n = add i64 %m, 9
  %a2 = call i64 @dynamic(i64 %x, i64 %n)
  %l = mul i64 %n, 3
  %v2 = add i64 %l, -2
  %w2.0 = add i64 %x, %v2
  %w2 = mul i64 %w2.0, 2017
  %c2 = call i32 @check(i64 %a2, i64 %w2, ptr @n_dynamic)
  %a3 = call i64 @aligned(i64 %x)
  %w3.0 = add i64 %x, 22
  %w3 = mul i64 %w3.0, 2017
  %c3.0 = call i32 @check(i64 %a3, i64 %w3, ptr @n_aligned)
  %low = load volatile i64, ptr @aligned_low
  %c3.1 = call i32 @check(i64 %low, i64 0, ptr @n_aligned)
  %c3 = add i32 %c3.0, %c3.1
  %a4 = call i64 @kept(i64 %x)
  %c4 = call i32 @check(i64 %a4, i64 %x, ptr @n_kept)
  %a5 = call i64 @ended(i64 %x)
  %w5.0 = add i64 %x, 28
  %w5 = mul i64 %w5.0, 2017
  %c5 = call i32 @check(i64 %a5, i64 %w5, ptr @n_ended)
  %a6 = call i64 @ended_kept(i64 %x)
  %c6 = call i32 @check(i64 %a6, i64 %x, ptr @n_ended_kept)
  %bad1 = add i32 %bad, %c1
  %bad2 = add i32 %bad1, %c2
  %bad3 = add i32 %bad2, %c3
  %bad4.0 = add i32 %bad3, %c4
  %bad4.1 = add i32 %bad4.0, %c5
  %bad4 = add i32 %bad4.1, %c6
  %x.next = add i64 %x, 3
  %again = icmp slt i64 %x.next, 20
  br i1 %again, label %loop, label %out
out:
  ret i32 %bad4
}
