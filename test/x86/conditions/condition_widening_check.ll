; Runs condition_widening.ll's functions and prints their results, for
; comparison with llc's build.

@format = private constant [5 x i8] c"%ld\0A\00"
@values = private constant [6 x i32] [i32 9, i32 -3, i32 5, i32 6, i32 100, i32 -7]

declare i32 @printf(ptr, ...)
declare i64 @shifted(i64, i64)
declare i32 @negated(i32)
declare i32 @two(i32, i32, i32)
declare i32 @in_loop(ptr, i32)
declare i32 @count_below_wide(ptr, ptr, i32)

define void @print(i64 %v) {
  %r = call i32 (ptr, ...) @printf(ptr @format, i64 %v)
  ret void
}

define i32 @main() {
  %buffer = alloca [6 x i32]
  %limit = alloca i16
  %a = call i64 @shifted(i64 3, i64 3)
  call void @print(i64 %a)
  %b = call i64 @shifted(i64 3, i64 4)
  call void @print(i64 %b)
  %c = call i32 @negated(i32 0)
  %c.64 = sext i32 %c to i64
  call void @print(i64 %c.64)
  %d = call i32 @negated(i32 8)
  %d.64 = sext i32 %d to i64
  call void @print(i64 %d.64)
  %e = call i32 @two(i32 1, i32 5, i32 2)
  %e.64 = sext i32 %e to i64
  call void @print(i64 %e.64)
  %f = call i32 @in_loop(ptr @values, i32 6)
  %f.64 = sext i32 %f to i64
  call void @print(i64 %f.64)
  call void @llvm.memcpy.p0.p0.i64(ptr %buffer, ptr @values, i64 24, i1 false)
  store i16 -2, ptr %limit
  %g = call i32 @count_below_wide(ptr %buffer, ptr %limit, i32 6)
  %g.64 = sext i32 %g to i64
  call void @print(i64 %g.64)
  %h = load i32, ptr %buffer
  %h.64 = sext i32 %h to i64
  call void @print(i64 %h.64)
  ret i32 0
}

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
