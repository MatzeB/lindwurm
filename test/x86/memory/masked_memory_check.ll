; Runs the functions of masked_memory.ll against results worked out
; beforehand. Lanes a store's mask turns off must keep the sentinel the
; check stores first. A failed check prints its number, and the exit
; status counts the failures.
; Generated; each check compares one lane with a constant.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"

@src = global [8 x i32] [i32 10, i32 20, i32 30, i32 40, i32 50, i32 60, i32 70, i32 80], align 4
@out = global [8 x i32] zeroinitializer, align 4
@dst = global [8 x i32] zeroinitializer, align 4
@d = global [4 x double] [double 0x3FF8000000000000, double 0x4004000000000000, double 0x400C000000000000, double 0x4012000000000000], align 8
@keys = global [4 x double] [double 0x3FF0000000000000, double 0xBFF0000000000000, double 0x0000000000000000, double 0x401C000000000000], align 8
@outd = global [4 x double] zeroinitializer, align 8

declare i32 @printf(ptr, ...)
declare ptr @mmap(ptr, i64, i32, i32, i32, i64)
declare i32 @mprotect(ptr, i64, i32)
declare void @load_first_v8i32(ptr, i32, ptr)
declare void @store_first_v8i32(ptr, i32, ptr)
declare void @load_positive_v4f64(ptr, ptr, ptr)
declare void @store_inner_v8i32(ptr)
declare void @load_all_v4i32(ptr, ptr)

define i32 @check(i32 %number, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %p = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  %f = add i32 %failures, 1
  ret i32 %f
pass:
  ret i32 %failures
}

