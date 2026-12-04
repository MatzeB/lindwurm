; The bits of a vector `icmp ne` mask as the inverted bits of `icmp eq`
; (R_INVERTED_MASK_BITS in x86/isel/vector_legalize.py): `pcmpeq` and
; `movmsk`, then an `xor` of the bits, or for an equality test of them a
; compare with the inverted constant. A mask whose bits another user reads
; stays a mask instead of becoming a `ptest` (x86/isel/zero_tests.py).
; inverted_mask_bits_check.ll runs them (cg.inverted_mask_bits.t).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <16 x i8> @llvm.x86.ssse3.pshuf.b.128(<16 x i8>, <16 x i8>)
declare i16 @llvm.cttz.i16(i16, i1)
declare i4 @llvm.ctpop.i4(i4)

; The first byte of %p[0, %n) that is not a space, tab, newline or carriage
; return, %n if there is none; %n is a multiple of 16. A byte is in the set
; if the table entry its low nibble selects is the byte itself.
define i64 @first_outside(ptr %p, i64 %n) #0 {
entry:
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %done, label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %more ]
  %at = getelementptr inbounds i8, ptr %p, i64 %i
  %bytes = load <16 x i8>, ptr %at, align 1
  %low = and <16 x i8> %bytes, splat (i8 15)
  %entries = call <16 x i8> @llvm.x86.ssse3.pshuf.b.128(<16 x i8> <i8 32, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 9, i8 10, i8 0, i8 0, i8 13, i8 0, i8 0>, <16 x i8> %low)
  %outside = icmp ne <16 x i8> %entries, %bytes
  %bits = bitcast <16 x i1> %outside to i16
  %none = icmp eq i16 %bits, 0
  br i1 %none, label %more, label %found
more:
  %next = add i64 %i, 16
  %end = icmp eq i64 %next, %n
  br i1 %end, label %done, label %loop
found:
  %lane = call i16 @llvm.cttz.i16(i16 %bits, i1 true)
  %wide = zext i16 %lane to i64
  %index = add i64 %i, %wide
  ret i64 %index
done:
  ret i64 %n
}

; Only the bits: the `xor` of the equal lanes' bits.
define i16 @ne_bits_16i8(ptr %p, ptr %q) #0 {
  %a = load <16 x i8>, ptr %p, align 1
  %b = load <16 x i8>, ptr %q, align 1
  %c = icmp ne <16 x i8> %a, %b
  %m = bitcast <16 x i1> %c to i16
  ret i16 %m
}

; A test of the bits against a constant other than zero, and their count.
define i32 @ne_count_4i32(ptr %p, ptr %q) #0 {
  %a = load <4 x i32>, ptr %p, align 1
  %b = load <4 x i32>, ptr %q, align 1
  %c = icmp ne <4 x i32> %a, %b
  %m = bitcast <4 x i1> %c to i4
  %all = icmp eq i4 %m, -1
  %count = call i4 @llvm.ctpop.i4(i4 %m)
  %wide = zext i4 %count to i32
  %result = select i1 %all, i32 100, i32 %wide
  ret i32 %result
}

; 256 bits with AVX2: one `vpmovmskb` of the whole vector.
define i32 @ne_bits_32i8(ptr %p, ptr %q) #0 {
  %a = load <32 x i8>, ptr %p, align 1
  %b = load <32 x i8>, ptr %q, align 1
  %c = icmp ne <32 x i8> %a, %b
  %m = bitcast <32 x i1> %c to i32
  ret i32 %m
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
