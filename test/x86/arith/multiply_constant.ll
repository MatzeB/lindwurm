target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
define i64 @quotient53668(i64 %x) {
entry:
  %q = sdiv i64 %x, 53668
  ret i64 %q
}
define i64 @quotient52774(i64 %x) {
entry:
  %q = sdiv i64 %x, 52774
  ret i64 %q
}
