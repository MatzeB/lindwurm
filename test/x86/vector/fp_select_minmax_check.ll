target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
declare i32 @puts(ptr)
@failures = global i32 0
@out = global [8 x i64] zeroinitializer
@values32 = constant [16 x i32] [i32 0, i32 2147483648, i32 1065353216, i32 3212836864, i32 2139095040, i32 4286578688, i32 2143363909, i32 2139095041, i32 0, i32 2147483648, i32 1065353216, i32 3212836864, i32 2139095040, i32 4286578688, i32 2143363909, i32 2139095041]
@values64 = constant [16 x i64] [i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13830554455654793216, i64 9218868437227405312, i64 18442240474082181120, i64 9221140253039434428, i64 9218868437227405313, i64 0, i64 9223372036854775808, i64 4607182418800017408, i64 13830554455654793216, i64 9218868437227405312, i64 18442240474082181120, i64 9221140253039434428, i64 9218868437227405313]
declare void @minmax_sse2_32_2_olt_0(ptr, ptr, ptr)
@name_minmax_sse2_32_2_olt_0 = private constant [23 x i8] c"minmax_sse2_32_2_olt_0\00"
declare void @minmax_sse2_32_2_olt_1(ptr, ptr, ptr)
@name_minmax_sse2_32_2_olt_1 = private constant [23 x i8] c"minmax_sse2_32_2_olt_1\00"
declare void @minmax_avx_32_2_olt_0(ptr, ptr, ptr)
@name_minmax_avx_32_2_olt_0 = private constant [22 x i8] c"minmax_avx_32_2_olt_0\00"
declare void @minmax_sse2_32_2_ogt_0(ptr, ptr, ptr)
@name_minmax_sse2_32_2_ogt_0 = private constant [23 x i8] c"minmax_sse2_32_2_ogt_0\00"
declare void @minmax_sse2_32_2_ogt_1(ptr, ptr, ptr)
@name_minmax_sse2_32_2_ogt_1 = private constant [23 x i8] c"minmax_sse2_32_2_ogt_1\00"
declare void @minmax_avx_32_2_ogt_0(ptr, ptr, ptr)
@name_minmax_avx_32_2_ogt_0 = private constant [22 x i8] c"minmax_avx_32_2_ogt_0\00"
declare void @minmax_sse2_32_2_ule_0(ptr, ptr, ptr)
@name_minmax_sse2_32_2_ule_0 = private constant [23 x i8] c"minmax_sse2_32_2_ule_0\00"
declare void @minmax_sse2_32_2_ule_1(ptr, ptr, ptr)
@name_minmax_sse2_32_2_ule_1 = private constant [23 x i8] c"minmax_sse2_32_2_ule_1\00"
declare void @minmax_avx_32_2_ule_0(ptr, ptr, ptr)
@name_minmax_avx_32_2_ule_0 = private constant [22 x i8] c"minmax_avx_32_2_ule_0\00"
declare void @minmax_sse2_32_2_uge_0(ptr, ptr, ptr)
@name_minmax_sse2_32_2_uge_0 = private constant [23 x i8] c"minmax_sse2_32_2_uge_0\00"
declare void @minmax_sse2_32_2_uge_1(ptr, ptr, ptr)
@name_minmax_sse2_32_2_uge_1 = private constant [23 x i8] c"minmax_sse2_32_2_uge_1\00"
declare void @minmax_avx_32_2_uge_0(ptr, ptr, ptr)
@name_minmax_avx_32_2_uge_0 = private constant [22 x i8] c"minmax_avx_32_2_uge_0\00"
declare void @minmax_sse2_32_2_ole_0(ptr, ptr, ptr)
@name_minmax_sse2_32_2_ole_0 = private constant [23 x i8] c"minmax_sse2_32_2_ole_0\00"
declare void @minmax_sse2_32_2_ole_1(ptr, ptr, ptr)
@name_minmax_sse2_32_2_ole_1 = private constant [23 x i8] c"minmax_sse2_32_2_ole_1\00"
declare void @minmax_avx_32_2_ole_0(ptr, ptr, ptr)
@name_minmax_avx_32_2_ole_0 = private constant [22 x i8] c"minmax_avx_32_2_ole_0\00"
declare void @minmax_sse2_32_2_oge_0(ptr, ptr, ptr)
@name_minmax_sse2_32_2_oge_0 = private constant [23 x i8] c"minmax_sse2_32_2_oge_0\00"
declare void @minmax_sse2_32_2_oge_1(ptr, ptr, ptr)
@name_minmax_sse2_32_2_oge_1 = private constant [23 x i8] c"minmax_sse2_32_2_oge_1\00"
declare void @minmax_avx_32_2_oge_0(ptr, ptr, ptr)
@name_minmax_avx_32_2_oge_0 = private constant [22 x i8] c"minmax_avx_32_2_oge_0\00"
declare void @minmax_sse2_32_2_ult_0(ptr, ptr, ptr)
@name_minmax_sse2_32_2_ult_0 = private constant [23 x i8] c"minmax_sse2_32_2_ult_0\00"
declare void @minmax_sse2_32_2_ult_1(ptr, ptr, ptr)
@name_minmax_sse2_32_2_ult_1 = private constant [23 x i8] c"minmax_sse2_32_2_ult_1\00"
declare void @minmax_avx_32_2_ult_0(ptr, ptr, ptr)
@name_minmax_avx_32_2_ult_0 = private constant [22 x i8] c"minmax_avx_32_2_ult_0\00"
declare void @minmax_sse2_32_2_ugt_0(ptr, ptr, ptr)
@name_minmax_sse2_32_2_ugt_0 = private constant [23 x i8] c"minmax_sse2_32_2_ugt_0\00"
declare void @minmax_sse2_32_2_ugt_1(ptr, ptr, ptr)
@name_minmax_sse2_32_2_ugt_1 = private constant [23 x i8] c"minmax_sse2_32_2_ugt_1\00"
declare void @minmax_avx_32_2_ugt_0(ptr, ptr, ptr)
@name_minmax_avx_32_2_ugt_0 = private constant [22 x i8] c"minmax_avx_32_2_ugt_0\00"
declare void @minmax_avx2_32_4_olt_0(ptr, ptr, ptr)
@name_minmax_avx2_32_4_olt_0 = private constant [23 x i8] c"minmax_avx2_32_4_olt_0\00"
declare void @minmax_avx2_32_4_olt_1(ptr, ptr, ptr)
@name_minmax_avx2_32_4_olt_1 = private constant [23 x i8] c"minmax_avx2_32_4_olt_1\00"
declare void @minmax_avx2_32_4_uge_0(ptr, ptr, ptr)
@name_minmax_avx2_32_4_uge_0 = private constant [23 x i8] c"minmax_avx2_32_4_uge_0\00"
declare void @minmax_avx2_32_4_uge_1(ptr, ptr, ptr)
@name_minmax_avx2_32_4_uge_1 = private constant [23 x i8] c"minmax_avx2_32_4_uge_1\00"
declare void @minmax_avx2_32_8_olt_0(ptr, ptr, ptr)
@name_minmax_avx2_32_8_olt_0 = private constant [23 x i8] c"minmax_avx2_32_8_olt_0\00"
declare void @minmax_avx2_32_8_olt_1(ptr, ptr, ptr)
@name_minmax_avx2_32_8_olt_1 = private constant [23 x i8] c"minmax_avx2_32_8_olt_1\00"
declare void @minmax_avx2_32_8_uge_0(ptr, ptr, ptr)
@name_minmax_avx2_32_8_uge_0 = private constant [23 x i8] c"minmax_avx2_32_8_uge_0\00"
declare void @minmax_avx2_32_8_uge_1(ptr, ptr, ptr)
@name_minmax_avx2_32_8_uge_1 = private constant [23 x i8] c"minmax_avx2_32_8_uge_1\00"
declare void @minmax_avx2_64_2_olt_0(ptr, ptr, ptr)
@name_minmax_avx2_64_2_olt_0 = private constant [23 x i8] c"minmax_avx2_64_2_olt_0\00"
declare void @minmax_avx2_64_2_olt_1(ptr, ptr, ptr)
@name_minmax_avx2_64_2_olt_1 = private constant [23 x i8] c"minmax_avx2_64_2_olt_1\00"
declare void @minmax_avx2_64_2_uge_0(ptr, ptr, ptr)
@name_minmax_avx2_64_2_uge_0 = private constant [23 x i8] c"minmax_avx2_64_2_uge_0\00"
declare void @minmax_avx2_64_2_uge_1(ptr, ptr, ptr)
@name_minmax_avx2_64_2_uge_1 = private constant [23 x i8] c"minmax_avx2_64_2_uge_1\00"
declare void @minmax_avx2_64_4_olt_0(ptr, ptr, ptr)
@name_minmax_avx2_64_4_olt_0 = private constant [23 x i8] c"minmax_avx2_64_4_olt_0\00"
declare void @minmax_avx2_64_4_olt_1(ptr, ptr, ptr)
@name_minmax_avx2_64_4_olt_1 = private constant [23 x i8] c"minmax_avx2_64_4_olt_1\00"
declare void @minmax_avx2_64_4_uge_0(ptr, ptr, ptr)
@name_minmax_avx2_64_4_uge_0 = private constant [23 x i8] c"minmax_avx2_64_4_uge_0\00"
declare void @minmax_avx2_64_4_uge_1(ptr, ptr, ptr)
@name_minmax_avx2_64_4_uge_1 = private constant [23 x i8] c"minmax_avx2_64_4_uge_1\00"
define void @oracle_32_oge_0(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp oge float %af, %bf
  %want = select i1 %c, i32 %a, i32 %b
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_oge_1(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp oge float %af, %bf
  %want = select i1 %c, i32 %b, i32 %a
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_ogt_0(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp ogt float %af, %bf
  %want = select i1 %c, i32 %a, i32 %b
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_ogt_1(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp ogt float %af, %bf
  %want = select i1 %c, i32 %b, i32 %a
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_ole_0(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp ole float %af, %bf
  %want = select i1 %c, i32 %a, i32 %b
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_ole_1(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp ole float %af, %bf
  %want = select i1 %c, i32 %b, i32 %a
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_olt_0(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp olt float %af, %bf
  %want = select i1 %c, i32 %a, i32 %b
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_olt_1(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp olt float %af, %bf
  %want = select i1 %c, i32 %b, i32 %a
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_uge_0(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp uge float %af, %bf
  %want = select i1 %c, i32 %a, i32 %b
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_uge_1(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp uge float %af, %bf
  %want = select i1 %c, i32 %b, i32 %a
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_ugt_0(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp ugt float %af, %bf
  %want = select i1 %c, i32 %a, i32 %b
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_ugt_1(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp ugt float %af, %bf
  %want = select i1 %c, i32 %b, i32 %a
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_ule_0(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp ule float %af, %bf
  %want = select i1 %c, i32 %a, i32 %b
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_ule_1(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp ule float %af, %bf
  %want = select i1 %c, i32 %b, i32 %a
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_ult_0(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp ult float %af, %bf
  %want = select i1 %c, i32 %a, i32 %b
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_32_ult_1(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i32, ptr @values32, i64 %i
  %bp = getelementptr i32, ptr @values32, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i32, ptr %ap, i64 %k
  %bx = getelementptr i32, ptr %bp, i64 %k
  %ox = getelementptr i32, ptr @out, i64 %k
  %a = load i32, ptr %ax
  %b = load i32, ptr %bx
  %actual = load i32, ptr %ox
  %af = bitcast i32 %a to float
  %bf = bitcast i32 %b to float
  %c = fcmp ult float %af, %bf
  %want = select i1 %c, i32 %b, i32 %a
  %ok = icmp eq i32 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_64_olt_0(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i64, ptr @values64, i64 %i
  %bp = getelementptr i64, ptr @values64, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i64, ptr %ap, i64 %k
  %bx = getelementptr i64, ptr %bp, i64 %k
  %ox = getelementptr i64, ptr @out, i64 %k
  %a = load i64, ptr %ax
  %b = load i64, ptr %bx
  %actual = load i64, ptr %ox
  %af = bitcast i64 %a to double
  %bf = bitcast i64 %b to double
  %c = fcmp olt double %af, %bf
  %want = select i1 %c, i64 %a, i64 %b
  %ok = icmp eq i64 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_64_olt_1(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i64, ptr @values64, i64 %i
  %bp = getelementptr i64, ptr @values64, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i64, ptr %ap, i64 %k
  %bx = getelementptr i64, ptr %bp, i64 %k
  %ox = getelementptr i64, ptr @out, i64 %k
  %a = load i64, ptr %ax
  %b = load i64, ptr %bx
  %actual = load i64, ptr %ox
  %af = bitcast i64 %a to double
  %bf = bitcast i64 %b to double
  %c = fcmp olt double %af, %bf
  %want = select i1 %c, i64 %b, i64 %a
  %ok = icmp eq i64 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_64_uge_0(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i64, ptr @values64, i64 %i
  %bp = getelementptr i64, ptr @values64, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i64, ptr %ap, i64 %k
  %bx = getelementptr i64, ptr %bp, i64 %k
  %ox = getelementptr i64, ptr @out, i64 %k
  %a = load i64, ptr %ax
  %b = load i64, ptr %bx
  %actual = load i64, ptr %ox
  %af = bitcast i64 %a to double
  %bf = bitcast i64 %b to double
  %c = fcmp uge double %af, %bf
  %want = select i1 %c, i64 %a, i64 %b
  %ok = icmp eq i64 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define void @oracle_64_uge_1(ptr %fn, ptr %name, i64 %lanes) {
entry:
  br label %outer
outer:
  %n = phi i64 [0, %entry], [%next, %advance]
  %i = udiv i64 %n, 8
  %j = urem i64 %n, 8
  %ap = getelementptr i64, ptr @values64, i64 %i
  %bp = getelementptr i64, ptr @values64, i64 %j
  call void %fn(ptr %ap, ptr %bp, ptr @out)
  br label %inner
inner:
  %k = phi i64 [0, %outer], [%k1, %inner]
  %ax = getelementptr i64, ptr %ap, i64 %k
  %bx = getelementptr i64, ptr %bp, i64 %k
  %ox = getelementptr i64, ptr @out, i64 %k
  %a = load i64, ptr %ax
  %b = load i64, ptr %bx
  %actual = load i64, ptr %ox
  %af = bitcast i64 %a to double
  %bf = bitcast i64 %b to double
  %c = fcmp uge double %af, %bf
  %want = select i1 %c, i64 %b, i64 %a
  %ok = icmp eq i64 %actual, %want
  call void @check(i1 %ok, ptr %name)
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lanes
  br i1 %more, label %inner, label %advance
advance:
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %outer
exit:
  ret void
}
define i32 @main() {
  call void @oracle_32_olt_0(ptr @minmax_sse2_32_2_olt_0, ptr @name_minmax_sse2_32_2_olt_0, i64 2)
  call void @oracle_32_olt_1(ptr @minmax_sse2_32_2_olt_1, ptr @name_minmax_sse2_32_2_olt_1, i64 2)
  call void @oracle_32_olt_0(ptr @minmax_avx_32_2_olt_0, ptr @name_minmax_avx_32_2_olt_0, i64 2)
  call void @oracle_32_ogt_0(ptr @minmax_sse2_32_2_ogt_0, ptr @name_minmax_sse2_32_2_ogt_0, i64 2)
  call void @oracle_32_ogt_1(ptr @minmax_sse2_32_2_ogt_1, ptr @name_minmax_sse2_32_2_ogt_1, i64 2)
  call void @oracle_32_ogt_0(ptr @minmax_avx_32_2_ogt_0, ptr @name_minmax_avx_32_2_ogt_0, i64 2)
  call void @oracle_32_ule_0(ptr @minmax_sse2_32_2_ule_0, ptr @name_minmax_sse2_32_2_ule_0, i64 2)
  call void @oracle_32_ule_1(ptr @minmax_sse2_32_2_ule_1, ptr @name_minmax_sse2_32_2_ule_1, i64 2)
  call void @oracle_32_ule_0(ptr @minmax_avx_32_2_ule_0, ptr @name_minmax_avx_32_2_ule_0, i64 2)
  call void @oracle_32_uge_0(ptr @minmax_sse2_32_2_uge_0, ptr @name_minmax_sse2_32_2_uge_0, i64 2)
  call void @oracle_32_uge_1(ptr @minmax_sse2_32_2_uge_1, ptr @name_minmax_sse2_32_2_uge_1, i64 2)
  call void @oracle_32_uge_0(ptr @minmax_avx_32_2_uge_0, ptr @name_minmax_avx_32_2_uge_0, i64 2)
  call void @oracle_32_ole_0(ptr @minmax_sse2_32_2_ole_0, ptr @name_minmax_sse2_32_2_ole_0, i64 2)
  call void @oracle_32_ole_1(ptr @minmax_sse2_32_2_ole_1, ptr @name_minmax_sse2_32_2_ole_1, i64 2)
  call void @oracle_32_ole_0(ptr @minmax_avx_32_2_ole_0, ptr @name_minmax_avx_32_2_ole_0, i64 2)
  call void @oracle_32_oge_0(ptr @minmax_sse2_32_2_oge_0, ptr @name_minmax_sse2_32_2_oge_0, i64 2)
  call void @oracle_32_oge_1(ptr @minmax_sse2_32_2_oge_1, ptr @name_minmax_sse2_32_2_oge_1, i64 2)
  call void @oracle_32_oge_0(ptr @minmax_avx_32_2_oge_0, ptr @name_minmax_avx_32_2_oge_0, i64 2)
  call void @oracle_32_ult_0(ptr @minmax_sse2_32_2_ult_0, ptr @name_minmax_sse2_32_2_ult_0, i64 2)
  call void @oracle_32_ult_1(ptr @minmax_sse2_32_2_ult_1, ptr @name_minmax_sse2_32_2_ult_1, i64 2)
  call void @oracle_32_ult_0(ptr @minmax_avx_32_2_ult_0, ptr @name_minmax_avx_32_2_ult_0, i64 2)
  call void @oracle_32_ugt_0(ptr @minmax_sse2_32_2_ugt_0, ptr @name_minmax_sse2_32_2_ugt_0, i64 2)
  call void @oracle_32_ugt_1(ptr @minmax_sse2_32_2_ugt_1, ptr @name_minmax_sse2_32_2_ugt_1, i64 2)
  call void @oracle_32_ugt_0(ptr @minmax_avx_32_2_ugt_0, ptr @name_minmax_avx_32_2_ugt_0, i64 2)
  call void @oracle_32_olt_0(ptr @minmax_avx2_32_4_olt_0, ptr @name_minmax_avx2_32_4_olt_0, i64 4)
  call void @oracle_32_olt_1(ptr @minmax_avx2_32_4_olt_1, ptr @name_minmax_avx2_32_4_olt_1, i64 4)
  call void @oracle_32_uge_0(ptr @minmax_avx2_32_4_uge_0, ptr @name_minmax_avx2_32_4_uge_0, i64 4)
  call void @oracle_32_uge_1(ptr @minmax_avx2_32_4_uge_1, ptr @name_minmax_avx2_32_4_uge_1, i64 4)
  call void @oracle_32_olt_0(ptr @minmax_avx2_32_8_olt_0, ptr @name_minmax_avx2_32_8_olt_0, i64 8)
  call void @oracle_32_olt_1(ptr @minmax_avx2_32_8_olt_1, ptr @name_minmax_avx2_32_8_olt_1, i64 8)
  call void @oracle_32_uge_0(ptr @minmax_avx2_32_8_uge_0, ptr @name_minmax_avx2_32_8_uge_0, i64 8)
  call void @oracle_32_uge_1(ptr @minmax_avx2_32_8_uge_1, ptr @name_minmax_avx2_32_8_uge_1, i64 8)
  call void @oracle_64_olt_0(ptr @minmax_avx2_64_2_olt_0, ptr @name_minmax_avx2_64_2_olt_0, i64 2)
  call void @oracle_64_olt_1(ptr @minmax_avx2_64_2_olt_1, ptr @name_minmax_avx2_64_2_olt_1, i64 2)
  call void @oracle_64_uge_0(ptr @minmax_avx2_64_2_uge_0, ptr @name_minmax_avx2_64_2_uge_0, i64 2)
  call void @oracle_64_uge_1(ptr @minmax_avx2_64_2_uge_1, ptr @name_minmax_avx2_64_2_uge_1, i64 2)
  call void @oracle_64_olt_0(ptr @minmax_avx2_64_4_olt_0, ptr @name_minmax_avx2_64_4_olt_0, i64 4)
  call void @oracle_64_olt_1(ptr @minmax_avx2_64_4_olt_1, ptr @name_minmax_avx2_64_4_olt_1, i64 4)
  call void @oracle_64_uge_0(ptr @minmax_avx2_64_4_uge_0, ptr @name_minmax_avx2_64_4_uge_0, i64 4)
  call void @oracle_64_uge_1(ptr @minmax_avx2_64_4_uge_1, ptr @name_minmax_avx2_64_4_uge_1, i64 4)
  %bad = load i32, ptr @failures
  ret i32 %bad
}
define void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %exit, label %fail
fail:
  call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %exit
exit:
  ret void
}
