; Runs extension_folds.ll's functions on inputs either side of their
; extensions and prints what they compute, for comparison with llc's build.

@format = private constant [5 x i8] c"%ld\0A\00"
@letter = private constant [6 x i8] c"abcdef"
@seen = global i64 0

declare i32 @printf(ptr, ...)
declare i32 @load_and_index(ptr, ptr, i32)
declare i64 @extension_chain(ptr)
declare i32 @truncated_extension(i8)
declare void @tag(ptr)
declare void @around_zero(ptr)

define void @print(i64 %v) {
  %r = call i32 (ptr, ...) @printf(ptr @format, i64 %v)
  ret void
}

define void @a() {
  %s = load i64, ptr @seen
  %t = mul i64 %s, 3
  %u = add i64 %t, 1
  store i64 %u, ptr @seen
  ret void
}

define void @b() {
  %s = load i64, ptr @seen
  %t = mul i64 %s, 3
  %u = add i64 %t, 2
  store i64 %u, ptr @seen
  ret void
}

define void @c() {
  %s = load i64, ptr @seen
  %t = mul i64 %s, 3
  store i64 %t, ptr @seen
  ret void
}

define i32 @main() {
entry:
  %buffer = alloca [8 x i8]
  %word = alloca i32
  %byte = alloca i8
  %short = alloca i16
  store i32 3, ptr %word
  %base = getelementptr i8, ptr %buffer, i64 2
  store i64 -1, ptr %buffer
  %r1 = call i32 @load_and_index(ptr %word, ptr %base, i32 10)
  %r1.64 = sext i32 %r1 to i64
  call void @print(i64 %r1.64)
  %stored = load i64, ptr %buffer
  call void @print(i64 %stored)
  store i8 -100, ptr %byte
  %r2 = call i64 @extension_chain(ptr %byte)
  call void @print(i64 %r2)
  %r3 = call i32 @truncated_extension(i8 -7)
  %r3.64 = sext i32 %r3 to i64
  call void @print(i64 %r3.64)
  br label %tags

tags:
  %i = phi i32 [ -3, %entry ], [ %i.next, %tags ]
  %i.16 = trunc i32 %i to i16
  store i16 %i.16, ptr %short
  call void @tag(ptr %short)
  %i.8 = trunc i32 %i to i8
  store i8 %i.8, ptr %byte
  call void @around_zero(ptr %byte)
  %i.next = add i32 %i, 1
  %more = icmp slt i32 %i.next, 12
  br i1 %more, label %tags, label %done

done:
  %s = load i64, ptr @seen
  call void @print(i64 %s)
  ret i32 0
}
