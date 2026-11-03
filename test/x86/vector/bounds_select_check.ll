; Scalar reference for bounds_select_lanes.ll. Test both gates, every pair
; of boundary/NaN/infinity inputs, varied limits and mixed lanes. The input
; and output pointers are unaligned; canaries detect writes outside the result.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)

declare void @bounds_16xi8_0(ptr, ptr, i8, i1, ptr)
@n.16xi8_0 = private constant [8 x i8] c"16xi8_0\00"

declare void @bounds_32xi8_2(ptr, ptr, i8, i1, ptr)
@n.32xi8_2 = private constant [8 x i8] c"32xi8_2\00"

declare void @bounds_8xi16_0(ptr, ptr, i16, i1, ptr)
@n.8xi16_0 = private constant [8 x i8] c"8xi16_0\00"

declare void @bounds_16xi16_2(ptr, ptr, i16, i1, ptr)
@n.16xi16_2 = private constant [9 x i8] c"16xi16_2\00"

declare void @bounds_4xi32_0(ptr, ptr, i32, i1, ptr)
@n.4xi32_0 = private constant [8 x i8] c"4xi32_0\00"

declare void @bounds_8xi32_2(ptr, ptr, i32, i1, ptr)
@n.8xi32_2 = private constant [8 x i8] c"8xi32_2\00"

declare void @bounds_2xi64_1(ptr, ptr, i64, i1, ptr)
@n.2xi64_1 = private constant [8 x i8] c"2xi64_1\00"

declare void @bounds_4xi64_2(ptr, ptr, i64, i1, ptr)
@n.4xi64_2 = private constant [8 x i8] c"4xi64_2\00"

declare void @bounds_2xi64_0(ptr, ptr, i64, i1, ptr)
@n.2xi64_0 = private constant [8 x i8] c"2xi64_0\00"

declare void @bounds_4xfloat_0(ptr, ptr, float, i1, ptr)
@n.4xfloat_0 = private constant [10 x i8] c"4xfloat_0\00"

declare void @bounds_8xfloat_2(ptr, ptr, float, i1, ptr)
@n.8xfloat_2 = private constant [10 x i8] c"8xfloat_2\00"

declare void @bounds_2xdouble_0(ptr, ptr, double, i1, ptr)
@n.2xdouble_0 = private constant [11 x i8] c"2xdouble_0\00"

declare void @bounds_4xdouble_2(ptr, ptr, double, i1, ptr)
@n.4xdouble_2 = private constant [11 x i8] c"4xdouble_2\00"

@table_i8 = private constant [16 x i8] [i8 0, i8 1, i8 -1, i8 2, i8 -2, i8 3, i8 -3, i8 127, i8 -128, i8 126, i8 -127, i8 7, i8 8, i8 15, i8 16, i8 31]