define i32 @main() {
  call void @load_first_v8i32(ptr @src, i32 0, ptr @out)
  %p1 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 0
  %v1 = load i32, ptr %p1
  %c1 = icmp eq i32 %v1, -1
  %f1 = call i32 @check(i32 1, i1 %c1, i32 0)
  %p2 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 1
  %v2 = load i32, ptr %p2
  %c2 = icmp eq i32 %v2, -2
  %f2 = call i32 @check(i32 2, i1 %c2, i32 %f1)
  %p3 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 2
  %v3 = load i32, ptr %p3
  %c3 = icmp eq i32 %v3, -3
  %f3 = call i32 @check(i32 3, i1 %c3, i32 %f2)
  %p4 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 3
  %v4 = load i32, ptr %p4
  %c4 = icmp eq i32 %v4, -4
  %f4 = call i32 @check(i32 4, i1 %c4, i32 %f3)
  %p5 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 4
  %v5 = load i32, ptr %p5
  %c5 = icmp eq i32 %v5, -5
  %f5 = call i32 @check(i32 5, i1 %c5, i32 %f4)
  %p6 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 5
  %v6 = load i32, ptr %p6
  %c6 = icmp eq i32 %v6, -6
  %f6 = call i32 @check(i32 6, i1 %c6, i32 %f5)
  %p7 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 6
  %v7 = load i32, ptr %p7
  %c7 = icmp eq i32 %v7, -7
  %f7 = call i32 @check(i32 7, i1 %c7, i32 %f6)
  %p8 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 7
  %v8 = load i32, ptr %p8
  %c8 = icmp eq i32 %v8, -8
  %f8 = call i32 @check(i32 8, i1 %c8, i32 %f7)
  store <8 x i32> <i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130>, ptr @dst, align 4
  call void @store_first_v8i32(ptr @dst, i32 0, ptr @src)
  %p9 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 0
  %v9 = load i32, ptr %p9
  %c9 = icmp eq i32 %v9, 23130
  %f9 = call i32 @check(i32 9, i1 %c9, i32 %f8)
  %p10 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 1
  %v10 = load i32, ptr %p10
  %c10 = icmp eq i32 %v10, 23130
  %f10 = call i32 @check(i32 10, i1 %c10, i32 %f9)
  %p11 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 2
  %v11 = load i32, ptr %p11
  %c11 = icmp eq i32 %v11, 23130
  %f11 = call i32 @check(i32 11, i1 %c11, i32 %f10)
  %p12 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 3
  %v12 = load i32, ptr %p12
  %c12 = icmp eq i32 %v12, 23130
  %f12 = call i32 @check(i32 12, i1 %c12, i32 %f11)
  %p13 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 4
  %v13 = load i32, ptr %p13
  %c13 = icmp eq i32 %v13, 23130
  %f13 = call i32 @check(i32 13, i1 %c13, i32 %f12)
  %p14 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 5
  %v14 = load i32, ptr %p14
  %c14 = icmp eq i32 %v14, 23130
  %f14 = call i32 @check(i32 14, i1 %c14, i32 %f13)
  %p15 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 6
  %v15 = load i32, ptr %p15
  %c15 = icmp eq i32 %v15, 23130
  %f15 = call i32 @check(i32 15, i1 %c15, i32 %f14)
  %p16 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 7
  %v16 = load i32, ptr %p16
  %c16 = icmp eq i32 %v16, 23130
  %f16 = call i32 @check(i32 16, i1 %c16, i32 %f15)
  call void @load_first_v8i32(ptr @src, i32 1, ptr @out)
  %p17 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 0
  %v17 = load i32, ptr %p17
  %c17 = icmp eq i32 %v17, 10
  %f17 = call i32 @check(i32 17, i1 %c17, i32 %f16)
  %p18 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 1
  %v18 = load i32, ptr %p18
  %c18 = icmp eq i32 %v18, -2
  %f18 = call i32 @check(i32 18, i1 %c18, i32 %f17)
  %p19 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 2
  %v19 = load i32, ptr %p19
  %c19 = icmp eq i32 %v19, -3
  %f19 = call i32 @check(i32 19, i1 %c19, i32 %f18)
  %p20 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 3
  %v20 = load i32, ptr %p20
  %c20 = icmp eq i32 %v20, -4
  %f20 = call i32 @check(i32 20, i1 %c20, i32 %f19)
  %p21 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 4
  %v21 = load i32, ptr %p21
  %c21 = icmp eq i32 %v21, -5
  %f21 = call i32 @check(i32 21, i1 %c21, i32 %f20)
  %p22 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 5
  %v22 = load i32, ptr %p22
  %c22 = icmp eq i32 %v22, -6
  %f22 = call i32 @check(i32 22, i1 %c22, i32 %f21)
  %p23 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 6
  %v23 = load i32, ptr %p23
  %c23 = icmp eq i32 %v23, -7
  %f23 = call i32 @check(i32 23, i1 %c23, i32 %f22)
  %p24 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 7
  %v24 = load i32, ptr %p24
  %c24 = icmp eq i32 %v24, -8
  %f24 = call i32 @check(i32 24, i1 %c24, i32 %f23)
  store <8 x i32> <i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130>, ptr @dst, align 4
  call void @store_first_v8i32(ptr @dst, i32 1, ptr @src)
  %p25 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 0
  %v25 = load i32, ptr %p25
  %c25 = icmp eq i32 %v25, 10
  %f25 = call i32 @check(i32 25, i1 %c25, i32 %f24)
  %p26 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 1
  %v26 = load i32, ptr %p26
  %c26 = icmp eq i32 %v26, 23130
  %f26 = call i32 @check(i32 26, i1 %c26, i32 %f25)
  %p27 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 2
  %v27 = load i32, ptr %p27
  %c27 = icmp eq i32 %v27, 23130
  %f27 = call i32 @check(i32 27, i1 %c27, i32 %f26)
  %p28 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 3
  %v28 = load i32, ptr %p28
  %c28 = icmp eq i32 %v28, 23130
  %f28 = call i32 @check(i32 28, i1 %c28, i32 %f27)
  %p29 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 4
  %v29 = load i32, ptr %p29
  %c29 = icmp eq i32 %v29, 23130
  %f29 = call i32 @check(i32 29, i1 %c29, i32 %f28)
  %p30 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 5
  %v30 = load i32, ptr %p30
  %c30 = icmp eq i32 %v30, 23130
  %f30 = call i32 @check(i32 30, i1 %c30, i32 %f29)
  %p31 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 6
  %v31 = load i32, ptr %p31
  %c31 = icmp eq i32 %v31, 23130
  %f31 = call i32 @check(i32 31, i1 %c31, i32 %f30)
  %p32 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 7
  %v32 = load i32, ptr %p32
  %c32 = icmp eq i32 %v32, 23130
  %f32 = call i32 @check(i32 32, i1 %c32, i32 %f31)
  call void @load_first_v8i32(ptr @src, i32 3, ptr @out)
  %p33 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 0
  %v33 = load i32, ptr %p33
  %c33 = icmp eq i32 %v33, 10
  %f33 = call i32 @check(i32 33, i1 %c33, i32 %f32)
  %p34 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 1
  %v34 = load i32, ptr %p34
  %c34 = icmp eq i32 %v34, 20
  %f34 = call i32 @check(i32 34, i1 %c34, i32 %f33)
  %p35 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 2
  %v35 = load i32, ptr %p35
  %c35 = icmp eq i32 %v35, 30
  %f35 = call i32 @check(i32 35, i1 %c35, i32 %f34)
  %p36 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 3
  %v36 = load i32, ptr %p36
  %c36 = icmp eq i32 %v36, -4
  %f36 = call i32 @check(i32 36, i1 %c36, i32 %f35)
  %p37 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 4
  %v37 = load i32, ptr %p37
  %c37 = icmp eq i32 %v37, -5
  %f37 = call i32 @check(i32 37, i1 %c37, i32 %f36)
  %p38 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 5
  %v38 = load i32, ptr %p38
  %c38 = icmp eq i32 %v38, -6
  %f38 = call i32 @check(i32 38, i1 %c38, i32 %f37)
  %p39 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 6
  %v39 = load i32, ptr %p39
  %c39 = icmp eq i32 %v39, -7
  %f39 = call i32 @check(i32 39, i1 %c39, i32 %f38)
  %p40 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 7
  %v40 = load i32, ptr %p40
  %c40 = icmp eq i32 %v40, -8
  %f40 = call i32 @check(i32 40, i1 %c40, i32 %f39)
  store <8 x i32> <i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130>, ptr @dst, align 4
  call void @store_first_v8i32(ptr @dst, i32 3, ptr @src)
  %p41 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 0
  %v41 = load i32, ptr %p41
  %c41 = icmp eq i32 %v41, 10
  %f41 = call i32 @check(i32 41, i1 %c41, i32 %f40)
  %p42 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 1
  %v42 = load i32, ptr %p42
  %c42 = icmp eq i32 %v42, 20
  %f42 = call i32 @check(i32 42, i1 %c42, i32 %f41)
  %p43 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 2
  %v43 = load i32, ptr %p43
  %c43 = icmp eq i32 %v43, 30
  %f43 = call i32 @check(i32 43, i1 %c43, i32 %f42)
  %p44 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 3
  %v44 = load i32, ptr %p44
  %c44 = icmp eq i32 %v44, 23130
  %f44 = call i32 @check(i32 44, i1 %c44, i32 %f43)
  %p45 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 4
  %v45 = load i32, ptr %p45
  %c45 = icmp eq i32 %v45, 23130
  %f45 = call i32 @check(i32 45, i1 %c45, i32 %f44)
  %p46 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 5
  %v46 = load i32, ptr %p46
  %c46 = icmp eq i32 %v46, 23130
  %f46 = call i32 @check(i32 46, i1 %c46, i32 %f45)
  %p47 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 6
  %v47 = load i32, ptr %p47
  %c47 = icmp eq i32 %v47, 23130
  %f47 = call i32 @check(i32 47, i1 %c47, i32 %f46)
  %p48 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 7
  %v48 = load i32, ptr %p48
  %c48 = icmp eq i32 %v48, 23130
  %f48 = call i32 @check(i32 48, i1 %c48, i32 %f47)
  call void @load_first_v8i32(ptr @src, i32 7, ptr @out)
  %p49 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 0
  %v49 = load i32, ptr %p49
  %c49 = icmp eq i32 %v49, 10
  %f49 = call i32 @check(i32 49, i1 %c49, i32 %f48)
  %p50 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 1
  %v50 = load i32, ptr %p50
  %c50 = icmp eq i32 %v50, 20
  %f50 = call i32 @check(i32 50, i1 %c50, i32 %f49)
  %p51 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 2
  %v51 = load i32, ptr %p51
  %c51 = icmp eq i32 %v51, 30
  %f51 = call i32 @check(i32 51, i1 %c51, i32 %f50)
  %p52 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 3
  %v52 = load i32, ptr %p52
  %c52 = icmp eq i32 %v52, 40
  %f52 = call i32 @check(i32 52, i1 %c52, i32 %f51)
  %p53 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 4
  %v53 = load i32, ptr %p53
  %c53 = icmp eq i32 %v53, 50
  %f53 = call i32 @check(i32 53, i1 %c53, i32 %f52)
  %p54 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 5
  %v54 = load i32, ptr %p54
  %c54 = icmp eq i32 %v54, 60
  %f54 = call i32 @check(i32 54, i1 %c54, i32 %f53)
  %p55 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 6
  %v55 = load i32, ptr %p55
  %c55 = icmp eq i32 %v55, 70
  %f55 = call i32 @check(i32 55, i1 %c55, i32 %f54)
  %p56 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 7
  %v56 = load i32, ptr %p56
  %c56 = icmp eq i32 %v56, -8
  %f56 = call i32 @check(i32 56, i1 %c56, i32 %f55)
  store <8 x i32> <i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130>, ptr @dst, align 4
  call void @store_first_v8i32(ptr @dst, i32 7, ptr @src)
  %p57 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 0
  %v57 = load i32, ptr %p57
  %c57 = icmp eq i32 %v57, 10
  %f57 = call i32 @check(i32 57, i1 %c57, i32 %f56)
  %p58 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 1
  %v58 = load i32, ptr %p58
  %c58 = icmp eq i32 %v58, 20
  %f58 = call i32 @check(i32 58, i1 %c58, i32 %f57)
  %p59 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 2
  %v59 = load i32, ptr %p59
  %c59 = icmp eq i32 %v59, 30
  %f59 = call i32 @check(i32 59, i1 %c59, i32 %f58)
  %p60 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 3
  %v60 = load i32, ptr %p60
  %c60 = icmp eq i32 %v60, 40
  %f60 = call i32 @check(i32 60, i1 %c60, i32 %f59)
  %p61 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 4
  %v61 = load i32, ptr %p61
  %c61 = icmp eq i32 %v61, 50
  %f61 = call i32 @check(i32 61, i1 %c61, i32 %f60)
  %p62 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 5
  %v62 = load i32, ptr %p62
  %c62 = icmp eq i32 %v62, 60
  %f62 = call i32 @check(i32 62, i1 %c62, i32 %f61)
  %p63 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 6
  %v63 = load i32, ptr %p63
  %c63 = icmp eq i32 %v63, 70
  %f63 = call i32 @check(i32 63, i1 %c63, i32 %f62)
  %p64 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 7
  %v64 = load i32, ptr %p64
  %c64 = icmp eq i32 %v64, 23130
  %f64 = call i32 @check(i32 64, i1 %c64, i32 %f63)
  call void @load_first_v8i32(ptr @src, i32 8, ptr @out)
  %p65 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 0
  %v65 = load i32, ptr %p65
  %c65 = icmp eq i32 %v65, 10
  %f65 = call i32 @check(i32 65, i1 %c65, i32 %f64)
  %p66 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 1
  %v66 = load i32, ptr %p66
  %c66 = icmp eq i32 %v66, 20
  %f66 = call i32 @check(i32 66, i1 %c66, i32 %f65)
  %p67 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 2
  %v67 = load i32, ptr %p67
  %c67 = icmp eq i32 %v67, 30
  %f67 = call i32 @check(i32 67, i1 %c67, i32 %f66)
  %p68 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 3
  %v68 = load i32, ptr %p68
  %c68 = icmp eq i32 %v68, 40
  %f68 = call i32 @check(i32 68, i1 %c68, i32 %f67)
  %p69 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 4
  %v69 = load i32, ptr %p69
  %c69 = icmp eq i32 %v69, 50
  %f69 = call i32 @check(i32 69, i1 %c69, i32 %f68)
  %p70 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 5
  %v70 = load i32, ptr %p70
  %c70 = icmp eq i32 %v70, 60
  %f70 = call i32 @check(i32 70, i1 %c70, i32 %f69)
  %p71 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 6
  %v71 = load i32, ptr %p71
  %c71 = icmp eq i32 %v71, 70
  %f71 = call i32 @check(i32 71, i1 %c71, i32 %f70)
  %p72 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 7
  %v72 = load i32, ptr %p72
  %c72 = icmp eq i32 %v72, 80
  %f72 = call i32 @check(i32 72, i1 %c72, i32 %f71)
  store <8 x i32> <i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130>, ptr @dst, align 4
  call void @store_first_v8i32(ptr @dst, i32 8, ptr @src)
  %p73 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 0
  %v73 = load i32, ptr %p73
  %c73 = icmp eq i32 %v73, 10
  %f73 = call i32 @check(i32 73, i1 %c73, i32 %f72)
  %p74 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 1
  %v74 = load i32, ptr %p74
  %c74 = icmp eq i32 %v74, 20
  %f74 = call i32 @check(i32 74, i1 %c74, i32 %f73)
  %p75 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 2
  %v75 = load i32, ptr %p75
  %c75 = icmp eq i32 %v75, 30
  %f75 = call i32 @check(i32 75, i1 %c75, i32 %f74)
  %p76 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 3
  %v76 = load i32, ptr %p76
  %c76 = icmp eq i32 %v76, 40
  %f76 = call i32 @check(i32 76, i1 %c76, i32 %f75)
  %p77 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 4
  %v77 = load i32, ptr %p77
  %c77 = icmp eq i32 %v77, 50
  %f77 = call i32 @check(i32 77, i1 %c77, i32 %f76)
  %p78 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 5
  %v78 = load i32, ptr %p78
  %c78 = icmp eq i32 %v78, 60
  %f78 = call i32 @check(i32 78, i1 %c78, i32 %f77)
  %p79 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 6
  %v79 = load i32, ptr %p79
  %c79 = icmp eq i32 %v79, 70
  %f79 = call i32 @check(i32 79, i1 %c79, i32 %f78)
  %p80 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 7
  %v80 = load i32, ptr %p80
  %c80 = icmp eq i32 %v80, 80
  %f80 = call i32 @check(i32 80, i1 %c80, i32 %f79)
  call void @load_first_v8i32(ptr @src, i32 100, ptr @out)
  %p81 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 0
  %v81 = load i32, ptr %p81
  %c81 = icmp eq i32 %v81, 10
  %f81 = call i32 @check(i32 81, i1 %c81, i32 %f80)
  %p82 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 1
  %v82 = load i32, ptr %p82
  %c82 = icmp eq i32 %v82, 20
  %f82 = call i32 @check(i32 82, i1 %c82, i32 %f81)
  %p83 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 2
  %v83 = load i32, ptr %p83
  %c83 = icmp eq i32 %v83, 30
  %f83 = call i32 @check(i32 83, i1 %c83, i32 %f82)
  %p84 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 3
  %v84 = load i32, ptr %p84
  %c84 = icmp eq i32 %v84, 40
  %f84 = call i32 @check(i32 84, i1 %c84, i32 %f83)
  %p85 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 4
  %v85 = load i32, ptr %p85
  %c85 = icmp eq i32 %v85, 50
  %f85 = call i32 @check(i32 85, i1 %c85, i32 %f84)
  %p86 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 5
  %v86 = load i32, ptr %p86
  %c86 = icmp eq i32 %v86, 60
  %f86 = call i32 @check(i32 86, i1 %c86, i32 %f85)
  %p87 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 6
  %v87 = load i32, ptr %p87
  %c87 = icmp eq i32 %v87, 70
  %f87 = call i32 @check(i32 87, i1 %c87, i32 %f86)
  %p88 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 7
  %v88 = load i32, ptr %p88
  %c88 = icmp eq i32 %v88, 80
  %f88 = call i32 @check(i32 88, i1 %c88, i32 %f87)
  store <8 x i32> <i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130>, ptr @dst, align 4
  call void @store_first_v8i32(ptr @dst, i32 100, ptr @src)
  %p89 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 0
  %v89 = load i32, ptr %p89
  %c89 = icmp eq i32 %v89, 10
  %f89 = call i32 @check(i32 89, i1 %c89, i32 %f88)
  %p90 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 1
  %v90 = load i32, ptr %p90
  %c90 = icmp eq i32 %v90, 20
  %f90 = call i32 @check(i32 90, i1 %c90, i32 %f89)
  %p91 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 2
  %v91 = load i32, ptr %p91
  %c91 = icmp eq i32 %v91, 30
  %f91 = call i32 @check(i32 91, i1 %c91, i32 %f90)
  %p92 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 3
  %v92 = load i32, ptr %p92
  %c92 = icmp eq i32 %v92, 40
  %f92 = call i32 @check(i32 92, i1 %c92, i32 %f91)
  %p93 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 4
  %v93 = load i32, ptr %p93
  %c93 = icmp eq i32 %v93, 50
  %f93 = call i32 @check(i32 93, i1 %c93, i32 %f92)
  %p94 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 5
  %v94 = load i32, ptr %p94
  %c94 = icmp eq i32 %v94, 60
  %f94 = call i32 @check(i32 94, i1 %c94, i32 %f93)
  %p95 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 6
  %v95 = load i32, ptr %p95
  %c95 = icmp eq i32 %v95, 70
  %f95 = call i32 @check(i32 95, i1 %c95, i32 %f94)
  %p96 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 7
  %v96 = load i32, ptr %p96
  %c96 = icmp eq i32 %v96, 80
  %f96 = call i32 @check(i32 96, i1 %c96, i32 %f95)
  call void @load_positive_v4f64(ptr @d, ptr @keys, ptr @outd)
  %p97 = getelementptr inbounds [4 x double], ptr @outd, i64 0, i64 0
  %v97 = load double, ptr %p97
  %c97 = fcmp oeq double %v97, 0x3FF8000000000000
  %f97 = call i32 @check(i32 97, i1 %c97, i32 %f96)
  %p98 = getelementptr inbounds [4 x double], ptr @outd, i64 0, i64 1
  %v98 = load double, ptr %p98
  %c98 = fcmp oeq double %v98, 0x0000000000000000
  %f98 = call i32 @check(i32 98, i1 %c98, i32 %f97)
  %p99 = getelementptr inbounds [4 x double], ptr @outd, i64 0, i64 2
  %v99 = load double, ptr %p99
  %c99 = fcmp oeq double %v99, 0x0000000000000000
  %f99 = call i32 @check(i32 99, i1 %c99, i32 %f98)
  %p100 = getelementptr inbounds [4 x double], ptr @outd, i64 0, i64 3
  %v100 = load double, ptr %p100
  %c100 = fcmp oeq double %v100, 0x4012000000000000
  %f100 = call i32 @check(i32 100, i1 %c100, i32 %f99)
  store <8 x i32> <i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130, i32 23130>, ptr @dst, align 4
  call void @store_inner_v8i32(ptr @dst)
  %p101 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 0
  %v101 = load i32, ptr %p101
  %c101 = icmp eq i32 %v101, 23130
  %f101 = call i32 @check(i32 101, i1 %c101, i32 %f100)
  %p102 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 1
  %v102 = load i32, ptr %p102
  %c102 = icmp eq i32 %v102, 1
  %f102 = call i32 @check(i32 102, i1 %c102, i32 %f101)
  %p103 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 2
  %v103 = load i32, ptr %p103
  %c103 = icmp eq i32 %v103, 1
  %f103 = call i32 @check(i32 103, i1 %c103, i32 %f102)
  %p104 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 3
  %v104 = load i32, ptr %p104
  %c104 = icmp eq i32 %v104, 1
  %f104 = call i32 @check(i32 104, i1 %c104, i32 %f103)
  %p105 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 4
  %v105 = load i32, ptr %p105
  %c105 = icmp eq i32 %v105, 1
  %f105 = call i32 @check(i32 105, i1 %c105, i32 %f104)
  %p106 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 5
  %v106 = load i32, ptr %p106
  %c106 = icmp eq i32 %v106, 1
  %f106 = call i32 @check(i32 106, i1 %c106, i32 %f105)
  %p107 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 6
  %v107 = load i32, ptr %p107
  %c107 = icmp eq i32 %v107, 1
  %f107 = call i32 @check(i32 107, i1 %c107, i32 %f106)
  %p108 = getelementptr inbounds [8 x i32], ptr @dst, i64 0, i64 7
  %v108 = load i32, ptr %p108
  %c108 = icmp eq i32 %v108, 23130
  %f108 = call i32 @check(i32 108, i1 %c108, i32 %f107)
  call void @load_all_v4i32(ptr @src, ptr @out)
  %p109 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 0
  %v109 = load i32, ptr %p109
  %c109 = icmp eq i32 %v109, 10
  %f109 = call i32 @check(i32 109, i1 %c109, i32 %f108)
  %p110 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 1
  %v110 = load i32, ptr %p110
  %c110 = icmp eq i32 %v110, 20
  %f110 = call i32 @check(i32 110, i1 %c110, i32 %f109)
  %p111 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 2
  %v111 = load i32, ptr %p111
  %c111 = icmp eq i32 %v111, 30
  %f111 = call i32 @check(i32 111, i1 %c111, i32 %f110)
  %p112 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 3
  %v112 = load i32, ptr %p112
  %c112 = icmp eq i32 %v112, 40
  %f112 = call i32 @check(i32 112, i1 %c112, i32 %f111)
  %pages = call ptr @mmap(ptr null, i64 8192, i32 3, i32 34, i32 -1, i64 0)
  %guard = getelementptr inbounds i8, ptr %pages, i64 4096
  %protected = call i32 @mprotect(ptr %guard, i64 4096, i32 0)
  %edge = getelementptr inbounds i8, ptr %pages, i64 4084
  store i32 7, ptr %edge, align 4
  call void @load_first_v8i32(ptr %edge, i32 3, ptr @out)
  %p113 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 0
  %v113 = load i32, ptr %p113
  %c113 = icmp eq i32 %v113, 7
  %f113 = call i32 @check(i32 113, i1 %c113, i32 %f112)
  %p114 = getelementptr inbounds [8 x i32], ptr @out, i64 0, i64 3
  %v114 = load i32, ptr %p114
  %c114 = icmp eq i32 %v114, -4
  %f114 = call i32 @check(i32 114, i1 %c114, i32 %f113)
  call void @store_first_v8i32(ptr %edge, i32 3, ptr @src)
  %v115 = load i32, ptr %edge
  %c115 = icmp eq i32 %v115, 10
  %f115 = call i32 @check(i32 115, i1 %c115, i32 %f114)
  ret i32 %f115
}
