@message = private constant [6 x i8] c"hello\00"

declare void @consume(ptr)

define ptr @rematerialize() {
entry:
  call void @consume(ptr @message)
  call void @consume(ptr @message)
  ret ptr @message
}
