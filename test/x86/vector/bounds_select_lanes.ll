; Packed compare/select chains, with an unsupported SSE2 qword comparison
; retained to exercise the scalar fallback. All accesses allow unaligned data.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define void @bounds_16xi8_0(ptr %coords, ptr %values, i8 %limit, i1 %enabled, ptr %out) #0 {
  %coordinates = load <16 x i8>, ptr %coords, align 1
  %candidates = load <16 x i8>, ptr %values, align 1
  %nonnegative = icmp sgt <16 x i8> %coordinates, splat (i8 -1)
  %inserted = insertelement <16 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <16 x i1> %inserted, <16 x i1> poison, <16 x i32> zeroinitializer
  %allowed = select <16 x i1> %nonnegative, <16 x i1> %gate, <16 x i1> zeroinitializer
  %stable = freeze <16 x i1> %allowed
  %selected = select <16 x i1> %stable, <16 x i8> %candidates, <16 x i8> splat (i8 -1)
  %low = icmp sgt <16 x i8> %selected, splat (i8 -1)
  %ins = insertelement <16 x i8> poison, i8 %limit, i64 0
  %upper = shufflevector <16 x i8> %ins, <16 x i8> poison, <16 x i32> zeroinitializer
  %high = icmp slt <16 x i8> %selected, %upper
  %inside = select <16 x i1> %low, <16 x i1> %high, <16 x i1> zeroinitializer
  %result = zext <16 x i1> %inside to <16 x i8>
  store <16 x i8> %result, ptr %out, align 1
  ret void
}

define void @bounds_32xi8_2(ptr %coords, ptr %values, i8 %limit, i1 %enabled, ptr %out) #2 {
  %coordinates = load <32 x i8>, ptr %coords, align 1
  %candidates = load <32 x i8>, ptr %values, align 1
  %nonnegative = icmp sgt <32 x i8> %coordinates, splat (i8 -1)
  %inserted = insertelement <32 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <32 x i1> %inserted, <32 x i1> poison, <32 x i32> zeroinitializer
  %allowed = select <32 x i1> %nonnegative, <32 x i1> %gate, <32 x i1> zeroinitializer
  %stable = freeze <32 x i1> %allowed
  %selected = select <32 x i1> %stable, <32 x i8> %candidates, <32 x i8> splat (i8 -1)
  %low = icmp sgt <32 x i8> %selected, splat (i8 -1)
  %ins = insertelement <32 x i8> poison, i8 %limit, i64 0
  %upper = shufflevector <32 x i8> %ins, <32 x i8> poison, <32 x i32> zeroinitializer
  %high = icmp slt <32 x i8> %selected, %upper
  %inside = select <32 x i1> %low, <32 x i1> %high, <32 x i1> zeroinitializer
  %result = zext <32 x i1> %inside to <32 x i8>
  store <32 x i8> %result, ptr %out, align 1
  ret void
}

define void @bounds_8xi16_0(ptr %coords, ptr %values, i16 %limit, i1 %enabled, ptr %out) #0 {
  %coordinates = load <8 x i16>, ptr %coords, align 1
  %candidates = load <8 x i16>, ptr %values, align 1
  %nonnegative = icmp sgt <8 x i16> %coordinates, splat (i16 -1)
  %inserted = insertelement <8 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <8 x i1> %inserted, <8 x i1> poison, <8 x i32> zeroinitializer
  %allowed = select <8 x i1> %nonnegative, <8 x i1> %gate, <8 x i1> zeroinitializer
  %stable = freeze <8 x i1> %allowed
  %selected = select <8 x i1> %stable, <8 x i16> %candidates, <8 x i16> splat (i16 -1)
  %low = icmp sgt <8 x i16> %selected, splat (i16 -1)
  %ins = insertelement <8 x i16> poison, i16 %limit, i64 0
  %upper = shufflevector <8 x i16> %ins, <8 x i16> poison, <8 x i32> zeroinitializer
  %high = icmp slt <8 x i16> %selected, %upper
  %inside = select <8 x i1> %low, <8 x i1> %high, <8 x i1> zeroinitializer
  %result = zext <8 x i1> %inside to <8 x i16>
  store <8 x i16> %result, ptr %out, align 1
  ret void
}

