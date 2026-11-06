target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; Runtime oracle for fused_scan.ll: the rebased compares read the same table
; entries as before, from the first one on, and the index that leaves the
; loop is the one whose entry ended the scan.
@sorted = constant [9 x i64] [i64 1, i64 3, i64 5, i64 7, i64 9, i64 11, i64 13, i64 15, i64 -1]
@table_hit = private constant [16 x i8] c"scan_table hit\00\00"
@table_first = private constant [16 x i8] c"scan_table 0\00\00\00\00"
@table_miss = private constant [16 x i8] c"scan_table miss\00"
@table_start = private constant [17 x i8] c"scan_table start\00"
@stack_hit = private constant [16 x i8] c"scan_stack hit\00\00"
@stack_first = private constant [16 x i8] c"scan_stack 0\00\00\00\00"
@stack_miss = private constant [16 x i8] c"scan_stack miss\00"
@stack_last = private constant [16 x i8] c"scan_stack last\00"
@plain_hit = private constant [19 x i8] c"scan_no_fusion hit\00"

declare i32 @puts(ptr)
declare i64 @scan_table(ptr, i64, i64)
declare i64 @scan_stack(i64, i64)
declare i64 @scan_no_fusion(ptr, i64, i64)

define i32 @check(i64 %got, i64 %want, ptr %name) {
entry:
  %ok = icmp eq i64 %got, %want
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
entry:
  %t0 = call i64 @scan_table(ptr @sorted, i64 7, i64 0)
  %c0 = call i32 @check(i64 %t0, i64 3, ptr @table_hit)
  %t1 = call i64 @scan_table(ptr @sorted, i64 1, i64 0)
  %c1 = call i32 @check(i64 %t1, i64 0, ptr @table_first)
  %t2 = call i64 @scan_table(ptr @sorted, i64 8, i64 0)
  %c2 = call i32 @check(i64 %t2, i64 -1, ptr @table_miss)
  %t3 = call i64 @scan_table(ptr @sorted, i64 9, i64 2)
  %c3 = call i32 @check(i64 %t3, i64 4, ptr @table_start)
  %s0 = call i64 @scan_stack(i64 49, i64 0)
  %c4 = call i32 @check(i64 %s0, i64 7, ptr @stack_hit)
  %s1 = call i64 @scan_stack(i64 0, i64 0)
  %c5 = call i32 @check(i64 %s1, i64 0, ptr @stack_first)
  %s2 = call i64 @scan_stack(i64 50, i64 3)
  %c6 = call i32 @check(i64 %s2, i64 -1, ptr @stack_miss)
  %s3 = call i64 @scan_stack(i64 225, i64 10)
  %c7 = call i32 @check(i64 %s3, i64 15, ptr @stack_last)
  %p0 = call i64 @scan_no_fusion(ptr @sorted, i64 15, i64 1)
  %c8 = call i32 @check(i64 %p0, i64 7, ptr @plain_hit)
  %a0 = add i32 %c0, %c1
  %a1 = add i32 %a0, %c2
  %a2 = add i32 %a1, %c3
  %a3 = add i32 %a2, %c4
  %a4 = add i32 %a3, %c5
  %a5 = add i32 %a4, %c6
  %a6 = add i32 %a5, %c7
  %a7 = add i32 %a6, %c8
  ret i32 %a7
}
