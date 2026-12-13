; LLVM's x86-64 SysV C and regular fastcc ignore inreg on these boundaries.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

%pair = type { i64, i64 }

define inreg i128 @integer_value(i128 inreg %x) {
  ret i128 %x
}

define fastcc inreg ptr @pointer_value(ptr inreg %x) {
  ret ptr %x
}

define inreg half @half_value(half inreg %x) {
  ret half %x
}

define fastcc inreg bfloat @bfloat_value(bfloat inreg %x) {
  ret bfloat %x
}

define inreg float @float_value(float inreg %x) {
  ret float %x
}

define fastcc inreg double @double_value(double inreg %x) {
  ret double %x
}

define inreg x86_fp80 @extended_value(x86_fp80 inreg %x) {
  ret x86_fp80 %x
}

define fastcc inreg <4 x i32> @vector_value(<4 x i32> inreg %x) {
  ret <4 x i32> %x
}

define void @write_pair(ptr sret(%pair) inreg %out, i64 inreg %a, i64 %b) {
  store i64 %a, ptr %out
  %last = getelementptr %pair, ptr %out, i32 0, i32 1
  store i64 %b, ptr %last
  ret void
}

define inreg ptr @return_pointer(ptr %x, ptr %out) {
  call void @write_pair(ptr sret(%pair) inreg %out, i64 inreg 1, i64 2)
  %r = call fastcc inreg ptr @pointer_value(ptr inreg %x)
  ret ptr %r
}
