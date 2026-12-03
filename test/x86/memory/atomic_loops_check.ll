; Execution checker for atomic_loops.ll, on one thread: for every pair
; of interesting values, what each read-modify-write returns and leaves
; in memory, computed beforehand from the LangRef definitions; a NaN
; result may be any NaN and fmax/fmin of equal operands either one.
; A failed function prints its name; main returns the failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

; Whether %got is %expected or %other, or a NaN where %expected is one.
define internal i1 @same_float_i32(i32 %got, i32 %expected, i32 %other) {
  %e = bitcast i32 %expected to float
  %g = bitcast i32 %got to float
  %e_nan = fcmp uno float %e, %e
  %g_nan = fcmp uno float %g, %g
  %first = icmp eq i32 %got, %expected
  %second = icmp eq i32 %got, %other
  %equal = or i1 %first, %second
  %result = select i1 %e_nan, i1 %g_nan, i1 %equal
  ret i1 %result
}
; Whether %got is %expected or %other, or a NaN where %expected is one.
define internal i1 @same_float_i64(i64 %got, i64 %expected, i64 %other) {
  %e = bitcast i64 %expected to double
  %g = bitcast i64 %got to double
  %e_nan = fcmp uno double %e, %e
  %g_nan = fcmp uno double %g, %g
  %first = icmp eq i64 %got, %expected
  %second = icmp eq i64 %got, %other
  %equal = or i1 %first, %second
  %result = select i1 %e_nan, i1 %g_nan, i1 %equal
  ret i1 %result
}
@cell_i8 = internal global i8 0
@cell_i16 = internal global i16 0
@cell_i32 = internal global i32 0
@cell_i64 = internal global i64 0
@values_i8 = internal constant [7 x i8] [i8 0, i8 1, i8 2, i8 127, i8 -128, i8 -1, i8 90]

; Stores every one of the 7 values at %values in @cell_i8, applies %f
; with every one of them and compares the result and what the cell holds.
define internal void @run_i8(ptr %f, ptr %values, ptr %expected, ptr %name) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i_next, %outer_end ]
  %ok_outer = phi i1 [ true, %entry ], [ %ok_inner_end, %outer_end ]
  %a_slot = getelementptr i8, ptr %values, i64 %i
  %a = load i8, ptr %a_slot
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j_next, %inner ]
  %ok = phi i1 [ %ok_outer, %outer ], [ %ok_next, %inner ]
  %b_slot = getelementptr i8, ptr %values, i64 %j
  %b = load i8, ptr %b_slot
  store i8 %a, ptr @cell_i8
  %r = call i8 %f(ptr @cell_i8, i8 %b)
  %now = load i8, ptr @cell_i8
  %row = mul i64 %i, 7
  %k = add i64 %row, %j
  %e_slot = getelementptr i8, ptr %expected, i64 %k
  %e = load i8, ptr %e_slot
  %old_ok = icmp eq i8 %r, %a
  %new_ok = icmp eq i8 %now, %e
  %both = and i1 %old_ok, %new_ok
  %ok_next = and i1 %ok, %both
  %j_next = add i64 %j, 1
  %inner_done = icmp eq i64 %j_next, 7
  br i1 %inner_done, label %outer_end, label %inner
outer_end:
  %ok_inner_end = phi i1 [ %ok_next, %inner ]
  %i_next = add i64 %i, 1
  %outer_done = icmp eq i64 %i_next, 7
  br i1 %outer_done, label %done, label %outer
done:
  call void @check(i1 %ok_inner_end, ptr %name)
  ret void
}
declare i8 @and_i8(ptr, i8)
@and_i8_expected = internal constant [49 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 1, i8 0, i8 1, i8 0, i8 0, i8 0, i8 2, i8 2, i8 0, i8 2, i8 2, i8 0, i8 1, i8 2, i8 127, i8 0, i8 127, i8 90, i8 0, i8 0, i8 0, i8 0, i8 -128, i8 -128, i8 0, i8 0, i8 1, i8 2, i8 127, i8 -128, i8 -1, i8 90, i8 0, i8 0, i8 2, i8 90, i8 0, i8 90, i8 90]
@and_i8_name = private constant [7 x i8] c"and_i8\00"
declare i8 @or_i8(ptr, i8)
@or_i8_expected = internal constant [49 x i8] [i8 0, i8 1, i8 2, i8 127, i8 -128, i8 -1, i8 90, i8 1, i8 1, i8 3, i8 127, i8 -127, i8 -1, i8 91, i8 2, i8 3, i8 2, i8 127, i8 -126, i8 -1, i8 90, i8 127, i8 127, i8 127, i8 127, i8 -1, i8 -1, i8 127, i8 -128, i8 -127, i8 -126, i8 -1, i8 -128, i8 -1, i8 -38, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 90, i8 91, i8 90, i8 127, i8 -38, i8 -1, i8 90]
@or_i8_name = private constant [6 x i8] c"or_i8\00"
declare i8 @xor_i8(ptr, i8)
@xor_i8_expected = internal constant [49 x i8] [i8 0, i8 1, i8 2, i8 127, i8 -128, i8 -1, i8 90, i8 1, i8 0, i8 3, i8 126, i8 -127, i8 -2, i8 91, i8 2, i8 3, i8 0, i8 125, i8 -126, i8 -3, i8 88, i8 127, i8 126, i8 125, i8 0, i8 -1, i8 -128, i8 37, i8 -128, i8 -127, i8 -126, i8 -1, i8 0, i8 127, i8 -38, i8 -1, i8 -2, i8 -3, i8 -128, i8 127, i8 0, i8 -91, i8 90, i8 91, i8 88, i8 37, i8 -38, i8 -91, i8 0]
@xor_i8_name = private constant [7 x i8] c"xor_i8\00"
declare i8 @nand_i8(ptr, i8)
@nand_i8_expected = internal constant [49 x i8] [i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -2, i8 -1, i8 -2, i8 -1, i8 -2, i8 -1, i8 -1, i8 -1, i8 -3, i8 -3, i8 -1, i8 -3, i8 -3, i8 -1, i8 -2, i8 -3, i8 -128, i8 -1, i8 -128, i8 -91, i8 -1, i8 -1, i8 -1, i8 -1, i8 127, i8 127, i8 -1, i8 -1, i8 -2, i8 -3, i8 -128, i8 127, i8 0, i8 -91, i8 -1, i8 -1, i8 -3, i8 -91, i8 -1, i8 -91, i8 -91]
@nand_i8_name = private constant [8 x i8] c"nand_i8\00"
declare i8 @max_i8(ptr, i8)
@max_i8_expected = internal constant [49 x i8] [i8 0, i8 1, i8 2, i8 127, i8 0, i8 0, i8 90, i8 1, i8 1, i8 2, i8 127, i8 1, i8 1, i8 90, i8 2, i8 2, i8 2, i8 127, i8 2, i8 2, i8 90, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 0, i8 1, i8 2, i8 127, i8 -128, i8 -1, i8 90, i8 0, i8 1, i8 2, i8 127, i8 -1, i8 -1, i8 90, i8 90, i8 90, i8 90, i8 127, i8 90, i8 90, i8 90]
@max_i8_name = private constant [7 x i8] c"max_i8\00"
declare i8 @min_i8(ptr, i8)
@min_i8_expected = internal constant [49 x i8] [i8 0, i8 0, i8 0, i8 0, i8 -128, i8 -1, i8 0, i8 0, i8 1, i8 1, i8 1, i8 -128, i8 -1, i8 1, i8 0, i8 1, i8 2, i8 2, i8 -128, i8 -1, i8 2, i8 0, i8 1, i8 2, i8 127, i8 -128, i8 -1, i8 90, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -1, i8 -1, i8 -1, i8 -1, i8 -128, i8 -1, i8 -1, i8 0, i8 1, i8 2, i8 90, i8 -128, i8 -1, i8 90]
@min_i8_name = private constant [7 x i8] c"min_i8\00"
declare i8 @umax_i8(ptr, i8)
@umax_i8_expected = internal constant [49 x i8] [i8 0, i8 1, i8 2, i8 127, i8 -128, i8 -1, i8 90, i8 1, i8 1, i8 2, i8 127, i8 -128, i8 -1, i8 90, i8 2, i8 2, i8 2, i8 127, i8 -128, i8 -1, i8 90, i8 127, i8 127, i8 127, i8 127, i8 -128, i8 -1, i8 127, i8 -128, i8 -128, i8 -128, i8 -128, i8 -128, i8 -1, i8 -128, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 90, i8 90, i8 90, i8 127, i8 -128, i8 -1, i8 90]
@umax_i8_name = private constant [8 x i8] c"umax_i8\00"
declare i8 @umin_i8(ptr, i8)
@umin_i8_expected = internal constant [49 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 1, i8 2, i8 2, i8 2, i8 2, i8 2, i8 0, i8 1, i8 2, i8 127, i8 127, i8 127, i8 90, i8 0, i8 1, i8 2, i8 127, i8 -128, i8 -128, i8 90, i8 0, i8 1, i8 2, i8 127, i8 -128, i8 -1, i8 90, i8 0, i8 1, i8 2, i8 90, i8 90, i8 90, i8 90]
@umin_i8_name = private constant [8 x i8] c"umin_i8\00"
declare i8 @uinc_wrap_i8(ptr, i8)
@uinc_wrap_i8_expected = internal constant [49 x i8] [i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 0, i8 2, i8 2, i8 2, i8 2, i8 2, i8 0, i8 0, i8 0, i8 3, i8 3, i8 3, i8 3, i8 0, i8 0, i8 0, i8 0, i8 -128, i8 -128, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -127, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 91, i8 91, i8 91, i8 0]
@uinc_wrap_i8_name = private constant [13 x i8] c"uinc_wrap_i8\00"
declare i8 @udec_wrap_i8(ptr, i8)
@udec_wrap_i8_expected = internal constant [49 x i8] [i8 0, i8 1, i8 2, i8 127, i8 -128, i8 -1, i8 90, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 1, i8 2, i8 126, i8 126, i8 126, i8 90, i8 0, i8 1, i8 2, i8 127, i8 127, i8 127, i8 90, i8 0, i8 1, i8 2, i8 127, i8 -128, i8 -2, i8 90, i8 0, i8 1, i8 2, i8 89, i8 89, i8 89, i8 89]
@udec_wrap_i8_name = private constant [13 x i8] c"udec_wrap_i8\00"
declare i8 @usub_cond_i8(ptr, i8)
@usub_cond_i8_expected = internal constant [49 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 2, i8 1, i8 0, i8 2, i8 2, i8 2, i8 2, i8 127, i8 126, i8 125, i8 0, i8 127, i8 127, i8 37, i8 -128, i8 127, i8 126, i8 1, i8 0, i8 -128, i8 38, i8 -1, i8 -2, i8 -3, i8 -128, i8 127, i8 0, i8 -91, i8 90, i8 89, i8 88, i8 90, i8 90, i8 90, i8 0]
@usub_cond_i8_name = private constant [13 x i8] c"usub_cond_i8\00"
declare i8 @usub_sat_i8(ptr, i8)
@usub_sat_i8_expected = internal constant [49 x i8] [i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 2, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 127, i8 126, i8 125, i8 0, i8 0, i8 0, i8 37, i8 -128, i8 127, i8 126, i8 1, i8 0, i8 0, i8 38, i8 -1, i8 -2, i8 -3, i8 -128, i8 127, i8 0, i8 -91, i8 90, i8 89, i8 88, i8 0, i8 0, i8 0, i8 0]
@usub_sat_i8_name = private constant [12 x i8] c"usub_sat_i8\00"
@values_i16 = internal constant [7 x i16] [i16 0, i16 1, i16 2, i16 32767, i16 -32768, i16 -1, i16 23130]