define void @check_i8(ptr %fn, i32 %lanes, ptr %name) {
entry:
  %a.buffer = alloca [258 x i8], align 16
  %b.buffer = alloca [258 x i8], align 16
  %o.buffer = alloca [258 x i8], align 16
  %a = getelementptr i8, ptr %a.buffer, i64 1
  %b = getelementptr i8, ptr %b.buffer, i64 1
  %o = getelementptr i8, ptr %o.buffer, i64 1
  %bytes = mul i32 %lanes, 1
  %bytes64 = zext i32 %bytes to i64
  %end = getelementptr i8, ptr %o, i64 %bytes64
  br label %cases
cases:
  %case = phi i32 [0, %entry], [%next.case, %done]
  %ai = and i32 %case, 15
  %bi.raw = lshr i32 %case, 4
  %bi = and i32 %bi.raw, 15
  %limit.raw = lshr i32 %case, 8
  %li = and i32 %limit.raw, 15
  %gate.raw = lshr i32 %case, 12
  %gate = trunc i32 %gate.raw to i1
  %lp = getelementptr [16 x i8], ptr @table_i8, i32 0, i32 %li
  %limit = load i8, ptr %lp
  br label %fill
fill:
  %i = phi i32 [0, %cases], [%next.i, %fill]
  %ia.raw = add i32 %ai, %i
  %ia = and i32 %ia.raw, 15
  %ib.raw = sub i32 %bi, %i
  %ib = and i32 %ib.raw, 15
  %ta = getelementptr [16 x i8], ptr @table_i8, i32 0, i32 %ia
  %tb = getelementptr [16 x i8], ptr @table_i8, i32 0, i32 %ib
  %av = load i8, ptr %ta
  %bv = load i8, ptr %tb
  %ap = getelementptr i8, ptr %a, i32 %i
  %bp = getelementptr i8, ptr %b, i32 %i
  store i8 %av, ptr %ap, align 1
  store i8 %bv, ptr %bp, align 1
  %next.i = add i32 %i, 1
  %more.fill = icmp ult i32 %next.i, %lanes
  br i1 %more.fill, label %fill, label %run
run:
  store i8 90, ptr %o.buffer
  store i8 90, ptr %end
  call void %fn(ptr %a, ptr %b, i8 %limit, i1 %gate, ptr %o)
  br label %verify
verify:
  %j = phi i32 [0, %run], [%next.j, %pass]
  %ap2 = getelementptr i8, ptr %a, i32 %j
  %bp2 = getelementptr i8, ptr %b, i32 %j
  %av2 = load i8, ptr %ap2, align 1
  %bv2 = load i8, ptr %bp2, align 1
  %nonnegative = icmp sgt i8 %av2, -1
  %allowed = and i1 %gate, %nonnegative
  %selected = select i1 %allowed, i8 %bv2, i8 -1
  %low = icmp sgt i8 %selected, -1
  %high = icmp slt i8 %selected, %limit
  %inside = and i1 %low, %high
  %expected = zext i1 %inside to i8
  %op = getelementptr i8, ptr %o, i32 %j
  %actual = load i8, ptr %op, align 1
  %eq = icmp eq i8 %expected, %actual
  br i1 %eq, label %pass, label %fail
pass:
  %next.j = add i32 %j, 1
  %more.verify = icmp ult i32 %next.j, %lanes
  br i1 %more.verify, label %verify, label %canaries
canaries:
  %start.byte = load i8, ptr %o.buffer
  %end.byte = load i8, ptr %end
  %start.ok = icmp eq i8 %start.byte, 90
  %end.ok = icmp eq i8 %end.byte, 90
  %canaries.ok = and i1 %start.ok, %end.ok
  br i1 %canaries.ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %old.failures = load i32, ptr @failures
  %new.failures = add i32 %old.failures, 1
  store i32 %new.failures, ptr @failures
  ret void
done:
  %next.case = add i32 %case, 1
  %more.cases = icmp ult i32 %next.case, 8192
  br i1 %more.cases, label %cases, label %exit
exit:
  ret void
}

@table_i16 = private constant [16 x i16] [i16 0, i16 1, i16 -1, i16 2, i16 -2, i16 3, i16 -3, i16 32767, i16 -32768, i16 32766, i16 -32767, i16 7, i16 8, i16 15, i16 16, i16 31]

