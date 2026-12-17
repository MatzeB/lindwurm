target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define x86_fp80 @from_signed(i128 %x) {
  %r = sitofp i128 %x to x86_fp80
  ret x86_fp80 %r
}

define x86_fp80 @from_unsigned(i128 %x) {
  %r = uitofp i128 %x to x86_fp80
  ret x86_fp80 %r
}

define i128 @to_signed(x86_fp80 %x) {
  %r = fptosi x86_fp80 %x to i128
  ret i128 %r
}

define i128 @to_unsigned(x86_fp80 %x) {
  %r = fptoui x86_fp80 %x to i128
  ret i128 %r
}

; Through vectors, whose elements convert one by one.
define void @lanes(ptr %in, ptr %out) {
  %x = load <2 x i128>, ptr %in, align 16
  %r = sitofp <2 x i128> %x to <2 x x86_fp80>
  %a = extractelement <2 x x86_fp80> %r, i32 0
  %b = extractelement <2 x x86_fp80> %r, i32 1
  %sum = fadd x86_fp80 %a, %b
  store x86_fp80 %sum, ptr %out, align 16
  ret void
}
