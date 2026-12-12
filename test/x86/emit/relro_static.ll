target triple = "x86_64-unknown-linux-gnu"

@printer = constant ptr @puts
@message = private unnamed_addr constant [6 x i8] c"relro\00"

declare i32 @puts(ptr)

define i32 @main() {
  %print = load volatile ptr, ptr @printer
  %printed = call i32 %print(ptr @message)
  ret i32 0
}
