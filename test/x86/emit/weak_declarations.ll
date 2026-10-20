; Symbols only declared here: an extern_weak function that the code calls
; only where its address is not null, as zstd's tracing hooks, needs `.weak`,
; or the link fails without a definition; a hidden declaration `.hidden`.
; llc writes both at the end of the module. weak_declarations_asm.mi holds
; the assembly.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@weak_variable = extern_weak hidden global i32

declare extern_weak i64 @hook(i32)
declare hidden void @hidden_function()
declare protected void @protected_function()

define i64 @call_hook(i32 %x) {
  %present = icmp ne ptr @hook, null
  br i1 %present, label %call, label %absent

call:
  %r = call i64 @hook(i32 %x)
  ret i64 %r

absent:
  ret i64 0
}

define ptr @calls() {
  call void @hidden_function()
  call void @protected_function()
  ret ptr @weak_variable
}
