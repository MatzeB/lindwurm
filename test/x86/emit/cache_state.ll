target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @llvm.x86.sse2.pause()
declare void @llvm.x86.sse2.lfence()
declare void @llvm.x86.sse2.mfence()
declare void @llvm.x86.sse.sfence()
declare void @llvm.x86.sse2.clflush(ptr)
declare void @llvm.x86.clflushopt(ptr)
declare void @llvm.x86.clwb(ptr)
declare void @llvm.x86.cldemote(ptr)
declare void @llvm.x86.clzero(ptr)
declare void @llvm.x86.prefetchrs(ptr)
declare void @llvm.x86.serialize()
declare void @llvm.x86.wbinvd()
declare void @llvm.x86.wbnoinvd()
declare void @llvm.x86.sse.ldmxcsr(ptr)
declare void @llvm.x86.sse.stmxcsr(ptr)
declare void @llvm.x86.avx.vzeroupper()
declare void @llvm.x86.avx.vzeroall()
declare void @llvm.x86.sse3.monitor(ptr, i32, i32)
declare void @llvm.x86.sse3.mwait(i32, i32)
declare void @llvm.x86.monitorx(ptr, i32, i32)
declare void @llvm.x86.mwaitx(i32, i32, i32)
declare void @llvm.x86.umonitor(ptr)
declare i8 @llvm.x86.umwait(i32, i32, i32)
declare i8 @llvm.x86.tpause(i32, i32, i32)
declare <32 x i8> @llvm.x86.avx2.pshuf.b(<32 x i8>, <32 x i8>)

; The spin loop of a lock: the flag is loaded again after each PAUSE.
define void @spin(ptr %flag) {
entry:
  br label %loop

loop:
  %value = load i32, ptr %flag, align 4
  %free = icmp eq i32 %value, 0
  br i1 %free, label %done, label %wait

wait:
  call void @llvm.x86.sse2.pause()
  br label %loop

done:
  ret void
}

; Neither the store nor the second load moves across the PAUSE, and the
; second load is not the first one's value.
define i32 @pause_between(ptr %p, i32 %v) {
  %first = load i32, ptr %p, align 4
  call void @llvm.x86.sse2.pause()
  store i32 %v, ptr %p, align 4
  call void @llvm.x86.sse2.pause()
  %second = load i32, ptr %p, align 4
  %sum = add i32 %first, %second
  ret i32 %sum
}

; A PAUSE nothing depends on stays.
define void @pause_alone() {
  call void @llvm.x86.sse2.pause()
  call void @llvm.x86.sse2.pause()
  ret void
}

define void @fences(ptr %p, i32 %v) {
  store i32 %v, ptr %p, align 4
  call void @llvm.x86.sse.sfence()
  call void @llvm.x86.sse2.lfence()
  call void @llvm.x86.sse2.mfence()
  %w = load i32, ptr %p, align 4
  %x = add i32 %w, 1
  store i32 %x, ptr %p, align 4
  ret void
}

; Flushes take a folded address.
define void @flush(ptr %p, i64 %i) "target-features"="+clflushopt,+clwb,+cldemote" {
  %line = getelementptr inbounds [64 x i8], ptr %p, i64 %i
  call void @llvm.x86.sse2.clflush(ptr %line)
  %next = getelementptr inbounds i8, ptr %line, i64 64
  call void @llvm.x86.clflushopt(ptr %next)
  call void @llvm.x86.clwb(ptr %p)
  call void @llvm.x86.cldemote(ptr %next)
  ret void
}

; A flush of a line between a store to it and a load of it.
define i32 @flush_between(ptr %p, i32 %v) {
  store i32 %v, ptr %p, align 4
  call void @llvm.x86.sse2.clflush(ptr %p)
  %w = load i32, ptr %p, align 4
  ret i32 %w
}

define void @zero_line(ptr %p) "target-features"="+clzero" {
  %line = getelementptr inbounds i8, ptr %p, i64 128
  call void @llvm.x86.clzero(ptr %line)
  ret void
}

define void @prefetch_shared(ptr %p) "target-features"="+movrs" {
  %q = getelementptr inbounds i8, ptr %p, i64 256
  call void @llvm.x86.prefetchrs(ptr %q)
  ret void
}

define void @system() "target-features"="+serialize,+wbnoinvd" {
  call void @llvm.x86.serialize()
  call void @llvm.x86.wbinvd()
  call void @llvm.x86.wbnoinvd()
  ret void
}

; The control word through a stack slot and back to the caller's memory.
define i32 @mxcsr(ptr %p, i32 %control) {
  %slot = alloca i32, align 4
  store i32 %control, ptr %slot, align 4
  call void @llvm.x86.sse.ldmxcsr(ptr %slot)
  call void @llvm.x86.sse.stmxcsr(ptr %p)
  %read = load i32, ptr %p, align 4
  ret i32 %read
}

