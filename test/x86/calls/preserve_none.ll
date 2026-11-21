; preserve_nonecc on x86-64, as LLVM 23's CC_X86_64_Preserve_None assigns
; it: i32, i64 and pointers in R12, R13, R14, R15, RDI, RSI, RDX, RCX, R8,
; R9, R11, RAX; narrower integers through C's rules (EDI, ESI, ... still
; free); floats, vectors and results as C; byval on the stack. Only RBP is
; callee-saved. Each function's comment says where llc 23 -O2 has its
; arguments.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @use(i64)
declare void @use_i32(i32)
declare void @use_i8(i8)
declare void @use_double(double)
declare void @use_vector(<4 x float>)
declare void @c_function()
declare preserve_nonecc void @pn_function()
declare preserve_nonecc i64 @pn_many(i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64)

; The twelve registers, then 8(%rsp) and 16(%rsp).
define preserve_nonecc void @twelve_then_stack(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, i64 %a8, i64 %a9, i64 %a10, i64 %a11, i64 %a12, i64 %a13) {
  call void @use(i64 %a0)
  call void @use(i64 %a4)
  call void @use(i64 %a10)
  call void @use(i64 %a11)
  call void @use(i64 %a12)
  call void @use(i64 %a13)
  ret void
}

; i8 in EDI and i16 in ESI (C's rules), i32 in R12D, the pointer in R13.
define preserve_nonecc void @narrow(i8 %a, i16 %b, i32 %c, ptr %d) {
  call void @use_i8(i8 %a)
  %b32 = zext i16 %b to i32
  call void @use_i32(i32 %b32)
  call void @use_i32(i32 %c)
  %di = ptrtoint ptr %d to i64
  call void @use(i64 %di)
  ret void
}

; After R12 to R15 and RDI, the i8 takes ESI and the i64 RDX.
define preserve_nonecc i64 @narrow_after_five(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i8 %b, i64 %c) {
  %x = zext i8 %b to i64
  %r = add i64 %x, %c
  ret i64 %r
}

; Six i8 in EDI to R9D, the seventh at 8(%rsp), the i64 in R12.
define preserve_nonecc i64 @bytes(i8 %b0, i8 %b1, i8 %b2, i8 %b3, i8 %b4, i8 %b5, i8 %b6, i64 %c) {
  %x = zext i8 %b6 to i64
  %y = zext i8 %b5 to i64
  %r = add i64 %x, %c
  %r2 = add i64 %r, %y
  ret i64 %r2
}

; An i128 takes R13 and R14, each word for itself.
define preserve_nonecc i64 @wide(i64 %x, i128 %a) {
  %t = trunc i128 %a to i64
  %s = lshr i128 %a, 64
  %h = trunc i128 %s to i64
  %r = xor i64 %t, %h
  %r2 = xor i64 %r, %x
  ret i64 %r2
}

; With no register left, 8(%rsp) for the i64 and 24(%rsp) and 32(%rsp)
; for the i128, aligned to 16 bytes.
define preserve_nonecc i64 @wide_stack(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, i64 %a8, i64 %a9, i64 %a10, i64 %a11, i64 %y, i128 %x) {
  %t = trunc i128 %x to i64
  %s = lshr i128 %x, 64
  %h = trunc i128 %s to i64
  %r = xor i64 %t, %h
  %r2 = xor i64 %r, %y
  ret i64 %r2
}

; XMM0, XMM1 and XMM2 as in C, the i64 in R12.
define preserve_nonecc void @floating(double %a, float %b, <4 x float> %v, i64 %x) {
  call void @use_double(double %a)
  call void @use_vector(<4 x float> %v)
  call void @use(i64 %x)
  ret void
}

; Results as in C: RAX, then RDX.
define preserve_nonecc { i64, i64 } @pair(i64 %a, i64 %b) {
  %r0 = insertvalue { i64, i64 } undef, i64 %b, 0
  %r1 = insertvalue { i64, i64 } %r0, i64 %a, 1
  ret { i64, i64 } %r1
}

; Struct members in R12 and R13, array members in R14D and R15D.
define preserve_nonecc void @aggregates({ i64, i64 } %a, [2 x i32] %b) {
  %x = extractvalue { i64, i64 } %a, 1
  %y = extractvalue [2 x i32] %b, 1
  call void @use(i64 %x)
  call void @use_i32(i32 %y)
  ret void
}

%big = type { i64, i64, i64, i64 }

; The sret pointer in R12, returned in RAX.
define preserve_nonecc void @sret(ptr sret(%big) %p, i64 %a) {
  store i64 %a, ptr %p
  ret void
}

; A result too large for registers: the hidden pointer in R12.
define preserve_nonecc %big @memory_result(i64 %a) {
  %r = insertvalue %big zeroinitializer, i64 %a, 0
  ret %big %r
}

; byval at 8(%rsp), before the registers: R12 and R13 for the others.
define preserve_nonecc void @byval(i64 %a, ptr byval(%big) %p, i64 %b) {
  %q = getelementptr i8, ptr %p, i64 8
  %v = load i64, ptr %q
  call void @use(i64 %v)
  call void @use(i64 %a)
  call void @use(i64 %b)
  ret void
}

; A C function's values survive a C call in R12 and R13 for free.
define preserve_nonecc i64 @calls_c(i64 %a, i64 %b) {
  call void @c_function()
  %r = add i64 %a, %b
  ret i64 %r
}

; A preserve_none callee keeps RBP alone: the C caller saves RBX and R12
; to R15 for its own caller and spills what lives across the call.
define i64 @c_calls_pn(i64 %a, i64 %b) {
  call preserve_nonecc void @pn_function()
  %r = add i64 %a, %b
  ret i64 %r
}

; A preserve_none caller saves nothing but what it puts in RBP.
define preserve_nonecc i64 @pn_calls_pn(i64 %a, i64 %b) {
  call preserve_nonecc void @pn_function()
  %r = add i64 %a, %b
  ret i64 %r
}

; Clobbering every callee-saved register of C saves RBP alone.
define preserve_nonecc void @clobbers() {
  call void asm sideeffect "", "~{rbx},~{r12},~{r13},~{r14},~{r15},~{rbp}"()
  ret void
}

; A C function cannot jump to a preserve_none one, which need not keep
; the RBX and R12 to R15 its caller expects back: the call stays a call.
define void @c_tail_calls_pn() {
  tail call preserve_nonecc void @pn_function()
  ret void
}

; The other way round it can: C's callee keeps more than RBP.
define preserve_nonecc void @pn_tail_calls_c() {
  tail call void @c_function()
  ret void
}

; A caller's view: the arguments go to R12 ... RAX and two stack slots.
define i64 @c_passes_many(i64 %x) {
  %r = call preserve_nonecc i64 @pn_many(i64 %x, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8, i64 9, i64 10, i64 11, i64 12, i64 13)
  %s = add i64 %r, %x
  ret i64 %s
}

; With unwind tables, `unreachable` keeps the caller's RBP alone.
define preserve_nonecc void @trap(i64 %a) #0 {
  call void @use(i64 %a)
  unreachable
}

attributes #0 = { uwtable }