define void @bounds_16xi16_2(ptr %coords, ptr %values, i16 %limit, i1 %enabled, ptr %out) #2 {
  %coordinates = load <16 x i16>, ptr %coords, align 1
  %candidates = load <16 x i16>, ptr %values, align 1
  %nonnegative = icmp sgt <16 x i16> %coordinates, splat (i16 -1)
  %inserted = insertelement <16 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <16 x i1> %inserted, <16 x i1> poison, <16 x i32> zeroinitializer
  %allowed = select <16 x i1> %nonnegative, <16 x i1> %gate, <16 x i1> zeroinitializer
  %stable = freeze <16 x i1> %allowed
  %selected = select <16 x i1> %stable, <16 x i16> %candidates, <16 x i16> splat (i16 -1)
  %low = icmp sgt <16 x i16> %selected, splat (i16 -1)
  %ins = insertelement <16 x i16> poison, i16 %limit, i64 0
  %upper = shufflevector <16 x i16> %ins, <16 x i16> poison, <16 x i32> zeroinitializer
  %high = icmp slt <16 x i16> %selected, %upper
  %inside = select <16 x i1> %low, <16 x i1> %high, <16 x i1> zeroinitializer
  %result = zext <16 x i1> %inside to <16 x i16>
  store <16 x i16> %result, ptr %out, align 1
  ret void
}

define void @bounds_4xi32_0(ptr %coords, ptr %values, i32 %limit, i1 %enabled, ptr %out) #0 {
  %coordinates = load <4 x i32>, ptr %coords, align 1
  %candidates = load <4 x i32>, ptr %values, align 1
  %nonnegative = icmp sgt <4 x i32> %coordinates, splat (i32 -1)
  %inserted = insertelement <4 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <4 x i1> %inserted, <4 x i1> poison, <4 x i32> zeroinitializer
  %allowed = select <4 x i1> %nonnegative, <4 x i1> %gate, <4 x i1> zeroinitializer
  %stable = freeze <4 x i1> %allowed
  %selected = select <4 x i1> %stable, <4 x i32> %candidates, <4 x i32> splat (i32 -1)
  %low = icmp sgt <4 x i32> %selected, splat (i32 -1)
  %ins = insertelement <4 x i32> poison, i32 %limit, i64 0
  %upper = shufflevector <4 x i32> %ins, <4 x i32> poison, <4 x i32> zeroinitializer
  %high = icmp slt <4 x i32> %selected, %upper
  %inside = select <4 x i1> %low, <4 x i1> %high, <4 x i1> zeroinitializer
  %result = zext <4 x i1> %inside to <4 x i32>
  store <4 x i32> %result, ptr %out, align 1
  ret void
}

define void @bounds_8xi32_2(ptr %coords, ptr %values, i32 %limit, i1 %enabled, ptr %out) #2 {
  %coordinates = load <8 x i32>, ptr %coords, align 1
  %candidates = load <8 x i32>, ptr %values, align 1
  %nonnegative = icmp sgt <8 x i32> %coordinates, splat (i32 -1)
  %inserted = insertelement <8 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <8 x i1> %inserted, <8 x i1> poison, <8 x i32> zeroinitializer
  %allowed = select <8 x i1> %nonnegative, <8 x i1> %gate, <8 x i1> zeroinitializer
  %stable = freeze <8 x i1> %allowed
  %selected = select <8 x i1> %stable, <8 x i32> %candidates, <8 x i32> splat (i32 -1)
  %low = icmp sgt <8 x i32> %selected, splat (i32 -1)
  %ins = insertelement <8 x i32> poison, i32 %limit, i64 0
  %upper = shufflevector <8 x i32> %ins, <8 x i32> poison, <8 x i32> zeroinitializer
  %high = icmp slt <8 x i32> %selected, %upper
  %inside = select <8 x i1> %low, <8 x i1> %high, <8 x i1> zeroinitializer
  %result = zext <8 x i1> %inside to <8 x i32>
  store <8 x i32> %result, ptr %out, align 1
  ret void
}

define void @bounds_2xi64_1(ptr %coords, ptr %values, i64 %limit, i1 %enabled, ptr %out) #1 {
  %coordinates = load <2 x i64>, ptr %coords, align 1
  %candidates = load <2 x i64>, ptr %values, align 1
  %nonnegative = icmp sgt <2 x i64> %coordinates, splat (i64 -1)
  %inserted = insertelement <2 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <2 x i1> %inserted, <2 x i1> poison, <2 x i32> zeroinitializer
  %allowed = select <2 x i1> %nonnegative, <2 x i1> %gate, <2 x i1> zeroinitializer
  %stable = freeze <2 x i1> %allowed
  %selected = select <2 x i1> %stable, <2 x i64> %candidates, <2 x i64> splat (i64 -1)
  %low = icmp sgt <2 x i64> %selected, splat (i64 -1)
  %ins = insertelement <2 x i64> poison, i64 %limit, i64 0
  %upper = shufflevector <2 x i64> %ins, <2 x i64> poison, <2 x i32> zeroinitializer
  %high = icmp slt <2 x i64> %selected, %upper
  %inside = select <2 x i1> %low, <2 x i1> %high, <2 x i1> zeroinitializer
  %result = zext <2 x i1> %inside to <2 x i64>
  store <2 x i64> %result, ptr %out, align 1
  ret void
}

