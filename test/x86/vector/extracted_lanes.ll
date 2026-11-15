; A small integer vector whose lanes scalar code reads in the load's block
; is loaded as one word into a general register (isel/extracted_lanes.py):
; the lanes are a copy and a shift of it, and a vector reader in another
; block gets it moved to a vector register there. SIBsim4's `link_msps`
; compares both fields of a `<2 x i32>` in rejecting guards and subtracts
; the pair as a vector on the few iterations that pass.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare <2 x i32> @llvm.abs.v2i32(<2 x i32>, i1)
declare i32 @llvm.vector.reduce.add.v2i32(<2 x i32>)
declare i32 @llvm.vector.reduce.add.v4i32(<4 x i32>)

; Both lanes guard, the pair is subtracted below the guards: `movq` into a
; general register and `shrq`, no `vmovd` or `vpextrd`, and `vmovq` to the
; vector register in the accepted block only.
define i32 @guard_pair(ptr %p, ptr %q, i32 %low, i32 %high) #0 {
entry:
  %pair = load <2 x i32>, ptr %p, align 4
  %a = extractelement <2 x i32> %pair, i64 0
  %b = extractelement <2 x i32> %pair, i64 1
  %c0 = icmp ugt i32 %a, %low
  %c1 = icmp ugt i32 %b, %high
  %c = and i1 %c0, %c1
  br i1 %c, label %accept, label %reject

accept:
  %other = load <2 x i32>, ptr %q, align 4
  %d = sub <2 x i32> %pair, %other
  %abs = call <2 x i32> @llvm.abs.v2i32(<2 x i32> %d, i1 true)
  %sum = call i32 @llvm.vector.reduce.add.v2i32(<2 x i32> %abs)
  ret i32 %sum

reject:
  ret i32 -1
}

; Four words in one quadword: lanes 1 and 3 are shifts by 16 and 48.
define i32 @words(ptr %p) #0 {
  %v = load <4 x i16>, ptr %p, align 2
  %a = extractelement <4 x i16> %v, i64 1
  %b = extractelement <4 x i16> %v, i64 3
  %x = zext i16 %a to i32
  %y = zext i16 %b to i32
  %shifted = shl i32 %y, 16
  %r = or i32 %shifted, %x
  ret i32 %r
}

; A store behind the load: the lanes are the bytes from before it.
define i32 @stored_behind(ptr %p, i32 %new) #0 {
  %v = load <2 x i32>, ptr %p, align 4
  %second = getelementptr i32, ptr %p, i64 1
  store i32 %new, ptr %second, align 4
  %old = extractelement <2 x i32> %v, i64 1
  %first = extractelement <2 x i32> %v, i64 0
  %r = add i32 %old, %first
  ret i32 %r
}

; A vector reader in the load's block: the vector stays in its register,
; and the lane is extracted from it.
define i32 @vector_reader(ptr %p) #0 {
  %v = load <2 x i32>, ptr %p, align 4
  %sum = call i32 @llvm.vector.reduce.add.v2i32(<2 x i32> %v)
  %lane = extractelement <2 x i32> %v, i64 1
  %r = mul i32 %sum, %lane
  ret i32 %r
}

; A lane read only in another block stays an extract, next to its reader.
define i32 @other_block(ptr %p, i1 %take) #0 {
entry:
  %v = load <2 x i32>, ptr %p, align 4
  %lane = extractelement <2 x i32> %v, i64 1
  br i1 %take, label %taken, label %done

taken:
  %twice = shl i32 %lane, 1
  ret i32 %twice

done:
  %sum = call i32 @llvm.vector.reduce.add.v2i32(<2 x i32> %v)
  ret i32 %sum
}

; More than a general register holds, floating-point lanes and a volatile
; load stay as they are.
define i32 @four_dwords(ptr %p) #0 {
  %v = load <4 x i32>, ptr %p, align 4
  %a = extractelement <4 x i32> %v, i64 0
  %b = extractelement <4 x i32> %v, i64 3
  %r = add i32 %a, %b
  ret i32 %r
}

define float @float_lanes(ptr %p) #0 {
  %v = load <2 x float>, ptr %p, align 4
  %lane = extractelement <2 x float> %v, i64 1
  %first = extractelement <2 x float> %v, i64 0
  %r = fadd float %lane, %first
  ret float %r
}

define i32 @volatile_lane(ptr %p) #0 {
  %v = load volatile <2 x i32>, ptr %p, align 4
  %lane = extractelement <2 x i32> %v, i64 1
  ret i32 %lane
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
