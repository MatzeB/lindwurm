; Objects through block arguments and selects: the i32 load and the store
; of each function, disjoint or not (test/unit/test_memory_disambiguate.py).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare noalias ptr @malloc(i64)
declare void @may_throw()
declare i32 @__gxx_personality_v0(...)
declare void @llvm.lifetime.start.p0(ptr)
declare void @llvm.lifetime.end.p0(ptr)

; Two allocations walked by stepping pointers: different objects.
define void @two_allocations(i64 %n) {
entry:
  %a = call ptr @malloc(i64 %n)
  %b = call ptr @malloc(i64 %n)
  br label %loop
loop:
  %p = phi ptr [ %a, %entry ], [ %p.next, %loop ]
  %q = phi ptr [ %b, %entry ], [ %q.next, %loop ]
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  store i32 1, ptr %q
  %x = load i32, ptr %p
  %p.next = getelementptr i8, ptr %p, i64 4
  %q.next = getelementptr i8, ptr %q, i64 4
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; An allocation in the loop: the argument holds an earlier round's block,
; which may be this round's address again after a free.
define void @earlier_round(i64 %n) {
entry:
  %first = call ptr @malloc(i64 %n)
  br label %loop
loop:
  %prev = phi ptr [ %first, %entry ], [ %new, %loop ]
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %new = call ptr @malloc(i64 %n)
  store i32 1, ptr %new
  %x = load i32, ptr %prev
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; The same allocation in the loop on both sides, at an unknown distance:
; one object.
define void @same_allocation(i64 %n) {
entry:
  br label %loop
loop:
  %prev = phi ptr [ null, %entry ], [ %new, %loop ]
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %new = call ptr @malloc(i64 %n)
  %other = getelementptr i32, ptr %new, i64 %i
  store i32 1, ptr %new
  %x = load i32, ptr %other
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; A noalias argument against a plain one.
define void @noalias_plain(ptr noalias %a, ptr %b, i64 %n) {
entry:
  br label %loop
loop:
  %p = phi ptr [ %a, %entry ], [ %p.next, %loop ]
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  store i32 1, ptr %b
  %x = load i32, ptr %p
  %p.next = getelementptr i8, ptr %p, i64 4
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; The other pointer is based on the noalias argument itself.
define void @noalias_based(ptr noalias %a, i64 %n) {
entry:
  %a8 = getelementptr i8, ptr %a, i64 8
  br label %loop
loop:
  %p = phi ptr [ %a, %entry ], [ %p.next, %loop ]
  %q = phi ptr [ %a8, %entry ], [ %q.next, %loop ]
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  store i32 1, ptr %q
  %x = load i32, ptr %p
  %p.next = getelementptr i8, ptr %p, i64 4
  %q.next = getelementptr i8, ptr %q, i64 12
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; An argument fed by two objects names none.
define void @two_seeds(i1 %c, i64 %n) {
entry:
  %a = call ptr @malloc(i64 %n)
  %b = call ptr @malloc(i64 %n)
  br i1 %c, label %left, label %join
left:
  br label %join
join:
  %p = phi ptr [ %a, %entry ], [ %b, %left ]
  store i32 1, ptr %b
  %x = load i32, ptr %p
  ret void
}

; A loaded pointer names no object.
define void @loaded_seed(ptr %slot, i64 %n) {
entry:
  %a = call ptr @malloc(i64 %n)
  %start = load ptr, ptr %slot
  br label %loop
loop:
  %p = phi ptr [ %start, %entry ], [ %p.next, %loop ]
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  store i32 1, ptr %a
  %x = load i32, ptr %p
  %p.next = getelementptr i8, ptr %p, i64 4
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; Allocas whose lifetimes end in each round stay distinct objects.
define void @alloca_lifetimes(i64 %n) {
entry:
  %a = alloca [16 x i32]
  %b = alloca [16 x i32]
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %p = phi ptr [ %a, %entry ], [ %p.next, %loop ]
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %b)
  store i32 1, ptr %b
  %x = load i32, ptr %p
  call void @may_throw()
  call void @llvm.lifetime.end.p0(ptr %b)
  call void @llvm.lifetime.end.p0(ptr %a)
  %p.next = getelementptr i8, ptr %p, i64 4
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; A select of two places in one object, against another object.
define void @select_one_object(i1 %c, i64 %n) {
  %a = call ptr @malloc(i64 %n)
  %b = call ptr @malloc(i64 %n)
  %a4 = getelementptr i8, ptr %a, i64 4
  %a8 = getelementptr i8, ptr %a, i64 8
  %p = select i1 %c, ptr %a4, ptr %a8
  store i32 1, ptr %b
  %x = load i32, ptr %p
  ret void
}

define void @select_two_objects(i1 %c, i64 %n) {
  %a = call ptr @malloc(i64 %n)
  %b = call ptr @malloc(i64 %n)
  %p = select i1 %c, ptr %a, ptr %b
  store i32 1, ptr %b
  %x = load i32, ptr %p
  ret void
}

; A phi after landing pads: each invoke has a pad of its own, which only
; receives what the unwinder delivers, and the join after them passes
; ordinary values.
define void @after_landing_pads(i64 %n) personality ptr @__gxx_personality_v0 {
entry:
  %a = call ptr @malloc(i64 %n)
  %b = call ptr @malloc(i64 %n)
  %a4 = getelementptr i8, ptr %a, i64 4
  invoke void @may_throw() to label %next unwind label %pad
next:
  invoke void @may_throw() to label %done unwind label %pad
pad:
  %p = phi ptr [ %a4, %entry ], [ %a, %next ]
  %lp = landingpad { ptr, i32 } cleanup
  store i32 1, ptr %b
  %x = load i32, ptr %p
  resume { ptr, i32 } %lp
done:
  ret void
}