define void @check_i16(ptr %fn, i32 %lanes, ptr %name) {
entry:
  %a.buffer = alloca [258 x i8], align 16
  %b.buffer = alloca [258 x i8], align 16
  %o.buffer = alloca [258 x i8], align 16
  %a = getelementptr i8, ptr %a.buffer, i64 1
  %b = getelementptr i8, ptr %b.buffer, i64 1
  %o = getelementptr i8, ptr %o.buffer, i64 1
  %bytes = mul i32 %lanes, 2
  %bytes64 = zext i32 %bytes to i64
  %end = getelementptr i8, ptr %o, i64 %bytes64
  br label %cases
cases:
  %case = phi i32 [0, %entry], [%next.case, %done]
  %ai = and i32 %case, 15
  %bi.raw = lshr i32 %case, 4
  %bi = and i32 %bi.raw, 15
  %limit.raw = lshr i32 %case, 8
  %li = and i32 %limit.raw, 15
  %gate.raw = lshr i32 %case, 12
  %gate = trunc i32 %gate.raw to i1
  %lp = getelementptr [16 x i16], ptr @table_i16, i32 0, i32 %li
  %limit = load i16, ptr %lp
  br label %fill
fill:
  %i = phi i32 [0, %cases], [%next.i, %fill]
  %ia.raw = add i32 %ai, %i
  %ia = and i32 %ia.raw, 15
  %ib.raw = sub i32 %bi, %i
  %ib = and i32 %ib.raw, 15
  %ta = getelementptr [16 x i16], ptr @table_i16, i32 0, i32 %ia
  %tb = getelementptr [16 x i16], ptr @table_i16, i32 0, i32 %ib
  %av = load i16, ptr %ta
  %bv = load i16, ptr %tb
  %ap = getelementptr i16, ptr %a, i32 %i
  %bp = getelementptr i16, ptr %b, i32 %i
  store i16 %av, ptr %ap, align 1
  store i16 %bv, ptr %bp, align 1
  %next.i = add i32 %i, 1
  %more.fill = icmp ult i32 %next.i, %lanes
  br i1 %more.fill, label %fill, label %run
run:
  store i8 90, ptr %o.buffer
  store i8 90, ptr %end
  call void %fn(ptr %a, ptr %b, i16 %limit, i1 %gate, ptr %o)
  br label %verify
verify:
  %j = phi i32 [0, %run], [%next.j, %pass]
  %ap2 = getelementptr i16, ptr %a, i32 %j
  %bp2 = getelementptr i16, ptr %b, i32 %j
  %av2 = load i16, ptr %ap2, align 1
  %bv2 = load i16, ptr %bp2, align 1
  %nonnegative = icmp sgt i16 %av2, -1
  %allowed = and i1 %gate, %nonnegative
  %selected = select i1 %allowed, i16 %bv2, i16 -1
  %low = icmp sgt i16 %selected, -1
  %high = icmp slt i16 %selected, %limit
  %inside = and i1 %low, %high
  %expected = zext i1 %inside to i16
  %op = getelementptr i16, ptr %o, i32 %j
  %actual = load i16, ptr %op, align 1
  %eq = icmp eq i16 %expected, %actual
  br i1 %eq, label %pass, label %fail
pass:
  %next.j = add i32 %j, 1
  %more.verify = icmp ult i32 %next.j, %lanes
  br i1 %more.verify, label %verify, label %canaries
canaries:
  %start.byte = load i8, ptr %o.buffer
  %end.byte = load i8, ptr %end
  %start.ok = icmp eq i8 %start.byte, 90
  %end.ok = icmp eq i8 %end.byte, 90
  %canaries.ok = and i1 %start.ok, %end.ok
  br i1 %canaries.ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %old.failures = load i32, ptr @failures
  %new.failures = add i32 %old.failures, 1
  store i32 %new.failures, ptr @failures
  ret void
done:
  %next.case = add i32 %case, 1
  %more.cases = icmp ult i32 %next.case, 8192
  br i1 %more.cases, label %cases, label %exit
exit:
  ret void
}

@table_i32 = private constant [16 x i32] [i32 0, i32 1, i32 -1, i32 2, i32 -2, i32 3, i32 -3, i32 2147483647, i32 -2147483648, i32 2147483646, i32 -2147483647, i32 7, i32 8, i32 15, i32 16, i32 31]

