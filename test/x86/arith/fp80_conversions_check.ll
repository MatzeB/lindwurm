; Runtime checker: conversions truncate independently of ambient rounding and
; preserve all integer bits representable in extended precision. NaN/out-of-range
; float-to-integer results are poison in LLVM and are deliberately not compared.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@failures = internal global i32 0
declare i32 @puts(ptr)
declare void @llvm.set.rounding(i32)
declare i32 @llvm.get.rounding()
declare i16 @fptosi16_sse3(double)
declare i16 @fptoui16_sse3(double)
declare double @sitofp16_sse3(i16)
declare double @uitofp16_sse3(i16)
declare i32 @fptosi32_sse3(double)
declare i32 @fptoui32_sse3(double)
declare double @sitofp32_sse3(i32)
declare double @uitofp32_sse3(i32)
declare i64 @fptosi64_sse3(double)
declare i64 @fptoui64_sse3(double)
declare double @sitofp64_sse3(i64)
declare double @uitofp64_sse3(i64)
declare i16 @fptosi16_sse2(double)
declare i16 @fptoui16_sse2(double)
declare double @sitofp16_sse2(i16)
declare double @uitofp16_sse2(i16)
declare i32 @fptosi32_sse2(double)
declare i32 @fptoui32_sse2(double)
declare double @sitofp32_sse2(i32)
declare double @uitofp32_sse2(i32)
declare i64 @fptosi64_sse2(double)
declare i64 @fptoui64_sse2(double)
declare double @sitofp64_sse2(i64)
declare double @uitofp64_sse2(i64)
declare i64 @roundtrip_i64(i64)
declare i64 @roundtrip_u64(i64)
@name0 = private constant [20 x i8] c"fptosi16_sse3 -1.75\00"
@name1 = private constant [18 x i8] c"fptosi16_sse3 0.0\00"
@name2 = private constant [19 x i8] c"fptosi16_sse3 -0.0\00"
@name3 = private constant [24 x i8] c"fptosi16_sse3 -32768.75\00"
@name4 = private constant [23 x i8] c"fptosi16_sse3 32767.75\00"
@name5 = private constant [19 x i8] c"fptoui16_sse3 1.75\00"
@name6 = private constant [20 x i8] c"fptoui16_sse3 -0.75\00"
@name7 = private constant [19 x i8] c"fptoui16_sse3 -0.0\00"
@name8 = private constant [23 x i8] c"fptoui16_sse3 65535.75\00"
@name9 = private constant [14 x i8] c"sitofp16_sse3\00"
@name10 = private constant [14 x i8] c"uitofp16_sse3\00"
@name11 = private constant [20 x i8] c"fptosi32_sse3 -1.75\00"
@name12 = private constant [18 x i8] c"fptosi32_sse3 0.0\00"
@name13 = private constant [19 x i8] c"fptosi32_sse3 -0.0\00"
@name14 = private constant [29 x i8] c"fptosi32_sse3 -2147483648.75\00"
@name15 = private constant [28 x i8] c"fptosi32_sse3 2147483647.75\00"
@name16 = private constant [19 x i8] c"fptoui32_sse3 1.75\00"
@name17 = private constant [20 x i8] c"fptoui32_sse3 -0.75\00"
@name18 = private constant [19 x i8] c"fptoui32_sse3 -0.0\00"
@name19 = private constant [28 x i8] c"fptoui32_sse3 4294967295.75\00"
@name20 = private constant [14 x i8] c"sitofp32_sse3\00"
@name21 = private constant [14 x i8] c"uitofp32_sse3\00"
@name22 = private constant [20 x i8] c"fptosi64_sse3 -1.75\00"
@name23 = private constant [18 x i8] c"fptosi64_sse3 0.0\00"
@name24 = private constant [19 x i8] c"fptosi64_sse3 -0.0\00"
@name25 = private constant [33 x i8] c"fptosi64_sse3 0x43DFFFFFFFFFFFFF\00"
@name26 = private constant [37 x i8] c"fptosi64_sse3 -9223372036854775808.0\00"
@name27 = private constant [19 x i8] c"fptoui64_sse3 1.75\00"
@name28 = private constant [20 x i8] c"fptoui64_sse3 -0.75\00"
@name29 = private constant [19 x i8] c"fptoui64_sse3 -0.0\00"
@name30 = private constant [33 x i8] c"fptoui64_sse3 0x43E0000000000000\00"
@name31 = private constant [33 x i8] c"fptoui64_sse3 0x43EFFFFFFFFFFFFF\00"
@name32 = private constant [14 x i8] c"sitofp64_sse3\00"
@name33 = private constant [14 x i8] c"uitofp64_sse3\00"
@name34 = private constant [20 x i8] c"fptosi16_sse2 -1.75\00"
@name35 = private constant [18 x i8] c"fptosi16_sse2 0.0\00"
@name36 = private constant [19 x i8] c"fptosi16_sse2 -0.0\00"
@name37 = private constant [24 x i8] c"fptosi16_sse2 -32768.75\00"
@name38 = private constant [23 x i8] c"fptosi16_sse2 32767.75\00"
@name39 = private constant [19 x i8] c"fptoui16_sse2 1.75\00"
@name40 = private constant [20 x i8] c"fptoui16_sse2 -0.75\00"
@name41 = private constant [19 x i8] c"fptoui16_sse2 -0.0\00"
@name42 = private constant [23 x i8] c"fptoui16_sse2 65535.75\00"
@name43 = private constant [14 x i8] c"sitofp16_sse2\00"
@name44 = private constant [14 x i8] c"uitofp16_sse2\00"
@name45 = private constant [20 x i8] c"fptosi32_sse2 -1.75\00"
@name46 = private constant [18 x i8] c"fptosi32_sse2 0.0\00"
@name47 = private constant [19 x i8] c"fptosi32_sse2 -0.0\00"
@name48 = private constant [29 x i8] c"fptosi32_sse2 -2147483648.75\00"
@name49 = private constant [28 x i8] c"fptosi32_sse2 2147483647.75\00"
@name50 = private constant [19 x i8] c"fptoui32_sse2 1.75\00"
@name51 = private constant [20 x i8] c"fptoui32_sse2 -0.75\00"
@name52 = private constant [19 x i8] c"fptoui32_sse2 -0.0\00"
@name53 = private constant [28 x i8] c"fptoui32_sse2 4294967295.75\00"
@name54 = private constant [14 x i8] c"sitofp32_sse2\00"
@name55 = private constant [14 x i8] c"uitofp32_sse2\00"
@name56 = private constant [20 x i8] c"fptosi64_sse2 -1.75\00"
@name57 = private constant [18 x i8] c"fptosi64_sse2 0.0\00"
@name58 = private constant [19 x i8] c"fptosi64_sse2 -0.0\00"
@name59 = private constant [33 x i8] c"fptosi64_sse2 0x43DFFFFFFFFFFFFF\00"
@name60 = private constant [37 x i8] c"fptosi64_sse2 -9223372036854775808.0\00"
@name61 = private constant [19 x i8] c"fptoui64_sse2 1.75\00"
@name62 = private constant [20 x i8] c"fptoui64_sse2 -0.75\00"
@name63 = private constant [19 x i8] c"fptoui64_sse2 -0.0\00"
@name64 = private constant [33 x i8] c"fptoui64_sse2 0x43E0000000000000\00"
@name65 = private constant [33 x i8] c"fptoui64_sse2 0x43EFFFFFFFFFFFFF\00"
@name66 = private constant [14 x i8] c"sitofp64_sse2\00"
@name67 = private constant [14 x i8] c"uitofp64_sse2\00"
@name68 = private constant [16 x i8] c"roundtrip_i64 0\00"
@name69 = private constant [17 x i8] c"roundtrip_i64 -1\00"
@name70 = private constant [34 x i8] c"roundtrip_i64 9223372036854775807\00"
@name71 = private constant [35 x i8] c"roundtrip_i64 -9223372036854775808\00"
@name72 = private constant [16 x i8] c"roundtrip_u64 0\00"
@name73 = private constant [17 x i8] c"roundtrip_u64 -1\00"
@name74 = private constant [34 x i8] c"roundtrip_u64 9223372036854775807\00"
@name75 = private constant [35 x i8] c"roundtrip_u64 -9223372036854775808\00"
@mode_name = private constant [24 x i8] c"rounding mode preserved\00"
define internal void @check(i1 %ok, ptr %name) {
entry:
 br i1 %ok, label %done, label %failed
failed:
 %unused = call i32 @puts(ptr %name)
 %n = load i32, ptr @failures
 %next = add i32 %n, 1
 store i32 %next, ptr @failures
 br label %done
done:
 ret void
}
define internal void @check_mode(i32 %mode) {
 call void @llvm.set.rounding(i32 %mode)
 %v0 = call i16 @fptosi16_sse3(double -1.75)
 %ok0 = icmp eq i16 %v0, -1
 call void @check(i1 %ok0, ptr @name0)
 %v1 = call i16 @fptosi16_sse3(double 0.0)
 %ok1 = icmp eq i16 %v1, 0
 call void @check(i1 %ok1, ptr @name1)
 %v2 = call i16 @fptosi16_sse3(double -0.0)
 %ok2 = icmp eq i16 %v2, 0
 call void @check(i1 %ok2, ptr @name2)
 %v3 = call i16 @fptosi16_sse3(double -32768.75)
 %ok3 = icmp eq i16 %v3, -32768
 call void @check(i1 %ok3, ptr @name3)
 %v4 = call i16 @fptosi16_sse3(double 32767.75)
 %ok4 = icmp eq i16 %v4, 32767
 call void @check(i1 %ok4, ptr @name4)
 %v5 = call i16 @fptoui16_sse3(double 1.75)
 %ok5 = icmp eq i16 %v5, 1
 call void @check(i1 %ok5, ptr @name5)
 %v6 = call i16 @fptoui16_sse3(double -0.75)
 %ok6 = icmp eq i16 %v6, 0
 call void @check(i1 %ok6, ptr @name6)
 %v7 = call i16 @fptoui16_sse3(double -0.0)
 %ok7 = icmp eq i16 %v7, 0
 call void @check(i1 %ok7, ptr @name7)
 %v8 = call i16 @fptoui16_sse3(double 65535.75)
 %ok8 = icmp eq i16 %v8, 65535
 call void @check(i1 %ok8, ptr @name8)
 %v9 = call double @sitofp16_sse3(i16 -123)
 %ok9 = fcmp oeq double %v9, -123.0
 call void @check(i1 %ok9, ptr @name9)
 %v10 = call double @uitofp16_sse3(i16 123)
 %ok10 = fcmp oeq double %v10, 123.0
 call void @check(i1 %ok10, ptr @name10)
 %v11 = call i32 @fptosi32_sse3(double -1.75)
 %ok11 = icmp eq i32 %v11, -1
 call void @check(i1 %ok11, ptr @name11)
 %v12 = call i32 @fptosi32_sse3(double 0.0)
 %ok12 = icmp eq i32 %v12, 0
 call void @check(i1 %ok12, ptr @name12)
 %v13 = call i32 @fptosi32_sse3(double -0.0)
 %ok13 = icmp eq i32 %v13, 0
 call void @check(i1 %ok13, ptr @name13)
 %v14 = call i32 @fptosi32_sse3(double -2147483648.75)
 %ok14 = icmp eq i32 %v14, -2147483648
 call void @check(i1 %ok14, ptr @name14)
 %v15 = call i32 @fptosi32_sse3(double 2147483647.75)
 %ok15 = icmp eq i32 %v15, 2147483647
 call void @check(i1 %ok15, ptr @name15)
 %v16 = call i32 @fptoui32_sse3(double 1.75)
 %ok16 = icmp eq i32 %v16, 1
 call void @check(i1 %ok16, ptr @name16)
 %v17 = call i32 @fptoui32_sse3(double -0.75)
 %ok17 = icmp eq i32 %v17, 0
 call void @check(i1 %ok17, ptr @name17)
 %v18 = call i32 @fptoui32_sse3(double -0.0)
 %ok18 = icmp eq i32 %v18, 0
 call void @check(i1 %ok18, ptr @name18)
 %v19 = call i32 @fptoui32_sse3(double 4294967295.75)
 %ok19 = icmp eq i32 %v19, 4294967295
 call void @check(i1 %ok19, ptr @name19)
 %v20 = call double @sitofp32_sse3(i32 -123)
 %ok20 = fcmp oeq double %v20, -123.0
 call void @check(i1 %ok20, ptr @name20)
 %v21 = call double @uitofp32_sse3(i32 123)
 %ok21 = fcmp oeq double %v21, 123.0
 call void @check(i1 %ok21, ptr @name21)
 %v22 = call i64 @fptosi64_sse3(double -1.75)
 %ok22 = icmp eq i64 %v22, -1
 call void @check(i1 %ok22, ptr @name22)
 %v23 = call i64 @fptosi64_sse3(double 0.0)
 %ok23 = icmp eq i64 %v23, 0
 call void @check(i1 %ok23, ptr @name23)
 %v24 = call i64 @fptosi64_sse3(double -0.0)
 %ok24 = icmp eq i64 %v24, 0
 call void @check(i1 %ok24, ptr @name24)
 %v25 = call i64 @fptosi64_sse3(double 0x43DFFFFFFFFFFFFF)
 %ok25 = icmp eq i64 %v25, 9223372036854774784
 call void @check(i1 %ok25, ptr @name25)
 %v26 = call i64 @fptosi64_sse3(double -9223372036854775808.0)
 %ok26 = icmp eq i64 %v26, -9223372036854775808
 call void @check(i1 %ok26, ptr @name26)
 %v27 = call i64 @fptoui64_sse3(double 1.75)
 %ok27 = icmp eq i64 %v27, 1
 call void @check(i1 %ok27, ptr @name27)
 %v28 = call i64 @fptoui64_sse3(double -0.75)
 %ok28 = icmp eq i64 %v28, 0
 call void @check(i1 %ok28, ptr @name28)
 %v29 = call i64 @fptoui64_sse3(double -0.0)
 %ok29 = icmp eq i64 %v29, 0
 call void @check(i1 %ok29, ptr @name29)
 %v30 = call i64 @fptoui64_sse3(double 0x43E0000000000000)
 %ok30 = icmp eq i64 %v30, -9223372036854775808
 call void @check(i1 %ok30, ptr @name30)
 %v31 = call i64 @fptoui64_sse3(double 0x43EFFFFFFFFFFFFF)
 %ok31 = icmp eq i64 %v31, -2048
 call void @check(i1 %ok31, ptr @name31)
 %v32 = call double @sitofp64_sse3(i64 -123)
 %ok32 = fcmp oeq double %v32, -123.0
 call void @check(i1 %ok32, ptr @name32)
 %v33 = call double @uitofp64_sse3(i64 123)
 %ok33 = fcmp oeq double %v33, 123.0
 call void @check(i1 %ok33, ptr @name33)
 %v34 = call i16 @fptosi16_sse2(double -1.75)
 %ok34 = icmp eq i16 %v34, -1
 call void @check(i1 %ok34, ptr @name34)
 %v35 = call i16 @fptosi16_sse2(double 0.0)
 %ok35 = icmp eq i16 %v35, 0
 call void @check(i1 %ok35, ptr @name35)
 %v36 = call i16 @fptosi16_sse2(double -0.0)
 %ok36 = icmp eq i16 %v36, 0
 call void @check(i1 %ok36, ptr @name36)
 %v37 = call i16 @fptosi16_sse2(double -32768.75)
 %ok37 = icmp eq i16 %v37, -32768
 call void @check(i1 %ok37, ptr @name37)
 %v38 = call i16 @fptosi16_sse2(double 32767.75)
 %ok38 = icmp eq i16 %v38, 32767
 call void @check(i1 %ok38, ptr @name38)
 %v39 = call i16 @fptoui16_sse2(double 1.75)
 %ok39 = icmp eq i16 %v39, 1
 call void @check(i1 %ok39, ptr @name39)
 %v40 = call i16 @fptoui16_sse2(double -0.75)
 %ok40 = icmp eq i16 %v40, 0
 call void @check(i1 %ok40, ptr @name40)
 %v41 = call i16 @fptoui16_sse2(double -0.0)
 %ok41 = icmp eq i16 %v41, 0
 call void @check(i1 %ok41, ptr @name41)
 %v42 = call i16 @fptoui16_sse2(double 65535.75)
 %ok42 = icmp eq i16 %v42, 65535
 call void @check(i1 %ok42, ptr @name42)
 %v43 = call double @sitofp16_sse2(i16 -123)
 %ok43 = fcmp oeq double %v43, -123.0
 call void @check(i1 %ok43, ptr @name43)
 %v44 = call double @uitofp16_sse2(i16 123)
 %ok44 = fcmp oeq double %v44, 123.0
 call void @check(i1 %ok44, ptr @name44)
 %v45 = call i32 @fptosi32_sse2(double -1.75)
 %ok45 = icmp eq i32 %v45, -1
 call void @check(i1 %ok45, ptr @name45)
 %v46 = call i32 @fptosi32_sse2(double 0.0)
 %ok46 = icmp eq i32 %v46, 0
 call void @check(i1 %ok46, ptr @name46)
 %v47 = call i32 @fptosi32_sse2(double -0.0)
 %ok47 = icmp eq i32 %v47, 0
 call void @check(i1 %ok47, ptr @name47)
 %v48 = call i32 @fptosi32_sse2(double -2147483648.75)
 %ok48 = icmp eq i32 %v48, -2147483648
 call void @check(i1 %ok48, ptr @name48)
 %v49 = call i32 @fptosi32_sse2(double 2147483647.75)
 %ok49 = icmp eq i32 %v49, 2147483647
 call void @check(i1 %ok49, ptr @name49)
 %v50 = call i32 @fptoui32_sse2(double 1.75)
 %ok50 = icmp eq i32 %v50, 1
 call void @check(i1 %ok50, ptr @name50)
 %v51 = call i32 @fptoui32_sse2(double -0.75)
 %ok51 = icmp eq i32 %v51, 0
 call void @check(i1 %ok51, ptr @name51)
 %v52 = call i32 @fptoui32_sse2(double -0.0)
 %ok52 = icmp eq i32 %v52, 0
 call void @check(i1 %ok52, ptr @name52)
 %v53 = call i32 @fptoui32_sse2(double 4294967295.75)
 %ok53 = icmp eq i32 %v53, 4294967295
 call void @check(i1 %ok53, ptr @name53)
 %v54 = call double @sitofp32_sse2(i32 -123)
 %ok54 = fcmp oeq double %v54, -123.0
 call void @check(i1 %ok54, ptr @name54)
 %v55 = call double @uitofp32_sse2(i32 123)
 %ok55 = fcmp oeq double %v55, 123.0
 call void @check(i1 %ok55, ptr @name55)
 %v56 = call i64 @fptosi64_sse2(double -1.75)
 %ok56 = icmp eq i64 %v56, -1
 call void @check(i1 %ok56, ptr @name56)
 %v57 = call i64 @fptosi64_sse2(double 0.0)
 %ok57 = icmp eq i64 %v57, 0
 call void @check(i1 %ok57, ptr @name57)
 %v58 = call i64 @fptosi64_sse2(double -0.0)
 %ok58 = icmp eq i64 %v58, 0
 call void @check(i1 %ok58, ptr @name58)
 %v59 = call i64 @fptosi64_sse2(double 0x43DFFFFFFFFFFFFF)
 %ok59 = icmp eq i64 %v59, 9223372036854774784
 call void @check(i1 %ok59, ptr @name59)
 %v60 = call i64 @fptosi64_sse2(double -9223372036854775808.0)
 %ok60 = icmp eq i64 %v60, -9223372036854775808
 call void @check(i1 %ok60, ptr @name60)
 %v61 = call i64 @fptoui64_sse2(double 1.75)
 %ok61 = icmp eq i64 %v61, 1
 call void @check(i1 %ok61, ptr @name61)
 %v62 = call i64 @fptoui64_sse2(double -0.75)
 %ok62 = icmp eq i64 %v62, 0
 call void @check(i1 %ok62, ptr @name62)
 %v63 = call i64 @fptoui64_sse2(double -0.0)
 %ok63 = icmp eq i64 %v63, 0
 call void @check(i1 %ok63, ptr @name63)
 %v64 = call i64 @fptoui64_sse2(double 0x43E0000000000000)
 %ok64 = icmp eq i64 %v64, -9223372036854775808
 call void @check(i1 %ok64, ptr @name64)
 %v65 = call i64 @fptoui64_sse2(double 0x43EFFFFFFFFFFFFF)
 %ok65 = icmp eq i64 %v65, -2048
 call void @check(i1 %ok65, ptr @name65)
 %v66 = call double @sitofp64_sse2(i64 -123)
 %ok66 = fcmp oeq double %v66, -123.0
 call void @check(i1 %ok66, ptr @name66)
 %v67 = call double @uitofp64_sse2(i64 123)
 %ok67 = fcmp oeq double %v67, 123.0
 call void @check(i1 %ok67, ptr @name67)
 %v68 = call i64 @roundtrip_i64(i64 0)
 %ok68 = icmp eq i64 %v68, 0
 call void @check(i1 %ok68, ptr @name68)
 %v69 = call i64 @roundtrip_i64(i64 -1)
 %ok69 = icmp eq i64 %v69, -1
 call void @check(i1 %ok69, ptr @name69)
 %v70 = call i64 @roundtrip_i64(i64 9223372036854775807)
 %ok70 = icmp eq i64 %v70, 9223372036854775807
 call void @check(i1 %ok70, ptr @name70)
 %v71 = call i64 @roundtrip_i64(i64 -9223372036854775808)
 %ok71 = icmp eq i64 %v71, -9223372036854775808
 call void @check(i1 %ok71, ptr @name71)
 %v72 = call i64 @roundtrip_u64(i64 0)
 %ok72 = icmp eq i64 %v72, 0
 call void @check(i1 %ok72, ptr @name72)
 %v73 = call i64 @roundtrip_u64(i64 -1)
 %ok73 = icmp eq i64 %v73, -1
 call void @check(i1 %ok73, ptr @name73)
 %v74 = call i64 @roundtrip_u64(i64 9223372036854775807)
 %ok74 = icmp eq i64 %v74, 9223372036854775807
 call void @check(i1 %ok74, ptr @name74)
 %v75 = call i64 @roundtrip_u64(i64 -9223372036854775808)
 %ok75 = icmp eq i64 %v75, -9223372036854775808
 call void @check(i1 %ok75, ptr @name75)
 %after = call i32 @llvm.get.rounding()
 %same = icmp eq i32 %after, %mode
 call void @check(i1 %same, ptr @mode_name)
 ret void
}
define i32 @main() {
entry:
 %original = call i32 @llvm.get.rounding()
 br label %loop
loop:
 %i = phi i32 [0, %entry], [%next, %loop]
 call void @check_mode(i32 0)
 call void @check_mode(i32 1)
 call void @check_mode(i32 2)
 call void @check_mode(i32 3)
 %next = add i32 %i, 1
 %again = icmp ult i32 %next, 32
 br i1 %again, label %loop, label %done
done:
 call void @llvm.set.rounding(i32 %original)
 %failures = load i32, ptr @failures
 ret i32 %failures
}
