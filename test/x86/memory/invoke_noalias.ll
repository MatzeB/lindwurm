; The result of an invoked `noalias` function, operator new[] in a function
; with cleanups, is a fresh object, as LLVM's isNoAliasCall() takes invokes
; too: the store into it lies between the two constant stores to %pair,
; which merge into one 8-byte store (invoke_noalias_asm.mi).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare noalias nonnull ptr @_Znam(i64)
declare void @use(ptr, ptr)
declare i32 @__gxx_personality_v0(...)

define void @invoked_new(i64 %n, i32 %v) personality ptr @__gxx_personality_v0 {
entry:
  %pair = alloca [2 x i32], align 8
  %array = invoke ptr @_Znam(i64 %n)
          to label %cont unwind label %pad
cont:
  store i32 1, ptr %pair, align 8
  store i32 %v, ptr %array, align 4
  %second = getelementptr inbounds nuw i8, ptr %pair, i64 4
  store i32 2, ptr %second, align 4
  call void @use(ptr %pair, ptr %array)
  ret void
pad:
  %lp = landingpad { ptr, i32 } cleanup
  resume { ptr, i32 } %lp
}
