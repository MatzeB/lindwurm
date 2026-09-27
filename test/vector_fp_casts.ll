target triple = "x86_64-unknown-linux-gnu"

@signed1.in = private constant <1 x i32> <i32 -2147483648>, align 16

define i1 @signed1() #0 {
  %in = load <1 x i32>, ptr @signed1.in, align 1
  %v = sitofp <1 x i32> %in to <1 x float>
  %v0 = extractelement <1 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 3472883712
  ret i1 %ok0
}

@unsigned1.in = private constant <1 x i32> <i32 2147483777>, align 16

define i1 @unsigned1() #0 {
  %in = load <1 x i32>, ptr @unsigned1.in, align 1
  %v = uitofp <1 x i32> %in to <1 x float>
  %v0 = extractelement <1 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 1325400065
  ret i1 %ok0
}

@nneg1.in = private constant <1 x i32> <i32 2147483647>, align 16

define i1 @nneg1() #0 {
  %in = load <1 x i32>, ptr @nneg1.in, align 1
  %v = uitofp nneg <1 x i32> %in to <1 x float>
  %v0 = extractelement <1 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 1325400064
  ret i1 %ok0
}

@tosi1.in = private constant <1 x float> <float 0xC1E0000000000000>, align 16

define i1 @tosi1() #0 {
  %in = load <1 x float>, ptr @tosi1.in, align 1
  %v = fptosi <1 x float> %in to <1 x i32>
  %v0 = extractelement <1 x i32> %v, i32 0
  %ok0 = icmp eq i32 %v0, -2147483648
  ret i1 %ok0
}

@toui1.in = private constant <1 x float> <float 0x41EFFFFFE0000000>, align 16

define i1 @toui1() #0 {
  %in = load <1 x float>, ptr @toui1.in, align 1
  %v = fptoui <1 x float> %in to <1 x i32>
  %v0 = extractelement <1 x i32> %v, i32 0
  %ok0 = icmp eq i32 %v0, 4294967040
  ret i1 %ok0
}

@signed2.in = private constant <2 x i32> <i32 -2147483648, i32 2147483647>, align 16

define i1 @signed2() #0 {
  %in = load <2 x i32>, ptr @signed2.in, align 1
  %v = sitofp <2 x i32> %in to <2 x float>
  %v0 = extractelement <2 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 3472883712
  %v1 = extractelement <2 x float> %v, i32 1
  %b1 = bitcast float %v1 to i32
  %ok1 = icmp eq i32 %b1, 1325400064
  %and0 = and i1 %ok0, %ok1
  ret i1 %and0
}

@unsigned2.in = private constant <2 x i32> <i32 2147483777, i32 4294967295>, align 16

define i1 @unsigned2() #0 {
  %in = load <2 x i32>, ptr @unsigned2.in, align 1
  %v = uitofp <2 x i32> %in to <2 x float>
  %v0 = extractelement <2 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 1325400065
  %v1 = extractelement <2 x float> %v, i32 1
  %b1 = bitcast float %v1 to i32
  %ok1 = icmp eq i32 %b1, 1333788672
  %and0 = and i1 %ok0, %ok1
  ret i1 %and0
}

@nneg2.in = private constant <2 x i32> <i32 2147483647, i32 0>, align 16

define i1 @nneg2() #0 {
  %in = load <2 x i32>, ptr @nneg2.in, align 1
  %v = uitofp nneg <2 x i32> %in to <2 x float>
  %v0 = extractelement <2 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 1325400064
  %v1 = extractelement <2 x float> %v, i32 1
  %b1 = bitcast float %v1 to i32
  %ok1 = icmp eq i32 %b1, 0
  %and0 = and i1 %ok0, %ok1
  ret i1 %and0
}

@tosi2.in = private constant <2 x float> <float 0xC1E0000000000000, float 0x41DFFFFFE0000000>, align 16

define i1 @tosi2() #0 {
  %in = load <2 x float>, ptr @tosi2.in, align 1
  %v = fptosi <2 x float> %in to <2 x i32>
  %v0 = extractelement <2 x i32> %v, i32 0
  %ok0 = icmp eq i32 %v0, -2147483648
  %v1 = extractelement <2 x i32> %v, i32 1
  %ok1 = icmp eq i32 %v1, 2147483520
  %and0 = and i1 %ok0, %ok1
  ret i1 %and0
}

@toui2.in = private constant <2 x float> <float 0x41EFFFFFE0000000, float 0x41E0000000000000>, align 16

