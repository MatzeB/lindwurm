; memcpy, memmove and memset of the sizes lower_memory_intrinsics() expands
; with x86-64-v2 (byte splats by pshufb) and x86-64-v3 (32-byte vectors,
; vpbroadcastb), and around the store budgets, for memory_check.ll to run
; against the C library. The .inline ones expand at every size.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @memcpy_v2_1(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 1, i1 false)
  ret void
}

define void @memmove_v2_1(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 1, i1 false)
  ret void
}

define void @memcpy_v2_2(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 2, i1 false)
  ret void
}

define void @memmove_v2_2(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 2, i1 false)
  ret void
}

define void @memcpy_v2_3(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 3, i1 false)
  ret void
}

define void @memmove_v2_3(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 3, i1 false)
  ret void
}

define void @memcpy_v2_4(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 4, i1 false)
  ret void
}

define void @memmove_v2_4(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 4, i1 false)
  ret void
}

define void @memcpy_v2_5(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 5, i1 false)
  ret void
}

define void @memmove_v2_5(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 5, i1 false)
  ret void
}

define void @memcpy_v2_6(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 6, i1 false)
  ret void
}

define void @memmove_v2_6(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 6, i1 false)
  ret void
}

define void @memcpy_v2_7(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 7, i1 false)
  ret void
}

define void @memmove_v2_7(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 7, i1 false)
  ret void
}

define void @memcpy_v2_8(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 8, i1 false)
  ret void
}

define void @memmove_v2_8(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 8, i1 false)
  ret void
}

define void @memcpy_v2_9(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 9, i1 false)
  ret void
}

define void @memmove_v2_9(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 9, i1 false)
  ret void
}

define void @memcpy_v2_10(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 10, i1 false)
  ret void
}

define void @memmove_v2_10(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 10, i1 false)
  ret void
}

define void @memcpy_v2_11(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 11, i1 false)
  ret void
}

define void @memmove_v2_11(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 11, i1 false)
  ret void
}

define void @memcpy_v2_12(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 12, i1 false)
  ret void
}

define void @memmove_v2_12(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 12, i1 false)
  ret void
}

define void @memcpy_v2_13(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 13, i1 false)
  ret void
}

define void @memmove_v2_13(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 13, i1 false)
  ret void
}

define void @memcpy_v2_14(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 14, i1 false)
  ret void
}

define void @memmove_v2_14(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 14, i1 false)
  ret void
}

define void @memcpy_v2_15(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 15, i1 false)
  ret void
}

define void @memmove_v2_15(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 15, i1 false)
  ret void
}

define void @memcpy_v2_16(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 16, i1 false)
  ret void
}

define void @memmove_v2_16(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 16, i1 false)
  ret void
}

define void @memcpy_v2_17(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 17, i1 false)
  ret void
}

define void @memmove_v2_17(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 17, i1 false)
  ret void
}

define void @memcpy_v2_18(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 18, i1 false)
  ret void
}

define void @memmove_v2_18(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 18, i1 false)
  ret void
}

define void @memcpy_v2_19(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 19, i1 false)
  ret void
}

define void @memmove_v2_19(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 19, i1 false)
  ret void
}

define void @memcpy_v2_20(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 20, i1 false)
  ret void
}

define void @memmove_v2_20(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 20, i1 false)
  ret void
}

define void @memcpy_v2_21(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 21, i1 false)
  ret void
}

define void @memmove_v2_21(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 21, i1 false)
  ret void
}

define void @memcpy_v2_22(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 22, i1 false)
  ret void
}

define void @memmove_v2_22(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 22, i1 false)
  ret void
}

define void @memcpy_v2_23(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 23, i1 false)
  ret void
}

define void @memmove_v2_23(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 23, i1 false)
  ret void
}

define void @memcpy_v2_24(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 24, i1 false)
  ret void
}

define void @memmove_v2_24(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 24, i1 false)
  ret void
}

define void @memcpy_v2_25(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 25, i1 false)
  ret void
}

define void @memmove_v2_25(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 25, i1 false)
  ret void
}

define void @memcpy_v2_26(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 26, i1 false)
  ret void
}

define void @memmove_v2_26(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 26, i1 false)
  ret void
}

define void @memcpy_v2_27(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 27, i1 false)
  ret void
}

