; Receives @pass's arguments as the 32-bit registers they are and prints
; them: -128 and 255 when the caller extended them as signext and zeroext.

@format = private constant [7 x i8] c"%d %d\0A\00"
@byte = private constant i8 -128

declare i32 @printf(ptr, ...)
declare void @pass(ptr, i8)

define void @show(i32 %signed, i32 %unsigned) {
  %r = call i32 (ptr, ...) @printf(ptr @format, i32 %signed, i32 %unsigned)
  ret void
}

define i32 @main() {
  call void @pass(ptr @byte, i8 -1)
  ret i32 0
}
