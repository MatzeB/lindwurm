; Runtime checks use numeric pointer values without dereferencing them.
target triple = "x86_64-unknown-linux-gnu"
@address_object = external global [64 x i8]
@memory = global [8 x i32] zeroinitializer
declare i32 @puts(ptr)
declare ptr @symbolic_scaled()
declare ptr @symbolic_narrow()
declare ptr @symbolic_nested()
declare ptr @symbolic_phi(i1)
declare ptr @symbolic_loop(i32)
declare ptr @symbolic_segment_cast()
declare ptr @index32(ptr, i64)
declare ptr @index32_signed(ptr, i8)
declare ptr @index32_constant(ptr)
declare ptr @index32_chain(ptr, i32, i32)
declare ptr @index32_loop(ptr, i32)
declare ptr @index32_symbolic()
declare i32 @index32_memory(ptr, i64, i32)
declare ptr addrspace(256) @index24(ptr addrspace(256), i64)
declare ptr addrspace(257) @index8(ptr addrspace(257), i64)
declare ptr addrspace(258) @index48(ptr addrspace(258), i64)

define i32 @check(i64 %actual, i64 %expected, ptr %name) {
  %ok = icmp eq i64 %actual, %expected
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

@name0 = private constant [18 x i8] c"symbolic_scaled.0\00"
@name1 = private constant [18 x i8] c"symbolic_narrow.1\00"
@name2 = private constant [18 x i8] c"symbolic_nested.2\00"
@name3 = private constant [15 x i8] c"symbolic_phi.3\00"
@name4 = private constant [15 x i8] c"symbolic_phi.4\00"
@name5 = private constant [16 x i8] c"symbolic_loop.5\00"
@name6 = private constant [24 x i8] c"symbolic_segment_cast.6\00"
@name7 = private constant [10 x i8] c"index32.7\00"
@name8 = private constant [10 x i8] c"index32.8\00"
@name9 = private constant [10 x i8] c"index32.9\00"
@name10 = private constant [11 x i8] c"index32.10\00"
@name11 = private constant [11 x i8] c"index32.11\00"
@name12 = private constant [11 x i8] c"index32.12\00"
@name13 = private constant [11 x i8] c"index32.13\00"
@name14 = private constant [11 x i8] c"index32.14\00"
@name15 = private constant [11 x i8] c"index32.15\00"
@name16 = private constant [11 x i8] c"index32.16\00"
@name17 = private constant [11 x i8] c"index24.17\00"
@name18 = private constant [11 x i8] c"index24.18\00"
@name19 = private constant [11 x i8] c"index24.19\00"
@name20 = private constant [11 x i8] c"index24.20\00"
@name21 = private constant [11 x i8] c"index24.21\00"
@name22 = private constant [11 x i8] c"index24.22\00"
@name23 = private constant [11 x i8] c"index24.23\00"
@name24 = private constant [11 x i8] c"index24.24\00"
@name25 = private constant [11 x i8] c"index24.25\00"
@name26 = private constant [11 x i8] c"index24.26\00"
@name27 = private constant [10 x i8] c"index8.27\00"
@name28 = private constant [10 x i8] c"index8.28\00"
@name29 = private constant [10 x i8] c"index8.29\00"
@name30 = private constant [10 x i8] c"index8.30\00"
@name31 = private constant [10 x i8] c"index8.31\00"
@name32 = private constant [10 x i8] c"index8.32\00"
@name33 = private constant [10 x i8] c"index8.33\00"
@name34 = private constant [10 x i8] c"index8.34\00"
@name35 = private constant [10 x i8] c"index8.35\00"
@name36 = private constant [10 x i8] c"index8.36\00"
@name37 = private constant [11 x i8] c"index48.37\00"
@name38 = private constant [11 x i8] c"index48.38\00"
@name39 = private constant [11 x i8] c"index48.39\00"
@name40 = private constant [11 x i8] c"index48.40\00"
@name41 = private constant [11 x i8] c"index48.41\00"
@name42 = private constant [11 x i8] c"index48.42\00"
@name43 = private constant [11 x i8] c"index48.43\00"
@name44 = private constant [11 x i8] c"index48.44\00"
@name45 = private constant [11 x i8] c"index48.45\00"
@name46 = private constant [11 x i8] c"index48.46\00"
@name47 = private constant [18 x i8] c"index32_signed.47\00"
@name48 = private constant [20 x i8] c"index32_constant.48\00"
@name49 = private constant [17 x i8] c"index32_chain.49\00"
@name50 = private constant [16 x i8] c"index32_loop.50\00"
@name51 = private constant [20 x i8] c"index32_symbolic.51\00"
@memory_name = private constant [7 x i8] c"memory\00"

define i32 @main() {
  %object = ptrtoint ptr @address_object to i64
  %scaled = mul i64 %object, 4
  %object32 = trunc i64 %object to i32
  %signed = sext i32 %object32 to i64
  %narrow = mul i64 %signed, 4
  %nested = add i64 %object, 12
  %loop = add i64 %object, 7
  %r0 = call ptr @symbolic_scaled()
  %v0 = ptrtoint ptr %r0 to i64
  %e0 = call i32 @check(i64 %v0, i64 %scaled, ptr @name0)
  %sum0 = add i32 0, %e0
  %r1 = call ptr @symbolic_narrow()
  %v1 = ptrtoint ptr %r1 to i64
  %e1 = call i32 @check(i64 %v1, i64 %narrow, ptr @name1)
  %sum1 = add i32 %sum0, %e1
  %r2 = call ptr @symbolic_nested()
  %v2 = ptrtoint ptr %r2 to i64
  %e2 = call i32 @check(i64 %v2, i64 %nested, ptr @name2)
  %sum2 = add i32 %sum1, %e2
  %r3 = call ptr @symbolic_phi(i1 true)
  %v3 = ptrtoint ptr %r3 to i64
  %e3 = call i32 @check(i64 %v3, i64 %object, ptr @name3)
  %sum3 = add i32 %sum2, %e3
  %r4 = call ptr @symbolic_phi(i1 false)
  %v4 = ptrtoint ptr %r4 to i64
  %e4 = call i32 @check(i64 %v4, i64 %scaled, ptr @name4)
  %sum4 = add i32 %sum3, %e4
  %r5 = call ptr @symbolic_loop(i32 7)
  %v5 = ptrtoint ptr %r5 to i64
  %e5 = call i32 @check(i64 %v5, i64 %loop, ptr @name5)
  %sum5 = add i32 %sum4, %e5
  %r6 = call ptr @symbolic_segment_cast()
  %v6 = ptrtoint ptr %r6 to i64
  %e6 = call i32 @check(i64 %v6, i64 1234, ptr @name6)
  %sum6 = add i32 %sum5, %e6
  %r7 = call ptr @index32(ptr inttoptr (i64 1311768464867721216 to ptr), i64 -1)
  %v7 = ptrtoint ptr %r7 to i64
  %e7 = call i32 @check(i64 %v7, i64 1311768469162688508, ptr @name7)
  %sum7 = add i32 %sum6, %e7
  %r8 = call ptr @index32(ptr inttoptr (i64 1311768464867721216 to ptr), i64 0)
  %v8 = ptrtoint ptr %r8 to i64
  %e8 = call i32 @check(i64 %v8, i64 1311768464867721216, ptr @name8)
  %sum8 = add i32 %sum7, %e8
  %r9 = call ptr @index32(ptr inttoptr (i64 1311768464867721216 to ptr), i64 1)
  %v9 = ptrtoint ptr %r9 to i64
  %e9 = call i32 @check(i64 %v9, i64 1311768464867721220, ptr @name9)
  %sum9 = add i32 %sum8, %e9
  %r10 = call ptr @index32(ptr inttoptr (i64 1311768464867721216 to ptr), i64 4294967299)
  %v10 = ptrtoint ptr %r10 to i64
  %e10 = call i32 @check(i64 %v10, i64 1311768464867721228, ptr @name10)
  %sum10 = add i32 %sum9, %e10
  %r11 = call ptr @index32(ptr inttoptr (i64 1311768464867721216 to ptr), i64 2147483647)
  %v11 = ptrtoint ptr %r11 to i64
  %e11 = call i32 @check(i64 %v11, i64 1311768469162688508, ptr @name11)
  %sum11 = add i32 %sum10, %e11
  %r12 = call ptr @index32(ptr inttoptr (i64 1311768469162688511 to ptr), i64 -1)
  %v12 = ptrtoint ptr %r12 to i64
  %e12 = call i32 @check(i64 %v12, i64 1311768469162688507, ptr @name12)
  %sum12 = add i32 %sum11, %e12
  %r13 = call ptr @index32(ptr inttoptr (i64 1311768469162688511 to ptr), i64 0)
  %v13 = ptrtoint ptr %r13 to i64
  %e13 = call i32 @check(i64 %v13, i64 1311768469162688511, ptr @name13)
  %sum13 = add i32 %sum12, %e13
  %r14 = call ptr @index32(ptr inttoptr (i64 1311768469162688511 to ptr), i64 1)
  %v14 = ptrtoint ptr %r14 to i64
  %e14 = call i32 @check(i64 %v14, i64 1311768464867721219, ptr @name14)
  %sum14 = add i32 %sum13, %e14
  %r15 = call ptr @index32(ptr inttoptr (i64 1311768469162688511 to ptr), i64 4294967299)
  %v15 = ptrtoint ptr %r15 to i64
  %e15 = call i32 @check(i64 %v15, i64 1311768464867721227, ptr @name15)
  %sum15 = add i32 %sum14, %e15
  %r16 = call ptr @index32(ptr inttoptr (i64 1311768469162688511 to ptr), i64 2147483647)
  %v16 = ptrtoint ptr %r16 to i64
  %e16 = call i32 @check(i64 %v16, i64 1311768469162688507, ptr @name16)
  %sum16 = add i32 %sum15, %e16
  %r17 = call ptr addrspace(256) @index24(ptr addrspace(256) inttoptr (i64 1311768467451412480 to ptr addrspace(256)), i64 -1)
  %v17 = ptrtoint ptr addrspace(256) %r17 to i64
  %e17 = call i32 @check(i64 %v17, i64 1311768467468189692, ptr @name17)
  %sum17 = add i32 %sum16, %e17
  %r18 = call ptr addrspace(256) @index24(ptr addrspace(256) inttoptr (i64 1311768467451412480 to ptr addrspace(256)), i64 0)
  %v18 = ptrtoint ptr addrspace(256) %r18 to i64
  %e18 = call i32 @check(i64 %v18, i64 1311768467451412480, ptr @name18)
  %sum18 = add i32 %sum17, %e18
  %r19 = call ptr addrspace(256) @index24(ptr addrspace(256) inttoptr (i64 1311768467451412480 to ptr addrspace(256)), i64 1)
  %v19 = ptrtoint ptr addrspace(256) %r19 to i64
  %e19 = call i32 @check(i64 %v19, i64 1311768467451412484, ptr @name19)
  %sum19 = add i32 %sum18, %e19
  %r20 = call ptr addrspace(256) @index24(ptr addrspace(256) inttoptr (i64 1311768467451412480 to ptr addrspace(256)), i64 16777219)
  %v20 = ptrtoint ptr addrspace(256) %r20 to i64
  %e20 = call i32 @check(i64 %v20, i64 1311768467451412492, ptr @name20)
  %sum20 = add i32 %sum19, %e20
  %r21 = call ptr addrspace(256) @index24(ptr addrspace(256) inttoptr (i64 1311768467451412480 to ptr addrspace(256)), i64 8388607)
  %v21 = ptrtoint ptr addrspace(256) %r21 to i64
  %e21 = call i32 @check(i64 %v21, i64 1311768467468189692, ptr @name21)
  %sum21 = add i32 %sum20, %e21
  %r22 = call ptr addrspace(256) @index24(ptr addrspace(256) inttoptr (i64 1311768467468189695 to ptr addrspace(256)), i64 -1)
  %v22 = ptrtoint ptr addrspace(256) %r22 to i64
  %e22 = call i32 @check(i64 %v22, i64 1311768467468189691, ptr @name22)
  %sum22 = add i32 %sum21, %e22
  %r23 = call ptr addrspace(256) @index24(ptr addrspace(256) inttoptr (i64 1311768467468189695 to ptr addrspace(256)), i64 0)
  %v23 = ptrtoint ptr addrspace(256) %r23 to i64
  %e23 = call i32 @check(i64 %v23, i64 1311768467468189695, ptr @name23)
  %sum23 = add i32 %sum22, %e23
  %r24 = call ptr addrspace(256) @index24(ptr addrspace(256) inttoptr (i64 1311768467468189695 to ptr addrspace(256)), i64 1)
  %v24 = ptrtoint ptr addrspace(256) %r24 to i64
  %e24 = call i32 @check(i64 %v24, i64 1311768467451412483, ptr @name24)
  %sum24 = add i32 %sum23, %e24
  %r25 = call ptr addrspace(256) @index24(ptr addrspace(256) inttoptr (i64 1311768467468189695 to ptr addrspace(256)), i64 16777219)
  %v25 = ptrtoint ptr addrspace(256) %r25 to i64
  %e25 = call i32 @check(i64 %v25, i64 1311768467451412491, ptr @name25)
  %sum25 = add i32 %sum24, %e25
  %r26 = call ptr addrspace(256) @index24(ptr addrspace(256) inttoptr (i64 1311768467468189695 to ptr addrspace(256)), i64 8388607)
  %v26 = ptrtoint ptr addrspace(256) %r26 to i64
  %e26 = call i32 @check(i64 %v26, i64 1311768467468189691, ptr @name26)
  %sum26 = add i32 %sum25, %e26
  %r27 = call ptr addrspace(257) @index8(ptr addrspace(257) inttoptr (i64 1311768467463790080 to ptr addrspace(257)), i64 -1)
  %v27 = ptrtoint ptr addrspace(257) %r27 to i64
  %e27 = call i32 @check(i64 %v27, i64 1311768467463790332, ptr @name27)
  %sum27 = add i32 %sum26, %e27
  %r28 = call ptr addrspace(257) @index8(ptr addrspace(257) inttoptr (i64 1311768467463790080 to ptr addrspace(257)), i64 0)
  %v28 = ptrtoint ptr addrspace(257) %r28 to i64
  %e28 = call i32 @check(i64 %v28, i64 1311768467463790080, ptr @name28)
  %sum28 = add i32 %sum27, %e28
  %r29 = call ptr addrspace(257) @index8(ptr addrspace(257) inttoptr (i64 1311768467463790080 to ptr addrspace(257)), i64 1)
  %v29 = ptrtoint ptr addrspace(257) %r29 to i64
  %e29 = call i32 @check(i64 %v29, i64 1311768467463790084, ptr @name29)
  %sum29 = add i32 %sum28, %e29
  %r30 = call ptr addrspace(257) @index8(ptr addrspace(257) inttoptr (i64 1311768467463790080 to ptr addrspace(257)), i64 259)
  %v30 = ptrtoint ptr addrspace(257) %r30 to i64
  %e30 = call i32 @check(i64 %v30, i64 1311768467463790092, ptr @name30)
  %sum30 = add i32 %sum29, %e30
  %r31 = call ptr addrspace(257) @index8(ptr addrspace(257) inttoptr (i64 1311768467463790080 to ptr addrspace(257)), i64 127)
  %v31 = ptrtoint ptr addrspace(257) %r31 to i64
  %e31 = call i32 @check(i64 %v31, i64 1311768467463790332, ptr @name31)
  %sum31 = add i32 %sum30, %e31
  %r32 = call ptr addrspace(257) @index8(ptr addrspace(257) inttoptr (i64 1311768467463790335 to ptr addrspace(257)), i64 -1)
  %v32 = ptrtoint ptr addrspace(257) %r32 to i64
  %e32 = call i32 @check(i64 %v32, i64 1311768467463790331, ptr @name32)
  %sum32 = add i32 %sum31, %e32
  %r33 = call ptr addrspace(257) @index8(ptr addrspace(257) inttoptr (i64 1311768467463790335 to ptr addrspace(257)), i64 0)
  %v33 = ptrtoint ptr addrspace(257) %r33 to i64
  %e33 = call i32 @check(i64 %v33, i64 1311768467463790335, ptr @name33)
  %sum33 = add i32 %sum32, %e33
  %r34 = call ptr addrspace(257) @index8(ptr addrspace(257) inttoptr (i64 1311768467463790335 to ptr addrspace(257)), i64 1)
  %v34 = ptrtoint ptr addrspace(257) %r34 to i64
  %e34 = call i32 @check(i64 %v34, i64 1311768467463790083, ptr @name34)
  %sum34 = add i32 %sum33, %e34
  %r35 = call ptr addrspace(257) @index8(ptr addrspace(257) inttoptr (i64 1311768467463790335 to ptr addrspace(257)), i64 259)
  %v35 = ptrtoint ptr addrspace(257) %r35 to i64
  %e35 = call i32 @check(i64 %v35, i64 1311768467463790091, ptr @name35)
  %sum35 = add i32 %sum34, %e35
  %r36 = call ptr addrspace(257) @index8(ptr addrspace(257) inttoptr (i64 1311768467463790335 to ptr addrspace(257)), i64 127)
  %v36 = ptrtoint ptr addrspace(257) %r36 to i64
  %e36 = call i32 @check(i64 %v36, i64 1311768467463790331, ptr @name36)
  %sum36 = add i32 %sum35, %e36
  %r37 = call ptr addrspace(258) @index48(ptr addrspace(258) inttoptr (i64 1311673391471656960 to ptr addrspace(258)), i64 -1)
  %v37 = ptrtoint ptr addrspace(258) %r37 to i64
  %e37 = call i32 @check(i64 %v37, i64 1311954866448367612, ptr @name37)
  %sum37 = add i32 %sum36, %e37
  %r38 = call ptr addrspace(258) @index48(ptr addrspace(258) inttoptr (i64 1311673391471656960 to ptr addrspace(258)), i64 0)
  %v38 = ptrtoint ptr addrspace(258) %r38 to i64
  %e38 = call i32 @check(i64 %v38, i64 1311673391471656960, ptr @name38)
  %sum38 = add i32 %sum37, %e38
  %r39 = call ptr addrspace(258) @index48(ptr addrspace(258) inttoptr (i64 1311673391471656960 to ptr addrspace(258)), i64 1)
  %v39 = ptrtoint ptr addrspace(258) %r39 to i64
  %e39 = call i32 @check(i64 %v39, i64 1311673391471656964, ptr @name39)
  %sum39 = add i32 %sum38, %e39
  %r40 = call ptr addrspace(258) @index48(ptr addrspace(258) inttoptr (i64 1311673391471656960 to ptr addrspace(258)), i64 281474976710659)
  %v40 = ptrtoint ptr addrspace(258) %r40 to i64
  %e40 = call i32 @check(i64 %v40, i64 1311673391471656972, ptr @name40)
  %sum40 = add i32 %sum39, %e40
  %r41 = call ptr addrspace(258) @index48(ptr addrspace(258) inttoptr (i64 1311673391471656960 to ptr addrspace(258)), i64 140737488355327)
  %v41 = ptrtoint ptr addrspace(258) %r41 to i64
  %e41 = call i32 @check(i64 %v41, i64 1311954866448367612, ptr @name41)
  %sum41 = add i32 %sum40, %e41
  %r42 = call ptr addrspace(258) @index48(ptr addrspace(258) inttoptr (i64 1311954866448367615 to ptr addrspace(258)), i64 -1)
  %v42 = ptrtoint ptr addrspace(258) %r42 to i64
  %e42 = call i32 @check(i64 %v42, i64 1311954866448367611, ptr @name42)
  %sum42 = add i32 %sum41, %e42
  %r43 = call ptr addrspace(258) @index48(ptr addrspace(258) inttoptr (i64 1311954866448367615 to ptr addrspace(258)), i64 0)
  %v43 = ptrtoint ptr addrspace(258) %r43 to i64
  %e43 = call i32 @check(i64 %v43, i64 1311954866448367615, ptr @name43)
  %sum43 = add i32 %sum42, %e43
  %r44 = call ptr addrspace(258) @index48(ptr addrspace(258) inttoptr (i64 1311954866448367615 to ptr addrspace(258)), i64 1)
  %v44 = ptrtoint ptr addrspace(258) %r44 to i64
  %e44 = call i32 @check(i64 %v44, i64 1311673391471656963, ptr @name44)
  %sum44 = add i32 %sum43, %e44
  %r45 = call ptr addrspace(258) @index48(ptr addrspace(258) inttoptr (i64 1311954866448367615 to ptr addrspace(258)), i64 281474976710659)
  %v45 = ptrtoint ptr addrspace(258) %r45 to i64
  %e45 = call i32 @check(i64 %v45, i64 1311673391471656971, ptr @name45)
  %sum45 = add i32 %sum44, %e45
  %r46 = call ptr addrspace(258) @index48(ptr addrspace(258) inttoptr (i64 1311954866448367615 to ptr addrspace(258)), i64 140737488355327)
  %v46 = ptrtoint ptr addrspace(258) %r46 to i64
  %e46 = call i32 @check(i64 %v46, i64 1311954866448367611, ptr @name46)
  %sum46 = add i32 %sum45, %e46
  %r47 = call ptr @index32_signed(ptr inttoptr (i64 1311768464867721216 to ptr), i8 -1)
  %v47 = ptrtoint ptr %r47 to i64
  %e47 = call i32 @check(i64 %v47, i64 1311768469162688508, ptr @name47)
  %sum47 = add i32 %sum46, %e47
  %r48 = call ptr @index32_constant(ptr inttoptr (i64 1311768464867721216 to ptr))
  %v48 = ptrtoint ptr %r48 to i64
  %e48 = call i32 @check(i64 %v48, i64 1311768469162688511, ptr @name48)
  %sum48 = add i32 %sum47, %e48
  %r49 = call ptr @index32_chain(ptr inttoptr (i64 1311768464867721216 to ptr), i32 -1, i32 1)
  %v49 = ptrtoint ptr %r49 to i64
  %e49 = call i32 @check(i64 %v49, i64 1311768469162688504, ptr @name49)
  %sum49 = add i32 %sum48, %e49
  %r50 = call ptr @index32_loop(ptr inttoptr (i64 1311768469162688511 to ptr), i32 7)
  %v50 = ptrtoint ptr %r50 to i64
  %e50 = call i32 @check(i64 %v50, i64 1311768464867721222, ptr @name50)
  %sum50 = add i32 %sum49, %e50
  %r51 = call ptr @index32_symbolic()
  %v51 = ptrtoint ptr %r51 to i64
  %e51 = call i32 @check(i64 %v51, i64 1311768464867721219, ptr @name51)
  %sum51 = add i32 %sum50, %e51
  %m = call i32 @index32_memory(ptr @memory, i64 3, i32 12345)
  %m64 = zext i32 %m to i64
  %me = call i32 @check(i64 %m64, i64 12345, ptr @memory_name)
  %total = add i32 %sum51, %me
  ret i32 %total
}
