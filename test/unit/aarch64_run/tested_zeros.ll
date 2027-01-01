target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; A zero move into the register a CBZ or CBNZ proved zero: a pointer or
; null, a load or zero, a byte, a loop counter. A word argument, whose
; upper half is undefined, a word test before a doubleword join keep theirs.

define i64 @load_or_zero(i64 %a, i64 %b) {
entry:
  %p = inttoptr i64 %a to ptr
  %null = icmp eq ptr %p, null
  br i1 %null, label %join, label %load
load:
  %q = getelementptr i8, ptr %p, i64 8
  %v = load i64, ptr %q
  br label %join
join:
  %r = phi i64 [ 0, %entry ], [ %v, %load ]
  ret i64 %r
}

define i64 @pointer_or_null(i64 %a, i64 %b) {
entry:
  %p = inttoptr i64 %a to ptr
  %set = icmp ne ptr %p, null
  br i1 %set, label %next, label %join
next:
  %q = getelementptr i8, ptr %p, i64 16
  br label %join
join:
  %r = phi ptr [ null, %entry ], [ %q, %next ]
  %i = ptrtoint ptr %r to i64
  ret i64 %i
}

define i64 @word_or_zero(i64 %a, i64 %b) {
entry:
  %x = trunc i64 %a to i32
  %zero = icmp eq i32 %x, 0
  br i1 %zero, label %join, label %other
other:
  %y = mul i32 %x, 3
  br label %join
join:
  %r = phi i32 [ 0, %entry ], [ %y, %other ]
  %e = sext i32 %r to i64
  ret i64 %e
}

define i64 @narrow_test_wide_join(i64 %a, i64 %b) {
entry:
  %x = trunc i64 %a to i32
  %zero = icmp eq i32 %x, 0
  br i1 %zero, label %join, label %other
other:
  br label %join
join:
  %r = phi i64 [ 0, %entry ], [ %a, %other ]
  ret i64 %r
}

define i64 @byte_or_zero(i64 %a, i64 %b) {
entry:
  %x = trunc i64 %a to i8
  %zero = icmp eq i8 %x, 0
  br i1 %zero, label %join, label %other
other:
  %y = add i8 %x, 7
  br label %join
join:
  %r = phi i8 [ 0, %entry ], [ %y, %other ]
  %e = zext i8 %r to i64
  ret i64 %e
}

define i64 @loop_count(i64 %a, i64 %b) {
entry:
  %n = and i64 %a, 15
  br label %loop
loop:
  %i = phi i64 [ %n, %entry ], [ %j, %body ]
  %s = phi i64 [ %b, %entry ], [ %t, %body ]
  %done = icmp eq i64 %i, 0
  br i1 %done, label %exit, label %body
body:
  %t = add i64 %s, %i
  %j = sub i64 %i, 1
  br label %loop
exit:
  %r = phi i64 [ 0, %loop ]
  %u = add i64 %r, %s
  ret i64 %u
}