define void @check_i32(ptr %fn, i32 %lanes, ptr %name) {
entry:
  %a.buffer = alloca [258 x i8], align 16
  %b.buffer = alloca [258 x i8], align 16
  %o.buffer = alloca [258 x i8], align 16
  %a = getelementptr i8, ptr %a.buffer, i64 1
  %b = getelementptr i8, ptr %b.buffer, i64 1
  %o = getelementptr i8, ptr %o.buffer, i64 1
  %bytes = mul i32 %lanes, 4
  %bytes64 = zext i32 %bytes to i64
  %end = getelementptr i8, ptr %o, i64 %bytes64
  br label %cases
cases:
  %case = phi i32 [0, %entry], [%next.case, %done]
  %ai = and i32 %case, 15
  %bi.raw = lshr i32 %case, 4
  %bi = and i32 %bi.raw, 15
  %limit.raw = lshr i32 %case, 8
  %li = and i32 %limit.raw, 15
  %gate.raw = lshr i32 %case, 12
  %gate = trunc i32 %gate.raw to i1
  %lp = getelementptr [16 x i32], ptr @table_i32, i32 0, i32 %li
  %limit = load i32, ptr %lp
  br label %fill
fill:
  %i = phi i32 [0, %cases], [%next.i, %fill]
  %ia.raw = add i32 %ai, %i
  %ia = and i32 %ia.raw, 15
  %ib.raw = sub i32 %bi, %i
  %ib = and i32 %ib.raw, 15
  %ta = getelementptr [16 x i32], ptr @table_i32, i32 0, i32 %ia
  %tb = getelementptr [16 x i32], ptr @table_i32, i32 0, i32 %ib
  %av = load i32, ptr %ta
  %bv = load i32, ptr %tb
  %ap = getelementptr i32, ptr %a, i32 %i
  %bp = getelementptr i32, ptr %b, i32 %i
  store i32 %av, ptr %ap, align 1
  store i32 %bv, ptr %bp, align 1
  %next.i = add i32 %i, 1
  %more.fill = icmp ult i32 %next.i, %lanes
  br i1 %more.fill, label %fill, label %run
run:
  store i8 90, ptr %o.buffer
  store i8 90, ptr %end
  call void %fn(ptr %a, ptr %b, i32 %limit, i1 %gate, ptr %o)
  br label %verify
verify:
  %j = phi i32 [0, %run], [%next.j, %pass]
  %ap2 = getelementptr i32, ptr %a, i32 %j
  %bp2 = getelementptr i32, ptr %b, i32 %j
  %av2 = load i32, ptr %ap2, align 1
  %bv2 = load i32, ptr %bp2, align 1
  %nonnegative = icmp sgt i32 %av2, -1
  %allowed = and i1 %gate, %nonnegative
  %selected = select i1 %allowed, i32 %bv2, i32 -1
  %low = icmp sgt i32 %selected, -1
  %high = icmp slt i32 %selected, %limit
  %inside = and i1 %low, %high
  %expected = zext i1 %inside to i32
  %op = getelementptr i32, ptr %o, i32 %j
  %actual = load i32, ptr %op, align 1
  %eq = icmp eq i32 %expected, %actual
  br i1 %eq, label %pass, label %fail
pass:
  %next.j = add i32 %j, 1
  %more.verify = icmp ult i32 %next.j, %lanes
  br i1 %more.verify, label %verify, label %canaries
canaries:
  %start.byte = load i8, ptr %o.buffer
  %end.byte = load i8, ptr %end
  %start.ok = icmp eq i8 %start.byte, 90
  %end.ok = icmp eq i8 %end.byte, 90
  %canaries.ok = and i1 %start.ok, %end.ok
  br i1 %canaries.ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %old.failures = load i32, ptr @failures
  %new.failures = add i32 %old.failures, 1
  store i32 %new.failures, ptr @failures
  ret void
done:
  %next.case = add i32 %case, 1
  %more.cases = icmp ult i32 %next.case, 8192
  br i1 %more.cases, label %cases, label %exit
exit:
  ret void
}

@table_i64 = private constant [16 x i64] [i64 0, i64 1, i64 -1, i64 2, i64 -2, i64 3, i64 -3, i64 9223372036854775807, i64 -9223372036854775808, i64 9223372036854775806, i64 -9223372036854775807, i64 7, i64 8, i64 15, i64 16, i64 31]

