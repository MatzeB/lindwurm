; Runs the functions of load_arm_select.ll on both sides of each select and
; checks what they return and leave in memory.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@heap = global [64 x i8] zeroinitializer, align 8
@grows = global i64 0
@push_local.name = private constant [16 x i8] c"push_back local\00"
@push_grow.name = private constant [15 x i8] c"push_back grow\00"
@push_heap.name = private constant [15 x i8] c"push_back heap\00"
@either.name = private constant [7 x i8] c"either\00"
@bump.name = private constant [5 x i8] c"bump\00"
@clear_after.name = private constant [12 x i8] c"clear_after\00"
@clear_first.name = private constant [12 x i8] c"clear_first\00"
@volatile.name = private constant [13 x i8] c"volatile_arm\00"

declare i32 @puts(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @push_back(ptr, i8)
declare i64 @either(i1, ptr, ptr)
declare i64 @bump(i1, ptr, i64)
declare i64 @clear_after(i1, ptr, i64)
declare i64 @clear_first(ptr, ptr, i64)
declare i64 @volatile_arm(i1, ptr, i64)

define i32 @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

; Moves the string to @heap with a capacity of 63.
define void @grow(ptr %s, i64 %size) {
  %data = load ptr, ptr %s, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr @heap, ptr %data, i64 16, i1 false)
  store ptr @heap, ptr %s, align 8
  %cap = getelementptr inbounds i8, ptr %s, i64 16
  store i64 63, ptr %cap, align 8
  %n = load i64, ptr @grows
  %n1 = add i64 %n, 1
  store i64 %n1, ptr @grows
  ret void
}

; Pushes `count` copies of 'a'.
define void @push(ptr %s, i64 %count) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  call void @push_back(ptr %s, i8 97)
  %i1 = add i64 %i, 1
  %more = icmp ult i64 %i1, %count
  br i1 %more, label %loop, label %done
done:
  ret void
}

define i32 @check_push_back() {
  %s = alloca [32 x i8], align 8
  %len.addr = getelementptr inbounds i8, ptr %s, i64 8
  %buf = getelementptr inbounds i8, ptr %s, i64 16
  store ptr %buf, ptr %s, align 8
  store i64 0, ptr %len.addr, align 8
  store i8 0, ptr %buf, align 1
  ; Fifteen characters fit the local buffer.
  call void @push(ptr %s, i64 15)
  %data1 = load ptr, ptr %s, align 8
  %len1 = load i64, ptr %len.addr, align 8
  %last1.addr = getelementptr i8, ptr %buf, i64 14
  %last1 = load i8, ptr %last1.addr
  %end1.addr = getelementptr i8, ptr %buf, i64 15
  %end1 = load i8, ptr %end1.addr
  %grows1 = load i64, ptr @grows
  %l1 = icmp eq ptr %data1, %buf
  %l2 = icmp eq i64 %len1, 15
  %l3 = icmp eq i8 %last1, 97
  %l4 = icmp eq i8 %end1, 0
  %l5 = icmp eq i64 %grows1, 0
  %la = and i1 %l1, %l2
  %lb = and i1 %l3, %l4
  %lc = and i1 %la, %lb
  %local.ok = and i1 %lc, %l5
  %f1 = call i32 @check(i1 %local.ok, ptr @push_local.name)
  ; The sixteenth moves it to @heap.
  call void @push(ptr %s, i64 1)
  %data2 = load ptr, ptr %s, align 8
  %len2 = load i64, ptr %len.addr, align 8
  %last2.addr = getelementptr i8, ptr @heap, i64 15
  %last2 = load i8, ptr %last2.addr
  %grows2 = load i64, ptr @grows
  %g1 = icmp eq ptr %data2, @heap
  %g2 = icmp eq i64 %len2, 16
  %g3 = icmp eq i8 %last2, 97
  %g4 = icmp eq i64 %grows2, 1
  %ga = and i1 %g1, %g2
  %gb = and i1 %g3, %g4
  %grow.ok = and i1 %ga, %gb
  %f2 = call i32 @check(i1 %grow.ok, ptr @push_grow.name)
  ; On the heap the capacity read from the union word says 63.
  call void @push(ptr %s, i64 20)
  %len3 = load i64, ptr %len.addr, align 8
  %end3.addr = getelementptr i8, ptr @heap, i64 36
  %end3 = load i8, ptr %end3.addr
  %grows3 = load i64, ptr @grows
  %h1 = icmp eq i64 %len3, 36
  %h2 = icmp eq i8 %end3, 0
  %h3 = icmp eq i64 %grows3, 1
  %ha = and i1 %h1, %h2
  %heap.ok = and i1 %ha, %h3
  %f3 = call i32 @check(i1 %heap.ok, ptr @push_heap.name)
  %s1 = add i32 %f1, %f2
  %s2 = add i32 %s1, %f3
  ret i32 %s2
}

