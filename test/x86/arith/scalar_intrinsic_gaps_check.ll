target triple = "x86_64-unknown-linux-gnu"

@signed = private constant [18 x i8] c"signed saturation\00"
@unsigned = private constant [20 x i8] c"unsigned saturation\00"
@narrow = private constant [18 x i8] c"narrow saturation\00"
@rounding = private constant [17 x i8] c"current rounding\00"
@away = private constant [19 x i8] c"round halfway away\00"

declare i64 @sat_signed(float)
declare i64 @sat_unsigned(double)
declare i8 @sat_byte(double)
declare i16 @sat_half(float)
declare i64 @round_mode(float)
declare i64 @round_mode_avx(double)
declare i64 @round_away(double)
declare i64 @round_extended(double)
declare i32 @puts(ptr)
declare void @llvm.set.rounding(i32)

define internal i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %snan = call i64 @sat_signed(float 0x7FF8000000000000)
  %spinf = call i64 @sat_signed(float 0x7FF0000000000000)
  %sninf = call i64 @sat_signed(float 0xFFF0000000000000)
  %sinside = call i64 @sat_signed(float 0x43DFFFFFE0000000)
  %sfraction = call i64 @sat_signed(float -1.75)
  %s0 = icmp eq i64 %snan, 0
  %s1 = icmp eq i64 %spinf, 9223372036854775807
  %s2 = icmp eq i64 %sninf, -9223372036854775808
  %s3 = icmp eq i64 %sinside, 9223371487098961920
  %s4 = icmp eq i64 %sfraction, -1
  %s.a = and i1 %s0, %s1
  %s.b = and i1 %s2, %s3
  %s.c = and i1 %s.a, %s.b
  %s.ok = and i1 %s.c, %s4
  %s.err = call i32 @check(i1 %s.ok, ptr @signed)

  %unan = call i64 @sat_unsigned(double 0x7FF8000000000000)
  %upinf = call i64 @sat_unsigned(double 0x7FF0000000000000)
  %uninf = call i64 @sat_unsigned(double 0xFFF0000000000000)
  %uinside = call i64 @sat_unsigned(double 0x43EFFFFFFFFFFFFF)
  %ufraction = call i64 @sat_unsigned(double 1.75)
  %u0 = icmp eq i64 %unan, 0
  %u1 = icmp eq i64 %upinf, -1
  %u2 = icmp eq i64 %uninf, 0
  %u3 = icmp eq i64 %uinside, -2048
  %u4 = icmp eq i64 %ufraction, 1
  %u.a = and i1 %u0, %u1
  %u.b = and i1 %u2, %u3
  %u.c = and i1 %u.a, %u.b
  %u.ok = and i1 %u.c, %u4
  %u.err = call i32 @check(i1 %u.ok, ptr @unsigned)

  %nhi = call i8 @sat_byte(double 128.0)
  %nlo = call i8 @sat_byte(double -129.0)
  %ninf = call i16 @sat_half(float 0x7FF0000000000000)
  %nnear = call i16 @sat_half(float 65504.0)
  %n0 = icmp eq i8 %nhi, 127
  %n1 = icmp eq i8 %nlo, -128
  %n2 = icmp eq i16 %ninf, -1
  %n3 = icmp eq i16 %nnear, -32
  %n.a = and i1 %n0, %n1
  %n.b = and i1 %n2, %n3
  %n.ok = and i1 %n.a, %n.b
  %n.err = call i32 @check(i1 %n.ok, ptr @narrow)

  call void @llvm.set.rounding(i32 2)
  %up = call i64 @round_mode(float 2.25)
  call void @llvm.set.rounding(i32 3)
  %down = call i64 @round_mode(float 2.25)
  call void @llvm.set.rounding(i32 1)
  %r0 = icmp eq i64 %up, 3
  %r1 = icmp eq i64 %down, 2
  %r.ok = and i1 %r0, %r1
  %r.err = call i32 @check(i1 %r.ok, ptr @rounding)

  %away.p = call i64 @round_away(double 2.5)
  %away.n = call i64 @round_extended(double -2.5)
  %a0 = icmp eq i64 %away.p, 3
  %a1 = icmp eq i64 %away.n, -3
  %a.ok = and i1 %a0, %a1
  %a.err = call i32 @check(i1 %a.ok, ptr @away)
  %e0 = add i32 %s.err, %u.err
  %e1 = add i32 %e0, %n.err
  %e2 = add i32 %e1, %r.err
  %e3 = add i32 %e2, %a.err
  ret i32 %e3
}