; Stores every one of the 7 values at %values in @cell_i16, applies %f
; with every one of them and compares the result and what the cell holds.
define internal void @run_i16(ptr %f, ptr %values, ptr %expected, ptr %name) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i_next, %outer_end ]
  %ok_outer = phi i1 [ true, %entry ], [ %ok_inner_end, %outer_end ]
  %a_slot = getelementptr i16, ptr %values, i64 %i
  %a = load i16, ptr %a_slot
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j_next, %inner ]
  %ok = phi i1 [ %ok_outer, %outer ], [ %ok_next, %inner ]
  %b_slot = getelementptr i16, ptr %values, i64 %j
  %b = load i16, ptr %b_slot
  store i16 %a, ptr @cell_i16
  %r = call i16 %f(ptr @cell_i16, i16 %b)
  %now = load i16, ptr @cell_i16
  %row = mul i64 %i, 7
  %k = add i64 %row, %j
  %e_slot = getelementptr i16, ptr %expected, i64 %k
  %e = load i16, ptr %e_slot
  %old_ok = icmp eq i16 %r, %a
  %new_ok = icmp eq i16 %now, %e
  %both = and i1 %old_ok, %new_ok
  %ok_next = and i1 %ok, %both
  %j_next = add i64 %j, 1
  %inner_done = icmp eq i64 %j_next, 7
  br i1 %inner_done, label %outer_end, label %inner
outer_end:
  %ok_inner_end = phi i1 [ %ok_next, %inner ]
  %i_next = add i64 %i, 1
  %outer_done = icmp eq i64 %i_next, 7
  br i1 %outer_done, label %done, label %outer
done:
  call void @check(i1 %ok_inner_end, ptr %name)
  ret void
}
declare i16 @and_i16(ptr, i16)
@and_i16_expected = internal constant [49 x i16] [i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 1, i16 0, i16 1, i16 0, i16 1, i16 0, i16 0, i16 0, i16 2, i16 2, i16 0, i16 2, i16 2, i16 0, i16 1, i16 2, i16 32767, i16 0, i16 32767, i16 23130, i16 0, i16 0, i16 0, i16 0, i16 -32768, i16 -32768, i16 0, i16 0, i16 1, i16 2, i16 32767, i16 -32768, i16 -1, i16 23130, i16 0, i16 0, i16 2, i16 23130, i16 0, i16 23130, i16 23130]
@and_i16_name = private constant [8 x i8] c"and_i16\00"
declare i16 @or_i16(ptr, i16)
@or_i16_expected = internal constant [49 x i16] [i16 0, i16 1, i16 2, i16 32767, i16 -32768, i16 -1, i16 23130, i16 1, i16 1, i16 3, i16 32767, i16 -32767, i16 -1, i16 23131, i16 2, i16 3, i16 2, i16 32767, i16 -32766, i16 -1, i16 23130, i16 32767, i16 32767, i16 32767, i16 32767, i16 -1, i16 -1, i16 32767, i16 -32768, i16 -32767, i16 -32766, i16 -1, i16 -32768, i16 -1, i16 -9638, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 23130, i16 23131, i16 23130, i16 32767, i16 -9638, i16 -1, i16 23130]
@or_i16_name = private constant [7 x i8] c"or_i16\00"
declare i16 @xor_i16(ptr, i16)
@xor_i16_expected = internal constant [49 x i16] [i16 0, i16 1, i16 2, i16 32767, i16 -32768, i16 -1, i16 23130, i16 1, i16 0, i16 3, i16 32766, i16 -32767, i16 -2, i16 23131, i16 2, i16 3, i16 0, i16 32765, i16 -32766, i16 -3, i16 23128, i16 32767, i16 32766, i16 32765, i16 0, i16 -1, i16 -32768, i16 9637, i16 -32768, i16 -32767, i16 -32766, i16 -1, i16 0, i16 32767, i16 -9638, i16 -1, i16 -2, i16 -3, i16 -32768, i16 32767, i16 0, i16 -23131, i16 23130, i16 23131, i16 23128, i16 9637, i16 -9638, i16 -23131, i16 0]
@xor_i16_name = private constant [8 x i8] c"xor_i16\00"
declare i16 @nand_i16(ptr, i16)
@nand_i16_expected = internal constant [49 x i16] [i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -2, i16 -1, i16 -2, i16 -1, i16 -2, i16 -1, i16 -1, i16 -1, i16 -3, i16 -3, i16 -1, i16 -3, i16 -3, i16 -1, i16 -2, i16 -3, i16 -32768, i16 -1, i16 -32768, i16 -23131, i16 -1, i16 -1, i16 -1, i16 -1, i16 32767, i16 32767, i16 -1, i16 -1, i16 -2, i16 -3, i16 -32768, i16 32767, i16 0, i16 -23131, i16 -1, i16 -1, i16 -3, i16 -23131, i16 -1, i16 -23131, i16 -23131]
@nand_i16_name = private constant [9 x i8] c"nand_i16\00"
declare i16 @max_i16(ptr, i16)
@max_i16_expected = internal constant [49 x i16] [i16 0, i16 1, i16 2, i16 32767, i16 0, i16 0, i16 23130, i16 1, i16 1, i16 2, i16 32767, i16 1, i16 1, i16 23130, i16 2, i16 2, i16 2, i16 32767, i16 2, i16 2, i16 23130, i16 32767, i16 32767, i16 32767, i16 32767, i16 32767, i16 32767, i16 32767, i16 0, i16 1, i16 2, i16 32767, i16 -32768, i16 -1, i16 23130, i16 0, i16 1, i16 2, i16 32767, i16 -1, i16 -1, i16 23130, i16 23130, i16 23130, i16 23130, i16 32767, i16 23130, i16 23130, i16 23130]
@max_i16_name = private constant [8 x i8] c"max_i16\00"
declare i16 @min_i16(ptr, i16)
@min_i16_expected = internal constant [49 x i16] [i16 0, i16 0, i16 0, i16 0, i16 -32768, i16 -1, i16 0, i16 0, i16 1, i16 1, i16 1, i16 -32768, i16 -1, i16 1, i16 0, i16 1, i16 2, i16 2, i16 -32768, i16 -1, i16 2, i16 0, i16 1, i16 2, i16 32767, i16 -32768, i16 -1, i16 23130, i16 -32768, i16 -32768, i16 -32768, i16 -32768, i16 -32768, i16 -32768, i16 -32768, i16 -1, i16 -1, i16 -1, i16 -1, i16 -32768, i16 -1, i16 -1, i16 0, i16 1, i16 2, i16 23130, i16 -32768, i16 -1, i16 23130]
@min_i16_name = private constant [8 x i8] c"min_i16\00"
declare i16 @umax_i16(ptr, i16)
@umax_i16_expected = internal constant [49 x i16] [i16 0, i16 1, i16 2, i16 32767, i16 -32768, i16 -1, i16 23130, i16 1, i16 1, i16 2, i16 32767, i16 -32768, i16 -1, i16 23130, i16 2, i16 2, i16 2, i16 32767, i16 -32768, i16 -1, i16 23130, i16 32767, i16 32767, i16 32767, i16 32767, i16 -32768, i16 -1, i16 32767, i16 -32768, i16 -32768, i16 -32768, i16 -32768, i16 -32768, i16 -1, i16 -32768, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 -1, i16 23130, i16 23130, i16 23130, i16 32767, i16 -32768, i16 -1, i16 23130]
@umax_i16_name = private constant [9 x i8] c"umax_i16\00"
declare i16 @umin_i16(ptr, i16)
@umin_i16_expected = internal constant [49 x i16] [i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 0, i16 1, i16 2, i16 2, i16 2, i16 2, i16 2, i16 0, i16 1, i16 2, i16 32767, i16 32767, i16 32767, i16 23130, i16 0, i16 1, i16 2, i16 32767, i16 -32768, i16 -32768, i16 23130, i16 0, i16 1, i16 2, i16 32767, i16 -32768, i16 -1, i16 23130, i16 0, i16 1, i16 2, i16 23130, i16 23130, i16 23130, i16 23130]
@umin_i16_name = private constant [9 x i8] c"umin_i16\00"
declare i16 @uinc_wrap_i16(ptr, i16)
@uinc_wrap_i16_expected = internal constant [49 x i16] [i16 0, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 0, i16 0, i16 2, i16 2, i16 2, i16 2, i16 2, i16 0, i16 0, i16 0, i16 3, i16 3, i16 3, i16 3, i16 0, i16 0, i16 0, i16 0, i16 -32768, i16 -32768, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 -32767, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 23131, i16 23131, i16 23131, i16 0]
@uinc_wrap_i16_name = private constant [14 x i8] c"uinc_wrap_i16\00"
declare i16 @udec_wrap_i16(ptr, i16)
@udec_wrap_i16_expected = internal constant [49 x i16] [i16 0, i16 1, i16 2, i16 32767, i16 -32768, i16 -1, i16 23130, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 1, i16 1, i16 1, i16 1, i16 1, i16 1, i16 0, i16 1, i16 2, i16 32766, i16 32766, i16 32766, i16 23130, i16 0, i16 1, i16 2, i16 32767, i16 32767, i16 32767, i16 23130, i16 0, i16 1, i16 2, i16 32767, i16 -32768, i16 -2, i16 23130, i16 0, i16 1, i16 2, i16 23129, i16 23129, i16 23129, i16 23129]
@udec_wrap_i16_name = private constant [14 x i8] c"udec_wrap_i16\00"
declare i16 @usub_cond_i16(ptr, i16)
@usub_cond_i16_expected = internal constant [49 x i16] [i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 1, i16 0, i16 1, i16 1, i16 1, i16 1, i16 1, i16 2, i16 1, i16 0, i16 2, i16 2, i16 2, i16 2, i16 32767, i16 32766, i16 32765, i16 0, i16 32767, i16 32767, i16 9637, i16 -32768, i16 32767, i16 32766, i16 1, i16 0, i16 -32768, i16 9638, i16 -1, i16 -2, i16 -3, i16 -32768, i16 32767, i16 0, i16 -23131, i16 23130, i16 23129, i16 23128, i16 23130, i16 23130, i16 23130, i16 0]
@usub_cond_i16_name = private constant [14 x i8] c"usub_cond_i16\00"
declare i16 @usub_sat_i16(ptr, i16)
@usub_sat_i16_expected = internal constant [49 x i16] [i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 1, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 2, i16 1, i16 0, i16 0, i16 0, i16 0, i16 0, i16 32767, i16 32766, i16 32765, i16 0, i16 0, i16 0, i16 9637, i16 -32768, i16 32767, i16 32766, i16 1, i16 0, i16 0, i16 9638, i16 -1, i16 -2, i16 -3, i16 -32768, i16 32767, i16 0, i16 -23131, i16 23130, i16 23129, i16 23128, i16 0, i16 0, i16 0, i16 0]
@usub_sat_i16_name = private constant [13 x i8] c"usub_sat_i16\00"
@values_i32 = internal constant [7 x i32] [i32 0, i32 1, i32 2, i32 2147483647, i32 -2147483648, i32 -1, i32 1515870810]

; Stores every one of the 7 values at %values in @cell_i32, applies %f
; with every one of them and compares the result and what the cell holds.
define internal void @run_i32(ptr %f, ptr %values, ptr %expected, ptr %name) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i_next, %outer_end ]
  %ok_outer = phi i1 [ true, %entry ], [ %ok_inner_end, %outer_end ]
  %a_slot = getelementptr i32, ptr %values, i64 %i
  %a = load i32, ptr %a_slot
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j_next, %inner ]
  %ok = phi i1 [ %ok_outer, %outer ], [ %ok_next, %inner ]
  %b_slot = getelementptr i32, ptr %values, i64 %j
  %b = load i32, ptr %b_slot
  store i32 %a, ptr @cell_i32
  %r = call i32 %f(ptr @cell_i32, i32 %b)
  %now = load i32, ptr @cell_i32
  %row = mul i64 %i, 7
  %k = add i64 %row, %j
  %e_slot = getelementptr i32, ptr %expected, i64 %k
  %e = load i32, ptr %e_slot
  %old_ok = icmp eq i32 %r, %a
  %new_ok = icmp eq i32 %now, %e
  %both = and i1 %old_ok, %new_ok
  %ok_next = and i1 %ok, %both
  %j_next = add i64 %j, 1
  %inner_done = icmp eq i64 %j_next, 7
  br i1 %inner_done, label %outer_end, label %inner
