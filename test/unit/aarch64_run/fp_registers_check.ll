target triple = "aarch64-linux-gnu"

; Called by @across in fp_spills_asm.mi. Destroy the upper half of
; Q8 as permitted by AAPCS64, and the original argument in Q0.
define void @work() {
  call void asm sideeffect "movi v0.16b, #0\0Amov v8.d[1], xzr", "~{v0}"()
  ret void
}

declare void @across()
declare i32 @puts(ptr)
@bad = private constant [23 x i8] c"Q8 spill or D8 restore\00"

define i32 @main() {
  ; Enter with a distinct value of the caller's D8. The check and setup
  ; share one asm so the harness cannot allocate between them.
  %ok = call i32 asm sideeffect "
    mov x9, #41
    fmov d8, x9
    mov x9, #17
    fmov d0, x9
    mov x9, #23
    mov v0.d[1], x9
    bl across
    fmov x9, d8
    cmp x9, #41
    fmov x9, d0
    ccmp x9, #17, #0, eq
    mov x9, v0.d[1]
    ccmp x9, #23, #0, eq
    cset w0, eq", "={x0},~{x9},~{v0},~{v8},~{lr},~{cc},~{memory}"()
  %good = icmp ne i32 %ok, 0
  br i1 %good, label %pass, label %fail
fail:
  call i32 @puts(ptr @bad)
  ret i32 1
pass:
  ret i32 0
}
