; llvm.frameaddress(0), as CPython's C-stack checks read it: the function
; keeps a frame pointer, and the address is RBP, where the caller's RBP is
; saved below the return address.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

declare ptr @llvm.frameaddress.p0(i32 immarg)

define ptr @current_frame() uwtable {
  %frame = call ptr @llvm.frameaddress.p0(i32 0)
  ret ptr %frame
}

; A local of the function lies below its frame address.
define ptr @frame_above_local(ptr %out) uwtable {
  %local = alloca i32, align 4
  store volatile i32 1, ptr %local, align 4
  store ptr %local, ptr %out, align 8
  %frame = call ptr @llvm.frameaddress.p0(i32 0)
  ret ptr %frame
}

; The frame record of a function this one calls holds this one's frame
; address.
define ptr @caller_frame(ptr %link) uwtable {
  %frame = call ptr @llvm.frameaddress.p0(i32 0)
  %inner = call ptr @current_frame()
  %saved = load ptr, ptr %inner, align 8
  store ptr %saved, ptr %link, align 8
  ret ptr %frame
}

; Unwinding passes through a function with a frame pointer: its callee
; sees one frame more than the caller does.
define i32 @through_frame(ptr %callee) uwtable {
  %frame = call ptr @llvm.frameaddress.p0(i32 0)
  %depth = call i32 %callee()
  %keep = ptrtoint ptr %frame to i64
  %low = trunc i64 %keep to i32
  %zero = and i32 %low, 0
  %result = add i32 %depth, %zero
  ret i32 %result
}