outer_end:
  %ok_inner_end = phi i1 [ %ok_next, %inner ]
  %i_next = add i64 %i, 1
  %outer_done = icmp eq i64 %i_next, 7
  br i1 %outer_done, label %done, label %outer
done:
  call void @check(i1 %ok_inner_end, ptr %name)
  ret void
}
declare i32 @and_i32(ptr, i32)
@and_i32_expected = internal constant [49 x i32] [i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 0, i32 1, i32 0, i32 0, i32 0, i32 2, i32 2, i32 0, i32 2, i32 2, i32 0, i32 1, i32 2, i32 2147483647, i32 0, i32 2147483647, i32 1515870810, i32 0, i32 0, i32 0, i32 0, i32 -2147483648, i32 -2147483648, i32 0, i32 0, i32 1, i32 2, i32 2147483647, i32 -2147483648, i32 -1, i32 1515870810, i32 0, i32 0, i32 2, i32 1515870810, i32 0, i32 1515870810, i32 1515870810]
@and_i32_name = private constant [8 x i8] c"and_i32\00"
declare i32 @or_i32(ptr, i32)
@or_i32_expected = internal constant [49 x i32] [i32 0, i32 1, i32 2, i32 2147483647, i32 -2147483648, i32 -1, i32 1515870810, i32 1, i32 1, i32 3, i32 2147483647, i32 -2147483647, i32 -1, i32 1515870811, i32 2, i32 3, i32 2, i32 2147483647, i32 -2147483646, i32 -1, i32 1515870810, i32 2147483647, i32 2147483647, i32 2147483647, i32 2147483647, i32 -1, i32 -1, i32 2147483647, i32 -2147483648, i32 -2147483647, i32 -2147483646, i32 -1, i32 -2147483648, i32 -1, i32 -631612838, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 1515870810, i32 1515870811, i32 1515870810, i32 2147483647, i32 -631612838, i32 -1, i32 1515870810]
@or_i32_name = private constant [7 x i8] c"or_i32\00"
declare i32 @xor_i32(ptr, i32)
@xor_i32_expected = internal constant [49 x i32] [i32 0, i32 1, i32 2, i32 2147483647, i32 -2147483648, i32 -1, i32 1515870810, i32 1, i32 0, i32 3, i32 2147483646, i32 -2147483647, i32 -2, i32 1515870811, i32 2, i32 3, i32 0, i32 2147483645, i32 -2147483646, i32 -3, i32 1515870808, i32 2147483647, i32 2147483646, i32 2147483645, i32 0, i32 -1, i32 -2147483648, i32 631612837, i32 -2147483648, i32 -2147483647, i32 -2147483646, i32 -1, i32 0, i32 2147483647, i32 -631612838, i32 -1, i32 -2, i32 -3, i32 -2147483648, i32 2147483647, i32 0, i32 -1515870811, i32 1515870810, i32 1515870811, i32 1515870808, i32 631612837, i32 -631612838, i32 -1515870811, i32 0]
@xor_i32_name = private constant [8 x i8] c"xor_i32\00"
declare i32 @nand_i32(ptr, i32)
@nand_i32_expected = internal constant [49 x i32] [i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -2, i32 -1, i32 -2, i32 -1, i32 -2, i32 -1, i32 -1, i32 -1, i32 -3, i32 -3, i32 -1, i32 -3, i32 -3, i32 -1, i32 -2, i32 -3, i32 -2147483648, i32 -1, i32 -2147483648, i32 -1515870811, i32 -1, i32 -1, i32 -1, i32 -1, i32 2147483647, i32 2147483647, i32 -1, i32 -1, i32 -2, i32 -3, i32 -2147483648, i32 2147483647, i32 0, i32 -1515870811, i32 -1, i32 -1, i32 -3, i32 -1515870811, i32 -1, i32 -1515870811, i32 -1515870811]
@nand_i32_name = private constant [9 x i8] c"nand_i32\00"
declare i32 @max_i32(ptr, i32)
@max_i32_expected = internal constant [49 x i32] [i32 0, i32 1, i32 2, i32 2147483647, i32 0, i32 0, i32 1515870810, i32 1, i32 1, i32 2, i32 2147483647, i32 1, i32 1, i32 1515870810, i32 2, i32 2, i32 2, i32 2147483647, i32 2, i32 2, i32 1515870810, i32 2147483647, i32 2147483647, i32 2147483647, i32 2147483647, i32 2147483647, i32 2147483647, i32 2147483647, i32 0, i32 1, i32 2, i32 2147483647, i32 -2147483648, i32 -1, i32 1515870810, i32 0, i32 1, i32 2, i32 2147483647, i32 -1, i32 -1, i32 1515870810, i32 1515870810, i32 1515870810, i32 1515870810, i32 2147483647, i32 1515870810, i32 1515870810, i32 1515870810]
@max_i32_name = private constant [8 x i8] c"max_i32\00"
declare i32 @min_i32(ptr, i32)
@min_i32_expected = internal constant [49 x i32] [i32 0, i32 0, i32 0, i32 0, i32 -2147483648, i32 -1, i32 0, i32 0, i32 1, i32 1, i32 1, i32 -2147483648, i32 -1, i32 1, i32 0, i32 1, i32 2, i32 2, i32 -2147483648, i32 -1, i32 2, i32 0, i32 1, i32 2, i32 2147483647, i32 -2147483648, i32 -1, i32 1515870810, i32 -2147483648, i32 -2147483648, i32 -2147483648, i32 -2147483648, i32 -2147483648, i32 -2147483648, i32 -2147483648, i32 -1, i32 -1, i32 -1, i32 -1, i32 -2147483648, i32 -1, i32 -1, i32 0, i32 1, i32 2, i32 1515870810, i32 -2147483648, i32 -1, i32 1515870810]
@min_i32_name = private constant [8 x i8] c"min_i32\00"
declare i32 @umax_i32(ptr, i32)
@umax_i32_expected = internal constant [49 x i32] [i32 0, i32 1, i32 2, i32 2147483647, i32 -2147483648, i32 -1, i32 1515870810, i32 1, i32 1, i32 2, i32 2147483647, i32 -2147483648, i32 -1, i32 1515870810, i32 2, i32 2, i32 2, i32 2147483647, i32 -2147483648, i32 -1, i32 1515870810, i32 2147483647, i32 2147483647, i32 2147483647, i32 2147483647, i32 -2147483648, i32 -1, i32 2147483647, i32 -2147483648, i32 -2147483648, i32 -2147483648, i32 -2147483648, i32 -2147483648, i32 -1, i32 -2147483648, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 1515870810, i32 1515870810, i32 1515870810, i32 2147483647, i32 -2147483648, i32 -1, i32 1515870810]
@umax_i32_name = private constant [9 x i8] c"umax_i32\00"
declare i32 @umin_i32(ptr, i32)
@umin_i32_expected = internal constant [49 x i32] [i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 2, i32 2, i32 2, i32 2, i32 2, i32 0, i32 1, i32 2, i32 2147483647, i32 2147483647, i32 2147483647, i32 1515870810, i32 0, i32 1, i32 2, i32 2147483647, i32 -2147483648, i32 -2147483648, i32 1515870810, i32 0, i32 1, i32 2, i32 2147483647, i32 -2147483648, i32 -1, i32 1515870810, i32 0, i32 1, i32 2, i32 1515870810, i32 1515870810, i32 1515870810, i32 1515870810]
@umin_i32_name = private constant [9 x i8] c"umin_i32\00"
declare i32 @uinc_wrap_i32(ptr, i32)
@uinc_wrap_i32_expected = internal constant [49 x i32] [i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 0, i32 2, i32 2, i32 2, i32 2, i32 2, i32 0, i32 0, i32 0, i32 3, i32 3, i32 3, i32 3, i32 0, i32 0, i32 0, i32 0, i32 -2147483648, i32 -2147483648, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 -2147483647, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1515870811, i32 1515870811, i32 1515870811, i32 0]
@uinc_wrap_i32_name = private constant [14 x i8] c"uinc_wrap_i32\00"
declare i32 @udec_wrap_i32(ptr, i32)
@udec_wrap_i32_expected = internal constant [49 x i32] [i32 0, i32 1, i32 2, i32 2147483647, i32 -2147483648, i32 -1, i32 1515870810, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 0, i32 1, i32 2, i32 2147483646, i32 2147483646, i32 2147483646, i32 1515870810, i32 0, i32 1, i32 2, i32 2147483647, i32 2147483647, i32 2147483647, i32 1515870810, i32 0, i32 1, i32 2, i32 2147483647, i32 -2147483648, i32 -2, i32 1515870810, i32 0, i32 1, i32 2, i32 1515870809, i32 1515870809, i32 1515870809, i32 1515870809]
@udec_wrap_i32_name = private constant [14 x i8] c"udec_wrap_i32\00"
declare i32 @usub_cond_i32(ptr, i32)
@usub_cond_i32_expected = internal constant [49 x i32] [i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 1, i32 1, i32 1, i32 1, i32 1, i32 2, i32 1, i32 0, i32 2, i32 2, i32 2, i32 2, i32 2147483647, i32 2147483646, i32 2147483645, i32 0, i32 2147483647, i32 2147483647, i32 631612837, i32 -2147483648, i32 2147483647, i32 2147483646, i32 1, i32 0, i32 -2147483648, i32 631612838, i32 -1, i32 -2, i32 -3, i32 -2147483648, i32 2147483647, i32 0, i32 -1515870811, i32 1515870810, i32 1515870809, i32 1515870808, i32 1515870810, i32 1515870810, i32 1515870810, i32 0]
@usub_cond_i32_name = private constant [14 x i8] c"usub_cond_i32\00"
declare i32 @usub_sat_i32(ptr, i32)
@usub_sat_i32_expected = internal constant [49 x i32] [i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 2, i32 1, i32 0, i32 0, i32 0, i32 0, i32 0, i32 2147483647, i32 2147483646, i32 2147483645, i32 0, i32 0, i32 0, i32 631612837, i32 -2147483648, i32 2147483647, i32 2147483646, i32 1, i32 0, i32 0, i32 631612838, i32 -1, i32 -2, i32 -3, i32 -2147483648, i32 2147483647, i32 0, i32 -1515870811, i32 1515870810, i32 1515870809, i32 1515870808, i32 0, i32 0, i32 0, i32 0]
@usub_sat_i32_name = private constant [13 x i8] c"usub_sat_i32\00"
@values_i64 = internal constant [7 x i64] [i64 0, i64 1, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 6510615555426900570]

; Stores every one of the 7 values at %values in @cell_i64, applies %f
; with every one of them and compares the result and what the cell holds.
define internal void @run_i64(ptr %f, ptr %values, ptr %expected, ptr %name) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i_next, %outer_end ]
  %ok_outer = phi i1 [ true, %entry ], [ %ok_inner_end, %outer_end ]
  %a_slot = getelementptr i64, ptr %values, i64 %i
  %a = load i64, ptr %a_slot
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j_next, %inner ]
  %ok = phi i1 [ %ok_outer, %outer ], [ %ok_next, %inner ]
  %b_slot = getelementptr i64, ptr %values, i64 %j
  %b = load i64, ptr %b_slot
  store i64 %a, ptr @cell_i64
  %r = call i64 %f(ptr @cell_i64, i64 %b)
  %now = load i64, ptr @cell_i64
  %row = mul i64 %i, 7
  %k = add i64 %row, %j
  %e_slot = getelementptr i64, ptr %expected, i64 %k
  %e = load i64, ptr %e_slot
  %old_ok = icmp eq i64 %r, %a
  %new_ok = icmp eq i64 %now, %e
  %both = and i1 %old_ok, %new_ok
  %ok_next = and i1 %ok, %both
  %j_next = add i64 %j, 1
  %inner_done = icmp eq i64 %j_next, 7
  br i1 %inner_done, label %outer_end, label %inner
outer_end:
  %ok_inner_end = phi i1 [ %ok_next, %inner ]
  %i_next = add i64 %i, 1
  %outer_done = icmp eq i64 %i_next, 7
  br i1 %outer_done, label %done, label %outer
