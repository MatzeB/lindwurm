; The intrinsics that read and write processor state other than the caches and
; the vector registers: system_state_asm.mi shows their assembly and
; system_state_check.ll runs those that user code may run.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @llvm.x86.xgetbv(i32)
declare void @llvm.x86.xsetbv(i32, i32, i32)
declare void @llvm.x86.fxsave64(ptr)
declare void @llvm.x86.fxrstor64(ptr)
declare void @llvm.x86.xsave64(ptr, i32, i32)
declare void @llvm.x86.xsavec(ptr, i32, i32)
declare void @llvm.x86.xsaveopt64(ptr, i32, i32)
declare void @llvm.x86.xsaves(ptr, i32, i32)
declare void @llvm.x86.xrstor64(ptr, i32, i32)
declare void @llvm.x86.xrstors(ptr, i32, i32)
declare i64 @llvm.x86.rdfsbase.64()
declare i32 @llvm.x86.rdgsbase.32()
declare i64 @llvm.x86.rdgsbase.64()
declare void @llvm.x86.wrfsbase.32(i32)
declare void @llvm.x86.wrgsbase.64(i64)
declare i32 @llvm.x86.rdpkru()
declare void @llvm.x86.wrpkru(i32)
declare void @llvm.x86.ptwrite32(i32)
declare void @llvm.x86.ptwrite64(i64)
declare void @llvm.x86.invpcid(i32, ptr)
declare void @llvm.debugtrap()
declare void @llvm.x86.int(i8 immarg)
declare i64 @llvm.x86.urdmsr(i64)
declare void @llvm.x86.uwrmsr(i64, i64)
declare void @llvm.x86.clui()
declare void @llvm.x86.stui()
declare i8 @llvm.x86.testui()
declare void @llvm.x86.senduipi(i64)
declare i32 @llvm.x86.xbegin()
declare void @llvm.x86.xend()
declare void @llvm.x86.xabort(i8 immarg)
declare i32 @llvm.x86.xtest()
declare void @llvm.x86.xsusldtrk()
declare void @llvm.x86.xresldtrk()
declare void @llvm.x86.incsspq(i64)
declare i32 @llvm.x86.rdsspd(i32)
declare i64 @llvm.x86.rdsspq(i64)
declare void @llvm.x86.saveprevssp()
declare void @llvm.x86.rstorssp(ptr)
declare void @llvm.x86.setssbsy()
declare void @llvm.x86.clrssbsy(ptr)
declare void @llvm.x86.wrssd(i32, ptr)
declare void @llvm.x86.wrussq(i64, ptr)
declare i64 @llvm.x86.flags.read.u64()
declare void @llvm.x86.flags.write.u64(i64)
declare void @llvm.x86.directstore32(ptr, i32)
declare void @llvm.x86.directstore64(ptr, i64)
declare void @llvm.x86.movdir64b(ptr, ptr)
declare i8 @llvm.x86.enqcmd(ptr, ptr)
declare i8 @llvm.x86.enqcmds(ptr, ptr)
declare i8 @llvm.x86.movrsqi(ptr)
declare i64 @llvm.x86.movrsdi(ptr)
declare void @llvm.x86.aadd32(ptr, i32)
declare void @llvm.x86.axor64(ptr, i64)
declare i32 @llvm.x86.cmpccxadd32(ptr, i32, i32, i32 immarg)

define i64 @extended_control(i32 %register) {
  %value = call i64 @llvm.x86.xgetbv(i32 %register)
  ret i64 %value
}

; Two equal reads stay two, on their side of the store and the write.
define i64 @change_control(i64 %value, ptr %p) {
  %before = call i64 @llvm.x86.xgetbv(i32 0)
  store i64 %value, ptr %p, align 8
  %high64 = lshr i64 %value, 32
  %high = trunc i64 %high64 to i32
  %low = trunc i64 %value to i32
  call void @llvm.x86.xsetbv(i32 0, i32 %high, i32 %low)
  %after = call i64 @llvm.x86.xgetbv(i32 0)
  %changed = xor i64 %before, %after
  ret i64 %changed
}

define void @discard_control() {
  %value = call i64 @llvm.x86.xgetbv(i32 1)
  ret void
}

