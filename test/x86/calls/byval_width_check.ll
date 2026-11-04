; Handwritten aggregate-copy shapes. Sources are private byval snapshots;
; separate arguments may originate from overlapping input ranges.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

%B16 = type { [16 x i8] }
%B32 = type { [32 x i8] }
%B48 = type { [48 x i8] }
%B64 = type { [64 x i8] }
%B31 = type { [31 x i8] }
%B63 = type { [63 x i8] }

@source = internal global [512 x i8] zeroinitializer, align 32
@target = internal global [512 x i8] zeroinitializer, align 32
declare i32 @puts(ptr)
declare i64 @copy_byval_avx2_16_a4(ptr)
declare i64 @copy_byval_avx2_16_a8(ptr)
declare i64 @copy_byval_avx2_16_a16(ptr)
declare i64 @copy_byval_avx2_32_a4(ptr)
declare i64 @copy_byval_avx2_32_a8(ptr)
declare i64 @copy_byval_avx2_32_a16(ptr)
declare i64 @copy_byval_avx2_48_a4(ptr)
declare i64 @copy_byval_avx2_48_a8(ptr)
declare i64 @copy_byval_avx2_48_a16(ptr)
declare i64 @copy_byval_avx2_64_a4(ptr)
declare i64 @copy_byval_avx2_64_a8(ptr)
declare i64 @copy_byval_avx2_64_a16(ptr)
declare i64 @copy_byval_sse2_16_a4(ptr)
declare i64 @copy_byval_sse2_16_a8(ptr)
declare i64 @copy_byval_sse2_16_a16(ptr)
declare i64 @copy_byval_sse2_32_a4(ptr)
declare i64 @copy_byval_sse2_32_a8(ptr)
declare i64 @copy_byval_sse2_32_a16(ptr)
declare i64 @copy_byval_sse2_48_a4(ptr)
declare i64 @copy_byval_sse2_48_a8(ptr)
declare i64 @copy_byval_sse2_48_a16(ptr)
declare i64 @copy_byval_sse2_64_a4(ptr)
declare i64 @copy_byval_sse2_64_a8(ptr)
declare i64 @copy_byval_sse2_64_a16(ptr)
declare i64 @copy_byval_avx1_16_a4(ptr)
declare i64 @copy_byval_avx1_16_a8(ptr)
declare i64 @copy_byval_avx1_16_a16(ptr)
declare i64 @copy_byval_avx1_32_a4(ptr)
declare i64 @copy_byval_avx1_32_a8(ptr)
declare i64 @copy_byval_avx1_32_a16(ptr)
declare i64 @copy_byval_avx1_48_a4(ptr)
declare i64 @copy_byval_avx1_48_a8(ptr)
declare i64 @copy_byval_avx1_48_a16(ptr)
declare i64 @copy_byval_avx1_64_a4(ptr)
declare i64 @copy_byval_avx1_64_a8(ptr)
declare i64 @copy_byval_avx1_64_a16(ptr)
declare i64 @copy_byval_tail_31(ptr)
declare i64 @copy_byval_tail_63(ptr)
declare i64 @forward_byval_16(ptr byval(%B16) align 8)
declare i64 @forward_byval_32(ptr byval(%B32) align 8)
declare i64 @forward_byval_48(ptr byval(%B48) align 8)
declare i64 @forward_byval_64(ptr byval(%B64) align 8)
declare i64 @copy_byval_nosse_32_a4(ptr)
declare i64 @copy_byval_nosse_32_a16(ptr)
declare i64 @copy_byval_nosse_64_a8(ptr)
declare i64 @copy_byval_slow32_32_a4(ptr)
declare i64 @copy_byval_slow32_32_a16(ptr)
declare i64 @copy_byval_slow32_64_a8(ptr)
declare i64 @copy_byval_slow16_32_a4(ptr)
declare i64 @copy_byval_slow16_32_a16(ptr)
declare i64 @copy_byval_slow16_64_a8(ptr)
declare void @copy_intrinsic_avx2_16_a4(ptr, ptr)
declare void @copy_intrinsic_avx2_16_a8(ptr, ptr)
declare void @copy_intrinsic_avx2_16_a16(ptr, ptr)
declare void @copy_intrinsic_avx2_16_a32(ptr, ptr)
declare void @copy_intrinsic_avx2_32_a4(ptr, ptr)
declare void @copy_intrinsic_avx2_32_a8(ptr, ptr)
declare void @copy_intrinsic_avx2_32_a16(ptr, ptr)
declare void @copy_intrinsic_avx2_32_a32(ptr, ptr)
declare void @copy_intrinsic_avx2_48_a4(ptr, ptr)
declare void @copy_intrinsic_avx2_48_a8(ptr, ptr)
declare void @copy_intrinsic_avx2_48_a16(ptr, ptr)
declare void @copy_intrinsic_avx2_48_a32(ptr, ptr)
declare void @copy_intrinsic_avx2_64_a4(ptr, ptr)
declare void @copy_intrinsic_avx2_64_a8(ptr, ptr)
declare void @copy_intrinsic_avx2_64_a16(ptr, ptr)
declare void @copy_intrinsic_avx2_64_a32(ptr, ptr)
declare void @copy_intrinsic_sse2_16_a4(ptr, ptr)
declare void @copy_intrinsic_sse2_16_a8(ptr, ptr)
declare void @copy_intrinsic_sse2_16_a16(ptr, ptr)
declare void @copy_intrinsic_sse2_16_a32(ptr, ptr)
declare void @copy_intrinsic_sse2_32_a4(ptr, ptr)
declare void @copy_intrinsic_sse2_32_a8(ptr, ptr)
declare void @copy_intrinsic_sse2_32_a16(ptr, ptr)
declare void @copy_intrinsic_sse2_32_a32(ptr, ptr)
declare void @copy_intrinsic_sse2_48_a4(ptr, ptr)
declare void @copy_intrinsic_sse2_48_a8(ptr, ptr)
declare void @copy_intrinsic_sse2_48_a16(ptr, ptr)
declare void @copy_intrinsic_sse2_48_a32(ptr, ptr)
declare void @copy_intrinsic_sse2_64_a4(ptr, ptr)
declare void @copy_intrinsic_sse2_64_a8(ptr, ptr)
declare void @copy_intrinsic_sse2_64_a16(ptr, ptr)
declare void @copy_intrinsic_sse2_64_a32(ptr, ptr)
declare void @copy_volatile(ptr, ptr)
declare void @move_intrinsic_avx2_16(ptr, ptr)
declare void @move_intrinsic_avx2_32(ptr, ptr)
declare void @move_intrinsic_avx2_48(ptr, ptr)
declare void @move_intrinsic_avx2_64(ptr, ptr)
declare void @move_intrinsic_sse2_16(ptr, ptr)
declare void @move_intrinsic_sse2_32(ptr, ptr)
declare void @move_intrinsic_sse2_48(ptr, ptr)
declare void @move_intrinsic_sse2_64(ptr, ptr)
declare i64 @copy_pair(ptr, ptr)
declare float @copy_two_float(ptr, ptr)
declare i64 @copy_vector_arg(ptr)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}
define void @fill(i64 %seed) {
  br label %loop
loop:
  %i = phi i64 [ 0, %0 ], [ %next, %loop ]
  %m = mul i64 %i, 37
  %v = add i64 %m, %seed
  %b = trunc i64 %v to i8
  %s = getelementptr [512 x i8], ptr @source, i64 0, i64 %i
  %d = getelementptr [512 x i8], ptr @target, i64 0, i64 %i
  store i8 %b, ptr %s
  store i8 165, ptr %d
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 512
  br i1 %more, label %loop, label %exit
exit:
  ret void
}
define i64 @expected(i64 %seed, i64 %start, i64 %size) {
  br label %loop
loop:
  %i = phi i64 [ 0, %0 ], [ %next, %loop ]
  %acc = phi i64 [ 0, %0 ], [ %sum, %loop ]
  %pos = add i64 %start, %i
  %m = mul i64 %pos, 37
  %v = add i64 %m, %seed
  %b = and i64 %v, 255
  %h = mul i64 %acc, 257
  %sum = add i64 %h, %b
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %size
  br i1 %more, label %loop, label %exit
exit:
  ret i64 %sum
}
define i64 @hash_pointer(ptr %p, i64 %size) {
  br label %loop
loop:
  %i = phi i64 [ 0, %0 ], [ %next, %loop ]
  %acc = phi i64 [ 0, %0 ], [ %sum, %loop ]
  %at = getelementptr i8, ptr %p, i64 %i
  %b = load i8, ptr %at
  %v = zext i8 %b to i64
  %h = mul i64 %acc, 257
  %sum = add i64 %h, %v
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %size
  br i1 %more, label %loop, label %exit
exit:
  ret i64 %sum
}
; Byte expectations come from the initial arithmetic pattern, not another copy.
define i1 @check_buffer(ptr %base, i64 %seed, i64 %src, i64 %dst, i64 %size, i1 %target) {
  %end = add i64 %dst, %size
  br label %loop
loop:
  %i = phi i64 [ 0, %0 ], [ %next, %loop ]
  %ok = phi i1 [ true, %0 ], [ %both, %loop ]
  %lo = icmp uge i64 %i, %dst
  %hi = icmp ult i64 %i, %end
  %inside = and i1 %lo, %hi
  %rel = sub i64 %i, %dst
  %source_index = add i64 %rel, %src
  %index = select i1 %inside, i64 %source_index, i64 %i
  %m = mul i64 %index, 37
  %v = add i64 %m, %seed
  %pattern = trunc i64 %v to i8
  %outside = select i1 %target, i8 165, i8 %pattern
  %expected_byte = select i1 %inside, i8 %pattern, i8 %outside
  %at = getelementptr i8, ptr %base, i64 %i
  %b = load i8, ptr %at
  %same = icmp eq i8 %b, %expected_byte
  %both = and i1 %ok, %same
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 512
  br i1 %more, label %loop, label %exit
exit:
  ret i1 %both
}

