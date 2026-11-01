; Runs invariant_phis.ll (cg.invariant_phis.t); the exit status is the
; number of failed checks.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@even = private constant [8 x i32] [i32 10, i32 20, i32 30, i32 40, i32 50, i32 60, i32 70, i32 80]
@odd = private constant [8 x i32] [i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8]
@rows = internal global [5 x [8 x i32]] zeroinitializer

@steps8_row3_name = private constant [13 x i8] c"steps8 row 3\00"
@steps8_row4_name = private constant [13 x i8] c"steps8 row 4\00"
@sub_then_name = private constant [14 x i8] c"sub_both then\00"
@sub_else_name = private constant [14 x i8] c"sub_both else\00"
@fadd_name = private constant [11 x i8] c"fadd_flags\00"
@unchanged_then_name = private constant [15 x i8] c"unchanged then\00"
@unchanged_else_name = private constant [15 x i8] c"unchanged else\00"
@constants_then_name = private constant [15 x i8] c"constants then\00"
@constants_else_name = private constant [15 x i8] c"constants else\00"

declare void @steps8(ptr, i64, ptr, ptr)
declare i32 @sub_both_ways(i32, i32, i32, i1)
declare float @fadd_flags(i32, float, float)
declare i32 @unchanged(i32, i32, i32, i1)
declare i32 @constants(i32, i1)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  %ignored = call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

; Row 3 has had two even steps and one odd step added to its start k:
; 22k + 21. Row 4 two of each: 23k + 22.
define i1 @rows_ok(i64 %row, i32 %scale, i32 %offset) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 0, %entry ], [ %k.next, %next ]
  %cell = getelementptr [5 x [8 x i32]], ptr @rows, i64 0, i64 %row, i64 %k
  %value = load i32, ptr %cell
  %k32 = trunc i64 %k to i32
  %scaled = mul i32 %k32, %scale
  %expected = add i32 %scaled, %offset
  %ok = icmp eq i32 %value, %expected
  br i1 %ok, label %next, label %bad

next:
  %k.next = add i64 %k, 1
  %done = icmp eq i64 %k.next, 8
  br i1 %done, label %good, label %loop

good:
  ret i1 true

bad:
  ret i1 false
}

define i32 @main() {
  call void @steps8(ptr @rows, i64 5, ptr @even, ptr @odd)
  %row3 = call i1 @rows_ok(i64 3, i32 22, i32 21)
  %c0 = call i32 @check(i1 %row3, ptr @steps8_row3_name)
  %row4 = call i1 @rows_ok(i64 4, i32 23, i32 22)
  %c1 = call i32 @check(i1 %row4, ptr @steps8_row4_name)
  %sum1 = add i32 %c0, %c1

  %sub_then = call i32 @sub_both_ways(i32 3, i32 3, i32 10, i1 true)
  %sub_then_ok = icmp eq i32 %sub_then, -87
  %c2 = call i32 @check(i1 %sub_then_ok, ptr @sub_then_name)
  %sum2 = add i32 %sum1, %c2
  %sub_else = call i32 @sub_both_ways(i32 3, i32 3, i32 10, i1 false)
  %sub_else_ok = icmp eq i32 %sub_else, -90
  %c3 = call i32 @check(i1 %sub_else_ok, ptr @sub_else_name)
  %sum3 = add i32 %sum2, %c3

  %fadd = call float @fadd_flags(i32 5, float 1.5, float 0.25)
  %fadd_ok = fcmp oeq float %fadd, 5.0
  %c4 = call i32 @check(i1 %fadd_ok, ptr @fadd_name)
  %sum4 = add i32 %sum3, %c4

  %unchanged_then = call i32 @unchanged(i32 2, i32 3, i32 4, i1 true)
  %unchanged_then_ok = icmp eq i32 %unchanged_then, 17
  %c5 = call i32 @check(i1 %unchanged_then_ok, ptr @unchanged_then_name)
  %sum5 = add i32 %sum4, %c5
  %unchanged_else = call i32 @unchanged(i32 2, i32 3, i32 4, i1 false)
  %unchanged_else_ok = icmp eq i32 %unchanged_else, 14
  %c6 = call i32 @check(i1 %unchanged_else_ok, ptr @unchanged_else_name)
  %sum6 = add i32 %sum5, %c6

  %constants_then = call i32 @constants(i32 3, i1 true)
  %constants_then_ok = icmp eq i32 %constants_then, 9132
  %c7 = call i32 @check(i1 %constants_then_ok, ptr @constants_then_name)
  %sum7 = add i32 %sum6, %c7
  %constants_else = call i32 @constants(i32 3, i1 false)
  %constants_else_ok = icmp eq i32 %constants_else, -14688
  %c8 = call i32 @check(i1 %constants_else_ok, ptr @constants_else_name)
  %sum8 = add i32 %sum7, %c8
  ret i32 %sum8
}
