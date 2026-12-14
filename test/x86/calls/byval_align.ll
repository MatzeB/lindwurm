target triple = "x86_64-unknown-linux-gnu"

%B32 = type { [4 x i64] }
%B64 = type { [8 x i64] }

declare fastcc i64 @probe_align(ptr byval(%B32) align 32, ptr byval(%B64) align 64)

define fastcc i64 @pass_aligned(ptr %a, ptr %b, i64 %n) {
  %space = alloca i8, i64 %n, align 16
  store volatile i8 7, ptr %space
  %value = call fastcc i64 @probe_align(ptr byval(%B32) align 32 %a, ptr byval(%B64) align 64 %b)
  %byte = load volatile i8, ptr %space
  %wide = zext i8 %byte to i64
  %result = add i64 %value, %wide
  ret i64 %result
}

define fastcc i64 @pass_aligned_fixed(ptr %a, ptr %b) {
  %value = call fastcc i64 @probe_align(ptr byval(%B32) align 32 %a, ptr byval(%B64) align 64 %b)
  ret i64 %value
}