define void @check_i64(ptr %fn, i32 %lanes, ptr %name) {
entry:
  %a.buffer = alloca [258 x i8], align 16
  %b.buffer = alloca [258 x i8], align 16
  %o.buffer = alloca [258 x i8], align 16
  %a = getelementptr i8, ptr %a.buffer, i64 1
  %b = getelementptr i8, ptr %b.buffer, i64 1
  %o = getelementptr i8, ptr %o.buffer, i64 1
  %bytes = mul i32 %lanes, 8
  %bytes64 = zext i32 %bytes to i64
  %end = getelementptr i8, ptr %o, i64 %bytes64
  br label %cases
cases:
  %case = phi i32 [0, %entry], [%next.case, %done]
  %ai = and i32 %case, 15
  %bi.raw = lshr i32 %case, 4
  %bi = and i32 %bi.raw, 15
  %limit.raw = lshr i32 %case, 8
  %li = and i32 %limit.raw, 15
  %gate.raw = lshr i32 %case, 12
  %gate = trunc i32 %gate.raw to i1
  %lp = getelementptr [16 x i64], ptr @table_i64, i32 0, i32 %li
  %limit = load i64, ptr %lp
  br label %fill
fill:
  %i = phi i32 [0, %cases], [%next.i, %fill]
  %ia.raw = add i32 %ai, %i
  %ia = and i32 %ia.raw, 15
  %ib.raw = sub i32 %bi, %i
  %ib = and i32 %ib.raw, 15
  %ta = getelementptr [16 x i64], ptr @table_i64, i32 0, i32 %ia
  %tb = getelementptr [16 x i64], ptr @table_i64, i32 0, i32 %ib
  %av = load i64, ptr %ta
  %bv = load i64, ptr %tb
  %ap = getelementptr i64, ptr %a, i32 %i
  %bp = getelementptr i64, ptr %b, i32 %i
  store i64 %av, ptr %ap, align 1
  store i64 %bv, ptr %bp, align 1
  %next.i = add i32 %i, 1
  %more.fill = icmp ult i32 %next.i, %lanes
  br i1 %more.fill, label %fill, label %run
run:
  store i8 90, ptr %o.buffer
  store i8 90, ptr %end
  call void %fn(ptr %a, ptr %b, i64 %limit, i1 %gate, ptr %o)
  br label %verify
verify:
  %j = phi i32 [0, %run], [%next.j, %pass]
  %ap2 = getelementptr i64, ptr %a, i32 %j
  %bp2 = getelementptr i64, ptr %b, i32 %j
  %av2 = load i64, ptr %ap2, align 1
  %bv2 = load i64, ptr %bp2, align 1
  %nonnegative = icmp sgt i64 %av2, -1
  %allowed = and i1 %gate, %nonnegative
  %selected = select i1 %allowed, i64 %bv2, i64 -1
  %low = icmp sgt i64 %selected, -1
  %high = icmp slt i64 %selected, %limit
  %inside = and i1 %low, %high
  %expected = zext i1 %inside to i64
  %op = getelementptr i64, ptr %o, i32 %j
  %actual = load i64, ptr %op, align 1
  %eq = icmp eq i64 %expected, %actual
  br i1 %eq, label %pass, label %fail
pass:
  %next.j = add i32 %j, 1
  %more.verify = icmp ult i32 %next.j, %lanes
  br i1 %more.verify, label %verify, label %canaries
canaries:
  %start.byte = load i8, ptr %o.buffer
  %end.byte = load i8, ptr %end
  %start.ok = icmp eq i8 %start.byte, 90
  %end.ok = icmp eq i8 %end.byte, 90
  %canaries.ok = and i1 %start.ok, %end.ok
  br i1 %canaries.ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %old.failures = load i32, ptr @failures
  %new.failures = add i32 %old.failures, 1
  store i32 %new.failures, ptr @failures
  ret void
done:
  %next.case = add i32 %case, 1
  %more.cases = icmp ult i32 %next.case, 8192
  br i1 %more.cases, label %cases, label %exit
exit:
  ret void
}

@table_float = private constant [16 x i32] [i32 0, i32 2147483648, i32 3212836864, i32 1065353216, i32 1073741824, i32 3221225472, i32 2139095040, i32 4286578688, i32 2143294004, i32 1056964608, i32 1069547520, i32 3204448256, i32 1077936128, i32 3225419776, i32 1621981420, i32 3769465068]

