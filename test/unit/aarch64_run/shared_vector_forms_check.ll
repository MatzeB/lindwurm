target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of shared_vector_forms.ll and its llc copy (`ref_`)
; on 16-byte operands from a sequence with extremes, and reports each
; function whose stored results differ.

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare void @scmp_v8i8(ptr, ptr, ptr)
declare void @ref_scmp_v8i8(ptr, ptr, ptr)
declare void @ucmp_v8i8(ptr, ptr, ptr)
declare void @ref_ucmp_v8i8(ptr, ptr, ptr)
declare void @splice_left_v8i8(ptr, ptr, ptr)
declare void @ref_splice_left_v8i8(ptr, ptr, ptr)
declare void @splice_right_v8i8(ptr, ptr, ptr)
declare void @ref_splice_right_v8i8(ptr, ptr, ptr)
declare void @last_active_v8i8(ptr, ptr, ptr)
declare void @ref_last_active_v8i8(ptr, ptr, ptr)
declare void @sadd_v8i8(ptr, ptr, ptr)
declare void @ref_sadd_v8i8(ptr, ptr, ptr)
declare void @uadd_v8i8(ptr, ptr, ptr)
declare void @ref_uadd_v8i8(ptr, ptr, ptr)
declare void @ssub_v8i8(ptr, ptr, ptr)
declare void @ref_ssub_v8i8(ptr, ptr, ptr)
declare void @usub_v8i8(ptr, ptr, ptr)
declare void @ref_usub_v8i8(ptr, ptr, ptr)
declare void @smul_v8i8(ptr, ptr, ptr)
declare void @ref_smul_v8i8(ptr, ptr, ptr)
declare void @umul_v8i8(ptr, ptr, ptr)
declare void @ref_umul_v8i8(ptr, ptr, ptr)
declare void @scmp_v4i16(ptr, ptr, ptr)
declare void @ref_scmp_v4i16(ptr, ptr, ptr)
declare void @ucmp_v4i16(ptr, ptr, ptr)
declare void @ref_ucmp_v4i16(ptr, ptr, ptr)
declare void @splice_left_v4i16(ptr, ptr, ptr)
declare void @ref_splice_left_v4i16(ptr, ptr, ptr)
declare void @splice_right_v4i16(ptr, ptr, ptr)
declare void @ref_splice_right_v4i16(ptr, ptr, ptr)
declare void @last_active_v4i16(ptr, ptr, ptr)
declare void @ref_last_active_v4i16(ptr, ptr, ptr)
declare void @sadd_v4i16(ptr, ptr, ptr)
declare void @ref_sadd_v4i16(ptr, ptr, ptr)
declare void @uadd_v4i16(ptr, ptr, ptr)
declare void @ref_uadd_v4i16(ptr, ptr, ptr)
declare void @ssub_v4i16(ptr, ptr, ptr)
declare void @ref_ssub_v4i16(ptr, ptr, ptr)
declare void @usub_v4i16(ptr, ptr, ptr)
declare void @ref_usub_v4i16(ptr, ptr, ptr)
declare void @smul_v4i16(ptr, ptr, ptr)
declare void @ref_smul_v4i16(ptr, ptr, ptr)
declare void @umul_v4i16(ptr, ptr, ptr)
declare void @ref_umul_v4i16(ptr, ptr, ptr)
declare void @scmp_v4i32(ptr, ptr, ptr)
declare void @ref_scmp_v4i32(ptr, ptr, ptr)
declare void @ucmp_v4i32(ptr, ptr, ptr)
declare void @ref_ucmp_v4i32(ptr, ptr, ptr)
declare void @splice_left_v4i32(ptr, ptr, ptr)
declare void @ref_splice_left_v4i32(ptr, ptr, ptr)
declare void @splice_right_v4i32(ptr, ptr, ptr)
declare void @ref_splice_right_v4i32(ptr, ptr, ptr)
declare void @last_active_v4i32(ptr, ptr, ptr)
declare void @ref_last_active_v4i32(ptr, ptr, ptr)
declare void @sadd_v4i32(ptr, ptr, ptr)
declare void @ref_sadd_v4i32(ptr, ptr, ptr)
declare void @uadd_v4i32(ptr, ptr, ptr)
declare void @ref_uadd_v4i32(ptr, ptr, ptr)
declare void @ssub_v4i32(ptr, ptr, ptr)
declare void @ref_ssub_v4i32(ptr, ptr, ptr)
declare void @usub_v4i32(ptr, ptr, ptr)
declare void @ref_usub_v4i32(ptr, ptr, ptr)
declare void @smul_v4i32(ptr, ptr, ptr)
declare void @ref_smul_v4i32(ptr, ptr, ptr)
declare void @umul_v4i32(ptr, ptr, ptr)
declare void @ref_umul_v4i32(ptr, ptr, ptr)
declare void @scmp_v1i64(ptr, ptr, ptr)
declare void @ref_scmp_v1i64(ptr, ptr, ptr)
declare void @ucmp_v1i64(ptr, ptr, ptr)
declare void @ref_ucmp_v1i64(ptr, ptr, ptr)
declare void @last_active_v1i64(ptr, ptr, ptr)
declare void @ref_last_active_v1i64(ptr, ptr, ptr)
declare void @sadd_v1i64(ptr, ptr, ptr)
declare void @ref_sadd_v1i64(ptr, ptr, ptr)
declare void @uadd_v1i64(ptr, ptr, ptr)
declare void @ref_uadd_v1i64(ptr, ptr, ptr)
declare void @ssub_v1i64(ptr, ptr, ptr)
declare void @ref_ssub_v1i64(ptr, ptr, ptr)
declare void @usub_v1i64(ptr, ptr, ptr)
declare void @ref_usub_v1i64(ptr, ptr, ptr)
declare void @scmp_v2i64(ptr, ptr, ptr)
declare void @ref_scmp_v2i64(ptr, ptr, ptr)
declare void @ucmp_v2i64(ptr, ptr, ptr)
declare void @ref_ucmp_v2i64(ptr, ptr, ptr)
declare void @splice_left_v2i64(ptr, ptr, ptr)
declare void @ref_splice_left_v2i64(ptr, ptr, ptr)
declare void @splice_right_v2i64(ptr, ptr, ptr)
declare void @ref_splice_right_v2i64(ptr, ptr, ptr)
declare void @last_active_v2i64(ptr, ptr, ptr)
declare void @ref_last_active_v2i64(ptr, ptr, ptr)
declare void @sadd_v2i64(ptr, ptr, ptr)
declare void @ref_sadd_v2i64(ptr, ptr, ptr)
declare void @uadd_v2i64(ptr, ptr, ptr)
declare void @ref_uadd_v2i64(ptr, ptr, ptr)
declare void @ssub_v2i64(ptr, ptr, ptr)
declare void @ref_ssub_v2i64(ptr, ptr, ptr)
declare void @usub_v2i64(ptr, ptr, ptr)
declare void @ref_usub_v2i64(ptr, ptr, ptr)
@n_scmp_v8i8 = private constant [10 x i8] c"scmp_v8i8\00"
@n_ucmp_v8i8 = private constant [10 x i8] c"ucmp_v8i8\00"
@n_splice_left_v8i8 = private constant [17 x i8] c"splice_left_v8i8\00"
@n_splice_right_v8i8 = private constant [18 x i8] c"splice_right_v8i8\00"
@n_last_active_v8i8 = private constant [17 x i8] c"last_active_v8i8\00"
@n_sadd_v8i8 = private constant [10 x i8] c"sadd_v8i8\00"
@n_uadd_v8i8 = private constant [10 x i8] c"uadd_v8i8\00"
@n_ssub_v8i8 = private constant [10 x i8] c"ssub_v8i8\00"
@n_usub_v8i8 = private constant [10 x i8] c"usub_v8i8\00"
@n_smul_v8i8 = private constant [10 x i8] c"smul_v8i8\00"
@n_umul_v8i8 = private constant [10 x i8] c"umul_v8i8\00"
@n_scmp_v4i16 = private constant [11 x i8] c"scmp_v4i16\00"
@n_ucmp_v4i16 = private constant [11 x i8] c"ucmp_v4i16\00"
@n_splice_left_v4i16 = private constant [18 x i8] c"splice_left_v4i16\00"
@n_splice_right_v4i16 = private constant [19 x i8] c"splice_right_v4i16\00"
@n_last_active_v4i16 = private constant [18 x i8] c"last_active_v4i16\00"
@n_sadd_v4i16 = private constant [11 x i8] c"sadd_v4i16\00"
@n_uadd_v4i16 = private constant [11 x i8] c"uadd_v4i16\00"
@n_ssub_v4i16 = private constant [11 x i8] c"ssub_v4i16\00"
@n_usub_v4i16 = private constant [11 x i8] c"usub_v4i16\00"
@n_smul_v4i16 = private constant [11 x i8] c"smul_v4i16\00"
@n_umul_v4i16 = private constant [11 x i8] c"umul_v4i16\00"
@n_scmp_v4i32 = private constant [11 x i8] c"scmp_v4i32\00"
@n_ucmp_v4i32 = private constant [11 x i8] c"ucmp_v4i32\00"
@n_splice_left_v4i32 = private constant [18 x i8] c"splice_left_v4i32\00"
@n_splice_right_v4i32 = private constant [19 x i8] c"splice_right_v4i32\00"
@n_last_active_v4i32 = private constant [18 x i8] c"last_active_v4i32\00"
@n_sadd_v4i32 = private constant [11 x i8] c"sadd_v4i32\00"
@n_uadd_v4i32 = private constant [11 x i8] c"uadd_v4i32\00"
@n_ssub_v4i32 = private constant [11 x i8] c"ssub_v4i32\00"
@n_usub_v4i32 = private constant [11 x i8] c"usub_v4i32\00"
@n_smul_v4i32 = private constant [11 x i8] c"smul_v4i32\00"
@n_umul_v4i32 = private constant [11 x i8] c"umul_v4i32\00"
@n_scmp_v1i64 = private constant [11 x i8] c"scmp_v1i64\00"
@n_ucmp_v1i64 = private constant [11 x i8] c"ucmp_v1i64\00"
@n_last_active_v1i64 = private constant [18 x i8] c"last_active_v1i64\00"
@n_sadd_v1i64 = private constant [11 x i8] c"sadd_v1i64\00"
@n_uadd_v1i64 = private constant [11 x i8] c"uadd_v1i64\00"
@n_ssub_v1i64 = private constant [11 x i8] c"ssub_v1i64\00"
@n_usub_v1i64 = private constant [11 x i8] c"usub_v1i64\00"
@n_scmp_v2i64 = private constant [11 x i8] c"scmp_v2i64\00"
@n_ucmp_v2i64 = private constant [11 x i8] c"ucmp_v2i64\00"
@n_splice_left_v2i64 = private constant [18 x i8] c"splice_left_v2i64\00"
@n_splice_right_v2i64 = private constant [19 x i8] c"splice_right_v2i64\00"
@n_last_active_v2i64 = private constant [18 x i8] c"last_active_v2i64\00"
@n_sadd_v2i64 = private constant [11 x i8] c"sadd_v2i64\00"
@n_uadd_v2i64 = private constant [11 x i8] c"uadd_v2i64\00"
@n_ssub_v2i64 = private constant [11 x i8] c"ssub_v2i64\00"
@n_usub_v2i64 = private constant [11 x i8] c"usub_v2i64\00"

