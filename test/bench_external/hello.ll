target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@message = private constant [6 x i8] c"hello\00"

declare i32 @puts(ptr)

define i32 @main() {
entry:
  %ignored = call i32 @puts(ptr @message)
  ret i32 0
}
