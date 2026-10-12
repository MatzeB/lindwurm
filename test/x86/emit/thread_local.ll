; Thread-local variables in an executable: without a "PIC Level" flag the
; program's own variables (dso_local) are reached with local exec, the
; others with initial exec, whatever model the IR asks for unless it is more
; specific. Then the data: .tdata, .tbss, and their common, comdat, weak
; and private variants.

target triple = "x86_64-unknown-linux-gnu"

$group = comdat any

@le = dso_local thread_local global i32 1, align 4
@le_array = internal thread_local global [8 x i64] zeroinitializer, align 16
@le_requested_ld = dso_local thread_local(localdynamic) global i32 2, align 4
@ie = external thread_local global i32
@ie_definition = thread_local global i32 3, align 4
@ew = extern_weak thread_local global i32
@constant = thread_local constant i32 0, align 4
@common = common thread_local global i64 0, align 8
@group = linkonce_odr thread_local global i32 0, comdat, align 4
@weak = weak hidden thread_local global i16 4, align 2
@private = private thread_local global i8 5
@own_section = thread_local global i32 0, section "my_tls", align 4

declare ptr @llvm.threadlocal.address.p0(ptr)

define i32 @load_le() {
  %v = load i32, ptr @le
  ret i32 %v
}

; The thread pointer as the %fs segment, with an index.
define void @store_le_element(i64 %i, i64 %v) {
  %p = getelementptr [8 x i64], ptr @le_array, i64 0, i64 %i
  store i64 %v, ptr %p
  ret void
}

define i64 @load_le_constant_element() {
  %v = load i64, ptr getelementptr ([8 x i64], ptr @le_array, i64 0, i64 3)
  ret i64 %v
}

; A LEA ignores segments: the address itself needs the thread pointer.
define ptr @address_le() {
  ret ptr @le_requested_ld
}

define i32 @load_ie() {
  %v = load i32, ptr @ie
  ret i32 %v
}

define ptr @address_ie() {
  %p = call ptr @llvm.threadlocal.address.p0(ptr @ie_definition)
  ret ptr %p
}

define ptr @address_extern_weak() {
  ret ptr @ew
}

; The offset's GOT load goes in front of the loop.
define i32 @sum_ie(i32 %n) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i.1, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %sum.1, %loop ]
  %v = load volatile i32, ptr @ie
  %sum.1 = add i32 %sum, %v
  %i.1 = add i32 %i, 1
  %done = icmp eq i32 %i.1, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i32 %sum.1
}

define i32 @load_others() {
  %a = load i32, ptr @constant
  %b = load i64, ptr @common
  %c = load i32, ptr @group
  %d = load i16, ptr @weak
  %e = load i8, ptr @private
  %f = load i32, ptr @own_section
  %b.32 = trunc i64 %b to i32
  %d.32 = sext i16 %d to i32
  %e.32 = sext i8 %e to i32
  %s.1 = add i32 %a, %b.32
  %s.2 = add i32 %s.1, %c
  %s.3 = add i32 %s.2, %d.32
  %s.4 = add i32 %s.3, %e.32
  %s.5 = add i32 %s.4, %f
  ret i32 %s.5
}