define i1 @toui2() #0 {
  %in = load <2 x float>, ptr @toui2.in, align 1
  %v = fptoui <2 x float> %in to <2 x i32>
  %v0 = extractelement <2 x i32> %v, i32 0
  %ok0 = icmp eq i32 %v0, 4294967040
  %v1 = extractelement <2 x i32> %v, i32 1
  %ok1 = icmp eq i32 %v1, 2147483648
  %and0 = and i1 %ok0, %ok1
  ret i1 %and0
}

@signed4.in = private constant <4 x i32> <i32 -2147483648, i32 2147483647, i32 16777217, i32 -16777219>, align 16

define i1 @signed4() #0 {
  %in = load <4 x i32>, ptr @signed4.in, align 1
  %v = sitofp <4 x i32> %in to <4 x float>
  %v0 = extractelement <4 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 3472883712
  %v1 = extractelement <4 x float> %v, i32 1
  %b1 = bitcast float %v1 to i32
  %ok1 = icmp eq i32 %b1, 1325400064
  %v2 = extractelement <4 x float> %v, i32 2
  %b2 = bitcast float %v2 to i32
  %ok2 = icmp eq i32 %b2, 1266679808
  %v3 = extractelement <4 x float> %v, i32 3
  %b3 = bitcast float %v3 to i32
  %ok3 = icmp eq i32 %b3, 3414163458
  %and0 = and i1 %ok0, %ok1
  %and1 = and i1 %and0, %ok2
  %and2 = and i1 %and1, %ok3
  ret i1 %and2
}

@unsigned4.in = private constant <4 x i32> <i32 2147483777, i32 4294967295, i32 2147483903, i32 16777217>, align 16

define i1 @unsigned4() #0 {
  %in = load <4 x i32>, ptr @unsigned4.in, align 1
  %v = uitofp <4 x i32> %in to <4 x float>
  %v0 = extractelement <4 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 1325400065
  %v1 = extractelement <4 x float> %v, i32 1
  %b1 = bitcast float %v1 to i32
  %ok1 = icmp eq i32 %b1, 1333788672
  %v2 = extractelement <4 x float> %v, i32 2
  %b2 = bitcast float %v2 to i32
  %ok2 = icmp eq i32 %b2, 1325400065
  %v3 = extractelement <4 x float> %v, i32 3
  %b3 = bitcast float %v3 to i32
  %ok3 = icmp eq i32 %b3, 1266679808
  %and0 = and i1 %ok0, %ok1
  %and1 = and i1 %and0, %ok2
  %and2 = and i1 %and1, %ok3
  ret i1 %and2
}

@nneg4.in = private constant <4 x i32> <i32 2147483647, i32 0, i32 16777217, i32 16777219>, align 16

define i1 @nneg4() #0 {
  %in = load <4 x i32>, ptr @nneg4.in, align 1
  %v = uitofp nneg <4 x i32> %in to <4 x float>
  %v0 = extractelement <4 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 1325400064
  %v1 = extractelement <4 x float> %v, i32 1
  %b1 = bitcast float %v1 to i32
  %ok1 = icmp eq i32 %b1, 0
  %v2 = extractelement <4 x float> %v, i32 2
  %b2 = bitcast float %v2 to i32
  %ok2 = icmp eq i32 %b2, 1266679808
  %v3 = extractelement <4 x float> %v, i32 3
  %b3 = bitcast float %v3 to i32
  %ok3 = icmp eq i32 %b3, 1266679810
  %and0 = and i1 %ok0, %ok1
  %and1 = and i1 %and0, %ok2
  %and2 = and i1 %and1, %ok3
  ret i1 %and2
}

@tosi4.in = private constant <4 x float> <float 0xC1E0000000000000, float 0x41DFFFFFE0000000, float 0xC033C00000000000, float 0x3FE8000000000000>, align 16

define i1 @tosi4() #0 {
  %in = load <4 x float>, ptr @tosi4.in, align 1
  %v = fptosi <4 x float> %in to <4 x i32>
  %v0 = extractelement <4 x i32> %v, i32 0
  %ok0 = icmp eq i32 %v0, -2147483648
  %v1 = extractelement <4 x i32> %v, i32 1
  %ok1 = icmp eq i32 %v1, 2147483520
  %v2 = extractelement <4 x i32> %v, i32 2
  %ok2 = icmp eq i32 %v2, -19
  %v3 = extractelement <4 x i32> %v, i32 3
  %ok3 = icmp eq i32 %v3, 0
  %and0 = and i1 %ok0, %ok1
  %and1 = and i1 %and0, %ok2
  %and2 = and i1 %and1, %ok3
  ret i1 %and2
}

