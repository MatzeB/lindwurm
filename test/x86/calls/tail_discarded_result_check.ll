target triple = "x86_64-unknown-linux-gnu"

@.fill = private unnamed_addr constant [10 x i8] c"tail fill\00"
@.notail = private unnamed_addr constant [12 x i8] c"notail fill\00"
@.returns = private unnamed_addr constant [15 x i8] c"scalar returns\00"
@calls = internal global i32 0
@buf = internal global [5 x i8] c"abcde"

declare i32 @puts(ptr)
declare void @fill(ptr, i64)
declare void @fill_notail(ptr, i64)
declare void @discard_ptr(ptr)
declare void @discard_int()
declare void @discard_x87()
declare i64 @return_independent()

define ptr @identity(ptr %p) {
  %before = load i32, ptr @calls
  %after = add i32 %before, 1
  store i32 %after, ptr @calls
  ret ptr %p
}

define i64 @number() {
  %before = load i32, ptr @calls
  %after = add i32 %before, 1
  store i32 %after, ptr @calls
  ret i64 100
}

define x86_fp80 @long_double() {
  %before = load i32, ptr @calls
  %after = add i32 %before, 1
  store i32 %after, ptr @calls
  ret x86_fp80 0xK3FFF8000000000000000
}

define internal i32 @check(i1 %correct, ptr %name) {
  br i1 %correct, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %start = getelementptr i8, ptr @buf, i64 1
  call void @fill(ptr %start, i64 3)
  %a = load i32, ptr @buf, align 1
  %a_ok = icmp eq i32 %a, 1515870817
  %first = call i32 @check(i1 %a_ok, ptr @.fill)
  %end = getelementptr i8, ptr @buf, i64 4
  call void @fill_notail(ptr %end, i64 1)
  %b = load i8, ptr %end, align 1
  %b_ok = icmp eq i8 %b, 90
  %second = call i32 @check(i1 %b_ok, ptr @.notail)
  call void @discard_ptr(ptr @buf)
  call void @discard_int()
  call void @discard_x87()
  %constant = call i64 @return_independent()
  %count = load i32, ptr @calls
  %count_ok = icmp eq i32 %count, 4
  %constant_ok = icmp eq i64 %constant, 42
  %both = and i1 %count_ok, %constant_ok
  %third = call i32 @check(i1 %both, ptr @.returns)
  %two = add i32 %first, %second
  %failed = add i32 %two, %third
  ret i32 %failed
}
