target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"

define void @mask_qword(ptr %p) {
  %v = load i64, ptr %p, align 8
  %masked = and i64 %v, 1
  store i64 %masked, ptr %p, align 8
  ret void
}

define void @mask_dword(ptr %p) {
  %v = load i32, ptr %p, align 1
  %masked = and i32 %v, 127
  store i32 %masked, ptr %p, align 1
  ret void
}

define void @keep_volatile_store(ptr %p) {
  %v = load i64, ptr %p, align 8
  %masked = and i64 %v, 1
  store volatile i64 %masked, ptr %p, align 8
  ret void
}

define void @keep_volatile_load(ptr %p) {
  %v = load volatile i64, ptr %p, align 8
  %masked = and i64 %v, 1
  store i64 %masked, ptr %p, align 8
  ret void
}

define void @keep_other_pointer(ptr %p, ptr %q) {
  %v = load i64, ptr %p, align 8
  %masked = and i64 %v, 1
  store i64 %masked, ptr %q, align 8
  ret void
}

define void @keep_intervening_effect(ptr %p, ptr %q, i8 %x) {
  %v = load i64, ptr %p, align 8
  store volatile i8 %x, ptr %q
  %masked = and i64 %v, 1
  store i64 %masked, ptr %p, align 8
  ret void
}

define i64 @keep_shared_load(ptr %p) {
  %v = load i64, ptr %p, align 8
  %masked = and i64 %v, 1
  store i64 %masked, ptr %p, align 8
  ret i64 %v
}

define void @keep_atomic_byte(ptr %p) {
  %v = load atomic i8, ptr %p monotonic, align 1
  %wide = zext i8 %v to i64
  %masked = and i64 %wide, 1
  store i64 %masked, ptr %p, align 1
  ret void
}

define void @clear_narrow_range(ptr %p) {
  %v = load i8, ptr %p, align 1, !range !0
  %wide = zext i8 %v to i64
  %masked = and i64 %wide, 1
  store i64 %masked, ptr %p, align 1
  ret void
}
!0 = !{i8 0, i8 4}
