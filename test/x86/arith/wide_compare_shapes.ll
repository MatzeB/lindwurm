; Comparisons wider than 64 bits as `cmp` on the low limbs and `sbb` above,
; read by one condition: @pair composes its 128-bit operands of two loads's
; words each, as jemalloc's eset does, and compares them straight from
; memory; @slt makes a value of the signed condition, @sel a `cmov`; @wide
; chains four limbs; @constant subtracts immediates; @twice is read by a
; branch in another block and as a value, which takes a `setcc`.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i32 @pair(ptr %p, ptr %q) {
entry:
  %a.hi.p = getelementptr inbounds i8, ptr %p, i64 0
  %a.lo.p = getelementptr inbounds i8, ptr %p, i64 8
  %a.hi = load i64, ptr %a.hi.p
  %a.lo = load i64, ptr %a.lo.p
  %b.hi = load i64, ptr %q
  %b.lo.p = getelementptr inbounds i8, ptr %q, i64 8
  %b.lo = load i64, ptr %b.lo.p
  %1 = zext i64 %a.hi to i128
  %2 = shl nuw i128 %1, 64
  %3 = zext i64 %a.lo to i128
  %4 = or disjoint i128 %2, %3
  %5 = zext i64 %b.hi to i128
  %6 = shl nuw i128 %5, 64
  %7 = zext i64 %b.lo to i128
  %8 = or disjoint i128 %6, %7
  %c = icmp ult i128 %4, %8
  br i1 %c, label %yes, label %no
yes:
  ret i32 1
no:
  ret i32 2
}

define i1 @slt(i128 %a, i128 %b) {
  %c = icmp slt i128 %a, %b
  ret i1 %c
}

define i64 @sel(i128 %a, i128 %b, i64 %x, i64 %y) {
  %c = icmp uge i128 %a, %b
  %r = select i1 %c, i64 %x, i64 %y
  ret i64 %r
}

define i1 @wide(ptr %p, ptr %q) {
  %a = load i256, ptr %p
  %b = load i256, ptr %q
  %c = icmp sgt i256 %a, %b
  ret i1 %c
}

define i32 @constant(i128 %a) {
  %c = icmp ult i128 %a, 1000000
  br i1 %c, label %yes, label %no
yes:
  ret i32 1
no:
  ret i32 2
}

define i32 @twice(i128 %a, i128 %b, i32 %x) {
entry:
  %c = icmp sle i128 %a, %b
  %z = zext i1 %c to i32
  %t = icmp eq i32 %x, 0
  br i1 %t, label %other, label %done
other:
  br i1 %c, label %yes, label %done
yes:
  ret i32 %z
done:
  ret i32 9
}
