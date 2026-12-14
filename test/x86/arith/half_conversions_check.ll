; Execution checker compiled by cg_test.py, independently of the tested
; module half_conversions.ll. Converts every half bit pattern with the
; runtime library's __extendhfsf2 and __truncsfhf2 (@soft_*, libgcc's when
; linked by cc) and with F16C (@f16c_*), which must agree
; bit for bit, NaNs only in being NaNs; converts each back, the exact round
; trip; rounds floats at and beside each halfway point between two halves
; both ways; compares pairs of halves as floats; and converts vectors of
; them lane by lane. Known values anchor both. A failed check prints its
; name and value; main returns the number of failures, at most 255.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @printf(ptr, ...)
declare float @soft_ext(i16)
declare float @f16c_ext(i16)
declare double @soft_ext_double(ptr)
declare double @f16c_ext_double(ptr)
declare i16 @soft_trunc(float)
declare void @f16c_trunc(ptr, float)
declare i32 @soft_less(ptr, ptr)
declare i32 @f16c_unordered_or_equal(ptr, ptr)
declare i32 @soft_not_one(i16)
declare void @f16c_ext8(ptr, ptr)
declare void @f16c_ext4(ptr, ptr)
declare void @f16c_ext4_mem(ptr, ptr)
declare void @f16c_ext4_volatile(ptr, ptr)
declare void @f16c_ext16(ptr, ptr)
declare float @soft_widen_arg(half)
declare half @f16c_narrow_ret(float)
declare i16 @soft_trunc_double(double)
declare <8 x half> @f16c_trunc8_ret(<8 x float>)
declare <8 x float> @f16c_ext8_arg(<8 x half>)
declare void @f16c_trunc4(ptr, ptr)
declare void @f16c_trunc16(ptr, ptr)
declare void @soft_ext8(ptr, ptr)
declare void @soft_trunc8(ptr, ptr)
declare void @f16c_arith8(ptr, ptr, ptr)
declare half @soft_add_select(i1, half, half)

@failures = internal global i32 0
@format = private constant [21 x i8] c"%s failed at %#x %u\0A\00"
@name.ext = private constant [4 x i8] c"ext\00"
@name.ext_double = private constant [11 x i8] c"ext_double\00"
@name.round_trip = private constant [11 x i8] c"round_trip\00"
@name.rounding = private constant [9 x i8] c"rounding\00"
@name.less = private constant [5 x i8] c"less\00"
@name.unordered = private constant [10 x i8] c"unordered\00"
@name.not_one = private constant [8 x i8] c"not_one\00"
@name.vector = private constant [7 x i8] c"vector\00"
@name.known = private constant [6 x i8] c"known\00"
@name.arguments = private constant [10 x i8] c"arguments\00"
@name.double = private constant [7 x i8] c"double\00"
@name.narrow = private constant [7 x i8] c"narrow\00"
@name.arith = private constant [6 x i8] c"arith\00"
; 1, 2, 3, -4, 0.5, 6, 7, 8 and 2, 1, 4, 2, 0.25, -1, 8, 7: products exact.
@arith.x = private constant <8 x i16> <i16 15360, i16 16384, i16 16896, i16 -15360, i16 14336, i16 17920, i16 18176, i16 18432>
@arith.y = private constant <8 x i16> <i16 16384, i16 15360, i16 17408, i16 16384, i16 13312, i16 -17408, i16 18432, i16 18176>
; -(x * y) where x < y, else x: -2, 2, -12, 8, 0.5, 6, -56, 8.
@arith.want = private constant <8 x i16> <i16 -16384, i16 16384, i16 -13824, i16 18432, i16 14336, i16 17920, i16 -11520, i16 18432>

define internal void @check(i1 %ok, ptr %name, i32 %value, i32 %detail) {
  br i1 %ok, label %done, label %fail

fail:
  %n = load i32, ptr @failures
  %n1 = add i32 %n, 1
  store i32 %n1, ptr @failures
  %small = icmp ult i32 %n, 20
  br i1 %small, label %print, label %done

print:
  call i32 (ptr, ...) @printf(ptr @format, ptr %name, i32 %value, i32 %detail)
  br label %done

done:
  ret void
}