define void @memmove_v2_27(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 27, i1 false)
  ret void
}

define void @memcpy_v2_28(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 28, i1 false)
  ret void
}

define void @memmove_v2_28(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 28, i1 false)
  ret void
}

define void @memcpy_v2_29(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 29, i1 false)
  ret void
}

define void @memmove_v2_29(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 29, i1 false)
  ret void
}

define void @memcpy_v2_30(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 30, i1 false)
  ret void
}

define void @memmove_v2_30(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 30, i1 false)
  ret void
}

define void @memcpy_v2_31(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 31, i1 false)
  ret void
}

define void @memmove_v2_31(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 31, i1 false)
  ret void
}

define void @memcpy_v2_32(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 32, i1 false)
  ret void
}

define void @memmove_v2_32(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 32, i1 false)
  ret void
}

define void @memcpy_v2_33(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 33, i1 false)
  ret void
}

define void @memmove_v2_33(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 33, i1 false)
  ret void
}

define void @memcpy_v2_34(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 34, i1 false)
  ret void
}

define void @memmove_v2_34(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 34, i1 false)
  ret void
}

define void @memcpy_v2_47(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 47, i1 false)
  ret void
}

define void @memmove_v2_47(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 47, i1 false)
  ret void
}

define void @memcpy_v2_48(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 48, i1 false)
  ret void
}

define void @memmove_v2_48(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 48, i1 false)
  ret void
}

define void @memcpy_v2_49(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 49, i1 false)
  ret void
}

define void @memmove_v2_49(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 49, i1 false)
  ret void
}

define void @memcpy_v2_63(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 63, i1 false)
  ret void
}

define void @memmove_v2_63(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 63, i1 false)
  ret void
}

define void @memcpy_v2_64(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 64, i1 false)
  ret void
}

define void @memmove_v2_64(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 64, i1 false)
  ret void
}

define void @memcpy_v2_65(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 65, i1 false)
  ret void
}

define void @memmove_v2_65(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 65, i1 false)
  ret void
}

define void @memcpy_v2_80(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 80, i1 false)
  ret void
}

define void @memmove_v2_80(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 80, i1 false)
  ret void
}

define void @memcpy_v2_96(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 96, i1 false)
  ret void
}

define void @memmove_v2_96(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 96, i1 false)
  ret void
}

define void @memcpy_v2_100(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 100, i1 false)
  ret void
}

define void @memmove_v2_100(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 100, i1 false)
  ret void
}

define void @memcpy_v2_128(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 128, i1 false)
  ret void
}

define void @memmove_v2_128(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 128, i1 false)
  ret void
}

define void @memcpy_v2_129(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 129, i1 false)
  ret void
}

define void @memmove_v2_129(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 129, i1 false)
  ret void
}

define void @memcpy_v2_136(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 136, i1 false)
  ret void
}

define void @memmove_v2_136(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 136, i1 false)
  ret void
}

define void @memcpy_v2_200(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 200, i1 false)
  ret void
}

define void @memmove_v2_200(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 200, i1 false)
  ret void
}

define void @memcpy_v2_224(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 224, i1 false)
  ret void
}

define void @memmove_v2_224(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 224, i1 false)
  ret void
}

define void @memcpy_v2_256(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 256, i1 false)
  ret void
}

define void @memmove_v2_256(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 256, i1 false)
  ret void
}

define void @memset_v2_1(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 1, i1 false)
  ret void
}

define void @memset_v2_2(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 2, i1 false)
  ret void
}

define void @memset_v2_3(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 3, i1 false)
  ret void
}

define void @memset_v2_4(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 4, i1 false)
  ret void
}

define void @memset_v2_5(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 5, i1 false)
  ret void
}

define void @memset_v2_6(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 6, i1 false)
  ret void
}

define void @memset_v2_7(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 7, i1 false)
  ret void
}

define void @memset_v2_8(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 8, i1 false)
  ret void
}

define void @memset_v2_9(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 9, i1 false)
  ret void
}

define void @memset_v2_10(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 10, i1 false)
  ret void
}

define void @memset_v2_11(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 11, i1 false)
  ret void
}

define void @memset_v2_12(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 12, i1 false)
  ret void
}