; The save areas are the instructions' memory operands.
define void @legacy_area(ptr %p) "target-features"="+fxsr" {
  %area = getelementptr i8, ptr %p, i64 512
  call void @llvm.x86.fxsave64(ptr %area)
  call void @llvm.x86.fxrstor64(ptr %area)
  ret void
}

define void @extended_area(ptr %p, i32 %high, i32 %low) "target-features"="+xsave" {
  call void @llvm.x86.xsave64(ptr %p, i32 %high, i32 %low)
  ret void
}

define void @restore_area(ptr %p, i32 %high, i32 %low) "target-features"="+xsave" {
  call void @llvm.x86.xrstor64(ptr %p, i32 %high, i32 %low)
  ret void
}

define void @compact_areas(ptr %p, i64 %i) "target-features"="+xsavec,+xsaveopt,+xsaves" {
  %first = getelementptr i8, ptr %p, i64 %i
  call void @llvm.x86.xsavec(ptr %first, i32 0, i32 7)
  %second = getelementptr i8, ptr %first, i64 4096
  call void @llvm.x86.xsaveopt64(ptr %second, i32 0, i32 7)
  call void @llvm.x86.xsaves(ptr %p, i32 0, i32 7)
  call void @llvm.x86.xrstors(ptr %p, i32 0, i32 7)
  ret void
}

define i64 @thread_base() "target-features"="+fsgsbase" {
  %base = call i64 @llvm.x86.rdfsbase.64()
  ret i64 %base
}

; The base read back, and the one before the write.
define i64 @change_base(i64 %base, ptr %before) "target-features"="+fsgsbase" {
  %old = call i64 @llvm.x86.rdgsbase.64()
  call void @llvm.x86.wrgsbase.64(i64 %base)
  %new = call i64 @llvm.x86.rdgsbase.64()
  call void @llvm.x86.wrgsbase.64(i64 %old)
  store i64 %old, ptr %before, align 8
  ret i64 %new
}

define i32 @narrow_bases(i32 %base) "target-features"="+fsgsbase" {
  call void @llvm.x86.wrfsbase.32(i32 %base)
  %other = call i32 @llvm.x86.rdgsbase.32()
  ret i32 %other
}

define i32 @protection_keys(i32 %rights) {
  %old = call i32 @llvm.x86.rdpkru()
  %new = or i32 %old, %rights
  call void @llvm.x86.wrpkru(i32 %new)
  ret i32 %old
}

define void @trace(i32 %narrow, i64 %wide) "target-features"="+ptwrite" {
  call void @llvm.x86.ptwrite32(i32 %narrow)
  call void @llvm.x86.ptwrite64(i64 %wide)
  ret void
}

; INVPCID reads the whole register of its type.
define void @invalidate(i32 %kind, ptr %p) "target-features"="+invpcid" {
  %descriptor = getelementptr i8, ptr %p, i64 16
  call void @llvm.x86.invpcid(i32 %kind, ptr %descriptor)
  ret void
}

; A breakpoint, which returns: the stores stay on their sides of it.
define void @breakpoint(ptr %p) {
  store i32 1, ptr %p
  call void @llvm.debugtrap()
  store i32 2, ptr %p
  ret void
}

; Vector 3 has the encoding of a breakpoint.
define void @interrupts() {
  call void @llvm.x86.int(i8 3)
  call void @llvm.x86.int(i8 -128)
  ret void
}

define i64 @user_registers(i64 %a, i64 %b) "target-features"="+usermsr" {
  call void @llvm.x86.uwrmsr(i64 %a, i64 %b)
  %value = call i64 @llvm.x86.urdmsr(i64 %b)
  ret i64 %value
}

define i8 @user_interrupts(i64 %index) "target-features"="+uintr" {
  call void @llvm.x86.clui()
  call void @llvm.x86.senduipi(i64 %index)
  call void @llvm.x86.stui()
  %enabled = call i8 @llvm.x86.testui()
  ret i8 %enabled
}

; An abort goes on behind XBEGIN, with its status where a start has -1.
define i32 @transaction(ptr %p, i32 %value) "target-features"="+rtm" {
  %status = call i32 @llvm.x86.xbegin()
  %started = icmp eq i32 %status, -1
  br i1 %started, label %inside, label %out

inside:
  %old = load i32, ptr %p, align 4
  %taken = icmp eq i32 %old, 0
  br i1 %taken, label %commit, label %abort

abort:
  call void @llvm.x86.xabort(i8 -1)
  br label %commit

commit:
  store i32 %value, ptr %p, align 4
  call void @llvm.x86.xend()
  br label %out

out:
  ret i32 %status
}