@toui4.in = private constant <4 x float> <float 0x41EFFFFFE0000000, float 0x41E0000000000000, float 0xBFE8000000000000, float 0x4031C00000000000>, align 16

define i1 @toui4() #0 {
  %in = load <4 x float>, ptr @toui4.in, align 1
  %v = fptoui <4 x float> %in to <4 x i32>
  %v0 = extractelement <4 x i32> %v, i32 0
  %ok0 = icmp eq i32 %v0, 4294967040
  %v1 = extractelement <4 x i32> %v, i32 1
  %ok1 = icmp eq i32 %v1, 2147483648
  %v2 = extractelement <4 x i32> %v, i32 2
  %ok2 = icmp eq i32 %v2, 0
  %v3 = extractelement <4 x i32> %v, i32 3
  %ok3 = icmp eq i32 %v3, 17
  %and0 = and i1 %ok0, %ok1
  %and1 = and i1 %and0, %ok2
  %and2 = and i1 %and1, %ok3
  ret i1 %and2
}

@unsigned_double1.in = private constant <1 x i32> <i32 4294967295>, align 16

define i1 @unsigned_double1() #0 {
  %in = load <1 x i32>, ptr @unsigned_double1.in, align 1
  %v = uitofp <1 x i32> %in to <1 x double>
  %v0 = extractelement <1 x double> %v, i32 0
  %b0 = bitcast double %v0 to i64
  %ok0 = icmp eq i64 %b0, 4751297606873776128
  ret i1 %ok0
}

@double_tosi1.in = private constant <1 x double> <double 0xC1E0000000180000>, align 16

define i1 @double_tosi1() #0 {
  %in = load <1 x double>, ptr @double_tosi1.in, align 1
  %v = fptosi <1 x double> %in to <1 x i32>
  %v0 = extractelement <1 x i32> %v, i32 0
  %ok0 = icmp eq i32 %v0, -2147483648
  ret i1 %ok0
}

@double_toui1.in = private constant <1 x double> <double 0x41EFFFFFFFF80000>, align 16

define i1 @double_toui1() #0 {
  %in = load <1 x double>, ptr @double_toui1.in, align 1
  %v = fptoui <1 x double> %in to <1 x i32>
  %v0 = extractelement <1 x i32> %v, i32 0
  %ok0 = icmp eq i32 %v0, 4294967295
  ret i1 %ok0
}

@extend1.in = private constant <1 x float> <float 0x8000000000000000>, align 16

define i1 @extend1() #0 {
  %in = load <1 x float>, ptr @extend1.in, align 1
  %v = fpext <1 x float> %in to <1 x double>
  %v0 = extractelement <1 x double> %v, i32 0
  %b0 = bitcast double %v0 to i64
  %ok0 = icmp eq i64 %b0, 9223372036854775808
  ret i1 %ok0
}

@narrow1.in = private constant <1 x double> <double 0x3FF0000010000000>, align 16

define i1 @narrow1() #0 {
  %in = load <1 x double>, ptr @narrow1.in, align 1
  %v = fptrunc <1 x double> %in to <1 x float>
  %v0 = extractelement <1 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 1065353216
  ret i1 %ok0
}

@unsigned_double2.in = private constant <2 x i32> <i32 4294967295, i32 2147483648>, align 16

define i1 @unsigned_double2() #0 {
  %in = load <2 x i32>, ptr @unsigned_double2.in, align 1
  %v = uitofp <2 x i32> %in to <2 x double>
  %v0 = extractelement <2 x double> %v, i32 0
  %b0 = bitcast double %v0 to i64
  %ok0 = icmp eq i64 %b0, 4751297606873776128
  %v1 = extractelement <2 x double> %v, i32 1
  %b1 = bitcast double %v1 to i64
  %ok1 = icmp eq i64 %b1, 4746794007248502784
  %and0 = and i1 %ok0, %ok1
  ret i1 %and0
}

@double_tosi2.in = private constant <2 x double> <double 0xC1E0000000180000, double 0x41DFFFFFFFF00000>, align 16