define void @memset_v2_13(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 13, i1 false)
  ret void
}

define void @memset_v2_14(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 14, i1 false)
  ret void
}

define void @memset_v2_15(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 15, i1 false)
  ret void
}

define void @memset_v2_16(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 16, i1 false)
  ret void
}

define void @memset_v2_17(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 17, i1 false)
  ret void
}

define void @memset_v2_18(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 18, i1 false)
  ret void
}

define void @memset_v2_19(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 19, i1 false)
  ret void
}

define void @memset_v2_20(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 20, i1 false)
  ret void
}

define void @memset_v2_21(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 21, i1 false)
  ret void
}

define void @memset_v2_22(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 22, i1 false)
  ret void
}

define void @memset_v2_23(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 23, i1 false)
  ret void
}

define void @memset_v2_24(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 24, i1 false)
  ret void
}

define void @memset_v2_25(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 25, i1 false)
  ret void
}

define void @memset_v2_26(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 26, i1 false)
  ret void
}

define void @memset_v2_27(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 27, i1 false)
  ret void
}

define void @memset_v2_28(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 28, i1 false)
  ret void
}

define void @memset_v2_29(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 29, i1 false)
  ret void
}

define void @memset_v2_30(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 30, i1 false)
  ret void
}

define void @memset_v2_31(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 31, i1 false)
  ret void
}

define void @memset_v2_32(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 32, i1 false)
  ret void
}

define void @memset_v2_33(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 33, i1 false)
  ret void
}

define void @memset_v2_34(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 34, i1 false)
  ret void
}

define void @memset_v2_47(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 47, i1 false)
  ret void
}

define void @memset_v2_48(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 48, i1 false)
  ret void
}

define void @memset_v2_49(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 49, i1 false)
  ret void
}

define void @memset_v2_63(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 63, i1 false)
  ret void
}

define void @memset_v2_64(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 64, i1 false)
  ret void
}

define void @memset_v2_65(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 65, i1 false)
  ret void
}

define void @memset_v2_80(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 80, i1 false)
  ret void
}

define void @memset_v2_96(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 96, i1 false)
  ret void
}

define void @memset_v2_100(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 100, i1 false)
  ret void
}

define void @memset_v2_128(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 128, i1 false)
  ret void
}

define void @memset_v2_129(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 129, i1 false)
  ret void
}

define void @memset_v2_136(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 136, i1 false)
  ret void
}

define void @memset_v2_200(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 200, i1 false)
  ret void
}

define void @memset_v2_224(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 224, i1 false)
  ret void
}

define void @memset_v2_256(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 256, i1 false)
  ret void
}

define void @memset_v2_300(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 300, i1 false)
  ret void
}

define void @memset_v2_400(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 400, i1 false)
  ret void
}

define void @memset_v2_511(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 511, i1 false)
  ret void
}

define void @memset_v2_512(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 512, i1 false)
  ret void
}

define void @memset_a5_v2_7(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 -91, i64 7, i1 false)
  ret void
}

define void @memset_zero_v2_7(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 0, i64 7, i1 false)
  ret void
}

define void @memset_a5_v2_31(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 -91, i64 31, i1 false)
  ret void
}

define void @memset_zero_v2_31(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 0, i64 31, i1 false)
  ret void
}

define void @memset_a5_v2_80(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 -91, i64 80, i1 false)
  ret void
}

define void @memset_zero_v2_80(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 0, i64 80, i1 false)
  ret void
}

define void @memset_a5_v2_136(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 -91, i64 136, i1 false)
  ret void
}

define void @memset_zero_v2_136(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 0, i64 136, i1 false)
  ret void
}

define void @memset_a5_v2_400(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 -91, i64 400, i1 false)
  ret void
}

define void @memset_zero_v2_400(ptr %d, ptr %s, i8 %v) #0 {
  call void @llvm.memset.p0.i64(ptr %d, i8 0, i64 400, i1 false)
  ret void
}

define void @memcpy_v3_1(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 1, i1 false)
  ret void
}

define void @memmove_v3_1(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 1, i1 false)
  ret void
}

define void @memcpy_v3_2(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 2, i1 false)
  ret void
}

define void @memmove_v3_2(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 2, i1 false)
  ret void
}

