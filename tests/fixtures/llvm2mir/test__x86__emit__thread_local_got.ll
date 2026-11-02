; A shared library built with -fno-plt: the module flag "RtLibUseGOT" calls
; __tls_get_addr through its GOT entry instead of the PLT.

target triple = "x86_64-unknown-linux-gnu"

@gd = thread_local global i32 5, align 4
@ld = internal thread_local global i32 1, align 4

define i32 @sum() {
  %a = load i32, ptr @gd
  %b = load i32, ptr @ld
  %s = add i32 %a, %b
  ret i32 %s
}

!llvm.module.flags = !{!0, !1}
!0 = !{i32 8, !"PIC Level", i32 2}
!1 = !{i32 7, !"RtLibUseGOT", i32 1}
