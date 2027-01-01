target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of boolean_selects.ll and its llc copy (`ref_`)
; on every pair of edge values and reports those that differ.

declare i32 @puts(ptr)
declare i64 @and_bit(i64, i64)
declare i64 @ref_and_bit(i64, i64)
@name_and_bit = private constant [8 x i8] c"and_bit\00"
declare i64 @and_bit_branch(i64, i64)
declare i64 @ref_and_bit_branch(i64, i64)
@name_and_bit_branch = private constant [15 x i8] c"and_bit_branch\00"
declare i64 @and_cmp(i64, i64)
declare i64 @ref_and_cmp(i64, i64)
@name_and_cmp = private constant [8 x i8] c"and_cmp\00"
declare i64 @and_cmp_branch(i64, i64)
declare i64 @ref_and_cmp_branch(i64, i64)
@name_and_cmp_branch = private constant [15 x i8] c"and_cmp_branch\00"
declare i64 @bic_bit(i64, i64)
declare i64 @ref_bic_bit(i64, i64)
@name_bic_bit = private constant [8 x i8] c"bic_bit\00"
declare i64 @bic_bit_branch(i64, i64)
declare i64 @ref_bic_bit_branch(i64, i64)
@name_bic_bit_branch = private constant [15 x i8] c"bic_bit_branch\00"
declare i64 @bic_cmp(i64, i64)
declare i64 @ref_bic_cmp(i64, i64)
@name_bic_cmp = private constant [8 x i8] c"bic_cmp\00"
declare i64 @bic_cmp_branch(i64, i64)
declare i64 @ref_bic_cmp_branch(i64, i64)
@name_bic_cmp_branch = private constant [15 x i8] c"bic_cmp_branch\00"
declare i64 @orr_bit(i64, i64)
declare i64 @ref_orr_bit(i64, i64)
@name_orr_bit = private constant [8 x i8] c"orr_bit\00"
declare i64 @orr_bit_branch(i64, i64)
declare i64 @ref_orr_bit_branch(i64, i64)
@name_orr_bit_branch = private constant [15 x i8] c"orr_bit_branch\00"
declare i64 @orr_cmp(i64, i64)
declare i64 @ref_orr_cmp(i64, i64)
@name_orr_cmp = private constant [8 x i8] c"orr_cmp\00"
declare i64 @orr_cmp_branch(i64, i64)
declare i64 @ref_orr_cmp_branch(i64, i64)
@name_orr_cmp_branch = private constant [15 x i8] c"orr_cmp_branch\00"
declare i64 @orn_bit(i64, i64)
declare i64 @ref_orn_bit(i64, i64)
@name_orn_bit = private constant [8 x i8] c"orn_bit\00"
declare i64 @orn_bit_branch(i64, i64)
declare i64 @ref_orn_bit_branch(i64, i64)
@name_orn_bit_branch = private constant [15 x i8] c"orn_bit_branch\00"
declare i64 @orn_cmp(i64, i64)
declare i64 @ref_orn_cmp(i64, i64)
@name_orn_cmp = private constant [8 x i8] c"orn_cmp\00"
declare i64 @orn_cmp_branch(i64, i64)
declare i64 @ref_orn_cmp_branch(i64, i64)
@name_orn_cmp_branch = private constant [15 x i8] c"orn_cmp_branch\00"
declare i64 @and_signext(i64, i1 signext)
declare i64 @ref_and_signext(i64, i1 signext)
@name_and_signext = private constant [12 x i8] c"and_signext\00"
declare i64 @bic_signext(i64, i1 signext)
declare i64 @ref_bic_signext(i64, i1 signext)
@name_bic_signext = private constant [12 x i8] c"bic_signext\00"
declare i64 @orr_signext(i64, i1 signext)
declare i64 @ref_orr_signext(i64, i1 signext)
@name_orr_signext = private constant [12 x i8] c"orr_signext\00"
declare i64 @orn_signext(i64, i1 signext)
declare i64 @ref_orn_signext(i64, i1 signext)
@name_orn_signext = private constant [12 x i8] c"orn_signext\00"
@values = private constant [8 x i64] [i64 0, i64 1, i64 2, i64 3, i64 -1, i64 -2, i64 6, i64 8]

define void @compare(ptr %failures, ptr %name, i64 %ours, i64 %ref) {
  %same = icmp eq i64 %ours, %ref
  br i1 %same, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %f = load i32, ptr %failures
  %g = add i32 %f, 1
  store i32 %g, ptr %failures
  br label %done
done:
  ret void
}

