; A masked gather through a broadcast address, as the loop vectorizer makes
; of a load that only some iterations execute: the index is the zero vector,
; and so is the destination's start, the unused pass-through. An AVX2 gather
; faults if its destination, mask and index do not have three registers.
target triple = "x86_64-unknown-linux-gnu"

define void @broadcast_where(ptr %p, ptr %keys, ptr %out, i1 %go) #0 {
entry:
  %ins = insertelement <8 x ptr> poison, ptr %p, i64 0
  %splat = shufflevector <8 x ptr> %ins, <8 x ptr> poison, <8 x i32> zeroinitializer
  br i1 %go, label %body, label %done

body:
  %k = load <8 x i32>, ptr %keys, align 4
  %m = icmp sgt <8 x i32> %k, zeroinitializer
  %g = call <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr> align 4 %splat, <8 x i1> %m, <8 x i32> poison)
  %sum = add <8 x i32> %g, %k
  %r = select <8 x i1> %m, <8 x i32> %sum, <8 x i32> splat (i32 -1)
  store <8 x i32> %r, ptr %out, align 4
  br label %done

done:
  ret void
}

declare <8 x i32> @llvm.masked.gather.v8i32.v8p0(<8 x ptr>, <8 x i1>, <8 x i32>)

attributes #0 = { "target-features"="+avx2,+fast-gather" }
