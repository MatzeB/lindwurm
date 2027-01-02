target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of call_tails.ll and its llc copy (`ref_`) on pairs of
; values and compares their results and the hash of the calls to `note`.

declare i32 @puts(ptr)
@text = global [8 x i8] c"text\00\00\00\00"
@other = global [8 x i8] c"other\00\00\00"
@acc = global i64 0
@values = private constant [8 x i64] [i64 0, i64 1, i64 2, i64 3, i64 5, i64 13, i64 31, i64 -1]

define void @note(ptr %s, ptr %t, i64 %k, i64 %i, i64 %b) {
  %a0 = load i64, ptr @acc
  %ps = ptrtoint ptr %s to i64
  %pt = ptrtoint ptr %t to i64
  %d = sub i64 %ps, %pt
  %h1 = mul i64 %a0, 31
  %h2 = add i64 %h1, %d
  %h3 = mul i64 %h2, 31
  %h4 = add i64 %h3, %k
  %h5 = mul i64 %h4, 31
  %h6 = add i64 %h5, %i
  %h7 = mul i64 %h6, 31
  %h8 = add i64 %h7, %b
  store i64 %h8, ptr @acc
  ret void
}

define void @compare(ptr %failures, ptr %name, i64 %ours, i64 %ref, i64 %ours_acc, i64 %ref_acc) {
  %same = icmp eq i64 %ours, %ref
  %same_acc = icmp eq i64 %ours_acc, %ref_acc
  %both = and i1 %same, %same_acc
  br i1 %both, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %f = load i32, ptr %failures
  %g = add i32 %f, 1
  store i32 %g, ptr %failures
  br label %done
done:
  ret void
}
declare i64 @errors_in_loop(i64, i64)
declare i64 @ref_errors_in_loop(i64, i64)
@name_errors_in_loop = private constant [15 x i8] c"errors_in_loop\00"
declare i64 @varied_args(i64, i64)
declare i64 @ref_varied_args(i64, i64)
@name_varied_args = private constant [12 x i8] c"varied_args\00"
declare i64 @stores_in_loop(i64, i64)
declare i64 @ref_stores_in_loop(i64, i64)
@name_stores_in_loop = private constant [15 x i8] c"stores_in_loop\00"
declare i64 @hot_body(i64, i64)
declare i64 @ref_hot_body(i64, i64)
@name_hot_body = private constant [9 x i8] c"hot_body\00"
declare i64 @nested_calls(i64, i64)
declare i64 @ref_nested_calls(i64, i64)
@name_nested_calls = private constant [13 x i8] c"nested_calls\00"

define void @pair(ptr %failures, i64 %a, i64 %b) {
  store i64 0, ptr @acc
  %errors_in_loop = call i64 @errors_in_loop(i64 %a, i64 %b)
  %acc_errors_in_loop = load i64, ptr @acc
  store i64 0, ptr @acc
  %ref_errors_in_loop = call i64 @ref_errors_in_loop(i64 %a, i64 %b)
  %ref_acc_errors_in_loop = load i64, ptr @acc
  call void @compare(ptr %failures, ptr @name_errors_in_loop, i64 %errors_in_loop, i64 %ref_errors_in_loop, i64 %acc_errors_in_loop, i64 %ref_acc_errors_in_loop)
  store i64 0, ptr @acc
  %varied_args = call i64 @varied_args(i64 %a, i64 %b)
  %acc_varied_args = load i64, ptr @acc
  store i64 0, ptr @acc
  %ref_varied_args = call i64 @ref_varied_args(i64 %a, i64 %b)
  %ref_acc_varied_args = load i64, ptr @acc
  call void @compare(ptr %failures, ptr @name_varied_args, i64 %varied_args, i64 %ref_varied_args, i64 %acc_varied_args, i64 %ref_acc_varied_args)
  store i64 0, ptr @acc
  %stores_in_loop = call i64 @stores_in_loop(i64 %a, i64 %b)
  %acc_stores_in_loop = load i64, ptr @acc
  store i64 0, ptr @acc
  %ref_stores_in_loop = call i64 @ref_stores_in_loop(i64 %a, i64 %b)
  %ref_acc_stores_in_loop = load i64, ptr @acc
  call void @compare(ptr %failures, ptr @name_stores_in_loop, i64 %stores_in_loop, i64 %ref_stores_in_loop, i64 %acc_stores_in_loop, i64 %ref_acc_stores_in_loop)
  store i64 0, ptr @acc
  %hot_body = call i64 @hot_body(i64 %a, i64 %b)
  %acc_hot_body = load i64, ptr @acc
  store i64 0, ptr @acc
  %ref_hot_body = call i64 @ref_hot_body(i64 %a, i64 %b)
  %ref_acc_hot_body = load i64, ptr @acc
  call void @compare(ptr %failures, ptr @name_hot_body, i64 %hot_body, i64 %ref_hot_body, i64 %acc_hot_body, i64 %ref_acc_hot_body)
  store i64 0, ptr @acc
  %nested_calls = call i64 @nested_calls(i64 %a, i64 %b)
  %acc_nested_calls = load i64, ptr @acc
  store i64 0, ptr @acc
  %ref_nested_calls = call i64 @ref_nested_calls(i64 %a, i64 %b)
  %ref_acc_nested_calls = load i64, ptr @acc
  call void @compare(ptr %failures, ptr @name_nested_calls, i64 %nested_calls, i64 %ref_nested_calls, i64 %acc_nested_calls, i64 %ref_acc_nested_calls)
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
  %jd = icmp eq i64 %j1, 8
  br i1 %jd, label %outer_next, label %inner
outer_next:
  %i1 = add i64 %i, 1
  %id = icmp eq i64 %i1, 8
  br i1 %id, label %done, label %outer
done:
  %n = load i32, ptr %failures
  ret i32 %n
}
