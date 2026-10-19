; Execution checker for inline_asm.ll, compiled by cg_test.py independently
; of it. A failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)
declare i32 @control_word()
declare i32 @add_tied(i32, i32)
declare i32 @fixed(i32, i32)
declare i32 @modifier_immediate(i64)
declare i64 @low_byte(i64)
declare i32 @two_outputs(i32, i32)
declare i32 @dollars()
declare i64 @clobbers(i64, i64, i64)
declare i32 @tied_memory()
declare double @add_double(double, double)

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

@control_word_name = private constant [13 x i8] c"control_word\00"
@add_tied_name = private constant [9 x i8] c"add_tied\00"
@fixed_name = private constant [6 x i8] c"fixed\00"
@modifier_name = private constant [19 x i8] c"modifier_immediate\00"
@low_byte_name = private constant [9 x i8] c"low_byte\00"
@two_outputs_name = private constant [12 x i8] c"two_outputs\00"
@dollars_name = private constant [8 x i8] c"dollars\00"
@clobbers_name = private constant [9 x i8] c"clobbers\00"
@tied_memory_name = private constant [12 x i8] c"tied_memory\00"
@add_double_name = private constant [11 x i8] c"add_double\00"

define i32 @main() {
  ; The x87 control word the C runtime starts with.
  %word = call i32 @control_word()
  %word_ok = icmp eq i32 %word, 895
  call void @check(i1 %word_ok, ptr @control_word_name)
  %tied = call i32 @add_tied(i32 3, i32 4)
  %tied_ok = icmp eq i32 %tied, 7
  call void @check(i1 %tied_ok, ptr @add_tied_name)
  %fixed = call i32 @fixed(i32 3, i32 4)
  %fixed_ok = icmp eq i32 %fixed, 7
  call void @check(i1 %fixed_ok, ptr @fixed_name)
  %shifted = call i32 @modifier_immediate(i64 4294967301)
  %shifted_ok = icmp eq i32 %shifted, 40
  call void @check(i1 %shifted_ok, ptr @modifier_name)
  %byte = call i64 @low_byte(i64 4660)
  %byte_ok = icmp eq i64 %byte, 52
  call void @check(i1 %byte_ok, ptr @low_byte_name)
  %pair = call i32 @two_outputs(i32 3, i32 4)
  %pair_ok = icmp eq i32 %pair, 34
  call void @check(i1 %pair_ok, ptr @two_outputs_name)
  %dollars = call i32 @dollars()
  %dollars_ok = icmp eq i32 %dollars, 12
  call void @check(i1 %dollars_ok, ptr @dollars_name)
  %clobbers = call i64 @clobbers(i64 3, i64 4, i64 5)
  %clobbers_ok = icmp eq i64 %clobbers, 17
  call void @check(i1 %clobbers_ok, ptr @clobbers_name)
  %memory = call i32 @tied_memory()
  %memory_ok = icmp eq i32 %memory, 6
  call void @check(i1 %memory_ok, ptr @tied_memory_name)
  %sum = call double @add_double(double 1.5, double 2.25)
  %sum_ok = fcmp oeq double %sum, 3.75
  call void @check(i1 %sum_ok, ptr @add_double_name)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
