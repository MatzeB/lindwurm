target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Neighbours beyond a pair's reach, which a nearer base lets pair, with
; accesses off the old base between them; far_pairs_check.ll runs each
; against its llc copy.

define void @far_fields(ptr %p, i32 %a, i32 %b, i32 %c, i32 %d) {
  %p0 = getelementptr inbounds i8, ptr %p, i64 1000
  %p1 = getelementptr inbounds i8, ptr %p, i64 1004
  %p2 = getelementptr inbounds i8, ptr %p, i64 1008
  %p3 = getelementptr inbounds i8, ptr %p, i64 1012
  store i32 %a, ptr %p0, align 4
  store i32 %b, ptr %p1, align 4
  store i32 %c, ptr %p2, align 4
  store i32 %d, ptr %p3, align 4
  ret void
}

define i64 @one_far_pair(ptr %p) {
  %p0 = getelementptr inbounds i8, ptr %p, i64 2000
  %p1 = getelementptr inbounds i8, ptr %p, i64 2008
  %x = load i64, ptr %p0, align 8
  %y = load i64, ptr %p1, align 8
  %s = add i64 %x, %y
  ret i64 %s
}

define void @far_with_store_between(ptr %p, i64 %a, i64 %b, i64 %c, i64 %d) {
  %p0 = getelementptr inbounds i8, ptr %p, i64 2000
  %p1 = getelementptr inbounds i8, ptr %p, i64 2008
  %p2 = getelementptr inbounds i8, ptr %p, i64 2016
  %p3 = getelementptr inbounds i8, ptr %p, i64 2024
  %q = getelementptr inbounds i8, ptr %p, i64 2032
  store i64 %a, ptr %p0, align 8
  store i64 %c, ptr %p2, align 8
  store volatile i64 %d, ptr %q, align 8
  store i64 %b, ptr %p1, align 8
  store i64 %d, ptr %p3, align 8
  ret void
}

define i64 @far_mixed(ptr %p, ptr %q) {
  %a0 = getelementptr inbounds i8, ptr %p, i64 1600
  %a1 = getelementptr inbounds i8, ptr %p, i64 1608
  %b0 = getelementptr inbounds i8, ptr %p, i64 1616
  %b1 = getelementptr inbounds i8, ptr %p, i64 1624
  %c = getelementptr inbounds i8, ptr %p, i64 1612
  %x0 = load i64, ptr %a0, align 8
  store i32 77, ptr %c, align 4
  %x1 = load i64, ptr %a1, align 8
  %y0 = load i64, ptr %b0, align 8
  store i64 %x0, ptr %q, align 8
  %y1 = load i64, ptr %b1, align 8
  %s0 = add i64 %x1, %y0
  %s = add i64 %s0, %y1
  ret i64 %s
}