define i1 @double_tosi2() #0 {
  %in = load <2 x double>, ptr @double_tosi2.in, align 1
  %v = fptosi <2 x double> %in to <2 x i32>
  %v0 = extractelement <2 x i32> %v, i32 0
  %ok0 = icmp eq i32 %v0, -2147483648
  %v1 = extractelement <2 x i32> %v, i32 1
  %ok1 = icmp eq i32 %v1, 2147483647
  %and0 = and i1 %ok0, %ok1
  ret i1 %and0
}

@double_toui2.in = private constant <2 x double> <double 0x41EFFFFFFFF80000, double 0x41E0000000180000>, align 16

define i1 @double_toui2() #0 {
  %in = load <2 x double>, ptr @double_toui2.in, align 1
  %v = fptoui <2 x double> %in to <2 x i32>
  %v0 = extractelement <2 x i32> %v, i32 0
  %ok0 = icmp eq i32 %v0, 4294967295
  %v1 = extractelement <2 x i32> %v, i32 1
  %ok1 = icmp eq i32 %v1, 2147483648
  %and0 = and i1 %ok0, %ok1
  ret i1 %and0
}

@extend2.in = private constant <2 x float> <float 0x8000000000000000, float 0x36A0000000000000>, align 16

define i1 @extend2() #0 {
  %in = load <2 x float>, ptr @extend2.in, align 1
  %v = fpext <2 x float> %in to <2 x double>
  %v0 = extractelement <2 x double> %v, i32 0
  %b0 = bitcast double %v0 to i64
  %ok0 = icmp eq i64 %b0, 9223372036854775808
  %v1 = extractelement <2 x double> %v, i32 1
  %b1 = bitcast double %v1 to i64
  %ok1 = icmp eq i64 %b1, 3936146074321813504
  %and0 = and i1 %ok0, %ok1
  ret i1 %and0
}

@narrow2.in = private constant <2 x double> <double 0x3FF0000010000000, double 0x3FF0000030000000>, align 16

define i1 @narrow2() #0 {
  %in = load <2 x double>, ptr @narrow2.in, align 1
  %v = fptrunc <2 x double> %in to <2 x float>
  %v0 = extractelement <2 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 1065353216
  %v1 = extractelement <2 x float> %v, i32 1
  %b1 = bitcast float %v1 to i32
  %ok1 = icmp eq i32 %b1, 1065353218
  %and0 = and i1 %ok0, %ok1
  ret i1 %and0
}

@narrow_special.in = private constant <2 x double> <double 0x8000000000000000, double 0x7FF0000000000000>, align 16

define i1 @narrow_special() #0 {
  %in = load <2 x double>, ptr @narrow_special.in, align 1
  %v = fptrunc <2 x double> %in to <2 x float>
  %v0 = extractelement <2 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 2147483648
  %v1 = extractelement <2 x float> %v, i32 1
  %b1 = bitcast float %v1 to i32
  %ok1 = icmp eq i32 %b1, 2139095040
  %and0 = and i1 %ok0, %ok1
  ret i1 %and0
}

@narrow_tiny.in = private constant <2 x double> <double 0x36A0000000000000, double 0x3690000000000000>, align 16

define i1 @narrow_tiny() #0 {
  %in = load <2 x double>, ptr @narrow_tiny.in, align 1
  %v = fptrunc <2 x double> %in to <2 x float>
  %v0 = extractelement <2 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 1
  %v1 = extractelement <2 x float> %v, i32 1
  %b1 = bitcast float %v1 to i32
  %ok1 = icmp eq i32 %b1, 0
  %and0 = and i1 %ok0, %ok1
  ret i1 %and0
}

@unsigned_low.in = private constant <4 x i32> <i32 0, i32 65535, i32 65536, i32 16777219>, align 16

define i1 @unsigned_low() #0 {
  %in = load <4 x i32>, ptr @unsigned_low.in, align 1
  %v = uitofp <4 x i32> %in to <4 x float>
  %v0 = extractelement <4 x float> %v, i32 0
  %b0 = bitcast float %v0 to i32
  %ok0 = icmp eq i32 %b0, 0
  %v1 = extractelement <4 x float> %v, i32 1
  %b1 = bitcast float %v1 to i32
  %ok1 = icmp eq i32 %b1, 1199570688
  %v2 = extractelement <4 x float> %v, i32 2
  %b2 = bitcast float %v2 to i32
  %ok2 = icmp eq i32 %b2, 1199570944
  %v3 = extractelement <4 x float> %v, i32 3
  %b3 = bitcast float %v3 to i32
  %ok3 = icmp eq i32 %b3, 1266679810
  %and0 = and i1 %ok0, %ok1
  %and1 = and i1 %and0, %ok2
  %and2 = and i1 %and1, %ok3
  ret i1 %and2
}