; Equal bits, or both NaN.
define internal i1 @same(float %a, float %b) {
  %nan.a = fcmp uno float %a, 0.0
  %nan.b = fcmp uno float %b, 0.0
  %both = and i1 %nan.a, %nan.b
  %x = bitcast float %a to i32
  %y = bitcast float %b to i32
  %eq = icmp eq i32 %x, %y
  %neither = or i1 %nan.a, %nan.b
  %plain = select i1 %neither, i1 false, i1 %eq
  %r = or i1 %both, %plain
  ret i1 %r
}

; A half NaN: all exponent bits and a mantissa bit set.
define internal i1 @half_nan(i16 %h) {
  %e = and i16 %h, 31744
  %m = and i16 %h, 1023
  %ee = icmp eq i16 %e, 31744
  %mm = icmp ne i16 %m, 0
  %r = and i1 %ee, %mm
  ret i1 %r
}

define internal void @check_ext(i32 %i) {
  %h = trunc i32 %i to i16
  %a = call float @soft_ext(i16 %h)
  %b = call float @f16c_ext(i16 %h)
  %ok = call i1 @same(float %a, float %b)
  %ab = bitcast float %a to i32
  call void @check(i1 %ok, ptr @name.ext, i32 %i, i32 %ab)
  %slot = alloca i16
  store i16 %h, ptr %slot
  %da = call double @soft_ext_double(ptr %slot)
  %db = call double @f16c_ext_double(ptr %slot)
  %wide = fpext float %b to double
  %fa = fptrunc double %da to float
  %fb = fptrunc double %db to float
  %ok1 = call i1 @same(float %fa, float %b)
  %ok2 = call i1 @same(float %fb, float %b)
  %ok12 = and i1 %ok1, %ok2
  call void @check(i1 %ok12, ptr @name.ext_double, i32 %i, i32 0)
  ; Back to the same half, from the soft path and from F16C.
  %nan = call i1 @half_nan(i16 %h)
  br i1 %nan, label %done, label %back

back:
  %s = call i16 @soft_trunc(float %b)
  call void @f16c_trunc(ptr %slot, float %b)
  %t = load i16, ptr %slot
  %s.ok = icmp eq i16 %s, %h
  %t.ok = icmp eq i16 %t, %h
  %both = and i1 %s.ok, %t.ok
  %sz = zext i16 %s to i32
  call void @check(i1 %both, ptr @name.round_trip, i32 %i, i32 %sz)
  ; Through `half` arguments and results, and back from a double.
  %as.half = bitcast i16 %h to half
  %arg = call float @soft_widen_arg(half %as.half)
  %arg.ok = call i1 @same(float %arg, float %b)
  %ret = call half @f16c_narrow_ret(float %b)
  %ret.bits = bitcast half %ret to i16
  %ret.ok = icmp eq i16 %ret.bits, %h
  %abi.ok = and i1 %arg.ok, %ret.ok
  call void @check(i1 %abi.ok, ptr @name.arguments, i32 %i, i32 0)
  %dt = call i16 @soft_trunc_double(double %wide)
  %dt.ok = icmp eq i16 %dt, %h
  %dtz = zext i16 %dt to i32
  call void @check(i1 %dt.ok, ptr @name.double, i32 %i, i32 %dtz)
  ; As floats, the comparison with 1.0.
  %one = call i32 @soft_not_one(i16 %h)
  %une = fcmp une float %b, 1.0
  %want = zext i1 %une to i32
  %one.ok = icmp eq i32 %one, %want
  call void @check(i1 %one.ok, ptr @name.not_one, i32 %i, i32 %one)
  br label %done

done:
  ret void
}

