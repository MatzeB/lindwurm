; Exact fixed-vector oracle, calculated independently with integer bit formulas.
; High-bit inputs distinguish a real 32-bit rotate from a truncated wide shift.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@cases = private constant [16 x [14 x i64]] [
  [14 x i64] [i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 65535, i64 0],
  [14 x i64] [i64 1, i64 4294967295, i64 1, i64 2, i64 268435456, i64 286331155, i64 268435456, i64 268435456, i64 0, i64 0, i64 0, i64 2, i64 131071, i64 536870911],
  [14 x i64] [i64 2147483648, i64 1985229328, i64 4, i64 1, i64 134217728, i64 3100667920, i64 134217728, i64 576460752437641216, i64 0, i64 0, i64 134217728, i64 0, i64 65535, i64 124076833],
  [14 x i64] [i64 4294967295, i64 2147483647, i64 31, i64 4294967295, i64 4294967295, i64 2147483648, i64 4294967295, i64 1152921504606846975, i64 0, i64 0, i64 1, i64 2147483648, i64 4294967295, i64 4160749567],
  [14 x i64] [i64 305419896, i64 65536, i64 32, i64 610839792, i64 2166572391, i64 86706455, i64 2166572391, i64 81985529073321319, i64 0, i64 0, i64 0, i64 0, i64 1450770431, i64 2147487744],
  [14 x i64] [i64 34359738368, i64 65535, i64 40, i64 0, i64 0, i64 69904, i64 2147483648, i64 0, i64 8, i64 0, i64 0, i64 0, i64 65535, i64 4095],
  [14 x i64] [i64 4294967296, i64 2309737967, i64 63, i64 0, i64 0, i64 2713805057, i64 268435456, i64 0, i64 1, i64 0, i64 0, i64 0, i64 65535, i64 144358622],
  [14 x i64] [i64 -9223372036854775808, i64 1, i64 7, i64 0, i64 0, i64 32, i64 0, i64 0, i64 2147483648, i64 0, i64 0, i64 0, i64 65535, i64 0],
  [14 x i64] [i64 -1, i64 2155905152, i64 8, i64 4294967295, i64 4294967295, i64 2442236305, i64 4294967295, i64 1152921504606846975, i64 4294967295, i64 0, i64 4294967295, i64 4294967040, i64 4294967295, i64 4161275912],
  [14 x i64] [i64 -81985529216486896, i64 0, i64 16, i64 3970458656, i64 124076833, i64 185403137, i64 2271560481, i64 532905940050330401, i64 4275878552, i64 0, i64 3130553940, i64 839909376, i64 839974911, i64 0],
  [14 x i64] [i64 2147483647, i64 1, i64 28, i64 4294967294, i64 4160749567, i64 420548913, i64 4160749567, i64 576460752169205759, i64 0, i64 0, i64 7, i64 4026531840, i64 4294967295, i64 4026531840],
  [14 x i64] [i64 65536, i64 2147483648, i64 30, i64 131072, i64 4096, i64 2147614720, i64 4096, i64 17592186048512, i64 0, i64 0, i64 0, i64 0, i64 65535, i64 134217728],
  [14 x i64] [i64 65535, i64 4294967295, i64 33, i64 131070, i64 4026535935, i64 286326784, i64 4026535935, i64 17591917613055, i64 0, i64 0, i64 0, i64 0, i64 4294967295, i64 4294967295],
  [14 x i64] [i64 2309737967, i64 305419896, i64 60, i64 324508639, i64 4170890462, i64 1252820832, i64 4170890462, i64 620015564556516574, i64 0, i64 0, i64 0, i64 0, i64 3455057919, i64 4045620583],
  [14 x i64] [i64 4294967297, i64 0, i64 2, i64 2, i64 268435456, i64 2, i64 268435456, i64 268435456, i64 1, i64 0, i64 1073741824, i64 4, i64 131071, i64 268435456],
  [14 x i64] [i64 2155905152, i64 0, i64 15, i64 16843009, i64 134744072, i64 134744072, i64 134744072, i64 578721382704613384, i64 0, i64 0, i64 65793, i64 1077936128, i64 2155937791, i64 0]
]
@name_funnel = private constant [12 x i8] c"funnel_word\00"
@name_masked_test = private constant [12 x i8] c"masked_test\00"
@name_signed = private constant [22 x i8] c"masked_signed_compare\00"
@name_roundtrip = private constant [16 x i8] c"bytes_roundtrip\00"
@name_load = private constant [11 x i8] c"load_bytes\00"
@failures = internal global i32 0
@name_rotate_mask = private constant [12 x i8] c"rotate_mask\00"
@name_rotate_trunc = private constant [13 x i8] c"rotate_trunc\00"
@name_permutation = private constant [12 x i8] c"permutation\00"
@name_high_bits_matter = private constant [17 x i8] c"high_bits_matter\00"
@name_full_result = private constant [12 x i8] c"full_result\00"
@name_wide_count = private constant [11 x i8] c"wide_count\00"
@name_wide_left_count = private constant [16 x i8] c"wide_left_count\00"
@name_variable_count = private constant [15 x i8] c"variable_count\00"
@name_variable_left_count = private constant [20 x i8] c"variable_left_count\00"
@name_flagged = private constant [8 x i8] c"flagged\00"
@name_shared_left = private constant [12 x i8] c"shared_left\00"
@name_store = private constant [13 x i8] c"shared_store\00"
@name_volatile = private constant [14 x i8] c"volatile_word\00"
@name_atomic = private constant [12 x i8] c"atomic_word\00"