done:
  call void @check(i1 %ok_inner_end, ptr %name)
  ret void
}
declare i64 @and_i64(ptr, i64)
@and_i64_expected = internal constant [49 x i64] [i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 1, i64 0, i64 1, i64 0, i64 1, i64 0, i64 0, i64 0, i64 2, i64 2, i64 0, i64 2, i64 2, i64 0, i64 1, i64 2, i64 9223372036854775807, i64 0, i64 9223372036854775807, i64 6510615555426900570, i64 0, i64 0, i64 0, i64 0, i64 -9223372036854775808, i64 -9223372036854775808, i64 0, i64 0, i64 1, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 6510615555426900570, i64 0, i64 0, i64 2, i64 6510615555426900570, i64 0, i64 6510615555426900570, i64 6510615555426900570]
@and_i64_name = private constant [8 x i8] c"and_i64\00"
declare i64 @or_i64(ptr, i64)
@or_i64_expected = internal constant [49 x i64] [i64 0, i64 1, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 6510615555426900570, i64 1, i64 1, i64 3, i64 9223372036854775807, i64 -9223372036854775807, i64 -1, i64 6510615555426900571, i64 2, i64 3, i64 2, i64 9223372036854775807, i64 -9223372036854775806, i64 -1, i64 6510615555426900570, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 -1, i64 -1, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 -9223372036854775806, i64 -1, i64 -9223372036854775808, i64 -1, i64 -2712756481427875238, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 6510615555426900570, i64 6510615555426900571, i64 6510615555426900570, i64 9223372036854775807, i64 -2712756481427875238, i64 -1, i64 6510615555426900570]
@or_i64_name = private constant [7 x i8] c"or_i64\00"
declare i64 @xor_i64(ptr, i64)
@xor_i64_expected = internal constant [49 x i64] [i64 0, i64 1, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 6510615555426900570, i64 1, i64 0, i64 3, i64 9223372036854775806, i64 -9223372036854775807, i64 -2, i64 6510615555426900571, i64 2, i64 3, i64 0, i64 9223372036854775805, i64 -9223372036854775806, i64 -3, i64 6510615555426900568, i64 9223372036854775807, i64 9223372036854775806, i64 9223372036854775805, i64 0, i64 -1, i64 -9223372036854775808, i64 2712756481427875237, i64 -9223372036854775808, i64 -9223372036854775807, i64 -9223372036854775806, i64 -1, i64 0, i64 9223372036854775807, i64 -2712756481427875238, i64 -1, i64 -2, i64 -3, i64 -9223372036854775808, i64 9223372036854775807, i64 0, i64 -6510615555426900571, i64 6510615555426900570, i64 6510615555426900571, i64 6510615555426900568, i64 2712756481427875237, i64 -2712756481427875238, i64 -6510615555426900571, i64 0]
@xor_i64_name = private constant [8 x i8] c"xor_i64\00"
declare i64 @nand_i64(ptr, i64)
@nand_i64_expected = internal constant [49 x i64] [i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -2, i64 -1, i64 -2, i64 -1, i64 -2, i64 -1, i64 -1, i64 -1, i64 -3, i64 -3, i64 -1, i64 -3, i64 -3, i64 -1, i64 -2, i64 -3, i64 -9223372036854775808, i64 -1, i64 -9223372036854775808, i64 -6510615555426900571, i64 -1, i64 -1, i64 -1, i64 -1, i64 9223372036854775807, i64 9223372036854775807, i64 -1, i64 -1, i64 -2, i64 -3, i64 -9223372036854775808, i64 9223372036854775807, i64 0, i64 -6510615555426900571, i64 -1, i64 -1, i64 -3, i64 -6510615555426900571, i64 -1, i64 -6510615555426900571, i64 -6510615555426900571]
@nand_i64_name = private constant [9 x i8] c"nand_i64\00"
declare i64 @max_i64(ptr, i64)
@max_i64_expected = internal constant [49 x i64] [i64 0, i64 1, i64 2, i64 9223372036854775807, i64 0, i64 0, i64 6510615555426900570, i64 1, i64 1, i64 2, i64 9223372036854775807, i64 1, i64 1, i64 6510615555426900570, i64 2, i64 2, i64 2, i64 9223372036854775807, i64 2, i64 2, i64 6510615555426900570, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 0, i64 1, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 6510615555426900570, i64 0, i64 1, i64 2, i64 9223372036854775807, i64 -1, i64 -1, i64 6510615555426900570, i64 6510615555426900570, i64 6510615555426900570, i64 6510615555426900570, i64 9223372036854775807, i64 6510615555426900570, i64 6510615555426900570, i64 6510615555426900570]
@max_i64_name = private constant [8 x i8] c"max_i64\00"
declare i64 @min_i64(ptr, i64)
@min_i64_expected = internal constant [49 x i64] [i64 0, i64 0, i64 0, i64 0, i64 -9223372036854775808, i64 -1, i64 0, i64 0, i64 1, i64 1, i64 1, i64 -9223372036854775808, i64 -1, i64 1, i64 0, i64 1, i64 2, i64 2, i64 -9223372036854775808, i64 -1, i64 2, i64 0, i64 1, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 6510615555426900570, i64 -9223372036854775808, i64 -9223372036854775808, i64 -9223372036854775808, i64 -9223372036854775808, i64 -9223372036854775808, i64 -9223372036854775808, i64 -9223372036854775808, i64 -1, i64 -1, i64 -1, i64 -1, i64 -9223372036854775808, i64 -1, i64 -1, i64 0, i64 1, i64 2, i64 6510615555426900570, i64 -9223372036854775808, i64 -1, i64 6510615555426900570]
@min_i64_name = private constant [8 x i8] c"min_i64\00"
declare i64 @umax_i64(ptr, i64)
@umax_i64_expected = internal constant [49 x i64] [i64 0, i64 1, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 6510615555426900570, i64 1, i64 1, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 6510615555426900570, i64 2, i64 2, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 6510615555426900570, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775808, i64 -9223372036854775808, i64 -9223372036854775808, i64 -9223372036854775808, i64 -1, i64 -9223372036854775808, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 -1, i64 6510615555426900570, i64 6510615555426900570, i64 6510615555426900570, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 6510615555426900570]
@umax_i64_name = private constant [9 x i8] c"umax_i64\00"
declare i64 @umin_i64(ptr, i64)
@umin_i64_expected = internal constant [49 x i64] [i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 1, i64 1, i64 1, i64 1, i64 1, i64 1, i64 0, i64 1, i64 2, i64 2, i64 2, i64 2, i64 2, i64 0, i64 1, i64 2, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 6510615555426900570, i64 0, i64 1, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775808, i64 6510615555426900570, i64 0, i64 1, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 6510615555426900570, i64 0, i64 1, i64 2, i64 6510615555426900570, i64 6510615555426900570, i64 6510615555426900570, i64 6510615555426900570]
@umin_i64_name = private constant [9 x i8] c"umin_i64\00"
declare i64 @uinc_wrap_i64(ptr, i64)
@uinc_wrap_i64_expected = internal constant [49 x i64] [i64 0, i64 1, i64 1, i64 1, i64 1, i64 1, i64 1, i64 0, i64 0, i64 2, i64 2, i64 2, i64 2, i64 2, i64 0, i64 0, i64 0, i64 3, i64 3, i64 3, i64 3, i64 0, i64 0, i64 0, i64 0, i64 -9223372036854775808, i64 -9223372036854775808, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 -9223372036854775807, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 6510615555426900571, i64 6510615555426900571, i64 6510615555426900571, i64 0]
@uinc_wrap_i64_name = private constant [14 x i8] c"uinc_wrap_i64\00"
declare i64 @udec_wrap_i64(ptr, i64)
@udec_wrap_i64_expected = internal constant [49 x i64] [i64 0, i64 1, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 6510615555426900570, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 1, i64 1, i64 1, i64 1, i64 1, i64 1, i64 0, i64 1, i64 2, i64 9223372036854775806, i64 9223372036854775806, i64 9223372036854775806, i64 6510615555426900570, i64 0, i64 1, i64 2, i64 9223372036854775807, i64 9223372036854775807, i64 9223372036854775807, i64 6510615555426900570, i64 0, i64 1, i64 2, i64 9223372036854775807, i64 -9223372036854775808, i64 -2, i64 6510615555426900570, i64 0, i64 1, i64 2, i64 6510615555426900569, i64 6510615555426900569, i64 6510615555426900569, i64 6510615555426900569]
@udec_wrap_i64_name = private constant [14 x i8] c"udec_wrap_i64\00"
declare i64 @usub_cond_i64(ptr, i64)
@usub_cond_i64_expected = internal constant [49 x i64] [i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 1, i64 0, i64 1, i64 1, i64 1, i64 1, i64 1, i64 2, i64 1, i64 0, i64 2, i64 2, i64 2, i64 2, i64 9223372036854775807, i64 9223372036854775806, i64 9223372036854775805, i64 0, i64 9223372036854775807, i64 9223372036854775807, i64 2712756481427875237, i64 -9223372036854775808, i64 9223372036854775807, i64 9223372036854775806, i64 1, i64 0, i64 -9223372036854775808, i64 2712756481427875238, i64 -1, i64 -2, i64 -3, i64 -9223372036854775808, i64 9223372036854775807, i64 0, i64 -6510615555426900571, i64 6510615555426900570, i64 6510615555426900569, i64 6510615555426900568, i64 6510615555426900570, i64 6510615555426900570, i64 6510615555426900570, i64 0]
@usub_cond_i64_name = private constant [14 x i8] c"usub_cond_i64\00"
declare i64 @usub_sat_i64(ptr, i64)
@usub_sat_i64_expected = internal constant [49 x i64] [i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 1, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 2, i64 1, i64 0, i64 0, i64 0, i64 0, i64 0, i64 9223372036854775807, i64 9223372036854775806, i64 9223372036854775805, i64 0, i64 0, i64 0, i64 2712756481427875237, i64 -9223372036854775808, i64 9223372036854775807, i64 9223372036854775806, i64 1, i64 0, i64 0, i64 2712756481427875238, i64 -1, i64 -2, i64 -3, i64 -9223372036854775808, i64 9223372036854775807, i64 0, i64 -6510615555426900571, i64 6510615555426900570, i64 6510615555426900569, i64 6510615555426900568, i64 0, i64 0, i64 0, i64 0]
@usub_sat_i64_name = private constant [13 x i8] c"usub_sat_i64\00"
@values_float = internal constant [10 x i32] [i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993]

; As @run_i32, for a floating-point operation on @cell_i32: the old value
; is returned exactly, and the new one is %expected or %other, or a NaN.
define internal void @run_float(ptr %f, ptr %values, ptr %expected, ptr %other, ptr %name) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i_next, %outer_end ]
  %ok_outer = phi i1 [ true, %entry ], [ %ok_inner_end, %outer_end ]
  %a_slot = getelementptr i32, ptr %values, i64 %i
  %a = load i32, ptr %a_slot
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j_next, %inner ]
  %ok = phi i1 [ %ok_outer, %outer ], [ %ok_next, %inner ]
  %b_slot = getelementptr i32, ptr %values, i64 %j
  %b = load float, ptr %b_slot
  store i32 %a, ptr @cell_i32
  %r = call float %f(ptr @cell_i32, float %b)
  %r_bits = bitcast float %r to i32
  %now = load i32, ptr @cell_i32
  %row = mul i64 %i, 10
  %k = add i64 %row, %j
  %e_slot = getelementptr i32, ptr %expected, i64 %k
  %e = load i32, ptr %e_slot
  %o_slot = getelementptr i32, ptr %other, i64 %k
  %o = load i32, ptr %o_slot
  %old_ok = icmp eq i32 %r_bits, %a
  %new_ok = call i1 @same_float_i32(i32 %now, i32 %e, i32 %o)
  %both = and i1 %old_ok, %new_ok
  %ok_next = and i1 %ok, %both
  %j_next = add i64 %j, 1
  %inner_done = icmp eq i64 %j_next, 10
  br i1 %inner_done, label %outer_end, label %inner
