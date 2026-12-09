target triple = "x86_64-unknown-linux-gnu"

@failure0 = private unnamed_addr constant [26 x i8] c"explicit section readback\00"

@writable = global i32 1, section ".rodata.mixed"
@readonly = constant i32 2, section ".rodata.mixed"
@readonly2 = constant i64 3, section ".rodata.mixed"
@ordinary = constant i32 1, section ".rodata.ordinary"
@ordinary2 = constant i32 2, section ".rodata.ordinary"

declare i32 @puts(ptr)

define internal i32 @check(i1 %bad, ptr %message) {
  br i1 %bad, label %fail, label %pass
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  store volatile i32 17, ptr @writable, align 4
  %read = load volatile i32, ptr @readonly, align 4
  %wrong = icmp ne i32 %read, 2
  %status = call i32 @check(i1 %wrong, ptr @failure0)
  ret i32 %status
}
