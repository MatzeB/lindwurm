target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare i32 @puts(ptr)
declare ptr @mmap(ptr, i64, i32, i32, i32, i64)
declare i32 @mprotect(ptr, i64, i32)
declare i32 @munmap(ptr, i64)
@out = internal global [16 x i32] zeroinitializer, align 32
declare void @packed_cmp_eq(ptr, ptr, ptr)
@name_eq = private constant [3 x i8] c"eq\00"
@a_eq = internal global [8 x i32] [i32 0, i32 1, i32 -1, i32 -2147483648, i32 2147483647, i32 4, i32 -4, i32 9], align 32
@b_eq = internal global [8 x i32] [i32 0, i32 2, i32 -1, i32 2147483647, i32 -2147483648, i32 -4, i32 -4, i32 3], align 32
declare void @packed_cmp_ne(ptr, ptr, ptr)
@name_ne = private constant [3 x i8] c"ne\00"
@a_ne = internal global [8 x i32] [i32 0, i32 1, i32 -1, i32 -2147483648, i32 2147483647, i32 4, i32 -4, i32 9], align 32
@b_ne = internal global [8 x i32] [i32 0, i32 2, i32 -1, i32 2147483647, i32 -2147483648, i32 -4, i32 -4, i32 3], align 32
declare void @packed_cmp_sgt(ptr, ptr, ptr)
@name_sgt = private constant [4 x i8] c"sgt\00"
@a_sgt = internal global [8 x i32] [i32 0, i32 1, i32 -1, i32 -2147483648, i32 2147483647, i32 4, i32 -4, i32 9], align 32
@b_sgt = internal global [8 x i32] [i32 0, i32 2, i32 -1, i32 2147483647, i32 -2147483648, i32 -4, i32 -4, i32 3], align 32
declare void @packed_cmp_slt(ptr, ptr, ptr)
@name_slt = private constant [4 x i8] c"slt\00"
@a_slt = internal global [8 x i32] [i32 0, i32 1, i32 -1, i32 -2147483648, i32 2147483647, i32 4, i32 -4, i32 9], align 32
@b_slt = internal global [8 x i32] [i32 0, i32 2, i32 -1, i32 2147483647, i32 -2147483648, i32 -4, i32 -4, i32 3], align 32
declare void @packed_cmp_unaligned_sse(ptr, ptr, ptr)
@name_unaligned_sse = private constant [14 x i8] c"unaligned_sse\00"
@a_unaligned_sse = internal global [8 x i32] [i32 0, i32 1, i32 -1, i32 -2147483648, i32 2147483647, i32 4, i32 -4, i32 9], align 32
@b_unaligned_sse = internal global [8 x i32] [i32 0, i32 2, i32 -1, i32 2147483647, i32 -2147483648, i32 -4, i32 -4, i32 3], align 32
declare void @packed_cmp_vex_unaligned(ptr, ptr, ptr)
@name_vex_unaligned = private constant [14 x i8] c"vex_unaligned\00"
@a_vex_unaligned = internal global [8 x i32] [i32 0, i32 1, i32 -1, i32 -2147483648, i32 2147483647, i32 4, i32 -4, i32 9], align 32
@b_vex_unaligned = internal global [8 x i32] [i32 0, i32 2, i32 -1, i32 2147483647, i32 -2147483648, i32 -4, i32 -4, i32 3], align 32
declare void @packed_cmp_wide(ptr, ptr, ptr)
@name_wide = private constant [5 x i8] c"wide\00"
@a_wide = internal global [8 x i32] [i32 0, i32 1, i32 -1, i32 -2147483648, i32 2147483647, i32 4, i32 -4, i32 9], align 32
@b_wide = internal global [8 x i32] [i32 0, i32 2, i32 -1, i32 2147483647, i32 -2147483648, i32 -4, i32 -4, i32 3], align 32
declare void @packed_cmp_narrow(ptr, ptr, ptr)
@name_narrow = private constant [7 x i8] c"narrow\00"
@a_narrow = internal global [8 x i32] [i32 0, i32 1, i32 -1, i32 -2147483648, i32 2147483647, i32 4, i32 -4, i32 9], align 32
@b_narrow = internal global [8 x i32] [i32 0, i32 2, i32 -1, i32 2147483647, i32 -2147483648, i32 -4, i32 -4, i32 3], align 32
declare void @packed_cmp_shared(ptr, ptr, ptr)
@name_shared = private constant [7 x i8] c"shared\00"
@a_shared = internal global [8 x i32] [i32 0, i32 1, i32 -1, i32 -2147483648, i32 2147483647, i32 4, i32 -4, i32 9], align 32
@b_shared = internal global [8 x i32] [i32 0, i32 2, i32 -1, i32 2147483647, i32 -2147483648, i32 -4, i32 -4, i32 3], align 32
declare void @packed_cmp_volatile(ptr, ptr, ptr)
@name_volatile = private constant [9 x i8] c"volatile\00"
@a_volatile = internal global [8 x i32] [i32 0, i32 1, i32 -1, i32 -2147483648, i32 2147483647, i32 4, i32 -4, i32 9], align 32
@b_volatile = internal global [8 x i32] [i32 0, i32 2, i32 -1, i32 2147483647, i32 -2147483648, i32 -4, i32 -4, i32 3], align 32
declare void @packed_cmp_alias(ptr, ptr, ptr)
@name_alias = private constant [6 x i8] c"alias\00"
@a_alias = internal global [8 x i32] [i32 0, i32 1, i32 -1, i32 -2147483648, i32 2147483647, i32 4, i32 -4, i32 9], align 32
@b_alias = internal global [8 x i32] [i32 0, i32 2, i32 -1, i32 2147483647, i32 -2147483648, i32 -4, i32 -4, i32 3], align 32
@guard_name = private constant [6 x i8] c"guard\00"
define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
good:
  ret i32 0
