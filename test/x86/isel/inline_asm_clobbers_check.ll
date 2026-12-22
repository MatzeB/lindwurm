; Execution checker for inline_asm_clobbers.ll. A failed check prints its
; name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@cell = internal global i64 77
declare i32 @puts(ptr)
declare i64 @tie_clobber(i64)
declare i64 @tie_clobber_live(i64)
declare i64 @input_clobber(i64)
declare i64 @early_input_clobber(i64, i64)
declare i64 @tie_and_fixed_result(i64)
declare i64 @early_and_fixed_result()
declare i64 @tied_and_fixed_operand(i64, i64, i64, i64)
declare i64 @fixed_operand_clobbered(i64)
declare i64 @memory_address_clobbered(ptr)
declare i32 @subregister_clobber(i32)
declare double @vector_clobber(double)

define i64 @source(i64 %x) {
  ret i64 %x
}

define i32 @source32(i32 %x) {
  ret i32 %x
}

define double @dsource(double %x) {
  ret double %x
}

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

@n1 = private constant [12 x i8] c"tie_clobber\00"
@n2 = private constant [17 x i8] c"tie_clobber_live\00"
@n3 = private constant [14 x i8] c"input_clobber\00"
@n4 = private constant [20 x i8] c"early_input_clobber\00"
@n5 = private constant [21 x i8] c"tie_and_fixed_result\00"
@n6 = private constant [23 x i8] c"early_and_fixed_result\00"
@n7 = private constant [23 x i8] c"tied_and_fixed_operand\00"
@n8 = private constant [24 x i8] c"fixed_operand_clobbered\00"
@n9 = private constant [25 x i8] c"memory_address_clobbered\00"
@n10 = private constant [20 x i8] c"subregister_clobber\00"
@n11 = private constant [15 x i8] c"vector_clobber\00"

define i32 @main() {
  %r1 = call i64 @tie_clobber(i64 40)
  %c1 = icmp eq i64 %r1, 42
  call void @check(i1 %c1, ptr @n1)
  %r2 = call i64 @tie_clobber_live(i64 40)
  %c2 = icmp eq i64 %r2, 81
  call void @check(i1 %c2, ptr @n2)
  %r3 = call i64 @input_clobber(i64 40)
  %c3 = icmp eq i64 %r3, 41
  call void @check(i1 %c3, ptr @n3)
  %r4 = call i64 @early_input_clobber(i64 40, i64 100)
  %c4 = icmp eq i64 %r4, 141
  call void @check(i1 %c4, ptr @n4)
  %r5 = call i64 @tie_and_fixed_result(i64 40)
  %c5 = icmp eq i64 %r5, 1041
  call void @check(i1 %c5, ptr @n5)
  %r6 = call i64 @early_and_fixed_result()
  %c6 = icmp eq i64 %r6, 6
  call void @check(i1 %c6, ptr @n6)
  %r7 = call i64 @tied_and_fixed_operand(i64 100, i64 0, i64 0, i64 40)
  %c7 = icmp eq i64 %r7, 141
  call void @check(i1 %c7, ptr @n7)
  %r8 = call i64 @fixed_operand_clobbered(i64 40)
  %c8 = icmp eq i64 %r8, 81
  call void @check(i1 %c8, ptr @n8)
  %r9 = call i64 @memory_address_clobbered(ptr @cell)
  %c9 = icmp eq i64 %r9, 77
  call void @check(i1 %c9, ptr @n9)
  %r10 = call i32 @subregister_clobber(i32 40)
  %c10 = icmp eq i32 %r10, 41
  call void @check(i1 %c10, ptr @n10)
  %r11 = call double @vector_clobber(double 20.5)
  %c11 = fcmp oeq double %r11, 41.0
  call void @check(i1 %c11, ptr @n11)
  %f = load i32, ptr @failures
  ret i32 %f
}
