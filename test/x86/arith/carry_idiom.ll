; The carry out of an addition as C computes it, by comparing the sum with
; an operand, which selection reads from the `add`'s carry flag; a sum plus
; such a carry, or a difference less a borrow, as one `adc` or `sbb`; the
; low half of a word as a 32-bit move. carry_idiom_check.ll calls these.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; a + b <u a, the other operand, and the mirrored and negated forms.
define i64 @carry_a(i64 %a, i64 %b) {
  %s = add i64 %a, %b
  %c = icmp ult i64 %s, %a
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @carry_b(i64 %a, i64 %b) {
  %s = add i64 %a, %b
  %c = icmp ult i64 %s, %b
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @carry_mirrored(i64 %a, i64 %b) {
  %s = add i64 %a, %b
  %c = icmp ugt i64 %b, %s
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @no_carry(i64 %a, i64 %b) {
  %s = add i64 %a, %b
  %c = icmp uge i64 %s, %a
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @no_carry_mirrored(i64 %a, i64 %b) {
  %s = add i64 %a, %b
  %c = icmp ule i64 %a, %s
  %r = zext i1 %c to i64
  ret i64 %r
}

; Not a carry: compared with neither operand.
define i64 @not_carry(i64 %a, i64 %b, i64 %d) {
  %s = add i64 %a, %b
  %c = icmp ult i64 %s, %d
  %r = zext i1 %c to i64
  ret i64 %r
}

; A constant operand: x + 5 <u 5.
define i32 @carry_constant(i32 %a) {
  %s = add i32 %a, 5
  %c = icmp ult i32 %s, 5
  %r = zext i1 %c to i32
  ret i32 %r
}

; A sum and its carry both used, the carry selecting.
define i64 @carry_select(i64 %a, i64 %b) {
  %s = add i64 %a, %b
  %c = icmp ult i64 %s, %b
  %h = select i1 %c, i64 4294967296, i64 0
  %r = add i64 %s, %h
  ret i64 %r
}

; Double-word addition: lo = a0 + b0, hi = a1 + b1 + carry, one adc.
define void @add_pair(ptr %out, i64 %a0, i64 %a1, i64 %b0, i64 %b1) {
  %lo = add i64 %a0, %b0
  %c = icmp ult i64 %lo, %b0
  %k = zext i1 %c to i64
  %t = add i64 %a1, %b1
  %hi = add i64 %t, %k
  store i64 %lo, ptr %out
  %q = getelementptr i64, ptr %out, i64 1
  store i64 %hi, ptr %q
  ret void
}

; Double-word subtraction: the borrow a0 <u b0, hi = a1 - b1 - borrow.
define void @sub_pair(ptr %out, i64 %a0, i64 %a1, i64 %b0, i64 %b1) {
  %lo = sub i64 %a0, %b0
  %c = icmp ult i64 %a0, %b0
  %k = zext i1 %c to i64
  %t = sub i64 %a1, %b1
  %hi = sub i64 %t, %k
  store i64 %lo, ptr %out
  %q = getelementptr i64, ptr %out, i64 1
  store i64 %hi, ptr %q
  ret void
}

; The low half, a 32-bit move.
define i64 @low_half(i64 %a) {
  %r = and i64 %a, 4294967295
  ret i64 %r
}

; As OpenSSL's portable bn_mul_add_words: r[i] += a[i] * w + carry over n
; words, the 64-bit products from 32-bit halves, every carry a comparison
; of a sum with an operand; returns the final carry word.
define i64 @mul_add_words(ptr %r, ptr %a, i64 %n, i64 %w) {
entry:
  %wl = and i64 %w, 4294967295
  %wh = lshr i64 %w, 32
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %done, label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %loop ]
  %carry = phi i64 [ 0, %entry ], [ %next, %loop ]
  %pa = getelementptr inbounds i64, ptr %a, i64 %i
  %x = load i64, ptr %pa
  %xl = and i64 %x, 4294967295
  %xh = lshr i64 %x, 32
  %m1 = mul nuw i64 %xl, %wh
  %m2 = mul nuw i64 %xh, %wl
  %hh = mul nuw i64 %xh, %wh
  %mid = add i64 %m1, %m2
  %mc = icmp ult i64 %mid, %m2
  %mcarry = select i1 %mc, i64 4294967296, i64 0
  %midh = lshr i64 %mid, 32
  %midl = shl i64 %mid, 32
  %lo = mul i64 %x, %w
  %lc = icmp ult i64 %lo, %midl
  %lcz = zext i1 %lc to i64
  %s1 = add i64 %lo, %carry
  %c1 = icmp ult i64 %s1, %carry
  %c1z = zext i1 %c1 to i64
  %pr = getelementptr inbounds i64, ptr %r, i64 %i
  %y = load i64, ptr %pr
  %s2 = add i64 %s1, %y
  %c2 = icmp ult i64 %s2, %y
  %c2z = zext i1 %c2 to i64
  %h1 = add nuw i64 %midh, %hh
  %h2 = add nuw i64 %h1, %c1z
  %h3 = add i64 %h2, %mcarry
  %h4 = add i64 %h3, %c2z
  %next = add i64 %h4, %lcz
  store i64 %s2, ptr %pr
  %i1 = add i64 %i, 1
  %end = icmp eq i64 %i1, %n
  br i1 %end, label %done, label %loop
done:
  %result = phi i64 [ 0, %entry ], [ %next, %loop ]
  ret i64 %result
}

; The 128-bit product of two zero-extended words, as fe51_mul and bignum
; code compute it: one `mul` for both halves, no cross products of the zero
; high limbs; the low half stored, the high half returned.
define i64 @zext_product(ptr %low, i64 %a, i64 %b) {
  %x = zext i64 %a to i128
  %y = zext i64 %b to i128
  %p = mul i128 %x, %y
  %l = trunc i128 %p to i64
  store i64 %l, ptr %low
  %s = lshr i128 %p, 64
  %h = trunc i128 %s to i64
  ret i64 %h
}

; Two limbs of OpenSSL's bn_add_words: each carry out is the sum of two
; carries, of which `adc` reads the one of the later `add`; the earlier
; carry's flags do not live across the later `add`, which reads its sum.
define i64 @add_words(ptr %r, ptr %a, ptr %b, i64 %c0) {
  %a0 = load i64, ptr %a
  %s0 = add i64 %a0, %c0
  %k0 = icmp ult i64 %s0, %c0
  %z0 = zext i1 %k0 to i64
  %b0 = load i64, ptr %b
  %t0 = add i64 %s0, %b0
  %j0 = icmp ult i64 %t0, %s0
  %y0 = zext i1 %j0 to i64
  %c1 = add nuw nsw i64 %y0, %z0
  store i64 %t0, ptr %r
  %pa = getelementptr inbounds i8, ptr %a, i64 8
  %a1 = load i64, ptr %pa
  %s1 = add i64 %c1, %a1
  %k1 = icmp ult i64 %s1, %c1
  %z1 = zext i1 %k1 to i64
  %pb = getelementptr inbounds i8, ptr %b, i64 8
  %b1 = load i64, ptr %pb
  %t1 = add i64 %s1, %b1
  %j1 = icmp ult i64 %t1, %s1
  %y1 = zext i1 %j1 to i64
  %c2 = add nuw nsw i64 %y1, %z1
  %pr = getelementptr inbounds i8, ptr %r, i64 8
  store i64 %t1, ptr %pr
  ret i64 %c2
}

; Two carries stored after both sums: the flags of the first `add` do not
; live past the second, so the scheduler compares that sum with its first
; operand again for the carry.
define void @stored_carries(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a0 = load i64, ptr %pa
  %b0 = load i64, ptr %pb
  %qa = getelementptr inbounds i8, ptr %pa, i64 8
  %qb = getelementptr inbounds i8, ptr %pb, i64 8
  %a1 = load i64, ptr %qa
  %b1 = load i64, ptr %qb
  %s0 = add i64 %a0, %b0
  %s1 = add i64 %a1, %b1
  store i64 %s0, ptr %out
  %qo = getelementptr inbounds i8, ptr %out, i64 8
  store i64 %s1, ptr %qo
  %c0 = icmp ult i64 %s0, %a0
  %c1 = icmp ult i64 %s1, %a1
  %z0 = zext i1 %c0 to i8
  %z1 = zext i1 %c1 to i8
  store i8 %z0, ptr %flags
  %qf = getelementptr inbounds i8, ptr %flags, i64 1
  store i8 %z1, ptr %qf
  ret void
}
