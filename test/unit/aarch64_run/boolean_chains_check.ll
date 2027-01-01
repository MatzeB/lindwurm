target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of boolean_chains.ll and its llc copy (`ref_`) on
; every triple of edge values and reports those that differ.

declare i32 @puts(ptr)
declare i64 @clean_and(i64, i64, i64)
declare i64 @ref_clean_and(i64, i64, i64)
@name_clean_and = private constant [10 x i8] c"clean_and\00"
declare i64 @clean_or(i64, i64, i64)
declare i64 @ref_clean_or(i64, i64, i64)
@name_clean_or = private constant [9 x i8] c"clean_or\00"
declare i64 @clean_and_small(i64, i64, i64)
declare i64 @ref_clean_and_small(i64, i64, i64)
@name_clean_and_small = private constant [16 x i8] c"clean_and_small\00"
declare i64 @clean_not(i64, i64, i64)
declare i64 @ref_clean_not(i64, i64, i64)
@name_clean_not = private constant [10 x i8] c"clean_not\00"
declare i64 @clean_three(i64, i64, i64)
declare i64 @ref_clean_three(i64, i64, i64)
@name_clean_three = private constant [12 x i8] c"clean_three\00"
declare i64 @clean_mixed(i64, i64, i64)
declare i64 @ref_clean_mixed(i64, i64, i64)
@name_clean_mixed = private constant [12 x i8] c"clean_mixed\00"
declare i64 @clean_select(i64, i64, i64)
declare i64 @ref_clean_select(i64, i64, i64)
@name_clean_select = private constant [13 x i8] c"clean_select\00"
declare i64 @clean_float(i64, i64, i64)
declare i64 @ref_clean_float(i64, i64, i64)
@name_clean_float = private constant [12 x i8] c"clean_float\00"
declare i64 @dirty_trunc(i64, i64, i64)
declare i64 @ref_dirty_trunc(i64, i64, i64)
@name_dirty_trunc = private constant [12 x i8] c"dirty_trunc\00"
declare i64 @dirty_trunc_or(i64, i64, i64)
declare i64 @ref_dirty_trunc_or(i64, i64, i64)
@name_dirty_trunc_or = private constant [15 x i8] c"dirty_trunc_or\00"
declare i64 @dirty_phi(i64, i64, i64)
declare i64 @ref_dirty_phi(i64, i64, i64)
@name_dirty_phi = private constant [10 x i8] c"dirty_phi\00"
declare i64 @other_block(i64, i64, i64)
declare i64 @ref_other_block(i64, i64, i64)
@name_other_block = private constant [12 x i8] c"other_block\00"
declare i64 @scan_loop(i64, i64, i64)
declare i64 @ref_scan_loop(i64, i64, i64)
@name_scan_loop = private constant [10 x i8] c"scan_loop\00"
declare i64 @shared_leaf(i64, i64, i64)
declare i64 @ref_shared_leaf(i64, i64, i64)
@name_shared_leaf = private constant [12 x i8] c"shared_leaf\00"
@values = private constant [29 x i64] [i64 0, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 14, i64 15, i64 33, i64 34, i64 40, i64 41, i64 62, i64 63, i64 64, i64 99, i64 100, i64 999, i64 1000, i64 -1, i64 -4, i64 -5, i64 -6, i64 -64, i64 4294967296, i64 -9223372036854775808, i64 9223372036854775807]

define void @check(ptr %failures, ptr %name, i1 %ok) {
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %f = load i32, ptr %failures
  %g = add i32 %f, 1
  store i32 %g, ptr %failures
  br label %done
done:
  ret void
}

