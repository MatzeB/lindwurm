; Hand-written wide permutations of narrow unsigned values. The low word
; carries the result, but intermediate LLVM operations use i64.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i64 @rotate_mask(i32 %x) {
  %wide = zext i32 %x to i64
  %left = shl i64 %wide, 1
  %right = lshr i64 %wide, 31
  %pair = or i64 %left, %right
  %word = and i64 %pair, 4294967295
  ret i64 %word
}

define i32 @rotate_trunc(i32 %x) {
  %wide = zext i32 %x to i64
  %left = shl i64 %wide, 28
  %right = lshr i64 %wide, 4
  %pair = or i64 %right, %left
  %word = trunc i64 %pair to i32
  ret i32 %word
}

define i64 @funnel_word(i32 %x, i32 %y) {
  %a = zext i32 %x to i64
  %b = zext i32 %y to i64
  %left = shl i64 %a, 28
  %right = lshr i64 %b, 4
  %pair = or i64 %left, %right
  %word = and i64 %pair, 4294967295
  ret i64 %word
}

; Narrowing must leave the mask visible to TEST/BT selection.
define i1 @masked_test(i64 %x) {
  %masked = and i64 %x, 128
  %result = icmp ne i64 %masked, 0
  ret i1 %result
}

define i1 @masked_signed_compare(i64 %x) {
  %masked = and i64 %x, 4294967295
  %result = icmp sgt i64 %masked, 2147483647
  ret i1 %result
}

define i64 @permutation(i32 %x, i32 %y) {
  %a = zext i32 %x to i64
  %b = zext i32 %y to i64
  %shifted = lshr i64 %a, 4
  %difference = xor i64 %shifted, %b
  %bits = and i64 %difference, 252645135
  %changed = xor i64 %bits, %b
  %moved = shl i64 %bits, 4
  %other = xor i64 %moved, %a
  %left = shl i64 %other, 1
  %right = lshr i64 %other, 31
  %rotated = or i64 %left, %right
  %word = and i64 %rotated, 4294967295
  %answer = xor i64 %word, %changed
  ret i64 %answer
}

; Bit 35 of x reaches bit 31 of the result. A 32-bit rotate would lose it.
define i32 @high_bits_matter(i64 %x) {
  %left = shl i64 %x, 28
  %right = lshr i64 %x, 4
  %pair = or i64 %left, %right
  %word = trunc i64 %pair to i32
  ret i32 %word
}

; Both the overflow above bit 31 and the independent wide use are observed.
define i64 @full_result(i32 %x) {
  %wide = zext i32 %x to i64
  %left = shl i64 %wide, 28
  %right = lshr i64 %wide, 4
  %pair = or i64 %left, %right
  ret i64 %pair
}

define i64 @shared_left(i32 %x, ptr %out) {
  %wide = zext i32 %x to i64
  %left = shl i64 %wide, 28
  store i64 %left, ptr %out, align 8
  %right = lshr i64 %wide, 4
  %pair = or i64 %left, %right
  %word = and i64 %pair, 4294967295
  ret i64 %word
}

; The shift is in range for i64 but out of range for the free i32 width.
define i64 @wide_count(i64 %x) {
  %shifted = lshr i64 %x, 32
  %word = and i64 %shifted, 4294967295
  ret i64 %word
}

define i64 @wide_left_count(i64 %x) {
  %shifted = shl i64 %x, 32
  %word = and i64 %shifted, 4294967295
  ret i64 %word
}

define i64 @variable_count(i64 %x, i64 %count) {
  %shifted = lshr i64 %x, %count
  %word = and i64 %shifted, 4294967295
  ret i64 %word
}

define i64 @variable_left_count(i64 %x, i64 %count) {
  %shifted = shl i64 %x, %count
  %word = and i64 %shifted, 4294967295
  ret i64 %word
}

define i64 @flagged(i32 %x) {
  %small = and i32 %x, 65535
  %wide = zext i32 %small to i64
  %shifted = shl nuw nsw i64 %wide, 16
  %result = or disjoint i64 %shifted, 65535
  ret i64 %result
}