; A float `bits` rounded both ways: equal halves, or both NaN.
define internal void @check_rounding(i32 %bits) {
  %f = bitcast i32 %bits to float
  %slot = alloca i16
  %s = call i16 @soft_trunc(float %f)
  call void @f16c_trunc(ptr %slot, float %f)
  %t = load i16, ptr %slot
  %eq = icmp eq i16 %s, %t
  %s.nan = call i1 @half_nan(i16 %s)
  %t.nan = call i1 @half_nan(i16 %t)
  %nans = and i1 %s.nan, %t.nan
  %ok = or i1 %eq, %nans
  %sz = zext i16 %s to i32
  call void @check(i1 %ok, ptr @name.rounding, i32 %bits, i32 %sz)
  ret void
}

define internal void @check_pair(i32 %i) {
  %x = trunc i32 %i to i16
  %m = mul i32 %i, 40503
  %y = trunc i32 %m to i16
  %p = alloca i16
  %q = alloca i16
  store i16 %x, ptr %p
  store i16 %y, ptr %q
  %a = call float @f16c_ext(i16 %x)
  %b = call float @f16c_ext(i16 %y)
  %lt = fcmp olt float %a, %b
  %ueq = fcmp ueq float %a, %b
  %less = call i32 @soft_less(ptr %p, ptr %q)
  %unordered = call i32 @f16c_unordered_or_equal(ptr %p, ptr %q)
  %lt.z = zext i1 %lt to i32
  %ueq.z = zext i1 %ueq to i32
  %ok1 = icmp eq i32 %less, %lt.z
  %ok2 = icmp eq i32 %unordered, %ueq.z
  call void @check(i1 %ok1, ptr @name.less, i32 %i, i32 %less)
  call void @check(i1 %ok2, ptr @name.unordered, i32 %i, i32 %unordered)
  ret void
}

; Sixteen halves from `start` through each vector form, lane by lane.
define internal void @check_vectors(i32 %start) #0 {
entry:
  %in = alloca [16 x i16], align 32
  %out = alloca [16 x float], align 64
  br label %fill

fill:
  %k = phi i32 [ 0, %entry ], [ %k1, %fill ]
  %v = add i32 %start, %k
  %h = trunc i32 %v to i16
  %slot = getelementptr i16, ptr %in, i32 %k
  store i16 %h, ptr %slot
  %k1 = add i32 %k, 1
  %more = icmp ult i32 %k1, 16
  br i1 %more, label %fill, label %run

run:
  call void @f16c_ext16(ptr %out, ptr %in)
  call void @compare_lanes(ptr %out, ptr %in, i32 16)
  call void @f16c_ext8(ptr %out, ptr %in)
  call void @compare_lanes(ptr %out, ptr %in, i32 8)
  call void @f16c_ext4(ptr %out, ptr %in)
  call void @compare_lanes(ptr %out, ptr %in, i32 4)
  call void @f16c_ext4_mem(ptr %out, ptr %in)
  call void @compare_lanes(ptr %out, ptr %in, i32 4)
  call void @f16c_ext4_volatile(ptr %out, ptr %in)
  call void @compare_lanes(ptr %out, ptr %in, i32 4)
  call void @soft_ext8(ptr %out, ptr %in)
  call void @compare_lanes(ptr %out, ptr %in, i32 8)
  %bits8 = load <8 x half>, ptr %in
  %wide8 = call <8 x float> @f16c_ext8_arg(<8 x half> %bits8)
  store <8 x float> %wide8, ptr %out
  call void @compare_lanes(ptr %out, ptr %in, i32 8)
  ; Back to halves from the floats: each lane as the scalar rounds it.
  %floats = alloca [16 x float], align 64
  %halves = alloca [16 x i16], align 32
  call void @f16c_ext16(ptr %floats, ptr %in)
  call void @spread(ptr %floats, i32 %start)
  call void @f16c_trunc16(ptr %halves, ptr %floats)
  call void @compare_narrow(ptr %halves, ptr %floats, i32 16)
  call void @f16c_trunc4(ptr %halves, ptr %floats)
  call void @compare_narrow(ptr %halves, ptr %floats, i32 4)
  call void @soft_trunc8(ptr %halves, ptr %floats)
  call void @compare_narrow(ptr %halves, ptr %floats, i32 8)
  %f8 = load <8 x float>, ptr %floats
  %h8 = call <8 x half> @f16c_trunc8_ret(<8 x float> %f8)
  store <8 x half> %h8, ptr %halves
  call void @compare_narrow(ptr %halves, ptr %floats, i32 8)
  ret void
}