outer_end:
  %ok_inner_end = phi i1 [ %ok_next, %inner ]
  %i_next = add i64 %i, 1
  %outer_done = icmp eq i64 %i_next, 10
  br i1 %outer_done, label %done, label %outer
done:
  call void @check(i1 %ok_inner_end, ptr %name)
  ret void
}
declare float @fadd_float(ptr, float)
@fadd_float_expected = internal constant [100 x i32] [i32 0, i32 0, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 1065353216, i32 1065353216, i32 1073741824, i32 3204448256, i32 1080033280, i32 2139095040, i32 4286578688, i32 1065353216, i32 2143289344, i32 2143289344, i32 3217031168, i32 3217031168, i32 3204448256, i32 3225419776, i32 1065353216, i32 2139095040, i32 4286578688, i32 3217031168, i32 2143289344, i32 2143289344, i32 1075838976, i32 1075838976, i32 1080033280, i32 1065353216, i32 1084227584, i32 2139095040, i32 4286578688, i32 1075838976, i32 2143289344, i32 2143289344, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2143289344, i32 2139095040, i32 2143289344, i32 2143289344, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 2143289344, i32 4286578688, i32 4286578688, i32 2143289344, i32 2143289344, i32 1, i32 1, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 2, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344]
@fadd_float_other = internal constant [100 x i32] [i32 0, i32 0, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 1065353216, i32 1065353216, i32 1073741824, i32 3204448256, i32 1080033280, i32 2139095040, i32 4286578688, i32 1065353216, i32 2143289344, i32 2143289344, i32 3217031168, i32 3217031168, i32 3204448256, i32 3225419776, i32 1065353216, i32 2139095040, i32 4286578688, i32 3217031168, i32 2143289344, i32 2143289344, i32 1075838976, i32 1075838976, i32 1080033280, i32 1065353216, i32 1084227584, i32 2139095040, i32 4286578688, i32 1075838976, i32 2143289344, i32 2143289344, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2143289344, i32 2139095040, i32 2143289344, i32 2143289344, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 2143289344, i32 4286578688, i32 4286578688, i32 2143289344, i32 2143289344, i32 1, i32 1, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 2, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344]
@fadd_float_name = private constant [11 x i8] c"fadd_float\00"
declare float @fsub_float(ptr, float)
@fsub_float_expected = internal constant [100 x i32] [i32 0, i32 0, i32 3212836864, i32 1069547520, i32 3223322624, i32 4286578688, i32 2139095040, i32 2147483649, i32 2143289344, i32 2143289344, i32 2147483648, i32 0, i32 3212836864, i32 1069547520, i32 3223322624, i32 4286578688, i32 2139095040, i32 2147483649, i32 2143289344, i32 2143289344, i32 1065353216, i32 1065353216, i32 0, i32 1075838976, i32 3217031168, i32 4286578688, i32 2139095040, i32 1065353216, i32 2143289344, i32 2143289344, i32 3217031168, i32 3217031168, i32 3223322624, i32 0, i32 3229614080, i32 4286578688, i32 2139095040, i32 3217031168, i32 2143289344, i32 2143289344, i32 1075838976, i32 1075838976, i32 1069547520, i32 1082130432, i32 0, i32 4286578688, i32 2139095040, i32 1075838976, i32 2143289344, i32 2143289344, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2143289344, i32 2139095040, i32 2139095040, i32 2143289344, i32 2143289344, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 2143289344, i32 4286578688, i32 2143289344, i32 2143289344, i32 1, i32 1, i32 3212836864, i32 1069547520, i32 3223322624, i32 4286578688, i32 2139095040, i32 0, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344]
@fsub_float_other = internal constant [100 x i32] [i32 0, i32 0, i32 3212836864, i32 1069547520, i32 3223322624, i32 4286578688, i32 2139095040, i32 2147483649, i32 2143289344, i32 2143289344, i32 2147483648, i32 0, i32 3212836864, i32 1069547520, i32 3223322624, i32 4286578688, i32 2139095040, i32 2147483649, i32 2143289344, i32 2143289344, i32 1065353216, i32 1065353216, i32 0, i32 1075838976, i32 3217031168, i32 4286578688, i32 2139095040, i32 1065353216, i32 2143289344, i32 2143289344, i32 3217031168, i32 3217031168, i32 3223322624, i32 0, i32 3229614080, i32 4286578688, i32 2139095040, i32 3217031168, i32 2143289344, i32 2143289344, i32 1075838976, i32 1075838976, i32 1069547520, i32 1082130432, i32 0, i32 4286578688, i32 2139095040, i32 1075838976, i32 2143289344, i32 2143289344, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2143289344, i32 2139095040, i32 2139095040, i32 2143289344, i32 2143289344, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 2143289344, i32 4286578688, i32 2143289344, i32 2143289344, i32 1, i32 1, i32 3212836864, i32 1069547520, i32 3223322624, i32 4286578688, i32 2139095040, i32 0, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344]
@fsub_float_name = private constant [11 x i8] c"fsub_float\00"
declare float @fmax_float(ptr, float)
@fmax_float_expected = internal constant [100 x i32] [i32 0, i32 0, i32 1065353216, i32 0, i32 1075838976, i32 2139095040, i32 0, i32 1, i32 0, i32 0, i32 2147483648, i32 2147483648, i32 1065353216, i32 2147483648, i32 1075838976, i32 2139095040, i32 2147483648, i32 1, i32 2147483648, i32 2147483648, i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216, i32 1075838976, i32 2139095040, i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 3217031168, i32 1, i32 3217031168, i32 3217031168, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 2139095040, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 4286578688, i32 4286578688, i32 1, i32 1, i32 1065353216, i32 1, i32 1075838976, i32 2139095040, i32 1, i32 1, i32 1, i32 1, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344]
@fmax_float_other = internal constant [100 x i32] [i32 0, i32 2147483648, i32 1065353216, i32 0, i32 1075838976, i32 2139095040, i32 0, i32 1, i32 0, i32 0, i32 0, i32 2147483648, i32 1065353216, i32 2147483648, i32 1075838976, i32 2139095040, i32 2147483648, i32 1, i32 2147483648, i32 2147483648, i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216, i32 1075838976, i32 2139095040, i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 3217031168, i32 1, i32 3217031168, i32 3217031168, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 2139095040, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 4286578688, i32 4286578688, i32 1, i32 1, i32 1065353216, i32 1, i32 1075838976, i32 2139095040, i32 1, i32 1, i32 1, i32 1, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344]
@fmax_float_name = private constant [11 x i8] c"fmax_float\00"
declare float @fmin_float(ptr, float)
@fmin_float_expected = internal constant [100 x i32] [i32 0, i32 0, i32 0, i32 3217031168, i32 0, i32 0, i32 4286578688, i32 0, i32 0, i32 0, i32 2147483648, i32 2147483648, i32 2147483648, i32 3217031168, i32 2147483648, i32 2147483648, i32 4286578688, i32 2147483648, i32 2147483648, i32 2147483648, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1065353216, i32 1065353216, i32 4286578688, i32 1, i32 1065353216, i32 1065353216, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 4286578688, i32 3217031168, i32 3217031168, i32 3217031168, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 1075838976, i32 4286578688, i32 1, i32 1075838976, i32 1075838976, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2139095040, i32 2139095040, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 0, i32 2147483648, i32 1, i32 3217031168, i32 1, i32 1, i32 4286578688, i32 1, i32 1, i32 1, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344]
@fmin_float_other = internal constant [100 x i32] [i32 0, i32 2147483648, i32 0, i32 3217031168, i32 0, i32 0, i32 4286578688, i32 0, i32 0, i32 0, i32 0, i32 2147483648, i32 2147483648, i32 3217031168, i32 2147483648, i32 2147483648, i32 4286578688, i32 2147483648, i32 2147483648, i32 2147483648, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1065353216, i32 1065353216, i32 4286578688, i32 1, i32 1065353216, i32 1065353216, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 4286578688, i32 3217031168, i32 3217031168, i32 3217031168, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 1075838976, i32 4286578688, i32 1, i32 1075838976, i32 1075838976, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2139095040, i32 2139095040, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 0, i32 2147483648, i32 1, i32 3217031168, i32 1, i32 1, i32 4286578688, i32 1, i32 1, i32 1, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344]
@fmin_float_name = private constant [11 x i8] c"fmin_float\00"
declare float @fmaximum_float(ptr, float)
@fmaximum_float_expected = internal constant [100 x i32] [i32 0, i32 0, i32 1065353216, i32 0, i32 1075838976, i32 2139095040, i32 0, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 2147483648, i32 1075838976, i32 2139095040, i32 2147483648, i32 1, i32 2143289344, i32 2143289344, i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216, i32 1075838976, i32 2139095040, i32 1065353216, i32 1065353216, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 3217031168, i32 1, i32 2143289344, i32 2143289344, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 2139095040, i32 1075838976, i32 1075838976, i32 2143289344, i32 2143289344, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 1, i32 1, i32 1065353216, i32 1, i32 1075838976, i32 2139095040, i32 1, i32 1, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344]
@fmaximum_float_other = internal constant [100 x i32] [i32 0, i32 0, i32 1065353216, i32 0, i32 1075838976, i32 2139095040, i32 0, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 2147483648, i32 1075838976, i32 2139095040, i32 2147483648, i32 1, i32 2143289344, i32 2143289344, i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216, i32 1075838976, i32 2139095040, i32 1065353216, i32 1065353216, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 3217031168, i32 1, i32 2143289344, i32 2143289344, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 2139095040, i32 1075838976, i32 1075838976, i32 2143289344, i32 2143289344, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 1, i32 1, i32 1065353216, i32 1, i32 1075838976, i32 2139095040, i32 1, i32 1, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344]
@fmaximum_float_name = private constant [15 x i8] c"fmaximum_float\00"
declare float @fminimum_float(ptr, float)
@fminimum_float_expected = internal constant [100 x i32] [i32 0, i32 2147483648, i32 0, i32 3217031168, i32 0, i32 0, i32 4286578688, i32 0, i32 2143289344, i32 2143289344, i32 2147483648, i32 2147483648, i32 2147483648, i32 3217031168, i32 2147483648, i32 2147483648, i32 4286578688, i32 2147483648, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1065353216, i32 1065353216, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 4286578688, i32 3217031168, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 1075838976, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1, i32 3217031168, i32 1, i32 1, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344]
@fminimum_float_other = internal constant [100 x i32] [i32 0, i32 2147483648, i32 0, i32 3217031168, i32 0, i32 0, i32 4286578688, i32 0, i32 2143289344, i32 2143289344, i32 2147483648, i32 2147483648, i32 2147483648, i32 3217031168, i32 2147483648, i32 2147483648, i32 4286578688, i32 2147483648, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1065353216, i32 1065353216, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 4286578688, i32 3217031168, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 1075838976, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1, i32 3217031168, i32 1, i32 1, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344, i32 2143289344]
@fminimum_float_name = private constant [15 x i8] c"fminimum_float\00"
declare float @fmaximumnum_float(ptr, float)
@fmaximumnum_float_expected = internal constant [100 x i32] [i32 0, i32 0, i32 1065353216, i32 0, i32 1075838976, i32 2139095040, i32 0, i32 1, i32 0, i32 0, i32 0, i32 2147483648, i32 1065353216, i32 2147483648, i32 1075838976, i32 2139095040, i32 2147483648, i32 1, i32 2147483648, i32 2147483648, i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216, i32 1075838976, i32 2139095040, i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 3217031168, i32 1, i32 3217031168, i32 3217031168, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 2139095040, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 4286578688, i32 4286578688, i32 1, i32 1, i32 1065353216, i32 1, i32 1075838976, i32 2139095040, i32 1, i32 1, i32 1, i32 1, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344]
@fmaximumnum_float_other = internal constant [100 x i32] [i32 0, i32 0, i32 1065353216, i32 0, i32 1075838976, i32 2139095040, i32 0, i32 1, i32 0, i32 0, i32 0, i32 2147483648, i32 1065353216, i32 2147483648, i32 1075838976, i32 2139095040, i32 2147483648, i32 1, i32 2147483648, i32 2147483648, i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216, i32 1075838976, i32 2139095040, i32 1065353216, i32 1065353216, i32 1065353216, i32 1065353216, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 3217031168, i32 1, i32 3217031168, i32 3217031168, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 2139095040, i32 1075838976, i32 1075838976, i32 1075838976, i32 1075838976, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 2139095040, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 4286578688, i32 4286578688, i32 1, i32 1, i32 1065353216, i32 1, i32 1075838976, i32 2139095040, i32 1, i32 1, i32 1, i32 1, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344]
@fmaximumnum_float_name = private constant [18 x i8] c"fmaximumnum_float\00"
declare float @fminimumnum_float(ptr, float)
@fminimumnum_float_expected = internal constant [100 x i32] [i32 0, i32 2147483648, i32 0, i32 3217031168, i32 0, i32 0, i32 4286578688, i32 0, i32 0, i32 0, i32 2147483648, i32 2147483648, i32 2147483648, i32 3217031168, i32 2147483648, i32 2147483648, i32 4286578688, i32 2147483648, i32 2147483648, i32 2147483648, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1065353216, i32 1065353216, i32 4286578688, i32 1, i32 1065353216, i32 1065353216, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 4286578688, i32 3217031168, i32 3217031168, i32 3217031168, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 1075838976, i32 4286578688, i32 1, i32 1075838976, i32 1075838976, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2139095040, i32 2139095040, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 0, i32 2147483648, i32 1, i32 3217031168, i32 1, i32 1, i32 4286578688, i32 1, i32 1, i32 1, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344]
@fminimumnum_float_other = internal constant [100 x i32] [i32 0, i32 2147483648, i32 0, i32 3217031168, i32 0, i32 0, i32 4286578688, i32 0, i32 0, i32 0, i32 2147483648, i32 2147483648, i32 2147483648, i32 3217031168, i32 2147483648, i32 2147483648, i32 4286578688, i32 2147483648, i32 2147483648, i32 2147483648, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1065353216, i32 1065353216, i32 4286578688, i32 1, i32 1065353216, i32 1065353216, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 3217031168, i32 4286578688, i32 3217031168, i32 3217031168, i32 3217031168, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 1075838976, i32 4286578688, i32 1, i32 1075838976, i32 1075838976, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2139095040, i32 2139095040, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 4286578688, i32 0, i32 2147483648, i32 1, i32 3217031168, i32 1, i32 1, i32 4286578688, i32 1, i32 1, i32 1, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 2143289344]
@fminimumnum_float_name = private constant [18 x i8] c"fminimumnum_float\00"
declare float @xchg_float(ptr, float)
@xchg_float_expected = internal constant [100 x i32] [i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993]
@xchg_float_other = internal constant [100 x i32] [i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993, i32 0, i32 2147483648, i32 1065353216, i32 3217031168, i32 1075838976, i32 2139095040, i32 4286578688, i32 1, i32 2143289344, i32 4290772993]
@xchg_float_name = private constant [11 x i8] c"xchg_float\00"
@values_double = internal constant [10 x i64] [i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369]

