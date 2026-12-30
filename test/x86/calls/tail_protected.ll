target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @g(i32)
declare void @use(ptr)

; The guard's slot is no alloca a callee can reach: the check, then a jump.
define i32 @protected(i32 %x) sspreq {
  %r = tail call i32 @g(i32 %x)
  ret i32 %r
}

; An alloca of its own keeps a call without the `tail` marker.
define i32 @protected_local(i32 %x) sspreq {
  %p = alloca i32
  call void @use(ptr %p)
  %r = call i32 @g(i32 %x)
  ret i32 %r
}

declare void @llvm.stackprotector(ptr, ptr)

; A slot whose address also goes to a call is an alloca like any other,
; which keeps a call without the marker.
define i32 @escaped(i32 %x, ptr %guard) {
  %slot = alloca ptr
  call void @llvm.stackprotector(ptr %guard, ptr %slot)
  call void @use(ptr %slot)
  %r = call i32 @g(i32 %x)
  ret i32 %r
}

; Only the protector call and loads see this one: a jump.
define i32 @explicit(i32 %x, ptr %guard) {
  %slot = alloca ptr
  call void @llvm.stackprotector(ptr %guard, ptr %slot)
  %v = load volatile ptr, ptr %slot
  %ok = icmp eq ptr %v, %guard
  br i1 %ok, label %go, label %stop
go:
  %r = tail call i32 @g(i32 %x)
  ret i32 %r
stop:
  ret i32 0
}
