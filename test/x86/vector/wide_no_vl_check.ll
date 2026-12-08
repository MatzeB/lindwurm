; The checker of wide_no_vl.ll: the AES rounds against those of AES-NI on
; each 128-bit block, the ternary logic against the minterms of its table,
; computed a qword at a time; the exit status is the number of failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@state = private constant [8 x i64] [i64 81985529216486895, i64 -81985529216486896, i64 1311768467463790320, i64 -6148914691236517206, i64 6148914691236517205, i64 72623859790382856, i64 -1, i64 3]
@key = private constant [8 x i64] [i64 2004318071, i64 -2401053088876216593, i64 1229782938247303441, i64 -1229782938247303442, i64 4919131752989213764, i64 99, i64 -4919131752989213765, i64 7]
@first = private constant [8 x i64] [i64 13, i64 -9223372036854775804, i64 43, i64 4611686018427387909, i64 -6148914691236517206, i64 19, i64 23, i64 2305843009213693965]
@second = private constant [8 x i64] [i64 17, i64 21, i64 -1, i64 41, i64 -3689348814741910324, i64 56, i64 127, i64 3]
@third = private constant [8 x i64] [i64 71, i64 93, i64 7, i64 0, i64 -1085102592571150096, i64 999, i64 512, i64 1025]

@aes_rounds_name = private constant [11 x i8] c"aes_rounds\00"
@aes_rounds_bytes_name = private constant [17 x i8] c"aes_rounds_bytes\00"
@ternlog_d_name = private constant [10 x i8] c"ternlog_d\00"

@ternlog_bytes_96_name = private constant [17 x i8] c"ternlog_bytes_96\00"
@ternlog_bytes_ca_name = private constant [17 x i8] c"ternlog_bytes_ca\00"
@ternlog_bytes_e8_name = private constant [17 x i8] c"ternlog_bytes_e8\00"
@ternlog_bytes_01_name = private constant [17 x i8] c"ternlog_bytes_01\00"
@ternlog_bytes_2b_name = private constant [17 x i8] c"ternlog_bytes_2b\00"
@ternlog_bytes_6a_name = private constant [17 x i8] c"ternlog_bytes_6a\00"
@ternlog_bytes_ff_name = private constant [17 x i8] c"ternlog_bytes_ff\00"

declare void @aes_rounds(ptr, ptr, ptr)
declare void @aes_rounds_bytes(ptr, ptr, ptr)
declare void @ternlog_d(ptr, ptr, ptr, ptr)
declare void @ternlog_bytes_96(ptr, ptr, ptr, ptr)
declare void @ternlog_bytes_ca(ptr, ptr, ptr, ptr)
declare void @ternlog_bytes_e8(ptr, ptr, ptr, ptr)
declare void @ternlog_bytes_01(ptr, ptr, ptr, ptr)
declare void @ternlog_bytes_2b(ptr, ptr, ptr, ptr)
declare void @ternlog_bytes_6a(ptr, ptr, ptr, ptr)
declare void @ternlog_bytes_ff(ptr, ptr, ptr, ptr)
declare <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.x86.aesni.aesenclast(<2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.x86.aesni.aesdeclast(<2 x i64>, <2 x i64>)
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)

define i32 @check(ptr %actual, ptr %expected, ptr %name) {
  %difference = call i32 @memcmp(ptr %actual, ptr %expected, i64 64)
  %ok = icmp eq i32 %difference, 0
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

; The four rounds of `@aes_rounds` on each 128-bit block, with 1 added to
; each byte if %bytes.
define void @aes_reference(ptr %out, i1 %bytes) #1 {
entry:
  br label %block
block:
  %i = phi i64 [ 0, %entry ], [ %next, %block ]
  %offset = mul i64 %i, 16
  %ps = getelementptr i8, ptr @state, i64 %offset
  %pk = getelementptr i8, ptr @key, i64 %offset
  %s = load <2 x i64>, ptr %ps, align 1
  %k = load <2 x i64>, ptr %pk, align 1
  %r0 = call <2 x i64> @llvm.x86.aesni.aesenc(<2 x i64> %s, <2 x i64> %k)
  %r1 = call <2 x i64> @llvm.x86.aesni.aesenclast(<2 x i64> %r0, <2 x i64> %k)
  %r2 = call <2 x i64> @llvm.x86.aesni.aesdec(<2 x i64> %r1, <2 x i64> %k)
  %r3 = call <2 x i64> @llvm.x86.aesni.aesdeclast(<2 x i64> %r2, <2 x i64> %k)
  %b = bitcast <2 x i64> %r3 to <16 x i8>
  %add = zext i1 %bytes to i8
  %splat.0 = insertelement <16 x i8> poison, i8 %add, i64 0
  %splat = shufflevector <16 x i8> %splat.0, <16 x i8> poison, <16 x i32> zeroinitializer
  %c = add <16 x i8> %b, %splat
  %po = getelementptr i8, ptr %out, i64 %offset
  store <16 x i8> %c, ptr %po, align 1
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 4
  br i1 %done, label %exit, label %block
exit:
  ret void
}