define void @check_all(ptr %failures, i64 %x, i64 %y, i64 %z) {
  %a_clean_and = call i64 @clean_and(i64 %x, i64 %y, i64 %z)
  %b_clean_and = call i64 @ref_clean_and(i64 %x, i64 %y, i64 %z)
  %ok_clean_and = icmp eq i64 %a_clean_and, %b_clean_and
  call void @check(ptr %failures, ptr @name_clean_and, i1 %ok_clean_and)
  %a_clean_or = call i64 @clean_or(i64 %x, i64 %y, i64 %z)
  %b_clean_or = call i64 @ref_clean_or(i64 %x, i64 %y, i64 %z)
  %ok_clean_or = icmp eq i64 %a_clean_or, %b_clean_or
  call void @check(ptr %failures, ptr @name_clean_or, i1 %ok_clean_or)
  %a_clean_and_small = call i64 @clean_and_small(i64 %x, i64 %y, i64 %z)
  %b_clean_and_small = call i64 @ref_clean_and_small(i64 %x, i64 %y, i64 %z)
  %ok_clean_and_small = icmp eq i64 %a_clean_and_small, %b_clean_and_small
  call void @check(ptr %failures, ptr @name_clean_and_small, i1 %ok_clean_and_small)
  %a_clean_not = call i64 @clean_not(i64 %x, i64 %y, i64 %z)
  %b_clean_not = call i64 @ref_clean_not(i64 %x, i64 %y, i64 %z)
  %ok_clean_not = icmp eq i64 %a_clean_not, %b_clean_not
  call void @check(ptr %failures, ptr @name_clean_not, i1 %ok_clean_not)
  %a_clean_three = call i64 @clean_three(i64 %x, i64 %y, i64 %z)
  %b_clean_three = call i64 @ref_clean_three(i64 %x, i64 %y, i64 %z)
  %ok_clean_three = icmp eq i64 %a_clean_three, %b_clean_three
  call void @check(ptr %failures, ptr @name_clean_three, i1 %ok_clean_three)
  %a_clean_mixed = call i64 @clean_mixed(i64 %x, i64 %y, i64 %z)
  %b_clean_mixed = call i64 @ref_clean_mixed(i64 %x, i64 %y, i64 %z)
  %ok_clean_mixed = icmp eq i64 %a_clean_mixed, %b_clean_mixed
  call void @check(ptr %failures, ptr @name_clean_mixed, i1 %ok_clean_mixed)
  %a_clean_select = call i64 @clean_select(i64 %x, i64 %y, i64 %z)
  %b_clean_select = call i64 @ref_clean_select(i64 %x, i64 %y, i64 %z)
  %ok_clean_select = icmp eq i64 %a_clean_select, %b_clean_select
  call void @check(ptr %failures, ptr @name_clean_select, i1 %ok_clean_select)
  %a_clean_float = call i64 @clean_float(i64 %x, i64 %y, i64 %z)
  %b_clean_float = call i64 @ref_clean_float(i64 %x, i64 %y, i64 %z)
  %ok_clean_float = icmp eq i64 %a_clean_float, %b_clean_float
  call void @check(ptr %failures, ptr @name_clean_float, i1 %ok_clean_float)
  %a_dirty_trunc = call i64 @dirty_trunc(i64 %x, i64 %y, i64 %z)
  %b_dirty_trunc = call i64 @ref_dirty_trunc(i64 %x, i64 %y, i64 %z)
  %ok_dirty_trunc = icmp eq i64 %a_dirty_trunc, %b_dirty_trunc
  call void @check(ptr %failures, ptr @name_dirty_trunc, i1 %ok_dirty_trunc)
  %a_dirty_trunc_or = call i64 @dirty_trunc_or(i64 %x, i64 %y, i64 %z)
  %b_dirty_trunc_or = call i64 @ref_dirty_trunc_or(i64 %x, i64 %y, i64 %z)
  %ok_dirty_trunc_or = icmp eq i64 %a_dirty_trunc_or, %b_dirty_trunc_or
  call void @check(ptr %failures, ptr @name_dirty_trunc_or, i1 %ok_dirty_trunc_or)
  %a_dirty_phi = call i64 @dirty_phi(i64 %x, i64 %y, i64 %z)
  %b_dirty_phi = call i64 @ref_dirty_phi(i64 %x, i64 %y, i64 %z)
  %ok_dirty_phi = icmp eq i64 %a_dirty_phi, %b_dirty_phi
  call void @check(ptr %failures, ptr @name_dirty_phi, i1 %ok_dirty_phi)
  %a_other_block = call i64 @other_block(i64 %x, i64 %y, i64 %z)
  %b_other_block = call i64 @ref_other_block(i64 %x, i64 %y, i64 %z)
  %ok_other_block = icmp eq i64 %a_other_block, %b_other_block
  call void @check(ptr %failures, ptr @name_other_block, i1 %ok_other_block)
  %a_scan_loop = call i64 @scan_loop(i64 %x, i64 %y, i64 %z)
  %b_scan_loop = call i64 @ref_scan_loop(i64 %x, i64 %y, i64 %z)
  %ok_scan_loop = icmp eq i64 %a_scan_loop, %b_scan_loop
  call void @check(ptr %failures, ptr @name_scan_loop, i1 %ok_scan_loop)
  %a_shared_leaf = call i64 @shared_leaf(i64 %x, i64 %y, i64 %z)
  %b_shared_leaf = call i64 @ref_shared_leaf(i64 %x, i64 %y, i64 %z)
  %ok_shared_leaf = icmp eq i64 %a_shared_leaf, %b_shared_leaf
  call void @check(ptr %failures, ptr @name_shared_leaf, i1 %ok_shared_leaf)
  ret void
}

define i32 @main() {
entry:
  %failures = alloca i32
  store i32 0, ptr %failures
  br label %li
li:
  %i = phi i64 [ 0, %entry ], [ %i1, %ni ]
  %pi = getelementptr [29 x i64], ptr @values, i64 0, i64 %i
  %x = load i64, ptr %pi
  br label %lj
lj:
  %j = phi i64 [ 0, %li ], [ %j1, %nj ]
  %pj = getelementptr [29 x i64], ptr @values, i64 0, i64 %j
  %y = load i64, ptr %pj
  br label %lk
lk:
  %k = phi i64 [ 0, %lj ], [ %k1, %lk ]
  %pk = getelementptr [29 x i64], ptr @values, i64 0, i64 %k
  %z = load i64, ptr %pk
  call void @check_all(ptr %failures, i64 %x, i64 %y, i64 %z)
  %k1 = add i64 %k, 1
  %kd = icmp eq i64 %k1, 29
  br i1 %kd, label %nj, label %lk
nj:
  %j1 = add i64 %j, 1
  %jd = icmp eq i64 %j1, 29
  br i1 %jd, label %ni, label %lj
ni:
  %i1 = add i64 %i, 1
  %id = icmp eq i64 %i1, 29
  br i1 %id, label %exit, label %li
exit:
  %r = load i32, ptr %failures
  ret i32 %r
}
