target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

@failures = internal global i32 0
@disjoint_name = private constant [9 x i8] c"disjoint\00"
@overlap_name = private constant [8 x i8] c"overlap\00"
@partial_name = private constant [8 x i8] c"partial\00"
@left_name = private constant [5 x i8] c"left\00"
@right_name = private constant [6 x i8] c"right\00"

declare i32 @puts(ptr)
declare i64 @disjoint(i64, i64)
declare i64 @overlap(i64, i64)
declare i64 @partial_extent(i64, i64)
declare i64 @regions(i1, i32)
declare void @unused()

define internal void @check(i64 %actual, i64 %expected, ptr %name) {
  %ok = icmp eq i64 %actual, %expected
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  %a = call i64 @disjoint(i64 37, i64 5)
  call void @check(i64 %a, i64 42, ptr @disjoint_name)
  %b = call i64 @overlap(i64 37, i64 5)
  call void @check(i64 %b, i64 42, ptr @overlap_name)
  %c = call i64 @partial_extent(i64 37, i64 5)
  call void @check(i64 %c, i64 42, ptr @partial_name)
  %d = call i64 @regions(i1 true, i32 17)
  call void @check(i64 %d, i64 187, ptr @left_name)
  %e = call i64 @regions(i1 false, i32 19)
  call void @check(i64 %e, i64 247, ptr @right_name)
  call void @unused()
  %result = load i32, ptr @failures
  ret i32 %result
}
