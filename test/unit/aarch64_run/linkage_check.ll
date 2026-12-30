target triple = "aarch64-unknown-linux-gnu"
$same = comdat any

define internal i32 @local() { ret i32 13 }
define linkonce_odr i32 @same() comdat { ret i32 11 }
declare i32 @other()
declare i32 @puts(ptr)

@failure = private constant [17 x i8] c"function linkage\00"

define internal i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %l = call i32 @local()
  %s = call i32 @same()
  %other = call i32 @other()
  %a = icmp eq i32 %l, 13
  %b = icmp eq i32 %s, 11
  %c = icmp eq i32 %other, 18
  %ab = and i1 %a, %b
  %ok = and i1 %ab, %c
  %result = call i32 @check(i1 %ok, ptr @failure)
  ret i32 %result
}
