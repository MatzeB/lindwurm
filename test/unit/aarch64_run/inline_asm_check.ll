target triple = "aarch64-linux-gnu"
declare i64 @arithmetic(i64, i64)
declare i64 @ref_arithmetic(i64, i64)
declare i64 @replace(ptr, i64)
declare i64 @ref_replace(ptr, i64)
declare i64 @frame(i64)
declare i64 @ref_frame(i64)
declare i64 @current(i64)
declare i64 @ref_current(i64)
declare i32 @puts(ptr)
@pair = private constant [5 x i8] c"pair\00"
@mem = private constant [7 x i8] c"memory\00"
@link = private constant [3 x i8] c"lr\00"
@stack = private constant [3 x i8] c"sp\00"

define i32 @check(i64 %a, i64 %b, ptr %what) {
  %ok = icmp eq i64 %a, %b
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %what)
  ret i32 1
}

define i32 @main() {
  %p = alloca i64
  br label %loop
loop:
  %x = phi i64 [0, %0], [%next, %loop]
  %failures = phi i32 [0, %0], [%d, %loop]
  %y = mul i64 %x, -2246822519
  %a1 = call i64 @arithmetic(i64 %x, i64 %y)
  %b1 = call i64 @ref_arithmetic(i64 %x, i64 %y)
  %c1 = call i32 @check(i64 %a1, i64 %b1, ptr @pair)
  %a = add i32 %failures, %c1
  store i64 %x, ptr %p
  %a2 = call i64 @replace(ptr %p, i64 %y)
  store i64 %x, ptr %p
  %b2 = call i64 @ref_replace(ptr %p, i64 %y)
  %c2 = call i32 @check(i64 %a2, i64 %b2, ptr @mem)
  %b = add i32 %a, %c2
  %a3 = call i64 @frame(i64 %x)
  %b3 = call i64 @ref_frame(i64 %x)
  %c3 = call i32 @check(i64 %a3, i64 %b3, ptr @link)
  %c = add i32 %b, %c3
  %next = add i64 %x, 1
  %a4 = call i64 @current(i64 %next)
  %b4 = call i64 @ref_current(i64 %next)
  %c4 = call i32 @check(i64 %a4, i64 %b4, ptr @stack)
  %d = add i32 %c, %c4
  %more = icmp ult i64 %next, 53
  br i1 %more, label %loop, label %done
done:
  ret i32 %d
}
