; Shared contents proofs for a future load-modify-store contraction.
; The intervening store remains an ordered effect in all these inputs.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"

declare void @observe(ptr)

define void @rmw_disjoint(ptr %p, i32 %x, ptr %unknown) {
  %q = getelementptr i8, ptr %p, i64 8
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 1
  store i32 %sum, ptr %p, align 1
  ret void
}

define void @rmw_alias(ptr %p, i32 %x, ptr %unknown) {
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  store i32 7, ptr %p, align 1
  store i32 %sum, ptr %p, align 1
  ret void
}

define void @rmw_partial(ptr %p, i32 %x, ptr %unknown) {
  %q = getelementptr i8, ptr %p, i64 1
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  store i8 7, ptr %q, align 1
  store i32 %sum, ptr %p, align 1
  ret void
}

define void @rmw_unknown(ptr %p, i32 %x, ptr %unknown) {
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  store i32 7, ptr %unknown, align 1
  store i32 %sum, ptr %p, align 1
  ret void
}

define void @rmw_volatile(ptr %p, i32 %x, ptr %unknown) {
  %q = getelementptr i8, ptr %p, i64 8
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  store volatile i32 7, ptr %q, align 1
  store i32 %sum, ptr %p, align 1
  ret void
}

define void @rmw_atomic(ptr %p, i32 %x, ptr %unknown) {
  %q = getelementptr i8, ptr %p, i64 8
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  store atomic i32 7, ptr %q monotonic, align 4
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @rmw_call(ptr %p, i32 %x, ptr %unknown) {
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  call void @observe(ptr %unknown)
  store i32 %sum, ptr %p, align 1
  ret void
}

define void @rmw_several(ptr %p, i32 %x, ptr %unknown) {
  %q = getelementptr i8, ptr %p, i64 8
  %r = getelementptr i8, ptr %p, i64 -8
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 1
  store i32 9, ptr %r, align 1
  store i32 %sum, ptr %p, align 1
  ret void
}

define i32 @stored_direct(ptr %p, i32 %value) {
  store i32 %value, ptr %p, align 1
  %read = load i32, ptr %p, align 1
  ret i32 %read
}
