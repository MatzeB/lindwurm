; The result of an invoked `noalias` function, operator new[] in a function
; with cleanups, is a fresh allocation, which no static alloca can equal,
; as LLVM's isNoAliasCall() takes invokes too: the compare folds to false.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare noalias nonnull ptr @_Znam(i64)
declare void @use(ptr, ptr)
declare i32 @__gxx_personality_v0(...)

define i1 @invoked_new(i64 %n) personality ptr @__gxx_personality_v0 {
entry:
  %local = alloca i32, align 4
  %array = invoke ptr @_Znam(i64 %n)
          to label %cont unwind label %pad
cont:
  call void @use(ptr %local, ptr %array)
  %same = icmp eq ptr %array, %local
  ret i1 %same
pad:
  %lp = landingpad { ptr, i32 } cleanup
  resume { ptr, i32 } %lp
}
