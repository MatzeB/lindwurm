; Under "no-builtin-memcmp" and "no-builtins" (clang's -fno-builtin) the C
; library's functions are ordinary ones: memcmp and bcmp stay calls instead of
; being expanded, and sqrt is not inlined. no_builtin_check.ll counts the calls
; its own memcmp and bcmp receive.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @memcmp(ptr, ptr, i64)
declare i32 @bcmp(ptr, ptr, i64)
declare double @sqrt(double)

define i32 @expanded_memcmp(ptr %a, ptr %b) {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 8)
  ret i32 %r
}

define i32 @kept_memcmp(ptr %a, ptr %b) #0 {
  %r = call i32 @memcmp(ptr %a, ptr %b, i64 8)
  ret i32 %r
}

define i1 @kept_bcmp(ptr %a, ptr %b) #1 {
  %r = call i32 @bcmp(ptr %a, ptr %b, i64 4)
  %e = icmp eq i32 %r, 0
  ret i1 %e
}

; Only memcmp is turned off here: the square root is inlined.
define double @inlined_sqrt(double %x) #0 {
  %r = call double @sqrt(double %x)
  ret double %r
}

define double @kept_sqrt(double %x) #1 {
  %r = call double @sqrt(double %x)
  ret double %r
}

attributes #0 = { "no-builtin-memcmp" }
attributes #1 = { "no-builtins" }
