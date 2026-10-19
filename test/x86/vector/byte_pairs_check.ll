; Scalar oracle and canaries for SSE2 byte-pair construction.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@output = global [18 x i8] zeroinitializer, align 16
@input = global [32 x i8] [i8 11, i8 48, i8 85, i8 122, i8 159, i8 196, i8 233, i8 14, i8 51, i8 88, i8 125, i8 162, i8 199, i8 236, i8 17, i8 54, i8 91, i8 128, i8 165, i8 202, i8 239, i8 20, i8 57, i8 94, i8 131, i8 168, i8 205, i8 242, i8 23, i8 60, i8 97, i8 134], align 16
@exhaustive = private constant [22 x i8] c"all byte combinations\00"
declare i32 @puts(ptr)
declare void @build8(ptr, ptr)
@expected_build8 = private constant [18 x i8] [i8 90, i8 11, i8 85, i8 159, i8 233, i8 51, i8 125, i8 199, i8 17, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90]
@name_build8 = private constant [7 x i8] c"build8\00"
declare void @build16(ptr, ptr)
@expected_build16 = private constant [18 x i8] [i8 90, i8 11, i8 85, i8 159, i8 233, i8 51, i8 125, i8 199, i8 17, i8 91, i8 165, i8 239, i8 57, i8 131, i8 205, i8 23, i8 97, i8 90]
@name_build16 = private constant [8 x i8] c"build16\00"
declare void @replace(i32, i32, ptr, ptr)
@expected_replace = private constant [18 x i8] [i8 90, i8 11, i8 48, i8 85, i8 122, i8 159, i8 196, i8 225, i8 151, i8 51, i8 88, i8 125, i8 162, i8 199, i8 236, i8 17, i8 54, i8 90]
@name_replace = private constant [8 x i8] c"replace\00"
declare void @sparse(i32, i32, ptr, ptr)
@expected_sparse = private constant [18 x i8] [i8 90, i8 0, i8 0, i8 0, i8 225, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 225, i8 151, i8 90]
@name_sparse = private constant [7 x i8] c"sparse\00"
declare void @overwrite(i32, i32, ptr, ptr)
@expected_overwrite = private constant [18 x i8] [i8 90, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 225, i8 151, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 90]
@name_overwrite = private constant [10 x i8] c"overwrite\00"
declare void @short(i32, i32, ptr, ptr)
@expected_short = private constant [18 x i8] [i8 90, i8 225, i8 151, i8 225, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90]
@name_short = private constant [6 x i8] c"short\00"
declare void @constant(i32, i32, ptr, ptr)
@expected_constant = private constant [18 x i8] [i8 90, i8 225, i8 159, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 42, i8 151, i8 90]
@name_constant = private constant [9 x i8] c"constant\00"
declare void @shared(i32, i32, ptr, ptr)
@expected_shared = private constant [18 x i8] [i8 90, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 225, i8 151, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 90]
@name_shared = private constant [7 x i8] c"shared\00"

define i32 @check(i1 %ok, ptr %name, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %unused = call i32 @puts(ptr %name)
  %next = add i32 %failures, 1
  ret i32 %next
pass:
  ret i32 %failures
}

define void @reset() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %p = getelementptr i8, ptr @output, i64 %i
  store i8 90, ptr %p, align 1
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 18
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @verify(ptr %expected, ptr %name, i32 %failures) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %all = phi i1 [ true, %entry ], [ %ok, %loop ]
  %ep = getelementptr i8, ptr %expected, i64 %i
  %op = getelementptr i8, ptr @output, i64 %i
  %e = load i8, ptr %ep, align 1
  %v = load i8, ptr %op, align 1
  %same = icmp eq i8 %e, %v
  %ok = and i1 %all, %same
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 18
  br i1 %done, label %exit, label %loop
exit:
  %result = call i32 @check(i1 %ok, ptr %name, i32 %failures)
  ret i32 %result
}

define i32 @main() {
entry:
  %out = getelementptr i8, ptr @output, i64 1
  call void @reset()
  call void @build8(ptr @input, ptr %out)
  %f0 = call i32 @verify(ptr @expected_build8, ptr @name_build8, i32 0)
  call void @reset()
  call void @build16(ptr @input, ptr %out)
  %f1 = call i32 @verify(ptr @expected_build16, ptr @name_build16, i32 %f0)
  call void @reset()
  call void @replace(i32 305420001, i32 4275878551, ptr @input, ptr %out)
  %f2 = call i32 @verify(ptr @expected_replace, ptr @name_replace, i32 %f1)
  call void @reset()
  call void @sparse(i32 305420001, i32 4275878551, ptr @input, ptr %out)
  %f3 = call i32 @verify(ptr @expected_sparse, ptr @name_sparse, i32 %f2)
  call void @reset()
  call void @overwrite(i32 305420001, i32 4275878551, ptr @input, ptr %out)
  %f4 = call i32 @verify(ptr @expected_overwrite, ptr @name_overwrite, i32 %f3)
  call void @reset()
  call void @short(i32 305420001, i32 4275878551, ptr @input, ptr %out)
  %f5 = call i32 @verify(ptr @expected_short, ptr @name_short, i32 %f4)
  call void @reset()
  call void @constant(i32 305420001, i32 4275878551, ptr @input, ptr %out)
  %f6 = call i32 @verify(ptr @expected_constant, ptr @name_constant, i32 %f5)
  call void @reset()
  call void @shared(i32 305420001, i32 4275878551, ptr @input, ptr %out)
  %f7 = call i32 @verify(ptr @expected_shared, ptr @name_shared, i32 %f6)
  %shared7 = getelementptr i8, ptr @input, i64 7
  %shared_value = load i8, ptr %shared7, align 1
  %shared_ok = icmp eq i8 %shared_value, 0
  %f8 = call i32 @check(i1 %shared_ok, ptr @name_shared, i32 %f7)
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  %all = phi i1 [ true, %entry ], [ %ok, %loop ]
  %a = or i32 %i, -1393623040
  %high = lshr i32 %i, 8
  %b = or i32 %high, -559087616
  call void @replace(i32 %a, i32 %b, ptr @input, ptr %out)
  %pair = getelementptr i8, ptr %out, i64 6
  %actual = load i16, ptr %pair, align 1
  %expected = trunc i32 %i to i16
  %same = icmp eq i16 %actual, %expected
  %ok = and i1 %all, %same
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 65536
  br i1 %done, label %exit, label %loop
exit:
  %result = call i32 @check(i1 %ok, ptr @exhaustive, i32 %f8)
  ret i32 %result
}
