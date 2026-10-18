; A join of field pointers can merge offsets instead of live addresses.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i64 @field_phi(ptr %base, i1 %choose) {
entry:
  %a = getelementptr i8, ptr %base, i64 48
  %b = getelementptr i8, ptr %base, i64 72
  br i1 %choose, label %left, label %right
left:
  br label %join
right:
  br label %join
join:
  %p = phi ptr [ %a, %left ], [ %b, %right ]
  %v = load i64, ptr %p, align 1
  ret i64 %v
}

define i64 @nested_field_phi(ptr %base, i1 %choose) {
entry:
  %a = getelementptr i8, ptr %base, i64 -8
  %b = getelementptr i8, ptr %base, i64 8
  br i1 %choose, label %left, label %right
left:
  br label %join
right:
  br label %join
join:
  %p = phi ptr [ %a, %left ], [ %b, %right ]
  %q = getelementptr i8, ptr %p, i64 8
  %v = load i64, ptr %q, align 1
  ret i64 %v
}

; The base dominates the loop; the choice of field does not carry a pointer.
define i64 @loop_fields(ptr %base, i64 %count) {
entry:
  %a = getelementptr i8, ptr %base, i64 48
  %b = getelementptr i8, ptr %base, i64 72
  br label %loop
loop:
  %p = phi ptr [ %a, %entry ], [ %b, %loop ]
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %total, %loop ]
  %v = load i64, ptr %p, align 1
  %total = add i64 %sum, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %count
  br i1 %more, label %loop, label %exit
exit:
  ret i64 %total
}

; Escaping joins and a third address register are intentionally unchanged.
define ptr @escaped_field_phi(ptr %base, i1 %choose) {
entry:
  %a = getelementptr i8, ptr %base, i64 48
  %b = getelementptr i8, ptr %base, i64 72
  br i1 %choose, label %left, label %right
left:
  br label %join
right:
  br label %join
join:
  %p = phi ptr [ %a, %left ], [ %b, %right ]
  ret ptr %p
}

define i64 @different_bases(ptr %a, ptr %b, i1 %choose) {
entry:
  %ap = getelementptr i8, ptr %a, i64 48
  %bp = getelementptr i8, ptr %b, i64 72
  br i1 %choose, label %left, label %right
left:
  br label %join
right:
  br label %join
join:
  %p = phi ptr [ %ap, %left ], [ %bp, %right ]
  %v = load i64, ptr %p, align 1
  ret i64 %v
}

define i64 @indexed_fields(ptr %base, i64 %index, i1 %choose) {
entry:
  %start = getelementptr i64, ptr %base, i64 %index
  %a = getelementptr i8, ptr %start, i64 48
  %b = getelementptr i8, ptr %start, i64 72
  br i1 %choose, label %left, label %right
left:
  br label %join
right:
  br label %join
join:
  %p = phi ptr [ %a, %left ], [ %b, %right ]
  %v = load i64, ptr %p, align 1
  ret i64 %v
}

; The pointer's own update makes it loop-carried, not a fixed common base.
define i64 @pointer_walk(ptr %base, i64 %count) {
entry:
  br label %loop
loop:
  %p = phi ptr [ %base, %entry ], [ %pn, %loop ]
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %total, %loop ]
  %v = load i64, ptr %p, align 1
  %total = add i64 %sum, %v
  %pn = getelementptr i8, ptr %p, i64 8
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %count
  br i1 %more, label %loop, label %exit
exit:
  ret i64 %total
}

define void @field_store(ptr %base, i1 %choose, i64 %value) {
entry:
  %a = getelementptr i8, ptr %base, i64 48
  %b = getelementptr i8, ptr %base, i64 72
  br i1 %choose, label %left, label %right
left:
  br label %join
right:
  br label %join
join:
  %p = phi ptr [ %a, %left ], [ %b, %right ]
  store i64 %value, ptr %p, align 1
  ret void
}