; Bit i of %table where a, b and c are the bits of i, a the highest, for
; each bit of the qwords, with 1 added to each byte if %bytes.
define void @ternlog_reference(ptr %out, i32 %table, i1 %bytes) {
entry:
  br label %lane
lane:
  %i = phi i64 [ 0, %entry ], [ %next_lane, %row_done ]
  %pa = getelementptr i64, ptr @first, i64 %i
  %pb = getelementptr i64, ptr @second, i64 %i
  %pc = getelementptr i64, ptr @third, i64 %i
  %a = load i64, ptr %pa
  %b = load i64, ptr %pb
  %c = load i64, ptr %pc
  br label %row
row:
  %row_index = phi i32 [ 0, %lane ], [ %next_row, %row ]
  %sum = phi i64 [ 0, %lane ], [ %sum_next, %row ]
  %bit_a = and i32 %row_index, 4
  %bit_b = and i32 %row_index, 2
  %bit_c = and i32 %row_index, 1
  %has_a = icmp ne i32 %bit_a, 0
  %has_b = icmp ne i32 %bit_b, 0
  %has_c = icmp ne i32 %bit_c, 0
  %not_a = xor i64 %a, -1
  %not_b = xor i64 %b, -1
  %not_c = xor i64 %c, -1
  %ta = select i1 %has_a, i64 %a, i64 %not_a
  %tb = select i1 %has_b, i64 %b, i64 %not_b
  %tc = select i1 %has_c, i64 %c, i64 %not_c
  %tab = and i64 %ta, %tb
  %term = and i64 %tab, %tc
  %shifted = lshr i32 %table, %row_index
  %bit = and i32 %shifted, 1
  %set = icmp ne i32 %bit, 0
  %taken = select i1 %set, i64 %term, i64 0
  %sum_next = or i64 %sum, %taken
  %next_row = add i32 %row_index, 1
  %rows_done = icmp eq i32 %next_row, 8
  br i1 %rows_done, label %row_done, label %row
row_done:
  %v = bitcast i64 %sum_next to <8 x i8>
  %add = zext i1 %bytes to i8
  %splat.0 = insertelement <8 x i8> poison, i8 %add, i64 0
  %splat = shufflevector <8 x i8> %splat.0, <8 x i8> poison, <8 x i32> zeroinitializer
  %w = add <8 x i8> %v, %splat
  %po = getelementptr i64, ptr %out, i64 %i
  store <8 x i8> %w, ptr %po, align 1
  %next_lane = add i64 %i, 1
  %lanes_done = icmp eq i64 %next_lane, 8
  br i1 %lanes_done, label %exit, label %lane
exit:
  ret void
}

define i32 @main() {
  %out = alloca [8 x i64], align 8
  %expected = alloca [8 x i64], align 8
  call void @aes_rounds(ptr %out, ptr @state, ptr @key)
  call void @aes_reference(ptr %expected, i1 false)
  %f0 = call i32 @check(ptr %out, ptr %expected, ptr @aes_rounds_name)
  call void @aes_rounds_bytes(ptr %out, ptr @state, ptr @key)
  call void @aes_reference(ptr %expected, i1 true)
  %e1 = call i32 @check(ptr %out, ptr %expected, ptr @aes_rounds_bytes_name)
  %f1 = add i32 %f0, %e1
  call void @ternlog_d(ptr %out, ptr @first, ptr @second, ptr @third)
  call void @ternlog_reference(ptr %expected, i32 216, i1 false)
  %e2 = call i32 @check(ptr %out, ptr %expected, ptr @ternlog_d_name)
  %f2 = add i32 %f1, %e2
  call void @ternlog_bytes_96(ptr %out, ptr @first, ptr @second, ptr @third)
  call void @ternlog_reference(ptr %expected, i32 150, i1 true)
  %e3 = call i32 @check(ptr %out, ptr %expected, ptr @ternlog_bytes_96_name)
  %f3 = add i32 %f2, %e3
  call void @ternlog_bytes_ca(ptr %out, ptr @first, ptr @second, ptr @third)
  call void @ternlog_reference(ptr %expected, i32 202, i1 true)
  %e4 = call i32 @check(ptr %out, ptr %expected, ptr @ternlog_bytes_ca_name)
  %f4 = add i32 %f3, %e4
  call void @ternlog_bytes_e8(ptr %out, ptr @first, ptr @second, ptr @third)
  call void @ternlog_reference(ptr %expected, i32 232, i1 true)
  %e5 = call i32 @check(ptr %out, ptr %expected, ptr @ternlog_bytes_e8_name)
  %f5 = add i32 %f4, %e5
  call void @ternlog_bytes_01(ptr %out, ptr @first, ptr @second, ptr @third)
  call void @ternlog_reference(ptr %expected, i32 1, i1 true)
  %e6 = call i32 @check(ptr %out, ptr %expected, ptr @ternlog_bytes_01_name)
  %f6 = add i32 %f5, %e6
  call void @ternlog_bytes_2b(ptr %out, ptr @first, ptr @second, ptr @third)
  call void @ternlog_reference(ptr %expected, i32 43, i1 true)
  %e7 = call i32 @check(ptr %out, ptr %expected, ptr @ternlog_bytes_2b_name)
  %f7 = add i32 %f6, %e7
  call void @ternlog_bytes_6a(ptr %out, ptr @first, ptr @second, ptr @third)
  call void @ternlog_reference(ptr %expected, i32 106, i1 true)
  %e8 = call i32 @check(ptr %out, ptr %expected, ptr @ternlog_bytes_6a_name)
  %f8 = add i32 %f7, %e8
  call void @ternlog_bytes_ff(ptr %out, ptr @first, ptr @second, ptr @third)
  call void @ternlog_reference(ptr %expected, i32 255, i1 true)
  %e9 = call i32 @check(ptr %out, ptr %expected, ptr @ternlog_bytes_ff_name)
  %f9 = add i32 %f8, %e9
  ret i32 %f9
}

attributes #1 = { "target-features"="+aes,+sse4.2" }
