target triple = "x86_64-apple-macosx11.0.0"

@message = private constant [3 x i8] c"hi\00", align 1
@answer = global i32 42, align 4

declare i32 @puts(ptr)

define i32 @main() {
  call i32 @puts(ptr @message)
  %value = load i32, ptr @answer
  ret i32 %value
}