define void @bounds_4xi64_2(ptr %coords, ptr %values, i64 %limit, i1 %enabled, ptr %out) #2 {
  %coordinates = load <4 x i64>, ptr %coords, align 1
  %candidates = load <4 x i64>, ptr %values, align 1
  %nonnegative = icmp sgt <4 x i64> %coordinates, splat (i64 -1)
  %inserted = insertelement <4 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <4 x i1> %inserted, <4 x i1> poison, <4 x i32> zeroinitializer
  %allowed = select <4 x i1> %nonnegative, <4 x i1> %gate, <4 x i1> zeroinitializer
  %stable = freeze <4 x i1> %allowed
  %selected = select <4 x i1> %stable, <4 x i64> %candidates, <4 x i64> splat (i64 -1)
  %low = icmp sgt <4 x i64> %selected, splat (i64 -1)
  %ins = insertelement <4 x i64> poison, i64 %limit, i64 0
  %upper = shufflevector <4 x i64> %ins, <4 x i64> poison, <4 x i32> zeroinitializer
  %high = icmp slt <4 x i64> %selected, %upper
  %inside = select <4 x i1> %low, <4 x i1> %high, <4 x i1> zeroinitializer
  %result = zext <4 x i1> %inside to <4 x i64>
  store <4 x i64> %result, ptr %out, align 1
  ret void
}

define void @bounds_2xi64_0(ptr %coords, ptr %values, i64 %limit, i1 %enabled, ptr %out) #0 {
  %coordinates = load <2 x i64>, ptr %coords, align 1
  %candidates = load <2 x i64>, ptr %values, align 1
  %nonnegative = icmp sgt <2 x i64> %coordinates, splat (i64 -1)
  %inserted = insertelement <2 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <2 x i1> %inserted, <2 x i1> poison, <2 x i32> zeroinitializer
  %allowed = select <2 x i1> %nonnegative, <2 x i1> %gate, <2 x i1> zeroinitializer
  %stable = freeze <2 x i1> %allowed
  %selected = select <2 x i1> %stable, <2 x i64> %candidates, <2 x i64> splat (i64 -1)
  %low = icmp sgt <2 x i64> %selected, splat (i64 -1)
  %ins = insertelement <2 x i64> poison, i64 %limit, i64 0
  %upper = shufflevector <2 x i64> %ins, <2 x i64> poison, <2 x i32> zeroinitializer
  %high = icmp slt <2 x i64> %selected, %upper
  %inside = select <2 x i1> %low, <2 x i1> %high, <2 x i1> zeroinitializer
  %result = zext <2 x i1> %inside to <2 x i64>
  store <2 x i64> %result, ptr %out, align 1
  ret void
}

define void @bounds_4xfloat_0(ptr %coords, ptr %values, float %limit, i1 %enabled, ptr %out) #0 {
  %coordinates = load <4 x float>, ptr %coords, align 1
  %candidates = load <4 x float>, ptr %values, align 1
  %nonnegative = fcmp oge <4 x float> %coordinates, splat (float 0.000000e+00)
  %inserted = insertelement <4 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <4 x i1> %inserted, <4 x i1> poison, <4 x i32> zeroinitializer
  %allowed = select <4 x i1> %nonnegative, <4 x i1> %gate, <4 x i1> zeroinitializer
  %stable = freeze <4 x i1> %allowed
  %selected = select <4 x i1> %stable, <4 x float> %candidates, <4 x float> splat (float -1.000000e+00)
  %low = fcmp oge <4 x float> %selected, splat (float 0.000000e+00)
  %ins = insertelement <4 x float> poison, float %limit, i64 0
  %upper = shufflevector <4 x float> %ins, <4 x float> poison, <4 x i32> zeroinitializer
  %high = fcmp olt <4 x float> %selected, %upper
  %inside = select <4 x i1> %low, <4 x i1> %high, <4 x i1> zeroinitializer
  %result = zext <4 x i1> %inside to <4 x i32>
  store <4 x i32> %result, ptr %out, align 1
  ret void
}

