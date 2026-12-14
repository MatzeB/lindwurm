; Runs the functions of system_state.ll that user code may run on a machine with
; AVX: a failed check prints its name, and the exit status counts the
; failures. Each argument adds the functions of a feature, by the names of
; /proc/cpuinfo, of which the first seven characters are read: fsgsbase, ospke,
; movdiri, movdir64b.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @extended_control(i32)
declare void @legacy_area(ptr)
declare void @extended_area(ptr, i32, i32)
declare void @restore_area(ptr, i32, i32)
declare i64 @thread_base()
declare i64 @change_base(i64, ptr)
declare i32 @protection_keys(i32)
declare i64 @shadow_pointer(i64)
declare i64 @change_flags(i64)
declare void @direct_stores(ptr, i32, i64)
declare void @direct_line(ptr, ptr)
declare i32 @strncmp(ptr, ptr, i64)
declare i32 @puts(ptr)

@failures = internal global i32 0
@name_control = private constant [17 x i8] c"extended_control\00"
@name_legacy = private constant [12 x i8] c"legacy_area\00"
@name_saved = private constant [14 x i8] c"extended_area\00"
@name_restored = private constant [13 x i8] c"restore_area\00"
@name_thread = private constant [12 x i8] c"thread_base\00"
@name_base = private constant [12 x i8] c"change_base\00"
@name_keys = private constant [16 x i8] c"protection_keys\00"
@name_shadow = private constant [15 x i8] c"shadow_pointer\00"
@name_flags = private constant [13 x i8] c"change_flags\00"
@name_stores = private constant [14 x i8] c"direct_stores\00"
@name_line = private constant [12 x i8] c"direct_line\00"
@name_is_fsgsbase = private constant [8 x i8] c"fsgsbas\00"
@name_is_ospke = private constant [6 x i8] c"ospke\00"
@name_is_movdiri = private constant [8 x i8] c"movdiri\00"
@name_is_movdir64b = private constant [8 x i8] c"movdir6\00"

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %fail

fail:
  %printed = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures, align 4
  %next = add i32 %count, 1
  store i32 %next, ptr @failures, align 4
  br label %done

done:
  ret void
}

; XCR0 always enables the x87 state, on a machine with AVX the SSE and AVX
; states as well, and has no bits from 63 up.
define internal void @check_control() {
  %xcr0 = call i64 @extended_control(i32 0)
  %bits = and i64 %xcr0, -9223372036854775801
  %ok = icmp eq i64 %bits, 7
  call void @check(i1 %ok, ptr @name_control)
  ret void
}

; The x87 control word starts the legacy area, 512 bytes in.
define internal void @check_areas() {
  %area = alloca [4096 x i8], align 64
  call void @llvm.memset.p0.i64(ptr align 64 %area, i8 0, i64 4096, i1 false)
  call void @legacy_area(ptr %area)
  %legacy = getelementptr i8, ptr %area, i64 512
  %control = load i16, ptr %legacy, align 64
  %legacy.ok = icmp eq i16 %control, 895
  call void @check(i1 %legacy.ok, ptr @name_legacy)
; XSAVE of the x87 and SSE states marks those it wrote at byte 512.
  call void @llvm.memset.p0.i64(ptr align 64 %area, i8 0, i64 4096, i1 false)
  call void @extended_area(ptr %area, i32 0, i32 3)
  %saved = load i64, ptr %legacy, align 64
  %others = and i64 %saved, -4
  %mxcsr.at = getelementptr i8, ptr %area, i64 24
  %mxcsr = load i32, ptr %mxcsr.at, align 8
  %masks = and i32 %mxcsr, 8064
  %states.ok = icmp eq i64 %others, 0
  %mxcsr.ok = icmp eq i32 %masks, 8064
  %saved.ok = and i1 %states.ok, %mxcsr.ok
  call void @check(i1 %saved.ok, ptr @name_saved)
; Flush to zero set in the area is on after the restore, and off again.
  %flush = or i32 %mxcsr, 32768
  store i32 %flush, ptr %mxcsr.at, align 8
  call void @restore_area(ptr %area, i32 0, i32 2)
  %now = getelementptr i8, ptr %area, i64 2048
  call void @legacy_area(ptr %now)
  store i32 %mxcsr, ptr %mxcsr.at, align 8
  call void @restore_area(ptr %area, i32 0, i32 2)
  %now.at = getelementptr i8, ptr %now, i64 536
  %changed = load i32, ptr %now.at, align 8
  %restored.ok = icmp eq i32 %changed, %flush
  call void @check(i1 %restored.ok, ptr @name_restored)
  ret void
}

