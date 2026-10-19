target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@input = global [8 x i64] [i64 4294967297, i64 -1, i64 2147483648, i64 4295032833, i64 2147483647, i64 -4294967298, i64 1311768467750121217, i64 -9223372036854775808], align 1
@expected = constant [8 x i32] [i32 1, i32 1, i32 0, i32 131073, i32 1, i32 4, i32 -54731263, i32 0], align 4
@out = global [8 x i32] zeroinitializer, align 1
@out2 = global [8 x i32] zeroinitializer, align 1
@wide = global [4 x i64] zeroinitializer, align 1
@small = constant [4 x i64] [i64 0, i64 65536, i64 65537, i64 1073741823], align 1
@small_expected = constant [4 x i32] [i32 0, i32 0, i32 131073, i32 -2147483647], align 4
@bad = constant [18 x i8] c"square lane error\00"
declare void @square2(ptr, ptr)
declare void @square4(ptr, ptr)
declare void @square8(ptr, ptr)
declare void @square_users(ptr, ptr, ptr)
declare void @square_full_use(ptr, ptr, ptr)
declare i32 @puts(ptr)

define i32 @check(i1 %ok) {
  br i1 %ok, label %good, label %bad
good:
  ret i32 0
bad:
  %ignored = call i32 @puts(ptr @bad)
  ret i32 1
}

define i32 @lanes(ptr %result, ptr %expected, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %errors = phi i32 [ 0, %entry ], [ %sum, %loop ]
  %p = getelementptr i32, ptr %result, i64 %i
  %q = getelementptr i32, ptr %expected, i64 %i
  %v = load i32, ptr %p, align 1
  %w = load i32, ptr %q, align 4
  %ok = icmp eq i32 %v, %w
  %error = call i32 @check(i1 %ok)
  %sum = add i32 %errors, %error
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret i32 %sum
}

define i32 @main() {
  call void @square2(ptr @input, ptr @out)
  %e2 = call i32 @lanes(ptr @out, ptr @expected, i64 2)
  call void @square4(ptr @input, ptr @out)
  %e4 = call i32 @lanes(ptr @out, ptr @expected, i64 4)
  call void @square8(ptr @input, ptr @out)
  %e8 = call i32 @lanes(ptr @out, ptr @expected, i64 8)
  call void @square_users(ptr @small, ptr @out, ptr @out2)
  %eu = call i32 @lanes(ptr @out, ptr @small_expected, i64 4)
  %ev = call i32 @lanes(ptr @out2, ptr @small_expected, i64 4)
  call void @square_full_use(ptr @input, ptr @out, ptr @wide)
  %ef = call i32 @lanes(ptr @out, ptr @expected, i64 4)
  %p0 = getelementptr i64, ptr @wide, i64 0
  %w0 = load i64, ptr %p0, align 1
  %c0 = icmp eq i64 %w0, 8589934593
  %ew0 = call i32 @check(i1 %c0)
  %p1 = getelementptr i64, ptr @wide, i64 1
  %w1 = load i64, ptr %p1, align 1
  %c1 = icmp eq i64 %w1, 1
  %ew1 = call i32 @check(i1 %c1)
  %p2 = getelementptr i64, ptr @wide, i64 2
  %w2 = load i64, ptr %p2, align 1
  %c2 = icmp eq i64 %w2, 4611686018427387904
  %ew2 = call i32 @check(i1 %c2)
  %p3 = getelementptr i64, ptr @wide, i64 3
  %w3 = load i64, ptr %p3, align 1
  %c3 = icmp eq i64 %w3, 562962838454273
  %ew3 = call i32 @check(i1 %c3)
  %sum0 = add i32 0, %e2
  %sum1 = add i32 %sum0, %e4
  %sum2 = add i32 %sum1, %e8
  %sum3 = add i32 %sum2, %eu
  %sum4 = add i32 %sum3, %ev
  %sum5 = add i32 %sum4, %ef
  %sum6 = add i32 %sum5, %ew0
  %sum7 = add i32 %sum6, %ew1
  %sum8 = add i32 %sum7, %ew2
  %sum9 = add i32 %sum8, %ew3
  ret i32 %sum9
}