define void @bounds_8xfloat_2(ptr %coords, ptr %values, float %limit, i1 %enabled, ptr %out) #2 {
  %coordinates = load <8 x float>, ptr %coords, align 1
  %candidates = load <8 x float>, ptr %values, align 1
  %nonnegative = fcmp oge <8 x float> %coordinates, splat (float 0.000000e+00)
  %inserted = insertelement <8 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <8 x i1> %inserted, <8 x i1> poison, <8 x i32> zeroinitializer
  %allowed = select <8 x i1> %nonnegative, <8 x i1> %gate, <8 x i1> zeroinitializer
  %stable = freeze <8 x i1> %allowed
  %selected = select <8 x i1> %stable, <8 x float> %candidates, <8 x float> splat (float -1.000000e+00)
  %low = fcmp oge <8 x float> %selected, splat (float 0.000000e+00)
  %ins = insertelement <8 x float> poison, float %limit, i64 0
  %upper = shufflevector <8 x float> %ins, <8 x float> poison, <8 x i32> zeroinitializer
  %high = fcmp olt <8 x float> %selected, %upper
  %inside = select <8 x i1> %low, <8 x i1> %high, <8 x i1> zeroinitializer
  %result = zext <8 x i1> %inside to <8 x i32>
  store <8 x i32> %result, ptr %out, align 1
  ret void
}

define void @bounds_2xdouble_0(ptr %coords, ptr %values, double %limit, i1 %enabled, ptr %out) #0 {
  %coordinates = load <2 x double>, ptr %coords, align 1
  %candidates = load <2 x double>, ptr %values, align 1
  %nonnegative = fcmp oge <2 x double> %coordinates, splat (double 0.000000e+00)
  %inserted = insertelement <2 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <2 x i1> %inserted, <2 x i1> poison, <2 x i32> zeroinitializer
  %allowed = select <2 x i1> %nonnegative, <2 x i1> %gate, <2 x i1> zeroinitializer
  %stable = freeze <2 x i1> %allowed
  %selected = select <2 x i1> %stable, <2 x double> %candidates, <2 x double> splat (double -1.000000e+00)
  %low = fcmp oge <2 x double> %selected, splat (double 0.000000e+00)
  %ins = insertelement <2 x double> poison, double %limit, i64 0
  %upper = shufflevector <2 x double> %ins, <2 x double> poison, <2 x i32> zeroinitializer
  %high = fcmp olt <2 x double> %selected, %upper
  %inside = select <2 x i1> %low, <2 x i1> %high, <2 x i1> zeroinitializer
  %result = zext <2 x i1> %inside to <2 x i64>
  store <2 x i64> %result, ptr %out, align 1
  ret void
}

define void @bounds_4xdouble_2(ptr %coords, ptr %values, double %limit, i1 %enabled, ptr %out) #2 {
  %coordinates = load <4 x double>, ptr %coords, align 1
  %candidates = load <4 x double>, ptr %values, align 1
  %nonnegative = fcmp oge <4 x double> %coordinates, splat (double 0.000000e+00)
  %inserted = insertelement <4 x i1> poison, i1 %enabled, i64 0
  %gate = shufflevector <4 x i1> %inserted, <4 x i1> poison, <4 x i32> zeroinitializer
  %allowed = select <4 x i1> %nonnegative, <4 x i1> %gate, <4 x i1> zeroinitializer
  %stable = freeze <4 x i1> %allowed
  %selected = select <4 x i1> %stable, <4 x double> %candidates, <4 x double> splat (double -1.000000e+00)
  %low = fcmp oge <4 x double> %selected, splat (double 0.000000e+00)
  %ins = insertelement <4 x double> poison, double %limit, i64 0
  %upper = shufflevector <4 x double> %ins, <4 x double> poison, <4 x i32> zeroinitializer
  %high = fcmp olt <4 x double> %selected, %upper
  %inside = select <4 x i1> %low, <4 x i1> %high, <4 x i1> zeroinitializer
  %result = zext <4 x i1> %inside to <4 x i64>
  store <4 x i64> %result, ptr %out, align 1
  ret void
}

attributes #0 = { "target-cpu"="x86-64" }
attributes #1 = { "target-cpu"="x86-64-v2" }
attributes #2 = { "target-cpu"="x86-64-v3" }
