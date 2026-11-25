; Reduced by llvm-reduce from the kernel of Rodinia's pathfinder as clang
; compiles it with a profile under ThinLTO: a loop whose gathers go through a
; broadcast address, so that the index of each is the zero vector that also
; starts its destination, with enough vectors live that the zeros are in no
; register at a gather and have to be made again. Made in the destination's
; register, they were then read there as the index, and an AVX2 gather faults
; unless destination, mask and index have three registers.
; The masked loads under zero masks, which then went lane by lane, now leave
; only their pass-through (isel/masked_memory.py).
target triple = "x86_64-unknown-linux-gnu"

define void @shared_zeros() #0 {
.split.preheader:
  %broadcast.splatinsert60 = insertelement <16 x ptr> splat (ptr null), ptr null, i64 0
  br label %vector.body

vector.body:
  %vec.ind = phi <16 x i64> [ zeroinitializer, %.split.preheader ], [ %vec.ind.next, %vector.body ]
  %1 = icmp eq <16 x i64> %vec.ind, zeroinitializer
  %wide.masked.load = tail call <16 x i32> @llvm.masked.load.v16i32.p0(ptr null, <16 x i1> zeroinitializer, <16 x i32> zeroinitializer)
  %wide.masked.load66 = tail call <16 x i32> @llvm.masked.load.v16i32.p0(ptr null, <16 x i1> zeroinitializer, <16 x i32> zeroinitializer)
  %2 = xor <16 x i1> %1, zeroinitializer
  %wide.masked.load67 = tail call <16 x i32> @llvm.masked.load.v16i32.p0(ptr null, <16 x i1> %2, <16 x i32> zeroinitializer)
  %wide.masked.load68 = tail call <16 x i32> @llvm.masked.load.v16i32.p0(ptr null, <16 x i1> zeroinitializer, <16 x i32> zeroinitializer)
  %3 = tail call <16 x i32> @llvm.smin.v16i32(<16 x i32> splat (i32 1), <16 x i32> zeroinitializer)
  %4 = tail call <16 x i32> @llvm.smin.v16i32(<16 x i32> %wide.masked.load67, <16 x i32> %wide.masked.load68)
  %5 = or <16 x i32> %4, %wide.masked.load
  tail call void @llvm.masked.store.v16i32.p0(<16 x i32> %5, ptr null, <16 x i1> %2)
  %broadcast.splat61 = shufflevector <16 x ptr> %broadcast.splatinsert60, <16 x ptr> splat (ptr null), <16 x i32> zeroinitializer
  %wide.masked.gather = tail call <16 x i32> @llvm.masked.gather.v16i32.v16p0(<16 x ptr> %broadcast.splat61, <16 x i1> %1, <16 x i32> zeroinitializer)
  %wide.masked.gather69 = tail call <16 x i32> @llvm.masked.gather.v16i32.v16p0(<16 x ptr> splat (ptr null), <16 x i1> zeroinitializer, <16 x i32> zeroinitializer)
  %vec.ind.next = or <16 x i64> %vec.ind, zeroinitializer
  br label %vector.body
}

declare <16 x i32> @llvm.masked.load.v16i32.p0(ptr, <16 x i1>, <16 x i32>)
declare <16 x i32> @llvm.smin.v16i32(<16 x i32>, <16 x i32>)
declare void @llvm.masked.store.v16i32.p0(<16 x i32>, ptr, <16 x i1>)
declare <16 x i32> @llvm.masked.gather.v16i32.v16p0(<16 x ptr>, <16 x i1>, <16 x i32>)

attributes #0 = { "target-features"="+avx2,+fast-gather" }
