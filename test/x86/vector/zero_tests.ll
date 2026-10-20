; Whole-vector zero tests in the forms clang emits, as 403.gcc has them:
; or-reductions of the lanes by shuffles or by llvm.vector.reduce.or, the
; vector bitcast to one wide integer, and the lanes of a compare reduced
; to "any lane differs" or "all lanes are equal". With SSE4.1 each is one
; ptest; the *_sse2 copies keep the lane-wise code.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @llvm.vector.reduce.or.v2i64(<2 x i64>)
declare i32 @llvm.vector.reduce.or.v4i32(<4 x i32>)
declare i64 @llvm.vector.reduce.or.v4i64(<4 x i64>)
declare i1 @llvm.vector.reduce.or.v4i1(<4 x i1>)
declare i1 @llvm.vector.reduce.and.v4i1(<4 x i1>)

; bitmap_operation: the or of both lanes by a shuffle, compared with zero.
define i32 @shuffle_zero(ptr %p) #0 {
  %v = load <2 x i64>, ptr %p, align 8
  %s = shufflevector <2 x i64> %v, <2 x i64> poison, <2 x i32> <i32 1, i32 poison>
  %o = or <2 x i64> %s, %v
  %e = extractelement <2 x i64> %o, i64 0
  %z = icmp eq i64 %e, 0
  br i1 %z, label %zero, label %nonzero
zero:
  ret i32 1
nonzero:
  ret i32 0
}

; bitmap_operation: whether any lane of the new value differs from the old.
define i32 @shuffle_any_ne(ptr %p, ptr %q) #0 {
  %a = load <2 x i64>, ptr %p, align 8
  %b = load <2 x i64>, ptr %q, align 8
  %c = icmp ne <2 x i64> %a, %b
  %s = shufflevector <2 x i1> %c, <2 x i1> poison, <2 x i32> <i32 1, i32 poison>
  %o = or <2 x i1> %c, %s
  %e = extractelement <2 x i1> %o, i64 0
  %r = zext i1 %e to i32
  ret i32 %r
}

; Four lanes take two shuffle steps.
define i32 @shuffle_zero_v4i32(ptr %p) #0 {
  %v = load <4 x i32>, ptr %p, align 4
  %s1 = shufflevector <4 x i32> %v, <4 x i32> poison, <4 x i32> <i32 2, i32 3, i32 poison, i32 poison>
  %o1 = or <4 x i32> %v, %s1
  %s2 = shufflevector <4 x i32> %o1, <4 x i32> poison, <4 x i32> <i32 1, i32 poison, i32 poison, i32 poison>
  %o2 = or <4 x i32> %o1, %s2
  %e = extractelement <4 x i32> %o2, i64 0
  %z = icmp ne i32 %e, 0
  %r = zext i1 %z to i32
  ret i32 %r
}

define i32 @reduce_zero(ptr %p) #0 {
  %v = load <2 x i64>, ptr %p, align 8
  %o = call i64 @llvm.vector.reduce.or.v2i64(<2 x i64> %v)
  %z = icmp eq i64 %o, 0
  %r = select i1 %z, i32 7, i32 9
  ret i32 %r
}

; ptest of the two operands of an `and`, without computing it.
define i32 @reduce_and_zero(ptr %p, ptr %q) #0 {
  %a = load <4 x i32>, ptr %p, align 4
  %b = load <4 x i32>, ptr %q, align 4
  %m = and <4 x i32> %a, %b
  %o = call i32 @llvm.vector.reduce.or.v4i32(<4 x i32> %m)
  %z = icmp ne i32 %o, 0
  %r = zext i1 %z to i32
  ret i32 %r
}

define i32 @bitcast_zero(ptr %p) #0 {
  %v = load <2 x i64>, ptr %p, align 8
  %w = bitcast <2 x i64> %v to i128
  %z = icmp eq i128 %w, 0
  %r = zext i1 %z to i32
  ret i32 %r
}

define i32 @bitcast_equal(ptr %p, ptr %q) #0 {
  %a = load <8 x i16>, ptr %p, align 2
  %b = load <8 x i16>, ptr %q, align 2
  %x = bitcast <8 x i16> %a to i128
  %y = bitcast <8 x i16> %b to i128
  %e = icmp eq i128 %x, %y
  %r = zext i1 %e to i32
  ret i32 %r
}