define void @mxcsr_vex(ptr %p) "target-features"="+avx" {
  call void @llvm.x86.sse.stmxcsr(ptr %p)
  %q = getelementptr inbounds i32, ptr %p, i64 1
  call void @llvm.x86.sse.ldmxcsr(ptr %q)
  ret void
}

; An XMM value stays in its register across vzeroupper, which keeps the low
; halves; LLVM spills it. The load after it is ordered by state.
define <2 x double> @vzeroupper_live(<2 x double> %a, <2 x double> %b, ptr %q) "target-features"="+avx" {
  %sum = fadd <2 x double> %a, %b
  call void @llvm.x86.avx.vzeroupper()
  %x = load <2 x double>, ptr %q, align 16
  %product = fmul <2 x double> %sum, %x
  ret <2 x double> %product
}

; A 256-bit value loaded before vzeroupper does not keep its register.
define void @ymm_across_vzeroupper(ptr %p, ptr %q) "target-features"="+avx2" {
  %a = load <32 x i8>, ptr %q, align 32
  call void @llvm.x86.avx.vzeroupper()
  %shuffled = call <32 x i8> @llvm.x86.avx2.pshuf.b(<32 x i8> %a, <32 x i8> %a)
  store <32 x i8> %shuffled, ptr %p, align 32
  ret void
}

; vzeroall clears the XMM registers too.
define <2 x double> @vzeroall_live(<2 x double> %a, <2 x double> %b, ptr %q) "target-features"="+avx" {
  %sum = fadd <2 x double> %a, %b
  call void @llvm.x86.avx.vzeroall()
  %x = load <2 x double>, ptr %q, align 16
  %product = fmul <2 x double> %sum, %x
  ret <2 x double> %product
}

; A 256-bit value computed after vzeroall leaves the upper halves dirty
; again: the return gets the inserted vzeroupper.
define void @vzeroall_then_ymm(ptr %p, ptr %q) "target-features"="+avx2" {
  call void @llvm.x86.avx.vzeroall()
  %a = load <32 x i8>, ptr %q, align 32
  %shuffled = call <32 x i8> @llvm.x86.avx2.pshuf.b(<32 x i8> %a, <32 x i8> %a)
  store <32 x i8> %shuffled, ptr %p, align 32
  ret void
}

; After the program's own vzeroupper or vzeroall the return needs none.
define void @ymm_then_vzeroupper(ptr %p, ptr %q) "target-features"="+avx2" {
  %a = load <32 x i8>, ptr %q, align 32
  %shuffled = call <32 x i8> @llvm.x86.avx2.pshuf.b(<32 x i8> %a, <32 x i8> %a)
  store <32 x i8> %shuffled, ptr %p, align 32
  call void @llvm.x86.avx.vzeroupper()
  ret void
}

define void @ymm_then_vzeroall(ptr %p, ptr %q) "target-features"="+avx2" {
  %a = load <32 x i8>, ptr %q, align 32
  %shuffled = call <32 x i8> @llvm.x86.avx2.pshuf.b(<32 x i8> %a, <32 x i8> %a)
  store <32 x i8> %shuffled, ptr %p, align 32
  call void @llvm.x86.avx.vzeroall()
  ret void
}

define void @monitor_wait(ptr %p, i32 %extensions, i32 %hints) "target-features"="+sse3" {
  call void @llvm.x86.sse3.monitor(ptr %p, i32 %extensions, i32 %hints)
  call void @llvm.x86.sse3.mwait(i32 %extensions, i32 %hints)
  ret void
}

define void @monitorx_waitx(ptr %p, i32 %extensions, i32 %hints, i32 %clock) "target-features"="+mwaitx" {
  call void @llvm.x86.monitorx(ptr %p, i32 %extensions, i32 %hints)
  call void @llvm.x86.mwaitx(i32 %extensions, i32 %hints, i32 %clock)
  ret void
}

define i8 @user_wait(ptr %p, i32 %control, i64 %deadline) "target-features"="+waitpkg" {
  %high64 = lshr i64 %deadline, 32
  %high = trunc i64 %high64 to i32
  %low = trunc i64 %deadline to i32
  call void @llvm.x86.umonitor(ptr %p)
  %waited = call i8 @llvm.x86.umwait(i32 %control, i32 %high, i32 %low)
  %paused = call i8 @llvm.x86.tpause(i32 %control, i32 %high, i32 %low)
  %both = add i8 %waited, %paused
  ret i8 %both
}

; A branch on the timeout of TPAUSE.
define i32 @pause_until(i32 %control, i32 %high, i32 %low) "target-features"="+waitpkg" {
entry:
  %timeout = call i8 @llvm.x86.tpause(i32 %control, i32 %high, i32 %low)
  %expired = icmp ne i8 %timeout, 0
  br i1 %expired, label %late, label %early

late:
  ret i32 1

early:
  ret i32 2
}
