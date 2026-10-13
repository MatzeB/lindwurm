; Thread-local variables through TLS descriptors, which Fuchsia uses by
; default (-mtls-dialect=gnu2 or llc's -enable-tlsdesc elsewhere): code for a
; shared library calls the function in a variable's descriptor, which returns
; the variable's offset from the thread pointer and keeps every register but
; RAX and the flags. A "PIC Level" without "PIE Level" makes this a shared
; library, so @gd is reached with general dynamic and the internal variables
; with local dynamic, one call for the module's block.

target triple = "x86_64-unknown-fuchsia"

@gd = thread_local global i32 5, align 4
@ld = internal thread_local global i64 100, align 8
@ld_array = internal thread_local global [4 x i32] zeroinitializer, align 16
@vec = thread_local global <8 x i32> zeroinitializer, align 32
@ie = thread_local(initialexec) global i32 7, align 4

; The offset as the base of a %fs: address.
define i32 @gd_load() {
  %v = load i32, ptr @gd
  ret i32 %v
}

; The address itself: the offset plus %fs:0.
define ptr @gd_address() {
  ret ptr @gd
}

; One call for the block serves both variables; the thread pointer is the
; segment, the variable's offset in the block the displacement, and an index
; still fits.
define i64 @ld_sum(i64 %i) {
  %a = load i64, ptr @ld
  %j = and i64 %i, 3
  %slot = getelementptr [4 x i32], ptr @ld_array, i64 0, i64 %j
  %b = load i32, ptr %slot
  %b.64 = sext i32 %b to i64
  %s = add i64 %a, %b.64
  ret i64 %s
}

; Initial exec, as declared, needs no call.
define i32 @ie_load() {
  %v = load i32, ptr @ie
  ret i32 %v
}

define ptr @ld_address() {
  ret ptr @ld_array
}

; A YMM value lives across the call for @gd: the call keeps it, so no
; vzeroupper goes in front of it, only in front of the return.
define void @ymm_across(i32 %x) #0 {
  %v = load <8 x i32>, ptr @vec
  %w = add <8 x i32> %v, %v
  store i32 %x, ptr @gd
  store <8 x i32> %w, ptr @vec
  ret void
}

attributes #0 = { "target-features"="+avx2" }

!llvm.module.flags = !{!0}
!0 = !{i32 8, !"PIC Level", i32 2}
