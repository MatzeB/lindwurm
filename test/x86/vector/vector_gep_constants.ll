; Constant GEPs whose result is a vector of pointers, as 7zip's Alloc.c and
; SPEC's gcc and gobmk have them after vectorization: a vector of indices
; into a global, a splat base, and such constants as the incoming values of
; a phi and as compare operands. Their lanes are the scalar GEPs of each
; lane's operands. vector_gep_constants_check.ll compares the stored lanes
; with those.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@table = global [16 x i64] zeroinitializer, align 32

define void @indices(ptr %out) #0 {
  store <4 x ptr> getelementptr inbounds nuw ([8 x i8], ptr @table, <4 x i64> <i64 0, i64 1, i64 2, i64 3>), ptr %out, align 8
  ret void
}

define void @splat_base(ptr %out) #0 {
  store <2 x ptr> getelementptr (i64, <2 x ptr> splat (ptr @table), <2 x i64> <i64 5, i64 -1>), ptr %out, align 8
  ret void
}

define void @struct_field(ptr %out) #0 {
  store <2 x ptr> getelementptr ({ i32, [4 x i16] }, ptr @table, <2 x i64> <i64 1, i64 0>, i32 1, <2 x i64> <i64 3, i64 2>), ptr %out, align 8
  ret void
}

define void @phi(i1 %second, ptr %out) #0 {
entry:
  br i1 %second, label %other, label %join
other:
  br label %join
join:
  %p = phi <4 x ptr> [ getelementptr inbounds nuw ([8 x i8], ptr @table, <4 x i64> <i64 0, i64 1, i64 2, i64 3>), %entry ], [ getelementptr inbounds nuw ([8 x i8], ptr @table, <4 x i64> <i64 4, i64 5, i64 6, i64 7>), %other ]
  store <4 x ptr> %p, ptr %out, align 8
  ret void
}

; Each lane that holds its own address in @table becomes null.
define void @compare(ptr %out) #0 {
  %v = load <4 x ptr>, ptr %out, align 8
  %same = icmp eq <4 x ptr> %v, getelementptr inbounds nuw ([8 x i8], ptr @table, <4 x i64> <i64 0, i64 1, i64 2, i64 3>)
  %r = select <4 x i1> %same, <4 x ptr> zeroinitializer, <4 x ptr> %v
  store <4 x ptr> %r, ptr %out, align 8
  ret void
}

attributes #0 = { "target-cpu"="x86-64" }