define i1 @in_transaction() "target-features"="+rtm" {
  %test = call i32 @llvm.x86.xtest()
  %inside = icmp ne i32 %test, 0
  ret i1 %inside
}

define i32 @untracked_load(ptr %p) "target-features"="+tsxldtrk" {
  call void @llvm.x86.xsusldtrk()
  %value = load i32, ptr %p, align 4
  call void @llvm.x86.xresldtrk()
  ret i32 %value
}

; RDSSP leaves its operand as it is without a shadow stack.
define i64 @shadow_pointer(i64 %none) {
  %pointer = call i64 @llvm.x86.rdsspq(i64 %none)
  ret i64 %pointer
}

define i32 @shadow_pointer_low() {
  %pointer = call i32 @llvm.x86.rdsspd(i32 0)
  ret i32 %pointer
}

define void @shadow_stack(ptr %token, i64 %frames, i32 %value) {
  call void @llvm.x86.incsspq(i64 %frames)
  %next = getelementptr i8, ptr %token, i64 8
  call void @llvm.x86.rstorssp(ptr %next)
  call void @llvm.x86.saveprevssp()
  call void @llvm.x86.wrssd(i32 %value, ptr %token)
  call void @llvm.x86.wrussq(i64 %frames, ptr %next)
  call void @llvm.x86.setssbsy()
  call void @llvm.x86.clrssbsy(ptr %token)
  ret void
}

; Sets the flags of %set, reads them back and restores the old ones.
define i64 @change_flags(i64 %set) {
  %old = call i64 @llvm.x86.flags.read.u64()
  %new = or i64 %old, %set
  call void @llvm.x86.flags.write.u64(i64 %new)
  %read = call i64 @llvm.x86.flags.read.u64()
  call void @llvm.x86.flags.write.u64(i64 %old)
  ret i64 %read
}

define void @direct_stores(ptr %p, i32 %narrow, i64 %wide) "target-features"="+movdiri" {
  call void @llvm.x86.directstore32(ptr %p, i32 %narrow)
  %next = getelementptr i8, ptr %p, i64 8
  call void @llvm.x86.directstore64(ptr %next, i64 %wide)
  ret void
}

; The destination is an address in a register, the source a memory operand.
define void @direct_line(ptr %to, ptr %from) "target-features"="+movdir64b" {
  %line = getelementptr i8, ptr %from, i64 64
  call void @llvm.x86.movdir64b(ptr %to, ptr %line)
  ret void
}

define i1 @enqueue(ptr %to, ptr %from) "target-features"="+enqcmd" {
  %retry = call i8 @llvm.x86.enqcmd(ptr %to, ptr %from)
  %retry.system = call i8 @llvm.x86.enqcmds(ptr %to, ptr %from)
  %both = and i8 %retry, %retry.system
  %busy = icmp ne i8 %both, 0
  ret i1 %busy
}

define i64 @shared_loads(ptr %p) "target-features"="+movrs" {
  %byte = call i8 @llvm.x86.movrsqi(ptr %p)
  %next = getelementptr i8, ptr %p, i64 8
  %word = call i64 @llvm.x86.movrsdi(ptr %next)
  %wide = zext i8 %byte to i64
  %sum = add i64 %wide, %word
  ret i64 %sum
}

define void @remote_updates(ptr %p, i32 %narrow, i64 %wide) "target-features"="+raoint" {
  call void @llvm.x86.aadd32(ptr %p, i32 %narrow)
  %next = getelementptr i8, ptr %p, i64 8
  call void @llvm.x86.axor64(ptr %next, i64 %wide)
  ret void
}

; Adds where the memory is below %limit, unsigned; returns what it held.
define i32 @add_below(ptr %p, i32 %limit, i32 %amount) "target-features"="+cmpccxadd" {
  %old = call i32 @llvm.x86.cmpccxadd32(ptr %p, i32 %limit, i32 %amount, i32 2)
  ret i32 %old
}
