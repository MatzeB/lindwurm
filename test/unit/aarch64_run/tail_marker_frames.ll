target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Functions with allocas whose calls marked `tail` jump: the callee's
; frame then covers the caller's area (tail_marker_frames_check.ll).

declare void @scribble(ptr, i64)
declare i64 @read_first(ptr)
declare void @llvm.lifetime.start.p0(ptr)
declare void @llvm.lifetime.end.p0(ptr)

; 2017 * %seed, through 512 bytes of its own frame.
define i64 @fill(i64 %seed) {
entry:
  %a = alloca [64 x i64], align 8
  br label %store
store:
  %i = phi i64 [ 0, %entry ], [ %i.next, %store ]
  %p = getelementptr i64, ptr %a, i64 %i
  %v = mul i64 %i, %seed
  store volatile i64 %v, ptr %p
  %i.next = add i64 %i, 1
  %stored = icmp eq i64 %i.next, 64
  br i1 %stored, label %sum, label %store
sum:
  %j = phi i64 [ 0, %store ], [ %j.next, %sum ]
  %s = phi i64 [ 0, %store ], [ %s.next, %sum ]
  %q = getelementptr i64, ptr %a, i64 %j
  %w = load volatile i64, ptr %q
  %s.next = add i64 %s, %w
  %j.next = add i64 %j, 1
  %summed = icmp eq i64 %j.next, 64
  br i1 %summed, label %out, label %sum
out:
  %r = add i64 %s.next, %seed
  ret i64 %r
}

define i64 @local(i64 %x) {
  %a = alloca [32 x i64], align 8
  call void @scribble(ptr %a, i64 32)
  %p = getelementptr i64, ptr %a, i64 5
  %v = load i64, ptr %p
  %y = add i64 %x, %v
  %r = tail call i64 @fill(i64 %y)
  ret i64 %r
}

define i64 @dynamic(i64 %x, i64 %n) {
  %a = alloca i64, i64 %n, align 8
  call void @scribble(ptr %a, i64 %n)
  %last = add i64 %n, -1
  %p = getelementptr i64, ptr %a, i64 %last
  %v = load i64, ptr %p
  %y = add i64 %x, %v
  %r = tail call i64 @fill(i64 %y)
  ret i64 %r
}

@aligned_low = global i64 -1

; The address's low bits, zero, go to @aligned_low.
define i64 @aligned(i64 %x) {
  %a = alloca [8 x i64], align 64
  call void @scribble(ptr %a, i64 8)
  %p = getelementptr i64, ptr %a, i64 7
  %v = load i64, ptr %p
  %address = ptrtoint ptr %a to i64
  %low = and i64 %address, 63
  store volatile i64 %low, ptr @aligned_low
  %y = add i64 %x, %v
  %r = tail call i64 @fill(i64 %y)
  ret i64 %r
}

; The marker is wrong here: the callee reads the alloca, so the call stays.
define i64 @kept(i64 %x) {
  %a = alloca i64, align 8
  store i64 %x, ptr %a
  %r = tail call i64 @read_first(ptr %a)
  ret i64 %r
}

; The lifetime end between the call and the return goes with the frame.
define i64 @ended(i64 %x) {
  %a = alloca [32 x i64], align 8
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @scribble(ptr %a, i64 32)
  %p = getelementptr i64, ptr %a, i64 9
  %v = load i64, ptr %p
  %y = add i64 %x, %v
  %r = tail call i64 @fill(i64 %y)
  call void @llvm.lifetime.end.p0(ptr %a)
  ret i64 %r
}

; This callee reads the alloca whose lifetime ends after it: a call.
define i64 @ended_kept(i64 %x) {
  %a = alloca i64, align 8
  call void @llvm.lifetime.start.p0(ptr %a)
  store i64 %x, ptr %a
  %r = tail call i64 @read_first(ptr %a)
  call void @llvm.lifetime.end.p0(ptr %a)
  ret i64 %r
}