; Floats between the halves: each lane's bits moved by a multiple of
; `start` within its mantissa, so that the lanes round both ways.
define internal void @spread(ptr %floats, i32 %start) {
entry:
  br label %loop

loop:
  %k = phi i32 [ 0, %entry ], [ %k1, %loop ]
  %slot = getelementptr float, ptr %floats, i32 %k
  %f = load float, ptr %slot
  %bits = bitcast float %f to i32
  %mix = mul i32 %k, 2654435761
  %low = xor i32 %mix, %start
  %noise = and i32 %low, 8191
  %moved = or i32 %bits, %noise
  %g = bitcast i32 %moved to float
  store float %g, ptr %slot
  %k1 = add i32 %k, 1
  %more = icmp ult i32 %k1, 16
  br i1 %more, label %loop, label %done

done:
  ret void
}

define internal void @compare_narrow(ptr %halves, ptr %floats, i32 %lanes) {
entry:
  br label %loop

loop:
  %k = phi i32 [ 0, %entry ], [ %k1, %loop ]
  %fs = getelementptr float, ptr %floats, i32 %k
  %f = load float, ptr %fs
  %hs = getelementptr i16, ptr %halves, i32 %k
  %h = load i16, ptr %hs
  %want = call i16 @soft_trunc(float %f)
  %eq = icmp eq i16 %h, %want
  %h.nan = call i1 @half_nan(i16 %h)
  %w.nan = call i1 @half_nan(i16 %want)
  %nans = and i1 %h.nan, %w.nan
  %ok = or i1 %eq, %nans
  %fb = bitcast float %f to i32
  call void @check(i1 %ok, ptr @name.narrow, i32 %fb, i32 %lanes)
  %k1 = add i32 %k, 1
  %more = icmp ult i32 %k1, %lanes
  br i1 %more, label %loop, label %done

done:
  ret void
}

define internal void @compare_lanes(ptr %out, ptr %in, i32 %lanes) {
entry:
  br label %loop

loop:
  %k = phi i32 [ 0, %entry ], [ %k1, %loop ]
  %hs = getelementptr i16, ptr %in, i32 %k
  %h = load i16, ptr %hs
  %fs = getelementptr float, ptr %out, i32 %k
  %f = load float, ptr %fs
  %want = call float @f16c_ext(i16 %h)
  %ok = call i1 @same(float %f, float %want)
  %hz = zext i16 %h to i32
  call void @check(i1 %ok, ptr @name.vector, i32 %hz, i32 %lanes)
  %k1 = add i32 %k, 1
  %more = icmp ult i32 %k1, %lanes
  br i1 %more, label %loop, label %done

done:
  ret void
}

define internal void @check_known(i16 %h, i32 %bits) {
  %a = call float @soft_ext(i16 %h)
  %b = call float @f16c_ext(i16 %h)
  %ab = bitcast float %a to i32
  %bb = bitcast float %b to i32
  %ok.a = icmp eq i32 %ab, %bits
  %ok.b = icmp eq i32 %bb, %bits
  %ok = and i1 %ok.a, %ok.b
  %hz = zext i16 %h to i32
  call void @check(i1 %ok, ptr @name.known, i32 %hz, i32 %ab)
  ret void
}