; Only the pure arithmetic narrows; these accesses must still read eight bytes.
define i64 @volatile_word(ptr %p) {
  %value = load volatile i64, ptr %p, align 8
  %word = and i64 %value, 4294967295
  ret i64 %word
}

define i64 @atomic_word(ptr %p) {
  %value = load atomic i64, ptr %p monotonic, align 8
  %word = and i64 %value, 4294967295
  ret i64 %word
}

; The narrowed pair uses the existing BMI2 selector when the subtarget has it.
define i64 @rotate_bmi2(i32 %x) #0 {
  %wide = zext i32 %x to i64
  %left = shl i64 %wide, 1
  %right = lshr i64 %wide, 31
  %pair = or i64 %left, %right
  %word = and i64 %pair, 4294967295
  ret i64 %word
}


; Recognize complete words before demoting their byte-extraction operations.
define i64 @bytes_roundtrip(i64 %word) {
  %b0 = trunc i64 %word to i8
  %s1 = lshr i64 %word, 8
  %b1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %word, 16
  %b2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %word, 24
  %b3 = trunc i64 %s3 to i8
  %s4 = lshr i64 %word, 32
  %b4 = trunc i64 %s4 to i8
  %s5 = lshr i64 %word, 40
  %b5 = trunc i64 %s5 to i8
  %s6 = lshr i64 %word, 48
  %b6 = trunc i64 %s6 to i8
  %s7 = lshr i64 %word, 56
  %b7 = trunc i64 %s7 to i8
  %v0 = insertelement <8 x i8> poison, i8 %b0, i64 0
  %v1 = insertelement <8 x i8> %v0, i8 %b1, i64 1
  %v2 = insertelement <8 x i8> %v1, i8 %b2, i64 2
  %v3 = insertelement <8 x i8> %v2, i8 %b3, i64 3
  %v4 = insertelement <8 x i8> %v3, i8 %b4, i64 4
  %v5 = insertelement <8 x i8> %v4, i8 %b5, i64 5
  %v6 = insertelement <8 x i8> %v5, i8 %b6, i64 6
  %v7 = insertelement <8 x i8> %v6, i8 %b7, i64 7
  %result = bitcast <8 x i8> %v7 to i64
  ret i64 %result
}

define i64 @load_bytes(ptr %p) {
  %p0 = getelementptr i8, ptr %p, i64 0
  %b0 = load i8, ptr %p0, align 1
  %z0 = zext i8 %b0 to i64
  %p1 = getelementptr i8, ptr %p, i64 1
  %b1 = load i8, ptr %p1, align 1
  %z1 = zext i8 %b1 to i64
  %s1 = shl i64 %z1, 8
  %p2 = getelementptr i8, ptr %p, i64 2
  %b2 = load i8, ptr %p2, align 1
  %z2 = zext i8 %b2 to i64
  %s2 = shl i64 %z2, 16
  %p3 = getelementptr i8, ptr %p, i64 3
  %b3 = load i8, ptr %p3, align 1
  %z3 = zext i8 %b3 to i64
  %s3 = shl i64 %z3, 24
  %p4 = getelementptr i8, ptr %p, i64 4
  %b4 = load i8, ptr %p4, align 1
  %z4 = zext i8 %b4 to i64
  %s4 = shl i64 %z4, 32
  %p5 = getelementptr i8, ptr %p, i64 5
  %b5 = load i8, ptr %p5, align 1
  %z5 = zext i8 %b5 to i64
  %s5 = shl i64 %z5, 40
  %p6 = getelementptr i8, ptr %p, i64 6
  %b6 = load i8, ptr %p6, align 1
  %z6 = zext i8 %b6 to i64
  %s6 = shl i64 %z6, 48
  %p7 = getelementptr i8, ptr %p, i64 7
  %b7 = load i8, ptr %p7, align 1
  %z7 = zext i8 %b7 to i64
  %s7 = shl i64 %z7, 56
  %w1 = or i64 %z0, %s1
  %w2 = or i64 %w1, %s2
  %w3 = or i64 %w2, %s3
  %w4 = or i64 %w3, %s4
  %w5 = or i64 %w4, %s5
  %w6 = or i64 %w5, %s6
  %w7 = or i64 %w6, %s7
  ret i64 %w7
}

attributes #0 = { "target-features"="+bmi2" }