define void @pair(ptr %failures, i64 %a, i64 %b) {
  %and_bit = call i64 @and_bit(i64 %a, i64 %b)
  %ref_and_bit = call i64 @ref_and_bit(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_and_bit, i64 %and_bit, i64 %ref_and_bit)
  %and_bit_branch = call i64 @and_bit_branch(i64 %a, i64 %b)
  %ref_and_bit_branch = call i64 @ref_and_bit_branch(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_and_bit_branch, i64 %and_bit_branch, i64 %ref_and_bit_branch)
  %and_cmp = call i64 @and_cmp(i64 %a, i64 %b)
  %ref_and_cmp = call i64 @ref_and_cmp(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_and_cmp, i64 %and_cmp, i64 %ref_and_cmp)
  %and_cmp_branch = call i64 @and_cmp_branch(i64 %a, i64 %b)
  %ref_and_cmp_branch = call i64 @ref_and_cmp_branch(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_and_cmp_branch, i64 %and_cmp_branch, i64 %ref_and_cmp_branch)
  %bic_bit = call i64 @bic_bit(i64 %a, i64 %b)
  %ref_bic_bit = call i64 @ref_bic_bit(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_bic_bit, i64 %bic_bit, i64 %ref_bic_bit)
  %bic_bit_branch = call i64 @bic_bit_branch(i64 %a, i64 %b)
  %ref_bic_bit_branch = call i64 @ref_bic_bit_branch(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_bic_bit_branch, i64 %bic_bit_branch, i64 %ref_bic_bit_branch)
  %bic_cmp = call i64 @bic_cmp(i64 %a, i64 %b)
  %ref_bic_cmp = call i64 @ref_bic_cmp(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_bic_cmp, i64 %bic_cmp, i64 %ref_bic_cmp)
  %bic_cmp_branch = call i64 @bic_cmp_branch(i64 %a, i64 %b)
  %ref_bic_cmp_branch = call i64 @ref_bic_cmp_branch(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_bic_cmp_branch, i64 %bic_cmp_branch, i64 %ref_bic_cmp_branch)
  %orr_bit = call i64 @orr_bit(i64 %a, i64 %b)
  %ref_orr_bit = call i64 @ref_orr_bit(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_orr_bit, i64 %orr_bit, i64 %ref_orr_bit)
  %orr_bit_branch = call i64 @orr_bit_branch(i64 %a, i64 %b)
  %ref_orr_bit_branch = call i64 @ref_orr_bit_branch(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_orr_bit_branch, i64 %orr_bit_branch, i64 %ref_orr_bit_branch)
  %orr_cmp = call i64 @orr_cmp(i64 %a, i64 %b)
  %ref_orr_cmp = call i64 @ref_orr_cmp(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_orr_cmp, i64 %orr_cmp, i64 %ref_orr_cmp)
  %orr_cmp_branch = call i64 @orr_cmp_branch(i64 %a, i64 %b)
  %ref_orr_cmp_branch = call i64 @ref_orr_cmp_branch(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_orr_cmp_branch, i64 %orr_cmp_branch, i64 %ref_orr_cmp_branch)
  %orn_bit = call i64 @orn_bit(i64 %a, i64 %b)
  %ref_orn_bit = call i64 @ref_orn_bit(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_orn_bit, i64 %orn_bit, i64 %ref_orn_bit)
  %orn_bit_branch = call i64 @orn_bit_branch(i64 %a, i64 %b)
  %ref_orn_bit_branch = call i64 @ref_orn_bit_branch(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_orn_bit_branch, i64 %orn_bit_branch, i64 %ref_orn_bit_branch)
  %orn_cmp = call i64 @orn_cmp(i64 %a, i64 %b)
  %ref_orn_cmp = call i64 @ref_orn_cmp(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_orn_cmp, i64 %orn_cmp, i64 %ref_orn_cmp)
  %orn_cmp_branch = call i64 @orn_cmp_branch(i64 %a, i64 %b)
  %ref_orn_cmp_branch = call i64 @ref_orn_cmp_branch(i64 %a, i64 %b)
  call void @compare(ptr %failures, ptr @name_orn_cmp_branch, i64 %orn_cmp_branch, i64 %ref_orn_cmp_branch)
  %bit = trunc i64 %b to i1
  %and_signext = call i64 @and_signext(i64 %a, i1 signext %bit)
  %ref_and_signext = call i64 @ref_and_signext(i64 %a, i1 signext %bit)
  call void @compare(ptr %failures, ptr @name_and_signext, i64 %and_signext, i64 %ref_and_signext)
  %bic_signext = call i64 @bic_signext(i64 %a, i1 signext %bit)
  %ref_bic_signext = call i64 @ref_bic_signext(i64 %a, i1 signext %bit)
  call void @compare(ptr %failures, ptr @name_bic_signext, i64 %bic_signext, i64 %ref_bic_signext)
  %orr_signext = call i64 @orr_signext(i64 %a, i1 signext %bit)
  %ref_orr_signext = call i64 @ref_orr_signext(i64 %a, i1 signext %bit)
  call void @compare(ptr %failures, ptr @name_orr_signext, i64 %orr_signext, i64 %ref_orr_signext)
  %orn_signext = call i64 @orn_signext(i64 %a, i1 signext %bit)
  %ref_orn_signext = call i64 @ref_orn_signext(i64 %a, i1 signext %bit)
  call void @compare(ptr %failures, ptr @name_orn_signext, i64 %orn_signext, i64 %ref_orn_signext)
  ret void
}

define i32 @main() {
entry:
  %failures = alloca i32
  store i32 0, ptr %failures
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i1, %outer_next ]
  %pa = getelementptr [8 x i64], ptr @values, i64 0, i64 %i
  %a = load i64, ptr %pa
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j1, %inner ]
  %pb = getelementptr [8 x i64], ptr @values, i64 0, i64 %j
  %b = load i64, ptr %pb
  call void @pair(ptr %failures, i64 %a, i64 %b)
  %j1 = add i64 %j, 1
  %inner_done = icmp eq i64 %j1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %i1 = add i64 %i, 1
  %outer_done = icmp eq i64 %i1, 8
  br i1 %outer_done, label %exit, label %outer
exit:
  %r = load i32, ptr %failures
  ret i32 %r
}
