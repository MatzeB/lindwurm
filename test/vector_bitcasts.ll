target triple = "x86_64-unknown-linux-gnu"

@bits0 = private constant i32 2147516325

define i1 @cast0() #0 {
  %s = load i32, ptr @bits0, align 1
  %v = bitcast i32 %s to <4 x i8>
  %e0 = extractelement <4 x i8> %v, i32 0
  %ok0 = icmp eq i8 %e0, 165
  %e1 = extractelement <4 x i8> %v, i32 1
  %ok1 = icmp eq i8 %e1, 127
  %e2 = extractelement <4 x i8> %v, i32 2
  %ok2 = icmp eq i8 %e2, 0
  %e3 = extractelement <4 x i8> %v, i32 3
  %ok3 = icmp eq i8 %e3, 128
  %loaded = load <4 x i8>, ptr @bits0, align 1
  %back = bitcast <4 x i8> %loaded to i32
  %same = icmp eq i32 %back, 2147516325
  %a0 = and i1 %same, %ok0
  %a1 = and i1 %a0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@bits1 = private constant i64 18364758544493064720

define i1 @cast1() #0 {
  %s = load i64, ptr @bits1, align 1
  %v = bitcast i64 %s to <4 x i16>
  %e0 = extractelement <4 x i16> %v, i32 0
  %ok0 = icmp eq i16 %e0, 12816
  %e1 = extractelement <4 x i16> %v, i32 1
  %ok1 = icmp eq i16 %e1, 30292
  %e2 = extractelement <4 x i16> %v, i32 2
  %ok2 = icmp eq i16 %e2, 47768
  %e3 = extractelement <4 x i16> %v, i32 3
  %ok3 = icmp eq i16 %e3, 65244
  %loaded = load <4 x i16>, ptr @bits1, align 1
  %back = bitcast <4 x i16> %loaded to i64
  %same = icmp eq i64 %back, 18364758544493064720
  %a0 = and i1 %same, %ok0
  %a1 = and i1 %a0, %ok1
  %a2 = and i1 %a1, %ok2
  %a3 = and i1 %a2, %ok3
  ret i1 %a3
}

@bits2 = private constant i64 9223372038998139717

define i1 @cast2() #0 {
  %s = load i64, ptr @bits2, align 1
  %v = bitcast i64 %s to <2 x float>
  %e0 = extractelement <2 x float> %v, i32 0
  %b0 = bitcast float %e0 to i32
  %ok0 = icmp eq i32 %b0, 2143363909
  %e1 = extractelement <2 x float> %v, i32 1
  %b1 = bitcast float %e1 to i32
  %ok1 = icmp eq i32 %b1, 2147483648
  %loaded = load <2 x float>, ptr @bits2, align 1
  %back = bitcast <2 x float> %loaded to i64
  %same = icmp eq i64 %back, 9223372038998139717
  %a0 = and i1 %same, %ok0
  %a1 = and i1 %a0, %ok1
  ret i1 %a1
}

@bits3 = private constant i32 2141266757

define i1 @cast3() #0 {
  %s = load i32, ptr @bits3, align 1
  %v = bitcast i32 %s to <1 x float>
  %e0 = extractelement <1 x float> %v, i32 0
  %b0 = bitcast float %e0 to i32
  %ok0 = icmp eq i32 %b0, 2141266757
  %loaded = load <1 x float>, ptr @bits3, align 1
  %back = bitcast <1 x float> %loaded to i32
  %same = icmp eq i32 %back, 2141266757
  %a0 = and i1 %same, %ok0
  ret i1 %a0
}

@bits4 = private constant i32 2143363909

define i1 @cast4() #0 {
  %s = load float, ptr @bits4, align 1
  %v = bitcast float %s to <2 x i16>
  %e0 = extractelement <2 x i16> %v, i32 0
  %ok0 = icmp eq i16 %e0, 9029
  %e1 = extractelement <2 x i16> %v, i32 1
  %ok1 = icmp eq i16 %e1, 32705
  %loaded = load <2 x i16>, ptr @bits4, align 1
  %back = bitcast <2 x i16> %loaded to float
  %raw = bitcast float %back to i32
  %same = icmp eq i32 %raw, 2143363909
  %a0 = and i1 %same, %ok0
  %a1 = and i1 %a0, %ok1
  ret i1 %a1
}

@bits5 = private constant i64 9223372036854775808

define i1 @cast5() #0 {
  %s = load double, ptr @bits5, align 1
  %v = bitcast double %s to <2 x i32>
  %e0 = extractelement <2 x i32> %v, i32 0
  %ok0 = icmp eq i32 %e0, 0
  %e1 = extractelement <2 x i32> %v, i32 1
  %ok1 = icmp eq i32 %e1, 2147483648
  %loaded = load <2 x i32>, ptr @bits5, align 1
  %back = bitcast <2 x i32> %loaded to double
  %raw = bitcast double %back to i64
  %same = icmp eq i64 %raw, 9223372036854775808
  %a0 = and i1 %same, %ok0
  %a1 = and i1 %a0, %ok1
  ret i1 %a1
}

@bits6 = private constant i64 18410715278833951557

define i1 @cast6() #0 {
  %s = load double, ptr @bits6, align 1
  %v = bitcast double %s to <2 x float>
  %e0 = extractelement <2 x float> %v, i32 0
  %b0 = bitcast float %e0 to i32
  %ok0 = icmp eq i32 %b0, 2143363909
  %e1 = extractelement <2 x float> %v, i32 1
  %b1 = bitcast float %e1 to i32
  %ok1 = icmp eq i32 %b1, 4286578688
  %loaded = load <2 x float>, ptr @bits6, align 1
  %back = bitcast <2 x float> %loaded to double
  %raw = bitcast double %back to i64
  %same = icmp eq i64 %raw, 18410715278833951557
  %a0 = and i1 %same, %ok0
  %a1 = and i1 %a0, %ok1
  ret i1 %a1
}

@bits7 = private constant i64 9221140253039434428

define i1 @cast7() #0 {
  %s = load i64, ptr @bits7, align 1
  %v = bitcast i64 %s to <1 x double>
  %e0 = extractelement <1 x double> %v, i32 0
  %b0 = bitcast double %e0 to i64
  %ok0 = icmp eq i64 %b0, 9221140253039434428
  %loaded = load <1 x double>, ptr @bits7, align 1
  %back = bitcast <1 x double> %loaded to i64
  %same = icmp eq i64 %back, 9221140253039434428
  %a0 = and i1 %same, %ok0
  ret i1 %a0
}

define i32 @main() #0 {
  %r0 = call i1 @cast0()
  %r1 = call i1 @cast1()
  %a1 = and i1 %r0, %r1
  %r2 = call i1 @cast2()
  %a2 = and i1 %a1, %r2
  %r3 = call i1 @cast3()
  %a3 = and i1 %a2, %r3
  %r4 = call i1 @cast4()
  %a4 = and i1 %a3, %r4
  %r5 = call i1 @cast5()
  %a5 = and i1 %a4, %r5
  %r6 = call i1 @cast6()
  %a6 = and i1 %a5, %r6
  %r7 = call i1 @cast7()
  %a7 = and i1 %a6, %r7
  %status = select i1 %a7, i32 0, i32 1
  ret i32 %status
}

attributes #0 = { "target-cpu"="x86-64" "target-features"="+sse2,-sse3,-ssse3,-sse4.1,-sse4.2,-avx,-avx2,-fma" }