define void @memcpy_v3_3(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 3, i1 false)
  ret void
}

define void @memmove_v3_3(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 3, i1 false)
  ret void
}

define void @memcpy_v3_4(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 4, i1 false)
  ret void
}

define void @memmove_v3_4(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 4, i1 false)
  ret void
}

define void @memcpy_v3_5(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 5, i1 false)
  ret void
}

define void @memmove_v3_5(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 5, i1 false)
  ret void
}

define void @memcpy_v3_6(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 6, i1 false)
  ret void
}

define void @memmove_v3_6(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 6, i1 false)
  ret void
}

define void @memcpy_v3_7(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 7, i1 false)
  ret void
}

define void @memmove_v3_7(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 7, i1 false)
  ret void
}

define void @memcpy_v3_8(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 8, i1 false)
  ret void
}

define void @memmove_v3_8(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 8, i1 false)
  ret void
}

define void @memcpy_v3_9(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 9, i1 false)
  ret void
}

define void @memmove_v3_9(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 9, i1 false)
  ret void
}

define void @memcpy_v3_10(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 10, i1 false)
  ret void
}

define void @memmove_v3_10(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 10, i1 false)
  ret void
}

define void @memcpy_v3_11(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 11, i1 false)
  ret void
}

define void @memmove_v3_11(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 11, i1 false)
  ret void
}

define void @memcpy_v3_12(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 12, i1 false)
  ret void
}

define void @memmove_v3_12(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 12, i1 false)
  ret void
}

define void @memcpy_v3_13(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 13, i1 false)
  ret void
}

define void @memmove_v3_13(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 13, i1 false)
  ret void
}

define void @memcpy_v3_14(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 14, i1 false)
  ret void
}

define void @memmove_v3_14(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 14, i1 false)
  ret void
}

define void @memcpy_v3_15(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 15, i1 false)
  ret void
}

define void @memmove_v3_15(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 15, i1 false)
  ret void
}

define void @memcpy_v3_16(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 16, i1 false)
  ret void
}

define void @memmove_v3_16(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 16, i1 false)
  ret void
}

define void @memcpy_v3_17(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 17, i1 false)
  ret void
}

define void @memmove_v3_17(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 17, i1 false)
  ret void
}

define void @memcpy_v3_18(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 18, i1 false)
  ret void
}

define void @memmove_v3_18(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 18, i1 false)
  ret void
}

define void @memcpy_v3_19(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 19, i1 false)
  ret void
}

define void @memmove_v3_19(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 19, i1 false)
  ret void
}

define void @memcpy_v3_20(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 20, i1 false)
  ret void
}

define void @memmove_v3_20(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 20, i1 false)
  ret void
}

define void @memcpy_v3_21(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 21, i1 false)
  ret void
}

define void @memmove_v3_21(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 21, i1 false)
  ret void
}

define void @memcpy_v3_22(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 22, i1 false)
  ret void
}

define void @memmove_v3_22(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 22, i1 false)
  ret void
}

define void @memcpy_v3_23(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 23, i1 false)
  ret void
}

define void @memmove_v3_23(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 23, i1 false)
  ret void
}

define void @memcpy_v3_24(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 24, i1 false)
  ret void
}

define void @memmove_v3_24(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 24, i1 false)
  ret void
}

define void @memcpy_v3_25(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 25, i1 false)
  ret void
}

define void @memmove_v3_25(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 25, i1 false)
  ret void
}

define void @memcpy_v3_26(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 26, i1 false)
  ret void
}

define void @memmove_v3_26(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 26, i1 false)
  ret void
}

define void @memcpy_v3_27(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 27, i1 false)
  ret void
}

define void @memmove_v3_27(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 27, i1 false)
  ret void
}

define void @memcpy_v3_28(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 28, i1 false)
  ret void
}

define void @memmove_v3_28(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 28, i1 false)
  ret void
}

define void @memcpy_v3_29(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 29, i1 false)
  ret void
}

define void @memmove_v3_29(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 29, i1 false)
  ret void
}

define void @memcpy_v3_30(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 30, i1 false)
  ret void
}

define void @memmove_v3_30(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 30, i1 false)
  ret void
}

define void @memcpy_v3_31(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 31, i1 false)
  ret void
}

