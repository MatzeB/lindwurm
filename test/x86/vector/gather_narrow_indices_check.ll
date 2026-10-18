; Compare both bounded gather shapes with scalar, volatile table lookups.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@table = internal global [131072 x i32] zeroinitializer
@a = internal global [13 x i16] [i16 0, i16 -1, i16 -32768, i16 32767, i16 -1, i16 1, i16 17, i16 255, i16 32767, i16 511, i16 9, i16 13, i16 -32768]
@b = internal global [13 x i16] [i16 -1, i16 0, i16 32767, i16 -32768, i16 0, i16 -1, i16 255, i16 17, i16 -32768, i16 9, i16 511, i16 13, i16 32767]
@out = internal global [8 x i32] zeroinitializer
@permutation = private constant [4 x i64] [i64 0, i64 4, i64 12, i64 8]
@failures = internal global i32 0
@name = private constant [18 x i8] c"gather difference\00"
declare i32 @puts(ptr)
declare void @gather_difference(ptr, ptr, ptr, ptr)
declare void @gather_sparse_difference(ptr, ptr, ptr, ptr)
define internal void @check(i1 %ok) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr @name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}
define internal void @compare(i64 %lane, i64 %index, ptr %base) {
entry:
  %ap = getelementptr i16, ptr @a, i64 %index
  %bp = getelementptr i16, ptr @b, i64 %index
  %av = load volatile i16, ptr %ap
  %bv = load volatile i16, ptr %bp
  %ax = zext i16 %av to i64
  %bx = zext i16 %bv to i64
  %diff = sub i64 %ax, %bx
  %tp = getelementptr i32, ptr %base, i64 %diff
  %want = load volatile i32, ptr %tp
  %op = getelementptr i32, ptr @out, i64 %lane
  %actual = load i32, ptr %op
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok)
  ret void
}
define i32 @main() {
entry:
  br label %init
init:
  %i = phi i64 [0, %entry], [%next, %init]
  %small = trunc i64 %i to i32
  %product = mul i32 %small, 37
  %value = xor i32 %product, -123456
  %p = getelementptr i32, ptr @table, i64 %i
  store i32 %value, ptr %p
  %next = add i64 %i, 1
  %initialized = icmp eq i64 %next, 131072
  br i1 %initialized, label %run, label %init
run:
  %base = getelementptr i32, ptr @table, i64 65536
  call void @gather_difference(ptr @a, ptr @b, ptr %base, ptr @out)
  br label %packed
packed:
  %lane = phi i64 [0, %run], [%next_lane, %packed]
  call void @compare(i64 %lane, i64 %lane, ptr %base)
  %next_lane = add i64 %lane, 1
  %packed_done = icmp eq i64 %next_lane, 8
  br i1 %packed_done, label %sparse_run, label %packed
sparse_run:
  call void @gather_sparse_difference(ptr @a, ptr @b, ptr %base, ptr @out)
  br label %sparse
sparse:
  %j = phi i64 [0, %sparse_run], [%next_j, %sparse]
  %pp = getelementptr i64, ptr @permutation, i64 %j
  %index = load i64, ptr %pp
  call void @compare(i64 %j, i64 %index, ptr %base)
  %next_j = add i64 %j, 1
  %sparse_done = icmp eq i64 %next_j, 4
  br i1 %sparse_done, label %done, label %sparse
done:
  %failed = load i32, ptr @failures
  ret i32 %failed
}
