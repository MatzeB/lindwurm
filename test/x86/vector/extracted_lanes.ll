; Integer lanes of a loaded vector that scalar code in the load's block
; reads are loaded on their own (isel/extracted_lanes.py): the bytes are in
; memory, and a scalar load spares the move from a vector register to a
; general one in front of the scalar code. SIBsim4's `link_msps` compares
; both fields of a `<2 x i32>` in rejecting guards and subtracts the pair as
; a vector on the few iterations that pass.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare <2 x i32> @llvm.abs.v2i32(<2 x i32>, i1)
declare i32 @llvm.vector.reduce.add.v2i32(<2 x i32>)

; Both lanes guard, the pair is subtracted below the guards: two `cmpl`
; with memory, no `vmovd` or `vpextrd`.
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

; A store between the load and the extract: the lane's load reads what the
; vector load read, so it comes before the store.
define i32 @stored_between(ptr %p, i32 %new) #0 {
  %v = load <4 x i32>, ptr %p, align 4
  %second = getelementptr i32, ptr %p, i64 1
  store i32 %new, ptr %second, align 4
  %old = extractelement <4 x i32> %v, i64 1
  %sum = call i32 @llvm.vector.reduce.add.v4i32(<4 x i32> %v)
  %r = add i32 %sum, %old
  ret i32 %r
}

declare i32 @llvm.vector.reduce.add.v4i32(<4 x i32>)

; A lane needed only in another block stays an extract, which code
; placement keeps there: a load would occupy a register on every path.
define i32 @other_block(ptr %p, i1 %take) #0 {
entry:
  %v = load <4 x i32>, ptr %p, align 4
  %lane = extractelement <4 x i32> %v, i64 2
  br i1 %take, label %taken, label %done

taken:
  %twice = shl i32 %lane, 1
  ret i32 %twice

done:
  %sum = call i32 @llvm.vector.reduce.add.v4i32(<4 x i32> %v)
  ret i32 %sum
}

; Floating-point lanes are read where they are, and a volatile load is
; read once.
define float @float_lane(ptr %p) #0 {
  %v = load <4 x float>, ptr %p, align 4
  %lane = extractelement <4 x float> %v, i64 1
  %first = extractelement <4 x float> %v, i64 0
  %r = fadd float %lane, %first
  ret float %r
}

define i32 @volatile_lane(ptr %p) #0 {
  %v = load volatile <4 x i32>, ptr %p, align 4
  %lane = extractelement <4 x i32> %v, i64 3
  ret i32 %lane
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