declare i64 @bytes_roundtrip(i64)
declare i64 @load_bytes(ptr)
declare i32 @puts(ptr)
declare i64 @rotate_mask(i32)
declare i32 @rotate_trunc(i32)
declare i64 @funnel_word(i32, i32)
declare i1 @masked_test(i64)
declare i1 @masked_signed_compare(i64)
declare i64 @permutation(i32, i32)
declare i32 @high_bits_matter(i64)
declare i64 @full_result(i32)
declare i64 @wide_count(i64)
declare i64 @wide_left_count(i64)
declare i64 @variable_count(i64, i64)
declare i64 @variable_left_count(i64, i64)
declare i64 @flagged(i32)
declare i64 @shared_left(i32, ptr)
declare i64 @volatile_word(ptr)
declare i64 @atomic_word(ptr)

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %fail
fail:
  %unused = call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
entry:
  %slot = alloca i64, align 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %input.ptr = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 0
  %input = load i64, ptr %input.ptr
  %other.ptr = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 1
  %other.wide = load i64, ptr %other.ptr
  %count.ptr = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 2
  %count = load i64, ptr %count.ptr
  %small = trunc i64 %input to i32
  %other = trunc i64 %other.wide to i32
  %r_rotate_mask = call i64 @rotate_mask(i32 %small)
  %p_rotate_mask = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 3
  %e_rotate_mask = load i64, ptr %p_rotate_mask
  %ok_rotate_mask = icmp eq i64 %r_rotate_mask, %e_rotate_mask
  call void @check(i1 %ok_rotate_mask, ptr @name_rotate_mask)
  %r_rotate_trunc = call i32 @rotate_trunc(i32 %small)
  %wide_rotate_trunc = zext i32 %r_rotate_trunc to i64
  %p_rotate_trunc = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 4
  %e_rotate_trunc = load i64, ptr %p_rotate_trunc
  %ok_rotate_trunc = icmp eq i64 %wide_rotate_trunc, %e_rotate_trunc
  call void @check(i1 %ok_rotate_trunc, ptr @name_rotate_trunc)
  %r_permutation = call i64 @permutation(i32 %small, i32 %other)
  %p_permutation = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 5
  %e_permutation = load i64, ptr %p_permutation
  %ok_permutation = icmp eq i64 %r_permutation, %e_permutation
  call void @check(i1 %ok_permutation, ptr @name_permutation)
  %r_high_bits_matter = call i32 @high_bits_matter(i64 %input)
  %wide_high_bits_matter = zext i32 %r_high_bits_matter to i64
  %p_high_bits_matter = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 6
  %e_high_bits_matter = load i64, ptr %p_high_bits_matter
  %ok_high_bits_matter = icmp eq i64 %wide_high_bits_matter, %e_high_bits_matter
  call void @check(i1 %ok_high_bits_matter, ptr @name_high_bits_matter)
  %r_full_result = call i64 @full_result(i32 %small)
  %p_full_result = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 7
  %e_full_result = load i64, ptr %p_full_result
  %ok_full_result = icmp eq i64 %r_full_result, %e_full_result
  call void @check(i1 %ok_full_result, ptr @name_full_result)
  %r_wide_count = call i64 @wide_count(i64 %input)
  %p_wide_count = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 8
  %e_wide_count = load i64, ptr %p_wide_count
  %ok_wide_count = icmp eq i64 %r_wide_count, %e_wide_count
  call void @check(i1 %ok_wide_count, ptr @name_wide_count)
  %r_wide_left_count = call i64 @wide_left_count(i64 %input)
  %p_wide_left_count = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 9
  %e_wide_left_count = load i64, ptr %p_wide_left_count
  %ok_wide_left_count = icmp eq i64 %r_wide_left_count, %e_wide_left_count
  call void @check(i1 %ok_wide_left_count, ptr @name_wide_left_count)
  %r_variable_count = call i64 @variable_count(i64 %input, i64 %count)
  %p_variable_count = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 10
  %e_variable_count = load i64, ptr %p_variable_count
  %ok_variable_count = icmp eq i64 %r_variable_count, %e_variable_count
  call void @check(i1 %ok_variable_count, ptr @name_variable_count)
  %r_variable_left_count = call i64 @variable_left_count(i64 %input, i64 %count)
  %p_variable_left_count = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 11
  %e_variable_left_count = load i64, ptr %p_variable_left_count
  %ok_variable_left_count = icmp eq i64 %r_variable_left_count, %e_variable_left_count
  call void @check(i1 %ok_variable_left_count, ptr @name_variable_left_count)
  %r_flagged = call i64 @flagged(i32 %small)
  %p_flagged = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 12
  %e_flagged = load i64, ptr %p_flagged
  %ok_flagged = icmp eq i64 %r_flagged, %e_flagged
  call void @check(i1 %ok_flagged, ptr @name_flagged)
  %roundtrip = call i64 @bytes_roundtrip(i64 %input)
  %ok_roundtrip = icmp eq i64 %roundtrip, %input
  call void @check(i1 %ok_roundtrip, ptr @name_roundtrip)
  %loaded = call i64 @load_bytes(ptr %input.ptr)
  %ok_loaded = icmp eq i64 %loaded, %input
  call void @check(i1 %ok_loaded, ptr @name_load)
  %funnel = call i64 @funnel_word(i32 %small, i32 %other)
  %masked = call i1 @masked_test(i64 %input)
  %bit = and i32 %small, 128
  %expected_masked = icmp ne i32 %bit, 0
  %ok_masked = icmp eq i1 %masked, %expected_masked
  call void @check(i1 %ok_masked, ptr @name_masked_test)
  %signed = call i1 @masked_signed_compare(i64 %input)
  %expected_signed = icmp slt i32 %small, 0
  %ok_signed = icmp eq i1 %signed, %expected_signed
  call void @check(i1 %ok_signed, ptr @name_signed)
  %funnel.ptr = getelementptr [16 x [14 x i64]], ptr @cases, i64 0, i64 %i, i64 13
  %funnel.expected = load i64, ptr %funnel.ptr
  %ok_funnel = icmp eq i64 %funnel, %funnel.expected
  call void @check(i1 %ok_funnel, ptr @name_funnel)
  %shared = call i64 @shared_left(i32 %small, ptr %slot)
  %ok_shared = icmp eq i64 %shared, %e_rotate_trunc
  call void @check(i1 %ok_shared, ptr @name_shared_left)
  %stored = load i64, ptr %slot
  %small.wide = zext i32 %small to i64
  %volatile = call i64 @volatile_word(ptr %input.ptr)
  %ok_volatile = icmp eq i64 %volatile, %small.wide
  call void @check(i1 %ok_volatile, ptr @name_volatile)
  %atomic = call i64 @atomic_word(ptr %input.ptr)
  %ok_atomic = icmp eq i64 %atomic, %small.wide
  call void @check(i1 %ok_atomic, ptr @name_atomic)
  %expected.store = mul i64 %small.wide, 268435456
  %ok_store = icmp eq i64 %stored, %expected.store
  call void @check(i1 %ok_store, ptr @name_store)
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 16
  br i1 %more, label %loop, label %done
done:
  %failed = load i32, ptr @failures
  ret i32 %failed
}
