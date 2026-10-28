; Vectors of integer lanes no register holds: two-bit lanes of a compare
; (libquantum's quantum_gate2), three-, five-, 12-, 24-, 48- and 128-bit
; arithmetic, and two-bit lanes packed in memory. cg.odd_lanes.t runs them
; with odd_lanes_check.ll; odd_lanes_avx.ll is the same with AVX2.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Whether lane 0 or 1 of a float compare is set (libquantum's quantum_gate2).
define i32 @low_pair(ptr %p, i32 %x) #0 {
  %v = load <4 x float>, ptr %p, align 4
  %m = fcmp une <4 x float> %v, zeroinitializer
  %pairs = bitcast <4 x i1> %m to <2 x i2>
  %low = extractelement <2 x i2> %pairs, i64 0
  %none = icmp eq i2 %low, 0
  %r = select i1 %none, i32 0, i32 %x
  ret i32 %r
}

; The high pair of an integer compare, as a number 0 to 3.
define i32 @high_pair(<4 x i32> %a, <4 x i32> %b) #0 {
  %m = icmp sgt <4 x i32> %a, %b
  %pairs = bitcast <4 x i1> %m to <2 x i2>
  %high = extractelement <2 x i2> %pairs, i64 1
  %r = zext i2 %high to i32
  ret i32 %r
}

; Eight compare lanes as two nibbles, added.
define i32 @nibbles(<8 x i16> %a) #0 {
  %m = icmp slt <8 x i16> %a, zeroinitializer
  %n = bitcast <8 x i1> %m to <2 x i4>
  %lo = extractelement <2 x i4> %n, i64 0
  %hi = extractelement <2 x i4> %n, i64 1
  %l = zext i4 %lo to i32
  %h = zext i4 %hi to i32
  %r = add i32 %l, %h
  ret i32 %r
}

; Two-bit lanes back to a mask: lanes 1 and 2 of the result select.
define <4 x i32> @pairs_to_mask(i8 %bits, <4 x i32> %a, <4 x i32> %b) #0 {
  %t = trunc i8 %bits to i4
  %p = bitcast i4 %t to <2 x i2>
  %m = bitcast <2 x i2> %p to <4 x i1>
  %r = select <4 x i1> %m, <4 x i32> %a, <4 x i32> %b
  ret <4 x i32> %r
}

; Arithmetic in three-bit lanes wraps at 8.
define i32 @add_i3(<4 x i32> %a, <4 x i32> %b) #0 {
  %x = trunc <4 x i32> %a to <4 x i3>
  %y = trunc <4 x i32> %b to <4 x i3>
  %s = add <4 x i3> %x, %y
  %e = zext <4 x i3> %s to <4 x i32>
  %r0 = extractelement <4 x i32> %e, i64 0
  %r1 = extractelement <4 x i32> %e, i64 1
  %r2 = extractelement <4 x i32> %e, i64 2
  %r3 = extractelement <4 x i32> %e, i64 3
  %s0 = shl i32 %r1, 8
  %s1 = shl i32 %r2, 16
  %s2 = shl i32 %r3, 24
  %o0 = or i32 %r0, %s0
  %o1 = or i32 %o0, %s1
  %o2 = or i32 %o1, %s2
  ret i32 %o2
}

; Signed compare and sign extension of five-bit lanes, after a shuffle.
define <4 x i32> @sext_i5(<4 x i32> %a) #0 {
  %x = trunc <4 x i32> %a to <4 x i5>
  %r = shufflevector <4 x i5> %x, <4 x i5> poison, <4 x i32> <i32 3, i32 2, i32 1, i32 0>
  %neg = icmp slt <4 x i5> %r, zeroinitializer
  %e = sext <4 x i5> %r to <4 x i32>
  %z = select <4 x i1> %neg, <4 x i32> zeroinitializer, <4 x i32> %e
  ret <4 x i32> %z
}

; 24-bit lanes: a product that wraps at 2^24, sign extended.
define <4 x i32> @mul_i24(<4 x i32> %a, <4 x i32> %b) #0 {
  %x = trunc <4 x i32> %a to <4 x i24>
  %y = trunc <4 x i32> %b to <4 x i24>
  %p = mul <4 x i24> %x, %y
  %e = sext <4 x i24> %p to <4 x i32>
  ret <4 x i32> %e
}

; A lane inserted into and read from a vector of 12-bit lanes.
define i32 @insert_i12(ptr %p, i32 %v) #0 {
  %a = load <3 x i32>, ptr %p, align 4
  %x = trunc <3 x i32> %a to <3 x i12>
  %t = trunc i32 %v to i12
  %y = insertelement <3 x i12> %x, i12 %t, i64 1
  %w = bitcast <3 x i12> %y to i36
  %s = lshr i36 %w, 6
  %r = trunc i36 %s to i32
  ret i32 %r
}

; 48-bit lanes, shifted right.
define <2 x i64> @lshr_i48(<2 x i64> %a) #0 {
  %x = trunc <2 x i64> %a to <2 x i48>
  %s = lshr <2 x i48> %x, <i48 4, i48 8>
  %e = zext <2 x i48> %s to <2 x i64>
  ret <2 x i64> %e
}

; 128-bit lanes: an add with carry between the halves.
define void @add_i128(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <2 x i128>, ptr %a, align 16
  %y = load <2 x i128>, ptr %b, align 16
  %s = add <2 x i128> %x, %y
  store <2 x i128> %s, ptr %out, align 16
  ret void
}

; Two-bit lanes in memory, packed into one byte.
define i32 @load_i2(ptr %p) #0 {
  %v = load <4 x i2>, ptr %p, align 1
  %e = zext <4 x i2> %v to <4 x i32>
  %r0 = extractelement <4 x i32> %e, i64 0
  %r3 = extractelement <4 x i32> %e, i64 3
  %s = shl i32 %r3, 4
  %r = or i32 %r0, %s
  ret i32 %r
}

define void @store_i2(ptr %p, <4 x i32> %a) #0 {
  %x = trunc <4 x i32> %a to <4 x i2>
  store <4 x i2> %x, ptr %p, align 1
  ret void
}

attributes #0 = { nounwind }
