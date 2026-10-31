target triple = "x86_64-unknown-linux-gnu"
@name = private constant [11 x i8] c"call kinds\00"
declare i32 @puts(ptr)
declare i32 @calls(i32, ptr)
declare i32 @ordinary(i32)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %result = call i32 @calls(i32 16909060, ptr @ordinary)
  %ok = icmp eq i32 %result, 100860417
  %failures = call i32 @check(i1 %ok, ptr @name)
  ret i32 %failures
}
