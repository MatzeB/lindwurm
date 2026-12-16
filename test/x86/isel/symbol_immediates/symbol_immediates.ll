; Addresses of symbols as 32-bit immediates under the static relocation
; model, where llc folds them, and where it does not.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@g = dso_local global [100 x i8] zeroinitializer
@alias = dso_local alias i8, ptr @g
@big = dso_local global [16777300 x i8] zeroinitializer
@absent = extern_weak dso_local global i8
@preempted = external global i8
@tls = internal thread_local global i8 0

declare void @seven(i64, i64, i64, i64, i64, i64, ptr)
declare dso_local void @first(ptr)
declare dso_local void @second(ptr)

define i1 @is_g(ptr %p) {
  %c = icmp eq ptr %p, @g
  ret i1 %c
}

define i1 @below_g8(ptr %p) {
  %c = icmp ult ptr %p, getelementptr (i8, ptr @g, i64 8)
  ret i1 %c
}

define i1 @holds_alias(ptr %q) {
  %p = load ptr, ptr %q
  %c = icmp eq ptr %p, @alias
  ret i1 %c
}

define i1 @is_absent(ptr %p) {
  %c = icmp eq ptr %p, @absent
  ret i1 %c
}

define i1 @last_offset(ptr %p) {
  %c = icmp eq ptr %p, getelementptr (i8, ptr @big, i64 16777215)
  ret i1 %c
}

; Past what the small code model leaves room for.
define i1 @far_offset(ptr %p) {
  %c = icmp eq ptr %p, getelementptr (i8, ptr @big, i64 16777216)
  ret i1 %c
}

define i1 @negative_offset(ptr %p) {
  %c = icmp eq ptr %p, getelementptr (i8, ptr @g, i64 -8)
  ret i1 %c
}

; A preemptible symbol's address comes from the GOT, a thread-local one's
; from the thread pointer.
define i1 @is_preempted(ptr %p) {
  %c = icmp eq ptr %p, @preempted
  ret i1 %c
}

define i1 @is_tls(ptr %p) {
  %t = call ptr @llvm.threadlocal.address.p0(ptr @tls)
  %c = icmp eq ptr %p, %t
  ret i1 %c
}

define i1 @low_half(i32 %x) {
  %c = icmp eq i32 %x, ptrtoint (ptr @g to i32)
  ret i1 %c
}

define i1 @shares_bits(i64 %x) {
  %m = and i64 %x, ptrtoint (ptr @g to i64)
  %c = icmp eq i64 %m, 0
  ret i1 %c
}

define void @put(ptr %q) {
  store ptr @g, ptr %q
  %r = getelementptr i8, ptr %q, i64 8
  store ptr getelementptr (i8, ptr @g, i64 8), ptr %r
  ret void
}

; An atomic store keeps its register, as llc's.
define void @put_release(ptr %q) {
  store atomic ptr @g, ptr %q release, align 8
  ret void
}

define void @pass() {
  call void @seven(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, ptr @g)
  ret void
}

; An offset of the pointer next to the comparison is no difference from it.
define ptr @advance(ptr %p) {
  %c = icmp eq ptr %p, @g
  %n = getelementptr i8, ptr %p, i64 -8
  %r = select i1 %c, ptr %n, ptr %p
  ret ptr %r
}

; The comparison's flags do not survive the call: it is repeated.
define i32 @twice(ptr %p) {
  %c = icmp eq ptr %p, @g
  br i1 %c, label %same, label %other
same:
  call void @first(ptr %p)
  br label %other
other:
  call void @second(ptr %p)
  br i1 %c, label %yes, label %no
yes:
  ret i32 1
no:
  ret i32 2
}

; A promoted indirect jump.
define void @dispatch(ptr %a, ptr %f) {
  %c1 = icmp eq ptr %f, @first
  br i1 %c1, label %b1, label %n1
b1:
  tail call void @first(ptr %a)
  ret void
n1:
  %c2 = icmp eq ptr %f, @second
  br i1 %c2, label %b2, label %n2
b2:
  tail call void @second(ptr %a)
  ret void
n2:
  call void %f(ptr %a)
  ret void
}

declare ptr @llvm.threadlocal.address.p0(ptr)