; As @run_i64, for a floating-point operation on @cell_i64: the old value
; is returned exactly, and the new one is %expected or %other, or a NaN.
define internal void @run_double(ptr %f, ptr %values, ptr %expected, ptr %other, ptr %name) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i_next, %outer_end ]
  %ok_outer = phi i1 [ true, %entry ], [ %ok_inner_end, %outer_end ]
  %a_slot = getelementptr i64, ptr %values, i64 %i
  %a = load i64, ptr %a_slot
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j_next, %inner ]
  %ok = phi i1 [ %ok_outer, %outer ], [ %ok_next, %inner ]
  %b_slot = getelementptr i64, ptr %values, i64 %j
  %b = load double, ptr %b_slot
  store i64 %a, ptr @cell_i64
  %r = call double %f(ptr @cell_i64, double %b)
  %r_bits = bitcast double %r to i64
  %now = load i64, ptr @cell_i64
  %row = mul i64 %i, 10
  %k = add i64 %row, %j
  %e_slot = getelementptr i64, ptr %expected, i64 %k
  %e = load i64, ptr %e_slot
  %o_slot = getelementptr i64, ptr %other, i64 %k
  %o = load i64, ptr %o_slot
  %old_ok = icmp eq i64 %r_bits, %a
  %new_ok = call i1 @same_float_i64(i64 %now, i64 %e, i64 %o)
  %both = and i1 %old_ok, %new_ok
  %ok_next = and i1 %ok, %both
  %j_next = add i64 %j, 1
  %inner_done = icmp eq i64 %j_next, 10
  br i1 %inner_done, label %outer_end, label %inner
outer_end:
  %ok_inner_end = phi i1 [ %ok_next, %inner ]
  %i_next = add i64 %i, 1
  %outer_done = icmp eq i64 %i_next, 10
  br i1 %outer_done, label %done, label %outer