define i32 @main() {
entry:
  ; 1.0, -2.0, the smallest subnormal 2^-24, the largest half, infinity.
  call void @check_known(i16 15360, i32 1065353216)
  call void @check_known(i16 -16384, i32 -1073741824)
  call void @check_known(i16 1, i32 864026624)
  call void @check_known(i16 31743, i32 1199562752)
  call void @check_known(i16 31744, i32 2139095040)
  ; 65520.0 rounds to infinity; 2^-25 to zero, a tie with an even zero.
  %inf = call i16 @soft_trunc(float 65520.0)
  %inf.ok = icmp eq i16 %inf, 31744
  %inf.z = zext i16 %inf to i32
  call void @check(i1 %inf.ok, ptr @name.known, i32 65520, i32 %inf.z)
  %tiny = call i16 @soft_trunc(float 0x3E60000000000000)
  %tiny.ok = icmp eq i16 %tiny, 0
  %tiny.z = zext i16 %tiny to i32
  call void @check(i1 %tiny.ok, ptr @name.known, i32 25, i32 %tiny.z)
  br label %halves

halves:
  %i = phi i32 [ 0, %entry ], [ %i1, %halves ]
  call void @check_ext(i32 %i)
  call void @check_pair(i32 %i)
  ; Floats spread over all bit patterns.
  %spread = mul i32 %i, 65537
  call void @check_rounding(i32 %spread)
  %i1 = add i32 %i, 1
  %more = icmp ult i32 %i1, 65536
  br i1 %more, label %halves, label %ties

ties:
  ; At, below and above each point halfway between two normal halves.
  %j = phi i32 [ 0, %halves ], [ %j1, %ties ]
  %base = shl i32 %j, 13
  %tie = or i32 %base, 4096
  %below = or i32 %base, 4095
  %above = or i32 %base, 4097
  call void @check_rounding(i32 %tie)
  call void @check_rounding(i32 %below)
  call void @check_rounding(i32 %above)
  %j1 = add i32 %j, 1
  %more.j = icmp ult i32 %j1, 524288
  br i1 %more.j, label %ties, label %vectors

vectors:
  %v = phi i32 [ 0, %ties ], [ %v1, %vectors ]
  call void @check_vectors(i32 %v)
  %v1 = add i32 %v, 16
  %more.v = icmp ult i32 %v1, 65536
  br i1 %more.v, label %vectors, label %done

done:
  call void @check_arith()
  %n = load i32, ptr @failures
  %capped = call i32 @llvm.umin.i32(i32 %n, i32 255)
  ret i32 %capped
}

declare i32 @llvm.umin.i32(i32, i32)

define internal void @check_arith() #0 {
  %out = alloca <8 x i16>
  call void @f16c_arith8(ptr %out, ptr @arith.x, ptr @arith.y)
  %got = load <8 x i16>, ptr %out
  %want = load <8 x i16>, ptr @arith.want
  %same = icmp eq <8 x i16> %got, %want
  %all = call i1 @llvm.vector.reduce.and.v8i1(<8 x i1> %same)
  call void @check(i1 %all, ptr @name.arith, i32 8, i32 0)
  ; 1.5 + 2.25 = 3.75; -1.5.
  %s = call half @soft_add_select(i1 true, half 0xH3E00, half 0xH4080)
  %sb = bitcast half %s to i16
  %s.ok = icmp eq i16 %sb, 17280
  %s.z = zext i16 %sb to i32
  call void @check(i1 %s.ok, ptr @name.arith, i32 1, i32 %s.z)
  %n = call half @soft_add_select(i1 false, half 0xH3E00, half 0xH4080)
  %nb = bitcast half %n to i16
  %n.ok = icmp eq i16 %nb, -16896
  %n.z = zext i16 %nb to i32
  call void @check(i1 %n.ok, ptr @name.arith, i32 0, i32 %n.z)
  ret void
}

declare i1 @llvm.vector.reduce.and.v8i1(<8 x i1>)

attributes #0 = { "target-cpu"="haswell" "target-features"="+avx,+avx2,+f16c,+fma" }