define i32 @check_selects() {
  %p = alloca i64, align 8
  %q = alloca i64, align 8
  store i64 10, ptr %p
  store i64 20, ptr %q
  %e1 = call i64 @either(i1 true, ptr %p, ptr %q)
  %e2 = call i64 @either(i1 false, ptr %p, ptr %q)
  %e1.ok = icmp eq i64 %e1, 10
  %e2.ok = icmp eq i64 %e2, 20
  %either.ok = and i1 %e1.ok, %e2.ok
  %f1 = call i32 @check(i1 %either.ok, ptr @either.name)
  ; bump: true returns k and stores k + 1, false returns and bumps *p.
  %b1 = call i64 @bump(i1 true, ptr %p, i64 5)
  %p1 = load i64, ptr %p
  %b2 = call i64 @bump(i1 false, ptr %p, i64 5)
  %p2 = load i64, ptr %p
  %b1.ok = icmp eq i64 %b1, 5
  %p1.ok = icmp eq i64 %p1, 6
  %b2.ok = icmp eq i64 %b2, 6
  %p2.ok = icmp eq i64 %p2, 7
  %ba = and i1 %b1.ok, %p1.ok
  %bb = and i1 %b2.ok, %p2.ok
  %bump.ok = and i1 %ba, %bb
  %f2 = call i32 @check(i1 %bump.ok, ptr @bump.name)
  ; clear_after: the old value, read before the store clears it.
  store i64 30, ptr %p
  %c1 = call i64 @clear_after(i1 false, ptr %p, i64 3)
  %cp1 = load i64, ptr %p
  store i64 31, ptr %p
  %c2 = call i64 @clear_after(i1 true, ptr %p, i64 3)
  %cp2 = load i64, ptr %p
  %c1.ok = icmp eq i64 %c1, 30
  %cp1.ok = icmp eq i64 %cp1, 0
  %c2.ok = icmp eq i64 %c2, 3
  %cp2.ok = icmp eq i64 %cp2, 0
  %ca = and i1 %c1.ok, %cp1.ok
  %cb = and i1 %c2.ok, %cp2.ok
  %after.ok = and i1 %ca, %cb
  %f3 = call i32 @check(i1 %after.ok, ptr @clear_after.name)
  ; clear_first: with q = p the flag reads the cleared word.
  store i64 40, ptr %p
  %d1 = call i64 @clear_first(ptr %p, ptr %p, i64 4)
  store i64 41, ptr %p
  store i64 1, ptr %q
  %d2 = call i64 @clear_first(ptr %p, ptr %q, i64 4)
  %dp = load i64, ptr %p
  %d1.ok = icmp eq i64 %d1, 40
  %d2.ok = icmp eq i64 %d2, 4
  %dp.ok = icmp eq i64 %dp, 0
  %da = and i1 %d1.ok, %d2.ok
  %first.ok = and i1 %da, %dp.ok
  %f4 = call i32 @check(i1 %first.ok, ptr @clear_first.name)
  store i64 50, ptr %p
  %v1 = call i64 @volatile_arm(i1 true, ptr %p, i64 5)
  %v2 = call i64 @volatile_arm(i1 false, ptr %p, i64 5)
  %v1.ok = icmp eq i64 %v1, 5
  %v2.ok = icmp eq i64 %v2, 50
  %volatile.ok = and i1 %v1.ok, %v2.ok
  %f5 = call i32 @check(i1 %volatile.ok, ptr @volatile.name)
  %s1 = add i32 %f1, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  %s4 = add i32 %s3, %f5
  ret i32 %s4
}

define i32 @main() {
  %a = call i32 @check_push_back()
  %b = call i32 @check_selects()
  %sum = add i32 %a, %b
  ret i32 %sum
}