define void @check_float(ptr %fn, i32 %lanes, ptr %name) {
entry:
  %a.buffer = alloca [258 x i8], align 16
  %b.buffer = alloca [258 x i8], align 16
  %o.buffer = alloca [258 x i8], align 16
  %a = getelementptr i8, ptr %a.buffer, i64 1
  %b = getelementptr i8, ptr %b.buffer, i64 1
  %o = getelementptr i8, ptr %o.buffer, i64 1
  %bytes = mul i32 %lanes, 4
  %bytes64 = zext i32 %bytes to i64
  %end = getelementptr i8, ptr %o, i64 %bytes64
  br label %cases
cases:
  %case = phi i32 [0, %entry], [%next.case, %done]
  %ai = and i32 %case, 15
  %bi.raw = lshr i32 %case, 4
  %bi = and i32 %bi.raw, 15
  %limit.raw = lshr i32 %case, 8
  %li = and i32 %limit.raw, 15
  %gate.raw = lshr i32 %case, 12
  %gate = trunc i32 %gate.raw to i1
  %lp = getelementptr [16 x i32], ptr @table_float, i32 0, i32 %li
  %limit = load float, ptr %lp
  br label %fill
fill:
  %i = phi i32 [0, %cases], [%next.i, %fill]
  %ia.raw = add i32 %ai, %i
  %ia = and i32 %ia.raw, 15
  %ib.raw = sub i32 %bi, %i
  %ib = and i32 %ib.raw, 15
  %ta = getelementptr [16 x i32], ptr @table_float, i32 0, i32 %ia
  %tb = getelementptr [16 x i32], ptr @table_float, i32 0, i32 %ib
  %av = load float, ptr %ta
  %bv = load float, ptr %tb
  %ap = getelementptr float, ptr %a, i32 %i
  %bp = getelementptr float, ptr %b, i32 %i
  store float %av, ptr %ap, align 1
  store float %bv, ptr %bp, align 1
  %next.i = add i32 %i, 1
  %more.fill = icmp ult i32 %next.i, %lanes
  br i1 %more.fill, label %fill, label %run
run:
  store i8 90, ptr %o.buffer
  store i8 90, ptr %end
  call void %fn(ptr %a, ptr %b, float %limit, i1 %gate, ptr %o)
  br label %verify
verify:
  %j = phi i32 [0, %run], [%next.j, %pass]
  %ap2 = getelementptr float, ptr %a, i32 %j
  %bp2 = getelementptr float, ptr %b, i32 %j
  %av2 = load float, ptr %ap2, align 1
  %bv2 = load float, ptr %bp2, align 1
  %nonnegative = fcmp oge float %av2, 0.000000e+00
  %allowed = and i1 %gate, %nonnegative
  %selected = select i1 %allowed, float %bv2, float -1.000000e+00
  %low = fcmp oge float %selected, 0.000000e+00
  %high = fcmp olt float %selected, %limit
  %inside = and i1 %low, %high
  %expected = zext i1 %inside to i32
  %op = getelementptr i32, ptr %o, i32 %j
  %actual = load i32, ptr %op, align 1
  %eq = icmp eq i32 %expected, %actual
  br i1 %eq, label %pass, label %fail
pass:
  %next.j = add i32 %j, 1
  %more.verify = icmp ult i32 %next.j, %lanes
  br i1 %more.verify, label %verify, label %canaries
canaries:
  %start.byte = load i8, ptr %o.buffer
  %end.byte = load i8, ptr %end
  %start.ok = icmp eq i8 %start.byte, 90
  %end.ok = icmp eq i8 %end.byte, 90
  %canaries.ok = and i1 %start.ok, %end.ok
  br i1 %canaries.ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %old.failures = load i32, ptr @failures
  %new.failures = add i32 %old.failures, 1
  store i32 %new.failures, ptr @failures
  ret void
done:
  %next.case = add i32 %case, 1
  %more.cases = icmp ult i32 %next.case, 8192
  br i1 %more.cases, label %cases, label %exit
exit:
  ret void
}

@table_double = private constant [16 x i64] [i64 0, i64 9223372036854775808, i64 13830554455654793216, i64 4607182418800017408, i64 4611686018427387904, i64 13835058055282163712, i64 9218868437227405312, i64 18442240474082181120, i64 9221120237041095220, i64 4602678819172646912, i64 4609434218613702656, i64 13826050856027422720, i64 4613937818241073152, i64 13837309855095848960, i64 4906019910204099648, i64 14129391947058875456]