; real.c: no lane of a frozen vector is nonzero.
define i32 @mask_none_ne_zero(ptr %p) #0 {
  %v = load <8 x i16>, ptr %p, align 2
  %f = freeze <8 x i16> %v
  %c = icmp ne <8 x i16> %f, zeroinitializer
  %m = bitcast <8 x i1> %c to i8
  %z = icmp eq i8 %m, 0
  %r = zext i1 %z to i32
  ret i32 %r
}

define i32 @mask_all_eq(ptr %p, ptr %q) #0 {
  %a = load <4 x i32>, ptr %p, align 4
  %b = load <4 x i32>, ptr %q, align 4
  %c = icmp eq <4 x i32> %a, %b
  %m = bitcast <4 x i1> %c to i4
  %all = icmp eq i4 %m, -1
  %r = zext i1 %all to i32
  ret i32 %r
}

define i32 @mask_not_all_eq(ptr %p, ptr %q) #0 {
  %a = load <4 x i32>, ptr %p, align 4
  %b = load <4 x i32>, ptr %q, align 4
  %c = icmp eq <4 x i32> %a, %b
  %m = bitcast <4 x i1> %c to i4
  %all = icmp ne i4 %m, -1
  %r = zext i1 %all to i32
  ret i32 %r
}

define i32 @reduce_any_ne(ptr %p, ptr %q) #0 {
  %a = load <4 x i32>, ptr %p, align 4
  %b = load <4 x i32>, ptr %q, align 4
  %c = icmp ne <4 x i32> %a, %b
  %any = call i1 @llvm.vector.reduce.or.v4i1(<4 x i1> %c)
  %r = zext i1 %any to i32
  ret i32 %r
}

define i32 @reduce_all_eq(ptr %p, ptr %q) #0 {
  %a = load <4 x i32>, ptr %p, align 4
  %b = load <4 x i32>, ptr %q, align 4
  %c = icmp eq <4 x i32> %a, %b
  %all = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %c)
  %r = zext i1 %all to i32
  ret i32 %r
}

; Whether any lane is equal needs each lane's result: no ptest.
define i32 @mask_any_eq(ptr %p, ptr %q) #0 {
  %a = load <4 x i32>, ptr %p, align 4
  %b = load <4 x i32>, ptr %q, align 4
  %c = icmp eq <4 x i32> %a, %b
  %m = bitcast <4 x i1> %c to i4
  %any = icmp ne i4 %m, 0
  %r = zext i1 %any to i32
  ret i32 %r
}

; local-alloc.c: 32 bytes compared, a 256-bit ptest with AVX.
define i32 @mask_any_ne_v32i8(ptr %p, ptr %q) #1 {
  %a = load <32 x i8>, ptr %p, align 1
  %b = load <32 x i8>, ptr %q, align 1
  %c = icmp ne <32 x i8> %a, %b
  %m = bitcast <32 x i1> %c to i32
  %any = icmp ne i32 %m, 0
  %r = zext i1 %any to i32
  ret i32 %r
}

define i32 @reduce_zero_v4i64(ptr %p) #1 {
  %v = load <4 x i64>, ptr %p, align 8
  %o = call i64 @llvm.vector.reduce.or.v4i64(<4 x i64> %v)
  %z = icmp eq i64 %o, 0
  %r = zext i1 %z to i32
  ret i32 %r
}

; Without AVX the halves are or-ed first.
define i32 @reduce_zero_v4i64_sse41(ptr %p) #0 {
  %v = load <4 x i64>, ptr %p, align 8
  %o = call i64 @llvm.vector.reduce.or.v4i64(<4 x i64> %v)
  %z = icmp eq i64 %o, 0
  %r = zext i1 %z to i32
  ret i32 %r
}

define i32 @shuffle_zero_sse2(ptr %p) #2 {
  %v = load <2 x i64>, ptr %p, align 8
  %s = shufflevector <2 x i64> %v, <2 x i64> poison, <2 x i32> <i32 1, i32 poison>
  %o = or <2 x i64> %s, %v
  %e = extractelement <2 x i64> %o, i64 0
  %z = icmp eq i64 %e, 0
  %r = zext i1 %z to i32
  ret i32 %r
}

define i32 @mask_all_eq_sse2(ptr %p, ptr %q) #2 {
  %a = load <4 x i32>, ptr %p, align 4
  %b = load <4 x i32>, ptr %q, align 4
  %c = icmp eq <4 x i32> %a, %b
  %m = bitcast <4 x i1> %c to i4
  %all = icmp eq i4 %m, -1
  %r = zext i1 %all to i32
  ret i32 %r
}

attributes #0 = { nounwind "target-features"="+sse4.1" }
attributes #1 = { nounwind "target-features"="+avx2" }
attributes #2 = { nounwind }
