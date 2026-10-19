; Execution checker for indirectbr.ll, compiled by cg_test.py independently
; of it. A failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)
declare i64 @interpret(ptr)
declare i32 @pick(i1, i32)
declare i32 @relative(i64)
declare i32 @merged(i32)
declare i32 @jump(ptr)
declare i32 @jump_second()
declare ptr @jump_first_address()
@merged.address = external global ptr

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

; add, double, add, negate, halt: -(2 * 3 + 3).
@program = internal constant [5 x i32] [i32 1, i32 2, i32 1, i32 3, i32 0]
@halt_first = internal constant [1 x i32] [i32 0]
@double_first = internal constant [2 x i32] [i32 2, i32 0]

@program_name = private constant [8 x i8] c"program\00"
@halt_name = private constant [11 x i8] c"halt_first\00"
@double_name = private constant [13 x i8] c"double_first\00"
@pick_one_name = private constant [9 x i8] c"pick one\00"
@pick_two_name = private constant [9 x i8] c"pick two\00"
@near_name = private constant [14 x i8] c"relative near\00"
@far_name = private constant [13 x i8] c"relative far\00"
@merged_name = private constant [7 x i8] c"merged\00"
@merged_address_name = private constant [15 x i8] c"merged.address\00"
@second_name = private constant [12 x i8] c"jump second\00"
@first_name = private constant [11 x i8] c"jump first\00"

define i32 @main() {
  %program = call i64 @interpret(ptr @program)
  %program_ok = icmp eq i64 %program, -9
  call void @check(i1 %program_ok, ptr @program_name)
  %halt = call i64 @interpret(ptr @halt_first)
  %halt_ok = icmp eq i64 %halt, 0
  call void @check(i1 %halt_ok, ptr @halt_name)
  %double = call i64 @interpret(ptr @double_first)
  %double_ok = icmp eq i64 %double, 0
  call void @check(i1 %double_ok, ptr @double_name)
  %one = call i32 @pick(i1 true, i32 5)
  %one_ok = icmp eq i32 %one, 6
  call void @check(i1 %one_ok, ptr @pick_one_name)
  %two = call i32 @pick(i1 false, i32 5)
  %two_ok = icmp eq i32 %two, 10
  call void @check(i1 %two_ok, ptr @pick_two_name)
  %near = call i32 @relative(i64 0)
  %near_ok = icmp eq i32 %near, 10
  call void @check(i1 %near_ok, ptr @near_name)
  %far = call i32 @relative(i64 1)
  %far_ok = icmp eq i32 %far, 20
  call void @check(i1 %far_ok, ptr @far_name)
  %merged = call i32 @merged(i32 1)
  %merged_ok = icmp eq i32 %merged, 8
  call void @check(i1 %merged_ok, ptr @merged_name)
  %address = load ptr, ptr @merged.address
  %address_ok = icmp ne ptr %address, null
  call void @check(i1 %address_ok, ptr @merged_address_name)
  %second = call i32 @jump_second()
  %second_ok = icmp eq i32 %second, 200
  call void @check(i1 %second_ok, ptr @second_name)
  %first_address = call ptr @jump_first_address()
  %first = call i32 @jump(ptr %first_address)
  %first_ok = icmp eq i32 %first, 100
  call void @check(i1 %first_ok, ptr @first_name)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
