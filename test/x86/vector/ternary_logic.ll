target triple = "x86_64-unknown-linux-gnu"
define void @logic_4_and_and(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = and <4 x i32> %a, %b
  %r = and <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_4_and_or(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = and <4 x i32> %a, %b
  %r = or <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_4_and_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = and <4 x i32> %a, %b
  %r = xor <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_4_or_and(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = or <4 x i32> %a, %b
  %r = and <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_4_or_or(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = or <4 x i32> %a, %b
  %r = or <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_4_or_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = or <4 x i32> %a, %b
  %r = xor <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_4_xor_and(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = xor <4 x i32> %a, %b
  %r = and <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_4_xor_or(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = xor <4 x i32> %a, %b
  %r = or <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_4_xor_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = xor <4 x i32> %a, %b
  %r = xor <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_8_and_and(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <8 x i32>, ptr %ap, align 1
  %b = load <8 x i32>, ptr %bp, align 1
  %c = load <8 x i32>, ptr %cp, align 1
  %ab = and <8 x i32> %a, %b
  %r = and <8 x i32> %ab, %c
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_8_and_or(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <8 x i32>, ptr %ap, align 1
  %b = load <8 x i32>, ptr %bp, align 1
  %c = load <8 x i32>, ptr %cp, align 1
  %ab = and <8 x i32> %a, %b
  %r = or <8 x i32> %ab, %c
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_8_and_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <8 x i32>, ptr %ap, align 1
  %b = load <8 x i32>, ptr %bp, align 1
  %c = load <8 x i32>, ptr %cp, align 1
  %ab = and <8 x i32> %a, %b
  %r = xor <8 x i32> %ab, %c
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_8_or_and(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <8 x i32>, ptr %ap, align 1
  %b = load <8 x i32>, ptr %bp, align 1
  %c = load <8 x i32>, ptr %cp, align 1
  %ab = or <8 x i32> %a, %b
  %r = and <8 x i32> %ab, %c
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_8_or_or(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <8 x i32>, ptr %ap, align 1
  %b = load <8 x i32>, ptr %bp, align 1
  %c = load <8 x i32>, ptr %cp, align 1
  %ab = or <8 x i32> %a, %b
  %r = or <8 x i32> %ab, %c
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_8_or_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <8 x i32>, ptr %ap, align 1
  %b = load <8 x i32>, ptr %bp, align 1
  %c = load <8 x i32>, ptr %cp, align 1
  %ab = or <8 x i32> %a, %b
  %r = xor <8 x i32> %ab, %c
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_8_xor_and(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <8 x i32>, ptr %ap, align 1
  %b = load <8 x i32>, ptr %bp, align 1
  %c = load <8 x i32>, ptr %cp, align 1
  %ab = xor <8 x i32> %a, %b
  %r = and <8 x i32> %ab, %c
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_8_xor_or(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <8 x i32>, ptr %ap, align 1
  %b = load <8 x i32>, ptr %bp, align 1
  %c = load <8 x i32>, ptr %cp, align 1
  %ab = xor <8 x i32> %a, %b
  %r = or <8 x i32> %ab, %c
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_8_xor_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <8 x i32>, ptr %ap, align 1
  %b = load <8 x i32>, ptr %bp, align 1
  %c = load <8 x i32>, ptr %cp, align 1
  %ab = xor <8 x i32> %a, %b
  %r = xor <8 x i32> %ab, %c
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_16_and_and(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <16 x i32>, ptr %ap, align 1
  %b = load <16 x i32>, ptr %bp, align 1
  %c = load <16 x i32>, ptr %cp, align 1
  %ab = and <16 x i32> %a, %b
  %r = and <16 x i32> %ab, %c
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_16_and_or(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <16 x i32>, ptr %ap, align 1
  %b = load <16 x i32>, ptr %bp, align 1
  %c = load <16 x i32>, ptr %cp, align 1
  %ab = and <16 x i32> %a, %b
  %r = or <16 x i32> %ab, %c
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_16_and_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <16 x i32>, ptr %ap, align 1
  %b = load <16 x i32>, ptr %bp, align 1
  %c = load <16 x i32>, ptr %cp, align 1
  %ab = and <16 x i32> %a, %b
  %r = xor <16 x i32> %ab, %c
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_16_or_and(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <16 x i32>, ptr %ap, align 1
  %b = load <16 x i32>, ptr %bp, align 1
  %c = load <16 x i32>, ptr %cp, align 1
  %ab = or <16 x i32> %a, %b
  %r = and <16 x i32> %ab, %c
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_16_or_or(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <16 x i32>, ptr %ap, align 1
  %b = load <16 x i32>, ptr %bp, align 1
  %c = load <16 x i32>, ptr %cp, align 1
  %ab = or <16 x i32> %a, %b
  %r = or <16 x i32> %ab, %c
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_16_or_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <16 x i32>, ptr %ap, align 1
  %b = load <16 x i32>, ptr %bp, align 1
  %c = load <16 x i32>, ptr %cp, align 1
  %ab = or <16 x i32> %a, %b
  %r = xor <16 x i32> %ab, %c
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_16_xor_and(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <16 x i32>, ptr %ap, align 1
  %b = load <16 x i32>, ptr %bp, align 1
  %c = load <16 x i32>, ptr %cp, align 1
  %ab = xor <16 x i32> %a, %b
  %r = and <16 x i32> %ab, %c
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_16_xor_or(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <16 x i32>, ptr %ap, align 1
  %b = load <16 x i32>, ptr %bp, align 1
  %c = load <16 x i32>, ptr %cp, align 1
  %ab = xor <16 x i32> %a, %b
  %r = or <16 x i32> %ab, %c
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @logic_16_xor_xor(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <16 x i32>, ptr %ap, align 1
  %b = load <16 x i32>, ptr %bp, align 1
  %c = load <16 x i32>, ptr %cp, align 1
  %ab = xor <16 x i32> %a, %b
  %r = xor <16 x i32> %ab, %c
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @fallback_avx2(ptr %ap, ptr %bp, ptr %cp, ptr %out) "target-features"="+avx2" {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = and <4 x i32> %a, %b
  %r = or <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @fallback_no_vl(ptr %ap, ptr %bp, ptr %cp, ptr %out) "target-features"="+avx512f,-avx512vl" {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = and <4 x i32> %a, %b
  %r = or <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @live_leaves(ptr %ap, ptr %bp, ptr %cp, ptr %out) "target-features"="+avx512f,+avx512vl" {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = and <4 x i32> %a, %b
  %r = or <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  store <4 x i32> %a, ptr %ap, align 1
  store <4 x i32> %b, ptr %bp, align 1
  store <4 x i32> %c, ptr %cp, align 1
  ret void
}

define void @shared_inner(ptr %ap, ptr %bp, ptr %cp, ptr %out) "target-features"="+avx512f,+avx512vl" {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = and <4 x i32> %a, %b
  %r = or <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  store <4 x i32> %ab, ptr %ap, align 1
  ret void
}

define void @repeated_leaf(ptr %ap, ptr %bp, ptr %cp, ptr %out) "target-features"="+avx512f,+avx512vl" {
  %a = load <4 x i32>, ptr %ap, align 1
  %b = load <4 x i32>, ptr %bp, align 1
  %c = load <4 x i32>, ptr %cp, align 1
  %ab = and <4 x i32> %a, %c
  %r = or <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}
attributes #0 = { "target-features"="+avx512f,+avx512vl" }

define void @bitmix(ptr %out, ptr %left, ptr %right) #0 {
  %a = load <16 x i32>, ptr %left, align 4
  %b = load <16 x i32>, ptr %right, align 4
  %sum = add <16 x i32> %a, %b
  %masked = and <16 x i32> %sum, <i32 -256, i32 -256, i32 -256, i32 -256, i32 -256, i32 -256, i32 -256, i32 -256, i32 -256, i32 -256, i32 -256, i32 -256, i32 -256, i32 -256, i32 -256, i32 -256>
  %shifted = ashr <16 x i32> %a, <i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8, i32 8>
  %r = or <16 x i32> %masked, %shifted
  store <16 x i32> %r, ptr %out, align 4
  ret void
}


; A single SSA use in a loop does not make an invariant input die per iteration.
define void @invariant_guard(ptr %ap, ptr %bp, ptr %out, i32 %n) #0 {
entry:
  %a = load <8 x i32>, ptr %ap, align 1
  %b = load <8 x i32>, ptr %bp, align 1
  %ab = or <8 x i32> %a, %b
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %loop]
  %ptr = getelementptr <8 x i32>, ptr %out, i32 %i
  %c = load <8 x i32>, ptr %ptr, align 1
  %r = or <8 x i32> %ab, %c
  store <8 x i32> %r, ptr %ptr, align 1
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @short_access(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load <2 x i32>, ptr %ap, align 1
  %b = load <2 x i32>, ptr %bp, align 1
  %c = load <2 x i32>, ptr %cp, align 1
  %ab = and <2 x i32> %a, %b
  %r = or <2 x i32> %ab, %c
  store <2 x i32> %r, ptr %out, align 1
  ret void
}

define void @volatile_access(ptr %ap, ptr %bp, ptr %cp, ptr %out) #0 {
  %a = load volatile <4 x i32>, ptr %ap, align 1
  %b = load volatile <4 x i32>, ptr %bp, align 1
  %c = load volatile <4 x i32>, ptr %cp, align 1
  %ab = and <4 x i32> %a, %b
  %r = or <4 x i32> %ab, %c
  store <4 x i32> %r, ptr %out, align 1
  ret void
}