@unsigned_poison.in = private constant <4 x float> <float 0x7FF8000000000000, float 0x401F000000000000, float 0x7FF0000000000000, float 0x41EFFFFFE0000000>, align 16

define i1 @unsigned_poison() #0 {
  %in = load <4 x float>, ptr @unsigned_poison.in, align 1
  %v = fptoui <4 x float> %in to <4 x i32>
  %v1 = extractelement <4 x i32> %v, i32 1
  %ok1 = icmp eq i32 %v1, 7
  %v3 = extractelement <4 x i32> %v, i32 3
  %ok3 = icmp eq i32 %v3, 4294967040
  %and0 = and i1 %ok1, %ok3
  ret i1 %and0
}

@unsigned_double_poison.in = private constant <2 x double> <double 0x7FF8000000000000, double 0x41EFFFFFFFF80000>, align 16

define i1 @unsigned_double_poison() #0 {
  %in = load <2 x double>, ptr @unsigned_double_poison.in, align 1
  %v = fptoui <2 x double> %in to <2 x i32>
  %v1 = extractelement <2 x i32> %v, i32 1
  %ok1 = icmp eq i32 %v1, 4294967295
  ret i1 %ok1
}

define i32 @main() #0 {
  %r0 = call i1 @signed1()
  %r1 = call i1 @unsigned1()
  %a1 = and i1 %r0, %r1
  %r2 = call i1 @nneg1()
  %a2 = and i1 %a1, %r2
  %r3 = call i1 @tosi1()
  %a3 = and i1 %a2, %r3
  %r4 = call i1 @toui1()
  %a4 = and i1 %a3, %r4
  %r5 = call i1 @signed2()
  %a5 = and i1 %a4, %r5
  %r6 = call i1 @unsigned2()
  %a6 = and i1 %a5, %r6
  %r7 = call i1 @nneg2()
  %a7 = and i1 %a6, %r7
  %r8 = call i1 @tosi2()
  %a8 = and i1 %a7, %r8
  %r9 = call i1 @toui2()
  %a9 = and i1 %a8, %r9
  %r10 = call i1 @signed4()
  %a10 = and i1 %a9, %r10
  %r11 = call i1 @unsigned4()
  %a11 = and i1 %a10, %r11
  %r12 = call i1 @nneg4()
  %a12 = and i1 %a11, %r12
  %r13 = call i1 @tosi4()
  %a13 = and i1 %a12, %r13
  %r14 = call i1 @toui4()
  %a14 = and i1 %a13, %r14
  %r15 = call i1 @unsigned_double1()
  %a15 = and i1 %a14, %r15
  %r16 = call i1 @double_tosi1()
  %a16 = and i1 %a15, %r16
  %r17 = call i1 @double_toui1()
  %a17 = and i1 %a16, %r17
  %r18 = call i1 @extend1()
  %a18 = and i1 %a17, %r18
  %r19 = call i1 @narrow1()
  %a19 = and i1 %a18, %r19
  %r20 = call i1 @unsigned_double2()
  %a20 = and i1 %a19, %r20
  %r21 = call i1 @double_tosi2()
  %a21 = and i1 %a20, %r21
  %r22 = call i1 @double_toui2()
  %a22 = and i1 %a21, %r22
  %r23 = call i1 @extend2()
  %a23 = and i1 %a22, %r23
  %r24 = call i1 @narrow2()
  %a24 = and i1 %a23, %r24
  %r25 = call i1 @narrow_special()
  %a25 = and i1 %a24, %r25
  %r26 = call i1 @narrow_tiny()
  %a26 = and i1 %a25, %r26
  %r27 = call i1 @unsigned_low()
  %a27 = and i1 %a26, %r27
  %r28 = call i1 @unsigned_poison()
  %a28 = and i1 %a27, %r28
  %r29 = call i1 @unsigned_double_poison()
  %a29 = and i1 %a28, %r29
  %status = select i1 %a29, i32 0, i32 1
  ret i32 %status
}

attributes #0 = { "target-cpu"="x86-64" "target-features"="+sse2,-sse3,-ssse3,-sse4.1,-sse4.2,-avx,-avx2,-fma" }