define void @memmove_v3_31(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 31, i1 false)
  ret void
}

define void @memcpy_v3_32(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 32, i1 false)
  ret void
}

define void @memmove_v3_32(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 32, i1 false)
  ret void
}

define void @memcpy_v3_33(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 33, i1 false)
  ret void
}

define void @memmove_v3_33(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 33, i1 false)
  ret void
}

define void @memcpy_v3_34(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 34, i1 false)
  ret void
}

define void @memmove_v3_34(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 34, i1 false)
  ret void
}

define void @memcpy_v3_47(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 47, i1 false)
  ret void
}

define void @memmove_v3_47(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 47, i1 false)
  ret void
}

define void @memcpy_v3_48(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 48, i1 false)
  ret void
}

define void @memmove_v3_48(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 48, i1 false)
  ret void
}

define void @memcpy_v3_49(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 49, i1 false)
  ret void
}

define void @memmove_v3_49(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 49, i1 false)
  ret void
}

define void @memcpy_v3_63(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 63, i1 false)
  ret void
}

define void @memmove_v3_63(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 63, i1 false)
  ret void
}

define void @memcpy_v3_64(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 64, i1 false)
  ret void
}

define void @memmove_v3_64(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 64, i1 false)
  ret void
}

define void @memcpy_v3_65(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 65, i1 false)
  ret void
}

define void @memmove_v3_65(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 65, i1 false)
  ret void
}

define void @memcpy_v3_80(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 80, i1 false)
  ret void
}

define void @memmove_v3_80(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 80, i1 false)
  ret void
}

define void @memcpy_v3_96(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 96, i1 false)
  ret void
}

define void @memmove_v3_96(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 96, i1 false)
  ret void
}

define void @memcpy_v3_100(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 100, i1 false)
  ret void
}

define void @memmove_v3_100(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 100, i1 false)
  ret void
}

define void @memcpy_v3_128(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 128, i1 false)
  ret void
}

define void @memmove_v3_128(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 128, i1 false)
  ret void
}

define void @memcpy_v3_129(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 129, i1 false)
  ret void
}

define void @memmove_v3_129(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 129, i1 false)
  ret void
}

define void @memcpy_v3_136(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 136, i1 false)
  ret void
}

define void @memmove_v3_136(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 136, i1 false)
  ret void
}

define void @memcpy_v3_200(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 200, i1 false)
  ret void
}

define void @memmove_v3_200(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 200, i1 false)
  ret void
}

define void @memcpy_v3_224(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 224, i1 false)
  ret void
}

define void @memmove_v3_224(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 224, i1 false)
  ret void
}

define void @memcpy_v3_256(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr %s, i64 256, i1 false)
  ret void
}

define void @memmove_v3_256(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr %d, ptr %s, i64 256, i1 false)
  ret void
}

define void @memset_v3_1(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 1, i1 false)
  ret void
}

define void @memset_v3_2(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 2, i1 false)
  ret void
}

define void @memset_v3_3(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 3, i1 false)
  ret void
}

define void @memset_v3_4(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 4, i1 false)
  ret void
}

define void @memset_v3_5(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 5, i1 false)
  ret void
}

define void @memset_v3_6(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 6, i1 false)
  ret void
}

define void @memset_v3_7(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 7, i1 false)
  ret void
}

define void @memset_v3_8(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 8, i1 false)
  ret void
}

define void @memset_v3_9(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 9, i1 false)
  ret void
}

define void @memset_v3_10(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 10, i1 false)
  ret void
}

define void @memset_v3_11(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 11, i1 false)
  ret void
}

define void @memset_v3_12(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 12, i1 false)
  ret void
}

define void @memset_v3_13(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 13, i1 false)
  ret void
}

define void @memset_v3_14(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 14, i1 false)
  ret void
}

define void @memset_v3_15(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 15, i1 false)
  ret void
}

define void @memset_v3_16(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 16, i1 false)
  ret void
}

define void @memset_v3_17(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 17, i1 false)
  ret void
}

define void @memset_v3_18(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 18, i1 false)
  ret void
}

define void @memset_v3_19(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 19, i1 false)
  ret void
}

define void @memset_v3_20(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 20, i1 false)
  ret void
}

define void @memset_v3_21(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 21, i1 false)
  ret void
}

