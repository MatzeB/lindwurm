; Vector constant expressions taken apart lane by lane: a GEP of a vector
; of indices, as football's gather of struct fields reads, nested in a byte
; GEP; and a vector inside an aggregate (doc/vector_legalization.md,
; step 5).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@table = global [8 x { i32, i32 }] [{ i32, i32 } { i32 0, i32 100 }, { i32, i32 } { i32 1, i32 101 }, { i32, i32 } { i32 2, i32 102 }, { i32, i32 } { i32 3, i32 103 }, { i32, i32 } { i32 4, i32 104 }, { i32, i32 } { i32 5, i32 105 }, { i32, i32 } { i32 6, i32 106 }, { i32, i32 } { i32 7, i32 107 }], align 4

declare <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr>, i32, <4 x i1>, <4 x i32>)

; The second field of entries 2 to 5, summed with a vector: the gather goes
; lane by lane, its addresses the lanes of the constant.
define void @second_fields(ptr %out, ptr %in) {
  %g = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> getelementptr inbounds nuw (i8, <4 x ptr> getelementptr inbounds nuw ([8 x { i32, i32 }], ptr @table, <4 x i64> zeroinitializer, <4 x i64> <i64 2, i64 3, i64 4, i64 5>), i64 4), i32 4, <4 x i1> splat (i1 true), <4 x i32> poison)
  %v = load <4 x i32>, ptr %in, align 4
  %s = add <4 x i32> %g, %v
  store <4 x i32> %s, ptr %out, align 4
  ret void
}

; A vector of addresses stored as it is: the constant's pieces.
define void @addresses(ptr %out) {
  store <4 x ptr> getelementptr inbounds nuw ([8 x { i32, i32 }], ptr @table, <4 x i64> zeroinitializer, <4 x i64> <i64 0, i64 1, i64 6, i64 7>), ptr %out, align 8
  ret void
}

declare <2 x float> @llvm.sin.v2f32(<2 x float>)

; Bullet's shape: a legal vector inside a returned struct stays whole next
; to an operation that goes lane by lane.
define { <2 x float>, float } @sine_pair(<2 x float> %v, float %f) {
  %s = call <2 x float> @llvm.sin.v2f32(<2 x float> %v)
  %t = fadd <2 x float> %s, %v
  %a = insertvalue { <2 x float>, float } poison, <2 x float> %t, 0
  %b = insertvalue { <2 x float>, float } %a, float %f, 1
  ret { <2 x float>, float } %b
}
