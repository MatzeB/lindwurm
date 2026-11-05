; Runtime checks of test/x86/memory/float_bits.ll: the bits each function
; stores or returns. The exit status is the number of failures; each
; failure prints its name.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@keys = internal constant [5 x i32] [i32 3, i32 7, i32 3, i32 0, i32 3], align 4
@out = internal global [5 x double] zeroinitializer, align 8
@mem = internal global [3 x i64] zeroinitializer, align 8
@failures = internal global i32 0

@l_flags = private constant [6 x i8] c"flags\00"
@l_flags_float = private constant [12 x i8] c"flags_float\00"
@l_scaled = private constant [7 x i8] c"scaled\00"
@l_store_double = private constant [13 x i8] c"store_double\00"
@l_store_float = private constant [12 x i8] c"store_float\00"
@l_store_zeros = private constant [12 x i8] c"store_zeros\00"
@l_store_bitcast = private constant [14 x i8] c"store_bitcast\00"
@l_one_constant = private constant [13 x i8] c"one_constant\00"
@l_compared = private constant [9 x i8] c"compared\00"
@l_store_volatile = private constant [15 x i8] c"store_volatile\00"

declare i32 @puts(ptr)
declare void @flags(ptr, ptr, i32, i64)
declare void @flags_float(ptr, i32, i32)
declare double @scaled(i1, double)
declare void @store_double(ptr)
declare void @store_float(ptr)
declare void @store_zeros(ptr)
declare void @store_bitcast(ptr, i64)
declare double @one_constant(i1, double)
declare void @compared(ptr, double, double)
declare void @store_volatile(ptr)

define internal void @check(i1 %ok, ptr %label) {
entry:
  br i1 %ok, label %done, label %bad
bad:
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  %unused = call i32 @puts(ptr %label)
  br label %done
done:
  ret void
}

define internal i64 @word(i64 %i) {
  %p = getelementptr inbounds i64, ptr @mem, i64 %i
  %w = load i64, ptr %p, align 8
  ret i64 %w
}

define i32 @main() {
  ; 1.0 where the key is 3: 1, 0, 1, 0, 1.
  call void @flags(ptr @out, ptr @keys, i32 3, i64 5)
  %f0 = load i64, ptr @out, align 8
  %f1 = load i64, ptr getelementptr (i8, ptr @out, i64 8), align 8
  %f4 = load i64, ptr getelementptr (i8, ptr @out, i64 32), align 8
  %e0 = icmp eq i64 %f0, 4607182418800017408
  %e1 = icmp eq i64 %f1, 0
  %e4 = icmp eq i64 %f4, 4607182418800017408
  %e01 = and i1 %e0, %e1
  %flags_ok = and i1 %e01, %e4
  call void @check(i1 %flags_ok, ptr @l_flags)

  call void @flags_float(ptr @mem, i32 1, i32 2)
  %ff1 = load float, ptr @mem, align 4
  call void @flags_float(ptr @mem, i32 2, i32 1)
  %ff2 = load float, ptr @mem, align 4
  %ffa = fcmp oeq float %ff1, -2.5
  %ffb = fcmp oeq float %ff2, 4.0
  %ff_ok = and i1 %ffa, %ffb
  call void @check(i1 %ff_ok, ptr @l_flags_float)

  %s1 = call double @scaled(i1 true, double 2.0)
  %s2 = call double @scaled(i1 false, double 2.0)
  %sa = fcmp oeq double %s1, 5.0
  %sb = fcmp oeq double %s2, -2.0
  %s_ok = and i1 %sa, %sb
  call void @check(i1 %s_ok, ptr @l_scaled)

  call void @store_double(ptr @mem)
  %d = call i64 @word(i64 0)
  %d_ok = icmp eq i64 %d, 4607182418800017408
  call void @check(i1 %d_ok, ptr @l_store_double)

  store i64 -1, ptr @mem, align 8
  call void @store_float(ptr @mem)
  %fl = load i32, ptr @mem, align 8
  %fl_ok = icmp eq i32 %fl, 1065353216
  call void @check(i1 %fl_ok, ptr @l_store_float)

  store i64 -1, ptr @mem, align 8
  store i64 -1, ptr getelementptr (i8, ptr @mem, i64 8), align 8
  store i64 -1, ptr getelementptr (i8, ptr @mem, i64 16), align 8
  call void @store_zeros(ptr @mem)
  %z0 = call i64 @word(i64 0)
  %z1 = call i64 @word(i64 1)
  %z2 = call i64 @word(i64 2)
  %za = icmp eq i64 %z0, 0
  %zb = icmp eq i64 %z1, -4294967296
  %zc = icmp eq i64 %z2, -9223372036854775808
  %zab = and i1 %za, %zb
  %z_ok = and i1 %zab, %zc
  call void @check(i1 %z_ok, ptr @l_store_zeros)

  call void @store_bitcast(ptr @mem, i64 81985529216486895)
  %b = call i64 @word(i64 0)
  %b_ok = icmp eq i64 %b, 81985529216486895
  call void @check(i1 %b_ok, ptr @l_store_bitcast)

  %o1 = call double @one_constant(i1 true, double 3.0)
  %o2 = call double @one_constant(i1 false, double 3.0)
  %oa = fcmp oeq double %o1, 9.0
  %ob = fcmp oeq double %o2, 1.0
  %o_ok = and i1 %oa, %ob
  call void @check(i1 %o_ok, ptr @l_one_constant)

  call void @compared(ptr @mem, double 1.0, double 2.0)
  %c1 = call i64 @word(i64 0)
  call void @compared(ptr @mem, double 2.0, double 1.0)
  %c2 = call i64 @word(i64 0)
  %ca = icmp eq i64 %c1, 4607182418800017408
  %cb = icmp eq i64 %c2, 0
  %c_ok = and i1 %ca, %cb
  call void @check(i1 %c_ok, ptr @l_compared)

  call void @store_volatile(ptr @mem)
  %v = call i64 @word(i64 0)
  %v_ok = icmp eq i64 %v, 4607182418800017408
  call void @check(i1 %v_ok, ptr @l_store_volatile)

  %n = load i32, ptr @failures
  ret i32 %n
}
