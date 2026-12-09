target triple = "x86_64-unknown-linux-gnu"

@writable = global i32 1, section ".rodata.mixed"
@readonly = constant i32 2, section ".rodata.mixed"
@readonly2 = constant i64 3, section ".rodata.mixed"
@ordinary = constant i32 1, section ".rodata.ordinary"
@ordinary2 = constant i32 2, section ".rodata.ordinary"

define i32 @main() {
  store volatile i32 17, ptr @writable, align 4
  %read = load volatile i32, ptr @readonly, align 4
  %wrong = icmp ne i32 %read, 2
  %status = zext i1 %wrong to i32
  ret i32 %status
}
