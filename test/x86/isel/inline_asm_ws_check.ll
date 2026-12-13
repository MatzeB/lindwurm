target triple = "x86_64-unknown-linux-gnu"

@symbol = private constant [22 x i8] c"inline asm Ws address\00"
declare i32 @symbol_with_offset()
declare i32 @symbol_without_offset()
declare i32 @puts(ptr)

define internal i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %with = call i32 @symbol_with_offset()
  %without = call i32 @symbol_without_offset()
  %a = icmp eq i32 %with, 97
  %b = icmp eq i32 %without, 5
  %ok = and i1 %a, %b
  %err = call i32 @check(i1 %ok, ptr @symbol)
  ret i32 %err
}