done:
  call void @check(i1 %ok_inner_end, ptr %name)
  ret void
}
declare double @fadd_double(ptr, double)
@fadd_double_expected = internal constant [100 x i64] [i64 0, i64 0, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 4607182418800017408, i64 4607182418800017408, i64 4611686018427387904, i64 13826050856027422720, i64 4615063718147915776, i64 9218868437227405312, i64 18442240474082181120, i64 4607182418800017408, i64 9221120237041090560, i64 9221120237041090560, i64 13832806255468478464, i64 13832806255468478464, i64 13826050856027422720, i64 13837309855095848960, i64 4607182418800017408, i64 9218868437227405312, i64 18442240474082181120, i64 13832806255468478464, i64 9221120237041090560, i64 9221120237041090560, i64 4612811918334230528, i64 4612811918334230528, i64 4615063718147915776, i64 4607182418800017408, i64 4617315517961601024, i64 9218868437227405312, i64 18442240474082181120, i64 4612811918334230528, i64 9221120237041090560, i64 9221120237041090560, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9221120237041090560, i64 9218868437227405312, i64 9221120237041090560, i64 9221120237041090560, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 9221120237041090560, i64 18442240474082181120, i64 18442240474082181120, i64 9221120237041090560, i64 9221120237041090560, i64 1, i64 1, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 2, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560]
@fadd_double_other = internal constant [100 x i64] [i64 0, i64 0, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 4607182418800017408, i64 4607182418800017408, i64 4611686018427387904, i64 13826050856027422720, i64 4615063718147915776, i64 9218868437227405312, i64 18442240474082181120, i64 4607182418800017408, i64 9221120237041090560, i64 9221120237041090560, i64 13832806255468478464, i64 13832806255468478464, i64 13826050856027422720, i64 13837309855095848960, i64 4607182418800017408, i64 9218868437227405312, i64 18442240474082181120, i64 13832806255468478464, i64 9221120237041090560, i64 9221120237041090560, i64 4612811918334230528, i64 4612811918334230528, i64 4615063718147915776, i64 4607182418800017408, i64 4617315517961601024, i64 9218868437227405312, i64 18442240474082181120, i64 4612811918334230528, i64 9221120237041090560, i64 9221120237041090560, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9221120237041090560, i64 9218868437227405312, i64 9221120237041090560, i64 9221120237041090560, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 9221120237041090560, i64 18442240474082181120, i64 18442240474082181120, i64 9221120237041090560, i64 9221120237041090560, i64 1, i64 1, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 2, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560]
@fadd_double_name = private constant [12 x i8] c"fadd_double\00"
declare double @fsub_double(ptr, double)
@fsub_double_expected = internal constant [100 x i64] [i64 0, i64 0, i64 13830554455654793216, i64 4609434218613702656, i64 13836183955189006336, i64 18442240474082181120, i64 9218868437227405312, i64 9223372036854775809, i64 9221120237041090560, i64 9221120237041090560, i64 9223372036854775808, i64 0, i64 13830554455654793216, i64 4609434218613702656, i64 13836183955189006336, i64 18442240474082181120, i64 9218868437227405312, i64 9223372036854775809, i64 9221120237041090560, i64 9221120237041090560, i64 4607182418800017408, i64 4607182418800017408, i64 0, i64 4612811918334230528, i64 13832806255468478464, i64 18442240474082181120, i64 9218868437227405312, i64 4607182418800017408, i64 9221120237041090560, i64 9221120237041090560, i64 13832806255468478464, i64 13832806255468478464, i64 13836183955189006336, i64 0, i64 13839561654909534208, i64 18442240474082181120, i64 9218868437227405312, i64 13832806255468478464, i64 9221120237041090560, i64 9221120237041090560, i64 4612811918334230528, i64 4612811918334230528, i64 4609434218613702656, i64 4616189618054758400, i64 0, i64 18442240474082181120, i64 9218868437227405312, i64 4612811918334230528, i64 9221120237041090560, i64 9221120237041090560, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9221120237041090560, i64 9218868437227405312, i64 9218868437227405312, i64 9221120237041090560, i64 9221120237041090560, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 9221120237041090560, i64 18442240474082181120, i64 9221120237041090560, i64 9221120237041090560, i64 1, i64 1, i64 13830554455654793216, i64 4609434218613702656, i64 13836183955189006336, i64 18442240474082181120, i64 9218868437227405312, i64 0, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560]
@fsub_double_other = internal constant [100 x i64] [i64 0, i64 0, i64 13830554455654793216, i64 4609434218613702656, i64 13836183955189006336, i64 18442240474082181120, i64 9218868437227405312, i64 9223372036854775809, i64 9221120237041090560, i64 9221120237041090560, i64 9223372036854775808, i64 0, i64 13830554455654793216, i64 4609434218613702656, i64 13836183955189006336, i64 18442240474082181120, i64 9218868437227405312, i64 9223372036854775809, i64 9221120237041090560, i64 9221120237041090560, i64 4607182418800017408, i64 4607182418800017408, i64 0, i64 4612811918334230528, i64 13832806255468478464, i64 18442240474082181120, i64 9218868437227405312, i64 4607182418800017408, i64 9221120237041090560, i64 9221120237041090560, i64 13832806255468478464, i64 13832806255468478464, i64 13836183955189006336, i64 0, i64 13839561654909534208, i64 18442240474082181120, i64 9218868437227405312, i64 13832806255468478464, i64 9221120237041090560, i64 9221120237041090560, i64 4612811918334230528, i64 4612811918334230528, i64 4609434218613702656, i64 4616189618054758400, i64 0, i64 18442240474082181120, i64 9218868437227405312, i64 4612811918334230528, i64 9221120237041090560, i64 9221120237041090560, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9221120237041090560, i64 9218868437227405312, i64 9218868437227405312, i64 9221120237041090560, i64 9221120237041090560, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 9221120237041090560, i64 18442240474082181120, i64 9221120237041090560, i64 9221120237041090560, i64 1, i64 1, i64 13830554455654793216, i64 4609434218613702656, i64 13836183955189006336, i64 18442240474082181120, i64 9218868437227405312, i64 0, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560]
@fsub_double_name = private constant [12 x i8] c"fsub_double\00"
declare double @fmax_double(ptr, double)
@fmax_double_expected = internal constant [100 x i64] [i64 0, i64 0, i64 4607182418800017408, i64 0, i64 4612811918334230528, i64 9218868437227405312, i64 0, i64 1, i64 0, i64 0, i64 9223372036854775808, i64 9223372036854775808, i64 4607182418800017408, i64 9223372036854775808, i64 4612811918334230528, i64 9218868437227405312, i64 9223372036854775808, i64 1, i64 9223372036854775808, i64 9223372036854775808, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4612811918334230528, i64 9218868437227405312, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 13832806255468478464, i64 1, i64 13832806255468478464, i64 13832806255468478464, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 9218868437227405312, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 18442240474082181120, i64 18442240474082181120, i64 1, i64 1, i64 4607182418800017408, i64 1, i64 4612811918334230528, i64 9218868437227405312, i64 1, i64 1, i64 1, i64 1, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560]
@fmax_double_other = internal constant [100 x i64] [i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 0, i64 4612811918334230528, i64 9218868437227405312, i64 0, i64 1, i64 0, i64 0, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 9223372036854775808, i64 4612811918334230528, i64 9218868437227405312, i64 9223372036854775808, i64 1, i64 9223372036854775808, i64 9223372036854775808, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4612811918334230528, i64 9218868437227405312, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 13832806255468478464, i64 1, i64 13832806255468478464, i64 13832806255468478464, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 9218868437227405312, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 18442240474082181120, i64 18442240474082181120, i64 1, i64 1, i64 4607182418800017408, i64 1, i64 4612811918334230528, i64 9218868437227405312, i64 1, i64 1, i64 1, i64 1, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560]
@fmax_double_name = private constant [12 x i8] c"fmax_double\00"
declare double @fmin_double(ptr, double)
@fmin_double_expected = internal constant [100 x i64] [i64 0, i64 0, i64 0, i64 13832806255468478464, i64 0, i64 0, i64 18442240474082181120, i64 0, i64 0, i64 0, i64 9223372036854775808, i64 9223372036854775808, i64 9223372036854775808, i64 13832806255468478464, i64 9223372036854775808, i64 9223372036854775808, i64 18442240474082181120, i64 9223372036854775808, i64 9223372036854775808, i64 9223372036854775808, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4607182418800017408, i64 4607182418800017408, i64 18442240474082181120, i64 1, i64 4607182418800017408, i64 4607182418800017408, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 18442240474082181120, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 4612811918334230528, i64 18442240474082181120, i64 1, i64 4612811918334230528, i64 4612811918334230528, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9218868437227405312, i64 9218868437227405312, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 0, i64 9223372036854775808, i64 1, i64 13832806255468478464, i64 1, i64 1, i64 18442240474082181120, i64 1, i64 1, i64 1, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560]
@fmin_double_other = internal constant [100 x i64] [i64 0, i64 9223372036854775808, i64 0, i64 13832806255468478464, i64 0, i64 0, i64 18442240474082181120, i64 0, i64 0, i64 0, i64 0, i64 9223372036854775808, i64 9223372036854775808, i64 13832806255468478464, i64 9223372036854775808, i64 9223372036854775808, i64 18442240474082181120, i64 9223372036854775808, i64 9223372036854775808, i64 9223372036854775808, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4607182418800017408, i64 4607182418800017408, i64 18442240474082181120, i64 1, i64 4607182418800017408, i64 4607182418800017408, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 18442240474082181120, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 4612811918334230528, i64 18442240474082181120, i64 1, i64 4612811918334230528, i64 4612811918334230528, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9218868437227405312, i64 9218868437227405312, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 0, i64 9223372036854775808, i64 1, i64 13832806255468478464, i64 1, i64 1, i64 18442240474082181120, i64 1, i64 1, i64 1, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560]
@fmin_double_name = private constant [12 x i8] c"fmin_double\00"
declare double @fmaximum_double(ptr, double)
@fmaximum_double_expected = internal constant [100 x i64] [i64 0, i64 0, i64 4607182418800017408, i64 0, i64 4612811918334230528, i64 9218868437227405312, i64 0, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 9223372036854775808, i64 4612811918334230528, i64 9218868437227405312, i64 9223372036854775808, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4612811918334230528, i64 9218868437227405312, i64 4607182418800017408, i64 4607182418800017408, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 13832806255468478464, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 9218868437227405312, i64 4612811918334230528, i64 4612811918334230528, i64 9221120237041090560, i64 9221120237041090560, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 1, i64 1, i64 4607182418800017408, i64 1, i64 4612811918334230528, i64 9218868437227405312, i64 1, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560]
@fmaximum_double_other = internal constant [100 x i64] [i64 0, i64 0, i64 4607182418800017408, i64 0, i64 4612811918334230528, i64 9218868437227405312, i64 0, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 9223372036854775808, i64 4612811918334230528, i64 9218868437227405312, i64 9223372036854775808, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4612811918334230528, i64 9218868437227405312, i64 4607182418800017408, i64 4607182418800017408, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 13832806255468478464, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 9218868437227405312, i64 4612811918334230528, i64 4612811918334230528, i64 9221120237041090560, i64 9221120237041090560, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 1, i64 1, i64 4607182418800017408, i64 1, i64 4612811918334230528, i64 9218868437227405312, i64 1, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560]
@fmaximum_double_name = private constant [16 x i8] c"fmaximum_double\00"
declare double @fminimum_double(ptr, double)
@fminimum_double_expected = internal constant [100 x i64] [i64 0, i64 9223372036854775808, i64 0, i64 13832806255468478464, i64 0, i64 0, i64 18442240474082181120, i64 0, i64 9221120237041090560, i64 9221120237041090560, i64 9223372036854775808, i64 9223372036854775808, i64 9223372036854775808, i64 13832806255468478464, i64 9223372036854775808, i64 9223372036854775808, i64 18442240474082181120, i64 9223372036854775808, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4607182418800017408, i64 4607182418800017408, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 18442240474082181120, i64 13832806255468478464, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 4612811918334230528, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 1, i64 13832806255468478464, i64 1, i64 1, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560]
@fminimum_double_other = internal constant [100 x i64] [i64 0, i64 9223372036854775808, i64 0, i64 13832806255468478464, i64 0, i64 0, i64 18442240474082181120, i64 0, i64 9221120237041090560, i64 9221120237041090560, i64 9223372036854775808, i64 9223372036854775808, i64 9223372036854775808, i64 13832806255468478464, i64 9223372036854775808, i64 9223372036854775808, i64 18442240474082181120, i64 9223372036854775808, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4607182418800017408, i64 4607182418800017408, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 18442240474082181120, i64 13832806255468478464, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 4612811918334230528, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 1, i64 13832806255468478464, i64 1, i64 1, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560, i64 9221120237041090560]
@fminimum_double_name = private constant [16 x i8] c"fminimum_double\00"
declare double @fmaximumnum_double(ptr, double)
@fmaximumnum_double_expected = internal constant [100 x i64] [i64 0, i64 0, i64 4607182418800017408, i64 0, i64 4612811918334230528, i64 9218868437227405312, i64 0, i64 1, i64 0, i64 0, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 9223372036854775808, i64 4612811918334230528, i64 9218868437227405312, i64 9223372036854775808, i64 1, i64 9223372036854775808, i64 9223372036854775808, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4612811918334230528, i64 9218868437227405312, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 13832806255468478464, i64 1, i64 13832806255468478464, i64 13832806255468478464, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 9218868437227405312, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 18442240474082181120, i64 18442240474082181120, i64 1, i64 1, i64 4607182418800017408, i64 1, i64 4612811918334230528, i64 9218868437227405312, i64 1, i64 1, i64 1, i64 1, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560]
@fmaximumnum_double_other = internal constant [100 x i64] [i64 0, i64 0, i64 4607182418800017408, i64 0, i64 4612811918334230528, i64 9218868437227405312, i64 0, i64 1, i64 0, i64 0, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 9223372036854775808, i64 4612811918334230528, i64 9218868437227405312, i64 9223372036854775808, i64 1, i64 9223372036854775808, i64 9223372036854775808, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4612811918334230528, i64 9218868437227405312, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 4607182418800017408, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 13832806255468478464, i64 1, i64 13832806255468478464, i64 13832806255468478464, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 9218868437227405312, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 4612811918334230528, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 9218868437227405312, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 18442240474082181120, i64 18442240474082181120, i64 1, i64 1, i64 4607182418800017408, i64 1, i64 4612811918334230528, i64 9218868437227405312, i64 1, i64 1, i64 1, i64 1, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560]
@fmaximumnum_double_name = private constant [19 x i8] c"fmaximumnum_double\00"
declare double @fminimumnum_double(ptr, double)
@fminimumnum_double_expected = internal constant [100 x i64] [i64 0, i64 9223372036854775808, i64 0, i64 13832806255468478464, i64 0, i64 0, i64 18442240474082181120, i64 0, i64 0, i64 0, i64 9223372036854775808, i64 9223372036854775808, i64 9223372036854775808, i64 13832806255468478464, i64 9223372036854775808, i64 9223372036854775808, i64 18442240474082181120, i64 9223372036854775808, i64 9223372036854775808, i64 9223372036854775808, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4607182418800017408, i64 4607182418800017408, i64 18442240474082181120, i64 1, i64 4607182418800017408, i64 4607182418800017408, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 18442240474082181120, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 4612811918334230528, i64 18442240474082181120, i64 1, i64 4612811918334230528, i64 4612811918334230528, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9218868437227405312, i64 9218868437227405312, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 0, i64 9223372036854775808, i64 1, i64 13832806255468478464, i64 1, i64 1, i64 18442240474082181120, i64 1, i64 1, i64 1, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560]
@fminimumnum_double_other = internal constant [100 x i64] [i64 0, i64 9223372036854775808, i64 0, i64 13832806255468478464, i64 0, i64 0, i64 18442240474082181120, i64 0, i64 0, i64 0, i64 9223372036854775808, i64 9223372036854775808, i64 9223372036854775808, i64 13832806255468478464, i64 9223372036854775808, i64 9223372036854775808, i64 18442240474082181120, i64 9223372036854775808, i64 9223372036854775808, i64 9223372036854775808, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4607182418800017408, i64 4607182418800017408, i64 18442240474082181120, i64 1, i64 4607182418800017408, i64 4607182418800017408, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 18442240474082181120, i64 13832806255468478464, i64 13832806255468478464, i64 13832806255468478464, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 4612811918334230528, i64 18442240474082181120, i64 1, i64 4612811918334230528, i64 4612811918334230528, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9218868437227405312, i64 9218868437227405312, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 18442240474082181120, i64 0, i64 9223372036854775808, i64 1, i64 13832806255468478464, i64 1, i64 1, i64 18442240474082181120, i64 1, i64 1, i64 1, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 9221120237041090560]
@fminimumnum_double_name = private constant [19 x i8] c"fminimumnum_double\00"
declare double @xchg_double(ptr, double)
@xchg_double_expected = internal constant [100 x i64] [i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369]
@xchg_double_other = internal constant [100 x i64] [i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13832806255468478464, i64 4612811918334230528, i64 9218868437227405312, i64 18442240474082181120, i64 1, i64 9221120237041090560, i64 18444492273895866369]
@xchg_double_name = private constant [12 x i8] c"xchg_double\00"
declare void @nand_unread(ptr, i32)
declare i1 @set_bit(ptr)
declare i64 @max_constant_branch(ptr)
declare i16 @xor_each(ptr, ptr, i64)
declare i8 @volatile_and(ptr, i8)
declare i32 @local_umin(i32, i32)
@xor_values = internal constant [3 x i16] [i16 1, i16 2, i16 4]
@nand_unread_name = private constant [12 x i8] c"nand_unread\00"
@set_bit_name = private constant [8 x i8] c"set_bit\00"
@max_constant_name = private constant [13 x i8] c"max_constant\00"
@xor_each_name = private constant [9 x i8] c"xor_each\00"
@volatile_and_name = private constant [13 x i8] c"volatile_and\00"
@local_umin_name = private constant [11 x i8] c"local_umin\00"

