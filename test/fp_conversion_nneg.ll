; Non-negative unsigned inputs can use the signed conversion.

define float @nneg_i32_float(i32 %x) {
  %r = uitofp nneg i32 %x to float
  ret float %r
}

define double @nneg_i32_double(i32 %x) {
  %r = uitofp nneg i32 %x to double
  ret double %r
}

define float @nneg_i64_float(i64 %x) {
  %r = uitofp nneg i64 %x to float
  ret float %r
}

define double @nneg_i64_double(i64 %x) {
  %r = uitofp nneg i64 %x to double
  ret double %r
}

define float @unsigned_i32_float(i32 %x) {
  %r = uitofp i32 %x to float
  ret float %r
}

define double @unsigned_i32_double(i32 %x) {
  %r = uitofp i32 %x to double
  ret double %r
}

define float @unsigned_i64_float(i64 %x) {
  %r = uitofp i64 %x to float
  ret float %r
}

define double @unsigned_i64_double(i64 %x) {
  %r = uitofp i64 %x to double
  ret double %r
}

define double @extended_i32(i32 %x) {
  %wide = zext i32 %x to i64
  %r = uitofp i64 %wide to double
  ret double %r
}
define double @masked_i64(i64 %x) {
  %low = and i64 %x, 2147483647
  %r = uitofp i64 %low to double
  ret double %r
}

define i32 @main() {
  %v0 = call float @nneg_i32_float(i32 0)
  %ok0 = fcmp oeq float %v0, 0.0
  %v1 = call float @nneg_i32_float(i32 2147483647)
  %ok1 = fcmp oeq float %v1, 2147483648.0
  %all1 = and i1 %ok0, %ok1
  %v2 = call double @nneg_i32_double(i32 0)
  %ok2 = fcmp oeq double %v2, 0.0
  %all2 = and i1 %all1, %ok2
  %v3 = call double @nneg_i32_double(i32 2147483647)
  %ok3 = fcmp oeq double %v3, 2147483647.0
  %all3 = and i1 %all2, %ok3
  %v4 = call float @nneg_i64_float(i64 0)
  %ok4 = fcmp oeq float %v4, 0.0
  %all4 = and i1 %all3, %ok4
  %v5 = call float @nneg_i64_float(i64 9223372036854775807)
  %ok5 = fcmp oeq float %v5, 9223372036854775808.0
  %all5 = and i1 %all4, %ok5
  %v6 = call double @nneg_i64_double(i64 0)
  %ok6 = fcmp oeq double %v6, 0.0
  %all6 = and i1 %all5, %ok6
  %v7 = call double @nneg_i64_double(i64 9223372036854775807)
  %ok7 = fcmp oeq double %v7, 9223372036854775808.0
  %all7 = and i1 %all6, %ok7
  %v8 = call float @unsigned_i32_float(i32 -1)
  %ok8 = fcmp oeq float %v8, 4294967296.0
  %all8 = and i1 %all7, %ok8
  %v9 = call double @unsigned_i32_double(i32 -1)
  %ok9 = fcmp oeq double %v9, 4294967295.0
  %all9 = and i1 %all8, %ok9
  %v10 = call float @unsigned_i64_float(i64 -1)
  %ok10 = fcmp oeq float %v10, 18446744073709551616.0
  %all10 = and i1 %all9, %ok10
  %v11 = call double @unsigned_i64_double(i64 -1)
  %ok11 = fcmp oeq double %v11, 18446744073709551616.0
  %all11 = and i1 %all10, %ok11
  %v12 = call double @extended_i32(i32 -1)
  %ok12 = fcmp oeq double %v12, 4294967295.0
  %all12 = and i1 %all11, %ok12
  %v13 = call double @masked_i64(i64 -1)
  %ok13 = fcmp oeq double %v13, 2147483647.0
  %all13 = and i1 %all12, %ok13
  %bad = xor i1 %all13, true
  %exit = zext i1 %bad to i32
  ret i32 %exit
}