define internal i32 @check(ptr %ours, ptr %theirs, i64 %bytes, ptr %name) {
  %d = call i32 @memcmp(ptr %ours, ptr %theirs, i64 %bytes)
  %same = icmp eq i32 %d, 0
  br i1 %same, label %ok, label %bad
ok:
  ret i32 0
bad:
  %p = call i32 @puts(ptr %name)
  ret i32 1
}

@extremes = private constant [4 x i64] [i64 -9223372036854775808, i64 9223372036854775807, i64 -1, i64 0]

; Two words of a linear congruential sequence, one of them sometimes an
; extreme, and the same for the second operand with another stream.
define internal void @fill(ptr %a, i64 %seed) {
  %x0 = mul i64 %seed, 6364136223846793005
  %w0 = add i64 %x0, 1442695040888963407
  %x1 = mul i64 %w0, 6364136223846793005
  %w1 = add i64 %x1, 1442695040888963407
  %e = and i64 %seed, 3
  %pe = getelementptr [4 x i64], ptr @extremes, i64 0, i64 %e
  %ext = load i64, ptr %pe
  %k = lshr i64 %seed, 2
  %pick = and i64 %k, 3
  %first = icmp eq i64 %pick, 0
  %second = icmp eq i64 %pick, 1
  %v0 = select i1 %first, i64 %ext, i64 %w0
  %v1 = select i1 %second, i64 %ext, i64 %w1
  store i64 %v0, ptr %a, align 8
  %p1 = getelementptr i64, ptr %a, i64 1
  store i64 %v1, ptr %p1, align 8
  ret void
}

