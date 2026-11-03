; A select whose only readers are vector compares. Their packed mask form is
; still pending when the lane-bound-mask heuristic examines this producer.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define void @bounds_v4i32(ptr %coords, ptr %values, i32 %limit, i1 %enabled, ptr %out) #0 {
  %coordinates = load <4 x i32>, ptr %coords, align 1
  %candidates = load <4 x i32>, ptr %values, align 1
  %nonnegative = icmp sgt <4 x i32> %coordinates, splat (i32 -1)
  %inserted = insertelement <4 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <4 x i1> %inserted, <4 x i1> poison, <4 x i32> zeroinitializer
  %allowed = select <4 x i1> %nonnegative, <4 x i1> %gate, <4 x i1> zeroinitializer
  %stable = freeze <4 x i1> %allowed
  %selected = select <4 x i1> %stable, <4 x i32> %candidates, <4 x i32> splat (i32 -1)
  %low = icmp sgt <4 x i32> %selected, splat (i32 -1)
  %ins = insertelement <4 x i32> poison, i32 %limit, i64 0
  %upper = shufflevector <4 x i32> %ins, <4 x i32> poison, <4 x i32> zeroinitializer
  %high = icmp slt <4 x i32> %selected, %upper
  %inside = select <4 x i1> %low, <4 x i1> %high, <4 x i1> zeroinitializer
  %result = zext <4 x i1> %inside to <4 x i32>
  store <4 x i32> %result, ptr %out, align 1
  ret void
}

attributes #0 = { "target-cpu"="x86-64-v3" }
