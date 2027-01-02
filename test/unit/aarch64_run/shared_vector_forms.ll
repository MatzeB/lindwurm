target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Vector forms the shared rules take on x86 and AArch64 alike: three-way
; compares, splices, the last active lane and arithmetic with overflow,
; their results stored, against their llc copies. Overflow masks are
; stored sign-extended: llc 23 packs the bits of the sum instead of the
; overflow lanes for a bitcast of such a mask.

define void @scmp_v8i8(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i8>, ptr %a, align 1
  %y = load <8 x i8>, ptr %b, align 1
  %r = call <8 x i8> @llvm.scmp.v8i8.v8i8(<8 x i8> %x, <8 x i8> %y)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @ucmp_v8i8(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i8>, ptr %a, align 1
  %y = load <8 x i8>, ptr %b, align 1
  %r = call <8 x i8> @llvm.ucmp.v8i8.v8i8(<8 x i8> %x, <8 x i8> %y)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @splice_left_v8i8(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i8>, ptr %a, align 1
  %y = load <8 x i8>, ptr %b, align 1
  %r = call <8 x i8> @llvm.vector.splice.left.v8i8(<8 x i8> %x, <8 x i8> %y, i32 1)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @splice_right_v8i8(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i8>, ptr %a, align 1
  %y = load <8 x i8>, ptr %b, align 1
  %r = call <8 x i8> @llvm.vector.splice.right.v8i8(<8 x i8> %x, <8 x i8> %y, i32 1)
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @last_active_v8i8(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i8>, ptr %a, align 1
  %y = load <8 x i8>, ptr %b, align 1
  %c = icmp slt <8 x i8> %y, zeroinitializer
  %r = call i8 @llvm.experimental.vector.extract.last.active.v8i8(<8 x i8> %x, <8 x i1> %c, i8 7)
  store i8 %r, ptr %out, align 1
  ret void
}

define void @sadd_v8i8(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i8>, ptr %a, align 1
  %y = load <8 x i8>, ptr %b, align 1
  %s = call { <8 x i8>, <8 x i1> } @llvm.sadd.with.overflow.v8i8(<8 x i8> %x, <8 x i8> %y)
  %r = extractvalue { <8 x i8>, <8 x i1> } %s, 0
  %o = extractvalue { <8 x i8>, <8 x i1> } %s, 1
  store <8 x i8> %r, ptr %out, align 1
  %ow = sext <8 x i1> %o to <8 x i8>
  %po = getelementptr i8, ptr %out, i64 8
  store <8 x i8> %ow, ptr %po, align 1
  ret void
}

define void @uadd_v8i8(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i8>, ptr %a, align 1
  %y = load <8 x i8>, ptr %b, align 1
  %s = call { <8 x i8>, <8 x i1> } @llvm.uadd.with.overflow.v8i8(<8 x i8> %x, <8 x i8> %y)
  %r = extractvalue { <8 x i8>, <8 x i1> } %s, 0
  %o = extractvalue { <8 x i8>, <8 x i1> } %s, 1
  store <8 x i8> %r, ptr %out, align 1
  %ow = sext <8 x i1> %o to <8 x i8>
  %po = getelementptr i8, ptr %out, i64 8
  store <8 x i8> %ow, ptr %po, align 1
  ret void
}

define void @ssub_v8i8(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i8>, ptr %a, align 1
  %y = load <8 x i8>, ptr %b, align 1
  %s = call { <8 x i8>, <8 x i1> } @llvm.ssub.with.overflow.v8i8(<8 x i8> %x, <8 x i8> %y)
  %r = extractvalue { <8 x i8>, <8 x i1> } %s, 0
  %o = extractvalue { <8 x i8>, <8 x i1> } %s, 1
  store <8 x i8> %r, ptr %out, align 1
  %ow = sext <8 x i1> %o to <8 x i8>
  %po = getelementptr i8, ptr %out, i64 8
  store <8 x i8> %ow, ptr %po, align 1
  ret void
}

define void @usub_v8i8(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i8>, ptr %a, align 1
  %y = load <8 x i8>, ptr %b, align 1
  %s = call { <8 x i8>, <8 x i1> } @llvm.usub.with.overflow.v8i8(<8 x i8> %x, <8 x i8> %y)
  %r = extractvalue { <8 x i8>, <8 x i1> } %s, 0
  %o = extractvalue { <8 x i8>, <8 x i1> } %s, 1
  store <8 x i8> %r, ptr %out, align 1
  %ow = sext <8 x i1> %o to <8 x i8>
  %po = getelementptr i8, ptr %out, i64 8
  store <8 x i8> %ow, ptr %po, align 1
  ret void
}

define void @smul_v8i8(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i8>, ptr %a, align 1
  %y = load <8 x i8>, ptr %b, align 1
  %s = call { <8 x i8>, <8 x i1> } @llvm.smul.with.overflow.v8i8(<8 x i8> %x, <8 x i8> %y)
  %r = extractvalue { <8 x i8>, <8 x i1> } %s, 0
  %o = extractvalue { <8 x i8>, <8 x i1> } %s, 1
  store <8 x i8> %r, ptr %out, align 1
  %ow = sext <8 x i1> %o to <8 x i8>
  %po = getelementptr i8, ptr %out, i64 8
  store <8 x i8> %ow, ptr %po, align 1
  ret void
}

define void @umul_v8i8(ptr %a, ptr %b, ptr %out) {
  %x = load <8 x i8>, ptr %a, align 1
  %y = load <8 x i8>, ptr %b, align 1
  %s = call { <8 x i8>, <8 x i1> } @llvm.umul.with.overflow.v8i8(<8 x i8> %x, <8 x i8> %y)
  %r = extractvalue { <8 x i8>, <8 x i1> } %s, 0
  %o = extractvalue { <8 x i8>, <8 x i1> } %s, 1
  store <8 x i8> %r, ptr %out, align 1
  %ow = sext <8 x i1> %o to <8 x i8>
  %po = getelementptr i8, ptr %out, i64 8
  store <8 x i8> %ow, ptr %po, align 1
  ret void
}

define void @scmp_v4i16(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %r = call <4 x i16> @llvm.scmp.v4i16.v4i16(<4 x i16> %x, <4 x i16> %y)
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @ucmp_v4i16(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %r = call <4 x i16> @llvm.ucmp.v4i16.v4i16(<4 x i16> %x, <4 x i16> %y)
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @splice_left_v4i16(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %r = call <4 x i16> @llvm.vector.splice.left.v4i16(<4 x i16> %x, <4 x i16> %y, i32 1)
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @splice_right_v4i16(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %r = call <4 x i16> @llvm.vector.splice.right.v4i16(<4 x i16> %x, <4 x i16> %y, i32 1)
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @last_active_v4i16(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %c = icmp slt <4 x i16> %y, zeroinitializer
  %r = call i16 @llvm.experimental.vector.extract.last.active.v4i16(<4 x i16> %x, <4 x i1> %c, i16 7)
  store i16 %r, ptr %out, align 1
  ret void
}

define void @sadd_v4i16(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %s = call { <4 x i16>, <4 x i1> } @llvm.sadd.with.overflow.v4i16(<4 x i16> %x, <4 x i16> %y)
  %r = extractvalue { <4 x i16>, <4 x i1> } %s, 0
  %o = extractvalue { <4 x i16>, <4 x i1> } %s, 1
  store <4 x i16> %r, ptr %out, align 1
  %ow = sext <4 x i1> %o to <4 x i16>
  %po = getelementptr i8, ptr %out, i64 8
  store <4 x i16> %ow, ptr %po, align 1
  ret void
}

define void @uadd_v4i16(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %s = call { <4 x i16>, <4 x i1> } @llvm.uadd.with.overflow.v4i16(<4 x i16> %x, <4 x i16> %y)
  %r = extractvalue { <4 x i16>, <4 x i1> } %s, 0
  %o = extractvalue { <4 x i16>, <4 x i1> } %s, 1
  store <4 x i16> %r, ptr %out, align 1
  %ow = sext <4 x i1> %o to <4 x i16>
  %po = getelementptr i8, ptr %out, i64 8
  store <4 x i16> %ow, ptr %po, align 1
  ret void
}

define void @ssub_v4i16(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %s = call { <4 x i16>, <4 x i1> } @llvm.ssub.with.overflow.v4i16(<4 x i16> %x, <4 x i16> %y)
  %r = extractvalue { <4 x i16>, <4 x i1> } %s, 0
  %o = extractvalue { <4 x i16>, <4 x i1> } %s, 1
  store <4 x i16> %r, ptr %out, align 1
  %ow = sext <4 x i1> %o to <4 x i16>
  %po = getelementptr i8, ptr %out, i64 8
  store <4 x i16> %ow, ptr %po, align 1
  ret void
}

define void @usub_v4i16(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %s = call { <4 x i16>, <4 x i1> } @llvm.usub.with.overflow.v4i16(<4 x i16> %x, <4 x i16> %y)
  %r = extractvalue { <4 x i16>, <4 x i1> } %s, 0
  %o = extractvalue { <4 x i16>, <4 x i1> } %s, 1
  store <4 x i16> %r, ptr %out, align 1
  %ow = sext <4 x i1> %o to <4 x i16>
  %po = getelementptr i8, ptr %out, i64 8
  store <4 x i16> %ow, ptr %po, align 1
  ret void
}

define void @smul_v4i16(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %s = call { <4 x i16>, <4 x i1> } @llvm.smul.with.overflow.v4i16(<4 x i16> %x, <4 x i16> %y)
  %r = extractvalue { <4 x i16>, <4 x i1> } %s, 0
  %o = extractvalue { <4 x i16>, <4 x i1> } %s, 1
  store <4 x i16> %r, ptr %out, align 1
  %ow = sext <4 x i1> %o to <4 x i16>
  %po = getelementptr i8, ptr %out, i64 8
  store <4 x i16> %ow, ptr %po, align 1
  ret void
}

define void @umul_v4i16(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %s = call { <4 x i16>, <4 x i1> } @llvm.umul.with.overflow.v4i16(<4 x i16> %x, <4 x i16> %y)
  %r = extractvalue { <4 x i16>, <4 x i1> } %s, 0
  %o = extractvalue { <4 x i16>, <4 x i1> } %s, 1
  store <4 x i16> %r, ptr %out, align 1
  %ow = sext <4 x i1> %o to <4 x i16>
  %po = getelementptr i8, ptr %out, i64 8
  store <4 x i16> %ow, ptr %po, align 1
  ret void
}

define void @scmp_v4i32(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %r = call <4 x i32> @llvm.scmp.v4i32.v4i32(<4 x i32> %x, <4 x i32> %y)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @ucmp_v4i32(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %r = call <4 x i32> @llvm.ucmp.v4i32.v4i32(<4 x i32> %x, <4 x i32> %y)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @splice_left_v4i32(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %r = call <4 x i32> @llvm.vector.splice.left.v4i32(<4 x i32> %x, <4 x i32> %y, i32 1)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @splice_right_v4i32(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %r = call <4 x i32> @llvm.vector.splice.right.v4i32(<4 x i32> %x, <4 x i32> %y, i32 1)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @last_active_v4i32(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %c = icmp slt <4 x i32> %y, zeroinitializer
  %r = call i32 @llvm.experimental.vector.extract.last.active.v4i32(<4 x i32> %x, <4 x i1> %c, i32 7)
  store i32 %r, ptr %out, align 1
  ret void
}

define void @sadd_v4i32(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %s = call { <4 x i32>, <4 x i1> } @llvm.sadd.with.overflow.v4i32(<4 x i32> %x, <4 x i32> %y)
  %r = extractvalue { <4 x i32>, <4 x i1> } %s, 0
  %o = extractvalue { <4 x i32>, <4 x i1> } %s, 1
  store <4 x i32> %r, ptr %out, align 1
  %ow = sext <4 x i1> %o to <4 x i32>
  %po = getelementptr i8, ptr %out, i64 16
  store <4 x i32> %ow, ptr %po, align 1
  ret void
}

define void @uadd_v4i32(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %s = call { <4 x i32>, <4 x i1> } @llvm.uadd.with.overflow.v4i32(<4 x i32> %x, <4 x i32> %y)
  %r = extractvalue { <4 x i32>, <4 x i1> } %s, 0
  %o = extractvalue { <4 x i32>, <4 x i1> } %s, 1
  store <4 x i32> %r, ptr %out, align 1
  %ow = sext <4 x i1> %o to <4 x i32>
  %po = getelementptr i8, ptr %out, i64 16
  store <4 x i32> %ow, ptr %po, align 1
  ret void
}

define void @ssub_v4i32(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %s = call { <4 x i32>, <4 x i1> } @llvm.ssub.with.overflow.v4i32(<4 x i32> %x, <4 x i32> %y)
  %r = extractvalue { <4 x i32>, <4 x i1> } %s, 0
  %o = extractvalue { <4 x i32>, <4 x i1> } %s, 1
  store <4 x i32> %r, ptr %out, align 1
  %ow = sext <4 x i1> %o to <4 x i32>
  %po = getelementptr i8, ptr %out, i64 16
  store <4 x i32> %ow, ptr %po, align 1
  ret void
}

define void @usub_v4i32(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %s = call { <4 x i32>, <4 x i1> } @llvm.usub.with.overflow.v4i32(<4 x i32> %x, <4 x i32> %y)
  %r = extractvalue { <4 x i32>, <4 x i1> } %s, 0
  %o = extractvalue { <4 x i32>, <4 x i1> } %s, 1
  store <4 x i32> %r, ptr %out, align 1
  %ow = sext <4 x i1> %o to <4 x i32>
  %po = getelementptr i8, ptr %out, i64 16
  store <4 x i32> %ow, ptr %po, align 1
  ret void
}

define void @smul_v4i32(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %s = call { <4 x i32>, <4 x i1> } @llvm.smul.with.overflow.v4i32(<4 x i32> %x, <4 x i32> %y)
  %r = extractvalue { <4 x i32>, <4 x i1> } %s, 0
  %o = extractvalue { <4 x i32>, <4 x i1> } %s, 1
  store <4 x i32> %r, ptr %out, align 1
  %ow = sext <4 x i1> %o to <4 x i32>
  %po = getelementptr i8, ptr %out, i64 16
  store <4 x i32> %ow, ptr %po, align 1
  ret void
}

define void @umul_v4i32(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %s = call { <4 x i32>, <4 x i1> } @llvm.umul.with.overflow.v4i32(<4 x i32> %x, <4 x i32> %y)
  %r = extractvalue { <4 x i32>, <4 x i1> } %s, 0
  %o = extractvalue { <4 x i32>, <4 x i1> } %s, 1
  store <4 x i32> %r, ptr %out, align 1
  %ow = sext <4 x i1> %o to <4 x i32>
  %po = getelementptr i8, ptr %out, i64 16
  store <4 x i32> %ow, ptr %po, align 1
  ret void
}

define void @scmp_v1i64(ptr %a, ptr %b, ptr %out) {
  %x = load <1 x i64>, ptr %a, align 1
  %y = load <1 x i64>, ptr %b, align 1
  %r = call <1 x i64> @llvm.scmp.v1i64.v1i64(<1 x i64> %x, <1 x i64> %y)
  store <1 x i64> %r, ptr %out, align 1
  ret void
}

define void @ucmp_v1i64(ptr %a, ptr %b, ptr %out) {
  %x = load <1 x i64>, ptr %a, align 1
  %y = load <1 x i64>, ptr %b, align 1
  %r = call <1 x i64> @llvm.ucmp.v1i64.v1i64(<1 x i64> %x, <1 x i64> %y)
  store <1 x i64> %r, ptr %out, align 1
  ret void
}

define void @last_active_v1i64(ptr %a, ptr %b, ptr %out) {
  %x = load <1 x i64>, ptr %a, align 1
  %y = load <1 x i64>, ptr %b, align 1
  %c = icmp slt <1 x i64> %y, zeroinitializer
  %r = call i64 @llvm.experimental.vector.extract.last.active.v1i64(<1 x i64> %x, <1 x i1> %c, i64 7)
  store i64 %r, ptr %out, align 1
  ret void
}

define void @sadd_v1i64(ptr %a, ptr %b, ptr %out) {
  %x = load <1 x i64>, ptr %a, align 1
  %y = load <1 x i64>, ptr %b, align 1
  %s = call { <1 x i64>, <1 x i1> } @llvm.sadd.with.overflow.v1i64(<1 x i64> %x, <1 x i64> %y)
  %r = extractvalue { <1 x i64>, <1 x i1> } %s, 0
  %o = extractvalue { <1 x i64>, <1 x i1> } %s, 1
  store <1 x i64> %r, ptr %out, align 1
  %ow = sext <1 x i1> %o to <1 x i64>
  %po = getelementptr i8, ptr %out, i64 8
  store <1 x i64> %ow, ptr %po, align 1
  ret void
}

define void @uadd_v1i64(ptr %a, ptr %b, ptr %out) {
  %x = load <1 x i64>, ptr %a, align 1
  %y = load <1 x i64>, ptr %b, align 1
  %s = call { <1 x i64>, <1 x i1> } @llvm.uadd.with.overflow.v1i64(<1 x i64> %x, <1 x i64> %y)
  %r = extractvalue { <1 x i64>, <1 x i1> } %s, 0
  %o = extractvalue { <1 x i64>, <1 x i1> } %s, 1
  store <1 x i64> %r, ptr %out, align 1
  %ow = sext <1 x i1> %o to <1 x i64>
  %po = getelementptr i8, ptr %out, i64 8
  store <1 x i64> %ow, ptr %po, align 1
  ret void
}

define void @ssub_v1i64(ptr %a, ptr %b, ptr %out) {
  %x = load <1 x i64>, ptr %a, align 1
  %y = load <1 x i64>, ptr %b, align 1
  %s = call { <1 x i64>, <1 x i1> } @llvm.ssub.with.overflow.v1i64(<1 x i64> %x, <1 x i64> %y)
  %r = extractvalue { <1 x i64>, <1 x i1> } %s, 0
  %o = extractvalue { <1 x i64>, <1 x i1> } %s, 1
  store <1 x i64> %r, ptr %out, align 1
  %ow = sext <1 x i1> %o to <1 x i64>
  %po = getelementptr i8, ptr %out, i64 8
  store <1 x i64> %ow, ptr %po, align 1
  ret void
}

define void @usub_v1i64(ptr %a, ptr %b, ptr %out) {
  %x = load <1 x i64>, ptr %a, align 1
  %y = load <1 x i64>, ptr %b, align 1
  %s = call { <1 x i64>, <1 x i1> } @llvm.usub.with.overflow.v1i64(<1 x i64> %x, <1 x i64> %y)
  %r = extractvalue { <1 x i64>, <1 x i1> } %s, 0
  %o = extractvalue { <1 x i64>, <1 x i1> } %s, 1
  store <1 x i64> %r, ptr %out, align 1
  %ow = sext <1 x i1> %o to <1 x i64>
  %po = getelementptr i8, ptr %out, i64 8
  store <1 x i64> %ow, ptr %po, align 1
  ret void
}

define void @scmp_v2i64(ptr %a, ptr %b, ptr %out) {
  %x = load <2 x i64>, ptr %a, align 1
  %y = load <2 x i64>, ptr %b, align 1
  %r = call <2 x i64> @llvm.scmp.v2i64.v2i64(<2 x i64> %x, <2 x i64> %y)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @ucmp_v2i64(ptr %a, ptr %b, ptr %out) {
  %x = load <2 x i64>, ptr %a, align 1
  %y = load <2 x i64>, ptr %b, align 1
  %r = call <2 x i64> @llvm.ucmp.v2i64.v2i64(<2 x i64> %x, <2 x i64> %y)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @splice_left_v2i64(ptr %a, ptr %b, ptr %out) {
  %x = load <2 x i64>, ptr %a, align 1
  %y = load <2 x i64>, ptr %b, align 1
  %r = call <2 x i64> @llvm.vector.splice.left.v2i64(<2 x i64> %x, <2 x i64> %y, i32 1)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @splice_right_v2i64(ptr %a, ptr %b, ptr %out) {
  %x = load <2 x i64>, ptr %a, align 1
  %y = load <2 x i64>, ptr %b, align 1
  %r = call <2 x i64> @llvm.vector.splice.right.v2i64(<2 x i64> %x, <2 x i64> %y, i32 1)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @last_active_v2i64(ptr %a, ptr %b, ptr %out) {
  %x = load <2 x i64>, ptr %a, align 1
  %y = load <2 x i64>, ptr %b, align 1
  %c = icmp slt <2 x i64> %y, zeroinitializer
  %r = call i64 @llvm.experimental.vector.extract.last.active.v2i64(<2 x i64> %x, <2 x i1> %c, i64 7)
  store i64 %r, ptr %out, align 1
  ret void
}

define void @sadd_v2i64(ptr %a, ptr %b, ptr %out) {
  %x = load <2 x i64>, ptr %a, align 1
  %y = load <2 x i64>, ptr %b, align 1
  %s = call { <2 x i64>, <2 x i1> } @llvm.sadd.with.overflow.v2i64(<2 x i64> %x, <2 x i64> %y)
  %r = extractvalue { <2 x i64>, <2 x i1> } %s, 0
  %o = extractvalue { <2 x i64>, <2 x i1> } %s, 1
  store <2 x i64> %r, ptr %out, align 1
  %ow = sext <2 x i1> %o to <2 x i64>
  %po = getelementptr i8, ptr %out, i64 16
  store <2 x i64> %ow, ptr %po, align 1
  ret void
}

define void @uadd_v2i64(ptr %a, ptr %b, ptr %out) {
  %x = load <2 x i64>, ptr %a, align 1
  %y = load <2 x i64>, ptr %b, align 1
  %s = call { <2 x i64>, <2 x i1> } @llvm.uadd.with.overflow.v2i64(<2 x i64> %x, <2 x i64> %y)
  %r = extractvalue { <2 x i64>, <2 x i1> } %s, 0
  %o = extractvalue { <2 x i64>, <2 x i1> } %s, 1
  store <2 x i64> %r, ptr %out, align 1
  %ow = sext <2 x i1> %o to <2 x i64>
  %po = getelementptr i8, ptr %out, i64 16
  store <2 x i64> %ow, ptr %po, align 1
  ret void
}

define void @ssub_v2i64(ptr %a, ptr %b, ptr %out) {
  %x = load <2 x i64>, ptr %a, align 1
  %y = load <2 x i64>, ptr %b, align 1
  %s = call { <2 x i64>, <2 x i1> } @llvm.ssub.with.overflow.v2i64(<2 x i64> %x, <2 x i64> %y)
  %r = extractvalue { <2 x i64>, <2 x i1> } %s, 0
  %o = extractvalue { <2 x i64>, <2 x i1> } %s, 1
  store <2 x i64> %r, ptr %out, align 1
  %ow = sext <2 x i1> %o to <2 x i64>
  %po = getelementptr i8, ptr %out, i64 16
  store <2 x i64> %ow, ptr %po, align 1
  ret void
}

define void @usub_v2i64(ptr %a, ptr %b, ptr %out) {
  %x = load <2 x i64>, ptr %a, align 1
  %y = load <2 x i64>, ptr %b, align 1
  %s = call { <2 x i64>, <2 x i1> } @llvm.usub.with.overflow.v2i64(<2 x i64> %x, <2 x i64> %y)
  %r = extractvalue { <2 x i64>, <2 x i1> } %s, 0
  %o = extractvalue { <2 x i64>, <2 x i1> } %s, 1
  store <2 x i64> %r, ptr %out, align 1
  %ow = sext <2 x i1> %o to <2 x i64>
  %po = getelementptr i8, ptr %out, i64 16
  store <2 x i64> %ow, ptr %po, align 1
  ret void
}

declare <1 x i64> @llvm.scmp.v1i64.v1i64(<1 x i64>, <1 x i64>)
declare <1 x i64> @llvm.ucmp.v1i64.v1i64(<1 x i64>, <1 x i64>)
declare <2 x i64> @llvm.scmp.v2i64.v2i64(<2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.ucmp.v2i64.v2i64(<2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.vector.splice.left.v2i64(<2 x i64>, <2 x i64>, i32)
declare <2 x i64> @llvm.vector.splice.right.v2i64(<2 x i64>, <2 x i64>, i32)
declare <4 x i16> @llvm.scmp.v4i16.v4i16(<4 x i16>, <4 x i16>)
declare <4 x i16> @llvm.ucmp.v4i16.v4i16(<4 x i16>, <4 x i16>)
declare <4 x i16> @llvm.vector.splice.left.v4i16(<4 x i16>, <4 x i16>, i32)
declare <4 x i16> @llvm.vector.splice.right.v4i16(<4 x i16>, <4 x i16>, i32)
declare <4 x i32> @llvm.scmp.v4i32.v4i32(<4 x i32>, <4 x i32>)
declare <4 x i32> @llvm.ucmp.v4i32.v4i32(<4 x i32>, <4 x i32>)
declare <4 x i32> @llvm.vector.splice.left.v4i32(<4 x i32>, <4 x i32>, i32)
declare <4 x i32> @llvm.vector.splice.right.v4i32(<4 x i32>, <4 x i32>, i32)
declare <8 x i8> @llvm.scmp.v8i8.v8i8(<8 x i8>, <8 x i8>)
declare <8 x i8> @llvm.ucmp.v8i8.v8i8(<8 x i8>, <8 x i8>)
declare <8 x i8> @llvm.vector.splice.left.v8i8(<8 x i8>, <8 x i8>, i32)
declare <8 x i8> @llvm.vector.splice.right.v8i8(<8 x i8>, <8 x i8>, i32)
declare i16 @llvm.experimental.vector.extract.last.active.v4i16(<4 x i16>, <4 x i1>, i16)
declare i32 @llvm.experimental.vector.extract.last.active.v4i32(<4 x i32>, <4 x i1>, i32)
declare i64 @llvm.experimental.vector.extract.last.active.v1i64(<1 x i64>, <1 x i1>, i64)
declare i64 @llvm.experimental.vector.extract.last.active.v2i64(<2 x i64>, <2 x i1>, i64)
declare i8 @llvm.experimental.vector.extract.last.active.v8i8(<8 x i8>, <8 x i1>, i8)
declare { <1 x i64>, <1 x i1> } @llvm.sadd.with.overflow.v1i64(<1 x i64>, <1 x i64>)
declare { <1 x i64>, <1 x i1> } @llvm.ssub.with.overflow.v1i64(<1 x i64>, <1 x i64>)
declare { <1 x i64>, <1 x i1> } @llvm.uadd.with.overflow.v1i64(<1 x i64>, <1 x i64>)
declare { <1 x i64>, <1 x i1> } @llvm.usub.with.overflow.v1i64(<1 x i64>, <1 x i64>)
declare { <2 x i64>, <2 x i1> } @llvm.sadd.with.overflow.v2i64(<2 x i64>, <2 x i64>)
declare { <2 x i64>, <2 x i1> } @llvm.ssub.with.overflow.v2i64(<2 x i64>, <2 x i64>)
declare { <2 x i64>, <2 x i1> } @llvm.uadd.with.overflow.v2i64(<2 x i64>, <2 x i64>)
declare { <2 x i64>, <2 x i1> } @llvm.usub.with.overflow.v2i64(<2 x i64>, <2 x i64>)
declare { <4 x i16>, <4 x i1> } @llvm.sadd.with.overflow.v4i16(<4 x i16>, <4 x i16>)
declare { <4 x i16>, <4 x i1> } @llvm.smul.with.overflow.v4i16(<4 x i16>, <4 x i16>)
declare { <4 x i16>, <4 x i1> } @llvm.ssub.with.overflow.v4i16(<4 x i16>, <4 x i16>)
declare { <4 x i16>, <4 x i1> } @llvm.uadd.with.overflow.v4i16(<4 x i16>, <4 x i16>)
declare { <4 x i16>, <4 x i1> } @llvm.umul.with.overflow.v4i16(<4 x i16>, <4 x i16>)
declare { <4 x i16>, <4 x i1> } @llvm.usub.with.overflow.v4i16(<4 x i16>, <4 x i16>)
declare { <4 x i32>, <4 x i1> } @llvm.sadd.with.overflow.v4i32(<4 x i32>, <4 x i32>)
declare { <4 x i32>, <4 x i1> } @llvm.smul.with.overflow.v4i32(<4 x i32>, <4 x i32>)
declare { <4 x i32>, <4 x i1> } @llvm.ssub.with.overflow.v4i32(<4 x i32>, <4 x i32>)
declare { <4 x i32>, <4 x i1> } @llvm.uadd.with.overflow.v4i32(<4 x i32>, <4 x i32>)
declare { <4 x i32>, <4 x i1> } @llvm.umul.with.overflow.v4i32(<4 x i32>, <4 x i32>)
declare { <4 x i32>, <4 x i1> } @llvm.usub.with.overflow.v4i32(<4 x i32>, <4 x i32>)
declare { <8 x i8>, <8 x i1> } @llvm.sadd.with.overflow.v8i8(<8 x i8>, <8 x i8>)
declare { <8 x i8>, <8 x i1> } @llvm.smul.with.overflow.v8i8(<8 x i8>, <8 x i8>)
declare { <8 x i8>, <8 x i1> } @llvm.ssub.with.overflow.v8i8(<8 x i8>, <8 x i8>)
declare { <8 x i8>, <8 x i1> } @llvm.uadd.with.overflow.v8i8(<8 x i8>, <8 x i8>)
declare { <8 x i8>, <8 x i1> } @llvm.umul.with.overflow.v8i8(<8 x i8>, <8 x i8>)
declare { <8 x i8>, <8 x i1> } @llvm.usub.with.overflow.v8i8(<8 x i8>, <8 x i8>)
