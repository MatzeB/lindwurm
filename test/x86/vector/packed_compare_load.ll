target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define void @packed_cmp_eq(ptr %p, ptr %q, ptr %out) {
  %a = load <4 x i32>, ptr %p, align 16
  %b = load <4 x i32>, ptr %q, align 16
  %c = icmp eq <4 x i32> %a, %b
  %r = sext <4 x i1> %c to <4 x i32>
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @packed_cmp_ne(ptr %p, ptr %q, ptr %out) {
  %a = load <4 x i32>, ptr %p, align 16
  %b = load <4 x i32>, ptr %q, align 16
  %c = icmp ne <4 x i32> %a, %b
  %r = sext <4 x i1> %c to <4 x i32>
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @packed_cmp_sgt(ptr %p, ptr %q, ptr %out) {
  %a = load <4 x i32>, ptr %p, align 16
  %b = load <4 x i32>, ptr %q, align 16
  %c = icmp sgt <4 x i32> %a, %b
  %r = sext <4 x i1> %c to <4 x i32>
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @packed_cmp_slt(ptr %p, ptr %q, ptr %out) {
  %a = load <4 x i32>, ptr %p, align 16
  %b = load <4 x i32>, ptr %q, align 16
  %c = icmp slt <4 x i32> %a, %b
  %r = sext <4 x i1> %c to <4 x i32>
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @packed_cmp_unaligned_sse(ptr %p, ptr %q, ptr %out) {
  %a = load <4 x i32>, ptr %p, align 1
  %b = load <4 x i32>, ptr %q, align 1
  %c = icmp eq <4 x i32> %a, %b
  %r = sext <4 x i1> %c to <4 x i32>
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @packed_cmp_vex_unaligned(ptr %p, ptr %q, ptr %out) #1 {
  %a = load <4 x i32>, ptr %p, align 1
  %b = load <4 x i32>, ptr %q, align 1
  %c = icmp eq <4 x i32> %a, %b
  %r = sext <4 x i1> %c to <4 x i32>
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @packed_cmp_wide(ptr %p, ptr %q, ptr %out) #0 {
  %a = load <8 x i32>, ptr %p, align 1
  %b = load <8 x i32>, ptr %q, align 1
  %c = icmp eq <8 x i32> %a, %b
  %r = sext <8 x i1> %c to <8 x i32>
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @packed_cmp_narrow(ptr %p, ptr %q, ptr %out) {
  %a = load <2 x i32>, ptr %p, align 1
  %b = load <2 x i32>, ptr %q, align 1
  %c = icmp eq <2 x i32> %a, %b
  %r = sext <2 x i1> %c to <2 x i32>
  store <2 x i32> %r, ptr %out, align 1
  ret void
}

define void @packed_cmp_shared(ptr %p, ptr %q, ptr %out) {
  %a = load <4 x i32>, ptr %p, align 16
  %b = load <4 x i32>, ptr %q, align 16
  %c = icmp eq <4 x i32> %a, %b
  %r = sext <4 x i1> %c to <4 x i32>
  store <4 x i32> %r, ptr %out, align 1
  %tail = getelementptr i8, ptr %out, i64 16
  store <4 x i32> %a, ptr %tail, align 1
  ret void
}

define void @packed_cmp_volatile(ptr %p, ptr %q, ptr %out) {
  %a = load volatile <4 x i32>, ptr %p, align 16
  %b = load <4 x i32>, ptr %q, align 16
  %c = icmp eq <4 x i32> %a, %b
  %r = sext <4 x i1> %c to <4 x i32>
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @packed_cmp_alias(ptr %p, ptr %q, ptr %out) {
  %a = load <4 x i32>, ptr %p, align 16
  store <4 x i32> zeroinitializer, ptr %p, align 16
  %b = load <4 x i32>, ptr %q, align 16
  %c = icmp eq <4 x i32> %a, %b
  %r = sext <4 x i1> %c to <4 x i32>
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

attributes #0 = { "target-features"="+avx2" }
attributes #1 = { "target-features"="+avx" }