define i64 @read_16(ptr byval(%B16) align 8 %p) {
  %h = call i64 @hash_pointer(ptr %p, i64 16)
  store i8 0, ptr %p
  %last = getelementptr i8, ptr %p, i64 15
  store i8 255, ptr %last
  ret i64 %h
}
define i64 @read_32(ptr byval(%B32) align 8 %p) {
  %h = call i64 @hash_pointer(ptr %p, i64 32)
  store i8 0, ptr %p
  %last = getelementptr i8, ptr %p, i64 31
  store i8 255, ptr %last
  ret i64 %h
}
define i64 @read_48(ptr byval(%B48) align 8 %p) {
  %h = call i64 @hash_pointer(ptr %p, i64 48)
  store i8 0, ptr %p
  %last = getelementptr i8, ptr %p, i64 47
  store i8 255, ptr %last
  ret i64 %h
}
define i64 @read_64(ptr byval(%B64) align 8 %p) {
  %h = call i64 @hash_pointer(ptr %p, i64 64)
  store i8 0, ptr %p
  %last = getelementptr i8, ptr %p, i64 63
  store i8 255, ptr %last
  ret i64 %h
}
define i64 @read_31(ptr byval(%B31) align 8 %p) {
  %h = call i64 @hash_pointer(ptr %p, i64 31)
  store i8 0, ptr %p
  %last = getelementptr i8, ptr %p, i64 30
  store i8 255, ptr %last
  ret i64 %h
}
define i64 @read_63(ptr byval(%B63) align 8 %p) {
  %h = call i64 @hash_pointer(ptr %p, i64 63)
  store i8 0, ptr %p
  %last = getelementptr i8, ptr %p, i64 62
  store i8 255, ptr %last
  ret i64 %h
}
define i64 @read_pair(ptr byval(%B32) align 4 %p, ptr byval(%B32) align 4 %q) {
  %a = call i64 @hash_pointer(ptr %p, i64 32)
  store i8 0, ptr %p
  %b = call i64 @hash_pointer(ptr %q, i64 32)
  %qlast = getelementptr i8, ptr %q, i64 31
  store i8 255, ptr %qlast
  %h = xor i64 %a, %b
  ret i64 %h
}
define float @read_float(ptr byval(%B32) align 8 %p) {
  %v = load i32, ptr %p, align 8
  %n = and i32 %v, 1023
  %f = uitofp i32 %n to float
  store i8 0, ptr %p
  ret float %f
}
define i64 @read_vector(<4 x i64> %v, ptr byval(%B32) align 8 %p) #0 {
  %a = extractelement <4 x i64> %v, i64 0
  %b = extractelement <4 x i64> %v, i64 1
  %c = extractelement <4 x i64> %v, i64 2
  %d = extractelement <4 x i64> %v, i64 3
  %ab = add i64 %a, %b
  %cd = add i64 %c, %d
  %sum = add i64 %ab, %cd
  %hash = call i64 @hash_pointer(ptr %p, i64 32)
  %r = xor i64 %sum, %hash
  store i8 0, ptr %p
  ret i64 %r
}
@name_1 = private constant [22 x i8] c"copy_byval_avx2_16_a4\00"
@name_2 = private constant [22 x i8] c"copy_byval_avx2_16_a8\00"
@name_3 = private constant [23 x i8] c"copy_byval_avx2_16_a16\00"
@name_4 = private constant [22 x i8] c"copy_byval_avx2_32_a4\00"
@name_5 = private constant [22 x i8] c"copy_byval_avx2_32_a8\00"
@name_6 = private constant [23 x i8] c"copy_byval_avx2_32_a16\00"
@name_7 = private constant [22 x i8] c"copy_byval_avx2_48_a4\00"
@name_8 = private constant [22 x i8] c"copy_byval_avx2_48_a8\00"
@name_9 = private constant [23 x i8] c"copy_byval_avx2_48_a16\00"
@name_10 = private constant [22 x i8] c"copy_byval_avx2_64_a4\00"
@name_11 = private constant [22 x i8] c"copy_byval_avx2_64_a8\00"
@name_12 = private constant [23 x i8] c"copy_byval_avx2_64_a16\00"
@name_13 = private constant [22 x i8] c"copy_byval_sse2_16_a4\00"
@name_14 = private constant [22 x i8] c"copy_byval_sse2_16_a8\00"
@name_15 = private constant [23 x i8] c"copy_byval_sse2_16_a16\00"
@name_16 = private constant [22 x i8] c"copy_byval_sse2_32_a4\00"
@name_17 = private constant [22 x i8] c"copy_byval_sse2_32_a8\00"
@name_18 = private constant [23 x i8] c"copy_byval_sse2_32_a16\00"
@name_19 = private constant [22 x i8] c"copy_byval_sse2_48_a4\00"
@name_20 = private constant [22 x i8] c"copy_byval_sse2_48_a8\00"
@name_21 = private constant [23 x i8] c"copy_byval_sse2_48_a16\00"
@name_22 = private constant [22 x i8] c"copy_byval_sse2_64_a4\00"
@name_23 = private constant [22 x i8] c"copy_byval_sse2_64_a8\00"
@name_24 = private constant [23 x i8] c"copy_byval_sse2_64_a16\00"
@name_25 = private constant [22 x i8] c"copy_byval_avx1_16_a4\00"
@name_26 = private constant [22 x i8] c"copy_byval_avx1_16_a8\00"
@name_27 = private constant [23 x i8] c"copy_byval_avx1_16_a16\00"
@name_28 = private constant [22 x i8] c"copy_byval_avx1_32_a4\00"
@name_29 = private constant [22 x i8] c"copy_byval_avx1_32_a8\00"
@name_30 = private constant [23 x i8] c"copy_byval_avx1_32_a16\00"
@name_31 = private constant [22 x i8] c"copy_byval_avx1_48_a4\00"
@name_32 = private constant [22 x i8] c"copy_byval_avx1_48_a8\00"
@name_33 = private constant [23 x i8] c"copy_byval_avx1_48_a16\00"
@name_34 = private constant [22 x i8] c"copy_byval_avx1_64_a4\00"
@name_35 = private constant [22 x i8] c"copy_byval_avx1_64_a8\00"
@name_36 = private constant [23 x i8] c"copy_byval_avx1_64_a16\00"
@name_37 = private constant [19 x i8] c"copy_byval_tail_31\00"
@name_38 = private constant [19 x i8] c"copy_byval_tail_63\00"
@name_39 = private constant [17 x i8] c"forward_byval_16\00"
@name_40 = private constant [17 x i8] c"forward_byval_32\00"
@name_41 = private constant [17 x i8] c"forward_byval_48\00"
@name_42 = private constant [17 x i8] c"forward_byval_64\00"
@name_43 = private constant [23 x i8] c"copy_byval_nosse_32_a4\00"
@name_44 = private constant [24 x i8] c"copy_byval_nosse_32_a16\00"
@name_45 = private constant [23 x i8] c"copy_byval_nosse_64_a8\00"
@name_46 = private constant [24 x i8] c"copy_byval_slow32_32_a4\00"
@name_47 = private constant [25 x i8] c"copy_byval_slow32_32_a16\00"
@name_48 = private constant [24 x i8] c"copy_byval_slow32_64_a8\00"
@name_49 = private constant [24 x i8] c"copy_byval_slow16_32_a4\00"
@name_50 = private constant [25 x i8] c"copy_byval_slow16_32_a16\00"
@name_51 = private constant [24 x i8] c"copy_byval_slow16_64_a8\00"
@name_52 = private constant [15 x i8] c"pair_overlap_0\00"
@name_53 = private constant [15 x i8] c"pair_overlap_4\00"
@name_54 = private constant [16 x i8] c"pair_overlap_16\00"
@name_55 = private constant [16 x i8] c"pair_overlap_64\00"
@name_56 = private constant [21 x i8] c"live_vector_argument\00"
@name_57 = private constant [23 x i8] c"float_live_across_copy\00"
@name_58 = private constant [21 x i8] c"byval_private_source\00"
@name_59 = private constant [26 x i8] c"copy_intrinsic_avx2_16_a4\00"
@name_60 = private constant [26 x i8] c"copy_intrinsic_avx2_16_a8\00"
@name_61 = private constant [27 x i8] c"copy_intrinsic_avx2_16_a16\00"
@name_62 = private constant [27 x i8] c"copy_intrinsic_avx2_16_a32\00"
@name_63 = private constant [26 x i8] c"copy_intrinsic_avx2_32_a4\00"
@name_64 = private constant [26 x i8] c"copy_intrinsic_avx2_32_a8\00"
@name_65 = private constant [27 x i8] c"copy_intrinsic_avx2_32_a16\00"
@name_66 = private constant [27 x i8] c"copy_intrinsic_avx2_32_a32\00"
@name_67 = private constant [26 x i8] c"copy_intrinsic_avx2_48_a4\00"
@name_68 = private constant [26 x i8] c"copy_intrinsic_avx2_48_a8\00"
@name_69 = private constant [27 x i8] c"copy_intrinsic_avx2_48_a16\00"
@name_70 = private constant [27 x i8] c"copy_intrinsic_avx2_48_a32\00"
@name_71 = private constant [26 x i8] c"copy_intrinsic_avx2_64_a4\00"
@name_72 = private constant [26 x i8] c"copy_intrinsic_avx2_64_a8\00"
@name_73 = private constant [27 x i8] c"copy_intrinsic_avx2_64_a16\00"
@name_74 = private constant [27 x i8] c"copy_intrinsic_avx2_64_a32\00"
@name_75 = private constant [26 x i8] c"copy_intrinsic_sse2_16_a4\00"
@name_76 = private constant [26 x i8] c"copy_intrinsic_sse2_16_a8\00"
@name_77 = private constant [27 x i8] c"copy_intrinsic_sse2_16_a16\00"
@name_78 = private constant [27 x i8] c"copy_intrinsic_sse2_16_a32\00"
@name_79 = private constant [26 x i8] c"copy_intrinsic_sse2_32_a4\00"
@name_80 = private constant [26 x i8] c"copy_intrinsic_sse2_32_a8\00"
@name_81 = private constant [27 x i8] c"copy_intrinsic_sse2_32_a16\00"
@name_82 = private constant [27 x i8] c"copy_intrinsic_sse2_32_a32\00"
@name_83 = private constant [26 x i8] c"copy_intrinsic_sse2_48_a4\00"
@name_84 = private constant [26 x i8] c"copy_intrinsic_sse2_48_a8\00"
@name_85 = private constant [27 x i8] c"copy_intrinsic_sse2_48_a16\00"
@name_86 = private constant [27 x i8] c"copy_intrinsic_sse2_48_a32\00"
@name_87 = private constant [26 x i8] c"copy_intrinsic_sse2_64_a4\00"
@name_88 = private constant [26 x i8] c"copy_intrinsic_sse2_64_a8\00"
@name_89 = private constant [27 x i8] c"copy_intrinsic_sse2_64_a16\00"
@name_90 = private constant [27 x i8] c"copy_intrinsic_sse2_64_a32\00"
@name_91 = private constant [14 x i8] c"copy_volatile\00"
@name_92 = private constant [32 x i8] c"move_intrinsic_avx2_16_delta-17\00"
@name_93 = private constant [31 x i8] c"move_intrinsic_avx2_16_delta-4\00"
@name_94 = private constant [31 x i8] c"move_intrinsic_avx2_16_delta-1\00"
@name_95 = private constant [30 x i8] c"move_intrinsic_avx2_16_delta0\00"
@name_96 = private constant [30 x i8] c"move_intrinsic_avx2_16_delta1\00"
@name_97 = private constant [30 x i8] c"move_intrinsic_avx2_16_delta4\00"
@name_98 = private constant [31 x i8] c"move_intrinsic_avx2_16_delta17\00"
@name_99 = private constant [32 x i8] c"move_intrinsic_avx2_32_delta-17\00"
@name_100 = private constant [31 x i8] c"move_intrinsic_avx2_32_delta-4\00"
@name_101 = private constant [31 x i8] c"move_intrinsic_avx2_32_delta-1\00"
@name_102 = private constant [30 x i8] c"move_intrinsic_avx2_32_delta0\00"
@name_103 = private constant [30 x i8] c"move_intrinsic_avx2_32_delta1\00"
@name_104 = private constant [30 x i8] c"move_intrinsic_avx2_32_delta4\00"
@name_105 = private constant [31 x i8] c"move_intrinsic_avx2_32_delta17\00"
@name_106 = private constant [32 x i8] c"move_intrinsic_avx2_48_delta-17\00"
@name_107 = private constant [31 x i8] c"move_intrinsic_avx2_48_delta-4\00"
@name_108 = private constant [31 x i8] c"move_intrinsic_avx2_48_delta-1\00"
@name_109 = private constant [30 x i8] c"move_intrinsic_avx2_48_delta0\00"
@name_110 = private constant [30 x i8] c"move_intrinsic_avx2_48_delta1\00"
@name_111 = private constant [30 x i8] c"move_intrinsic_avx2_48_delta4\00"
@name_112 = private constant [31 x i8] c"move_intrinsic_avx2_48_delta17\00"
@name_113 = private constant [32 x i8] c"move_intrinsic_avx2_64_delta-17\00"
@name_114 = private constant [31 x i8] c"move_intrinsic_avx2_64_delta-4\00"
@name_115 = private constant [31 x i8] c"move_intrinsic_avx2_64_delta-1\00"
@name_116 = private constant [30 x i8] c"move_intrinsic_avx2_64_delta0\00"
@name_117 = private constant [30 x i8] c"move_intrinsic_avx2_64_delta1\00"
@name_118 = private constant [30 x i8] c"move_intrinsic_avx2_64_delta4\00"
@name_119 = private constant [31 x i8] c"move_intrinsic_avx2_64_delta17\00"
@name_120 = private constant [32 x i8] c"move_intrinsic_sse2_16_delta-17\00"
@name_121 = private constant [31 x i8] c"move_intrinsic_sse2_16_delta-4\00"
@name_122 = private constant [31 x i8] c"move_intrinsic_sse2_16_delta-1\00"
@name_123 = private constant [30 x i8] c"move_intrinsic_sse2_16_delta0\00"
@name_124 = private constant [30 x i8] c"move_intrinsic_sse2_16_delta1\00"
@name_125 = private constant [30 x i8] c"move_intrinsic_sse2_16_delta4\00"
@name_126 = private constant [31 x i8] c"move_intrinsic_sse2_16_delta17\00"
@name_127 = private constant [32 x i8] c"move_intrinsic_sse2_32_delta-17\00"
@name_128 = private constant [31 x i8] c"move_intrinsic_sse2_32_delta-4\00"
@name_129 = private constant [31 x i8] c"move_intrinsic_sse2_32_delta-1\00"
@name_130 = private constant [30 x i8] c"move_intrinsic_sse2_32_delta0\00"
@name_131 = private constant [30 x i8] c"move_intrinsic_sse2_32_delta1\00"
@name_132 = private constant [30 x i8] c"move_intrinsic_sse2_32_delta4\00"
@name_133 = private constant [31 x i8] c"move_intrinsic_sse2_32_delta17\00"
@name_134 = private constant [32 x i8] c"move_intrinsic_sse2_48_delta-17\00"
@name_135 = private constant [31 x i8] c"move_intrinsic_sse2_48_delta-4\00"
@name_136 = private constant [31 x i8] c"move_intrinsic_sse2_48_delta-1\00"
@name_137 = private constant [30 x i8] c"move_intrinsic_sse2_48_delta0\00"
@name_138 = private constant [30 x i8] c"move_intrinsic_sse2_48_delta1\00"
@name_139 = private constant [30 x i8] c"move_intrinsic_sse2_48_delta4\00"
@name_140 = private constant [31 x i8] c"move_intrinsic_sse2_48_delta17\00"
@name_141 = private constant [32 x i8] c"move_intrinsic_sse2_64_delta-17\00"
@name_142 = private constant [31 x i8] c"move_intrinsic_sse2_64_delta-4\00"
@name_143 = private constant [31 x i8] c"move_intrinsic_sse2_64_delta-1\00"
@name_144 = private constant [30 x i8] c"move_intrinsic_sse2_64_delta0\00"
@name_145 = private constant [30 x i8] c"move_intrinsic_sse2_64_delta1\00"
@name_146 = private constant [30 x i8] c"move_intrinsic_sse2_64_delta4\00"
@name_147 = private constant [31 x i8] c"move_intrinsic_sse2_64_delta17\00"
define i32 @run_case(i64 %seed, i64 %offset) {
  call void @fill(i64 %seed)
  %b0_off = and i64 %offset, 60
  %b0_start = add i64 %b0_off, 64
  %b0_p = getelementptr i8, ptr @source, i64 %b0_start
  %b0_expected = call i64 @expected(i64 %seed, i64 %b0_start, i64 16)
  %b0_actual = call i64 @copy_byval_avx2_16_a4(ptr %b0_p)
  %b0_ok = icmp eq i64 %b0_actual, %b0_expected
  %b0_fail = call i32 @check(i1 %b0_ok, ptr @name_1)
  %b0_total = add i32 0, %b0_fail
  %b1_off = and i64 %offset, 56
  %b1_start = add i64 %b1_off, 64
  %b1_p = getelementptr i8, ptr @source, i64 %b1_start
  %b1_expected = call i64 @expected(i64 %seed, i64 %b1_start, i64 16)
  %b1_actual = call i64 @copy_byval_avx2_16_a8(ptr %b1_p)
  %b1_ok = icmp eq i64 %b1_actual, %b1_expected
  %b1_fail = call i32 @check(i1 %b1_ok, ptr @name_2)
  %b1_total = add i32 %b0_total, %b1_fail
  %b2_off = and i64 %offset, 48
  %b2_start = add i64 %b2_off, 64
  %b2_p = getelementptr i8, ptr @source, i64 %b2_start
  %b2_expected = call i64 @expected(i64 %seed, i64 %b2_start, i64 16)
  %b2_actual = call i64 @copy_byval_avx2_16_a16(ptr %b2_p)
  %b2_ok = icmp eq i64 %b2_actual, %b2_expected
  %b2_fail = call i32 @check(i1 %b2_ok, ptr @name_3)
  %b2_total = add i32 %b1_total, %b2_fail
  %b3_off = and i64 %offset, 60
  %b3_start = add i64 %b3_off, 64
  %b3_p = getelementptr i8, ptr @source, i64 %b3_start
  %b3_expected = call i64 @expected(i64 %seed, i64 %b3_start, i64 32)
  %b3_actual = call i64 @copy_byval_avx2_32_a4(ptr %b3_p)
  %b3_ok = icmp eq i64 %b3_actual, %b3_expected
  %b3_fail = call i32 @check(i1 %b3_ok, ptr @name_4)
  %b3_total = add i32 %b2_total, %b3_fail
  %b4_off = and i64 %offset, 56
  %b4_start = add i64 %b4_off, 64
  %b4_p = getelementptr i8, ptr @source, i64 %b4_start
  %b4_expected = call i64 @expected(i64 %seed, i64 %b4_start, i64 32)
  %b4_actual = call i64 @copy_byval_avx2_32_a8(ptr %b4_p)
  %b4_ok = icmp eq i64 %b4_actual, %b4_expected
  %b4_fail = call i32 @check(i1 %b4_ok, ptr @name_5)
  %b4_total = add i32 %b3_total, %b4_fail
  %b5_off = and i64 %offset, 48
  %b5_start = add i64 %b5_off, 64
  %b5_p = getelementptr i8, ptr @source, i64 %b5_start
  %b5_expected = call i64 @expected(i64 %seed, i64 %b5_start, i64 32)
  %b5_actual = call i64 @copy_byval_avx2_32_a16(ptr %b5_p)
  %b5_ok = icmp eq i64 %b5_actual, %b5_expected
  %b5_fail = call i32 @check(i1 %b5_ok, ptr @name_6)
  %b5_total = add i32 %b4_total, %b5_fail
  %b6_off = and i64 %offset, 60
  %b6_start = add i64 %b6_off, 64
  %b6_p = getelementptr i8, ptr @source, i64 %b6_start
  %b6_expected = call i64 @expected(i64 %seed, i64 %b6_start, i64 48)
  %b6_actual = call i64 @copy_byval_avx2_48_a4(ptr %b6_p)
  %b6_ok = icmp eq i64 %b6_actual, %b6_expected
  %b6_fail = call i32 @check(i1 %b6_ok, ptr @name_7)
  %b6_total = add i32 %b5_total, %b6_fail
  %b7_off = and i64 %offset, 56
  %b7_start = add i64 %b7_off, 64
  %b7_p = getelementptr i8, ptr @source, i64 %b7_start
  %b7_expected = call i64 @expected(i64 %seed, i64 %b7_start, i64 48)
  %b7_actual = call i64 @copy_byval_avx2_48_a8(ptr %b7_p)
  %b7_ok = icmp eq i64 %b7_actual, %b7_expected
  %b7_fail = call i32 @check(i1 %b7_ok, ptr @name_8)
  %b7_total = add i32 %b6_total, %b7_fail
  %b8_off = and i64 %offset, 48
  %b8_start = add i64 %b8_off, 64
  %b8_p = getelementptr i8, ptr @source, i64 %b8_start
  %b8_expected = call i64 @expected(i64 %seed, i64 %b8_start, i64 48)
  %b8_actual = call i64 @copy_byval_avx2_48_a16(ptr %b8_p)
  %b8_ok = icmp eq i64 %b8_actual, %b8_expected
  %b8_fail = call i32 @check(i1 %b8_ok, ptr @name_9)
  %b8_total = add i32 %b7_total, %b8_fail
  %b9_off = and i64 %offset, 60
  %b9_start = add i64 %b9_off, 64
  %b9_p = getelementptr i8, ptr @source, i64 %b9_start
  %b9_expected = call i64 @expected(i64 %seed, i64 %b9_start, i64 64)
  %b9_actual = call i64 @copy_byval_avx2_64_a4(ptr %b9_p)
  %b9_ok = icmp eq i64 %b9_actual, %b9_expected
  %b9_fail = call i32 @check(i1 %b9_ok, ptr @name_10)
  %b9_total = add i32 %b8_total, %b9_fail
  %b10_off = and i64 %offset, 56
  %b10_start = add i64 %b10_off, 64
  %b10_p = getelementptr i8, ptr @source, i64 %b10_start
  %b10_expected = call i64 @expected(i64 %seed, i64 %b10_start, i64 64)
  %b10_actual = call i64 @copy_byval_avx2_64_a8(ptr %b10_p)
  %b10_ok = icmp eq i64 %b10_actual, %b10_expected
  %b10_fail = call i32 @check(i1 %b10_ok, ptr @name_11)
  %b10_total = add i32 %b9_total, %b10_fail
  %b11_off = and i64 %offset, 48
  %b11_start = add i64 %b11_off, 64
  %b11_p = getelementptr i8, ptr @source, i64 %b11_start
  %b11_expected = call i64 @expected(i64 %seed, i64 %b11_start, i64 64)
  %b11_actual = call i64 @copy_byval_avx2_64_a16(ptr %b11_p)
  %b11_ok = icmp eq i64 %b11_actual, %b11_expected
  %b11_fail = call i32 @check(i1 %b11_ok, ptr @name_12)
  %b11_total = add i32 %b10_total, %b11_fail
  %b12_off = and i64 %offset, 60
  %b12_start = add i64 %b12_off, 64
  %b12_p = getelementptr i8, ptr @source, i64 %b12_start
  %b12_expected = call i64 @expected(i64 %seed, i64 %b12_start, i64 16)
  %b12_actual = call i64 @copy_byval_sse2_16_a4(ptr %b12_p)
  %b12_ok = icmp eq i64 %b12_actual, %b12_expected
  %b12_fail = call i32 @check(i1 %b12_ok, ptr @name_13)
  %b12_total = add i32 %b11_total, %b12_fail
  %b13_off = and i64 %offset, 56
  %b13_start = add i64 %b13_off, 64
  %b13_p = getelementptr i8, ptr @source, i64 %b13_start
  %b13_expected = call i64 @expected(i64 %seed, i64 %b13_start, i64 16)
  %b13_actual = call i64 @copy_byval_sse2_16_a8(ptr %b13_p)
  %b13_ok = icmp eq i64 %b13_actual, %b13_expected
  %b13_fail = call i32 @check(i1 %b13_ok, ptr @name_14)
  %b13_total = add i32 %b12_total, %b13_fail
  %b14_off = and i64 %offset, 48
  %b14_start = add i64 %b14_off, 64
  %b14_p = getelementptr i8, ptr @source, i64 %b14_start
  %b14_expected = call i64 @expected(i64 %seed, i64 %b14_start, i64 16)
  %b14_actual = call i64 @copy_byval_sse2_16_a16(ptr %b14_p)
  %b14_ok = icmp eq i64 %b14_actual, %b14_expected
  %b14_fail = call i32 @check(i1 %b14_ok, ptr @name_15)
  %b14_total = add i32 %b13_total, %b14_fail
  %b15_off = and i64 %offset, 60
  %b15_start = add i64 %b15_off, 64
  %b15_p = getelementptr i8, ptr @source, i64 %b15_start
  %b15_expected = call i64 @expected(i64 %seed, i64 %b15_start, i64 32)
  %b15_actual = call i64 @copy_byval_sse2_32_a4(ptr %b15_p)
  %b15_ok = icmp eq i64 %b15_actual, %b15_expected
  %b15_fail = call i32 @check(i1 %b15_ok, ptr @name_16)
  %b15_total = add i32 %b14_total, %b15_fail
  %b16_off = and i64 %offset, 56
  %b16_start = add i64 %b16_off, 64
  %b16_p = getelementptr i8, ptr @source, i64 %b16_start
  %b16_expected = call i64 @expected(i64 %seed, i64 %b16_start, i64 32)
  %b16_actual = call i64 @copy_byval_sse2_32_a8(ptr %b16_p)
  %b16_ok = icmp eq i64 %b16_actual, %b16_expected
  %b16_fail = call i32 @check(i1 %b16_ok, ptr @name_17)
  %b16_total = add i32 %b15_total, %b16_fail
  %b17_off = and i64 %offset, 48
  %b17_start = add i64 %b17_off, 64
  %b17_p = getelementptr i8, ptr @source, i64 %b17_start
  %b17_expected = call i64 @expected(i64 %seed, i64 %b17_start, i64 32)
  %b17_actual = call i64 @copy_byval_sse2_32_a16(ptr %b17_p)
  %b17_ok = icmp eq i64 %b17_actual, %b17_expected
  %b17_fail = call i32 @check(i1 %b17_ok, ptr @name_18)
  %b17_total = add i32 %b16_total, %b17_fail
  %b18_off = and i64 %offset, 60
  %b18_start = add i64 %b18_off, 64
  %b18_p = getelementptr i8, ptr @source, i64 %b18_start
  %b18_expected = call i64 @expected(i64 %seed, i64 %b18_start, i64 48)
  %b18_actual = call i64 @copy_byval_sse2_48_a4(ptr %b18_p)
  %b18_ok = icmp eq i64 %b18_actual, %b18_expected
  %b18_fail = call i32 @check(i1 %b18_ok, ptr @name_19)
  %b18_total = add i32 %b17_total, %b18_fail
  %b19_off = and i64 %offset, 56
  %b19_start = add i64 %b19_off, 64
  %b19_p = getelementptr i8, ptr @source, i64 %b19_start
  %b19_expected = call i64 @expected(i64 %seed, i64 %b19_start, i64 48)
  %b19_actual = call i64 @copy_byval_sse2_48_a8(ptr %b19_p)
  %b19_ok = icmp eq i64 %b19_actual, %b19_expected
  %b19_fail = call i32 @check(i1 %b19_ok, ptr @name_20)
  %b19_total = add i32 %b18_total, %b19_fail
  %b20_off = and i64 %offset, 48
  %b20_start = add i64 %b20_off, 64
  %b20_p = getelementptr i8, ptr @source, i64 %b20_start
  %b20_expected = call i64 @expected(i64 %seed, i64 %b20_start, i64 48)
  %b20_actual = call i64 @copy_byval_sse2_48_a16(ptr %b20_p)
  %b20_ok = icmp eq i64 %b20_actual, %b20_expected
  %b20_fail = call i32 @check(i1 %b20_ok, ptr @name_21)
  %b20_total = add i32 %b19_total, %b20_fail
  %b21_off = and i64 %offset, 60
  %b21_start = add i64 %b21_off, 64
  %b21_p = getelementptr i8, ptr @source, i64 %b21_start
  %b21_expected = call i64 @expected(i64 %seed, i64 %b21_start, i64 64)
  %b21_actual = call i64 @copy_byval_sse2_64_a4(ptr %b21_p)
  %b21_ok = icmp eq i64 %b21_actual, %b21_expected
  %b21_fail = call i32 @check(i1 %b21_ok, ptr @name_22)
  %b21_total = add i32 %b20_total, %b21_fail
  %b22_off = and i64 %offset, 56
  %b22_start = add i64 %b22_off, 64
  %b22_p = getelementptr i8, ptr @source, i64 %b22_start
  %b22_expected = call i64 @expected(i64 %seed, i64 %b22_start, i64 64)
  %b22_actual = call i64 @copy_byval_sse2_64_a8(ptr %b22_p)
  %b22_ok = icmp eq i64 %b22_actual, %b22_expected
  %b22_fail = call i32 @check(i1 %b22_ok, ptr @name_23)
  %b22_total = add i32 %b21_total, %b22_fail
  %b23_off = and i64 %offset, 48
  %b23_start = add i64 %b23_off, 64
  %b23_p = getelementptr i8, ptr @source, i64 %b23_start
  %b23_expected = call i64 @expected(i64 %seed, i64 %b23_start, i64 64)
  %b23_actual = call i64 @copy_byval_sse2_64_a16(ptr %b23_p)
  %b23_ok = icmp eq i64 %b23_actual, %b23_expected
  %b23_fail = call i32 @check(i1 %b23_ok, ptr @name_24)
  %b23_total = add i32 %b22_total, %b23_fail
  %b24_off = and i64 %offset, 60
  %b24_start = add i64 %b24_off, 64
  %b24_p = getelementptr i8, ptr @source, i64 %b24_start
  %b24_expected = call i64 @expected(i64 %seed, i64 %b24_start, i64 16)
  %b24_actual = call i64 @copy_byval_avx1_16_a4(ptr %b24_p)
  %b24_ok = icmp eq i64 %b24_actual, %b24_expected
  %b24_fail = call i32 @check(i1 %b24_ok, ptr @name_25)
  %b24_total = add i32 %b23_total, %b24_fail
  %b25_off = and i64 %offset, 56
  %b25_start = add i64 %b25_off, 64
  %b25_p = getelementptr i8, ptr @source, i64 %b25_start
  %b25_expected = call i64 @expected(i64 %seed, i64 %b25_start, i64 16)
  %b25_actual = call i64 @copy_byval_avx1_16_a8(ptr %b25_p)
  %b25_ok = icmp eq i64 %b25_actual, %b25_expected
  %b25_fail = call i32 @check(i1 %b25_ok, ptr @name_26)
  %b25_total = add i32 %b24_total, %b25_fail
  %b26_off = and i64 %offset, 48
  %b26_start = add i64 %b26_off, 64
  %b26_p = getelementptr i8, ptr @source, i64 %b26_start
  %b26_expected = call i64 @expected(i64 %seed, i64 %b26_start, i64 16)
  %b26_actual = call i64 @copy_byval_avx1_16_a16(ptr %b26_p)
  %b26_ok = icmp eq i64 %b26_actual, %b26_expected
  %b26_fail = call i32 @check(i1 %b26_ok, ptr @name_27)
  %b26_total = add i32 %b25_total, %b26_fail
  %b27_off = and i64 %offset, 60
  %b27_start = add i64 %b27_off, 64
  %b27_p = getelementptr i8, ptr @source, i64 %b27_start
  %b27_expected = call i64 @expected(i64 %seed, i64 %b27_start, i64 32)
  %b27_actual = call i64 @copy_byval_avx1_32_a4(ptr %b27_p)
  %b27_ok = icmp eq i64 %b27_actual, %b27_expected
  %b27_fail = call i32 @check(i1 %b27_ok, ptr @name_28)
  %b27_total = add i32 %b26_total, %b27_fail
  %b28_off = and i64 %offset, 56
  %b28_start = add i64 %b28_off, 64
  %b28_p = getelementptr i8, ptr @source, i64 %b28_start
  %b28_expected = call i64 @expected(i64 %seed, i64 %b28_start, i64 32)
  %b28_actual = call i64 @copy_byval_avx1_32_a8(ptr %b28_p)
  %b28_ok = icmp eq i64 %b28_actual, %b28_expected
  %b28_fail = call i32 @check(i1 %b28_ok, ptr @name_29)
  %b28_total = add i32 %b27_total, %b28_fail
  %b29_off = and i64 %offset, 48
  %b29_start = add i64 %b29_off, 64
  %b29_p = getelementptr i8, ptr @source, i64 %b29_start
  %b29_expected = call i64 @expected(i64 %seed, i64 %b29_start, i64 32)
  %b29_actual = call i64 @copy_byval_avx1_32_a16(ptr %b29_p)
  %b29_ok = icmp eq i64 %b29_actual, %b29_expected
  %b29_fail = call i32 @check(i1 %b29_ok, ptr @name_30)
  %b29_total = add i32 %b28_total, %b29_fail
  %b30_off = and i64 %offset, 60
  %b30_start = add i64 %b30_off, 64
  %b30_p = getelementptr i8, ptr @source, i64 %b30_start
  %b30_expected = call i64 @expected(i64 %seed, i64 %b30_start, i64 48)
  %b30_actual = call i64 @copy_byval_avx1_48_a4(ptr %b30_p)
  %b30_ok = icmp eq i64 %b30_actual, %b30_expected
  %b30_fail = call i32 @check(i1 %b30_ok, ptr @name_31)
  %b30_total = add i32 %b29_total, %b30_fail
  %b31_off = and i64 %offset, 56
  %b31_start = add i64 %b31_off, 64
  %b31_p = getelementptr i8, ptr @source, i64 %b31_start
  %b31_expected = call i64 @expected(i64 %seed, i64 %b31_start, i64 48)
  %b31_actual = call i64 @copy_byval_avx1_48_a8(ptr %b31_p)
  %b31_ok = icmp eq i64 %b31_actual, %b31_expected
  %b31_fail = call i32 @check(i1 %b31_ok, ptr @name_32)
  %b31_total = add i32 %b30_total, %b31_fail
  %b32_off = and i64 %offset, 48
  %b32_start = add i64 %b32_off, 64
  %b32_p = getelementptr i8, ptr @source, i64 %b32_start
  %b32_expected = call i64 @expected(i64 %seed, i64 %b32_start, i64 48)
  %b32_actual = call i64 @copy_byval_avx1_48_a16(ptr %b32_p)
  %b32_ok = icmp eq i64 %b32_actual, %b32_expected
  %b32_fail = call i32 @check(i1 %b32_ok, ptr @name_33)
  %b32_total = add i32 %b31_total, %b32_fail
  %b33_off = and i64 %offset, 60
  %b33_start = add i64 %b33_off, 64
  %b33_p = getelementptr i8, ptr @source, i64 %b33_start
  %b33_expected = call i64 @expected(i64 %seed, i64 %b33_start, i64 64)
  %b33_actual = call i64 @copy_byval_avx1_64_a4(ptr %b33_p)
  %b33_ok = icmp eq i64 %b33_actual, %b33_expected
  %b33_fail = call i32 @check(i1 %b33_ok, ptr @name_34)
  %b33_total = add i32 %b32_total, %b33_fail
  %b34_off = and i64 %offset, 56
  %b34_start = add i64 %b34_off, 64
  %b34_p = getelementptr i8, ptr @source, i64 %b34_start
  %b34_expected = call i64 @expected(i64 %seed, i64 %b34_start, i64 64)
  %b34_actual = call i64 @copy_byval_avx1_64_a8(ptr %b34_p)
  %b34_ok = icmp eq i64 %b34_actual, %b34_expected
  %b34_fail = call i32 @check(i1 %b34_ok, ptr @name_35)
  %b34_total = add i32 %b33_total, %b34_fail
  %b35_off = and i64 %offset, 48
  %b35_start = add i64 %b35_off, 64
  %b35_p = getelementptr i8, ptr @source, i64 %b35_start
  %b35_expected = call i64 @expected(i64 %seed, i64 %b35_start, i64 64)
  %b35_actual = call i64 @copy_byval_avx1_64_a16(ptr %b35_p)
  %b35_ok = icmp eq i64 %b35_actual, %b35_expected
  %b35_fail = call i32 @check(i1 %b35_ok, ptr @name_36)
  %b35_total = add i32 %b34_total, %b35_fail
  %b36_off = and i64 %offset, 60
  %b36_start = add i64 %b36_off, 64
  %b36_p = getelementptr i8, ptr @source, i64 %b36_start
  %b36_expected = call i64 @expected(i64 %seed, i64 %b36_start, i64 31)
  %b36_actual = call i64 @copy_byval_tail_31(ptr %b36_p)
  %b36_ok = icmp eq i64 %b36_actual, %b36_expected
  %b36_fail = call i32 @check(i1 %b36_ok, ptr @name_37)
  %b36_total = add i32 %b35_total, %b36_fail
  %b37_off = and i64 %offset, 60
  %b37_start = add i64 %b37_off, 64
  %b37_p = getelementptr i8, ptr @source, i64 %b37_start
  %b37_expected = call i64 @expected(i64 %seed, i64 %b37_start, i64 63)
  %b37_actual = call i64 @copy_byval_tail_63(ptr %b37_p)
  %b37_ok = icmp eq i64 %b37_actual, %b37_expected
  %b37_fail = call i32 @check(i1 %b37_ok, ptr @name_38)
  %b37_total = add i32 %b36_total, %b37_fail
  %b38_off = and i64 %offset, 56
  %b38_start = add i64 %b38_off, 64
  %b38_p = getelementptr i8, ptr @source, i64 %b38_start
  %b38_expected = call i64 @expected(i64 %seed, i64 %b38_start, i64 16)
  %b38_actual = call i64 @forward_byval_16(ptr byval(%B16) align 8 %b38_p)
  %b38_ok = icmp eq i64 %b38_actual, %b38_expected
  %b38_fail = call i32 @check(i1 %b38_ok, ptr @name_39)
  %b38_total = add i32 %b37_total, %b38_fail
  %b39_off = and i64 %offset, 56
  %b39_start = add i64 %b39_off, 64
  %b39_p = getelementptr i8, ptr @source, i64 %b39_start
  %b39_expected = call i64 @expected(i64 %seed, i64 %b39_start, i64 32)
  %b39_actual = call i64 @forward_byval_32(ptr byval(%B32) align 8 %b39_p)
  %b39_ok = icmp eq i64 %b39_actual, %b39_expected
  %b39_fail = call i32 @check(i1 %b39_ok, ptr @name_40)
  %b39_total = add i32 %b38_total, %b39_fail
  %b40_off = and i64 %offset, 56
  %b40_start = add i64 %b40_off, 64
  %b40_p = getelementptr i8, ptr @source, i64 %b40_start
  %b40_expected = call i64 @expected(i64 %seed, i64 %b40_start, i64 48)
  %b40_actual = call i64 @forward_byval_48(ptr byval(%B48) align 8 %b40_p)
  %b40_ok = icmp eq i64 %b40_actual, %b40_expected
  %b40_fail = call i32 @check(i1 %b40_ok, ptr @name_41)
  %b40_total = add i32 %b39_total, %b40_fail
  %b41_off = and i64 %offset, 56
  %b41_start = add i64 %b41_off, 64
  %b41_p = getelementptr i8, ptr @source, i64 %b41_start
  %b41_expected = call i64 @expected(i64 %seed, i64 %b41_start, i64 64)
  %b41_actual = call i64 @forward_byval_64(ptr byval(%B64) align 8 %b41_p)
  %b41_ok = icmp eq i64 %b41_actual, %b41_expected
  %b41_fail = call i32 @check(i1 %b41_ok, ptr @name_42)
  %b41_total = add i32 %b40_total, %b41_fail
  %b42_off = and i64 %offset, 60
  %b42_start = add i64 %b42_off, 64
  %b42_p = getelementptr i8, ptr @source, i64 %b42_start
  %b42_expected = call i64 @expected(i64 %seed, i64 %b42_start, i64 32)
  %b42_actual = call i64 @copy_byval_nosse_32_a4(ptr %b42_p)
  %b42_ok = icmp eq i64 %b42_actual, %b42_expected
  %b42_fail = call i32 @check(i1 %b42_ok, ptr @name_43)
  %b42_total = add i32 %b41_total, %b42_fail
  %b43_off = and i64 %offset, 48
  %b43_start = add i64 %b43_off, 64
  %b43_p = getelementptr i8, ptr @source, i64 %b43_start
  %b43_expected = call i64 @expected(i64 %seed, i64 %b43_start, i64 32)
  %b43_actual = call i64 @copy_byval_nosse_32_a16(ptr %b43_p)
  %b43_ok = icmp eq i64 %b43_actual, %b43_expected
  %b43_fail = call i32 @check(i1 %b43_ok, ptr @name_44)
  %b43_total = add i32 %b42_total, %b43_fail
  %b44_off = and i64 %offset, 56
  %b44_start = add i64 %b44_off, 64
  %b44_p = getelementptr i8, ptr @source, i64 %b44_start
  %b44_expected = call i64 @expected(i64 %seed, i64 %b44_start, i64 64)
  %b44_actual = call i64 @copy_byval_nosse_64_a8(ptr %b44_p)
  %b44_ok = icmp eq i64 %b44_actual, %b44_expected
  %b44_fail = call i32 @check(i1 %b44_ok, ptr @name_45)
  %b44_total = add i32 %b43_total, %b44_fail
  %b45_off = and i64 %offset, 60
  %b45_start = add i64 %b45_off, 64
  %b45_p = getelementptr i8, ptr @source, i64 %b45_start
  %b45_expected = call i64 @expected(i64 %seed, i64 %b45_start, i64 32)
  %b45_actual = call i64 @copy_byval_slow32_32_a4(ptr %b45_p)
  %b45_ok = icmp eq i64 %b45_actual, %b45_expected
  %b45_fail = call i32 @check(i1 %b45_ok, ptr @name_46)
  %b45_total = add i32 %b44_total, %b45_fail
  %b46_off = and i64 %offset, 48
  %b46_start = add i64 %b46_off, 64
  %b46_p = getelementptr i8, ptr @source, i64 %b46_start
  %b46_expected = call i64 @expected(i64 %seed, i64 %b46_start, i64 32)
  %b46_actual = call i64 @copy_byval_slow32_32_a16(ptr %b46_p)
  %b46_ok = icmp eq i64 %b46_actual, %b46_expected
  %b46_fail = call i32 @check(i1 %b46_ok, ptr @name_47)
  %b46_total = add i32 %b45_total, %b46_fail
  %b47_off = and i64 %offset, 56
  %b47_start = add i64 %b47_off, 64
  %b47_p = getelementptr i8, ptr @source, i64 %b47_start
  %b47_expected = call i64 @expected(i64 %seed, i64 %b47_start, i64 64)
  %b47_actual = call i64 @copy_byval_slow32_64_a8(ptr %b47_p)
  %b47_ok = icmp eq i64 %b47_actual, %b47_expected
  %b47_fail = call i32 @check(i1 %b47_ok, ptr @name_48)
  %b47_total = add i32 %b46_total, %b47_fail
  %b48_off = and i64 %offset, 60
  %b48_start = add i64 %b48_off, 64
  %b48_p = getelementptr i8, ptr @source, i64 %b48_start
  %b48_expected = call i64 @expected(i64 %seed, i64 %b48_start, i64 32)
  %b48_actual = call i64 @copy_byval_slow16_32_a4(ptr %b48_p)
  %b48_ok = icmp eq i64 %b48_actual, %b48_expected
  %b48_fail = call i32 @check(i1 %b48_ok, ptr @name_49)
  %b48_total = add i32 %b47_total, %b48_fail
  %b49_off = and i64 %offset, 48
  %b49_start = add i64 %b49_off, 64
  %b49_p = getelementptr i8, ptr @source, i64 %b49_start
  %b49_expected = call i64 @expected(i64 %seed, i64 %b49_start, i64 32)
  %b49_actual = call i64 @copy_byval_slow16_32_a16(ptr %b49_p)
  %b49_ok = icmp eq i64 %b49_actual, %b49_expected
  %b49_fail = call i32 @check(i1 %b49_ok, ptr @name_50)
  %b49_total = add i32 %b48_total, %b49_fail
  %b50_off = and i64 %offset, 56
  %b50_start = add i64 %b50_off, 64
  %b50_p = getelementptr i8, ptr @source, i64 %b50_start
  %b50_expected = call i64 @expected(i64 %seed, i64 %b50_start, i64 64)
  %b50_actual = call i64 @copy_byval_slow16_64_a8(ptr %b50_p)
  %b50_ok = icmp eq i64 %b50_actual, %b50_expected
  %b50_fail = call i32 @check(i1 %b50_ok, ptr @name_51)
  %b50_total = add i32 %b49_total, %b50_fail
  %pair0_p = getelementptr i8, ptr @source, i64 64
  %pair0_q = getelementptr i8, ptr @source, i64 64
  %pair0_a = call i64 @expected(i64 %seed, i64 64, i64 32)
  %pair0_b = call i64 @expected(i64 %seed, i64 64, i64 32)
  %pair0_expected = xor i64 %pair0_a, %pair0_b
  %pair0_actual = call i64 @copy_pair(ptr %pair0_p, ptr %pair0_q)
  %pair0_ok = icmp eq i64 %pair0_expected, %pair0_actual
  %pair0_fail = call i32 @check(i1 %pair0_ok, ptr @name_52)
  %pair0_total = add i32 %b50_total, %pair0_fail
  %pair1_p = getelementptr i8, ptr @source, i64 64
  %pair1_q = getelementptr i8, ptr @source, i64 68
  %pair1_a = call i64 @expected(i64 %seed, i64 64, i64 32)
  %pair1_b = call i64 @expected(i64 %seed, i64 68, i64 32)
  %pair1_expected = xor i64 %pair1_a, %pair1_b
  %pair1_actual = call i64 @copy_pair(ptr %pair1_p, ptr %pair1_q)
  %pair1_ok = icmp eq i64 %pair1_expected, %pair1_actual
  %pair1_fail = call i32 @check(i1 %pair1_ok, ptr @name_53)
  %pair1_total = add i32 %pair0_total, %pair1_fail
  %pair2_p = getelementptr i8, ptr @source, i64 64
  %pair2_q = getelementptr i8, ptr @source, i64 80
  %pair2_a = call i64 @expected(i64 %seed, i64 64, i64 32)
  %pair2_b = call i64 @expected(i64 %seed, i64 80, i64 32)
  %pair2_expected = xor i64 %pair2_a, %pair2_b
  %pair2_actual = call i64 @copy_pair(ptr %pair2_p, ptr %pair2_q)
  %pair2_ok = icmp eq i64 %pair2_expected, %pair2_actual
  %pair2_fail = call i32 @check(i1 %pair2_ok, ptr @name_54)
  %pair2_total = add i32 %pair1_total, %pair2_fail
  %pair3_p = getelementptr i8, ptr @source, i64 64
  %pair3_q = getelementptr i8, ptr @source, i64 128
  %pair3_a = call i64 @expected(i64 %seed, i64 64, i64 32)
  %pair3_b = call i64 @expected(i64 %seed, i64 128, i64 32)
  %pair3_expected = xor i64 %pair3_a, %pair3_b
  %pair3_actual = call i64 @copy_pair(ptr %pair3_p, ptr %pair3_q)
  %pair3_ok = icmp eq i64 %pair3_expected, %pair3_actual
  %pair3_fail = call i32 @check(i1 %pair3_ok, ptr @name_55)
  %pair3_total = add i32 %pair2_total, %pair3_fail
  %vec_p = getelementptr i8, ptr @source, i64 64
  %vec_hash = call i64 @expected(i64 %seed, i64 64, i64 32)
  %vec_expected = xor i64 %vec_hash, 15
  %vec_actual = call i64 @copy_vector_arg(ptr %vec_p)
  %vec_ok = icmp eq i64 %vec_expected, %vec_actual
  %vec_fail = call i32 @check(i1 %vec_ok, ptr @name_56)
  %vec_total = add i32 %pair3_total, %vec_fail
  %fp_q = getelementptr i8, ptr @source, i64 72
  %fp_actual = call float @copy_two_float(ptr %vec_p, ptr %fp_q)
  %fa0 = add i64 %seed, 2368
  %fab0 = and i64 %fa0, 255
  %fa1 = add i64 %seed, 2405
  %fab1 = and i64 %fa1, 3
  %fahi = shl i64 %fab1, 8
  %fan = or i64 %fab0, %fahi
  %fb0 = add i64 %seed, 2664
  %fbb0 = and i64 %fb0, 255
  %fb1 = add i64 %seed, 2701
  %fbb1 = and i64 %fb1, 3
  %fbhi = shl i64 %fbb1, 8
  %fbn = or i64 %fbb0, %fbhi
  %fp_diff = sub i64 %fan, %fbn
  %fp_expected = sitofp i64 %fp_diff to float
  %fp_ok = fcmp oeq float %fp_actual, %fp_expected
  %fp_fail = call i32 @check(i1 %fp_ok, ptr @name_57)
  %fp_total = add i32 %vec_total, %fp_fail
  %source_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 0, i64 0, i64 0, i1 false)
  %source_fail = call i32 @check(i1 %source_ok, ptr @name_58)
  %source_total = add i32 %fp_total, %source_fail
  call void @fill(i64 %seed)
  %c0_off = and i64 %offset, 60
  %c0_src = add i64 %c0_off, 64
  %c0_dst = add i64 %c0_off, 128
  %c0_s = getelementptr i8, ptr @source, i64 %c0_src
  %c0_d = getelementptr i8, ptr @target, i64 %c0_dst
  call void @copy_intrinsic_avx2_16_a4(ptr %c0_d, ptr %c0_s)
  %c0_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c0_src, i64 %c0_dst, i64 16, i1 true)
  %c0_fail = call i32 @check(i1 %c0_ok, ptr @name_59)
  %c0_total = add i32 %source_total, %c0_fail
  call void @fill(i64 %seed)
  %c1_off = and i64 %offset, 56
  %c1_src = add i64 %c1_off, 64
  %c1_dst = add i64 %c1_off, 128
  %c1_s = getelementptr i8, ptr @source, i64 %c1_src
  %c1_d = getelementptr i8, ptr @target, i64 %c1_dst
  call void @copy_intrinsic_avx2_16_a8(ptr %c1_d, ptr %c1_s)
  %c1_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c1_src, i64 %c1_dst, i64 16, i1 true)
  %c1_fail = call i32 @check(i1 %c1_ok, ptr @name_60)
  %c1_total = add i32 %c0_total, %c1_fail
  call void @fill(i64 %seed)
  %c2_off = and i64 %offset, 48
  %c2_src = add i64 %c2_off, 64
  %c2_dst = add i64 %c2_off, 128
  %c2_s = getelementptr i8, ptr @source, i64 %c2_src
  %c2_d = getelementptr i8, ptr @target, i64 %c2_dst
  call void @copy_intrinsic_avx2_16_a16(ptr %c2_d, ptr %c2_s)
  %c2_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c2_src, i64 %c2_dst, i64 16, i1 true)
  %c2_fail = call i32 @check(i1 %c2_ok, ptr @name_61)
  %c2_total = add i32 %c1_total, %c2_fail
  call void @fill(i64 %seed)
  %c3_off = and i64 %offset, 32
  %c3_src = add i64 %c3_off, 64
  %c3_dst = add i64 %c3_off, 128
  %c3_s = getelementptr i8, ptr @source, i64 %c3_src
  %c3_d = getelementptr i8, ptr @target, i64 %c3_dst
  call void @copy_intrinsic_avx2_16_a32(ptr %c3_d, ptr %c3_s)
  %c3_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c3_src, i64 %c3_dst, i64 16, i1 true)
  %c3_fail = call i32 @check(i1 %c3_ok, ptr @name_62)
  %c3_total = add i32 %c2_total, %c3_fail
  call void @fill(i64 %seed)
  %c4_off = and i64 %offset, 60
  %c4_src = add i64 %c4_off, 64
  %c4_dst = add i64 %c4_off, 128
  %c4_s = getelementptr i8, ptr @source, i64 %c4_src
  %c4_d = getelementptr i8, ptr @target, i64 %c4_dst
  call void @copy_intrinsic_avx2_32_a4(ptr %c4_d, ptr %c4_s)
  %c4_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c4_src, i64 %c4_dst, i64 32, i1 true)
  %c4_fail = call i32 @check(i1 %c4_ok, ptr @name_63)
  %c4_total = add i32 %c3_total, %c4_fail
  call void @fill(i64 %seed)
  %c5_off = and i64 %offset, 56
  %c5_src = add i64 %c5_off, 64
  %c5_dst = add i64 %c5_off, 128
  %c5_s = getelementptr i8, ptr @source, i64 %c5_src
  %c5_d = getelementptr i8, ptr @target, i64 %c5_dst
  call void @copy_intrinsic_avx2_32_a8(ptr %c5_d, ptr %c5_s)
  %c5_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c5_src, i64 %c5_dst, i64 32, i1 true)
  %c5_fail = call i32 @check(i1 %c5_ok, ptr @name_64)
  %c5_total = add i32 %c4_total, %c5_fail
  call void @fill(i64 %seed)
  %c6_off = and i64 %offset, 48
  %c6_src = add i64 %c6_off, 64
  %c6_dst = add i64 %c6_off, 128
  %c6_s = getelementptr i8, ptr @source, i64 %c6_src
  %c6_d = getelementptr i8, ptr @target, i64 %c6_dst
  call void @copy_intrinsic_avx2_32_a16(ptr %c6_d, ptr %c6_s)
  %c6_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c6_src, i64 %c6_dst, i64 32, i1 true)
  %c6_fail = call i32 @check(i1 %c6_ok, ptr @name_65)
  %c6_total = add i32 %c5_total, %c6_fail
  call void @fill(i64 %seed)
  %c7_off = and i64 %offset, 32
  %c7_src = add i64 %c7_off, 64
  %c7_dst = add i64 %c7_off, 128
  %c7_s = getelementptr i8, ptr @source, i64 %c7_src
  %c7_d = getelementptr i8, ptr @target, i64 %c7_dst
  call void @copy_intrinsic_avx2_32_a32(ptr %c7_d, ptr %c7_s)
  %c7_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c7_src, i64 %c7_dst, i64 32, i1 true)
  %c7_fail = call i32 @check(i1 %c7_ok, ptr @name_66)
  %c7_total = add i32 %c6_total, %c7_fail
  call void @fill(i64 %seed)
  %c8_off = and i64 %offset, 60
  %c8_src = add i64 %c8_off, 64
  %c8_dst = add i64 %c8_off, 128
  %c8_s = getelementptr i8, ptr @source, i64 %c8_src
  %c8_d = getelementptr i8, ptr @target, i64 %c8_dst
  call void @copy_intrinsic_avx2_48_a4(ptr %c8_d, ptr %c8_s)
  %c8_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c8_src, i64 %c8_dst, i64 48, i1 true)
  %c8_fail = call i32 @check(i1 %c8_ok, ptr @name_67)
  %c8_total = add i32 %c7_total, %c8_fail
  call void @fill(i64 %seed)
  %c9_off = and i64 %offset, 56
  %c9_src = add i64 %c9_off, 64
  %c9_dst = add i64 %c9_off, 128
  %c9_s = getelementptr i8, ptr @source, i64 %c9_src
  %c9_d = getelementptr i8, ptr @target, i64 %c9_dst
  call void @copy_intrinsic_avx2_48_a8(ptr %c9_d, ptr %c9_s)
  %c9_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c9_src, i64 %c9_dst, i64 48, i1 true)
  %c9_fail = call i32 @check(i1 %c9_ok, ptr @name_68)
  %c9_total = add i32 %c8_total, %c9_fail
  call void @fill(i64 %seed)
  %c10_off = and i64 %offset, 48
  %c10_src = add i64 %c10_off, 64
  %c10_dst = add i64 %c10_off, 128
  %c10_s = getelementptr i8, ptr @source, i64 %c10_src
  %c10_d = getelementptr i8, ptr @target, i64 %c10_dst
  call void @copy_intrinsic_avx2_48_a16(ptr %c10_d, ptr %c10_s)
  %c10_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c10_src, i64 %c10_dst, i64 48, i1 true)
  %c10_fail = call i32 @check(i1 %c10_ok, ptr @name_69)
  %c10_total = add i32 %c9_total, %c10_fail
  call void @fill(i64 %seed)
  %c11_off = and i64 %offset, 32
  %c11_src = add i64 %c11_off, 64
  %c11_dst = add i64 %c11_off, 128
  %c11_s = getelementptr i8, ptr @source, i64 %c11_src
  %c11_d = getelementptr i8, ptr @target, i64 %c11_dst
  call void @copy_intrinsic_avx2_48_a32(ptr %c11_d, ptr %c11_s)
  %c11_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c11_src, i64 %c11_dst, i64 48, i1 true)
  %c11_fail = call i32 @check(i1 %c11_ok, ptr @name_70)
  %c11_total = add i32 %c10_total, %c11_fail
  call void @fill(i64 %seed)
  %c12_off = and i64 %offset, 60
  %c12_src = add i64 %c12_off, 64
  %c12_dst = add i64 %c12_off, 128
  %c12_s = getelementptr i8, ptr @source, i64 %c12_src
  %c12_d = getelementptr i8, ptr @target, i64 %c12_dst
  call void @copy_intrinsic_avx2_64_a4(ptr %c12_d, ptr %c12_s)
  %c12_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c12_src, i64 %c12_dst, i64 64, i1 true)
  %c12_fail = call i32 @check(i1 %c12_ok, ptr @name_71)
  %c12_total = add i32 %c11_total, %c12_fail
  call void @fill(i64 %seed)
  %c13_off = and i64 %offset, 56
  %c13_src = add i64 %c13_off, 64
  %c13_dst = add i64 %c13_off, 128
  %c13_s = getelementptr i8, ptr @source, i64 %c13_src
  %c13_d = getelementptr i8, ptr @target, i64 %c13_dst
  call void @copy_intrinsic_avx2_64_a8(ptr %c13_d, ptr %c13_s)
  %c13_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c13_src, i64 %c13_dst, i64 64, i1 true)
  %c13_fail = call i32 @check(i1 %c13_ok, ptr @name_72)
  %c13_total = add i32 %c12_total, %c13_fail
  call void @fill(i64 %seed)
  %c14_off = and i64 %offset, 48
  %c14_src = add i64 %c14_off, 64
  %c14_dst = add i64 %c14_off, 128
  %c14_s = getelementptr i8, ptr @source, i64 %c14_src
  %c14_d = getelementptr i8, ptr @target, i64 %c14_dst
  call void @copy_intrinsic_avx2_64_a16(ptr %c14_d, ptr %c14_s)
  %c14_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c14_src, i64 %c14_dst, i64 64, i1 true)
  %c14_fail = call i32 @check(i1 %c14_ok, ptr @name_73)
  %c14_total = add i32 %c13_total, %c14_fail
  call void @fill(i64 %seed)
  %c15_off = and i64 %offset, 32
  %c15_src = add i64 %c15_off, 64
  %c15_dst = add i64 %c15_off, 128
  %c15_s = getelementptr i8, ptr @source, i64 %c15_src
  %c15_d = getelementptr i8, ptr @target, i64 %c15_dst
  call void @copy_intrinsic_avx2_64_a32(ptr %c15_d, ptr %c15_s)
  %c15_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c15_src, i64 %c15_dst, i64 64, i1 true)
  %c15_fail = call i32 @check(i1 %c15_ok, ptr @name_74)
  %c15_total = add i32 %c14_total, %c15_fail
  call void @fill(i64 %seed)
  %c16_off = and i64 %offset, 60
  %c16_src = add i64 %c16_off, 64
  %c16_dst = add i64 %c16_off, 128
  %c16_s = getelementptr i8, ptr @source, i64 %c16_src
  %c16_d = getelementptr i8, ptr @target, i64 %c16_dst
  call void @copy_intrinsic_sse2_16_a4(ptr %c16_d, ptr %c16_s)
  %c16_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c16_src, i64 %c16_dst, i64 16, i1 true)
  %c16_fail = call i32 @check(i1 %c16_ok, ptr @name_75)
  %c16_total = add i32 %c15_total, %c16_fail
  call void @fill(i64 %seed)
  %c17_off = and i64 %offset, 56
  %c17_src = add i64 %c17_off, 64
  %c17_dst = add i64 %c17_off, 128
  %c17_s = getelementptr i8, ptr @source, i64 %c17_src
  %c17_d = getelementptr i8, ptr @target, i64 %c17_dst
  call void @copy_intrinsic_sse2_16_a8(ptr %c17_d, ptr %c17_s)
  %c17_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c17_src, i64 %c17_dst, i64 16, i1 true)
  %c17_fail = call i32 @check(i1 %c17_ok, ptr @name_76)
  %c17_total = add i32 %c16_total, %c17_fail
  call void @fill(i64 %seed)
  %c18_off = and i64 %offset, 48
  %c18_src = add i64 %c18_off, 64
  %c18_dst = add i64 %c18_off, 128
  %c18_s = getelementptr i8, ptr @source, i64 %c18_src
  %c18_d = getelementptr i8, ptr @target, i64 %c18_dst
  call void @copy_intrinsic_sse2_16_a16(ptr %c18_d, ptr %c18_s)
  %c18_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c18_src, i64 %c18_dst, i64 16, i1 true)
  %c18_fail = call i32 @check(i1 %c18_ok, ptr @name_77)
  %c18_total = add i32 %c17_total, %c18_fail
  call void @fill(i64 %seed)
  %c19_off = and i64 %offset, 32
  %c19_src = add i64 %c19_off, 64
  %c19_dst = add i64 %c19_off, 128
  %c19_s = getelementptr i8, ptr @source, i64 %c19_src
  %c19_d = getelementptr i8, ptr @target, i64 %c19_dst
  call void @copy_intrinsic_sse2_16_a32(ptr %c19_d, ptr %c19_s)
  %c19_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c19_src, i64 %c19_dst, i64 16, i1 true)
  %c19_fail = call i32 @check(i1 %c19_ok, ptr @name_78)
  %c19_total = add i32 %c18_total, %c19_fail
  call void @fill(i64 %seed)
  %c20_off = and i64 %offset, 60
  %c20_src = add i64 %c20_off, 64
  %c20_dst = add i64 %c20_off, 128
  %c20_s = getelementptr i8, ptr @source, i64 %c20_src
  %c20_d = getelementptr i8, ptr @target, i64 %c20_dst
  call void @copy_intrinsic_sse2_32_a4(ptr %c20_d, ptr %c20_s)
  %c20_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c20_src, i64 %c20_dst, i64 32, i1 true)
  %c20_fail = call i32 @check(i1 %c20_ok, ptr @name_79)
  %c20_total = add i32 %c19_total, %c20_fail
  call void @fill(i64 %seed)
  %c21_off = and i64 %offset, 56
  %c21_src = add i64 %c21_off, 64
  %c21_dst = add i64 %c21_off, 128
  %c21_s = getelementptr i8, ptr @source, i64 %c21_src
  %c21_d = getelementptr i8, ptr @target, i64 %c21_dst
  call void @copy_intrinsic_sse2_32_a8(ptr %c21_d, ptr %c21_s)
  %c21_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c21_src, i64 %c21_dst, i64 32, i1 true)
  %c21_fail = call i32 @check(i1 %c21_ok, ptr @name_80)
  %c21_total = add i32 %c20_total, %c21_fail
  call void @fill(i64 %seed)
  %c22_off = and i64 %offset, 48
  %c22_src = add i64 %c22_off, 64
  %c22_dst = add i64 %c22_off, 128
  %c22_s = getelementptr i8, ptr @source, i64 %c22_src
  %c22_d = getelementptr i8, ptr @target, i64 %c22_dst
  call void @copy_intrinsic_sse2_32_a16(ptr %c22_d, ptr %c22_s)
  %c22_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c22_src, i64 %c22_dst, i64 32, i1 true)
  %c22_fail = call i32 @check(i1 %c22_ok, ptr @name_81)
  %c22_total = add i32 %c21_total, %c22_fail
  call void @fill(i64 %seed)
  %c23_off = and i64 %offset, 32
  %c23_src = add i64 %c23_off, 64
  %c23_dst = add i64 %c23_off, 128
  %c23_s = getelementptr i8, ptr @source, i64 %c23_src
  %c23_d = getelementptr i8, ptr @target, i64 %c23_dst
  call void @copy_intrinsic_sse2_32_a32(ptr %c23_d, ptr %c23_s)
  %c23_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c23_src, i64 %c23_dst, i64 32, i1 true)
  %c23_fail = call i32 @check(i1 %c23_ok, ptr @name_82)
  %c23_total = add i32 %c22_total, %c23_fail
  call void @fill(i64 %seed)
  %c24_off = and i64 %offset, 60
  %c24_src = add i64 %c24_off, 64
  %c24_dst = add i64 %c24_off, 128
  %c24_s = getelementptr i8, ptr @source, i64 %c24_src
  %c24_d = getelementptr i8, ptr @target, i64 %c24_dst
  call void @copy_intrinsic_sse2_48_a4(ptr %c24_d, ptr %c24_s)
  %c24_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c24_src, i64 %c24_dst, i64 48, i1 true)
  %c24_fail = call i32 @check(i1 %c24_ok, ptr @name_83)
  %c24_total = add i32 %c23_total, %c24_fail
  call void @fill(i64 %seed)
  %c25_off = and i64 %offset, 56
  %c25_src = add i64 %c25_off, 64
  %c25_dst = add i64 %c25_off, 128
  %c25_s = getelementptr i8, ptr @source, i64 %c25_src
  %c25_d = getelementptr i8, ptr @target, i64 %c25_dst
  call void @copy_intrinsic_sse2_48_a8(ptr %c25_d, ptr %c25_s)
  %c25_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c25_src, i64 %c25_dst, i64 48, i1 true)
  %c25_fail = call i32 @check(i1 %c25_ok, ptr @name_84)
  %c25_total = add i32 %c24_total, %c25_fail
  call void @fill(i64 %seed)
  %c26_off = and i64 %offset, 48
  %c26_src = add i64 %c26_off, 64
  %c26_dst = add i64 %c26_off, 128
  %c26_s = getelementptr i8, ptr @source, i64 %c26_src
  %c26_d = getelementptr i8, ptr @target, i64 %c26_dst
  call void @copy_intrinsic_sse2_48_a16(ptr %c26_d, ptr %c26_s)
  %c26_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c26_src, i64 %c26_dst, i64 48, i1 true)
  %c26_fail = call i32 @check(i1 %c26_ok, ptr @name_85)
  %c26_total = add i32 %c25_total, %c26_fail
  call void @fill(i64 %seed)
  %c27_off = and i64 %offset, 32
  %c27_src = add i64 %c27_off, 64
  %c27_dst = add i64 %c27_off, 128
  %c27_s = getelementptr i8, ptr @source, i64 %c27_src
  %c27_d = getelementptr i8, ptr @target, i64 %c27_dst
  call void @copy_intrinsic_sse2_48_a32(ptr %c27_d, ptr %c27_s)
  %c27_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c27_src, i64 %c27_dst, i64 48, i1 true)
  %c27_fail = call i32 @check(i1 %c27_ok, ptr @name_86)
  %c27_total = add i32 %c26_total, %c27_fail
  call void @fill(i64 %seed)
  %c28_off = and i64 %offset, 60
  %c28_src = add i64 %c28_off, 64
  %c28_dst = add i64 %c28_off, 128
  %c28_s = getelementptr i8, ptr @source, i64 %c28_src
  %c28_d = getelementptr i8, ptr @target, i64 %c28_dst
  call void @copy_intrinsic_sse2_64_a4(ptr %c28_d, ptr %c28_s)
  %c28_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c28_src, i64 %c28_dst, i64 64, i1 true)
  %c28_fail = call i32 @check(i1 %c28_ok, ptr @name_87)
  %c28_total = add i32 %c27_total, %c28_fail
  call void @fill(i64 %seed)
  %c29_off = and i64 %offset, 56
  %c29_src = add i64 %c29_off, 64
  %c29_dst = add i64 %c29_off, 128
  %c29_s = getelementptr i8, ptr @source, i64 %c29_src
  %c29_d = getelementptr i8, ptr @target, i64 %c29_dst
  call void @copy_intrinsic_sse2_64_a8(ptr %c29_d, ptr %c29_s)
  %c29_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c29_src, i64 %c29_dst, i64 64, i1 true)
  %c29_fail = call i32 @check(i1 %c29_ok, ptr @name_88)
  %c29_total = add i32 %c28_total, %c29_fail
  call void @fill(i64 %seed)
  %c30_off = and i64 %offset, 48
  %c30_src = add i64 %c30_off, 64
  %c30_dst = add i64 %c30_off, 128
  %c30_s = getelementptr i8, ptr @source, i64 %c30_src
  %c30_d = getelementptr i8, ptr @target, i64 %c30_dst
  call void @copy_intrinsic_sse2_64_a16(ptr %c30_d, ptr %c30_s)
  %c30_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c30_src, i64 %c30_dst, i64 64, i1 true)
  %c30_fail = call i32 @check(i1 %c30_ok, ptr @name_89)
  %c30_total = add i32 %c29_total, %c30_fail
  call void @fill(i64 %seed)
  %c31_off = and i64 %offset, 32
  %c31_src = add i64 %c31_off, 64
  %c31_dst = add i64 %c31_off, 128
  %c31_s = getelementptr i8, ptr @source, i64 %c31_src
  %c31_d = getelementptr i8, ptr @target, i64 %c31_dst
  call void @copy_intrinsic_sse2_64_a32(ptr %c31_d, ptr %c31_s)
  %c31_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c31_src, i64 %c31_dst, i64 64, i1 true)
  %c31_fail = call i32 @check(i1 %c31_ok, ptr @name_90)
  %c31_total = add i32 %c30_total, %c31_fail
  call void @fill(i64 %seed)
  %c32_off = and i64 %offset, 60
  %c32_src = add i64 %c32_off, 64
  %c32_dst = add i64 %c32_off, 128
  %c32_s = getelementptr i8, ptr @source, i64 %c32_src
  %c32_d = getelementptr i8, ptr @target, i64 %c32_dst
  call void @copy_volatile(ptr %c32_d, ptr %c32_s)
  %c32_ok = call i1 @check_buffer(ptr @target, i64 %seed, i64 %c32_src, i64 %c32_dst, i64 32, i1 true)
  %c32_fail = call i32 @check(i1 %c32_ok, ptr @name_91)
  %c32_total = add i32 %c31_total, %c32_fail
  call void @fill(i64 %seed)
  %m0_0_s = getelementptr i8, ptr @source, i64 64
  %m0_0_d = getelementptr i8, ptr @source, i64 47
  call void @move_intrinsic_avx2_16(ptr %m0_0_d, ptr %m0_0_s)
  %m0_0_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 47, i64 16, i1 false)
  %m0_0_fail = call i32 @check(i1 %m0_0_ok, ptr @name_92)
  %m0_0_total = add i32 %c32_total, %m0_0_fail
  call void @fill(i64 %seed)
  %m0_1_s = getelementptr i8, ptr @source, i64 64
  %m0_1_d = getelementptr i8, ptr @source, i64 60
  call void @move_intrinsic_avx2_16(ptr %m0_1_d, ptr %m0_1_s)
  %m0_1_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 60, i64 16, i1 false)
  %m0_1_fail = call i32 @check(i1 %m0_1_ok, ptr @name_93)
  %m0_1_total = add i32 %m0_0_total, %m0_1_fail
  call void @fill(i64 %seed)
  %m0_2_s = getelementptr i8, ptr @source, i64 64
  %m0_2_d = getelementptr i8, ptr @source, i64 63
  call void @move_intrinsic_avx2_16(ptr %m0_2_d, ptr %m0_2_s)
  %m0_2_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 63, i64 16, i1 false)
  %m0_2_fail = call i32 @check(i1 %m0_2_ok, ptr @name_94)
  %m0_2_total = add i32 %m0_1_total, %m0_2_fail
  call void @fill(i64 %seed)
  %m0_3_s = getelementptr i8, ptr @source, i64 64
  %m0_3_d = getelementptr i8, ptr @source, i64 64
  call void @move_intrinsic_avx2_16(ptr %m0_3_d, ptr %m0_3_s)
  %m0_3_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 64, i64 16, i1 false)
  %m0_3_fail = call i32 @check(i1 %m0_3_ok, ptr @name_95)
  %m0_3_total = add i32 %m0_2_total, %m0_3_fail
  call void @fill(i64 %seed)
  %m0_4_s = getelementptr i8, ptr @source, i64 64
  %m0_4_d = getelementptr i8, ptr @source, i64 65
  call void @move_intrinsic_avx2_16(ptr %m0_4_d, ptr %m0_4_s)
  %m0_4_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 65, i64 16, i1 false)
  %m0_4_fail = call i32 @check(i1 %m0_4_ok, ptr @name_96)
  %m0_4_total = add i32 %m0_3_total, %m0_4_fail
  call void @fill(i64 %seed)
  %m0_5_s = getelementptr i8, ptr @source, i64 64
  %m0_5_d = getelementptr i8, ptr @source, i64 68
  call void @move_intrinsic_avx2_16(ptr %m0_5_d, ptr %m0_5_s)
  %m0_5_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 68, i64 16, i1 false)
  %m0_5_fail = call i32 @check(i1 %m0_5_ok, ptr @name_97)
  %m0_5_total = add i32 %m0_4_total, %m0_5_fail
  call void @fill(i64 %seed)
  %m0_6_s = getelementptr i8, ptr @source, i64 64
  %m0_6_d = getelementptr i8, ptr @source, i64 81
  call void @move_intrinsic_avx2_16(ptr %m0_6_d, ptr %m0_6_s)
  %m0_6_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 81, i64 16, i1 false)
  %m0_6_fail = call i32 @check(i1 %m0_6_ok, ptr @name_98)
  %m0_6_total = add i32 %m0_5_total, %m0_6_fail
  call void @fill(i64 %seed)
  %m1_0_s = getelementptr i8, ptr @source, i64 64
  %m1_0_d = getelementptr i8, ptr @source, i64 47
  call void @move_intrinsic_avx2_32(ptr %m1_0_d, ptr %m1_0_s)
  %m1_0_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 47, i64 32, i1 false)
  %m1_0_fail = call i32 @check(i1 %m1_0_ok, ptr @name_99)
  %m1_0_total = add i32 %m0_6_total, %m1_0_fail
  call void @fill(i64 %seed)
  %m1_1_s = getelementptr i8, ptr @source, i64 64
  %m1_1_d = getelementptr i8, ptr @source, i64 60
  call void @move_intrinsic_avx2_32(ptr %m1_1_d, ptr %m1_1_s)
  %m1_1_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 60, i64 32, i1 false)
  %m1_1_fail = call i32 @check(i1 %m1_1_ok, ptr @name_100)
  %m1_1_total = add i32 %m1_0_total, %m1_1_fail
  call void @fill(i64 %seed)
  %m1_2_s = getelementptr i8, ptr @source, i64 64
  %m1_2_d = getelementptr i8, ptr @source, i64 63
  call void @move_intrinsic_avx2_32(ptr %m1_2_d, ptr %m1_2_s)
  %m1_2_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 63, i64 32, i1 false)
  %m1_2_fail = call i32 @check(i1 %m1_2_ok, ptr @name_101)
  %m1_2_total = add i32 %m1_1_total, %m1_2_fail
  call void @fill(i64 %seed)
  %m1_3_s = getelementptr i8, ptr @source, i64 64
  %m1_3_d = getelementptr i8, ptr @source, i64 64
  call void @move_intrinsic_avx2_32(ptr %m1_3_d, ptr %m1_3_s)
  %m1_3_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 64, i64 32, i1 false)
  %m1_3_fail = call i32 @check(i1 %m1_3_ok, ptr @name_102)
  %m1_3_total = add i32 %m1_2_total, %m1_3_fail
  call void @fill(i64 %seed)
  %m1_4_s = getelementptr i8, ptr @source, i64 64
  %m1_4_d = getelementptr i8, ptr @source, i64 65
  call void @move_intrinsic_avx2_32(ptr %m1_4_d, ptr %m1_4_s)
  %m1_4_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 65, i64 32, i1 false)
  %m1_4_fail = call i32 @check(i1 %m1_4_ok, ptr @name_103)
  %m1_4_total = add i32 %m1_3_total, %m1_4_fail
  call void @fill(i64 %seed)
  %m1_5_s = getelementptr i8, ptr @source, i64 64
  %m1_5_d = getelementptr i8, ptr @source, i64 68
  call void @move_intrinsic_avx2_32(ptr %m1_5_d, ptr %m1_5_s)
  %m1_5_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 68, i64 32, i1 false)
  %m1_5_fail = call i32 @check(i1 %m1_5_ok, ptr @name_104)
  %m1_5_total = add i32 %m1_4_total, %m1_5_fail
  call void @fill(i64 %seed)
  %m1_6_s = getelementptr i8, ptr @source, i64 64
  %m1_6_d = getelementptr i8, ptr @source, i64 81
  call void @move_intrinsic_avx2_32(ptr %m1_6_d, ptr %m1_6_s)
  %m1_6_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 81, i64 32, i1 false)
  %m1_6_fail = call i32 @check(i1 %m1_6_ok, ptr @name_105)
  %m1_6_total = add i32 %m1_5_total, %m1_6_fail
  call void @fill(i64 %seed)
  %m2_0_s = getelementptr i8, ptr @source, i64 64
  %m2_0_d = getelementptr i8, ptr @source, i64 47
  call void @move_intrinsic_avx2_48(ptr %m2_0_d, ptr %m2_0_s)
  %m2_0_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 47, i64 48, i1 false)
  %m2_0_fail = call i32 @check(i1 %m2_0_ok, ptr @name_106)
  %m2_0_total = add i32 %m1_6_total, %m2_0_fail
  call void @fill(i64 %seed)
  %m2_1_s = getelementptr i8, ptr @source, i64 64
  %m2_1_d = getelementptr i8, ptr @source, i64 60
  call void @move_intrinsic_avx2_48(ptr %m2_1_d, ptr %m2_1_s)
  %m2_1_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 60, i64 48, i1 false)
  %m2_1_fail = call i32 @check(i1 %m2_1_ok, ptr @name_107)
  %m2_1_total = add i32 %m2_0_total, %m2_1_fail
  call void @fill(i64 %seed)
  %m2_2_s = getelementptr i8, ptr @source, i64 64
  %m2_2_d = getelementptr i8, ptr @source, i64 63
  call void @move_intrinsic_avx2_48(ptr %m2_2_d, ptr %m2_2_s)
  %m2_2_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 63, i64 48, i1 false)
  %m2_2_fail = call i32 @check(i1 %m2_2_ok, ptr @name_108)
  %m2_2_total = add i32 %m2_1_total, %m2_2_fail
  call void @fill(i64 %seed)
  %m2_3_s = getelementptr i8, ptr @source, i64 64
  %m2_3_d = getelementptr i8, ptr @source, i64 64
  call void @move_intrinsic_avx2_48(ptr %m2_3_d, ptr %m2_3_s)
  %m2_3_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 64, i64 48, i1 false)
  %m2_3_fail = call i32 @check(i1 %m2_3_ok, ptr @name_109)
  %m2_3_total = add i32 %m2_2_total, %m2_3_fail
  call void @fill(i64 %seed)
  %m2_4_s = getelementptr i8, ptr @source, i64 64
  %m2_4_d = getelementptr i8, ptr @source, i64 65
  call void @move_intrinsic_avx2_48(ptr %m2_4_d, ptr %m2_4_s)
  %m2_4_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 65, i64 48, i1 false)
  %m2_4_fail = call i32 @check(i1 %m2_4_ok, ptr @name_110)
  %m2_4_total = add i32 %m2_3_total, %m2_4_fail
  call void @fill(i64 %seed)
  %m2_5_s = getelementptr i8, ptr @source, i64 64
  %m2_5_d = getelementptr i8, ptr @source, i64 68
  call void @move_intrinsic_avx2_48(ptr %m2_5_d, ptr %m2_5_s)
  %m2_5_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 68, i64 48, i1 false)
  %m2_5_fail = call i32 @check(i1 %m2_5_ok, ptr @name_111)
  %m2_5_total = add i32 %m2_4_total, %m2_5_fail
  call void @fill(i64 %seed)
  %m2_6_s = getelementptr i8, ptr @source, i64 64
  %m2_6_d = getelementptr i8, ptr @source, i64 81
  call void @move_intrinsic_avx2_48(ptr %m2_6_d, ptr %m2_6_s)
  %m2_6_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 81, i64 48, i1 false)
  %m2_6_fail = call i32 @check(i1 %m2_6_ok, ptr @name_112)
  %m2_6_total = add i32 %m2_5_total, %m2_6_fail
  call void @fill(i64 %seed)
  %m3_0_s = getelementptr i8, ptr @source, i64 64
  %m3_0_d = getelementptr i8, ptr @source, i64 47
  call void @move_intrinsic_avx2_64(ptr %m3_0_d, ptr %m3_0_s)
  %m3_0_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 47, i64 64, i1 false)
  %m3_0_fail = call i32 @check(i1 %m3_0_ok, ptr @name_113)
  %m3_0_total = add i32 %m2_6_total, %m3_0_fail
  call void @fill(i64 %seed)
  %m3_1_s = getelementptr i8, ptr @source, i64 64
  %m3_1_d = getelementptr i8, ptr @source, i64 60
  call void @move_intrinsic_avx2_64(ptr %m3_1_d, ptr %m3_1_s)
  %m3_1_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 60, i64 64, i1 false)
  %m3_1_fail = call i32 @check(i1 %m3_1_ok, ptr @name_114)
  %m3_1_total = add i32 %m3_0_total, %m3_1_fail
  call void @fill(i64 %seed)
  %m3_2_s = getelementptr i8, ptr @source, i64 64
  %m3_2_d = getelementptr i8, ptr @source, i64 63
  call void @move_intrinsic_avx2_64(ptr %m3_2_d, ptr %m3_2_s)
  %m3_2_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 63, i64 64, i1 false)
  %m3_2_fail = call i32 @check(i1 %m3_2_ok, ptr @name_115)
  %m3_2_total = add i32 %m3_1_total, %m3_2_fail
  call void @fill(i64 %seed)
  %m3_3_s = getelementptr i8, ptr @source, i64 64
  %m3_3_d = getelementptr i8, ptr @source, i64 64
  call void @move_intrinsic_avx2_64(ptr %m3_3_d, ptr %m3_3_s)
  %m3_3_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 64, i64 64, i1 false)
  %m3_3_fail = call i32 @check(i1 %m3_3_ok, ptr @name_116)
  %m3_3_total = add i32 %m3_2_total, %m3_3_fail
  call void @fill(i64 %seed)
  %m3_4_s = getelementptr i8, ptr @source, i64 64
  %m3_4_d = getelementptr i8, ptr @source, i64 65
  call void @move_intrinsic_avx2_64(ptr %m3_4_d, ptr %m3_4_s)
  %m3_4_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 65, i64 64, i1 false)
  %m3_4_fail = call i32 @check(i1 %m3_4_ok, ptr @name_117)
  %m3_4_total = add i32 %m3_3_total, %m3_4_fail
  call void @fill(i64 %seed)
  %m3_5_s = getelementptr i8, ptr @source, i64 64
  %m3_5_d = getelementptr i8, ptr @source, i64 68
  call void @move_intrinsic_avx2_64(ptr %m3_5_d, ptr %m3_5_s)
  %m3_5_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 68, i64 64, i1 false)
  %m3_5_fail = call i32 @check(i1 %m3_5_ok, ptr @name_118)
  %m3_5_total = add i32 %m3_4_total, %m3_5_fail
  call void @fill(i64 %seed)
  %m3_6_s = getelementptr i8, ptr @source, i64 64
  %m3_6_d = getelementptr i8, ptr @source, i64 81
  call void @move_intrinsic_avx2_64(ptr %m3_6_d, ptr %m3_6_s)
  %m3_6_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 81, i64 64, i1 false)
  %m3_6_fail = call i32 @check(i1 %m3_6_ok, ptr @name_119)
  %m3_6_total = add i32 %m3_5_total, %m3_6_fail
  call void @fill(i64 %seed)
  %m4_0_s = getelementptr i8, ptr @source, i64 64
  %m4_0_d = getelementptr i8, ptr @source, i64 47
  call void @move_intrinsic_sse2_16(ptr %m4_0_d, ptr %m4_0_s)
  %m4_0_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 47, i64 16, i1 false)
  %m4_0_fail = call i32 @check(i1 %m4_0_ok, ptr @name_120)
  %m4_0_total = add i32 %m3_6_total, %m4_0_fail
  call void @fill(i64 %seed)
  %m4_1_s = getelementptr i8, ptr @source, i64 64
  %m4_1_d = getelementptr i8, ptr @source, i64 60
  call void @move_intrinsic_sse2_16(ptr %m4_1_d, ptr %m4_1_s)
  %m4_1_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 60, i64 16, i1 false)
  %m4_1_fail = call i32 @check(i1 %m4_1_ok, ptr @name_121)
  %m4_1_total = add i32 %m4_0_total, %m4_1_fail
  call void @fill(i64 %seed)
  %m4_2_s = getelementptr i8, ptr @source, i64 64
  %m4_2_d = getelementptr i8, ptr @source, i64 63
  call void @move_intrinsic_sse2_16(ptr %m4_2_d, ptr %m4_2_s)
  %m4_2_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 63, i64 16, i1 false)
  %m4_2_fail = call i32 @check(i1 %m4_2_ok, ptr @name_122)
  %m4_2_total = add i32 %m4_1_total, %m4_2_fail
  call void @fill(i64 %seed)
  %m4_3_s = getelementptr i8, ptr @source, i64 64
  %m4_3_d = getelementptr i8, ptr @source, i64 64
  call void @move_intrinsic_sse2_16(ptr %m4_3_d, ptr %m4_3_s)
  %m4_3_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 64, i64 16, i1 false)
  %m4_3_fail = call i32 @check(i1 %m4_3_ok, ptr @name_123)
  %m4_3_total = add i32 %m4_2_total, %m4_3_fail
  call void @fill(i64 %seed)
  %m4_4_s = getelementptr i8, ptr @source, i64 64
  %m4_4_d = getelementptr i8, ptr @source, i64 65
  call void @move_intrinsic_sse2_16(ptr %m4_4_d, ptr %m4_4_s)
  %m4_4_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 65, i64 16, i1 false)
  %m4_4_fail = call i32 @check(i1 %m4_4_ok, ptr @name_124)
  %m4_4_total = add i32 %m4_3_total, %m4_4_fail
  call void @fill(i64 %seed)
  %m4_5_s = getelementptr i8, ptr @source, i64 64
  %m4_5_d = getelementptr i8, ptr @source, i64 68
  call void @move_intrinsic_sse2_16(ptr %m4_5_d, ptr %m4_5_s)
  %m4_5_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 68, i64 16, i1 false)
  %m4_5_fail = call i32 @check(i1 %m4_5_ok, ptr @name_125)
  %m4_5_total = add i32 %m4_4_total, %m4_5_fail
  call void @fill(i64 %seed)
  %m4_6_s = getelementptr i8, ptr @source, i64 64
  %m4_6_d = getelementptr i8, ptr @source, i64 81
  call void @move_intrinsic_sse2_16(ptr %m4_6_d, ptr %m4_6_s)
  %m4_6_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 81, i64 16, i1 false)
  %m4_6_fail = call i32 @check(i1 %m4_6_ok, ptr @name_126)
  %m4_6_total = add i32 %m4_5_total, %m4_6_fail
  call void @fill(i64 %seed)
  %m5_0_s = getelementptr i8, ptr @source, i64 64
  %m5_0_d = getelementptr i8, ptr @source, i64 47
  call void @move_intrinsic_sse2_32(ptr %m5_0_d, ptr %m5_0_s)
  %m5_0_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 47, i64 32, i1 false)
  %m5_0_fail = call i32 @check(i1 %m5_0_ok, ptr @name_127)
  %m5_0_total = add i32 %m4_6_total, %m5_0_fail
  call void @fill(i64 %seed)
  %m5_1_s = getelementptr i8, ptr @source, i64 64
  %m5_1_d = getelementptr i8, ptr @source, i64 60
  call void @move_intrinsic_sse2_32(ptr %m5_1_d, ptr %m5_1_s)
  %m5_1_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 60, i64 32, i1 false)
  %m5_1_fail = call i32 @check(i1 %m5_1_ok, ptr @name_128)
  %m5_1_total = add i32 %m5_0_total, %m5_1_fail
  call void @fill(i64 %seed)
  %m5_2_s = getelementptr i8, ptr @source, i64 64
  %m5_2_d = getelementptr i8, ptr @source, i64 63
  call void @move_intrinsic_sse2_32(ptr %m5_2_d, ptr %m5_2_s)
  %m5_2_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 63, i64 32, i1 false)
  %m5_2_fail = call i32 @check(i1 %m5_2_ok, ptr @name_129)
  %m5_2_total = add i32 %m5_1_total, %m5_2_fail
  call void @fill(i64 %seed)
  %m5_3_s = getelementptr i8, ptr @source, i64 64
  %m5_3_d = getelementptr i8, ptr @source, i64 64
  call void @move_intrinsic_sse2_32(ptr %m5_3_d, ptr %m5_3_s)
  %m5_3_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 64, i64 32, i1 false)
  %m5_3_fail = call i32 @check(i1 %m5_3_ok, ptr @name_130)
  %m5_3_total = add i32 %m5_2_total, %m5_3_fail
  call void @fill(i64 %seed)
  %m5_4_s = getelementptr i8, ptr @source, i64 64
  %m5_4_d = getelementptr i8, ptr @source, i64 65
  call void @move_intrinsic_sse2_32(ptr %m5_4_d, ptr %m5_4_s)
  %m5_4_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 65, i64 32, i1 false)
  %m5_4_fail = call i32 @check(i1 %m5_4_ok, ptr @name_131)
  %m5_4_total = add i32 %m5_3_total, %m5_4_fail
  call void @fill(i64 %seed)
  %m5_5_s = getelementptr i8, ptr @source, i64 64
  %m5_5_d = getelementptr i8, ptr @source, i64 68
  call void @move_intrinsic_sse2_32(ptr %m5_5_d, ptr %m5_5_s)
  %m5_5_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 68, i64 32, i1 false)
  %m5_5_fail = call i32 @check(i1 %m5_5_ok, ptr @name_132)
  %m5_5_total = add i32 %m5_4_total, %m5_5_fail
  call void @fill(i64 %seed)
  %m5_6_s = getelementptr i8, ptr @source, i64 64
  %m5_6_d = getelementptr i8, ptr @source, i64 81
  call void @move_intrinsic_sse2_32(ptr %m5_6_d, ptr %m5_6_s)
  %m5_6_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 81, i64 32, i1 false)
  %m5_6_fail = call i32 @check(i1 %m5_6_ok, ptr @name_133)
  %m5_6_total = add i32 %m5_5_total, %m5_6_fail
  call void @fill(i64 %seed)
  %m6_0_s = getelementptr i8, ptr @source, i64 64
  %m6_0_d = getelementptr i8, ptr @source, i64 47
  call void @move_intrinsic_sse2_48(ptr %m6_0_d, ptr %m6_0_s)
  %m6_0_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 47, i64 48, i1 false)
  %m6_0_fail = call i32 @check(i1 %m6_0_ok, ptr @name_134)
  %m6_0_total = add i32 %m5_6_total, %m6_0_fail
  call void @fill(i64 %seed)
  %m6_1_s = getelementptr i8, ptr @source, i64 64
  %m6_1_d = getelementptr i8, ptr @source, i64 60
  call void @move_intrinsic_sse2_48(ptr %m6_1_d, ptr %m6_1_s)
  %m6_1_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 60, i64 48, i1 false)
  %m6_1_fail = call i32 @check(i1 %m6_1_ok, ptr @name_135)
  %m6_1_total = add i32 %m6_0_total, %m6_1_fail
  call void @fill(i64 %seed)
  %m6_2_s = getelementptr i8, ptr @source, i64 64
  %m6_2_d = getelementptr i8, ptr @source, i64 63
  call void @move_intrinsic_sse2_48(ptr %m6_2_d, ptr %m6_2_s)
  %m6_2_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 63, i64 48, i1 false)
  %m6_2_fail = call i32 @check(i1 %m6_2_ok, ptr @name_136)
  %m6_2_total = add i32 %m6_1_total, %m6_2_fail
  call void @fill(i64 %seed)
  %m6_3_s = getelementptr i8, ptr @source, i64 64
  %m6_3_d = getelementptr i8, ptr @source, i64 64
  call void @move_intrinsic_sse2_48(ptr %m6_3_d, ptr %m6_3_s)
  %m6_3_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 64, i64 48, i1 false)
  %m6_3_fail = call i32 @check(i1 %m6_3_ok, ptr @name_137)
  %m6_3_total = add i32 %m6_2_total, %m6_3_fail
  call void @fill(i64 %seed)
  %m6_4_s = getelementptr i8, ptr @source, i64 64
  %m6_4_d = getelementptr i8, ptr @source, i64 65
  call void @move_intrinsic_sse2_48(ptr %m6_4_d, ptr %m6_4_s)
  %m6_4_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 65, i64 48, i1 false)
  %m6_4_fail = call i32 @check(i1 %m6_4_ok, ptr @name_138)
  %m6_4_total = add i32 %m6_3_total, %m6_4_fail
  call void @fill(i64 %seed)
  %m6_5_s = getelementptr i8, ptr @source, i64 64
  %m6_5_d = getelementptr i8, ptr @source, i64 68
  call void @move_intrinsic_sse2_48(ptr %m6_5_d, ptr %m6_5_s)
  %m6_5_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 68, i64 48, i1 false)
  %m6_5_fail = call i32 @check(i1 %m6_5_ok, ptr @name_139)
  %m6_5_total = add i32 %m6_4_total, %m6_5_fail
  call void @fill(i64 %seed)
  %m6_6_s = getelementptr i8, ptr @source, i64 64
  %m6_6_d = getelementptr i8, ptr @source, i64 81
  call void @move_intrinsic_sse2_48(ptr %m6_6_d, ptr %m6_6_s)
  %m6_6_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 81, i64 48, i1 false)
  %m6_6_fail = call i32 @check(i1 %m6_6_ok, ptr @name_140)
  %m6_6_total = add i32 %m6_5_total, %m6_6_fail
  call void @fill(i64 %seed)
  %m7_0_s = getelementptr i8, ptr @source, i64 64
  %m7_0_d = getelementptr i8, ptr @source, i64 47
  call void @move_intrinsic_sse2_64(ptr %m7_0_d, ptr %m7_0_s)
  %m7_0_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 47, i64 64, i1 false)
  %m7_0_fail = call i32 @check(i1 %m7_0_ok, ptr @name_141)
  %m7_0_total = add i32 %m6_6_total, %m7_0_fail
  call void @fill(i64 %seed)
  %m7_1_s = getelementptr i8, ptr @source, i64 64
  %m7_1_d = getelementptr i8, ptr @source, i64 60
  call void @move_intrinsic_sse2_64(ptr %m7_1_d, ptr %m7_1_s)
  %m7_1_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 60, i64 64, i1 false)
  %m7_1_fail = call i32 @check(i1 %m7_1_ok, ptr @name_142)
  %m7_1_total = add i32 %m7_0_total, %m7_1_fail
  call void @fill(i64 %seed)
  %m7_2_s = getelementptr i8, ptr @source, i64 64
  %m7_2_d = getelementptr i8, ptr @source, i64 63
  call void @move_intrinsic_sse2_64(ptr %m7_2_d, ptr %m7_2_s)
  %m7_2_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 63, i64 64, i1 false)
  %m7_2_fail = call i32 @check(i1 %m7_2_ok, ptr @name_143)
  %m7_2_total = add i32 %m7_1_total, %m7_2_fail
  call void @fill(i64 %seed)
  %m7_3_s = getelementptr i8, ptr @source, i64 64
  %m7_3_d = getelementptr i8, ptr @source, i64 64
  call void @move_intrinsic_sse2_64(ptr %m7_3_d, ptr %m7_3_s)
  %m7_3_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 64, i64 64, i1 false)
  %m7_3_fail = call i32 @check(i1 %m7_3_ok, ptr @name_144)
  %m7_3_total = add i32 %m7_2_total, %m7_3_fail
  call void @fill(i64 %seed)
  %m7_4_s = getelementptr i8, ptr @source, i64 64
  %m7_4_d = getelementptr i8, ptr @source, i64 65
  call void @move_intrinsic_sse2_64(ptr %m7_4_d, ptr %m7_4_s)
  %m7_4_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 65, i64 64, i1 false)
  %m7_4_fail = call i32 @check(i1 %m7_4_ok, ptr @name_145)
  %m7_4_total = add i32 %m7_3_total, %m7_4_fail
  call void @fill(i64 %seed)
  %m7_5_s = getelementptr i8, ptr @source, i64 64
  %m7_5_d = getelementptr i8, ptr @source, i64 68
  call void @move_intrinsic_sse2_64(ptr %m7_5_d, ptr %m7_5_s)
  %m7_5_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 68, i64 64, i1 false)
  %m7_5_fail = call i32 @check(i1 %m7_5_ok, ptr @name_146)
  %m7_5_total = add i32 %m7_4_total, %m7_5_fail
  call void @fill(i64 %seed)
  %m7_6_s = getelementptr i8, ptr @source, i64 64
  %m7_6_d = getelementptr i8, ptr @source, i64 81
  call void @move_intrinsic_sse2_64(ptr %m7_6_d, ptr %m7_6_s)
  %m7_6_ok = call i1 @check_buffer(ptr @source, i64 %seed, i64 64, i64 81, i64 64, i1 false)
  %m7_6_fail = call i32 @check(i1 %m7_6_ok, ptr @name_147)
  %m7_6_total = add i32 %m7_5_total, %m7_6_fail
  ret i32 %m7_6_total
}
define i32 @main() {
  br label %loop
loop:
  %i = phi i64 [ 0, %0 ], [ %next, %loop ]
  %failures = phi i32 [ 0, %0 ], [ %total, %loop ]
  %seed = lshr i64 %i, 4
  %phase = and i64 %i, 15
  %offset = mul i64 %phase, 4
  %r = call i32 @run_case(i64 %seed, i64 %offset)
  %total = add i32 %failures, %r
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 128
  br i1 %more, label %loop, label %exit
exit:
  ret i32 %total
}


attributes #0 = { "target-features"="+avx2" "min-legal-vector-width"="0" }
attributes #1 = { "target-features"="+sse2,-avx,-avx2" }
attributes #2 = { "target-features"="+avx,-avx2" }
attributes #3 = { "target-features"="-sse,-sse2,-avx,-avx2" }
attributes #4 = { "target-features"="+avx2,+slow-unaligned-mem-32" }
attributes #5 = { "target-features"="+avx2,+slow-unaligned-mem-16" }