define i32 @main() {
  call void @run_i8(ptr @and_i8, ptr @values_i8, ptr @and_i8_expected, ptr @and_i8_name)
  call void @run_i8(ptr @or_i8, ptr @values_i8, ptr @or_i8_expected, ptr @or_i8_name)
  call void @run_i8(ptr @xor_i8, ptr @values_i8, ptr @xor_i8_expected, ptr @xor_i8_name)
  call void @run_i8(ptr @nand_i8, ptr @values_i8, ptr @nand_i8_expected, ptr @nand_i8_name)
  call void @run_i8(ptr @max_i8, ptr @values_i8, ptr @max_i8_expected, ptr @max_i8_name)
  call void @run_i8(ptr @min_i8, ptr @values_i8, ptr @min_i8_expected, ptr @min_i8_name)
  call void @run_i8(ptr @umax_i8, ptr @values_i8, ptr @umax_i8_expected, ptr @umax_i8_name)
  call void @run_i8(ptr @umin_i8, ptr @values_i8, ptr @umin_i8_expected, ptr @umin_i8_name)
  call void @run_i8(ptr @uinc_wrap_i8, ptr @values_i8, ptr @uinc_wrap_i8_expected, ptr @uinc_wrap_i8_name)
  call void @run_i8(ptr @udec_wrap_i8, ptr @values_i8, ptr @udec_wrap_i8_expected, ptr @udec_wrap_i8_name)
  call void @run_i8(ptr @usub_cond_i8, ptr @values_i8, ptr @usub_cond_i8_expected, ptr @usub_cond_i8_name)
  call void @run_i8(ptr @usub_sat_i8, ptr @values_i8, ptr @usub_sat_i8_expected, ptr @usub_sat_i8_name)
  call void @run_i16(ptr @and_i16, ptr @values_i16, ptr @and_i16_expected, ptr @and_i16_name)
  call void @run_i16(ptr @or_i16, ptr @values_i16, ptr @or_i16_expected, ptr @or_i16_name)
  call void @run_i16(ptr @xor_i16, ptr @values_i16, ptr @xor_i16_expected, ptr @xor_i16_name)
  call void @run_i16(ptr @nand_i16, ptr @values_i16, ptr @nand_i16_expected, ptr @nand_i16_name)
  call void @run_i16(ptr @max_i16, ptr @values_i16, ptr @max_i16_expected, ptr @max_i16_name)
  call void @run_i16(ptr @min_i16, ptr @values_i16, ptr @min_i16_expected, ptr @min_i16_name)
  call void @run_i16(ptr @umax_i16, ptr @values_i16, ptr @umax_i16_expected, ptr @umax_i16_name)
  call void @run_i16(ptr @umin_i16, ptr @values_i16, ptr @umin_i16_expected, ptr @umin_i16_name)
  call void @run_i16(ptr @uinc_wrap_i16, ptr @values_i16, ptr @uinc_wrap_i16_expected, ptr @uinc_wrap_i16_name)
  call void @run_i16(ptr @udec_wrap_i16, ptr @values_i16, ptr @udec_wrap_i16_expected, ptr @udec_wrap_i16_name)
  call void @run_i16(ptr @usub_cond_i16, ptr @values_i16, ptr @usub_cond_i16_expected, ptr @usub_cond_i16_name)
  call void @run_i16(ptr @usub_sat_i16, ptr @values_i16, ptr @usub_sat_i16_expected, ptr @usub_sat_i16_name)
  call void @run_i32(ptr @and_i32, ptr @values_i32, ptr @and_i32_expected, ptr @and_i32_name)
  call void @run_i32(ptr @or_i32, ptr @values_i32, ptr @or_i32_expected, ptr @or_i32_name)
  call void @run_i32(ptr @xor_i32, ptr @values_i32, ptr @xor_i32_expected, ptr @xor_i32_name)
  call void @run_i32(ptr @nand_i32, ptr @values_i32, ptr @nand_i32_expected, ptr @nand_i32_name)
  call void @run_i32(ptr @max_i32, ptr @values_i32, ptr @max_i32_expected, ptr @max_i32_name)
  call void @run_i32(ptr @min_i32, ptr @values_i32, ptr @min_i32_expected, ptr @min_i32_name)
  call void @run_i32(ptr @umax_i32, ptr @values_i32, ptr @umax_i32_expected, ptr @umax_i32_name)
  call void @run_i32(ptr @umin_i32, ptr @values_i32, ptr @umin_i32_expected, ptr @umin_i32_name)
  call void @run_i32(ptr @uinc_wrap_i32, ptr @values_i32, ptr @uinc_wrap_i32_expected, ptr @uinc_wrap_i32_name)
  call void @run_i32(ptr @udec_wrap_i32, ptr @values_i32, ptr @udec_wrap_i32_expected, ptr @udec_wrap_i32_name)
  call void @run_i32(ptr @usub_cond_i32, ptr @values_i32, ptr @usub_cond_i32_expected, ptr @usub_cond_i32_name)
  call void @run_i32(ptr @usub_sat_i32, ptr @values_i32, ptr @usub_sat_i32_expected, ptr @usub_sat_i32_name)
  call void @run_i64(ptr @and_i64, ptr @values_i64, ptr @and_i64_expected, ptr @and_i64_name)
  call void @run_i64(ptr @or_i64, ptr @values_i64, ptr @or_i64_expected, ptr @or_i64_name)
  call void @run_i64(ptr @xor_i64, ptr @values_i64, ptr @xor_i64_expected, ptr @xor_i64_name)
  call void @run_i64(ptr @nand_i64, ptr @values_i64, ptr @nand_i64_expected, ptr @nand_i64_name)
  call void @run_i64(ptr @max_i64, ptr @values_i64, ptr @max_i64_expected, ptr @max_i64_name)
  call void @run_i64(ptr @min_i64, ptr @values_i64, ptr @min_i64_expected, ptr @min_i64_name)
  call void @run_i64(ptr @umax_i64, ptr @values_i64, ptr @umax_i64_expected, ptr @umax_i64_name)
  call void @run_i64(ptr @umin_i64, ptr @values_i64, ptr @umin_i64_expected, ptr @umin_i64_name)
  call void @run_i64(ptr @uinc_wrap_i64, ptr @values_i64, ptr @uinc_wrap_i64_expected, ptr @uinc_wrap_i64_name)
  call void @run_i64(ptr @udec_wrap_i64, ptr @values_i64, ptr @udec_wrap_i64_expected, ptr @udec_wrap_i64_name)
  call void @run_i64(ptr @usub_cond_i64, ptr @values_i64, ptr @usub_cond_i64_expected, ptr @usub_cond_i64_name)
  call void @run_i64(ptr @usub_sat_i64, ptr @values_i64, ptr @usub_sat_i64_expected, ptr @usub_sat_i64_name)
  call void @run_float(ptr @fadd_float, ptr @values_float, ptr @fadd_float_expected, ptr @fadd_float_other, ptr @fadd_float_name)
  call void @run_float(ptr @fsub_float, ptr @values_float, ptr @fsub_float_expected, ptr @fsub_float_other, ptr @fsub_float_name)
  call void @run_float(ptr @fmax_float, ptr @values_float, ptr @fmax_float_expected, ptr @fmax_float_other, ptr @fmax_float_name)
  call void @run_float(ptr @fmin_float, ptr @values_float, ptr @fmin_float_expected, ptr @fmin_float_other, ptr @fmin_float_name)
  call void @run_float(ptr @fmaximum_float, ptr @values_float, ptr @fmaximum_float_expected, ptr @fmaximum_float_other, ptr @fmaximum_float_name)
  call void @run_float(ptr @fminimum_float, ptr @values_float, ptr @fminimum_float_expected, ptr @fminimum_float_other, ptr @fminimum_float_name)
  call void @run_float(ptr @fmaximumnum_float, ptr @values_float, ptr @fmaximumnum_float_expected, ptr @fmaximumnum_float_other, ptr @fmaximumnum_float_name)
  call void @run_float(ptr @fminimumnum_float, ptr @values_float, ptr @fminimumnum_float_expected, ptr @fminimumnum_float_other, ptr @fminimumnum_float_name)
  call void @run_float(ptr @xchg_float, ptr @values_float, ptr @xchg_float_expected, ptr @xchg_float_other, ptr @xchg_float_name)
  call void @run_double(ptr @fadd_double, ptr @values_double, ptr @fadd_double_expected, ptr @fadd_double_other, ptr @fadd_double_name)
  call void @run_double(ptr @fsub_double, ptr @values_double, ptr @fsub_double_expected, ptr @fsub_double_other, ptr @fsub_double_name)
  call void @run_double(ptr @fmax_double, ptr @values_double, ptr @fmax_double_expected, ptr @fmax_double_other, ptr @fmax_double_name)
  call void @run_double(ptr @fmin_double, ptr @values_double, ptr @fmin_double_expected, ptr @fmin_double_other, ptr @fmin_double_name)
  call void @run_double(ptr @fmaximum_double, ptr @values_double, ptr @fmaximum_double_expected, ptr @fmaximum_double_other, ptr @fmaximum_double_name)
  call void @run_double(ptr @fminimum_double, ptr @values_double, ptr @fminimum_double_expected, ptr @fminimum_double_other, ptr @fminimum_double_name)
  call void @run_double(ptr @fmaximumnum_double, ptr @values_double, ptr @fmaximumnum_double_expected, ptr @fmaximumnum_double_other, ptr @fmaximumnum_double_name)
  call void @run_double(ptr @fminimumnum_double, ptr @values_double, ptr @fminimumnum_double_expected, ptr @fminimumnum_double_other, ptr @fminimumnum_double_name)
  call void @run_double(ptr @xchg_double, ptr @values_double, ptr @xchg_double_expected, ptr @xchg_double_other, ptr @xchg_double_name)

  ; nand of 0b1100 and 0b1010 is ~0b1000.
  store i32 12, ptr @cell_i32
  call void @nand_unread(ptr @cell_i32, i32 10)
  %nand = load i32, ptr @cell_i32
  %nand_ok = icmp eq i32 %nand, -9
  call void @check(i1 %nand_ok, ptr @nand_unread_name)

  store i32 1, ptr @cell_i32
  %bit_first = call i1 @set_bit(ptr @cell_i32)
  %bit_second = call i1 @set_bit(ptr @cell_i32)
  %bit_now = load i32, ptr @cell_i32
  %bit_ok1 = xor i1 %bit_first, true
  %bit_ok2 = icmp eq i32 %bit_now, 5
  %bit_ok12 = and i1 %bit_ok1, %bit_ok2
  %bit_ok = and i1 %bit_ok12, %bit_second
  call void @check(i1 %bit_ok, ptr @set_bit_name)

  store i64 7, ptr @cell_i64
  %max_low = call i64 @max_constant_branch(ptr @cell_i64)
  %max_high = call i64 @max_constant_branch(ptr @cell_i64)
  store i64 300, ptr @cell_i64
  %max_above = call i64 @max_constant_branch(ptr @cell_i64)
  %max_kept = load i64, ptr @cell_i64
  %max_ok1 = icmp eq i64 %max_low, 1
  %max_ok2 = icmp eq i64 %max_high, 200
  %max_ok3 = icmp eq i64 %max_above, 600
  %max_ok4 = icmp eq i64 %max_kept, 300
  %max_ok12 = and i1 %max_ok1, %max_ok2
  %max_ok34 = and i1 %max_ok3, %max_ok4
  %max_ok = and i1 %max_ok12, %max_ok34
  call void @check(i1 %max_ok, ptr @max_constant_name)

  ; 0, 1, 1^2 = 3, 3^4 = 7: old values 0 + 1 + 3 = 4, then 7.
  store i16 0, ptr @cell_i16
  %xor_sum = call i16 @xor_each(ptr @cell_i16, ptr @xor_values, i64 3)
  %xor_now = load i16, ptr @cell_i16
  %xor_ok1 = icmp eq i16 %xor_sum, 4
  %xor_ok2 = icmp eq i16 %xor_now, 7
  %xor_ok = and i1 %xor_ok1, %xor_ok2
  call void @check(i1 %xor_ok, ptr @xor_each_name)

  store i8 -16, ptr @cell_i8
  %and_old = call i8 @volatile_and(ptr @cell_i8, i8 60)
  %and_now = load i8, ptr @cell_i8
  %and_ok1 = icmp eq i8 %and_old, -16
  %and_ok2 = icmp eq i8 %and_now, 48
  %and_ok = and i1 %and_ok1, %and_ok2
  call void @check(i1 %and_ok, ptr @volatile_and_name)

  ; 9 then min(9, 4) = 4: 13; 4 then 4: 8.
  %umin1 = call i32 @local_umin(i32 9, i32 4)
  %umin2 = call i32 @local_umin(i32 4, i32 -1)
  %umin_ok1 = icmp eq i32 %umin1, 13
  %umin_ok2 = icmp eq i32 %umin2, 8
  %umin_ok = and i1 %umin_ok1, %umin_ok2
  call void @check(i1 %umin_ok, ptr @local_umin_name)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