define i32 @main() {
entry:
  %a = alloca [2 x i64], align 16
  %b = alloca [2 x i64], align 16
  %ours = alloca [4 x i64], align 16
  %theirs = alloca [4 x i64], align 16
  br label %loop
loop:
  %round = phi i64 [ 0, %entry ], [ %round.next, %loop ]
  %fails = phi i32 [ 0, %entry ], [ %f.last, %loop ]
  call void @fill(ptr %a, i64 %round)
  %sb = xor i64 %round, 12345
  call void @fill(ptr %b, i64 %sb)
  call void @scmp_v8i8(ptr %a, ptr %b, ptr %ours)
  call void @ref_scmp_v8i8(ptr %a, ptr %b, ptr %theirs)
  %c0 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_scmp_v8i8)
  %f0 = add i32 %fails, %c0
  call void @ucmp_v8i8(ptr %a, ptr %b, ptr %ours)
  call void @ref_ucmp_v8i8(ptr %a, ptr %b, ptr %theirs)
  %c1 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_ucmp_v8i8)
  %f1 = add i32 %f0, %c1
  call void @splice_left_v8i8(ptr %a, ptr %b, ptr %ours)
  call void @ref_splice_left_v8i8(ptr %a, ptr %b, ptr %theirs)
  %c2 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_splice_left_v8i8)
  %f2 = add i32 %f1, %c2
  call void @splice_right_v8i8(ptr %a, ptr %b, ptr %ours)
  call void @ref_splice_right_v8i8(ptr %a, ptr %b, ptr %theirs)
  %c3 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_splice_right_v8i8)
  %f3 = add i32 %f2, %c3
  call void @last_active_v8i8(ptr %a, ptr %b, ptr %ours)
  call void @ref_last_active_v8i8(ptr %a, ptr %b, ptr %theirs)
  %c4 = call i32 @check(ptr %ours, ptr %theirs, i64 1, ptr @n_last_active_v8i8)
  %f4 = add i32 %f3, %c4
  call void @sadd_v8i8(ptr %a, ptr %b, ptr %ours)
  call void @ref_sadd_v8i8(ptr %a, ptr %b, ptr %theirs)
  %c5 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_sadd_v8i8)
  %f5 = add i32 %f4, %c5
  call void @uadd_v8i8(ptr %a, ptr %b, ptr %ours)
  call void @ref_uadd_v8i8(ptr %a, ptr %b, ptr %theirs)
  %c6 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_uadd_v8i8)
  %f6 = add i32 %f5, %c6
  call void @ssub_v8i8(ptr %a, ptr %b, ptr %ours)
  call void @ref_ssub_v8i8(ptr %a, ptr %b, ptr %theirs)
  %c7 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_ssub_v8i8)
  %f7 = add i32 %f6, %c7
  call void @usub_v8i8(ptr %a, ptr %b, ptr %ours)
  call void @ref_usub_v8i8(ptr %a, ptr %b, ptr %theirs)
  %c8 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_usub_v8i8)
  %f8 = add i32 %f7, %c8
  call void @smul_v8i8(ptr %a, ptr %b, ptr %ours)
  call void @ref_smul_v8i8(ptr %a, ptr %b, ptr %theirs)
  %c9 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_smul_v8i8)
  %f9 = add i32 %f8, %c9
  call void @umul_v8i8(ptr %a, ptr %b, ptr %ours)
  call void @ref_umul_v8i8(ptr %a, ptr %b, ptr %theirs)
  %c10 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_umul_v8i8)
  %f10 = add i32 %f9, %c10
  call void @scmp_v4i16(ptr %a, ptr %b, ptr %ours)
  call void @ref_scmp_v4i16(ptr %a, ptr %b, ptr %theirs)
  %c11 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_scmp_v4i16)
  %f11 = add i32 %f10, %c11
  call void @ucmp_v4i16(ptr %a, ptr %b, ptr %ours)
  call void @ref_ucmp_v4i16(ptr %a, ptr %b, ptr %theirs)
  %c12 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_ucmp_v4i16)
  %f12 = add i32 %f11, %c12
  call void @splice_left_v4i16(ptr %a, ptr %b, ptr %ours)
  call void @ref_splice_left_v4i16(ptr %a, ptr %b, ptr %theirs)
  %c13 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_splice_left_v4i16)
  %f13 = add i32 %f12, %c13
  call void @splice_right_v4i16(ptr %a, ptr %b, ptr %ours)
  call void @ref_splice_right_v4i16(ptr %a, ptr %b, ptr %theirs)
  %c14 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_splice_right_v4i16)
  %f14 = add i32 %f13, %c14
  call void @last_active_v4i16(ptr %a, ptr %b, ptr %ours)
  call void @ref_last_active_v4i16(ptr %a, ptr %b, ptr %theirs)
  %c15 = call i32 @check(ptr %ours, ptr %theirs, i64 2, ptr @n_last_active_v4i16)
  %f15 = add i32 %f14, %c15
  call void @sadd_v4i16(ptr %a, ptr %b, ptr %ours)
  call void @ref_sadd_v4i16(ptr %a, ptr %b, ptr %theirs)
  %c16 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_sadd_v4i16)
  %f16 = add i32 %f15, %c16
  call void @uadd_v4i16(ptr %a, ptr %b, ptr %ours)
  call void @ref_uadd_v4i16(ptr %a, ptr %b, ptr %theirs)
  %c17 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_uadd_v4i16)
  %f17 = add i32 %f16, %c17
  call void @ssub_v4i16(ptr %a, ptr %b, ptr %ours)
  call void @ref_ssub_v4i16(ptr %a, ptr %b, ptr %theirs)
  %c18 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_ssub_v4i16)
  %f18 = add i32 %f17, %c18
  call void @usub_v4i16(ptr %a, ptr %b, ptr %ours)
  call void @ref_usub_v4i16(ptr %a, ptr %b, ptr %theirs)
  %c19 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_usub_v4i16)
  %f19 = add i32 %f18, %c19
  call void @smul_v4i16(ptr %a, ptr %b, ptr %ours)
  call void @ref_smul_v4i16(ptr %a, ptr %b, ptr %theirs)
  %c20 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_smul_v4i16)
  %f20 = add i32 %f19, %c20
  call void @umul_v4i16(ptr %a, ptr %b, ptr %ours)
  call void @ref_umul_v4i16(ptr %a, ptr %b, ptr %theirs)
  %c21 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_umul_v4i16)
  %f21 = add i32 %f20, %c21
  call void @scmp_v4i32(ptr %a, ptr %b, ptr %ours)
  call void @ref_scmp_v4i32(ptr %a, ptr %b, ptr %theirs)
  %c22 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_scmp_v4i32)
  %f22 = add i32 %f21, %c22
  call void @ucmp_v4i32(ptr %a, ptr %b, ptr %ours)
  call void @ref_ucmp_v4i32(ptr %a, ptr %b, ptr %theirs)
  %c23 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_ucmp_v4i32)
  %f23 = add i32 %f22, %c23
  call void @splice_left_v4i32(ptr %a, ptr %b, ptr %ours)
  call void @ref_splice_left_v4i32(ptr %a, ptr %b, ptr %theirs)
  %c24 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_splice_left_v4i32)
  %f24 = add i32 %f23, %c24
  call void @splice_right_v4i32(ptr %a, ptr %b, ptr %ours)
  call void @ref_splice_right_v4i32(ptr %a, ptr %b, ptr %theirs)
  %c25 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_splice_right_v4i32)
  %f25 = add i32 %f24, %c25
  call void @last_active_v4i32(ptr %a, ptr %b, ptr %ours)
  call void @ref_last_active_v4i32(ptr %a, ptr %b, ptr %theirs)
  %c26 = call i32 @check(ptr %ours, ptr %theirs, i64 4, ptr @n_last_active_v4i32)
  %f26 = add i32 %f25, %c26
  call void @sadd_v4i32(ptr %a, ptr %b, ptr %ours)
  call void @ref_sadd_v4i32(ptr %a, ptr %b, ptr %theirs)
  %c27 = call i32 @check(ptr %ours, ptr %theirs, i64 32, ptr @n_sadd_v4i32)
  %f27 = add i32 %f26, %c27
  call void @uadd_v4i32(ptr %a, ptr %b, ptr %ours)
  call void @ref_uadd_v4i32(ptr %a, ptr %b, ptr %theirs)
  %c28 = call i32 @check(ptr %ours, ptr %theirs, i64 32, ptr @n_uadd_v4i32)
  %f28 = add i32 %f27, %c28
  call void @ssub_v4i32(ptr %a, ptr %b, ptr %ours)
  call void @ref_ssub_v4i32(ptr %a, ptr %b, ptr %theirs)
  %c29 = call i32 @check(ptr %ours, ptr %theirs, i64 32, ptr @n_ssub_v4i32)
  %f29 = add i32 %f28, %c29
  call void @usub_v4i32(ptr %a, ptr %b, ptr %ours)
  call void @ref_usub_v4i32(ptr %a, ptr %b, ptr %theirs)
  %c30 = call i32 @check(ptr %ours, ptr %theirs, i64 32, ptr @n_usub_v4i32)
  %f30 = add i32 %f29, %c30
  call void @smul_v4i32(ptr %a, ptr %b, ptr %ours)
  call void @ref_smul_v4i32(ptr %a, ptr %b, ptr %theirs)
  %c31 = call i32 @check(ptr %ours, ptr %theirs, i64 32, ptr @n_smul_v4i32)
  %f31 = add i32 %f30, %c31
  call void @umul_v4i32(ptr %a, ptr %b, ptr %ours)
  call void @ref_umul_v4i32(ptr %a, ptr %b, ptr %theirs)
  %c32 = call i32 @check(ptr %ours, ptr %theirs, i64 32, ptr @n_umul_v4i32)
  %f32 = add i32 %f31, %c32
  call void @scmp_v1i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_scmp_v1i64(ptr %a, ptr %b, ptr %theirs)
  %c33 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_scmp_v1i64)
  %f33 = add i32 %f32, %c33
  call void @ucmp_v1i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_ucmp_v1i64(ptr %a, ptr %b, ptr %theirs)
  %c34 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_ucmp_v1i64)
  %f34 = add i32 %f33, %c34
  call void @last_active_v1i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_last_active_v1i64(ptr %a, ptr %b, ptr %theirs)
  %c35 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_last_active_v1i64)
  %f35 = add i32 %f34, %c35
  call void @sadd_v1i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_sadd_v1i64(ptr %a, ptr %b, ptr %theirs)
  %c36 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_sadd_v1i64)
  %f36 = add i32 %f35, %c36
  call void @uadd_v1i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_uadd_v1i64(ptr %a, ptr %b, ptr %theirs)
  %c37 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_uadd_v1i64)
  %f37 = add i32 %f36, %c37
  call void @ssub_v1i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_ssub_v1i64(ptr %a, ptr %b, ptr %theirs)
  %c38 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_ssub_v1i64)
  %f38 = add i32 %f37, %c38
  call void @usub_v1i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_usub_v1i64(ptr %a, ptr %b, ptr %theirs)
  %c39 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_usub_v1i64)
  %f39 = add i32 %f38, %c39
  call void @scmp_v2i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_scmp_v2i64(ptr %a, ptr %b, ptr %theirs)
  %c40 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_scmp_v2i64)
  %f40 = add i32 %f39, %c40
  call void @ucmp_v2i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_ucmp_v2i64(ptr %a, ptr %b, ptr %theirs)
  %c41 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_ucmp_v2i64)
  %f41 = add i32 %f40, %c41
  call void @splice_left_v2i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_splice_left_v2i64(ptr %a, ptr %b, ptr %theirs)
  %c42 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_splice_left_v2i64)
  %f42 = add i32 %f41, %c42
  call void @splice_right_v2i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_splice_right_v2i64(ptr %a, ptr %b, ptr %theirs)
  %c43 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_splice_right_v2i64)
  %f43 = add i32 %f42, %c43
  call void @last_active_v2i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_last_active_v2i64(ptr %a, ptr %b, ptr %theirs)
  %c44 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_last_active_v2i64)
  %f44 = add i32 %f43, %c44
  call void @sadd_v2i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_sadd_v2i64(ptr %a, ptr %b, ptr %theirs)
  %c45 = call i32 @check(ptr %ours, ptr %theirs, i64 32, ptr @n_sadd_v2i64)
  %f45 = add i32 %f44, %c45
  call void @uadd_v2i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_uadd_v2i64(ptr %a, ptr %b, ptr %theirs)
  %c46 = call i32 @check(ptr %ours, ptr %theirs, i64 32, ptr @n_uadd_v2i64)
  %f46 = add i32 %f45, %c46
  call void @ssub_v2i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_ssub_v2i64(ptr %a, ptr %b, ptr %theirs)
  %c47 = call i32 @check(ptr %ours, ptr %theirs, i64 32, ptr @n_ssub_v2i64)
  %f47 = add i32 %f46, %c47
  call void @usub_v2i64(ptr %a, ptr %b, ptr %ours)
  call void @ref_usub_v2i64(ptr %a, ptr %b, ptr %theirs)
  %c48 = call i32 @check(ptr %ours, ptr %theirs, i64 32, ptr @n_usub_v2i64)
  %f48 = add i32 %f47, %c48
  %f.last = add i32 %f48, 0
  %round.next = add i64 %round, 1
  %done = icmp eq i64 %round.next, 1000
  br i1 %done, label %exit, label %loop
exit:
  %capped = call i32 @llvm.umin.i32(i32 %f.last, i32 100)
  ret i32 %capped
}

declare i32 @llvm.umin.i32(i32, i32)