; The carry, parity, auxiliary, zero, sign and overflow flags.
define internal void @check_flags() {
  %read = call i64 @change_flags(i64 2261)
  %set = and i64 %read, 2261
  %ok = icmp eq i64 %set, 2261
  call void @check(i1 %ok, ptr @name_flags)
  ret void
}

; Without a shadow stack the operand comes back, with one its pointer.
define internal void @check_shadow() {
  %pointer = call i64 @shadow_pointer(i64 41)
  %low = and i64 %pointer, 7
  %none = icmp eq i64 %pointer, 41
  %aligned = icmp eq i64 %low, 0
  %ok = or i1 %none, %aligned
  call void @check(i1 %ok, ptr @name_shadow)
  ret void
}

; The thread control block starts with its own address; GS is unused.
define internal void @check_bases() {
  %before = alloca i64, align 8
  %base = call i64 @thread_base()
  %self = load i64, ptr addrspace(257) null, align 8
  %thread.ok = icmp eq i64 %base, %self
  call void @check(i1 %thread.ok, ptr @name_thread)
  %read = call i64 @change_base(i64 1234567890123, ptr %before)
  %base.ok = icmp eq i64 %read, 1234567890123
  call void @check(i1 %base.ok, ptr @name_base)
  ret void
}

; Key 0, of all ordinary memory, allows reads and writes.
define internal void @check_keys() {
  %rights = call i32 @protection_keys(i32 0)
  %denied = and i32 %rights, 3
  %ok = icmp eq i32 %denied, 0
  call void @check(i1 %ok, ptr @name_keys)
  ret void
}

define internal void @check_stores() {
  %words = alloca [2 x i64], align 16
  store [2 x i64] zeroinitializer, ptr %words, align 16
  call void @direct_stores(ptr %words, i32 -2, i64 -3)
  %first = load volatile i64, ptr %words, align 16
  %second.at = getelementptr i8, ptr %words, i64 8
  %second = load volatile i64, ptr %second.at, align 8
  %first.ok = icmp eq i64 %first, 4294967294
  %second.ok = icmp eq i64 %second, -3
  %ok = and i1 %first.ok, %second.ok
  call void @check(i1 %ok, ptr @name_stores)
  ret void
}

define internal void @check_line() {
  %from = alloca [16 x i64], align 64
  %to = alloca [8 x i64], align 64
  call void @llvm.memset.p0.i64(ptr align 64 %from, i8 17, i64 64, i1 false)
  %second = getelementptr i8, ptr %from, i64 64
  call void @llvm.memset.p0.i64(ptr align 64 %second, i8 34, i64 64, i1 false)
  call void @llvm.memset.p0.i64(ptr align 64 %to, i8 0, i64 64, i1 false)
  call void @direct_line(ptr %to, ptr %from)
  %copied = load <8 x i64>, ptr %to, align 64
  %wanted = load <8 x i64>, ptr %second, align 64
  %equal = icmp eq <8 x i64> %copied, %wanted
  %ok = call i1 @llvm.vector.reduce.and.v8i1(<8 x i1> %equal)
  call void @check(i1 %ok, ptr @name_line)
  ret void
}

define internal void @check_feature(ptr %argument, ptr %name, ptr %run) {
  %order = call i32 @strncmp(ptr %argument, ptr %name, i64 7)
  %found = icmp eq i32 %order, 0
  br i1 %found, label %call, label %done

call:
  call void %run()
  br label %done

done:
  ret void
}

declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
declare i1 @llvm.vector.reduce.and.v8i1(<8 x i1>)

define i32 @main(i32 %argc, ptr %argv) {
entry:
  call void @check_control()
  call void @check_areas()
  call void @check_flags()
  call void @check_shadow()
  br label %next

next:
  %i = phi i32 [ 1, %entry ], [ %i.next, %feature ]
  %more = icmp slt i32 %i, %argc
  br i1 %more, label %feature, label %done

feature:
  %at = getelementptr ptr, ptr %argv, i32 %i
  %argument = load ptr, ptr %at, align 8
  call void @check_feature(ptr %argument, ptr @name_is_fsgsbase, ptr @check_bases)
  call void @check_feature(ptr %argument, ptr @name_is_ospke, ptr @check_keys)
  call void @check_feature(ptr %argument, ptr @name_is_movdiri, ptr @check_stores)
  call void @check_feature(ptr %argument, ptr @name_is_movdir64b, ptr @check_line)
  %i.next = add i32 %i, 1
  br label %next

done:
  %failures = load i32, ptr @failures, align 4
  ret i32 %failures
}