define void @memset_v3_22(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 22, i1 false)
  ret void
}

define void @memset_v3_23(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 23, i1 false)
  ret void
}

define void @memset_v3_24(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 24, i1 false)
  ret void
}

define void @memset_v3_25(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 25, i1 false)
  ret void
}

define void @memset_v3_26(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 26, i1 false)
  ret void
}

define void @memset_v3_27(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 27, i1 false)
  ret void
}

define void @memset_v3_28(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 28, i1 false)
  ret void
}

define void @memset_v3_29(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 29, i1 false)
  ret void
}

define void @memset_v3_30(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 30, i1 false)
  ret void
}

define void @memset_v3_31(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 31, i1 false)
  ret void
}

define void @memset_v3_32(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 32, i1 false)
  ret void
}

define void @memset_v3_33(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 33, i1 false)
  ret void
}

define void @memset_v3_34(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 34, i1 false)
  ret void
}

define void @memset_v3_47(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 47, i1 false)
  ret void
}

define void @memset_v3_48(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 48, i1 false)
  ret void
}

define void @memset_v3_49(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 49, i1 false)
  ret void
}

define void @memset_v3_63(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 63, i1 false)
  ret void
}

define void @memset_v3_64(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 64, i1 false)
  ret void
}

define void @memset_v3_65(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 65, i1 false)
  ret void
}

define void @memset_v3_80(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 80, i1 false)
  ret void
}

define void @memset_v3_96(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 96, i1 false)
  ret void
}

define void @memset_v3_100(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 100, i1 false)
  ret void
}

define void @memset_v3_128(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 128, i1 false)
  ret void
}

define void @memset_v3_129(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 129, i1 false)
  ret void
}

define void @memset_v3_136(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 136, i1 false)
  ret void
}

define void @memset_v3_200(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 200, i1 false)
  ret void
}

define void @memset_v3_224(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 224, i1 false)
  ret void
}

define void @memset_v3_256(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 256, i1 false)
  ret void
}

define void @memset_v3_300(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 300, i1 false)
  ret void
}

define void @memset_v3_400(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 400, i1 false)
  ret void
}

define void @memset_v3_511(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 511, i1 false)
  ret void
}

define void @memset_v3_512(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 %v, i64 512, i1 false)
  ret void
}

define void @memset_a5_v3_7(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 -91, i64 7, i1 false)
  ret void
}

define void @memset_zero_v3_7(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 0, i64 7, i1 false)
  ret void
}

define void @memset_a5_v3_31(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 -91, i64 31, i1 false)
  ret void
}

define void @memset_zero_v3_31(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 0, i64 31, i1 false)
  ret void
}

define void @memset_a5_v3_80(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 -91, i64 80, i1 false)
  ret void
}

define void @memset_zero_v3_80(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 0, i64 80, i1 false)
  ret void
}

define void @memset_a5_v3_136(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 -91, i64 136, i1 false)
  ret void
}

define void @memset_zero_v3_136(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 0, i64 136, i1 false)
  ret void
}

define void @memset_a5_v3_400(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 -91, i64 400, i1 false)
  ret void
}

define void @memset_zero_v3_400(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.p0.i64(ptr %d, i8 0, i64 400, i1 false)
  ret void
}

define void @memcpy_inline_100(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.inline.p0.p0.i64(ptr %d, ptr %s, i64 100, i1 false)
  ret void
}

define void @memset_inline_100(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.inline.p0.i64(ptr %d, i8 %v, i64 100, i1 false)
  ret void
}

define void @memcpy_inline_300(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.inline.p0.p0.i64(ptr %d, ptr %s, i64 300, i1 false)
  ret void
}

define void @memset_inline_300(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.inline.p0.i64(ptr %d, i8 %v, i64 300, i1 false)
  ret void
}

define void @memcpy_inline_1000(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memcpy.inline.p0.p0.i64(ptr %d, ptr %s, i64 1000, i1 false)
  ret void
}

define void @memset_inline_1000(ptr %d, ptr %s, i8 %v) #1 {
  call void @llvm.memset.inline.p0.i64(ptr %d, i8 %v, i64 1000, i1 false)
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64-v2" }
attributes #1 = { nounwind "target-cpu"="x86-64-v3" }