bad:
  %p = call i32 @puts(ptr %name)
  ret i32 1
}
define i32 @main() {
  call void @packed_cmp_eq(ptr @a_eq, ptr @b_eq, ptr @out)
  %p0 = getelementptr i32, ptr @out, i64 0
  %v0 = load i32, ptr %p0
  %ok0 = icmp eq i32 %v0, -1
  %bad0 = call i32 @check(i1 %ok0, ptr @name_eq)
  %sum0 = add i32 0, %bad0
  %p1 = getelementptr i32, ptr @out, i64 1
  %v1 = load i32, ptr %p1
  %ok1 = icmp eq i32 %v1, 0
  %bad1 = call i32 @check(i1 %ok1, ptr @name_eq)
  %sum1 = add i32 %sum0, %bad1
  %p2 = getelementptr i32, ptr @out, i64 2
  %v2 = load i32, ptr %p2
  %ok2 = icmp eq i32 %v2, -1
  %bad2 = call i32 @check(i1 %ok2, ptr @name_eq)
  %sum2 = add i32 %sum1, %bad2
  %p3 = getelementptr i32, ptr @out, i64 3
  %v3 = load i32, ptr %p3
  %ok3 = icmp eq i32 %v3, 0
  %bad3 = call i32 @check(i1 %ok3, ptr @name_eq)
  %sum3 = add i32 %sum2, %bad3
  call void @packed_cmp_ne(ptr @a_ne, ptr @b_ne, ptr @out)
  %p4 = getelementptr i32, ptr @out, i64 0
  %v4 = load i32, ptr %p4
  %ok4 = icmp eq i32 %v4, 0
  %bad4 = call i32 @check(i1 %ok4, ptr @name_ne)
  %sum4 = add i32 %sum3, %bad4
  %p5 = getelementptr i32, ptr @out, i64 1
  %v5 = load i32, ptr %p5
  %ok5 = icmp eq i32 %v5, -1
  %bad5 = call i32 @check(i1 %ok5, ptr @name_ne)
  %sum5 = add i32 %sum4, %bad5
  %p6 = getelementptr i32, ptr @out, i64 2
  %v6 = load i32, ptr %p6
  %ok6 = icmp eq i32 %v6, 0
  %bad6 = call i32 @check(i1 %ok6, ptr @name_ne)
  %sum6 = add i32 %sum5, %bad6
  %p7 = getelementptr i32, ptr @out, i64 3
  %v7 = load i32, ptr %p7
  %ok7 = icmp eq i32 %v7, -1
  %bad7 = call i32 @check(i1 %ok7, ptr @name_ne)
  %sum7 = add i32 %sum6, %bad7
  call void @packed_cmp_sgt(ptr @a_sgt, ptr @b_sgt, ptr @out)
  %p8 = getelementptr i32, ptr @out, i64 0
  %v8 = load i32, ptr %p8
  %ok8 = icmp eq i32 %v8, 0
  %bad8 = call i32 @check(i1 %ok8, ptr @name_sgt)
  %sum8 = add i32 %sum7, %bad8
  %p9 = getelementptr i32, ptr @out, i64 1
  %v9 = load i32, ptr %p9
  %ok9 = icmp eq i32 %v9, 0
  %bad9 = call i32 @check(i1 %ok9, ptr @name_sgt)
  %sum9 = add i32 %sum8, %bad9
  %p10 = getelementptr i32, ptr @out, i64 2
  %v10 = load i32, ptr %p10
  %ok10 = icmp eq i32 %v10, 0
  %bad10 = call i32 @check(i1 %ok10, ptr @name_sgt)
  %sum10 = add i32 %sum9, %bad10
  %p11 = getelementptr i32, ptr @out, i64 3
  %v11 = load i32, ptr %p11
  %ok11 = icmp eq i32 %v11, 0
  %bad11 = call i32 @check(i1 %ok11, ptr @name_sgt)
  %sum11 = add i32 %sum10, %bad11
  call void @packed_cmp_slt(ptr @a_slt, ptr @b_slt, ptr @out)
  %p12 = getelementptr i32, ptr @out, i64 0
  %v12 = load i32, ptr %p12
  %ok12 = icmp eq i32 %v12, 0
  %bad12 = call i32 @check(i1 %ok12, ptr @name_slt)
  %sum12 = add i32 %sum11, %bad12
  %p13 = getelementptr i32, ptr @out, i64 1
  %v13 = load i32, ptr %p13
  %ok13 = icmp eq i32 %v13, -1
  %bad13 = call i32 @check(i1 %ok13, ptr @name_slt)
  %sum13 = add i32 %sum12, %bad13
  %p14 = getelementptr i32, ptr @out, i64 2
  %v14 = load i32, ptr %p14
  %ok14 = icmp eq i32 %v14, 0
  %bad14 = call i32 @check(i1 %ok14, ptr @name_slt)
  %sum14 = add i32 %sum13, %bad14
  %p15 = getelementptr i32, ptr @out, i64 3
  %v15 = load i32, ptr %p15
  %ok15 = icmp eq i32 %v15, -1
  %bad15 = call i32 @check(i1 %ok15, ptr @name_slt)
  %sum15 = add i32 %sum14, %bad15
  call void @packed_cmp_unaligned_sse(ptr @a_unaligned_sse, ptr @b_unaligned_sse, ptr @out)
  %p16 = getelementptr i32, ptr @out, i64 0
  %v16 = load i32, ptr %p16
  %ok16 = icmp eq i32 %v16, -1
  %bad16 = call i32 @check(i1 %ok16, ptr @name_unaligned_sse)
  %sum16 = add i32 %sum15, %bad16
  %p17 = getelementptr i32, ptr @out, i64 1
  %v17 = load i32, ptr %p17
  %ok17 = icmp eq i32 %v17, 0
  %bad17 = call i32 @check(i1 %ok17, ptr @name_unaligned_sse)
  %sum17 = add i32 %sum16, %bad17
  %p18 = getelementptr i32, ptr @out, i64 2
  %v18 = load i32, ptr %p18
  %ok18 = icmp eq i32 %v18, -1
  %bad18 = call i32 @check(i1 %ok18, ptr @name_unaligned_sse)
  %sum18 = add i32 %sum17, %bad18
  %p19 = getelementptr i32, ptr @out, i64 3
  %v19 = load i32, ptr %p19
  %ok19 = icmp eq i32 %v19, 0
  %bad19 = call i32 @check(i1 %ok19, ptr @name_unaligned_sse)
  %sum19 = add i32 %sum18, %bad19
  call void @packed_cmp_vex_unaligned(ptr getelementptr (i32, ptr @a_vex_unaligned, i64 1), ptr getelementptr (i32, ptr @b_vex_unaligned, i64 1), ptr @out)
  %p20 = getelementptr i32, ptr @out, i64 0
  %v20 = load i32, ptr %p20
  %ok20 = icmp eq i32 %v20, 0
  %bad20 = call i32 @check(i1 %ok20, ptr @name_vex_unaligned)
  %sum20 = add i32 %sum19, %bad20
  %p21 = getelementptr i32, ptr @out, i64 1
  %v21 = load i32, ptr %p21
  %ok21 = icmp eq i32 %v21, -1
  %bad21 = call i32 @check(i1 %ok21, ptr @name_vex_unaligned)
  %sum21 = add i32 %sum20, %bad21
  %p22 = getelementptr i32, ptr @out, i64 2
  %v22 = load i32, ptr %p22
  %ok22 = icmp eq i32 %v22, 0
  %bad22 = call i32 @check(i1 %ok22, ptr @name_vex_unaligned)
  %sum22 = add i32 %sum21, %bad22
  %p23 = getelementptr i32, ptr @out, i64 3
  %v23 = load i32, ptr %p23
  %ok23 = icmp eq i32 %v23, 0
  %bad23 = call i32 @check(i1 %ok23, ptr @name_vex_unaligned)
  %sum23 = add i32 %sum22, %bad23
  call void @packed_cmp_wide(ptr @a_wide, ptr @b_wide, ptr @out)
  %p24 = getelementptr i32, ptr @out, i64 0
  %v24 = load i32, ptr %p24
  %ok24 = icmp eq i32 %v24, -1
  %bad24 = call i32 @check(i1 %ok24, ptr @name_wide)
  %sum24 = add i32 %sum23, %bad24
  %p25 = getelementptr i32, ptr @out, i64 1
  %v25 = load i32, ptr %p25
  %ok25 = icmp eq i32 %v25, 0
  %bad25 = call i32 @check(i1 %ok25, ptr @name_wide)
  %sum25 = add i32 %sum24, %bad25
  %p26 = getelementptr i32, ptr @out, i64 2
  %v26 = load i32, ptr %p26
  %ok26 = icmp eq i32 %v26, -1
  %bad26 = call i32 @check(i1 %ok26, ptr @name_wide)
  %sum26 = add i32 %sum25, %bad26
  %p27 = getelementptr i32, ptr @out, i64 3
  %v27 = load i32, ptr %p27
  %ok27 = icmp eq i32 %v27, 0
  %bad27 = call i32 @check(i1 %ok27, ptr @name_wide)
  %sum27 = add i32 %sum26, %bad27
  %p28 = getelementptr i32, ptr @out, i64 4
  %v28 = load i32, ptr %p28
  %ok28 = icmp eq i32 %v28, 0
  %bad28 = call i32 @check(i1 %ok28, ptr @name_wide)
  %sum28 = add i32 %sum27, %bad28
  %p29 = getelementptr i32, ptr @out, i64 5
  %v29 = load i32, ptr %p29
  %ok29 = icmp eq i32 %v29, 0
  %bad29 = call i32 @check(i1 %ok29, ptr @name_wide)
  %sum29 = add i32 %sum28, %bad29
  %p30 = getelementptr i32, ptr @out, i64 6
  %v30 = load i32, ptr %p30
  %ok30 = icmp eq i32 %v30, -1
  %bad30 = call i32 @check(i1 %ok30, ptr @name_wide)
  %sum30 = add i32 %sum29, %bad30
  %p31 = getelementptr i32, ptr @out, i64 7
  %v31 = load i32, ptr %p31
  %ok31 = icmp eq i32 %v31, 0
  %bad31 = call i32 @check(i1 %ok31, ptr @name_wide)
  %sum31 = add i32 %sum30, %bad31
  call void @packed_cmp_narrow(ptr @a_narrow, ptr @b_narrow, ptr @out)
  %p32 = getelementptr i32, ptr @out, i64 0
  %v32 = load i32, ptr %p32
  %ok32 = icmp eq i32 %v32, -1
  %bad32 = call i32 @check(i1 %ok32, ptr @name_narrow)
  %sum32 = add i32 %sum31, %bad32
  %p33 = getelementptr i32, ptr @out, i64 1
  %v33 = load i32, ptr %p33
  %ok33 = icmp eq i32 %v33, 0
  %bad33 = call i32 @check(i1 %ok33, ptr @name_narrow)
  %sum33 = add i32 %sum32, %bad33
  call void @packed_cmp_shared(ptr @a_shared, ptr @b_shared, ptr @out)
  %p34 = getelementptr i32, ptr @out, i64 0
  %v34 = load i32, ptr %p34
  %ok34 = icmp eq i32 %v34, -1
  %bad34 = call i32 @check(i1 %ok34, ptr @name_shared)
  %sum34 = add i32 %sum33, %bad34
  %p35 = getelementptr i32, ptr @out, i64 1
  %v35 = load i32, ptr %p35
  %ok35 = icmp eq i32 %v35, 0
  %bad35 = call i32 @check(i1 %ok35, ptr @name_shared)
  %sum35 = add i32 %sum34, %bad35
  %p36 = getelementptr i32, ptr @out, i64 2
  %v36 = load i32, ptr %p36
  %ok36 = icmp eq i32 %v36, -1
  %bad36 = call i32 @check(i1 %ok36, ptr @name_shared)
  %sum36 = add i32 %sum35, %bad36
  %p37 = getelementptr i32, ptr @out, i64 3
  %v37 = load i32, ptr %p37
  %ok37 = icmp eq i32 %v37, 0
  %bad37 = call i32 @check(i1 %ok37, ptr @name_shared)
  %sum37 = add i32 %sum36, %bad37
  %p38 = getelementptr i32, ptr @out, i64 4
  %v38 = load i32, ptr %p38
  %ok38 = icmp eq i32 %v38, 0
  %bad38 = call i32 @check(i1 %ok38, ptr @name_shared)
  %sum38 = add i32 %sum37, %bad38
  %p39 = getelementptr i32, ptr @out, i64 5
  %v39 = load i32, ptr %p39
  %ok39 = icmp eq i32 %v39, 1
  %bad39 = call i32 @check(i1 %ok39, ptr @name_shared)
  %sum39 = add i32 %sum38, %bad39
  %p40 = getelementptr i32, ptr @out, i64 6
  %v40 = load i32, ptr %p40
  %ok40 = icmp eq i32 %v40, -1
  %bad40 = call i32 @check(i1 %ok40, ptr @name_shared)
  %sum40 = add i32 %sum39, %bad40
  %p41 = getelementptr i32, ptr @out, i64 7
  %v41 = load i32, ptr %p41
  %ok41 = icmp eq i32 %v41, -2147483648
  %bad41 = call i32 @check(i1 %ok41, ptr @name_shared)
  %sum41 = add i32 %sum40, %bad41
  call void @packed_cmp_volatile(ptr @a_volatile, ptr @b_volatile, ptr @out)
  %p42 = getelementptr i32, ptr @out, i64 0
  %v42 = load i32, ptr %p42
  %ok42 = icmp eq i32 %v42, -1
  %bad42 = call i32 @check(i1 %ok42, ptr @name_volatile)
  %sum42 = add i32 %sum41, %bad42
  %p43 = getelementptr i32, ptr @out, i64 1
  %v43 = load i32, ptr %p43
  %ok43 = icmp eq i32 %v43, 0
  %bad43 = call i32 @check(i1 %ok43, ptr @name_volatile)
  %sum43 = add i32 %sum42, %bad43
  %p44 = getelementptr i32, ptr @out, i64 2
  %v44 = load i32, ptr %p44
  %ok44 = icmp eq i32 %v44, -1
  %bad44 = call i32 @check(i1 %ok44, ptr @name_volatile)
  %sum44 = add i32 %sum43, %bad44
  %p45 = getelementptr i32, ptr @out, i64 3
  %v45 = load i32, ptr %p45
  %ok45 = icmp eq i32 %v45, 0
  %bad45 = call i32 @check(i1 %ok45, ptr @name_volatile)
  %sum45 = add i32 %sum44, %bad45
  call void @packed_cmp_alias(ptr @a_alias, ptr @a_alias, ptr @out)
  %p46 = getelementptr i32, ptr @out, i64 0
  %v46 = load i32, ptr %p46
  %ok46 = icmp eq i32 %v46, -1
  %bad46 = call i32 @check(i1 %ok46, ptr @name_alias)
  %sum46 = add i32 %sum45, %bad46
  %p47 = getelementptr i32, ptr @out, i64 1
  %v47 = load i32, ptr %p47
  %ok47 = icmp eq i32 %v47, 0
  %bad47 = call i32 @check(i1 %ok47, ptr @name_alias)
  %sum47 = add i32 %sum46, %bad47
  %p48 = getelementptr i32, ptr @out, i64 2
  %v48 = load i32, ptr %p48
  %ok48 = icmp eq i32 %v48, 0
  %bad48 = call i32 @check(i1 %ok48, ptr @name_alias)
  %sum48 = add i32 %sum47, %bad48
  %p49 = getelementptr i32, ptr @out, i64 3
  %v49 = load i32, ptr %p49
  %ok49 = icmp eq i32 %v49, 0
  %bad49 = call i32 @check(i1 %ok49, ptr @name_alias)
  %sum49 = add i32 %sum48, %bad49
  %mem = call ptr @mmap(ptr null, i64 16384, i32 3, i32 34, i32 -1, i64 0)
  %failed = icmp eq ptr %mem, inttoptr (i64 -1 to ptr)
  br i1 %failed, label %setup_failed, label %protect
setup_failed:
  %f = call i32 @check(i1 false, ptr @guard_name)
  %failed_total = add i32 %sum49, %f
  ret i32 %failed_total
protect:
  %guard = getelementptr i8, ptr %mem, i64 4096
  %protected = call i32 @mprotect(ptr %guard, i64 4096, i32 0)
  %guard2 = getelementptr i8, ptr %mem, i64 12288
  %protected2 = call i32 @mprotect(ptr %guard2, i64 4096, i32 0)
  %protect_ok1 = icmp eq i32 %protected, 0
  %protect_ok2 = icmp eq i32 %protected2, 0
  %protect_ok = and i1 %protect_ok1, %protect_ok2
  br i1 %protect_ok, label %probe, label %setup_failed
probe:
  %edge = getelementptr i8, ptr %mem, i64 4088
  store i64 4294967296, ptr %edge, align 1
  %edge2 = getelementptr i8, ptr %mem, i64 12280
  store i64 8589934592, ptr %edge2, align 1
  call void @packed_cmp_narrow(ptr %edge, ptr %edge2, ptr @out)
  %first = load i32, ptr @out
  %gok = icmp eq i32 %first, -1
  %gbad = call i32 @check(i1 %gok, ptr @guard_name)
  %total = add i32 %sum49, %gbad
  %u = call i32 @munmap(ptr %mem, i64 16384)
  ret i32 %total
}