define void @check_double(ptr %fn, i32 %lanes, ptr %name) {
entry:
  %a.buffer = alloca [258 x i8], align 16
  %b.buffer = alloca [258 x i8], align 16
  %o.buffer = alloca [258 x i8], align 16
  %a = getelementptr i8, ptr %a.buffer, i64 1
  %b = getelementptr i8, ptr %b.buffer, i64 1
  %o = getelementptr i8, ptr %o.buffer, i64 1
  %bytes = mul i32 %lanes, 8
  %bytes64 = zext i32 %bytes to i64
  %end = getelementptr i8, ptr %o, i64 %bytes64
  br label %cases
cases:
  %case = phi i32 [0, %entry], [%next.case, %done]
  %ai = and i32 %case, 15
  %bi.raw = lshr i32 %case, 4
  %bi = and i32 %bi.raw, 15
  %limit.raw = lshr i32 %case, 8
  %li = and i32 %limit.raw, 15
  %gate.raw = lshr i32 %case, 12
  %gate = trunc i32 %gate.raw to i1
  %lp = getelementptr [16 x i64], ptr @table_double, i32 0, i32 %li
  %limit = load double, ptr %lp
  br label %fill
fill:
  %i = phi i32 [0, %cases], [%next.i, %fill]
  %ia.raw = add i32 %ai, %i
  %ia = and i32 %ia.raw, 15
  %ib.raw = sub i32 %bi, %i
  %ib = and i32 %ib.raw, 15
  %ta = getelementptr [16 x i64], ptr @table_double, i32 0, i32 %ia
  %tb = getelementptr [16 x i64], ptr @table_double, i32 0, i32 %ib
  %av = load double, ptr %ta
  %bv = load double, ptr %tb
  %ap = getelementptr double, ptr %a, i32 %i
  %bp = getelementptr double, ptr %b, i32 %i
  store double %av, ptr %ap, align 1
  store double %bv, ptr %bp, align 1
  %next.i = add i32 %i, 1
  %more.fill = icmp ult i32 %next.i, %lanes
  br i1 %more.fill, label %fill, label %run
run:
  store i8 90, ptr %o.buffer
  store i8 90, ptr %end
  call void %fn(ptr %a, ptr %b, double %limit, i1 %gate, ptr %o)
  br label %verify
verify:
  %j = phi i32 [0, %run], [%next.j, %pass]
  %ap2 = getelementptr double, ptr %a, i32 %j
  %bp2 = getelementptr double, ptr %b, i32 %j
  %av2 = load double, ptr %ap2, align 1
  %bv2 = load double, ptr %bp2, align 1
  %nonnegative = fcmp oge double %av2, 0.000000e+00
  %allowed = and i1 %gate, %nonnegative
  %selected = select i1 %allowed, double %bv2, double -1.000000e+00
  %low = fcmp oge double %selected, 0.000000e+00
  %high = fcmp olt double %selected, %limit
  %inside = and i1 %low, %high
  %expected = zext i1 %inside to i64
  %op = getelementptr i64, ptr %o, i32 %j
  %actual = load i64, ptr %op, align 1
  %eq = icmp eq i64 %expected, %actual
  br i1 %eq, label %pass, label %fail
pass:
  %next.j = add i32 %j, 1
  %more.verify = icmp ult i32 %next.j, %lanes
  br i1 %more.verify, label %verify, label %canaries
canaries:
  %start.byte = load i8, ptr %o.buffer
  %end.byte = load i8, ptr %end
  %start.ok = icmp eq i8 %start.byte, 90
  %end.ok = icmp eq i8 %end.byte, 90
  %canaries.ok = and i1 %start.ok, %end.ok
  br i1 %canaries.ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %old.failures = load i32, ptr @failures
  %new.failures = add i32 %old.failures, 1
  store i32 %new.failures, ptr @failures
  ret void
done:
  %next.case = add i32 %case, 1
  %more.cases = icmp ult i32 %next.case, 8192
  br i1 %more.cases, label %cases, label %exit
exit:
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  call void @check_i8(ptr @bounds_16xi8_0, i32 16, ptr @n.16xi8_0)
  call void @check_i16(ptr @bounds_8xi16_0, i32 8, ptr @n.8xi16_0)
  call void @check_i32(ptr @bounds_4xi32_0, i32 4, ptr @n.4xi32_0)
  call void @check_i64(ptr @bounds_2xi64_0, i32 2, ptr @n.2xi64_0)
  call void @check_float(ptr @bounds_4xfloat_0, i32 4, ptr @n.4xfloat_0)
  call void @check_double(ptr @bounds_2xdouble_0, i32 2, ptr @n.2xdouble_0)
  %avx2 = icmp sgt i32 %argc, 1
  br i1 %avx2, label %wide, label %done
wide:
  call void @check_i8(ptr @bounds_32xi8_2, i32 32, ptr @n.32xi8_2)
  call void @check_i16(ptr @bounds_16xi16_2, i32 16, ptr @n.16xi16_2)
  call void @check_i32(ptr @bounds_8xi32_2, i32 8, ptr @n.8xi32_2)
  call void @check_i64(ptr @bounds_2xi64_1, i32 2, ptr @n.2xi64_1)
  call void @check_i64(ptr @bounds_4xi64_2, i32 4, ptr @n.4xi64_2)
  call void @check_float(ptr @bounds_8xfloat_2, i32 8, ptr @n.8xfloat_2)
  call void @check_double(ptr @bounds_4xdouble_2, i32 4, ptr @n.4xdouble_2)
  br label %done
done:
  %result = load i32, ptr @failures
  ret i32 %result
}
