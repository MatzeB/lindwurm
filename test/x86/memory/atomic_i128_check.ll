; Execution checker for atomic_i128.ll: each function on a few values of
; memory and operands, against results computed beforehand. A failed
; case prints the function's name; main returns the failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@cell = internal global i128 0, align 16
declare i32 @puts(ptr)

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}
declare i128 @load_unordered(ptr)
@load_unordered_name = private constant [15 x i8] c"load_unordered\00"
declare i128 @load_monotonic(ptr)
@load_monotonic_name = private constant [15 x i8] c"load_monotonic\00"
declare i128 @load_acquire(ptr)
@load_acquire_name = private constant [13 x i8] c"load_acquire\00"
declare i128 @load_seq_cst(ptr)
@load_seq_cst_name = private constant [13 x i8] c"load_seq_cst\00"
declare void @store_unordered(ptr, i128)
@store_unordered_name = private constant [16 x i8] c"store_unordered\00"
declare void @store_monotonic(ptr, i128)
@store_monotonic_name = private constant [16 x i8] c"store_monotonic\00"
declare void @store_release(ptr, i128)
@store_release_name = private constant [14 x i8] c"store_release\00"
declare void @store_seq_cst(ptr, i128)
@store_seq_cst_name = private constant [14 x i8] c"store_seq_cst\00"
declare i128 @avx_load_unordered(ptr)
@avx_load_unordered_name = private constant [19 x i8] c"avx_load_unordered\00"
declare i128 @avx_load_monotonic(ptr)
@avx_load_monotonic_name = private constant [19 x i8] c"avx_load_monotonic\00"
declare i128 @avx_load_acquire(ptr)
@avx_load_acquire_name = private constant [17 x i8] c"avx_load_acquire\00"
declare i128 @avx_load_seq_cst(ptr)
@avx_load_seq_cst_name = private constant [17 x i8] c"avx_load_seq_cst\00"
declare void @avx_store_unordered(ptr, i128)
@avx_store_unordered_name = private constant [20 x i8] c"avx_store_unordered\00"
declare void @avx_store_monotonic(ptr, i128)
@avx_store_monotonic_name = private constant [20 x i8] c"avx_store_monotonic\00"
declare void @avx_store_release(ptr, i128)
@avx_store_release_name = private constant [18 x i8] c"avx_store_release\00"
declare void @avx_store_seq_cst(ptr, i128)
@avx_store_seq_cst_name = private constant [18 x i8] c"avx_store_seq_cst\00"
declare i128 @cas_old(ptr, i128, i128)
@cas_old_name = private constant [8 x i8] c"cas_old\00"
declare i1 @cas_ok(ptr, i128, i128)
@cas_ok_name = private constant [7 x i8] c"cas_ok\00"
declare i32 @cas_weak_branch(ptr, i128, i128)
@cas_weak_branch_name = private constant [16 x i8] c"cas_weak_branch\00"
declare i128 @rmw_xchg(ptr, i128)
@rmw_xchg_name = private constant [9 x i8] c"rmw_xchg\00"
declare i128 @rmw_add(ptr, i128)
@rmw_add_name = private constant [8 x i8] c"rmw_add\00"
declare i128 @rmw_sub(ptr, i128)
@rmw_sub_name = private constant [8 x i8] c"rmw_sub\00"
declare i128 @rmw_and(ptr, i128)
@rmw_and_name = private constant [8 x i8] c"rmw_and\00"
declare i128 @rmw_or(ptr, i128)
@rmw_or_name = private constant [7 x i8] c"rmw_or\00"
declare i128 @rmw_xor(ptr, i128)
@rmw_xor_name = private constant [8 x i8] c"rmw_xor\00"
declare i128 @rmw_nand(ptr, i128)
@rmw_nand_name = private constant [9 x i8] c"rmw_nand\00"
declare i128 @rmw_max(ptr, i128)
@rmw_max_name = private constant [8 x i8] c"rmw_max\00"
declare i128 @rmw_min(ptr, i128)
@rmw_min_name = private constant [8 x i8] c"rmw_min\00"
declare i128 @rmw_umax(ptr, i128)
@rmw_umax_name = private constant [9 x i8] c"rmw_umax\00"
declare i128 @rmw_umin(ptr, i128)
@rmw_umin_name = private constant [9 x i8] c"rmw_umin\00"
declare i128 @rmw_uinc_wrap(ptr, i128)
@rmw_uinc_wrap_name = private constant [14 x i8] c"rmw_uinc_wrap\00"
declare i128 @rmw_udec_wrap(ptr, i128)
@rmw_udec_wrap_name = private constant [14 x i8] c"rmw_udec_wrap\00"
declare i128 @rmw_usub_cond(ptr, i128)
@rmw_usub_cond_name = private constant [14 x i8] c"rmw_usub_cond\00"
declare i128 @rmw_usub_sat(ptr, i128)
@rmw_usub_sat_name = private constant [13 x i8] c"rmw_usub_sat\00"

define i32 @main() {
  store i128 0, ptr @cell, align 16
  %r1 = call i128 @load_unordered(ptr @cell)
  %rok1 = icmp eq i128 %r1, 0
  %m1 = load i128, ptr @cell, align 16
  %mok1 = icmp eq i128 %m1, 0
  %ok1 = and i1 %rok1, %mok1
  call void @check(i1 %ok1, ptr @load_unordered_name)
  store i128 1, ptr @cell, align 16
  %r2 = call i128 @load_unordered(ptr @cell)
  %rok2 = icmp eq i128 %r2, 1
  %m2 = load i128, ptr @cell, align 16
  %mok2 = icmp eq i128 %m2, 1
  %ok2 = and i1 %rok2, %mok2
  call void @check(i1 %ok2, ptr @load_unordered_name)
  store i128 -1, ptr @cell, align 16
  %r3 = call i128 @load_unordered(ptr @cell)
  %rok3 = icmp eq i128 %r3, -1
  %m3 = load i128, ptr @cell, align 16
  %mok3 = icmp eq i128 %m3, -1
  %ok3 = and i1 %rok3, %mok3
  call void @check(i1 %ok3, ptr @load_unordered_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r4 = call i128 @load_unordered(ptr @cell)
  %rok4 = icmp eq i128 %r4, 18446744073709551616
  %m4 = load i128, ptr @cell, align 16
  %mok4 = icmp eq i128 %m4, 18446744073709551616
  %ok4 = and i1 %rok4, %mok4
  call void @check(i1 %ok4, ptr @load_unordered_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r5 = call i128 @load_unordered(ptr @cell)
  %rok5 = icmp eq i128 %r5, 18446744073709551615
  %m5 = load i128, ptr @cell, align 16
  %mok5 = icmp eq i128 %m5, 18446744073709551615
  %ok5 = and i1 %rok5, %mok5
  call void @check(i1 %ok5, ptr @load_unordered_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r6 = call i128 @load_unordered(ptr @cell)
  %rok6 = icmp eq i128 %r6, -170141183460469231731687303715884105728
  %m6 = load i128, ptr @cell, align 16
  %mok6 = icmp eq i128 %m6, -170141183460469231731687303715884105728
  %ok6 = and i1 %rok6, %mok6
  call void @check(i1 %ok6, ptr @load_unordered_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r7 = call i128 @load_unordered(ptr @cell)
  %rok7 = icmp eq i128 %r7, 170141183460469231731687303715884105727
  %m7 = load i128, ptr @cell, align 16
  %mok7 = icmp eq i128 %m7, 170141183460469231731687303715884105727
  %ok7 = and i1 %rok7, %mok7
  call void @check(i1 %ok7, ptr @load_unordered_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r8 = call i128 @load_unordered(ptr @cell)
  %rok8 = icmp eq i128 %r8, 1512366075204170947332355369683137040
  %m8 = load i128, ptr @cell, align 16
  %mok8 = icmp eq i128 %m8, 1512366075204170947332355369683137040
  %ok8 = and i1 %rok8, %mok8
  call void @check(i1 %ok8, ptr @load_unordered_name)
  store i128 0, ptr @cell, align 16
  %r9 = call i128 @load_monotonic(ptr @cell)
  %rok9 = icmp eq i128 %r9, 0
  %m9 = load i128, ptr @cell, align 16
  %mok9 = icmp eq i128 %m9, 0
  %ok9 = and i1 %rok9, %mok9
  call void @check(i1 %ok9, ptr @load_monotonic_name)
  store i128 1, ptr @cell, align 16
  %r10 = call i128 @load_monotonic(ptr @cell)
  %rok10 = icmp eq i128 %r10, 1
  %m10 = load i128, ptr @cell, align 16
  %mok10 = icmp eq i128 %m10, 1
  %ok10 = and i1 %rok10, %mok10
  call void @check(i1 %ok10, ptr @load_monotonic_name)
  store i128 -1, ptr @cell, align 16
  %r11 = call i128 @load_monotonic(ptr @cell)
  %rok11 = icmp eq i128 %r11, -1
  %m11 = load i128, ptr @cell, align 16
  %mok11 = icmp eq i128 %m11, -1
  %ok11 = and i1 %rok11, %mok11
  call void @check(i1 %ok11, ptr @load_monotonic_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r12 = call i128 @load_monotonic(ptr @cell)
  %rok12 = icmp eq i128 %r12, 18446744073709551616
  %m12 = load i128, ptr @cell, align 16
  %mok12 = icmp eq i128 %m12, 18446744073709551616
  %ok12 = and i1 %rok12, %mok12
  call void @check(i1 %ok12, ptr @load_monotonic_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r13 = call i128 @load_monotonic(ptr @cell)
  %rok13 = icmp eq i128 %r13, 18446744073709551615
  %m13 = load i128, ptr @cell, align 16
  %mok13 = icmp eq i128 %m13, 18446744073709551615
  %ok13 = and i1 %rok13, %mok13
  call void @check(i1 %ok13, ptr @load_monotonic_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r14 = call i128 @load_monotonic(ptr @cell)
  %rok14 = icmp eq i128 %r14, -170141183460469231731687303715884105728
  %m14 = load i128, ptr @cell, align 16
  %mok14 = icmp eq i128 %m14, -170141183460469231731687303715884105728
  %ok14 = and i1 %rok14, %mok14
  call void @check(i1 %ok14, ptr @load_monotonic_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r15 = call i128 @load_monotonic(ptr @cell)
  %rok15 = icmp eq i128 %r15, 170141183460469231731687303715884105727
  %m15 = load i128, ptr @cell, align 16
  %mok15 = icmp eq i128 %m15, 170141183460469231731687303715884105727
  %ok15 = and i1 %rok15, %mok15
  call void @check(i1 %ok15, ptr @load_monotonic_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r16 = call i128 @load_monotonic(ptr @cell)
  %rok16 = icmp eq i128 %r16, 1512366075204170947332355369683137040
  %m16 = load i128, ptr @cell, align 16
  %mok16 = icmp eq i128 %m16, 1512366075204170947332355369683137040
  %ok16 = and i1 %rok16, %mok16
  call void @check(i1 %ok16, ptr @load_monotonic_name)
  store i128 0, ptr @cell, align 16
  %r17 = call i128 @load_acquire(ptr @cell)
  %rok17 = icmp eq i128 %r17, 0
  %m17 = load i128, ptr @cell, align 16
  %mok17 = icmp eq i128 %m17, 0
  %ok17 = and i1 %rok17, %mok17
  call void @check(i1 %ok17, ptr @load_acquire_name)
  store i128 1, ptr @cell, align 16
  %r18 = call i128 @load_acquire(ptr @cell)
  %rok18 = icmp eq i128 %r18, 1
  %m18 = load i128, ptr @cell, align 16
  %mok18 = icmp eq i128 %m18, 1
  %ok18 = and i1 %rok18, %mok18
  call void @check(i1 %ok18, ptr @load_acquire_name)
  store i128 -1, ptr @cell, align 16
  %r19 = call i128 @load_acquire(ptr @cell)
  %rok19 = icmp eq i128 %r19, -1
  %m19 = load i128, ptr @cell, align 16
  %mok19 = icmp eq i128 %m19, -1
  %ok19 = and i1 %rok19, %mok19
  call void @check(i1 %ok19, ptr @load_acquire_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r20 = call i128 @load_acquire(ptr @cell)
  %rok20 = icmp eq i128 %r20, 18446744073709551616
  %m20 = load i128, ptr @cell, align 16
  %mok20 = icmp eq i128 %m20, 18446744073709551616
  %ok20 = and i1 %rok20, %mok20
  call void @check(i1 %ok20, ptr @load_acquire_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r21 = call i128 @load_acquire(ptr @cell)
  %rok21 = icmp eq i128 %r21, 18446744073709551615
  %m21 = load i128, ptr @cell, align 16
  %mok21 = icmp eq i128 %m21, 18446744073709551615
  %ok21 = and i1 %rok21, %mok21
  call void @check(i1 %ok21, ptr @load_acquire_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r22 = call i128 @load_acquire(ptr @cell)
  %rok22 = icmp eq i128 %r22, -170141183460469231731687303715884105728
  %m22 = load i128, ptr @cell, align 16
  %mok22 = icmp eq i128 %m22, -170141183460469231731687303715884105728
  %ok22 = and i1 %rok22, %mok22
  call void @check(i1 %ok22, ptr @load_acquire_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r23 = call i128 @load_acquire(ptr @cell)
  %rok23 = icmp eq i128 %r23, 170141183460469231731687303715884105727
  %m23 = load i128, ptr @cell, align 16
  %mok23 = icmp eq i128 %m23, 170141183460469231731687303715884105727
  %ok23 = and i1 %rok23, %mok23
  call void @check(i1 %ok23, ptr @load_acquire_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r24 = call i128 @load_acquire(ptr @cell)
  %rok24 = icmp eq i128 %r24, 1512366075204170947332355369683137040
  %m24 = load i128, ptr @cell, align 16
  %mok24 = icmp eq i128 %m24, 1512366075204170947332355369683137040
  %ok24 = and i1 %rok24, %mok24
  call void @check(i1 %ok24, ptr @load_acquire_name)
  store i128 0, ptr @cell, align 16
  %r25 = call i128 @load_seq_cst(ptr @cell)
  %rok25 = icmp eq i128 %r25, 0
  %m25 = load i128, ptr @cell, align 16
  %mok25 = icmp eq i128 %m25, 0
  %ok25 = and i1 %rok25, %mok25
  call void @check(i1 %ok25, ptr @load_seq_cst_name)
  store i128 1, ptr @cell, align 16
  %r26 = call i128 @load_seq_cst(ptr @cell)
  %rok26 = icmp eq i128 %r26, 1
  %m26 = load i128, ptr @cell, align 16
  %mok26 = icmp eq i128 %m26, 1
  %ok26 = and i1 %rok26, %mok26
  call void @check(i1 %ok26, ptr @load_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  %r27 = call i128 @load_seq_cst(ptr @cell)
  %rok27 = icmp eq i128 %r27, -1
  %m27 = load i128, ptr @cell, align 16
  %mok27 = icmp eq i128 %m27, -1
  %ok27 = and i1 %rok27, %mok27
  call void @check(i1 %ok27, ptr @load_seq_cst_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r28 = call i128 @load_seq_cst(ptr @cell)
  %rok28 = icmp eq i128 %r28, 18446744073709551616
  %m28 = load i128, ptr @cell, align 16
  %mok28 = icmp eq i128 %m28, 18446744073709551616
  %ok28 = and i1 %rok28, %mok28
  call void @check(i1 %ok28, ptr @load_seq_cst_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r29 = call i128 @load_seq_cst(ptr @cell)
  %rok29 = icmp eq i128 %r29, 18446744073709551615
  %m29 = load i128, ptr @cell, align 16
  %mok29 = icmp eq i128 %m29, 18446744073709551615
  %ok29 = and i1 %rok29, %mok29
  call void @check(i1 %ok29, ptr @load_seq_cst_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r30 = call i128 @load_seq_cst(ptr @cell)
  %rok30 = icmp eq i128 %r30, -170141183460469231731687303715884105728
  %m30 = load i128, ptr @cell, align 16
  %mok30 = icmp eq i128 %m30, -170141183460469231731687303715884105728
  %ok30 = and i1 %rok30, %mok30
  call void @check(i1 %ok30, ptr @load_seq_cst_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r31 = call i128 @load_seq_cst(ptr @cell)
  %rok31 = icmp eq i128 %r31, 170141183460469231731687303715884105727
  %m31 = load i128, ptr @cell, align 16
  %mok31 = icmp eq i128 %m31, 170141183460469231731687303715884105727
  %ok31 = and i1 %rok31, %mok31
  call void @check(i1 %ok31, ptr @load_seq_cst_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r32 = call i128 @load_seq_cst(ptr @cell)
  %rok32 = icmp eq i128 %r32, 1512366075204170947332355369683137040
  %m32 = load i128, ptr @cell, align 16
  %mok32 = icmp eq i128 %m32, 1512366075204170947332355369683137040
  %ok32 = and i1 %rok32, %mok32
  call void @check(i1 %ok32, ptr @load_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 0)
  %rok33 = icmp eq i1 true, true
  %m33 = load i128, ptr @cell, align 16
  %mok33 = icmp eq i128 %m33, 0
  %ok33 = and i1 %rok33, %mok33
  call void @check(i1 %ok33, ptr @store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 1)
  %rok34 = icmp eq i1 true, true
  %m34 = load i128, ptr @cell, align 16
  %mok34 = icmp eq i128 %m34, 1
  %ok34 = and i1 %rok34, %mok34
  call void @check(i1 %ok34, ptr @store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 -1)
  %rok35 = icmp eq i1 true, true
  %m35 = load i128, ptr @cell, align 16
  %mok35 = icmp eq i128 %m35, -1
  %ok35 = and i1 %rok35, %mok35
  call void @check(i1 %ok35, ptr @store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 18446744073709551616)
  %rok36 = icmp eq i1 true, true
  %m36 = load i128, ptr @cell, align 16
  %mok36 = icmp eq i128 %m36, 18446744073709551616
  %ok36 = and i1 %rok36, %mok36
  call void @check(i1 %ok36, ptr @store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 18446744073709551615)
  %rok37 = icmp eq i1 true, true
  %m37 = load i128, ptr @cell, align 16
  %mok37 = icmp eq i128 %m37, 18446744073709551615
  %ok37 = and i1 %rok37, %mok37
  call void @check(i1 %ok37, ptr @store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok38 = icmp eq i1 true, true
  %m38 = load i128, ptr @cell, align 16
  %mok38 = icmp eq i128 %m38, -170141183460469231731687303715884105728
  %ok38 = and i1 %rok38, %mok38
  call void @check(i1 %ok38, ptr @store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok39 = icmp eq i1 true, true
  %m39 = load i128, ptr @cell, align 16
  %mok39 = icmp eq i128 %m39, 170141183460469231731687303715884105727
  %ok39 = and i1 %rok39, %mok39
  call void @check(i1 %ok39, ptr @store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok40 = icmp eq i1 true, true
  %m40 = load i128, ptr @cell, align 16
  %mok40 = icmp eq i128 %m40, 1512366075204170947332355369683137040
  %ok40 = and i1 %rok40, %mok40
  call void @check(i1 %ok40, ptr @store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 0)
  %rok41 = icmp eq i1 true, true
  %m41 = load i128, ptr @cell, align 16
  %mok41 = icmp eq i128 %m41, 0
  %ok41 = and i1 %rok41, %mok41
  call void @check(i1 %ok41, ptr @store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 1)
  %rok42 = icmp eq i1 true, true
  %m42 = load i128, ptr @cell, align 16
  %mok42 = icmp eq i128 %m42, 1
  %ok42 = and i1 %rok42, %mok42
  call void @check(i1 %ok42, ptr @store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 -1)
  %rok43 = icmp eq i1 true, true
  %m43 = load i128, ptr @cell, align 16
  %mok43 = icmp eq i128 %m43, -1
  %ok43 = and i1 %rok43, %mok43
  call void @check(i1 %ok43, ptr @store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 18446744073709551616)
  %rok44 = icmp eq i1 true, true
  %m44 = load i128, ptr @cell, align 16
  %mok44 = icmp eq i128 %m44, 18446744073709551616
  %ok44 = and i1 %rok44, %mok44
  call void @check(i1 %ok44, ptr @store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 18446744073709551615)
  %rok45 = icmp eq i1 true, true
  %m45 = load i128, ptr @cell, align 16
  %mok45 = icmp eq i128 %m45, 18446744073709551615
  %ok45 = and i1 %rok45, %mok45
  call void @check(i1 %ok45, ptr @store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok46 = icmp eq i1 true, true
  %m46 = load i128, ptr @cell, align 16
  %mok46 = icmp eq i128 %m46, -170141183460469231731687303715884105728
  %ok46 = and i1 %rok46, %mok46
  call void @check(i1 %ok46, ptr @store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok47 = icmp eq i1 true, true
  %m47 = load i128, ptr @cell, align 16
  %mok47 = icmp eq i128 %m47, 170141183460469231731687303715884105727
  %ok47 = and i1 %rok47, %mok47
  call void @check(i1 %ok47, ptr @store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok48 = icmp eq i1 true, true
  %m48 = load i128, ptr @cell, align 16
  %mok48 = icmp eq i128 %m48, 1512366075204170947332355369683137040
  %ok48 = and i1 %rok48, %mok48
  call void @check(i1 %ok48, ptr @store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 0)
  %rok49 = icmp eq i1 true, true
  %m49 = load i128, ptr @cell, align 16
  %mok49 = icmp eq i128 %m49, 0
  %ok49 = and i1 %rok49, %mok49
  call void @check(i1 %ok49, ptr @store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 1)
  %rok50 = icmp eq i1 true, true
  %m50 = load i128, ptr @cell, align 16
  %mok50 = icmp eq i128 %m50, 1
  %ok50 = and i1 %rok50, %mok50
  call void @check(i1 %ok50, ptr @store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 -1)
  %rok51 = icmp eq i1 true, true
  %m51 = load i128, ptr @cell, align 16
  %mok51 = icmp eq i128 %m51, -1
  %ok51 = and i1 %rok51, %mok51
  call void @check(i1 %ok51, ptr @store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 18446744073709551616)
  %rok52 = icmp eq i1 true, true
  %m52 = load i128, ptr @cell, align 16
  %mok52 = icmp eq i128 %m52, 18446744073709551616
  %ok52 = and i1 %rok52, %mok52
  call void @check(i1 %ok52, ptr @store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 18446744073709551615)
  %rok53 = icmp eq i1 true, true
  %m53 = load i128, ptr @cell, align 16
  %mok53 = icmp eq i128 %m53, 18446744073709551615
  %ok53 = and i1 %rok53, %mok53
  call void @check(i1 %ok53, ptr @store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok54 = icmp eq i1 true, true
  %m54 = load i128, ptr @cell, align 16
  %mok54 = icmp eq i128 %m54, -170141183460469231731687303715884105728
  %ok54 = and i1 %rok54, %mok54
  call void @check(i1 %ok54, ptr @store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok55 = icmp eq i1 true, true
  %m55 = load i128, ptr @cell, align 16
  %mok55 = icmp eq i128 %m55, 170141183460469231731687303715884105727
  %ok55 = and i1 %rok55, %mok55
  call void @check(i1 %ok55, ptr @store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @store_unordered(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok56 = icmp eq i1 true, true
  %m56 = load i128, ptr @cell, align 16
  %mok56 = icmp eq i128 %m56, 1512366075204170947332355369683137040
  %ok56 = and i1 %rok56, %mok56
  call void @check(i1 %ok56, ptr @store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 0)
  %rok57 = icmp eq i1 true, true
  %m57 = load i128, ptr @cell, align 16
  %mok57 = icmp eq i128 %m57, 0
  %ok57 = and i1 %rok57, %mok57
  call void @check(i1 %ok57, ptr @store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 1)
  %rok58 = icmp eq i1 true, true
  %m58 = load i128, ptr @cell, align 16
  %mok58 = icmp eq i128 %m58, 1
  %ok58 = and i1 %rok58, %mok58
  call void @check(i1 %ok58, ptr @store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 -1)
  %rok59 = icmp eq i1 true, true
  %m59 = load i128, ptr @cell, align 16
  %mok59 = icmp eq i128 %m59, -1
  %ok59 = and i1 %rok59, %mok59
  call void @check(i1 %ok59, ptr @store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 18446744073709551616)
  %rok60 = icmp eq i1 true, true
  %m60 = load i128, ptr @cell, align 16
  %mok60 = icmp eq i128 %m60, 18446744073709551616
  %ok60 = and i1 %rok60, %mok60
  call void @check(i1 %ok60, ptr @store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 18446744073709551615)
  %rok61 = icmp eq i1 true, true
  %m61 = load i128, ptr @cell, align 16
  %mok61 = icmp eq i128 %m61, 18446744073709551615
  %ok61 = and i1 %rok61, %mok61
  call void @check(i1 %ok61, ptr @store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok62 = icmp eq i1 true, true
  %m62 = load i128, ptr @cell, align 16
  %mok62 = icmp eq i128 %m62, -170141183460469231731687303715884105728
  %ok62 = and i1 %rok62, %mok62
  call void @check(i1 %ok62, ptr @store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok63 = icmp eq i1 true, true
  %m63 = load i128, ptr @cell, align 16
  %mok63 = icmp eq i128 %m63, 170141183460469231731687303715884105727
  %ok63 = and i1 %rok63, %mok63
  call void @check(i1 %ok63, ptr @store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok64 = icmp eq i1 true, true
  %m64 = load i128, ptr @cell, align 16
  %mok64 = icmp eq i128 %m64, 1512366075204170947332355369683137040
  %ok64 = and i1 %rok64, %mok64
  call void @check(i1 %ok64, ptr @store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 0)
  %rok65 = icmp eq i1 true, true
  %m65 = load i128, ptr @cell, align 16
  %mok65 = icmp eq i128 %m65, 0
  %ok65 = and i1 %rok65, %mok65
  call void @check(i1 %ok65, ptr @store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 1)
  %rok66 = icmp eq i1 true, true
  %m66 = load i128, ptr @cell, align 16
  %mok66 = icmp eq i128 %m66, 1
  %ok66 = and i1 %rok66, %mok66
  call void @check(i1 %ok66, ptr @store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 -1)
  %rok67 = icmp eq i1 true, true
  %m67 = load i128, ptr @cell, align 16
  %mok67 = icmp eq i128 %m67, -1
  %ok67 = and i1 %rok67, %mok67
  call void @check(i1 %ok67, ptr @store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 18446744073709551616)
  %rok68 = icmp eq i1 true, true
  %m68 = load i128, ptr @cell, align 16
  %mok68 = icmp eq i128 %m68, 18446744073709551616
  %ok68 = and i1 %rok68, %mok68
  call void @check(i1 %ok68, ptr @store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 18446744073709551615)
  %rok69 = icmp eq i1 true, true
  %m69 = load i128, ptr @cell, align 16
  %mok69 = icmp eq i128 %m69, 18446744073709551615
  %ok69 = and i1 %rok69, %mok69
  call void @check(i1 %ok69, ptr @store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok70 = icmp eq i1 true, true
  %m70 = load i128, ptr @cell, align 16
  %mok70 = icmp eq i128 %m70, -170141183460469231731687303715884105728
  %ok70 = and i1 %rok70, %mok70
  call void @check(i1 %ok70, ptr @store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok71 = icmp eq i1 true, true
  %m71 = load i128, ptr @cell, align 16
  %mok71 = icmp eq i128 %m71, 170141183460469231731687303715884105727
  %ok71 = and i1 %rok71, %mok71
  call void @check(i1 %ok71, ptr @store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok72 = icmp eq i1 true, true
  %m72 = load i128, ptr @cell, align 16
  %mok72 = icmp eq i128 %m72, 1512366075204170947332355369683137040
  %ok72 = and i1 %rok72, %mok72
  call void @check(i1 %ok72, ptr @store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 0)
  %rok73 = icmp eq i1 true, true
  %m73 = load i128, ptr @cell, align 16
  %mok73 = icmp eq i128 %m73, 0
  %ok73 = and i1 %rok73, %mok73
  call void @check(i1 %ok73, ptr @store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 1)
  %rok74 = icmp eq i1 true, true
  %m74 = load i128, ptr @cell, align 16
  %mok74 = icmp eq i128 %m74, 1
  %ok74 = and i1 %rok74, %mok74
  call void @check(i1 %ok74, ptr @store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 -1)
  %rok75 = icmp eq i1 true, true
  %m75 = load i128, ptr @cell, align 16
  %mok75 = icmp eq i128 %m75, -1
  %ok75 = and i1 %rok75, %mok75
  call void @check(i1 %ok75, ptr @store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 18446744073709551616)
  %rok76 = icmp eq i1 true, true
  %m76 = load i128, ptr @cell, align 16
  %mok76 = icmp eq i128 %m76, 18446744073709551616
  %ok76 = and i1 %rok76, %mok76
  call void @check(i1 %ok76, ptr @store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 18446744073709551615)
  %rok77 = icmp eq i1 true, true
  %m77 = load i128, ptr @cell, align 16
  %mok77 = icmp eq i128 %m77, 18446744073709551615
  %ok77 = and i1 %rok77, %mok77
  call void @check(i1 %ok77, ptr @store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok78 = icmp eq i1 true, true
  %m78 = load i128, ptr @cell, align 16
  %mok78 = icmp eq i128 %m78, -170141183460469231731687303715884105728
  %ok78 = and i1 %rok78, %mok78
  call void @check(i1 %ok78, ptr @store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok79 = icmp eq i1 true, true
  %m79 = load i128, ptr @cell, align 16
  %mok79 = icmp eq i128 %m79, 170141183460469231731687303715884105727
  %ok79 = and i1 %rok79, %mok79
  call void @check(i1 %ok79, ptr @store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @store_monotonic(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok80 = icmp eq i1 true, true
  %m80 = load i128, ptr @cell, align 16
  %mok80 = icmp eq i128 %m80, 1512366075204170947332355369683137040
  %ok80 = and i1 %rok80, %mok80
  call void @check(i1 %ok80, ptr @store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 0)
  %rok81 = icmp eq i1 true, true
  %m81 = load i128, ptr @cell, align 16
  %mok81 = icmp eq i128 %m81, 0
  %ok81 = and i1 %rok81, %mok81
  call void @check(i1 %ok81, ptr @store_release_name)
  store i128 0, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 1)
  %rok82 = icmp eq i1 true, true
  %m82 = load i128, ptr @cell, align 16
  %mok82 = icmp eq i128 %m82, 1
  %ok82 = and i1 %rok82, %mok82
  call void @check(i1 %ok82, ptr @store_release_name)
  store i128 0, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 -1)
  %rok83 = icmp eq i1 true, true
  %m83 = load i128, ptr @cell, align 16
  %mok83 = icmp eq i128 %m83, -1
  %ok83 = and i1 %rok83, %mok83
  call void @check(i1 %ok83, ptr @store_release_name)
  store i128 0, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 18446744073709551616)
  %rok84 = icmp eq i1 true, true
  %m84 = load i128, ptr @cell, align 16
  %mok84 = icmp eq i128 %m84, 18446744073709551616
  %ok84 = and i1 %rok84, %mok84
  call void @check(i1 %ok84, ptr @store_release_name)
  store i128 0, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 18446744073709551615)
  %rok85 = icmp eq i1 true, true
  %m85 = load i128, ptr @cell, align 16
  %mok85 = icmp eq i128 %m85, 18446744073709551615
  %ok85 = and i1 %rok85, %mok85
  call void @check(i1 %ok85, ptr @store_release_name)
  store i128 0, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok86 = icmp eq i1 true, true
  %m86 = load i128, ptr @cell, align 16
  %mok86 = icmp eq i128 %m86, -170141183460469231731687303715884105728
  %ok86 = and i1 %rok86, %mok86
  call void @check(i1 %ok86, ptr @store_release_name)
  store i128 0, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok87 = icmp eq i1 true, true
  %m87 = load i128, ptr @cell, align 16
  %mok87 = icmp eq i128 %m87, 170141183460469231731687303715884105727
  %ok87 = and i1 %rok87, %mok87
  call void @check(i1 %ok87, ptr @store_release_name)
  store i128 0, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok88 = icmp eq i1 true, true
  %m88 = load i128, ptr @cell, align 16
  %mok88 = icmp eq i128 %m88, 1512366075204170947332355369683137040
  %ok88 = and i1 %rok88, %mok88
  call void @check(i1 %ok88, ptr @store_release_name)
  store i128 1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 0)
  %rok89 = icmp eq i1 true, true
  %m89 = load i128, ptr @cell, align 16
  %mok89 = icmp eq i128 %m89, 0
  %ok89 = and i1 %rok89, %mok89
  call void @check(i1 %ok89, ptr @store_release_name)
  store i128 1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 1)
  %rok90 = icmp eq i1 true, true
  %m90 = load i128, ptr @cell, align 16
  %mok90 = icmp eq i128 %m90, 1
  %ok90 = and i1 %rok90, %mok90
  call void @check(i1 %ok90, ptr @store_release_name)
  store i128 1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 -1)
  %rok91 = icmp eq i1 true, true
  %m91 = load i128, ptr @cell, align 16
  %mok91 = icmp eq i128 %m91, -1
  %ok91 = and i1 %rok91, %mok91
  call void @check(i1 %ok91, ptr @store_release_name)
  store i128 1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 18446744073709551616)
  %rok92 = icmp eq i1 true, true
  %m92 = load i128, ptr @cell, align 16
  %mok92 = icmp eq i128 %m92, 18446744073709551616
  %ok92 = and i1 %rok92, %mok92
  call void @check(i1 %ok92, ptr @store_release_name)
  store i128 1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 18446744073709551615)
  %rok93 = icmp eq i1 true, true
  %m93 = load i128, ptr @cell, align 16
  %mok93 = icmp eq i128 %m93, 18446744073709551615
  %ok93 = and i1 %rok93, %mok93
  call void @check(i1 %ok93, ptr @store_release_name)
  store i128 1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok94 = icmp eq i1 true, true
  %m94 = load i128, ptr @cell, align 16
  %mok94 = icmp eq i128 %m94, -170141183460469231731687303715884105728
  %ok94 = and i1 %rok94, %mok94
  call void @check(i1 %ok94, ptr @store_release_name)
  store i128 1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok95 = icmp eq i1 true, true
  %m95 = load i128, ptr @cell, align 16
  %mok95 = icmp eq i128 %m95, 170141183460469231731687303715884105727
  %ok95 = and i1 %rok95, %mok95
  call void @check(i1 %ok95, ptr @store_release_name)
  store i128 1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok96 = icmp eq i1 true, true
  %m96 = load i128, ptr @cell, align 16
  %mok96 = icmp eq i128 %m96, 1512366075204170947332355369683137040
  %ok96 = and i1 %rok96, %mok96
  call void @check(i1 %ok96, ptr @store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 0)
  %rok97 = icmp eq i1 true, true
  %m97 = load i128, ptr @cell, align 16
  %mok97 = icmp eq i128 %m97, 0
  %ok97 = and i1 %rok97, %mok97
  call void @check(i1 %ok97, ptr @store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 1)
  %rok98 = icmp eq i1 true, true
  %m98 = load i128, ptr @cell, align 16
  %mok98 = icmp eq i128 %m98, 1
  %ok98 = and i1 %rok98, %mok98
  call void @check(i1 %ok98, ptr @store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 -1)
  %rok99 = icmp eq i1 true, true
  %m99 = load i128, ptr @cell, align 16
  %mok99 = icmp eq i128 %m99, -1
  %ok99 = and i1 %rok99, %mok99
  call void @check(i1 %ok99, ptr @store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 18446744073709551616)
  %rok100 = icmp eq i1 true, true
  %m100 = load i128, ptr @cell, align 16
  %mok100 = icmp eq i128 %m100, 18446744073709551616
  %ok100 = and i1 %rok100, %mok100
  call void @check(i1 %ok100, ptr @store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 18446744073709551615)
  %rok101 = icmp eq i1 true, true
  %m101 = load i128, ptr @cell, align 16
  %mok101 = icmp eq i128 %m101, 18446744073709551615
  %ok101 = and i1 %rok101, %mok101
  call void @check(i1 %ok101, ptr @store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok102 = icmp eq i1 true, true
  %m102 = load i128, ptr @cell, align 16
  %mok102 = icmp eq i128 %m102, -170141183460469231731687303715884105728
  %ok102 = and i1 %rok102, %mok102
  call void @check(i1 %ok102, ptr @store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok103 = icmp eq i1 true, true
  %m103 = load i128, ptr @cell, align 16
  %mok103 = icmp eq i128 %m103, 170141183460469231731687303715884105727
  %ok103 = and i1 %rok103, %mok103
  call void @check(i1 %ok103, ptr @store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @store_release(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok104 = icmp eq i1 true, true
  %m104 = load i128, ptr @cell, align 16
  %mok104 = icmp eq i128 %m104, 1512366075204170947332355369683137040
  %ok104 = and i1 %rok104, %mok104
  call void @check(i1 %ok104, ptr @store_release_name)
  store i128 0, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 0)
  %rok105 = icmp eq i1 true, true
  %m105 = load i128, ptr @cell, align 16
  %mok105 = icmp eq i128 %m105, 0
  %ok105 = and i1 %rok105, %mok105
  call void @check(i1 %ok105, ptr @store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 1)
  %rok106 = icmp eq i1 true, true
  %m106 = load i128, ptr @cell, align 16
  %mok106 = icmp eq i128 %m106, 1
  %ok106 = and i1 %rok106, %mok106
  call void @check(i1 %ok106, ptr @store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 -1)
  %rok107 = icmp eq i1 true, true
  %m107 = load i128, ptr @cell, align 16
  %mok107 = icmp eq i128 %m107, -1
  %ok107 = and i1 %rok107, %mok107
  call void @check(i1 %ok107, ptr @store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 18446744073709551616)
  %rok108 = icmp eq i1 true, true
  %m108 = load i128, ptr @cell, align 16
  %mok108 = icmp eq i128 %m108, 18446744073709551616
  %ok108 = and i1 %rok108, %mok108
  call void @check(i1 %ok108, ptr @store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 18446744073709551615)
  %rok109 = icmp eq i1 true, true
  %m109 = load i128, ptr @cell, align 16
  %mok109 = icmp eq i128 %m109, 18446744073709551615
  %ok109 = and i1 %rok109, %mok109
  call void @check(i1 %ok109, ptr @store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok110 = icmp eq i1 true, true
  %m110 = load i128, ptr @cell, align 16
  %mok110 = icmp eq i128 %m110, -170141183460469231731687303715884105728
  %ok110 = and i1 %rok110, %mok110
  call void @check(i1 %ok110, ptr @store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok111 = icmp eq i1 true, true
  %m111 = load i128, ptr @cell, align 16
  %mok111 = icmp eq i128 %m111, 170141183460469231731687303715884105727
  %ok111 = and i1 %rok111, %mok111
  call void @check(i1 %ok111, ptr @store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok112 = icmp eq i1 true, true
  %m112 = load i128, ptr @cell, align 16
  %mok112 = icmp eq i128 %m112, 1512366075204170947332355369683137040
  %ok112 = and i1 %rok112, %mok112
  call void @check(i1 %ok112, ptr @store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 0)
  %rok113 = icmp eq i1 true, true
  %m113 = load i128, ptr @cell, align 16
  %mok113 = icmp eq i128 %m113, 0
  %ok113 = and i1 %rok113, %mok113
  call void @check(i1 %ok113, ptr @store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 1)
  %rok114 = icmp eq i1 true, true
  %m114 = load i128, ptr @cell, align 16
  %mok114 = icmp eq i128 %m114, 1
  %ok114 = and i1 %rok114, %mok114
  call void @check(i1 %ok114, ptr @store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 -1)
  %rok115 = icmp eq i1 true, true
  %m115 = load i128, ptr @cell, align 16
  %mok115 = icmp eq i128 %m115, -1
  %ok115 = and i1 %rok115, %mok115
  call void @check(i1 %ok115, ptr @store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 18446744073709551616)
  %rok116 = icmp eq i1 true, true
  %m116 = load i128, ptr @cell, align 16
  %mok116 = icmp eq i128 %m116, 18446744073709551616
  %ok116 = and i1 %rok116, %mok116
  call void @check(i1 %ok116, ptr @store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 18446744073709551615)
  %rok117 = icmp eq i1 true, true
  %m117 = load i128, ptr @cell, align 16
  %mok117 = icmp eq i128 %m117, 18446744073709551615
  %ok117 = and i1 %rok117, %mok117
  call void @check(i1 %ok117, ptr @store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok118 = icmp eq i1 true, true
  %m118 = load i128, ptr @cell, align 16
  %mok118 = icmp eq i128 %m118, -170141183460469231731687303715884105728
  %ok118 = and i1 %rok118, %mok118
  call void @check(i1 %ok118, ptr @store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok119 = icmp eq i1 true, true
  %m119 = load i128, ptr @cell, align 16
  %mok119 = icmp eq i128 %m119, 170141183460469231731687303715884105727
  %ok119 = and i1 %rok119, %mok119
  call void @check(i1 %ok119, ptr @store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok120 = icmp eq i1 true, true
  %m120 = load i128, ptr @cell, align 16
  %mok120 = icmp eq i128 %m120, 1512366075204170947332355369683137040
  %ok120 = and i1 %rok120, %mok120
  call void @check(i1 %ok120, ptr @store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 0)
  %rok121 = icmp eq i1 true, true
  %m121 = load i128, ptr @cell, align 16
  %mok121 = icmp eq i128 %m121, 0
  %ok121 = and i1 %rok121, %mok121
  call void @check(i1 %ok121, ptr @store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 1)
  %rok122 = icmp eq i1 true, true
  %m122 = load i128, ptr @cell, align 16
  %mok122 = icmp eq i128 %m122, 1
  %ok122 = and i1 %rok122, %mok122
  call void @check(i1 %ok122, ptr @store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 -1)
  %rok123 = icmp eq i1 true, true
  %m123 = load i128, ptr @cell, align 16
  %mok123 = icmp eq i128 %m123, -1
  %ok123 = and i1 %rok123, %mok123
  call void @check(i1 %ok123, ptr @store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 18446744073709551616)
  %rok124 = icmp eq i1 true, true
  %m124 = load i128, ptr @cell, align 16
  %mok124 = icmp eq i128 %m124, 18446744073709551616
  %ok124 = and i1 %rok124, %mok124
  call void @check(i1 %ok124, ptr @store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 18446744073709551615)
  %rok125 = icmp eq i1 true, true
  %m125 = load i128, ptr @cell, align 16
  %mok125 = icmp eq i128 %m125, 18446744073709551615
  %ok125 = and i1 %rok125, %mok125
  call void @check(i1 %ok125, ptr @store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok126 = icmp eq i1 true, true
  %m126 = load i128, ptr @cell, align 16
  %mok126 = icmp eq i128 %m126, -170141183460469231731687303715884105728
  %ok126 = and i1 %rok126, %mok126
  call void @check(i1 %ok126, ptr @store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok127 = icmp eq i1 true, true
  %m127 = load i128, ptr @cell, align 16
  %mok127 = icmp eq i128 %m127, 170141183460469231731687303715884105727
  %ok127 = and i1 %rok127, %mok127
  call void @check(i1 %ok127, ptr @store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @store_seq_cst(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok128 = icmp eq i1 true, true
  %m128 = load i128, ptr @cell, align 16
  %mok128 = icmp eq i128 %m128, 1512366075204170947332355369683137040
  %ok128 = and i1 %rok128, %mok128
  call void @check(i1 %ok128, ptr @store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  %r129 = call i128 @avx_load_unordered(ptr @cell)
  %rok129 = icmp eq i128 %r129, 0
  %m129 = load i128, ptr @cell, align 16
  %mok129 = icmp eq i128 %m129, 0
  %ok129 = and i1 %rok129, %mok129
  call void @check(i1 %ok129, ptr @avx_load_unordered_name)
  store i128 1, ptr @cell, align 16
  %r130 = call i128 @avx_load_unordered(ptr @cell)
  %rok130 = icmp eq i128 %r130, 1
  %m130 = load i128, ptr @cell, align 16
  %mok130 = icmp eq i128 %m130, 1
  %ok130 = and i1 %rok130, %mok130
  call void @check(i1 %ok130, ptr @avx_load_unordered_name)
  store i128 -1, ptr @cell, align 16
  %r131 = call i128 @avx_load_unordered(ptr @cell)
  %rok131 = icmp eq i128 %r131, -1
  %m131 = load i128, ptr @cell, align 16
  %mok131 = icmp eq i128 %m131, -1
  %ok131 = and i1 %rok131, %mok131
  call void @check(i1 %ok131, ptr @avx_load_unordered_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r132 = call i128 @avx_load_unordered(ptr @cell)
  %rok132 = icmp eq i128 %r132, 18446744073709551616
  %m132 = load i128, ptr @cell, align 16
  %mok132 = icmp eq i128 %m132, 18446744073709551616
  %ok132 = and i1 %rok132, %mok132
  call void @check(i1 %ok132, ptr @avx_load_unordered_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r133 = call i128 @avx_load_unordered(ptr @cell)
  %rok133 = icmp eq i128 %r133, 18446744073709551615
  %m133 = load i128, ptr @cell, align 16
  %mok133 = icmp eq i128 %m133, 18446744073709551615
  %ok133 = and i1 %rok133, %mok133
  call void @check(i1 %ok133, ptr @avx_load_unordered_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r134 = call i128 @avx_load_unordered(ptr @cell)
  %rok134 = icmp eq i128 %r134, -170141183460469231731687303715884105728
  %m134 = load i128, ptr @cell, align 16
  %mok134 = icmp eq i128 %m134, -170141183460469231731687303715884105728
  %ok134 = and i1 %rok134, %mok134
  call void @check(i1 %ok134, ptr @avx_load_unordered_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r135 = call i128 @avx_load_unordered(ptr @cell)
  %rok135 = icmp eq i128 %r135, 170141183460469231731687303715884105727
  %m135 = load i128, ptr @cell, align 16
  %mok135 = icmp eq i128 %m135, 170141183460469231731687303715884105727
  %ok135 = and i1 %rok135, %mok135
  call void @check(i1 %ok135, ptr @avx_load_unordered_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r136 = call i128 @avx_load_unordered(ptr @cell)
  %rok136 = icmp eq i128 %r136, 1512366075204170947332355369683137040
  %m136 = load i128, ptr @cell, align 16
  %mok136 = icmp eq i128 %m136, 1512366075204170947332355369683137040
  %ok136 = and i1 %rok136, %mok136
  call void @check(i1 %ok136, ptr @avx_load_unordered_name)
  store i128 0, ptr @cell, align 16
  %r137 = call i128 @avx_load_monotonic(ptr @cell)
  %rok137 = icmp eq i128 %r137, 0
  %m137 = load i128, ptr @cell, align 16
  %mok137 = icmp eq i128 %m137, 0
  %ok137 = and i1 %rok137, %mok137
  call void @check(i1 %ok137, ptr @avx_load_monotonic_name)
  store i128 1, ptr @cell, align 16
  %r138 = call i128 @avx_load_monotonic(ptr @cell)
  %rok138 = icmp eq i128 %r138, 1
  %m138 = load i128, ptr @cell, align 16
  %mok138 = icmp eq i128 %m138, 1
  %ok138 = and i1 %rok138, %mok138
  call void @check(i1 %ok138, ptr @avx_load_monotonic_name)
  store i128 -1, ptr @cell, align 16
  %r139 = call i128 @avx_load_monotonic(ptr @cell)
  %rok139 = icmp eq i128 %r139, -1
  %m139 = load i128, ptr @cell, align 16
  %mok139 = icmp eq i128 %m139, -1
  %ok139 = and i1 %rok139, %mok139
  call void @check(i1 %ok139, ptr @avx_load_monotonic_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r140 = call i128 @avx_load_monotonic(ptr @cell)
  %rok140 = icmp eq i128 %r140, 18446744073709551616
  %m140 = load i128, ptr @cell, align 16
  %mok140 = icmp eq i128 %m140, 18446744073709551616
  %ok140 = and i1 %rok140, %mok140
  call void @check(i1 %ok140, ptr @avx_load_monotonic_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r141 = call i128 @avx_load_monotonic(ptr @cell)
  %rok141 = icmp eq i128 %r141, 18446744073709551615
  %m141 = load i128, ptr @cell, align 16
  %mok141 = icmp eq i128 %m141, 18446744073709551615
  %ok141 = and i1 %rok141, %mok141
  call void @check(i1 %ok141, ptr @avx_load_monotonic_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r142 = call i128 @avx_load_monotonic(ptr @cell)
  %rok142 = icmp eq i128 %r142, -170141183460469231731687303715884105728
  %m142 = load i128, ptr @cell, align 16
  %mok142 = icmp eq i128 %m142, -170141183460469231731687303715884105728
  %ok142 = and i1 %rok142, %mok142
  call void @check(i1 %ok142, ptr @avx_load_monotonic_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r143 = call i128 @avx_load_monotonic(ptr @cell)
  %rok143 = icmp eq i128 %r143, 170141183460469231731687303715884105727
  %m143 = load i128, ptr @cell, align 16
  %mok143 = icmp eq i128 %m143, 170141183460469231731687303715884105727
  %ok143 = and i1 %rok143, %mok143
  call void @check(i1 %ok143, ptr @avx_load_monotonic_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r144 = call i128 @avx_load_monotonic(ptr @cell)
  %rok144 = icmp eq i128 %r144, 1512366075204170947332355369683137040
  %m144 = load i128, ptr @cell, align 16
  %mok144 = icmp eq i128 %m144, 1512366075204170947332355369683137040
  %ok144 = and i1 %rok144, %mok144
  call void @check(i1 %ok144, ptr @avx_load_monotonic_name)
  store i128 0, ptr @cell, align 16
  %r145 = call i128 @avx_load_acquire(ptr @cell)
  %rok145 = icmp eq i128 %r145, 0
  %m145 = load i128, ptr @cell, align 16
  %mok145 = icmp eq i128 %m145, 0
  %ok145 = and i1 %rok145, %mok145
  call void @check(i1 %ok145, ptr @avx_load_acquire_name)
  store i128 1, ptr @cell, align 16
  %r146 = call i128 @avx_load_acquire(ptr @cell)
  %rok146 = icmp eq i128 %r146, 1
  %m146 = load i128, ptr @cell, align 16
  %mok146 = icmp eq i128 %m146, 1
  %ok146 = and i1 %rok146, %mok146
  call void @check(i1 %ok146, ptr @avx_load_acquire_name)
  store i128 -1, ptr @cell, align 16
  %r147 = call i128 @avx_load_acquire(ptr @cell)
  %rok147 = icmp eq i128 %r147, -1
  %m147 = load i128, ptr @cell, align 16
  %mok147 = icmp eq i128 %m147, -1
  %ok147 = and i1 %rok147, %mok147
  call void @check(i1 %ok147, ptr @avx_load_acquire_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r148 = call i128 @avx_load_acquire(ptr @cell)
  %rok148 = icmp eq i128 %r148, 18446744073709551616
  %m148 = load i128, ptr @cell, align 16
  %mok148 = icmp eq i128 %m148, 18446744073709551616
  %ok148 = and i1 %rok148, %mok148
  call void @check(i1 %ok148, ptr @avx_load_acquire_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r149 = call i128 @avx_load_acquire(ptr @cell)
  %rok149 = icmp eq i128 %r149, 18446744073709551615
  %m149 = load i128, ptr @cell, align 16
  %mok149 = icmp eq i128 %m149, 18446744073709551615
  %ok149 = and i1 %rok149, %mok149
  call void @check(i1 %ok149, ptr @avx_load_acquire_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r150 = call i128 @avx_load_acquire(ptr @cell)
  %rok150 = icmp eq i128 %r150, -170141183460469231731687303715884105728
  %m150 = load i128, ptr @cell, align 16
  %mok150 = icmp eq i128 %m150, -170141183460469231731687303715884105728
  %ok150 = and i1 %rok150, %mok150
  call void @check(i1 %ok150, ptr @avx_load_acquire_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r151 = call i128 @avx_load_acquire(ptr @cell)
  %rok151 = icmp eq i128 %r151, 170141183460469231731687303715884105727
  %m151 = load i128, ptr @cell, align 16
  %mok151 = icmp eq i128 %m151, 170141183460469231731687303715884105727
  %ok151 = and i1 %rok151, %mok151
  call void @check(i1 %ok151, ptr @avx_load_acquire_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r152 = call i128 @avx_load_acquire(ptr @cell)
  %rok152 = icmp eq i128 %r152, 1512366075204170947332355369683137040
  %m152 = load i128, ptr @cell, align 16
  %mok152 = icmp eq i128 %m152, 1512366075204170947332355369683137040
  %ok152 = and i1 %rok152, %mok152
  call void @check(i1 %ok152, ptr @avx_load_acquire_name)
  store i128 0, ptr @cell, align 16
  %r153 = call i128 @avx_load_seq_cst(ptr @cell)
  %rok153 = icmp eq i128 %r153, 0
  %m153 = load i128, ptr @cell, align 16
  %mok153 = icmp eq i128 %m153, 0
  %ok153 = and i1 %rok153, %mok153
  call void @check(i1 %ok153, ptr @avx_load_seq_cst_name)
  store i128 1, ptr @cell, align 16
  %r154 = call i128 @avx_load_seq_cst(ptr @cell)
  %rok154 = icmp eq i128 %r154, 1
  %m154 = load i128, ptr @cell, align 16
  %mok154 = icmp eq i128 %m154, 1
  %ok154 = and i1 %rok154, %mok154
  call void @check(i1 %ok154, ptr @avx_load_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  %r155 = call i128 @avx_load_seq_cst(ptr @cell)
  %rok155 = icmp eq i128 %r155, -1
  %m155 = load i128, ptr @cell, align 16
  %mok155 = icmp eq i128 %m155, -1
  %ok155 = and i1 %rok155, %mok155
  call void @check(i1 %ok155, ptr @avx_load_seq_cst_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r156 = call i128 @avx_load_seq_cst(ptr @cell)
  %rok156 = icmp eq i128 %r156, 18446744073709551616
  %m156 = load i128, ptr @cell, align 16
  %mok156 = icmp eq i128 %m156, 18446744073709551616
  %ok156 = and i1 %rok156, %mok156
  call void @check(i1 %ok156, ptr @avx_load_seq_cst_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r157 = call i128 @avx_load_seq_cst(ptr @cell)
  %rok157 = icmp eq i128 %r157, 18446744073709551615
  %m157 = load i128, ptr @cell, align 16
  %mok157 = icmp eq i128 %m157, 18446744073709551615
  %ok157 = and i1 %rok157, %mok157
  call void @check(i1 %ok157, ptr @avx_load_seq_cst_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r158 = call i128 @avx_load_seq_cst(ptr @cell)
  %rok158 = icmp eq i128 %r158, -170141183460469231731687303715884105728
  %m158 = load i128, ptr @cell, align 16
  %mok158 = icmp eq i128 %m158, -170141183460469231731687303715884105728
  %ok158 = and i1 %rok158, %mok158
  call void @check(i1 %ok158, ptr @avx_load_seq_cst_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r159 = call i128 @avx_load_seq_cst(ptr @cell)
  %rok159 = icmp eq i128 %r159, 170141183460469231731687303715884105727
  %m159 = load i128, ptr @cell, align 16
  %mok159 = icmp eq i128 %m159, 170141183460469231731687303715884105727
  %ok159 = and i1 %rok159, %mok159
  call void @check(i1 %ok159, ptr @avx_load_seq_cst_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r160 = call i128 @avx_load_seq_cst(ptr @cell)
  %rok160 = icmp eq i128 %r160, 1512366075204170947332355369683137040
  %m160 = load i128, ptr @cell, align 16
  %mok160 = icmp eq i128 %m160, 1512366075204170947332355369683137040
  %ok160 = and i1 %rok160, %mok160
  call void @check(i1 %ok160, ptr @avx_load_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 0)
  %rok161 = icmp eq i1 true, true
  %m161 = load i128, ptr @cell, align 16
  %mok161 = icmp eq i128 %m161, 0
  %ok161 = and i1 %rok161, %mok161
  call void @check(i1 %ok161, ptr @avx_store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 1)
  %rok162 = icmp eq i1 true, true
  %m162 = load i128, ptr @cell, align 16
  %mok162 = icmp eq i128 %m162, 1
  %ok162 = and i1 %rok162, %mok162
  call void @check(i1 %ok162, ptr @avx_store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 -1)
  %rok163 = icmp eq i1 true, true
  %m163 = load i128, ptr @cell, align 16
  %mok163 = icmp eq i128 %m163, -1
  %ok163 = and i1 %rok163, %mok163
  call void @check(i1 %ok163, ptr @avx_store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 18446744073709551616)
  %rok164 = icmp eq i1 true, true
  %m164 = load i128, ptr @cell, align 16
  %mok164 = icmp eq i128 %m164, 18446744073709551616
  %ok164 = and i1 %rok164, %mok164
  call void @check(i1 %ok164, ptr @avx_store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 18446744073709551615)
  %rok165 = icmp eq i1 true, true
  %m165 = load i128, ptr @cell, align 16
  %mok165 = icmp eq i128 %m165, 18446744073709551615
  %ok165 = and i1 %rok165, %mok165
  call void @check(i1 %ok165, ptr @avx_store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok166 = icmp eq i1 true, true
  %m166 = load i128, ptr @cell, align 16
  %mok166 = icmp eq i128 %m166, -170141183460469231731687303715884105728
  %ok166 = and i1 %rok166, %mok166
  call void @check(i1 %ok166, ptr @avx_store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok167 = icmp eq i1 true, true
  %m167 = load i128, ptr @cell, align 16
  %mok167 = icmp eq i128 %m167, 170141183460469231731687303715884105727
  %ok167 = and i1 %rok167, %mok167
  call void @check(i1 %ok167, ptr @avx_store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok168 = icmp eq i1 true, true
  %m168 = load i128, ptr @cell, align 16
  %mok168 = icmp eq i128 %m168, 1512366075204170947332355369683137040
  %ok168 = and i1 %rok168, %mok168
  call void @check(i1 %ok168, ptr @avx_store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 0)
  %rok169 = icmp eq i1 true, true
  %m169 = load i128, ptr @cell, align 16
  %mok169 = icmp eq i128 %m169, 0
  %ok169 = and i1 %rok169, %mok169
  call void @check(i1 %ok169, ptr @avx_store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 1)
  %rok170 = icmp eq i1 true, true
  %m170 = load i128, ptr @cell, align 16
  %mok170 = icmp eq i128 %m170, 1
  %ok170 = and i1 %rok170, %mok170
  call void @check(i1 %ok170, ptr @avx_store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 -1)
  %rok171 = icmp eq i1 true, true
  %m171 = load i128, ptr @cell, align 16
  %mok171 = icmp eq i128 %m171, -1
  %ok171 = and i1 %rok171, %mok171
  call void @check(i1 %ok171, ptr @avx_store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 18446744073709551616)
  %rok172 = icmp eq i1 true, true
  %m172 = load i128, ptr @cell, align 16
  %mok172 = icmp eq i128 %m172, 18446744073709551616
  %ok172 = and i1 %rok172, %mok172
  call void @check(i1 %ok172, ptr @avx_store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 18446744073709551615)
  %rok173 = icmp eq i1 true, true
  %m173 = load i128, ptr @cell, align 16
  %mok173 = icmp eq i128 %m173, 18446744073709551615
  %ok173 = and i1 %rok173, %mok173
  call void @check(i1 %ok173, ptr @avx_store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok174 = icmp eq i1 true, true
  %m174 = load i128, ptr @cell, align 16
  %mok174 = icmp eq i128 %m174, -170141183460469231731687303715884105728
  %ok174 = and i1 %rok174, %mok174
  call void @check(i1 %ok174, ptr @avx_store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok175 = icmp eq i1 true, true
  %m175 = load i128, ptr @cell, align 16
  %mok175 = icmp eq i128 %m175, 170141183460469231731687303715884105727
  %ok175 = and i1 %rok175, %mok175
  call void @check(i1 %ok175, ptr @avx_store_unordered_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok176 = icmp eq i1 true, true
  %m176 = load i128, ptr @cell, align 16
  %mok176 = icmp eq i128 %m176, 1512366075204170947332355369683137040
  %ok176 = and i1 %rok176, %mok176
  call void @check(i1 %ok176, ptr @avx_store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 0)
  %rok177 = icmp eq i1 true, true
  %m177 = load i128, ptr @cell, align 16
  %mok177 = icmp eq i128 %m177, 0
  %ok177 = and i1 %rok177, %mok177
  call void @check(i1 %ok177, ptr @avx_store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 1)
  %rok178 = icmp eq i1 true, true
  %m178 = load i128, ptr @cell, align 16
  %mok178 = icmp eq i128 %m178, 1
  %ok178 = and i1 %rok178, %mok178
  call void @check(i1 %ok178, ptr @avx_store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 -1)
  %rok179 = icmp eq i1 true, true
  %m179 = load i128, ptr @cell, align 16
  %mok179 = icmp eq i128 %m179, -1
  %ok179 = and i1 %rok179, %mok179
  call void @check(i1 %ok179, ptr @avx_store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 18446744073709551616)
  %rok180 = icmp eq i1 true, true
  %m180 = load i128, ptr @cell, align 16
  %mok180 = icmp eq i128 %m180, 18446744073709551616
  %ok180 = and i1 %rok180, %mok180
  call void @check(i1 %ok180, ptr @avx_store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 18446744073709551615)
  %rok181 = icmp eq i1 true, true
  %m181 = load i128, ptr @cell, align 16
  %mok181 = icmp eq i128 %m181, 18446744073709551615
  %ok181 = and i1 %rok181, %mok181
  call void @check(i1 %ok181, ptr @avx_store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok182 = icmp eq i1 true, true
  %m182 = load i128, ptr @cell, align 16
  %mok182 = icmp eq i128 %m182, -170141183460469231731687303715884105728
  %ok182 = and i1 %rok182, %mok182
  call void @check(i1 %ok182, ptr @avx_store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok183 = icmp eq i1 true, true
  %m183 = load i128, ptr @cell, align 16
  %mok183 = icmp eq i128 %m183, 170141183460469231731687303715884105727
  %ok183 = and i1 %rok183, %mok183
  call void @check(i1 %ok183, ptr @avx_store_unordered_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_unordered(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok184 = icmp eq i1 true, true
  %m184 = load i128, ptr @cell, align 16
  %mok184 = icmp eq i128 %m184, 1512366075204170947332355369683137040
  %ok184 = and i1 %rok184, %mok184
  call void @check(i1 %ok184, ptr @avx_store_unordered_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 0)
  %rok185 = icmp eq i1 true, true
  %m185 = load i128, ptr @cell, align 16
  %mok185 = icmp eq i128 %m185, 0
  %ok185 = and i1 %rok185, %mok185
  call void @check(i1 %ok185, ptr @avx_store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 1)
  %rok186 = icmp eq i1 true, true
  %m186 = load i128, ptr @cell, align 16
  %mok186 = icmp eq i128 %m186, 1
  %ok186 = and i1 %rok186, %mok186
  call void @check(i1 %ok186, ptr @avx_store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 -1)
  %rok187 = icmp eq i1 true, true
  %m187 = load i128, ptr @cell, align 16
  %mok187 = icmp eq i128 %m187, -1
  %ok187 = and i1 %rok187, %mok187
  call void @check(i1 %ok187, ptr @avx_store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 18446744073709551616)
  %rok188 = icmp eq i1 true, true
  %m188 = load i128, ptr @cell, align 16
  %mok188 = icmp eq i128 %m188, 18446744073709551616
  %ok188 = and i1 %rok188, %mok188
  call void @check(i1 %ok188, ptr @avx_store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 18446744073709551615)
  %rok189 = icmp eq i1 true, true
  %m189 = load i128, ptr @cell, align 16
  %mok189 = icmp eq i128 %m189, 18446744073709551615
  %ok189 = and i1 %rok189, %mok189
  call void @check(i1 %ok189, ptr @avx_store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok190 = icmp eq i1 true, true
  %m190 = load i128, ptr @cell, align 16
  %mok190 = icmp eq i128 %m190, -170141183460469231731687303715884105728
  %ok190 = and i1 %rok190, %mok190
  call void @check(i1 %ok190, ptr @avx_store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok191 = icmp eq i1 true, true
  %m191 = load i128, ptr @cell, align 16
  %mok191 = icmp eq i128 %m191, 170141183460469231731687303715884105727
  %ok191 = and i1 %rok191, %mok191
  call void @check(i1 %ok191, ptr @avx_store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok192 = icmp eq i1 true, true
  %m192 = load i128, ptr @cell, align 16
  %mok192 = icmp eq i128 %m192, 1512366075204170947332355369683137040
  %ok192 = and i1 %rok192, %mok192
  call void @check(i1 %ok192, ptr @avx_store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 0)
  %rok193 = icmp eq i1 true, true
  %m193 = load i128, ptr @cell, align 16
  %mok193 = icmp eq i128 %m193, 0
  %ok193 = and i1 %rok193, %mok193
  call void @check(i1 %ok193, ptr @avx_store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 1)
  %rok194 = icmp eq i1 true, true
  %m194 = load i128, ptr @cell, align 16
  %mok194 = icmp eq i128 %m194, 1
  %ok194 = and i1 %rok194, %mok194
  call void @check(i1 %ok194, ptr @avx_store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 -1)
  %rok195 = icmp eq i1 true, true
  %m195 = load i128, ptr @cell, align 16
  %mok195 = icmp eq i128 %m195, -1
  %ok195 = and i1 %rok195, %mok195
  call void @check(i1 %ok195, ptr @avx_store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 18446744073709551616)
  %rok196 = icmp eq i1 true, true
  %m196 = load i128, ptr @cell, align 16
  %mok196 = icmp eq i128 %m196, 18446744073709551616
  %ok196 = and i1 %rok196, %mok196
  call void @check(i1 %ok196, ptr @avx_store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 18446744073709551615)
  %rok197 = icmp eq i1 true, true
  %m197 = load i128, ptr @cell, align 16
  %mok197 = icmp eq i128 %m197, 18446744073709551615
  %ok197 = and i1 %rok197, %mok197
  call void @check(i1 %ok197, ptr @avx_store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok198 = icmp eq i1 true, true
  %m198 = load i128, ptr @cell, align 16
  %mok198 = icmp eq i128 %m198, -170141183460469231731687303715884105728
  %ok198 = and i1 %rok198, %mok198
  call void @check(i1 %ok198, ptr @avx_store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok199 = icmp eq i1 true, true
  %m199 = load i128, ptr @cell, align 16
  %mok199 = icmp eq i128 %m199, 170141183460469231731687303715884105727
  %ok199 = and i1 %rok199, %mok199
  call void @check(i1 %ok199, ptr @avx_store_monotonic_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok200 = icmp eq i1 true, true
  %m200 = load i128, ptr @cell, align 16
  %mok200 = icmp eq i128 %m200, 1512366075204170947332355369683137040
  %ok200 = and i1 %rok200, %mok200
  call void @check(i1 %ok200, ptr @avx_store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 0)
  %rok201 = icmp eq i1 true, true
  %m201 = load i128, ptr @cell, align 16
  %mok201 = icmp eq i128 %m201, 0
  %ok201 = and i1 %rok201, %mok201
  call void @check(i1 %ok201, ptr @avx_store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 1)
  %rok202 = icmp eq i1 true, true
  %m202 = load i128, ptr @cell, align 16
  %mok202 = icmp eq i128 %m202, 1
  %ok202 = and i1 %rok202, %mok202
  call void @check(i1 %ok202, ptr @avx_store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 -1)
  %rok203 = icmp eq i1 true, true
  %m203 = load i128, ptr @cell, align 16
  %mok203 = icmp eq i128 %m203, -1
  %ok203 = and i1 %rok203, %mok203
  call void @check(i1 %ok203, ptr @avx_store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 18446744073709551616)
  %rok204 = icmp eq i1 true, true
  %m204 = load i128, ptr @cell, align 16
  %mok204 = icmp eq i128 %m204, 18446744073709551616
  %ok204 = and i1 %rok204, %mok204
  call void @check(i1 %ok204, ptr @avx_store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 18446744073709551615)
  %rok205 = icmp eq i1 true, true
  %m205 = load i128, ptr @cell, align 16
  %mok205 = icmp eq i128 %m205, 18446744073709551615
  %ok205 = and i1 %rok205, %mok205
  call void @check(i1 %ok205, ptr @avx_store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok206 = icmp eq i1 true, true
  %m206 = load i128, ptr @cell, align 16
  %mok206 = icmp eq i128 %m206, -170141183460469231731687303715884105728
  %ok206 = and i1 %rok206, %mok206
  call void @check(i1 %ok206, ptr @avx_store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok207 = icmp eq i1 true, true
  %m207 = load i128, ptr @cell, align 16
  %mok207 = icmp eq i128 %m207, 170141183460469231731687303715884105727
  %ok207 = and i1 %rok207, %mok207
  call void @check(i1 %ok207, ptr @avx_store_monotonic_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_monotonic(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok208 = icmp eq i1 true, true
  %m208 = load i128, ptr @cell, align 16
  %mok208 = icmp eq i128 %m208, 1512366075204170947332355369683137040
  %ok208 = and i1 %rok208, %mok208
  call void @check(i1 %ok208, ptr @avx_store_monotonic_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 0)
  %rok209 = icmp eq i1 true, true
  %m209 = load i128, ptr @cell, align 16
  %mok209 = icmp eq i128 %m209, 0
  %ok209 = and i1 %rok209, %mok209
  call void @check(i1 %ok209, ptr @avx_store_release_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 1)
  %rok210 = icmp eq i1 true, true
  %m210 = load i128, ptr @cell, align 16
  %mok210 = icmp eq i128 %m210, 1
  %ok210 = and i1 %rok210, %mok210
  call void @check(i1 %ok210, ptr @avx_store_release_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 -1)
  %rok211 = icmp eq i1 true, true
  %m211 = load i128, ptr @cell, align 16
  %mok211 = icmp eq i128 %m211, -1
  %ok211 = and i1 %rok211, %mok211
  call void @check(i1 %ok211, ptr @avx_store_release_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 18446744073709551616)
  %rok212 = icmp eq i1 true, true
  %m212 = load i128, ptr @cell, align 16
  %mok212 = icmp eq i128 %m212, 18446744073709551616
  %ok212 = and i1 %rok212, %mok212
  call void @check(i1 %ok212, ptr @avx_store_release_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 18446744073709551615)
  %rok213 = icmp eq i1 true, true
  %m213 = load i128, ptr @cell, align 16
  %mok213 = icmp eq i128 %m213, 18446744073709551615
  %ok213 = and i1 %rok213, %mok213
  call void @check(i1 %ok213, ptr @avx_store_release_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok214 = icmp eq i1 true, true
  %m214 = load i128, ptr @cell, align 16
  %mok214 = icmp eq i128 %m214, -170141183460469231731687303715884105728
  %ok214 = and i1 %rok214, %mok214
  call void @check(i1 %ok214, ptr @avx_store_release_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok215 = icmp eq i1 true, true
  %m215 = load i128, ptr @cell, align 16
  %mok215 = icmp eq i128 %m215, 170141183460469231731687303715884105727
  %ok215 = and i1 %rok215, %mok215
  call void @check(i1 %ok215, ptr @avx_store_release_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok216 = icmp eq i1 true, true
  %m216 = load i128, ptr @cell, align 16
  %mok216 = icmp eq i128 %m216, 1512366075204170947332355369683137040
  %ok216 = and i1 %rok216, %mok216
  call void @check(i1 %ok216, ptr @avx_store_release_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 0)
  %rok217 = icmp eq i1 true, true
  %m217 = load i128, ptr @cell, align 16
  %mok217 = icmp eq i128 %m217, 0
  %ok217 = and i1 %rok217, %mok217
  call void @check(i1 %ok217, ptr @avx_store_release_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 1)
  %rok218 = icmp eq i1 true, true
  %m218 = load i128, ptr @cell, align 16
  %mok218 = icmp eq i128 %m218, 1
  %ok218 = and i1 %rok218, %mok218
  call void @check(i1 %ok218, ptr @avx_store_release_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 -1)
  %rok219 = icmp eq i1 true, true
  %m219 = load i128, ptr @cell, align 16
  %mok219 = icmp eq i128 %m219, -1
  %ok219 = and i1 %rok219, %mok219
  call void @check(i1 %ok219, ptr @avx_store_release_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 18446744073709551616)
  %rok220 = icmp eq i1 true, true
  %m220 = load i128, ptr @cell, align 16
  %mok220 = icmp eq i128 %m220, 18446744073709551616
  %ok220 = and i1 %rok220, %mok220
  call void @check(i1 %ok220, ptr @avx_store_release_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 18446744073709551615)
  %rok221 = icmp eq i1 true, true
  %m221 = load i128, ptr @cell, align 16
  %mok221 = icmp eq i128 %m221, 18446744073709551615
  %ok221 = and i1 %rok221, %mok221
  call void @check(i1 %ok221, ptr @avx_store_release_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok222 = icmp eq i1 true, true
  %m222 = load i128, ptr @cell, align 16
  %mok222 = icmp eq i128 %m222, -170141183460469231731687303715884105728
  %ok222 = and i1 %rok222, %mok222
  call void @check(i1 %ok222, ptr @avx_store_release_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok223 = icmp eq i1 true, true
  %m223 = load i128, ptr @cell, align 16
  %mok223 = icmp eq i128 %m223, 170141183460469231731687303715884105727
  %ok223 = and i1 %rok223, %mok223
  call void @check(i1 %ok223, ptr @avx_store_release_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok224 = icmp eq i1 true, true
  %m224 = load i128, ptr @cell, align 16
  %mok224 = icmp eq i128 %m224, 1512366075204170947332355369683137040
  %ok224 = and i1 %rok224, %mok224
  call void @check(i1 %ok224, ptr @avx_store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 0)
  %rok225 = icmp eq i1 true, true
  %m225 = load i128, ptr @cell, align 16
  %mok225 = icmp eq i128 %m225, 0
  %ok225 = and i1 %rok225, %mok225
  call void @check(i1 %ok225, ptr @avx_store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 1)
  %rok226 = icmp eq i1 true, true
  %m226 = load i128, ptr @cell, align 16
  %mok226 = icmp eq i128 %m226, 1
  %ok226 = and i1 %rok226, %mok226
  call void @check(i1 %ok226, ptr @avx_store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 -1)
  %rok227 = icmp eq i1 true, true
  %m227 = load i128, ptr @cell, align 16
  %mok227 = icmp eq i128 %m227, -1
  %ok227 = and i1 %rok227, %mok227
  call void @check(i1 %ok227, ptr @avx_store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 18446744073709551616)
  %rok228 = icmp eq i1 true, true
  %m228 = load i128, ptr @cell, align 16
  %mok228 = icmp eq i128 %m228, 18446744073709551616
  %ok228 = and i1 %rok228, %mok228
  call void @check(i1 %ok228, ptr @avx_store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 18446744073709551615)
  %rok229 = icmp eq i1 true, true
  %m229 = load i128, ptr @cell, align 16
  %mok229 = icmp eq i128 %m229, 18446744073709551615
  %ok229 = and i1 %rok229, %mok229
  call void @check(i1 %ok229, ptr @avx_store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok230 = icmp eq i1 true, true
  %m230 = load i128, ptr @cell, align 16
  %mok230 = icmp eq i128 %m230, -170141183460469231731687303715884105728
  %ok230 = and i1 %rok230, %mok230
  call void @check(i1 %ok230, ptr @avx_store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok231 = icmp eq i1 true, true
  %m231 = load i128, ptr @cell, align 16
  %mok231 = icmp eq i128 %m231, 170141183460469231731687303715884105727
  %ok231 = and i1 %rok231, %mok231
  call void @check(i1 %ok231, ptr @avx_store_release_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_release(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok232 = icmp eq i1 true, true
  %m232 = load i128, ptr @cell, align 16
  %mok232 = icmp eq i128 %m232, 1512366075204170947332355369683137040
  %ok232 = and i1 %rok232, %mok232
  call void @check(i1 %ok232, ptr @avx_store_release_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 0)
  %rok233 = icmp eq i1 true, true
  %m233 = load i128, ptr @cell, align 16
  %mok233 = icmp eq i128 %m233, 0
  %ok233 = and i1 %rok233, %mok233
  call void @check(i1 %ok233, ptr @avx_store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 1)
  %rok234 = icmp eq i1 true, true
  %m234 = load i128, ptr @cell, align 16
  %mok234 = icmp eq i128 %m234, 1
  %ok234 = and i1 %rok234, %mok234
  call void @check(i1 %ok234, ptr @avx_store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 -1)
  %rok235 = icmp eq i1 true, true
  %m235 = load i128, ptr @cell, align 16
  %mok235 = icmp eq i128 %m235, -1
  %ok235 = and i1 %rok235, %mok235
  call void @check(i1 %ok235, ptr @avx_store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 18446744073709551616)
  %rok236 = icmp eq i1 true, true
  %m236 = load i128, ptr @cell, align 16
  %mok236 = icmp eq i128 %m236, 18446744073709551616
  %ok236 = and i1 %rok236, %mok236
  call void @check(i1 %ok236, ptr @avx_store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 18446744073709551615)
  %rok237 = icmp eq i1 true, true
  %m237 = load i128, ptr @cell, align 16
  %mok237 = icmp eq i128 %m237, 18446744073709551615
  %ok237 = and i1 %rok237, %mok237
  call void @check(i1 %ok237, ptr @avx_store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok238 = icmp eq i1 true, true
  %m238 = load i128, ptr @cell, align 16
  %mok238 = icmp eq i128 %m238, -170141183460469231731687303715884105728
  %ok238 = and i1 %rok238, %mok238
  call void @check(i1 %ok238, ptr @avx_store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok239 = icmp eq i1 true, true
  %m239 = load i128, ptr @cell, align 16
  %mok239 = icmp eq i128 %m239, 170141183460469231731687303715884105727
  %ok239 = and i1 %rok239, %mok239
  call void @check(i1 %ok239, ptr @avx_store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok240 = icmp eq i1 true, true
  %m240 = load i128, ptr @cell, align 16
  %mok240 = icmp eq i128 %m240, 1512366075204170947332355369683137040
  %ok240 = and i1 %rok240, %mok240
  call void @check(i1 %ok240, ptr @avx_store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 0)
  %rok241 = icmp eq i1 true, true
  %m241 = load i128, ptr @cell, align 16
  %mok241 = icmp eq i128 %m241, 0
  %ok241 = and i1 %rok241, %mok241
  call void @check(i1 %ok241, ptr @avx_store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 1)
  %rok242 = icmp eq i1 true, true
  %m242 = load i128, ptr @cell, align 16
  %mok242 = icmp eq i128 %m242, 1
  %ok242 = and i1 %rok242, %mok242
  call void @check(i1 %ok242, ptr @avx_store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 -1)
  %rok243 = icmp eq i1 true, true
  %m243 = load i128, ptr @cell, align 16
  %mok243 = icmp eq i128 %m243, -1
  %ok243 = and i1 %rok243, %mok243
  call void @check(i1 %ok243, ptr @avx_store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 18446744073709551616)
  %rok244 = icmp eq i1 true, true
  %m244 = load i128, ptr @cell, align 16
  %mok244 = icmp eq i128 %m244, 18446744073709551616
  %ok244 = and i1 %rok244, %mok244
  call void @check(i1 %ok244, ptr @avx_store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 18446744073709551615)
  %rok245 = icmp eq i1 true, true
  %m245 = load i128, ptr @cell, align 16
  %mok245 = icmp eq i128 %m245, 18446744073709551615
  %ok245 = and i1 %rok245, %mok245
  call void @check(i1 %ok245, ptr @avx_store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok246 = icmp eq i1 true, true
  %m246 = load i128, ptr @cell, align 16
  %mok246 = icmp eq i128 %m246, -170141183460469231731687303715884105728
  %ok246 = and i1 %rok246, %mok246
  call void @check(i1 %ok246, ptr @avx_store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok247 = icmp eq i1 true, true
  %m247 = load i128, ptr @cell, align 16
  %mok247 = icmp eq i128 %m247, 170141183460469231731687303715884105727
  %ok247 = and i1 %rok247, %mok247
  call void @check(i1 %ok247, ptr @avx_store_seq_cst_name)
  store i128 1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok248 = icmp eq i1 true, true
  %m248 = load i128, ptr @cell, align 16
  %mok248 = icmp eq i128 %m248, 1512366075204170947332355369683137040
  %ok248 = and i1 %rok248, %mok248
  call void @check(i1 %ok248, ptr @avx_store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 0)
  %rok249 = icmp eq i1 true, true
  %m249 = load i128, ptr @cell, align 16
  %mok249 = icmp eq i128 %m249, 0
  %ok249 = and i1 %rok249, %mok249
  call void @check(i1 %ok249, ptr @avx_store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 1)
  %rok250 = icmp eq i1 true, true
  %m250 = load i128, ptr @cell, align 16
  %mok250 = icmp eq i128 %m250, 1
  %ok250 = and i1 %rok250, %mok250
  call void @check(i1 %ok250, ptr @avx_store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 -1)
  %rok251 = icmp eq i1 true, true
  %m251 = load i128, ptr @cell, align 16
  %mok251 = icmp eq i128 %m251, -1
  %ok251 = and i1 %rok251, %mok251
  call void @check(i1 %ok251, ptr @avx_store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 18446744073709551616)
  %rok252 = icmp eq i1 true, true
  %m252 = load i128, ptr @cell, align 16
  %mok252 = icmp eq i128 %m252, 18446744073709551616
  %ok252 = and i1 %rok252, %mok252
  call void @check(i1 %ok252, ptr @avx_store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 18446744073709551615)
  %rok253 = icmp eq i1 true, true
  %m253 = load i128, ptr @cell, align 16
  %mok253 = icmp eq i128 %m253, 18446744073709551615
  %ok253 = and i1 %rok253, %mok253
  call void @check(i1 %ok253, ptr @avx_store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok254 = icmp eq i1 true, true
  %m254 = load i128, ptr @cell, align 16
  %mok254 = icmp eq i128 %m254, -170141183460469231731687303715884105728
  %ok254 = and i1 %rok254, %mok254
  call void @check(i1 %ok254, ptr @avx_store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok255 = icmp eq i1 true, true
  %m255 = load i128, ptr @cell, align 16
  %mok255 = icmp eq i128 %m255, 170141183460469231731687303715884105727
  %ok255 = and i1 %rok255, %mok255
  call void @check(i1 %ok255, ptr @avx_store_seq_cst_name)
  store i128 -1, ptr @cell, align 16
  call void @avx_store_seq_cst(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok256 = icmp eq i1 true, true
  %m256 = load i128, ptr @cell, align 16
  %mok256 = icmp eq i128 %m256, 1512366075204170947332355369683137040
  %ok256 = and i1 %rok256, %mok256
  call void @check(i1 %ok256, ptr @avx_store_seq_cst_name)
  store i128 0, ptr @cell, align 16
  %r257 = call i128 @cas_old(ptr @cell, i128 0, i128 -1)
  %rok257 = icmp eq i128 %r257, 0
  %m257 = load i128, ptr @cell, align 16
  %mok257 = icmp eq i128 %m257, -1
  %ok257 = and i1 %rok257, %mok257
  call void @check(i1 %ok257, ptr @cas_old_name)
  store i128 0, ptr @cell, align 16
  %r258 = call i128 @cas_old(ptr @cell, i128 0, i128 1512366075204170947332355369683137040)
  %rok258 = icmp eq i128 %r258, 0
  %m258 = load i128, ptr @cell, align 16
  %mok258 = icmp eq i128 %m258, 1512366075204170947332355369683137040
  %ok258 = and i1 %rok258, %mok258
  call void @check(i1 %ok258, ptr @cas_old_name)
  store i128 0, ptr @cell, align 16
  %r259 = call i128 @cas_old(ptr @cell, i128 1, i128 -1)
  %rok259 = icmp eq i128 %r259, 0
  %m259 = load i128, ptr @cell, align 16
  %mok259 = icmp eq i128 %m259, 0
  %ok259 = and i1 %rok259, %mok259
  call void @check(i1 %ok259, ptr @cas_old_name)
  store i128 0, ptr @cell, align 16
  %r260 = call i128 @cas_old(ptr @cell, i128 1, i128 1512366075204170947332355369683137040)
  %rok260 = icmp eq i128 %r260, 0
  %m260 = load i128, ptr @cell, align 16
  %mok260 = icmp eq i128 %m260, 0
  %ok260 = and i1 %rok260, %mok260
  call void @check(i1 %ok260, ptr @cas_old_name)
  store i128 0, ptr @cell, align 16
  %r261 = call i128 @cas_old(ptr @cell, i128 1267650600228229401496703205376, i128 -1)
  %rok261 = icmp eq i128 %r261, 0
  %m261 = load i128, ptr @cell, align 16
  %mok261 = icmp eq i128 %m261, 0
  %ok261 = and i1 %rok261, %mok261
  call void @check(i1 %ok261, ptr @cas_old_name)
  store i128 0, ptr @cell, align 16
  %r262 = call i128 @cas_old(ptr @cell, i128 1267650600228229401496703205376, i128 1512366075204170947332355369683137040)
  %rok262 = icmp eq i128 %r262, 0
  %m262 = load i128, ptr @cell, align 16
  %mok262 = icmp eq i128 %m262, 0
  %ok262 = and i1 %rok262, %mok262
  call void @check(i1 %ok262, ptr @cas_old_name)
  store i128 1, ptr @cell, align 16
  %r263 = call i128 @cas_old(ptr @cell, i128 1, i128 -1)
  %rok263 = icmp eq i128 %r263, 1
  %m263 = load i128, ptr @cell, align 16
  %mok263 = icmp eq i128 %m263, -1
  %ok263 = and i1 %rok263, %mok263
  call void @check(i1 %ok263, ptr @cas_old_name)
  store i128 1, ptr @cell, align 16
  %r264 = call i128 @cas_old(ptr @cell, i128 1, i128 1512366075204170947332355369683137040)
  %rok264 = icmp eq i128 %r264, 1
  %m264 = load i128, ptr @cell, align 16
  %mok264 = icmp eq i128 %m264, 1512366075204170947332355369683137040
  %ok264 = and i1 %rok264, %mok264
  call void @check(i1 %ok264, ptr @cas_old_name)
  store i128 1, ptr @cell, align 16
  %r265 = call i128 @cas_old(ptr @cell, i128 0, i128 -1)
  %rok265 = icmp eq i128 %r265, 1
  %m265 = load i128, ptr @cell, align 16
  %mok265 = icmp eq i128 %m265, 1
  %ok265 = and i1 %rok265, %mok265
  call void @check(i1 %ok265, ptr @cas_old_name)
  store i128 1, ptr @cell, align 16
  %r266 = call i128 @cas_old(ptr @cell, i128 0, i128 1512366075204170947332355369683137040)
  %rok266 = icmp eq i128 %r266, 1
  %m266 = load i128, ptr @cell, align 16
  %mok266 = icmp eq i128 %m266, 1
  %ok266 = and i1 %rok266, %mok266
  call void @check(i1 %ok266, ptr @cas_old_name)
  store i128 1, ptr @cell, align 16
  %r267 = call i128 @cas_old(ptr @cell, i128 1267650600228229401496703205377, i128 -1)
  %rok267 = icmp eq i128 %r267, 1
  %m267 = load i128, ptr @cell, align 16
  %mok267 = icmp eq i128 %m267, 1
  %ok267 = and i1 %rok267, %mok267
  call void @check(i1 %ok267, ptr @cas_old_name)
  store i128 1, ptr @cell, align 16
  %r268 = call i128 @cas_old(ptr @cell, i128 1267650600228229401496703205377, i128 1512366075204170947332355369683137040)
  %rok268 = icmp eq i128 %r268, 1
  %m268 = load i128, ptr @cell, align 16
  %mok268 = icmp eq i128 %m268, 1
  %ok268 = and i1 %rok268, %mok268
  call void @check(i1 %ok268, ptr @cas_old_name)
  store i128 -1, ptr @cell, align 16
  %r269 = call i128 @cas_old(ptr @cell, i128 -1, i128 -1)
  %rok269 = icmp eq i128 %r269, -1
  %m269 = load i128, ptr @cell, align 16
  %mok269 = icmp eq i128 %m269, -1
  %ok269 = and i1 %rok269, %mok269
  call void @check(i1 %ok269, ptr @cas_old_name)
  store i128 -1, ptr @cell, align 16
  %r270 = call i128 @cas_old(ptr @cell, i128 -1, i128 1512366075204170947332355369683137040)
  %rok270 = icmp eq i128 %r270, -1
  %m270 = load i128, ptr @cell, align 16
  %mok270 = icmp eq i128 %m270, 1512366075204170947332355369683137040
  %ok270 = and i1 %rok270, %mok270
  call void @check(i1 %ok270, ptr @cas_old_name)
  store i128 -1, ptr @cell, align 16
  %r271 = call i128 @cas_old(ptr @cell, i128 -2, i128 -1)
  %rok271 = icmp eq i128 %r271, -1
  %m271 = load i128, ptr @cell, align 16
  %mok271 = icmp eq i128 %m271, -1
  %ok271 = and i1 %rok271, %mok271
  call void @check(i1 %ok271, ptr @cas_old_name)
  store i128 -1, ptr @cell, align 16
  %r272 = call i128 @cas_old(ptr @cell, i128 -2, i128 1512366075204170947332355369683137040)
  %rok272 = icmp eq i128 %r272, -1
  %m272 = load i128, ptr @cell, align 16
  %mok272 = icmp eq i128 %m272, -1
  %ok272 = and i1 %rok272, %mok272
  call void @check(i1 %ok272, ptr @cas_old_name)
  store i128 -1, ptr @cell, align 16
  %r273 = call i128 @cas_old(ptr @cell, i128 -1267650600228229401496703205377, i128 -1)
  %rok273 = icmp eq i128 %r273, -1
  %m273 = load i128, ptr @cell, align 16
  %mok273 = icmp eq i128 %m273, -1
  %ok273 = and i1 %rok273, %mok273
  call void @check(i1 %ok273, ptr @cas_old_name)
  store i128 -1, ptr @cell, align 16
  %r274 = call i128 @cas_old(ptr @cell, i128 -1267650600228229401496703205377, i128 1512366075204170947332355369683137040)
  %rok274 = icmp eq i128 %r274, -1
  %m274 = load i128, ptr @cell, align 16
  %mok274 = icmp eq i128 %m274, -1
  %ok274 = and i1 %rok274, %mok274
  call void @check(i1 %ok274, ptr @cas_old_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r275 = call i128 @cas_old(ptr @cell, i128 18446744073709551616, i128 -1)
  %rok275 = icmp eq i128 %r275, 18446744073709551616
  %m275 = load i128, ptr @cell, align 16
  %mok275 = icmp eq i128 %m275, -1
  %ok275 = and i1 %rok275, %mok275
  call void @check(i1 %ok275, ptr @cas_old_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r276 = call i128 @cas_old(ptr @cell, i128 18446744073709551616, i128 1512366075204170947332355369683137040)
  %rok276 = icmp eq i128 %r276, 18446744073709551616
  %m276 = load i128, ptr @cell, align 16
  %mok276 = icmp eq i128 %m276, 1512366075204170947332355369683137040
  %ok276 = and i1 %rok276, %mok276
  call void @check(i1 %ok276, ptr @cas_old_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r277 = call i128 @cas_old(ptr @cell, i128 18446744073709551617, i128 -1)
  %rok277 = icmp eq i128 %r277, 18446744073709551616
  %m277 = load i128, ptr @cell, align 16
  %mok277 = icmp eq i128 %m277, 18446744073709551616
  %ok277 = and i1 %rok277, %mok277
  call void @check(i1 %ok277, ptr @cas_old_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r278 = call i128 @cas_old(ptr @cell, i128 18446744073709551617, i128 1512366075204170947332355369683137040)
  %rok278 = icmp eq i128 %r278, 18446744073709551616
  %m278 = load i128, ptr @cell, align 16
  %mok278 = icmp eq i128 %m278, 18446744073709551616
  %ok278 = and i1 %rok278, %mok278
  call void @check(i1 %ok278, ptr @cas_old_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r279 = call i128 @cas_old(ptr @cell, i128 1267650600246676145570412756992, i128 -1)
  %rok279 = icmp eq i128 %r279, 18446744073709551616
  %m279 = load i128, ptr @cell, align 16
  %mok279 = icmp eq i128 %m279, 18446744073709551616
  %ok279 = and i1 %rok279, %mok279
  call void @check(i1 %ok279, ptr @cas_old_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r280 = call i128 @cas_old(ptr @cell, i128 1267650600246676145570412756992, i128 1512366075204170947332355369683137040)
  %rok280 = icmp eq i128 %r280, 18446744073709551616
  %m280 = load i128, ptr @cell, align 16
  %mok280 = icmp eq i128 %m280, 18446744073709551616
  %ok280 = and i1 %rok280, %mok280
  call void @check(i1 %ok280, ptr @cas_old_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r281 = call i128 @cas_old(ptr @cell, i128 18446744073709551615, i128 -1)
  %rok281 = icmp eq i128 %r281, 18446744073709551615
  %m281 = load i128, ptr @cell, align 16
  %mok281 = icmp eq i128 %m281, -1
  %ok281 = and i1 %rok281, %mok281
  call void @check(i1 %ok281, ptr @cas_old_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r282 = call i128 @cas_old(ptr @cell, i128 18446744073709551615, i128 1512366075204170947332355369683137040)
  %rok282 = icmp eq i128 %r282, 18446744073709551615
  %m282 = load i128, ptr @cell, align 16
  %mok282 = icmp eq i128 %m282, 1512366075204170947332355369683137040
  %ok282 = and i1 %rok282, %mok282
  call void @check(i1 %ok282, ptr @cas_old_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r283 = call i128 @cas_old(ptr @cell, i128 18446744073709551614, i128 -1)
  %rok283 = icmp eq i128 %r283, 18446744073709551615
  %m283 = load i128, ptr @cell, align 16
  %mok283 = icmp eq i128 %m283, 18446744073709551615
  %ok283 = and i1 %rok283, %mok283
  call void @check(i1 %ok283, ptr @cas_old_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r284 = call i128 @cas_old(ptr @cell, i128 18446744073709551614, i128 1512366075204170947332355369683137040)
  %rok284 = icmp eq i128 %r284, 18446744073709551615
  %m284 = load i128, ptr @cell, align 16
  %mok284 = icmp eq i128 %m284, 18446744073709551615
  %ok284 = and i1 %rok284, %mok284
  call void @check(i1 %ok284, ptr @cas_old_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r285 = call i128 @cas_old(ptr @cell, i128 1267650600246676145570412756991, i128 -1)
  %rok285 = icmp eq i128 %r285, 18446744073709551615
  %m285 = load i128, ptr @cell, align 16
  %mok285 = icmp eq i128 %m285, 18446744073709551615
  %ok285 = and i1 %rok285, %mok285
  call void @check(i1 %ok285, ptr @cas_old_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r286 = call i128 @cas_old(ptr @cell, i128 1267650600246676145570412756991, i128 1512366075204170947332355369683137040)
  %rok286 = icmp eq i128 %r286, 18446744073709551615
  %m286 = load i128, ptr @cell, align 16
  %mok286 = icmp eq i128 %m286, 18446744073709551615
  %ok286 = and i1 %rok286, %mok286
  call void @check(i1 %ok286, ptr @cas_old_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r287 = call i128 @cas_old(ptr @cell, i128 -170141183460469231731687303715884105728, i128 -1)
  %rok287 = icmp eq i128 %r287, -170141183460469231731687303715884105728
  %m287 = load i128, ptr @cell, align 16
  %mok287 = icmp eq i128 %m287, -1
  %ok287 = and i1 %rok287, %mok287
  call void @check(i1 %ok287, ptr @cas_old_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r288 = call i128 @cas_old(ptr @cell, i128 -170141183460469231731687303715884105728, i128 1512366075204170947332355369683137040)
  %rok288 = icmp eq i128 %r288, -170141183460469231731687303715884105728
  %m288 = load i128, ptr @cell, align 16
  %mok288 = icmp eq i128 %m288, 1512366075204170947332355369683137040
  %ok288 = and i1 %rok288, %mok288
  call void @check(i1 %ok288, ptr @cas_old_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r289 = call i128 @cas_old(ptr @cell, i128 -170141183460469231731687303715884105727, i128 -1)
  %rok289 = icmp eq i128 %r289, -170141183460469231731687303715884105728
  %m289 = load i128, ptr @cell, align 16
  %mok289 = icmp eq i128 %m289, -170141183460469231731687303715884105728
  %ok289 = and i1 %rok289, %mok289
  call void @check(i1 %ok289, ptr @cas_old_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r290 = call i128 @cas_old(ptr @cell, i128 -170141183460469231731687303715884105727, i128 1512366075204170947332355369683137040)
  %rok290 = icmp eq i128 %r290, -170141183460469231731687303715884105728
  %m290 = load i128, ptr @cell, align 16
  %mok290 = icmp eq i128 %m290, -170141183460469231731687303715884105728
  %ok290 = and i1 %rok290, %mok290
  call void @check(i1 %ok290, ptr @cas_old_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r291 = call i128 @cas_old(ptr @cell, i128 -170141182192818631503457902219180900352, i128 -1)
  %rok291 = icmp eq i128 %r291, -170141183460469231731687303715884105728
  %m291 = load i128, ptr @cell, align 16
  %mok291 = icmp eq i128 %m291, -170141183460469231731687303715884105728
  %ok291 = and i1 %rok291, %mok291
  call void @check(i1 %ok291, ptr @cas_old_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r292 = call i128 @cas_old(ptr @cell, i128 -170141182192818631503457902219180900352, i128 1512366075204170947332355369683137040)
  %rok292 = icmp eq i128 %r292, -170141183460469231731687303715884105728
  %m292 = load i128, ptr @cell, align 16
  %mok292 = icmp eq i128 %m292, -170141183460469231731687303715884105728
  %ok292 = and i1 %rok292, %mok292
  call void @check(i1 %ok292, ptr @cas_old_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r293 = call i128 @cas_old(ptr @cell, i128 170141183460469231731687303715884105727, i128 -1)
  %rok293 = icmp eq i128 %r293, 170141183460469231731687303715884105727
  %m293 = load i128, ptr @cell, align 16
  %mok293 = icmp eq i128 %m293, -1
  %ok293 = and i1 %rok293, %mok293
  call void @check(i1 %ok293, ptr @cas_old_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r294 = call i128 @cas_old(ptr @cell, i128 170141183460469231731687303715884105727, i128 1512366075204170947332355369683137040)
  %rok294 = icmp eq i128 %r294, 170141183460469231731687303715884105727
  %m294 = load i128, ptr @cell, align 16
  %mok294 = icmp eq i128 %m294, 1512366075204170947332355369683137040
  %ok294 = and i1 %rok294, %mok294
  call void @check(i1 %ok294, ptr @cas_old_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r295 = call i128 @cas_old(ptr @cell, i128 170141183460469231731687303715884105726, i128 -1)
  %rok295 = icmp eq i128 %r295, 170141183460469231731687303715884105727
  %m295 = load i128, ptr @cell, align 16
  %mok295 = icmp eq i128 %m295, 170141183460469231731687303715884105727
  %ok295 = and i1 %rok295, %mok295
  call void @check(i1 %ok295, ptr @cas_old_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r296 = call i128 @cas_old(ptr @cell, i128 170141183460469231731687303715884105726, i128 1512366075204170947332355369683137040)
  %rok296 = icmp eq i128 %r296, 170141183460469231731687303715884105727
  %m296 = load i128, ptr @cell, align 16
  %mok296 = icmp eq i128 %m296, 170141183460469231731687303715884105727
  %ok296 = and i1 %rok296, %mok296
  call void @check(i1 %ok296, ptr @cas_old_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r297 = call i128 @cas_old(ptr @cell, i128 170141182192818631503457902219180900351, i128 -1)
  %rok297 = icmp eq i128 %r297, 170141183460469231731687303715884105727
  %m297 = load i128, ptr @cell, align 16
  %mok297 = icmp eq i128 %m297, 170141183460469231731687303715884105727
  %ok297 = and i1 %rok297, %mok297
  call void @check(i1 %ok297, ptr @cas_old_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r298 = call i128 @cas_old(ptr @cell, i128 170141182192818631503457902219180900351, i128 1512366075204170947332355369683137040)
  %rok298 = icmp eq i128 %r298, 170141183460469231731687303715884105727
  %m298 = load i128, ptr @cell, align 16
  %mok298 = icmp eq i128 %m298, 170141183460469231731687303715884105727
  %ok298 = and i1 %rok298, %mok298
  call void @check(i1 %ok298, ptr @cas_old_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r299 = call i128 @cas_old(ptr @cell, i128 1512366075204170947332355369683137040, i128 -1)
  %rok299 = icmp eq i128 %r299, 1512366075204170947332355369683137040
  %m299 = load i128, ptr @cell, align 16
  %mok299 = icmp eq i128 %m299, -1
  %ok299 = and i1 %rok299, %mok299
  call void @check(i1 %ok299, ptr @cas_old_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r300 = call i128 @cas_old(ptr @cell, i128 1512366075204170947332355369683137040, i128 1512366075204170947332355369683137040)
  %rok300 = icmp eq i128 %r300, 1512366075204170947332355369683137040
  %m300 = load i128, ptr @cell, align 16
  %mok300 = icmp eq i128 %m300, 1512366075204170947332355369683137040
  %ok300 = and i1 %rok300, %mok300
  call void @check(i1 %ok300, ptr @cas_old_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r301 = call i128 @cas_old(ptr @cell, i128 1512366075204170947332355369683137041, i128 -1)
  %rok301 = icmp eq i128 %r301, 1512366075204170947332355369683137040
  %m301 = load i128, ptr @cell, align 16
  %mok301 = icmp eq i128 %m301, 1512366075204170947332355369683137040
  %ok301 = and i1 %rok301, %mok301
  call void @check(i1 %ok301, ptr @cas_old_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r302 = call i128 @cas_old(ptr @cell, i128 1512366075204170947332355369683137041, i128 1512366075204170947332355369683137040)
  %rok302 = icmp eq i128 %r302, 1512366075204170947332355369683137040
  %m302 = load i128, ptr @cell, align 16
  %mok302 = icmp eq i128 %m302, 1512366075204170947332355369683137040
  %ok302 = and i1 %rok302, %mok302
  call void @check(i1 %ok302, ptr @cas_old_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r303 = call i128 @cas_old(ptr @cell, i128 1512367342854771175561756866386342416, i128 -1)
  %rok303 = icmp eq i128 %r303, 1512366075204170947332355369683137040
  %m303 = load i128, ptr @cell, align 16
  %mok303 = icmp eq i128 %m303, 1512366075204170947332355369683137040
  %ok303 = and i1 %rok303, %mok303
  call void @check(i1 %ok303, ptr @cas_old_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r304 = call i128 @cas_old(ptr @cell, i128 1512367342854771175561756866386342416, i128 1512366075204170947332355369683137040)
  %rok304 = icmp eq i128 %r304, 1512366075204170947332355369683137040
  %m304 = load i128, ptr @cell, align 16
  %mok304 = icmp eq i128 %m304, 1512366075204170947332355369683137040
  %ok304 = and i1 %rok304, %mok304
  call void @check(i1 %ok304, ptr @cas_old_name)
  store i128 0, ptr @cell, align 16
  %r305 = call i1 @cas_ok(ptr @cell, i128 0, i128 -1)
  %rok305 = icmp eq i1 %r305, true
  %m305 = load i128, ptr @cell, align 16
  %mok305 = icmp eq i128 %m305, -1
  %ok305 = and i1 %rok305, %mok305
  call void @check(i1 %ok305, ptr @cas_ok_name)
  store i128 0, ptr @cell, align 16
  %r306 = call i1 @cas_ok(ptr @cell, i128 0, i128 1512366075204170947332355369683137040)
  %rok306 = icmp eq i1 %r306, true
  %m306 = load i128, ptr @cell, align 16
  %mok306 = icmp eq i128 %m306, 1512366075204170947332355369683137040
  %ok306 = and i1 %rok306, %mok306
  call void @check(i1 %ok306, ptr @cas_ok_name)
  store i128 0, ptr @cell, align 16
  %r307 = call i1 @cas_ok(ptr @cell, i128 1, i128 -1)
  %rok307 = icmp eq i1 %r307, false
  %m307 = load i128, ptr @cell, align 16
  %mok307 = icmp eq i128 %m307, 0
  %ok307 = and i1 %rok307, %mok307
  call void @check(i1 %ok307, ptr @cas_ok_name)
  store i128 0, ptr @cell, align 16
  %r308 = call i1 @cas_ok(ptr @cell, i128 1, i128 1512366075204170947332355369683137040)
  %rok308 = icmp eq i1 %r308, false
  %m308 = load i128, ptr @cell, align 16
  %mok308 = icmp eq i128 %m308, 0
  %ok308 = and i1 %rok308, %mok308
  call void @check(i1 %ok308, ptr @cas_ok_name)
  store i128 0, ptr @cell, align 16
  %r309 = call i1 @cas_ok(ptr @cell, i128 1267650600228229401496703205376, i128 -1)
  %rok309 = icmp eq i1 %r309, false
  %m309 = load i128, ptr @cell, align 16
  %mok309 = icmp eq i128 %m309, 0
  %ok309 = and i1 %rok309, %mok309
  call void @check(i1 %ok309, ptr @cas_ok_name)
  store i128 0, ptr @cell, align 16
  %r310 = call i1 @cas_ok(ptr @cell, i128 1267650600228229401496703205376, i128 1512366075204170947332355369683137040)
  %rok310 = icmp eq i1 %r310, false
  %m310 = load i128, ptr @cell, align 16
  %mok310 = icmp eq i128 %m310, 0
  %ok310 = and i1 %rok310, %mok310
  call void @check(i1 %ok310, ptr @cas_ok_name)
  store i128 1, ptr @cell, align 16
  %r311 = call i1 @cas_ok(ptr @cell, i128 1, i128 -1)
  %rok311 = icmp eq i1 %r311, true
  %m311 = load i128, ptr @cell, align 16
  %mok311 = icmp eq i128 %m311, -1
  %ok311 = and i1 %rok311, %mok311
  call void @check(i1 %ok311, ptr @cas_ok_name)
  store i128 1, ptr @cell, align 16
  %r312 = call i1 @cas_ok(ptr @cell, i128 1, i128 1512366075204170947332355369683137040)
  %rok312 = icmp eq i1 %r312, true
  %m312 = load i128, ptr @cell, align 16
  %mok312 = icmp eq i128 %m312, 1512366075204170947332355369683137040
  %ok312 = and i1 %rok312, %mok312
  call void @check(i1 %ok312, ptr @cas_ok_name)
  store i128 1, ptr @cell, align 16
  %r313 = call i1 @cas_ok(ptr @cell, i128 0, i128 -1)
  %rok313 = icmp eq i1 %r313, false
  %m313 = load i128, ptr @cell, align 16
  %mok313 = icmp eq i128 %m313, 1
  %ok313 = and i1 %rok313, %mok313
  call void @check(i1 %ok313, ptr @cas_ok_name)
  store i128 1, ptr @cell, align 16
  %r314 = call i1 @cas_ok(ptr @cell, i128 0, i128 1512366075204170947332355369683137040)
  %rok314 = icmp eq i1 %r314, false
  %m314 = load i128, ptr @cell, align 16
  %mok314 = icmp eq i128 %m314, 1
  %ok314 = and i1 %rok314, %mok314
  call void @check(i1 %ok314, ptr @cas_ok_name)
  store i128 1, ptr @cell, align 16
  %r315 = call i1 @cas_ok(ptr @cell, i128 1267650600228229401496703205377, i128 -1)
  %rok315 = icmp eq i1 %r315, false
  %m315 = load i128, ptr @cell, align 16
  %mok315 = icmp eq i128 %m315, 1
  %ok315 = and i1 %rok315, %mok315
  call void @check(i1 %ok315, ptr @cas_ok_name)
  store i128 1, ptr @cell, align 16
  %r316 = call i1 @cas_ok(ptr @cell, i128 1267650600228229401496703205377, i128 1512366075204170947332355369683137040)
  %rok316 = icmp eq i1 %r316, false
  %m316 = load i128, ptr @cell, align 16
  %mok316 = icmp eq i128 %m316, 1
  %ok316 = and i1 %rok316, %mok316
  call void @check(i1 %ok316, ptr @cas_ok_name)
  store i128 -1, ptr @cell, align 16
  %r317 = call i1 @cas_ok(ptr @cell, i128 -1, i128 -1)
  %rok317 = icmp eq i1 %r317, true
  %m317 = load i128, ptr @cell, align 16
  %mok317 = icmp eq i128 %m317, -1
  %ok317 = and i1 %rok317, %mok317
  call void @check(i1 %ok317, ptr @cas_ok_name)
  store i128 -1, ptr @cell, align 16
  %r318 = call i1 @cas_ok(ptr @cell, i128 -1, i128 1512366075204170947332355369683137040)
  %rok318 = icmp eq i1 %r318, true
  %m318 = load i128, ptr @cell, align 16
  %mok318 = icmp eq i128 %m318, 1512366075204170947332355369683137040
  %ok318 = and i1 %rok318, %mok318
  call void @check(i1 %ok318, ptr @cas_ok_name)
  store i128 -1, ptr @cell, align 16
  %r319 = call i1 @cas_ok(ptr @cell, i128 -2, i128 -1)
  %rok319 = icmp eq i1 %r319, false
  %m319 = load i128, ptr @cell, align 16
  %mok319 = icmp eq i128 %m319, -1
  %ok319 = and i1 %rok319, %mok319
  call void @check(i1 %ok319, ptr @cas_ok_name)
  store i128 -1, ptr @cell, align 16
  %r320 = call i1 @cas_ok(ptr @cell, i128 -2, i128 1512366075204170947332355369683137040)
  %rok320 = icmp eq i1 %r320, false
  %m320 = load i128, ptr @cell, align 16
  %mok320 = icmp eq i128 %m320, -1
  %ok320 = and i1 %rok320, %mok320
  call void @check(i1 %ok320, ptr @cas_ok_name)
  store i128 -1, ptr @cell, align 16
  %r321 = call i1 @cas_ok(ptr @cell, i128 -1267650600228229401496703205377, i128 -1)
  %rok321 = icmp eq i1 %r321, false
  %m321 = load i128, ptr @cell, align 16
  %mok321 = icmp eq i128 %m321, -1
  %ok321 = and i1 %rok321, %mok321
  call void @check(i1 %ok321, ptr @cas_ok_name)
  store i128 -1, ptr @cell, align 16
  %r322 = call i1 @cas_ok(ptr @cell, i128 -1267650600228229401496703205377, i128 1512366075204170947332355369683137040)
  %rok322 = icmp eq i1 %r322, false
  %m322 = load i128, ptr @cell, align 16
  %mok322 = icmp eq i128 %m322, -1
  %ok322 = and i1 %rok322, %mok322
  call void @check(i1 %ok322, ptr @cas_ok_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r323 = call i1 @cas_ok(ptr @cell, i128 18446744073709551616, i128 -1)
  %rok323 = icmp eq i1 %r323, true
  %m323 = load i128, ptr @cell, align 16
  %mok323 = icmp eq i128 %m323, -1
  %ok323 = and i1 %rok323, %mok323
  call void @check(i1 %ok323, ptr @cas_ok_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r324 = call i1 @cas_ok(ptr @cell, i128 18446744073709551616, i128 1512366075204170947332355369683137040)
  %rok324 = icmp eq i1 %r324, true
  %m324 = load i128, ptr @cell, align 16
  %mok324 = icmp eq i128 %m324, 1512366075204170947332355369683137040
  %ok324 = and i1 %rok324, %mok324
  call void @check(i1 %ok324, ptr @cas_ok_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r325 = call i1 @cas_ok(ptr @cell, i128 18446744073709551617, i128 -1)
  %rok325 = icmp eq i1 %r325, false
  %m325 = load i128, ptr @cell, align 16
  %mok325 = icmp eq i128 %m325, 18446744073709551616
  %ok325 = and i1 %rok325, %mok325
  call void @check(i1 %ok325, ptr @cas_ok_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r326 = call i1 @cas_ok(ptr @cell, i128 18446744073709551617, i128 1512366075204170947332355369683137040)
  %rok326 = icmp eq i1 %r326, false
  %m326 = load i128, ptr @cell, align 16
  %mok326 = icmp eq i128 %m326, 18446744073709551616
  %ok326 = and i1 %rok326, %mok326
  call void @check(i1 %ok326, ptr @cas_ok_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r327 = call i1 @cas_ok(ptr @cell, i128 1267650600246676145570412756992, i128 -1)
  %rok327 = icmp eq i1 %r327, false
  %m327 = load i128, ptr @cell, align 16
  %mok327 = icmp eq i128 %m327, 18446744073709551616
  %ok327 = and i1 %rok327, %mok327
  call void @check(i1 %ok327, ptr @cas_ok_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r328 = call i1 @cas_ok(ptr @cell, i128 1267650600246676145570412756992, i128 1512366075204170947332355369683137040)
  %rok328 = icmp eq i1 %r328, false
  %m328 = load i128, ptr @cell, align 16
  %mok328 = icmp eq i128 %m328, 18446744073709551616
  %ok328 = and i1 %rok328, %mok328
  call void @check(i1 %ok328, ptr @cas_ok_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r329 = call i1 @cas_ok(ptr @cell, i128 18446744073709551615, i128 -1)
  %rok329 = icmp eq i1 %r329, true
  %m329 = load i128, ptr @cell, align 16
  %mok329 = icmp eq i128 %m329, -1
  %ok329 = and i1 %rok329, %mok329
  call void @check(i1 %ok329, ptr @cas_ok_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r330 = call i1 @cas_ok(ptr @cell, i128 18446744073709551615, i128 1512366075204170947332355369683137040)
  %rok330 = icmp eq i1 %r330, true
  %m330 = load i128, ptr @cell, align 16
  %mok330 = icmp eq i128 %m330, 1512366075204170947332355369683137040
  %ok330 = and i1 %rok330, %mok330
  call void @check(i1 %ok330, ptr @cas_ok_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r331 = call i1 @cas_ok(ptr @cell, i128 18446744073709551614, i128 -1)
  %rok331 = icmp eq i1 %r331, false
  %m331 = load i128, ptr @cell, align 16
  %mok331 = icmp eq i128 %m331, 18446744073709551615
  %ok331 = and i1 %rok331, %mok331
  call void @check(i1 %ok331, ptr @cas_ok_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r332 = call i1 @cas_ok(ptr @cell, i128 18446744073709551614, i128 1512366075204170947332355369683137040)
  %rok332 = icmp eq i1 %r332, false
  %m332 = load i128, ptr @cell, align 16
  %mok332 = icmp eq i128 %m332, 18446744073709551615
  %ok332 = and i1 %rok332, %mok332
  call void @check(i1 %ok332, ptr @cas_ok_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r333 = call i1 @cas_ok(ptr @cell, i128 1267650600246676145570412756991, i128 -1)
  %rok333 = icmp eq i1 %r333, false
  %m333 = load i128, ptr @cell, align 16
  %mok333 = icmp eq i128 %m333, 18446744073709551615
  %ok333 = and i1 %rok333, %mok333
  call void @check(i1 %ok333, ptr @cas_ok_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r334 = call i1 @cas_ok(ptr @cell, i128 1267650600246676145570412756991, i128 1512366075204170947332355369683137040)
  %rok334 = icmp eq i1 %r334, false
  %m334 = load i128, ptr @cell, align 16
  %mok334 = icmp eq i128 %m334, 18446744073709551615
  %ok334 = and i1 %rok334, %mok334
  call void @check(i1 %ok334, ptr @cas_ok_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r335 = call i1 @cas_ok(ptr @cell, i128 -170141183460469231731687303715884105728, i128 -1)
  %rok335 = icmp eq i1 %r335, true
  %m335 = load i128, ptr @cell, align 16
  %mok335 = icmp eq i128 %m335, -1
  %ok335 = and i1 %rok335, %mok335
  call void @check(i1 %ok335, ptr @cas_ok_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r336 = call i1 @cas_ok(ptr @cell, i128 -170141183460469231731687303715884105728, i128 1512366075204170947332355369683137040)
  %rok336 = icmp eq i1 %r336, true
  %m336 = load i128, ptr @cell, align 16
  %mok336 = icmp eq i128 %m336, 1512366075204170947332355369683137040
  %ok336 = and i1 %rok336, %mok336
  call void @check(i1 %ok336, ptr @cas_ok_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r337 = call i1 @cas_ok(ptr @cell, i128 -170141183460469231731687303715884105727, i128 -1)
  %rok337 = icmp eq i1 %r337, false
  %m337 = load i128, ptr @cell, align 16
  %mok337 = icmp eq i128 %m337, -170141183460469231731687303715884105728
  %ok337 = and i1 %rok337, %mok337
  call void @check(i1 %ok337, ptr @cas_ok_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r338 = call i1 @cas_ok(ptr @cell, i128 -170141183460469231731687303715884105727, i128 1512366075204170947332355369683137040)
  %rok338 = icmp eq i1 %r338, false
  %m338 = load i128, ptr @cell, align 16
  %mok338 = icmp eq i128 %m338, -170141183460469231731687303715884105728
  %ok338 = and i1 %rok338, %mok338
  call void @check(i1 %ok338, ptr @cas_ok_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r339 = call i1 @cas_ok(ptr @cell, i128 -170141182192818631503457902219180900352, i128 -1)
  %rok339 = icmp eq i1 %r339, false
  %m339 = load i128, ptr @cell, align 16
  %mok339 = icmp eq i128 %m339, -170141183460469231731687303715884105728
  %ok339 = and i1 %rok339, %mok339
  call void @check(i1 %ok339, ptr @cas_ok_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r340 = call i1 @cas_ok(ptr @cell, i128 -170141182192818631503457902219180900352, i128 1512366075204170947332355369683137040)
  %rok340 = icmp eq i1 %r340, false
  %m340 = load i128, ptr @cell, align 16
  %mok340 = icmp eq i128 %m340, -170141183460469231731687303715884105728
  %ok340 = and i1 %rok340, %mok340
  call void @check(i1 %ok340, ptr @cas_ok_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r341 = call i1 @cas_ok(ptr @cell, i128 170141183460469231731687303715884105727, i128 -1)
  %rok341 = icmp eq i1 %r341, true
  %m341 = load i128, ptr @cell, align 16
  %mok341 = icmp eq i128 %m341, -1
  %ok341 = and i1 %rok341, %mok341
  call void @check(i1 %ok341, ptr @cas_ok_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r342 = call i1 @cas_ok(ptr @cell, i128 170141183460469231731687303715884105727, i128 1512366075204170947332355369683137040)
  %rok342 = icmp eq i1 %r342, true
  %m342 = load i128, ptr @cell, align 16
  %mok342 = icmp eq i128 %m342, 1512366075204170947332355369683137040
  %ok342 = and i1 %rok342, %mok342
  call void @check(i1 %ok342, ptr @cas_ok_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r343 = call i1 @cas_ok(ptr @cell, i128 170141183460469231731687303715884105726, i128 -1)
  %rok343 = icmp eq i1 %r343, false
  %m343 = load i128, ptr @cell, align 16
  %mok343 = icmp eq i128 %m343, 170141183460469231731687303715884105727
  %ok343 = and i1 %rok343, %mok343
  call void @check(i1 %ok343, ptr @cas_ok_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r344 = call i1 @cas_ok(ptr @cell, i128 170141183460469231731687303715884105726, i128 1512366075204170947332355369683137040)
  %rok344 = icmp eq i1 %r344, false
  %m344 = load i128, ptr @cell, align 16
  %mok344 = icmp eq i128 %m344, 170141183460469231731687303715884105727
  %ok344 = and i1 %rok344, %mok344
  call void @check(i1 %ok344, ptr @cas_ok_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r345 = call i1 @cas_ok(ptr @cell, i128 170141182192818631503457902219180900351, i128 -1)
  %rok345 = icmp eq i1 %r345, false
  %m345 = load i128, ptr @cell, align 16
  %mok345 = icmp eq i128 %m345, 170141183460469231731687303715884105727
  %ok345 = and i1 %rok345, %mok345
  call void @check(i1 %ok345, ptr @cas_ok_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r346 = call i1 @cas_ok(ptr @cell, i128 170141182192818631503457902219180900351, i128 1512366075204170947332355369683137040)
  %rok346 = icmp eq i1 %r346, false
  %m346 = load i128, ptr @cell, align 16
  %mok346 = icmp eq i128 %m346, 170141183460469231731687303715884105727
  %ok346 = and i1 %rok346, %mok346
  call void @check(i1 %ok346, ptr @cas_ok_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r347 = call i1 @cas_ok(ptr @cell, i128 1512366075204170947332355369683137040, i128 -1)
  %rok347 = icmp eq i1 %r347, true
  %m347 = load i128, ptr @cell, align 16
  %mok347 = icmp eq i128 %m347, -1
  %ok347 = and i1 %rok347, %mok347
  call void @check(i1 %ok347, ptr @cas_ok_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r348 = call i1 @cas_ok(ptr @cell, i128 1512366075204170947332355369683137040, i128 1512366075204170947332355369683137040)
  %rok348 = icmp eq i1 %r348, true
  %m348 = load i128, ptr @cell, align 16
  %mok348 = icmp eq i128 %m348, 1512366075204170947332355369683137040
  %ok348 = and i1 %rok348, %mok348
  call void @check(i1 %ok348, ptr @cas_ok_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r349 = call i1 @cas_ok(ptr @cell, i128 1512366075204170947332355369683137041, i128 -1)
  %rok349 = icmp eq i1 %r349, false
  %m349 = load i128, ptr @cell, align 16
  %mok349 = icmp eq i128 %m349, 1512366075204170947332355369683137040
  %ok349 = and i1 %rok349, %mok349
  call void @check(i1 %ok349, ptr @cas_ok_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r350 = call i1 @cas_ok(ptr @cell, i128 1512366075204170947332355369683137041, i128 1512366075204170947332355369683137040)
  %rok350 = icmp eq i1 %r350, false
  %m350 = load i128, ptr @cell, align 16
  %mok350 = icmp eq i128 %m350, 1512366075204170947332355369683137040
  %ok350 = and i1 %rok350, %mok350
  call void @check(i1 %ok350, ptr @cas_ok_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r351 = call i1 @cas_ok(ptr @cell, i128 1512367342854771175561756866386342416, i128 -1)
  %rok351 = icmp eq i1 %r351, false
  %m351 = load i128, ptr @cell, align 16
  %mok351 = icmp eq i128 %m351, 1512366075204170947332355369683137040
  %ok351 = and i1 %rok351, %mok351
  call void @check(i1 %ok351, ptr @cas_ok_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r352 = call i1 @cas_ok(ptr @cell, i128 1512367342854771175561756866386342416, i128 1512366075204170947332355369683137040)
  %rok352 = icmp eq i1 %r352, false
  %m352 = load i128, ptr @cell, align 16
  %mok352 = icmp eq i128 %m352, 1512366075204170947332355369683137040
  %ok352 = and i1 %rok352, %mok352
  call void @check(i1 %ok352, ptr @cas_ok_name)
  store i128 0, ptr @cell, align 16
  %r353 = call i32 @cas_weak_branch(ptr @cell, i128 0, i128 -1)
  %rok353 = icmp eq i32 %r353, 1
  %m353 = load i128, ptr @cell, align 16
  %mok353 = icmp eq i128 %m353, -1
  %ok353 = and i1 %rok353, %mok353
  call void @check(i1 %ok353, ptr @cas_weak_branch_name)
  store i128 0, ptr @cell, align 16
  %r354 = call i32 @cas_weak_branch(ptr @cell, i128 0, i128 1512366075204170947332355369683137040)
  %rok354 = icmp eq i32 %r354, 1
  %m354 = load i128, ptr @cell, align 16
  %mok354 = icmp eq i128 %m354, 1512366075204170947332355369683137040
  %ok354 = and i1 %rok354, %mok354
  call void @check(i1 %ok354, ptr @cas_weak_branch_name)
  store i128 0, ptr @cell, align 16
  %r355 = call i32 @cas_weak_branch(ptr @cell, i128 1, i128 -1)
  %rok355 = icmp eq i32 %r355, 2
  %m355 = load i128, ptr @cell, align 16
  %mok355 = icmp eq i128 %m355, 0
  %ok355 = and i1 %rok355, %mok355
  call void @check(i1 %ok355, ptr @cas_weak_branch_name)
  store i128 0, ptr @cell, align 16
  %r356 = call i32 @cas_weak_branch(ptr @cell, i128 1, i128 1512366075204170947332355369683137040)
  %rok356 = icmp eq i32 %r356, 2
  %m356 = load i128, ptr @cell, align 16
  %mok356 = icmp eq i128 %m356, 0
  %ok356 = and i1 %rok356, %mok356
  call void @check(i1 %ok356, ptr @cas_weak_branch_name)
  store i128 0, ptr @cell, align 16
  %r357 = call i32 @cas_weak_branch(ptr @cell, i128 1267650600228229401496703205376, i128 -1)
  %rok357 = icmp eq i32 %r357, 2
  %m357 = load i128, ptr @cell, align 16
  %mok357 = icmp eq i128 %m357, 0
  %ok357 = and i1 %rok357, %mok357
  call void @check(i1 %ok357, ptr @cas_weak_branch_name)
  store i128 0, ptr @cell, align 16
  %r358 = call i32 @cas_weak_branch(ptr @cell, i128 1267650600228229401496703205376, i128 1512366075204170947332355369683137040)
  %rok358 = icmp eq i32 %r358, 2
  %m358 = load i128, ptr @cell, align 16
  %mok358 = icmp eq i128 %m358, 0
  %ok358 = and i1 %rok358, %mok358
  call void @check(i1 %ok358, ptr @cas_weak_branch_name)
  store i128 1, ptr @cell, align 16
  %r359 = call i32 @cas_weak_branch(ptr @cell, i128 1, i128 -1)
  %rok359 = icmp eq i32 %r359, 1
  %m359 = load i128, ptr @cell, align 16
  %mok359 = icmp eq i128 %m359, -1
  %ok359 = and i1 %rok359, %mok359
  call void @check(i1 %ok359, ptr @cas_weak_branch_name)
  store i128 1, ptr @cell, align 16
  %r360 = call i32 @cas_weak_branch(ptr @cell, i128 1, i128 1512366075204170947332355369683137040)
  %rok360 = icmp eq i32 %r360, 1
  %m360 = load i128, ptr @cell, align 16
  %mok360 = icmp eq i128 %m360, 1512366075204170947332355369683137040
  %ok360 = and i1 %rok360, %mok360
  call void @check(i1 %ok360, ptr @cas_weak_branch_name)
  store i128 1, ptr @cell, align 16
  %r361 = call i32 @cas_weak_branch(ptr @cell, i128 0, i128 -1)
  %rok361 = icmp eq i32 %r361, 2
  %m361 = load i128, ptr @cell, align 16
  %mok361 = icmp eq i128 %m361, 1
  %ok361 = and i1 %rok361, %mok361
  call void @check(i1 %ok361, ptr @cas_weak_branch_name)
  store i128 1, ptr @cell, align 16
  %r362 = call i32 @cas_weak_branch(ptr @cell, i128 0, i128 1512366075204170947332355369683137040)
  %rok362 = icmp eq i32 %r362, 2
  %m362 = load i128, ptr @cell, align 16
  %mok362 = icmp eq i128 %m362, 1
  %ok362 = and i1 %rok362, %mok362
  call void @check(i1 %ok362, ptr @cas_weak_branch_name)
  store i128 1, ptr @cell, align 16
  %r363 = call i32 @cas_weak_branch(ptr @cell, i128 1267650600228229401496703205377, i128 -1)
  %rok363 = icmp eq i32 %r363, 2
  %m363 = load i128, ptr @cell, align 16
  %mok363 = icmp eq i128 %m363, 1
  %ok363 = and i1 %rok363, %mok363
  call void @check(i1 %ok363, ptr @cas_weak_branch_name)
  store i128 1, ptr @cell, align 16
  %r364 = call i32 @cas_weak_branch(ptr @cell, i128 1267650600228229401496703205377, i128 1512366075204170947332355369683137040)
  %rok364 = icmp eq i32 %r364, 2
  %m364 = load i128, ptr @cell, align 16
  %mok364 = icmp eq i128 %m364, 1
  %ok364 = and i1 %rok364, %mok364
  call void @check(i1 %ok364, ptr @cas_weak_branch_name)
  store i128 -1, ptr @cell, align 16
  %r365 = call i32 @cas_weak_branch(ptr @cell, i128 -1, i128 -1)
  %rok365 = icmp eq i32 %r365, 1
  %m365 = load i128, ptr @cell, align 16
  %mok365 = icmp eq i128 %m365, -1
  %ok365 = and i1 %rok365, %mok365
  call void @check(i1 %ok365, ptr @cas_weak_branch_name)
  store i128 -1, ptr @cell, align 16
  %r366 = call i32 @cas_weak_branch(ptr @cell, i128 -1, i128 1512366075204170947332355369683137040)
  %rok366 = icmp eq i32 %r366, 1
  %m366 = load i128, ptr @cell, align 16
  %mok366 = icmp eq i128 %m366, 1512366075204170947332355369683137040
  %ok366 = and i1 %rok366, %mok366
  call void @check(i1 %ok366, ptr @cas_weak_branch_name)
  store i128 -1, ptr @cell, align 16
  %r367 = call i32 @cas_weak_branch(ptr @cell, i128 -2, i128 -1)
  %rok367 = icmp eq i32 %r367, 2
  %m367 = load i128, ptr @cell, align 16
  %mok367 = icmp eq i128 %m367, -1
  %ok367 = and i1 %rok367, %mok367
  call void @check(i1 %ok367, ptr @cas_weak_branch_name)
  store i128 -1, ptr @cell, align 16
  %r368 = call i32 @cas_weak_branch(ptr @cell, i128 -2, i128 1512366075204170947332355369683137040)
  %rok368 = icmp eq i32 %r368, 2
  %m368 = load i128, ptr @cell, align 16
  %mok368 = icmp eq i128 %m368, -1
  %ok368 = and i1 %rok368, %mok368
  call void @check(i1 %ok368, ptr @cas_weak_branch_name)
  store i128 -1, ptr @cell, align 16
  %r369 = call i32 @cas_weak_branch(ptr @cell, i128 -1267650600228229401496703205377, i128 -1)
  %rok369 = icmp eq i32 %r369, 2
  %m369 = load i128, ptr @cell, align 16
  %mok369 = icmp eq i128 %m369, -1
  %ok369 = and i1 %rok369, %mok369
  call void @check(i1 %ok369, ptr @cas_weak_branch_name)
  store i128 -1, ptr @cell, align 16
  %r370 = call i32 @cas_weak_branch(ptr @cell, i128 -1267650600228229401496703205377, i128 1512366075204170947332355369683137040)
  %rok370 = icmp eq i32 %r370, 2
  %m370 = load i128, ptr @cell, align 16
  %mok370 = icmp eq i128 %m370, -1
  %ok370 = and i1 %rok370, %mok370
  call void @check(i1 %ok370, ptr @cas_weak_branch_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r371 = call i32 @cas_weak_branch(ptr @cell, i128 18446744073709551616, i128 -1)
  %rok371 = icmp eq i32 %r371, 1
  %m371 = load i128, ptr @cell, align 16
  %mok371 = icmp eq i128 %m371, -1
  %ok371 = and i1 %rok371, %mok371
  call void @check(i1 %ok371, ptr @cas_weak_branch_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r372 = call i32 @cas_weak_branch(ptr @cell, i128 18446744073709551616, i128 1512366075204170947332355369683137040)
  %rok372 = icmp eq i32 %r372, 1
  %m372 = load i128, ptr @cell, align 16
  %mok372 = icmp eq i128 %m372, 1512366075204170947332355369683137040
  %ok372 = and i1 %rok372, %mok372
  call void @check(i1 %ok372, ptr @cas_weak_branch_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r373 = call i32 @cas_weak_branch(ptr @cell, i128 18446744073709551617, i128 -1)
  %rok373 = icmp eq i32 %r373, 2
  %m373 = load i128, ptr @cell, align 16
  %mok373 = icmp eq i128 %m373, 18446744073709551616
  %ok373 = and i1 %rok373, %mok373
  call void @check(i1 %ok373, ptr @cas_weak_branch_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r374 = call i32 @cas_weak_branch(ptr @cell, i128 18446744073709551617, i128 1512366075204170947332355369683137040)
  %rok374 = icmp eq i32 %r374, 2
  %m374 = load i128, ptr @cell, align 16
  %mok374 = icmp eq i128 %m374, 18446744073709551616
  %ok374 = and i1 %rok374, %mok374
  call void @check(i1 %ok374, ptr @cas_weak_branch_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r375 = call i32 @cas_weak_branch(ptr @cell, i128 1267650600246676145570412756992, i128 -1)
  %rok375 = icmp eq i32 %r375, 2
  %m375 = load i128, ptr @cell, align 16
  %mok375 = icmp eq i128 %m375, 18446744073709551616
  %ok375 = and i1 %rok375, %mok375
  call void @check(i1 %ok375, ptr @cas_weak_branch_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r376 = call i32 @cas_weak_branch(ptr @cell, i128 1267650600246676145570412756992, i128 1512366075204170947332355369683137040)
  %rok376 = icmp eq i32 %r376, 2
  %m376 = load i128, ptr @cell, align 16
  %mok376 = icmp eq i128 %m376, 18446744073709551616
  %ok376 = and i1 %rok376, %mok376
  call void @check(i1 %ok376, ptr @cas_weak_branch_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r377 = call i32 @cas_weak_branch(ptr @cell, i128 18446744073709551615, i128 -1)
  %rok377 = icmp eq i32 %r377, 1
  %m377 = load i128, ptr @cell, align 16
  %mok377 = icmp eq i128 %m377, -1
  %ok377 = and i1 %rok377, %mok377
  call void @check(i1 %ok377, ptr @cas_weak_branch_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r378 = call i32 @cas_weak_branch(ptr @cell, i128 18446744073709551615, i128 1512366075204170947332355369683137040)
  %rok378 = icmp eq i32 %r378, 1
  %m378 = load i128, ptr @cell, align 16
  %mok378 = icmp eq i128 %m378, 1512366075204170947332355369683137040
  %ok378 = and i1 %rok378, %mok378
  call void @check(i1 %ok378, ptr @cas_weak_branch_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r379 = call i32 @cas_weak_branch(ptr @cell, i128 18446744073709551614, i128 -1)
  %rok379 = icmp eq i32 %r379, 2
  %m379 = load i128, ptr @cell, align 16
  %mok379 = icmp eq i128 %m379, 18446744073709551615
  %ok379 = and i1 %rok379, %mok379
  call void @check(i1 %ok379, ptr @cas_weak_branch_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r380 = call i32 @cas_weak_branch(ptr @cell, i128 18446744073709551614, i128 1512366075204170947332355369683137040)
  %rok380 = icmp eq i32 %r380, 2
  %m380 = load i128, ptr @cell, align 16
  %mok380 = icmp eq i128 %m380, 18446744073709551615
  %ok380 = and i1 %rok380, %mok380
  call void @check(i1 %ok380, ptr @cas_weak_branch_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r381 = call i32 @cas_weak_branch(ptr @cell, i128 1267650600246676145570412756991, i128 -1)
  %rok381 = icmp eq i32 %r381, 2
  %m381 = load i128, ptr @cell, align 16
  %mok381 = icmp eq i128 %m381, 18446744073709551615
  %ok381 = and i1 %rok381, %mok381
  call void @check(i1 %ok381, ptr @cas_weak_branch_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r382 = call i32 @cas_weak_branch(ptr @cell, i128 1267650600246676145570412756991, i128 1512366075204170947332355369683137040)
  %rok382 = icmp eq i32 %r382, 2
  %m382 = load i128, ptr @cell, align 16
  %mok382 = icmp eq i128 %m382, 18446744073709551615
  %ok382 = and i1 %rok382, %mok382
  call void @check(i1 %ok382, ptr @cas_weak_branch_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r383 = call i32 @cas_weak_branch(ptr @cell, i128 -170141183460469231731687303715884105728, i128 -1)
  %rok383 = icmp eq i32 %r383, 1
  %m383 = load i128, ptr @cell, align 16
  %mok383 = icmp eq i128 %m383, -1
  %ok383 = and i1 %rok383, %mok383
  call void @check(i1 %ok383, ptr @cas_weak_branch_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r384 = call i32 @cas_weak_branch(ptr @cell, i128 -170141183460469231731687303715884105728, i128 1512366075204170947332355369683137040)
  %rok384 = icmp eq i32 %r384, 1
  %m384 = load i128, ptr @cell, align 16
  %mok384 = icmp eq i128 %m384, 1512366075204170947332355369683137040
  %ok384 = and i1 %rok384, %mok384
  call void @check(i1 %ok384, ptr @cas_weak_branch_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r385 = call i32 @cas_weak_branch(ptr @cell, i128 -170141183460469231731687303715884105727, i128 -1)
  %rok385 = icmp eq i32 %r385, 2
  %m385 = load i128, ptr @cell, align 16
  %mok385 = icmp eq i128 %m385, -170141183460469231731687303715884105728
  %ok385 = and i1 %rok385, %mok385
  call void @check(i1 %ok385, ptr @cas_weak_branch_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r386 = call i32 @cas_weak_branch(ptr @cell, i128 -170141183460469231731687303715884105727, i128 1512366075204170947332355369683137040)
  %rok386 = icmp eq i32 %r386, 2
  %m386 = load i128, ptr @cell, align 16
  %mok386 = icmp eq i128 %m386, -170141183460469231731687303715884105728
  %ok386 = and i1 %rok386, %mok386
  call void @check(i1 %ok386, ptr @cas_weak_branch_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r387 = call i32 @cas_weak_branch(ptr @cell, i128 -170141182192818631503457902219180900352, i128 -1)
  %rok387 = icmp eq i32 %r387, 2
  %m387 = load i128, ptr @cell, align 16
  %mok387 = icmp eq i128 %m387, -170141183460469231731687303715884105728
  %ok387 = and i1 %rok387, %mok387
  call void @check(i1 %ok387, ptr @cas_weak_branch_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r388 = call i32 @cas_weak_branch(ptr @cell, i128 -170141182192818631503457902219180900352, i128 1512366075204170947332355369683137040)
  %rok388 = icmp eq i32 %r388, 2
  %m388 = load i128, ptr @cell, align 16
  %mok388 = icmp eq i128 %m388, -170141183460469231731687303715884105728
  %ok388 = and i1 %rok388, %mok388
  call void @check(i1 %ok388, ptr @cas_weak_branch_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r389 = call i32 @cas_weak_branch(ptr @cell, i128 170141183460469231731687303715884105727, i128 -1)
  %rok389 = icmp eq i32 %r389, 1
  %m389 = load i128, ptr @cell, align 16
  %mok389 = icmp eq i128 %m389, -1
  %ok389 = and i1 %rok389, %mok389
  call void @check(i1 %ok389, ptr @cas_weak_branch_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r390 = call i32 @cas_weak_branch(ptr @cell, i128 170141183460469231731687303715884105727, i128 1512366075204170947332355369683137040)
  %rok390 = icmp eq i32 %r390, 1
  %m390 = load i128, ptr @cell, align 16
  %mok390 = icmp eq i128 %m390, 1512366075204170947332355369683137040
  %ok390 = and i1 %rok390, %mok390
  call void @check(i1 %ok390, ptr @cas_weak_branch_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r391 = call i32 @cas_weak_branch(ptr @cell, i128 170141183460469231731687303715884105726, i128 -1)
  %rok391 = icmp eq i32 %r391, 2
  %m391 = load i128, ptr @cell, align 16
  %mok391 = icmp eq i128 %m391, 170141183460469231731687303715884105727
  %ok391 = and i1 %rok391, %mok391
  call void @check(i1 %ok391, ptr @cas_weak_branch_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r392 = call i32 @cas_weak_branch(ptr @cell, i128 170141183460469231731687303715884105726, i128 1512366075204170947332355369683137040)
  %rok392 = icmp eq i32 %r392, 2
  %m392 = load i128, ptr @cell, align 16
  %mok392 = icmp eq i128 %m392, 170141183460469231731687303715884105727
  %ok392 = and i1 %rok392, %mok392
  call void @check(i1 %ok392, ptr @cas_weak_branch_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r393 = call i32 @cas_weak_branch(ptr @cell, i128 170141182192818631503457902219180900351, i128 -1)
  %rok393 = icmp eq i32 %r393, 2
  %m393 = load i128, ptr @cell, align 16
  %mok393 = icmp eq i128 %m393, 170141183460469231731687303715884105727
  %ok393 = and i1 %rok393, %mok393
  call void @check(i1 %ok393, ptr @cas_weak_branch_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r394 = call i32 @cas_weak_branch(ptr @cell, i128 170141182192818631503457902219180900351, i128 1512366075204170947332355369683137040)
  %rok394 = icmp eq i32 %r394, 2
  %m394 = load i128, ptr @cell, align 16
  %mok394 = icmp eq i128 %m394, 170141183460469231731687303715884105727
  %ok394 = and i1 %rok394, %mok394
  call void @check(i1 %ok394, ptr @cas_weak_branch_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r395 = call i32 @cas_weak_branch(ptr @cell, i128 1512366075204170947332355369683137040, i128 -1)
  %rok395 = icmp eq i32 %r395, 1
  %m395 = load i128, ptr @cell, align 16
  %mok395 = icmp eq i128 %m395, -1
  %ok395 = and i1 %rok395, %mok395
  call void @check(i1 %ok395, ptr @cas_weak_branch_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r396 = call i32 @cas_weak_branch(ptr @cell, i128 1512366075204170947332355369683137040, i128 1512366075204170947332355369683137040)
  %rok396 = icmp eq i32 %r396, 1
  %m396 = load i128, ptr @cell, align 16
  %mok396 = icmp eq i128 %m396, 1512366075204170947332355369683137040
  %ok396 = and i1 %rok396, %mok396
  call void @check(i1 %ok396, ptr @cas_weak_branch_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r397 = call i32 @cas_weak_branch(ptr @cell, i128 1512366075204170947332355369683137041, i128 -1)
  %rok397 = icmp eq i32 %r397, 2
  %m397 = load i128, ptr @cell, align 16
  %mok397 = icmp eq i128 %m397, 1512366075204170947332355369683137040
  %ok397 = and i1 %rok397, %mok397
  call void @check(i1 %ok397, ptr @cas_weak_branch_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r398 = call i32 @cas_weak_branch(ptr @cell, i128 1512366075204170947332355369683137041, i128 1512366075204170947332355369683137040)
  %rok398 = icmp eq i32 %r398, 2
  %m398 = load i128, ptr @cell, align 16
  %mok398 = icmp eq i128 %m398, 1512366075204170947332355369683137040
  %ok398 = and i1 %rok398, %mok398
  call void @check(i1 %ok398, ptr @cas_weak_branch_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r399 = call i32 @cas_weak_branch(ptr @cell, i128 1512367342854771175561756866386342416, i128 -1)
  %rok399 = icmp eq i32 %r399, 2
  %m399 = load i128, ptr @cell, align 16
  %mok399 = icmp eq i128 %m399, 1512366075204170947332355369683137040
  %ok399 = and i1 %rok399, %mok399
  call void @check(i1 %ok399, ptr @cas_weak_branch_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r400 = call i32 @cas_weak_branch(ptr @cell, i128 1512367342854771175561756866386342416, i128 1512366075204170947332355369683137040)
  %rok400 = icmp eq i32 %r400, 2
  %m400 = load i128, ptr @cell, align 16
  %mok400 = icmp eq i128 %m400, 1512366075204170947332355369683137040
  %ok400 = and i1 %rok400, %mok400
  call void @check(i1 %ok400, ptr @cas_weak_branch_name)
  store i128 0, ptr @cell, align 16
  %r401 = call i128 @rmw_xchg(ptr @cell, i128 0)
  %rok401 = icmp eq i128 %r401, 0
  %m401 = load i128, ptr @cell, align 16
  %mok401 = icmp eq i128 %m401, 0
  %ok401 = and i1 %rok401, %mok401
  call void @check(i1 %ok401, ptr @rmw_xchg_name)
  store i128 0, ptr @cell, align 16
  %r402 = call i128 @rmw_xchg(ptr @cell, i128 1)
  %rok402 = icmp eq i128 %r402, 0
  %m402 = load i128, ptr @cell, align 16
  %mok402 = icmp eq i128 %m402, 1
  %ok402 = and i1 %rok402, %mok402
  call void @check(i1 %ok402, ptr @rmw_xchg_name)
  store i128 0, ptr @cell, align 16
  %r403 = call i128 @rmw_xchg(ptr @cell, i128 -1)
  %rok403 = icmp eq i128 %r403, 0
  %m403 = load i128, ptr @cell, align 16
  %mok403 = icmp eq i128 %m403, -1
  %ok403 = and i1 %rok403, %mok403
  call void @check(i1 %ok403, ptr @rmw_xchg_name)
  store i128 0, ptr @cell, align 16
  %r404 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551616)
  %rok404 = icmp eq i128 %r404, 0
  %m404 = load i128, ptr @cell, align 16
  %mok404 = icmp eq i128 %m404, 18446744073709551616
  %ok404 = and i1 %rok404, %mok404
  call void @check(i1 %ok404, ptr @rmw_xchg_name)
  store i128 0, ptr @cell, align 16
  %r405 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551615)
  %rok405 = icmp eq i128 %r405, 0
  %m405 = load i128, ptr @cell, align 16
  %mok405 = icmp eq i128 %m405, 18446744073709551615
  %ok405 = and i1 %rok405, %mok405
  call void @check(i1 %ok405, ptr @rmw_xchg_name)
  store i128 0, ptr @cell, align 16
  %r406 = call i128 @rmw_xchg(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok406 = icmp eq i128 %r406, 0
  %m406 = load i128, ptr @cell, align 16
  %mok406 = icmp eq i128 %m406, -170141183460469231731687303715884105728
  %ok406 = and i1 %rok406, %mok406
  call void @check(i1 %ok406, ptr @rmw_xchg_name)
  store i128 0, ptr @cell, align 16
  %r407 = call i128 @rmw_xchg(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok407 = icmp eq i128 %r407, 0
  %m407 = load i128, ptr @cell, align 16
  %mok407 = icmp eq i128 %m407, 170141183460469231731687303715884105727
  %ok407 = and i1 %rok407, %mok407
  call void @check(i1 %ok407, ptr @rmw_xchg_name)
  store i128 0, ptr @cell, align 16
  %r408 = call i128 @rmw_xchg(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok408 = icmp eq i128 %r408, 0
  %m408 = load i128, ptr @cell, align 16
  %mok408 = icmp eq i128 %m408, 1512366075204170947332355369683137040
  %ok408 = and i1 %rok408, %mok408
  call void @check(i1 %ok408, ptr @rmw_xchg_name)
  store i128 1, ptr @cell, align 16
  %r409 = call i128 @rmw_xchg(ptr @cell, i128 0)
  %rok409 = icmp eq i128 %r409, 1
  %m409 = load i128, ptr @cell, align 16
  %mok409 = icmp eq i128 %m409, 0
  %ok409 = and i1 %rok409, %mok409
  call void @check(i1 %ok409, ptr @rmw_xchg_name)
  store i128 1, ptr @cell, align 16
  %r410 = call i128 @rmw_xchg(ptr @cell, i128 1)
  %rok410 = icmp eq i128 %r410, 1
  %m410 = load i128, ptr @cell, align 16
  %mok410 = icmp eq i128 %m410, 1
  %ok410 = and i1 %rok410, %mok410
  call void @check(i1 %ok410, ptr @rmw_xchg_name)
  store i128 1, ptr @cell, align 16
  %r411 = call i128 @rmw_xchg(ptr @cell, i128 -1)
  %rok411 = icmp eq i128 %r411, 1
  %m411 = load i128, ptr @cell, align 16
  %mok411 = icmp eq i128 %m411, -1
  %ok411 = and i1 %rok411, %mok411
  call void @check(i1 %ok411, ptr @rmw_xchg_name)
  store i128 1, ptr @cell, align 16
  %r412 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551616)
  %rok412 = icmp eq i128 %r412, 1
  %m412 = load i128, ptr @cell, align 16
  %mok412 = icmp eq i128 %m412, 18446744073709551616
  %ok412 = and i1 %rok412, %mok412
  call void @check(i1 %ok412, ptr @rmw_xchg_name)
  store i128 1, ptr @cell, align 16
  %r413 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551615)
  %rok413 = icmp eq i128 %r413, 1
  %m413 = load i128, ptr @cell, align 16
  %mok413 = icmp eq i128 %m413, 18446744073709551615
  %ok413 = and i1 %rok413, %mok413
  call void @check(i1 %ok413, ptr @rmw_xchg_name)
  store i128 1, ptr @cell, align 16
  %r414 = call i128 @rmw_xchg(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok414 = icmp eq i128 %r414, 1
  %m414 = load i128, ptr @cell, align 16
  %mok414 = icmp eq i128 %m414, -170141183460469231731687303715884105728
  %ok414 = and i1 %rok414, %mok414
  call void @check(i1 %ok414, ptr @rmw_xchg_name)
  store i128 1, ptr @cell, align 16
  %r415 = call i128 @rmw_xchg(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok415 = icmp eq i128 %r415, 1
  %m415 = load i128, ptr @cell, align 16
  %mok415 = icmp eq i128 %m415, 170141183460469231731687303715884105727
  %ok415 = and i1 %rok415, %mok415
  call void @check(i1 %ok415, ptr @rmw_xchg_name)
  store i128 1, ptr @cell, align 16
  %r416 = call i128 @rmw_xchg(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok416 = icmp eq i128 %r416, 1
  %m416 = load i128, ptr @cell, align 16
  %mok416 = icmp eq i128 %m416, 1512366075204170947332355369683137040
  %ok416 = and i1 %rok416, %mok416
  call void @check(i1 %ok416, ptr @rmw_xchg_name)
  store i128 -1, ptr @cell, align 16
  %r417 = call i128 @rmw_xchg(ptr @cell, i128 0)
  %rok417 = icmp eq i128 %r417, -1
  %m417 = load i128, ptr @cell, align 16
  %mok417 = icmp eq i128 %m417, 0
  %ok417 = and i1 %rok417, %mok417
  call void @check(i1 %ok417, ptr @rmw_xchg_name)
  store i128 -1, ptr @cell, align 16
  %r418 = call i128 @rmw_xchg(ptr @cell, i128 1)
  %rok418 = icmp eq i128 %r418, -1
  %m418 = load i128, ptr @cell, align 16
  %mok418 = icmp eq i128 %m418, 1
  %ok418 = and i1 %rok418, %mok418
  call void @check(i1 %ok418, ptr @rmw_xchg_name)
  store i128 -1, ptr @cell, align 16
  %r419 = call i128 @rmw_xchg(ptr @cell, i128 -1)
  %rok419 = icmp eq i128 %r419, -1
  %m419 = load i128, ptr @cell, align 16
  %mok419 = icmp eq i128 %m419, -1
  %ok419 = and i1 %rok419, %mok419
  call void @check(i1 %ok419, ptr @rmw_xchg_name)
  store i128 -1, ptr @cell, align 16
  %r420 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551616)
  %rok420 = icmp eq i128 %r420, -1
  %m420 = load i128, ptr @cell, align 16
  %mok420 = icmp eq i128 %m420, 18446744073709551616
  %ok420 = and i1 %rok420, %mok420
  call void @check(i1 %ok420, ptr @rmw_xchg_name)
  store i128 -1, ptr @cell, align 16
  %r421 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551615)
  %rok421 = icmp eq i128 %r421, -1
  %m421 = load i128, ptr @cell, align 16
  %mok421 = icmp eq i128 %m421, 18446744073709551615
  %ok421 = and i1 %rok421, %mok421
  call void @check(i1 %ok421, ptr @rmw_xchg_name)
  store i128 -1, ptr @cell, align 16
  %r422 = call i128 @rmw_xchg(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok422 = icmp eq i128 %r422, -1
  %m422 = load i128, ptr @cell, align 16
  %mok422 = icmp eq i128 %m422, -170141183460469231731687303715884105728
  %ok422 = and i1 %rok422, %mok422
  call void @check(i1 %ok422, ptr @rmw_xchg_name)
  store i128 -1, ptr @cell, align 16
  %r423 = call i128 @rmw_xchg(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok423 = icmp eq i128 %r423, -1
  %m423 = load i128, ptr @cell, align 16
  %mok423 = icmp eq i128 %m423, 170141183460469231731687303715884105727
  %ok423 = and i1 %rok423, %mok423
  call void @check(i1 %ok423, ptr @rmw_xchg_name)
  store i128 -1, ptr @cell, align 16
  %r424 = call i128 @rmw_xchg(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok424 = icmp eq i128 %r424, -1
  %m424 = load i128, ptr @cell, align 16
  %mok424 = icmp eq i128 %m424, 1512366075204170947332355369683137040
  %ok424 = and i1 %rok424, %mok424
  call void @check(i1 %ok424, ptr @rmw_xchg_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r425 = call i128 @rmw_xchg(ptr @cell, i128 0)
  %rok425 = icmp eq i128 %r425, 18446744073709551616
  %m425 = load i128, ptr @cell, align 16
  %mok425 = icmp eq i128 %m425, 0
  %ok425 = and i1 %rok425, %mok425
  call void @check(i1 %ok425, ptr @rmw_xchg_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r426 = call i128 @rmw_xchg(ptr @cell, i128 1)
  %rok426 = icmp eq i128 %r426, 18446744073709551616
  %m426 = load i128, ptr @cell, align 16
  %mok426 = icmp eq i128 %m426, 1
  %ok426 = and i1 %rok426, %mok426
  call void @check(i1 %ok426, ptr @rmw_xchg_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r427 = call i128 @rmw_xchg(ptr @cell, i128 -1)
  %rok427 = icmp eq i128 %r427, 18446744073709551616
  %m427 = load i128, ptr @cell, align 16
  %mok427 = icmp eq i128 %m427, -1
  %ok427 = and i1 %rok427, %mok427
  call void @check(i1 %ok427, ptr @rmw_xchg_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r428 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551616)
  %rok428 = icmp eq i128 %r428, 18446744073709551616
  %m428 = load i128, ptr @cell, align 16
  %mok428 = icmp eq i128 %m428, 18446744073709551616
  %ok428 = and i1 %rok428, %mok428
  call void @check(i1 %ok428, ptr @rmw_xchg_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r429 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551615)
  %rok429 = icmp eq i128 %r429, 18446744073709551616
  %m429 = load i128, ptr @cell, align 16
  %mok429 = icmp eq i128 %m429, 18446744073709551615
  %ok429 = and i1 %rok429, %mok429
  call void @check(i1 %ok429, ptr @rmw_xchg_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r430 = call i128 @rmw_xchg(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok430 = icmp eq i128 %r430, 18446744073709551616
  %m430 = load i128, ptr @cell, align 16
  %mok430 = icmp eq i128 %m430, -170141183460469231731687303715884105728
  %ok430 = and i1 %rok430, %mok430
  call void @check(i1 %ok430, ptr @rmw_xchg_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r431 = call i128 @rmw_xchg(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok431 = icmp eq i128 %r431, 18446744073709551616
  %m431 = load i128, ptr @cell, align 16
  %mok431 = icmp eq i128 %m431, 170141183460469231731687303715884105727
  %ok431 = and i1 %rok431, %mok431
  call void @check(i1 %ok431, ptr @rmw_xchg_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r432 = call i128 @rmw_xchg(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok432 = icmp eq i128 %r432, 18446744073709551616
  %m432 = load i128, ptr @cell, align 16
  %mok432 = icmp eq i128 %m432, 1512366075204170947332355369683137040
  %ok432 = and i1 %rok432, %mok432
  call void @check(i1 %ok432, ptr @rmw_xchg_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r433 = call i128 @rmw_xchg(ptr @cell, i128 0)
  %rok433 = icmp eq i128 %r433, 18446744073709551615
  %m433 = load i128, ptr @cell, align 16
  %mok433 = icmp eq i128 %m433, 0
  %ok433 = and i1 %rok433, %mok433
  call void @check(i1 %ok433, ptr @rmw_xchg_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r434 = call i128 @rmw_xchg(ptr @cell, i128 1)
  %rok434 = icmp eq i128 %r434, 18446744073709551615
  %m434 = load i128, ptr @cell, align 16
  %mok434 = icmp eq i128 %m434, 1
  %ok434 = and i1 %rok434, %mok434
  call void @check(i1 %ok434, ptr @rmw_xchg_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r435 = call i128 @rmw_xchg(ptr @cell, i128 -1)
  %rok435 = icmp eq i128 %r435, 18446744073709551615
  %m435 = load i128, ptr @cell, align 16
  %mok435 = icmp eq i128 %m435, -1
  %ok435 = and i1 %rok435, %mok435
  call void @check(i1 %ok435, ptr @rmw_xchg_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r436 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551616)
  %rok436 = icmp eq i128 %r436, 18446744073709551615
  %m436 = load i128, ptr @cell, align 16
  %mok436 = icmp eq i128 %m436, 18446744073709551616
  %ok436 = and i1 %rok436, %mok436
  call void @check(i1 %ok436, ptr @rmw_xchg_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r437 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551615)
  %rok437 = icmp eq i128 %r437, 18446744073709551615
  %m437 = load i128, ptr @cell, align 16
  %mok437 = icmp eq i128 %m437, 18446744073709551615
  %ok437 = and i1 %rok437, %mok437
  call void @check(i1 %ok437, ptr @rmw_xchg_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r438 = call i128 @rmw_xchg(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok438 = icmp eq i128 %r438, 18446744073709551615
  %m438 = load i128, ptr @cell, align 16
  %mok438 = icmp eq i128 %m438, -170141183460469231731687303715884105728
  %ok438 = and i1 %rok438, %mok438
  call void @check(i1 %ok438, ptr @rmw_xchg_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r439 = call i128 @rmw_xchg(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok439 = icmp eq i128 %r439, 18446744073709551615
  %m439 = load i128, ptr @cell, align 16
  %mok439 = icmp eq i128 %m439, 170141183460469231731687303715884105727
  %ok439 = and i1 %rok439, %mok439
  call void @check(i1 %ok439, ptr @rmw_xchg_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r440 = call i128 @rmw_xchg(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok440 = icmp eq i128 %r440, 18446744073709551615
  %m440 = load i128, ptr @cell, align 16
  %mok440 = icmp eq i128 %m440, 1512366075204170947332355369683137040
  %ok440 = and i1 %rok440, %mok440
  call void @check(i1 %ok440, ptr @rmw_xchg_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r441 = call i128 @rmw_xchg(ptr @cell, i128 0)
  %rok441 = icmp eq i128 %r441, -170141183460469231731687303715884105728
  %m441 = load i128, ptr @cell, align 16
  %mok441 = icmp eq i128 %m441, 0
  %ok441 = and i1 %rok441, %mok441
  call void @check(i1 %ok441, ptr @rmw_xchg_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r442 = call i128 @rmw_xchg(ptr @cell, i128 1)
  %rok442 = icmp eq i128 %r442, -170141183460469231731687303715884105728
  %m442 = load i128, ptr @cell, align 16
  %mok442 = icmp eq i128 %m442, 1
  %ok442 = and i1 %rok442, %mok442
  call void @check(i1 %ok442, ptr @rmw_xchg_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r443 = call i128 @rmw_xchg(ptr @cell, i128 -1)
  %rok443 = icmp eq i128 %r443, -170141183460469231731687303715884105728
  %m443 = load i128, ptr @cell, align 16
  %mok443 = icmp eq i128 %m443, -1
  %ok443 = and i1 %rok443, %mok443
  call void @check(i1 %ok443, ptr @rmw_xchg_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r444 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551616)
  %rok444 = icmp eq i128 %r444, -170141183460469231731687303715884105728
  %m444 = load i128, ptr @cell, align 16
  %mok444 = icmp eq i128 %m444, 18446744073709551616
  %ok444 = and i1 %rok444, %mok444
  call void @check(i1 %ok444, ptr @rmw_xchg_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r445 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551615)
  %rok445 = icmp eq i128 %r445, -170141183460469231731687303715884105728
  %m445 = load i128, ptr @cell, align 16
  %mok445 = icmp eq i128 %m445, 18446744073709551615
  %ok445 = and i1 %rok445, %mok445
  call void @check(i1 %ok445, ptr @rmw_xchg_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r446 = call i128 @rmw_xchg(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok446 = icmp eq i128 %r446, -170141183460469231731687303715884105728
  %m446 = load i128, ptr @cell, align 16
  %mok446 = icmp eq i128 %m446, -170141183460469231731687303715884105728
  %ok446 = and i1 %rok446, %mok446
  call void @check(i1 %ok446, ptr @rmw_xchg_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r447 = call i128 @rmw_xchg(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok447 = icmp eq i128 %r447, -170141183460469231731687303715884105728
  %m447 = load i128, ptr @cell, align 16
  %mok447 = icmp eq i128 %m447, 170141183460469231731687303715884105727
  %ok447 = and i1 %rok447, %mok447
  call void @check(i1 %ok447, ptr @rmw_xchg_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r448 = call i128 @rmw_xchg(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok448 = icmp eq i128 %r448, -170141183460469231731687303715884105728
  %m448 = load i128, ptr @cell, align 16
  %mok448 = icmp eq i128 %m448, 1512366075204170947332355369683137040
  %ok448 = and i1 %rok448, %mok448
  call void @check(i1 %ok448, ptr @rmw_xchg_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r449 = call i128 @rmw_xchg(ptr @cell, i128 0)
  %rok449 = icmp eq i128 %r449, 170141183460469231731687303715884105727
  %m449 = load i128, ptr @cell, align 16
  %mok449 = icmp eq i128 %m449, 0
  %ok449 = and i1 %rok449, %mok449
  call void @check(i1 %ok449, ptr @rmw_xchg_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r450 = call i128 @rmw_xchg(ptr @cell, i128 1)
  %rok450 = icmp eq i128 %r450, 170141183460469231731687303715884105727
  %m450 = load i128, ptr @cell, align 16
  %mok450 = icmp eq i128 %m450, 1
  %ok450 = and i1 %rok450, %mok450
  call void @check(i1 %ok450, ptr @rmw_xchg_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r451 = call i128 @rmw_xchg(ptr @cell, i128 -1)
  %rok451 = icmp eq i128 %r451, 170141183460469231731687303715884105727
  %m451 = load i128, ptr @cell, align 16
  %mok451 = icmp eq i128 %m451, -1
  %ok451 = and i1 %rok451, %mok451
  call void @check(i1 %ok451, ptr @rmw_xchg_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r452 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551616)
  %rok452 = icmp eq i128 %r452, 170141183460469231731687303715884105727
  %m452 = load i128, ptr @cell, align 16
  %mok452 = icmp eq i128 %m452, 18446744073709551616
  %ok452 = and i1 %rok452, %mok452
  call void @check(i1 %ok452, ptr @rmw_xchg_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r453 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551615)
  %rok453 = icmp eq i128 %r453, 170141183460469231731687303715884105727
  %m453 = load i128, ptr @cell, align 16
  %mok453 = icmp eq i128 %m453, 18446744073709551615
  %ok453 = and i1 %rok453, %mok453
  call void @check(i1 %ok453, ptr @rmw_xchg_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r454 = call i128 @rmw_xchg(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok454 = icmp eq i128 %r454, 170141183460469231731687303715884105727
  %m454 = load i128, ptr @cell, align 16
  %mok454 = icmp eq i128 %m454, -170141183460469231731687303715884105728
  %ok454 = and i1 %rok454, %mok454
  call void @check(i1 %ok454, ptr @rmw_xchg_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r455 = call i128 @rmw_xchg(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok455 = icmp eq i128 %r455, 170141183460469231731687303715884105727
  %m455 = load i128, ptr @cell, align 16
  %mok455 = icmp eq i128 %m455, 170141183460469231731687303715884105727
  %ok455 = and i1 %rok455, %mok455
  call void @check(i1 %ok455, ptr @rmw_xchg_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r456 = call i128 @rmw_xchg(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok456 = icmp eq i128 %r456, 170141183460469231731687303715884105727
  %m456 = load i128, ptr @cell, align 16
  %mok456 = icmp eq i128 %m456, 1512366075204170947332355369683137040
  %ok456 = and i1 %rok456, %mok456
  call void @check(i1 %ok456, ptr @rmw_xchg_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r457 = call i128 @rmw_xchg(ptr @cell, i128 0)
  %rok457 = icmp eq i128 %r457, 1512366075204170947332355369683137040
  %m457 = load i128, ptr @cell, align 16
  %mok457 = icmp eq i128 %m457, 0
  %ok457 = and i1 %rok457, %mok457
  call void @check(i1 %ok457, ptr @rmw_xchg_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r458 = call i128 @rmw_xchg(ptr @cell, i128 1)
  %rok458 = icmp eq i128 %r458, 1512366075204170947332355369683137040
  %m458 = load i128, ptr @cell, align 16
  %mok458 = icmp eq i128 %m458, 1
  %ok458 = and i1 %rok458, %mok458
  call void @check(i1 %ok458, ptr @rmw_xchg_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r459 = call i128 @rmw_xchg(ptr @cell, i128 -1)
  %rok459 = icmp eq i128 %r459, 1512366075204170947332355369683137040
  %m459 = load i128, ptr @cell, align 16
  %mok459 = icmp eq i128 %m459, -1
  %ok459 = and i1 %rok459, %mok459
  call void @check(i1 %ok459, ptr @rmw_xchg_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r460 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551616)
  %rok460 = icmp eq i128 %r460, 1512366075204170947332355369683137040
  %m460 = load i128, ptr @cell, align 16
  %mok460 = icmp eq i128 %m460, 18446744073709551616
  %ok460 = and i1 %rok460, %mok460
  call void @check(i1 %ok460, ptr @rmw_xchg_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r461 = call i128 @rmw_xchg(ptr @cell, i128 18446744073709551615)
  %rok461 = icmp eq i128 %r461, 1512366075204170947332355369683137040
  %m461 = load i128, ptr @cell, align 16
  %mok461 = icmp eq i128 %m461, 18446744073709551615
  %ok461 = and i1 %rok461, %mok461
  call void @check(i1 %ok461, ptr @rmw_xchg_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r462 = call i128 @rmw_xchg(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok462 = icmp eq i128 %r462, 1512366075204170947332355369683137040
  %m462 = load i128, ptr @cell, align 16
  %mok462 = icmp eq i128 %m462, -170141183460469231731687303715884105728
  %ok462 = and i1 %rok462, %mok462
  call void @check(i1 %ok462, ptr @rmw_xchg_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r463 = call i128 @rmw_xchg(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok463 = icmp eq i128 %r463, 1512366075204170947332355369683137040
  %m463 = load i128, ptr @cell, align 16
  %mok463 = icmp eq i128 %m463, 170141183460469231731687303715884105727
  %ok463 = and i1 %rok463, %mok463
  call void @check(i1 %ok463, ptr @rmw_xchg_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r464 = call i128 @rmw_xchg(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok464 = icmp eq i128 %r464, 1512366075204170947332355369683137040
  %m464 = load i128, ptr @cell, align 16
  %mok464 = icmp eq i128 %m464, 1512366075204170947332355369683137040
  %ok464 = and i1 %rok464, %mok464
  call void @check(i1 %ok464, ptr @rmw_xchg_name)
  store i128 0, ptr @cell, align 16
  %r465 = call i128 @rmw_add(ptr @cell, i128 0)
  %rok465 = icmp eq i128 %r465, 0
  %m465 = load i128, ptr @cell, align 16
  %mok465 = icmp eq i128 %m465, 0
  %ok465 = and i1 %rok465, %mok465
  call void @check(i1 %ok465, ptr @rmw_add_name)
  store i128 0, ptr @cell, align 16
  %r466 = call i128 @rmw_add(ptr @cell, i128 1)
  %rok466 = icmp eq i128 %r466, 0
  %m466 = load i128, ptr @cell, align 16
  %mok466 = icmp eq i128 %m466, 1
  %ok466 = and i1 %rok466, %mok466
  call void @check(i1 %ok466, ptr @rmw_add_name)
  store i128 0, ptr @cell, align 16
  %r467 = call i128 @rmw_add(ptr @cell, i128 -1)
  %rok467 = icmp eq i128 %r467, 0
  %m467 = load i128, ptr @cell, align 16
  %mok467 = icmp eq i128 %m467, -1
  %ok467 = and i1 %rok467, %mok467
  call void @check(i1 %ok467, ptr @rmw_add_name)
  store i128 0, ptr @cell, align 16
  %r468 = call i128 @rmw_add(ptr @cell, i128 18446744073709551616)
  %rok468 = icmp eq i128 %r468, 0
  %m468 = load i128, ptr @cell, align 16
  %mok468 = icmp eq i128 %m468, 18446744073709551616
  %ok468 = and i1 %rok468, %mok468
  call void @check(i1 %ok468, ptr @rmw_add_name)
  store i128 0, ptr @cell, align 16
  %r469 = call i128 @rmw_add(ptr @cell, i128 18446744073709551615)
  %rok469 = icmp eq i128 %r469, 0
  %m469 = load i128, ptr @cell, align 16
  %mok469 = icmp eq i128 %m469, 18446744073709551615
  %ok469 = and i1 %rok469, %mok469
  call void @check(i1 %ok469, ptr @rmw_add_name)
  store i128 0, ptr @cell, align 16
  %r470 = call i128 @rmw_add(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok470 = icmp eq i128 %r470, 0
  %m470 = load i128, ptr @cell, align 16
  %mok470 = icmp eq i128 %m470, -170141183460469231731687303715884105728
  %ok470 = and i1 %rok470, %mok470
  call void @check(i1 %ok470, ptr @rmw_add_name)
  store i128 0, ptr @cell, align 16
  %r471 = call i128 @rmw_add(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok471 = icmp eq i128 %r471, 0
  %m471 = load i128, ptr @cell, align 16
  %mok471 = icmp eq i128 %m471, 170141183460469231731687303715884105727
  %ok471 = and i1 %rok471, %mok471
  call void @check(i1 %ok471, ptr @rmw_add_name)
  store i128 0, ptr @cell, align 16
  %r472 = call i128 @rmw_add(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok472 = icmp eq i128 %r472, 0
  %m472 = load i128, ptr @cell, align 16
  %mok472 = icmp eq i128 %m472, 1512366075204170947332355369683137040
  %ok472 = and i1 %rok472, %mok472
  call void @check(i1 %ok472, ptr @rmw_add_name)
  store i128 1, ptr @cell, align 16
  %r473 = call i128 @rmw_add(ptr @cell, i128 0)
  %rok473 = icmp eq i128 %r473, 1
  %m473 = load i128, ptr @cell, align 16
  %mok473 = icmp eq i128 %m473, 1
  %ok473 = and i1 %rok473, %mok473
  call void @check(i1 %ok473, ptr @rmw_add_name)
  store i128 1, ptr @cell, align 16
  %r474 = call i128 @rmw_add(ptr @cell, i128 1)
  %rok474 = icmp eq i128 %r474, 1
  %m474 = load i128, ptr @cell, align 16
  %mok474 = icmp eq i128 %m474, 2
  %ok474 = and i1 %rok474, %mok474
  call void @check(i1 %ok474, ptr @rmw_add_name)
  store i128 1, ptr @cell, align 16
  %r475 = call i128 @rmw_add(ptr @cell, i128 -1)
  %rok475 = icmp eq i128 %r475, 1
  %m475 = load i128, ptr @cell, align 16
  %mok475 = icmp eq i128 %m475, 0
  %ok475 = and i1 %rok475, %mok475
  call void @check(i1 %ok475, ptr @rmw_add_name)
  store i128 1, ptr @cell, align 16
  %r476 = call i128 @rmw_add(ptr @cell, i128 18446744073709551616)
  %rok476 = icmp eq i128 %r476, 1
  %m476 = load i128, ptr @cell, align 16
  %mok476 = icmp eq i128 %m476, 18446744073709551617
  %ok476 = and i1 %rok476, %mok476
  call void @check(i1 %ok476, ptr @rmw_add_name)
  store i128 1, ptr @cell, align 16
  %r477 = call i128 @rmw_add(ptr @cell, i128 18446744073709551615)
  %rok477 = icmp eq i128 %r477, 1
  %m477 = load i128, ptr @cell, align 16
  %mok477 = icmp eq i128 %m477, 18446744073709551616
  %ok477 = and i1 %rok477, %mok477
  call void @check(i1 %ok477, ptr @rmw_add_name)
  store i128 1, ptr @cell, align 16
  %r478 = call i128 @rmw_add(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok478 = icmp eq i128 %r478, 1
  %m478 = load i128, ptr @cell, align 16
  %mok478 = icmp eq i128 %m478, -170141183460469231731687303715884105727
  %ok478 = and i1 %rok478, %mok478
  call void @check(i1 %ok478, ptr @rmw_add_name)
  store i128 1, ptr @cell, align 16
  %r479 = call i128 @rmw_add(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok479 = icmp eq i128 %r479, 1
  %m479 = load i128, ptr @cell, align 16
  %mok479 = icmp eq i128 %m479, -170141183460469231731687303715884105728
  %ok479 = and i1 %rok479, %mok479
  call void @check(i1 %ok479, ptr @rmw_add_name)
  store i128 1, ptr @cell, align 16
  %r480 = call i128 @rmw_add(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok480 = icmp eq i128 %r480, 1
  %m480 = load i128, ptr @cell, align 16
  %mok480 = icmp eq i128 %m480, 1512366075204170947332355369683137041
  %ok480 = and i1 %rok480, %mok480
  call void @check(i1 %ok480, ptr @rmw_add_name)
  store i128 -1, ptr @cell, align 16
  %r481 = call i128 @rmw_add(ptr @cell, i128 0)
  %rok481 = icmp eq i128 %r481, -1
  %m481 = load i128, ptr @cell, align 16
  %mok481 = icmp eq i128 %m481, -1
  %ok481 = and i1 %rok481, %mok481
  call void @check(i1 %ok481, ptr @rmw_add_name)
  store i128 -1, ptr @cell, align 16
  %r482 = call i128 @rmw_add(ptr @cell, i128 1)
  %rok482 = icmp eq i128 %r482, -1
  %m482 = load i128, ptr @cell, align 16
  %mok482 = icmp eq i128 %m482, 0
  %ok482 = and i1 %rok482, %mok482
  call void @check(i1 %ok482, ptr @rmw_add_name)
  store i128 -1, ptr @cell, align 16
  %r483 = call i128 @rmw_add(ptr @cell, i128 -1)
  %rok483 = icmp eq i128 %r483, -1
  %m483 = load i128, ptr @cell, align 16
  %mok483 = icmp eq i128 %m483, -2
  %ok483 = and i1 %rok483, %mok483
  call void @check(i1 %ok483, ptr @rmw_add_name)
  store i128 -1, ptr @cell, align 16
  %r484 = call i128 @rmw_add(ptr @cell, i128 18446744073709551616)
  %rok484 = icmp eq i128 %r484, -1
  %m484 = load i128, ptr @cell, align 16
  %mok484 = icmp eq i128 %m484, 18446744073709551615
  %ok484 = and i1 %rok484, %mok484
  call void @check(i1 %ok484, ptr @rmw_add_name)
  store i128 -1, ptr @cell, align 16
  %r485 = call i128 @rmw_add(ptr @cell, i128 18446744073709551615)
  %rok485 = icmp eq i128 %r485, -1
  %m485 = load i128, ptr @cell, align 16
  %mok485 = icmp eq i128 %m485, 18446744073709551614
  %ok485 = and i1 %rok485, %mok485
  call void @check(i1 %ok485, ptr @rmw_add_name)
  store i128 -1, ptr @cell, align 16
  %r486 = call i128 @rmw_add(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok486 = icmp eq i128 %r486, -1
  %m486 = load i128, ptr @cell, align 16
  %mok486 = icmp eq i128 %m486, 170141183460469231731687303715884105727
  %ok486 = and i1 %rok486, %mok486
  call void @check(i1 %ok486, ptr @rmw_add_name)
  store i128 -1, ptr @cell, align 16
  %r487 = call i128 @rmw_add(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok487 = icmp eq i128 %r487, -1
  %m487 = load i128, ptr @cell, align 16
  %mok487 = icmp eq i128 %m487, 170141183460469231731687303715884105726
  %ok487 = and i1 %rok487, %mok487
  call void @check(i1 %ok487, ptr @rmw_add_name)
  store i128 -1, ptr @cell, align 16
  %r488 = call i128 @rmw_add(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok488 = icmp eq i128 %r488, -1
  %m488 = load i128, ptr @cell, align 16
  %mok488 = icmp eq i128 %m488, 1512366075204170947332355369683137039
  %ok488 = and i1 %rok488, %mok488
  call void @check(i1 %ok488, ptr @rmw_add_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r489 = call i128 @rmw_add(ptr @cell, i128 0)
  %rok489 = icmp eq i128 %r489, 18446744073709551616
  %m489 = load i128, ptr @cell, align 16
  %mok489 = icmp eq i128 %m489, 18446744073709551616
  %ok489 = and i1 %rok489, %mok489
  call void @check(i1 %ok489, ptr @rmw_add_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r490 = call i128 @rmw_add(ptr @cell, i128 1)
  %rok490 = icmp eq i128 %r490, 18446744073709551616
  %m490 = load i128, ptr @cell, align 16
  %mok490 = icmp eq i128 %m490, 18446744073709551617
  %ok490 = and i1 %rok490, %mok490
  call void @check(i1 %ok490, ptr @rmw_add_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r491 = call i128 @rmw_add(ptr @cell, i128 -1)
  %rok491 = icmp eq i128 %r491, 18446744073709551616
  %m491 = load i128, ptr @cell, align 16
  %mok491 = icmp eq i128 %m491, 18446744073709551615
  %ok491 = and i1 %rok491, %mok491
  call void @check(i1 %ok491, ptr @rmw_add_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r492 = call i128 @rmw_add(ptr @cell, i128 18446744073709551616)
  %rok492 = icmp eq i128 %r492, 18446744073709551616
  %m492 = load i128, ptr @cell, align 16
  %mok492 = icmp eq i128 %m492, 36893488147419103232
  %ok492 = and i1 %rok492, %mok492
  call void @check(i1 %ok492, ptr @rmw_add_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r493 = call i128 @rmw_add(ptr @cell, i128 18446744073709551615)
  %rok493 = icmp eq i128 %r493, 18446744073709551616
  %m493 = load i128, ptr @cell, align 16
  %mok493 = icmp eq i128 %m493, 36893488147419103231
  %ok493 = and i1 %rok493, %mok493
  call void @check(i1 %ok493, ptr @rmw_add_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r494 = call i128 @rmw_add(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok494 = icmp eq i128 %r494, 18446744073709551616
  %m494 = load i128, ptr @cell, align 16
  %mok494 = icmp eq i128 %m494, -170141183460469231713240559642174554112
  %ok494 = and i1 %rok494, %mok494
  call void @check(i1 %ok494, ptr @rmw_add_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r495 = call i128 @rmw_add(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok495 = icmp eq i128 %r495, 18446744073709551616
  %m495 = load i128, ptr @cell, align 16
  %mok495 = icmp eq i128 %m495, -170141183460469231713240559642174554113
  %ok495 = and i1 %rok495, %mok495
  call void @check(i1 %ok495, ptr @rmw_add_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r496 = call i128 @rmw_add(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok496 = icmp eq i128 %r496, 18446744073709551616
  %m496 = load i128, ptr @cell, align 16
  %mok496 = icmp eq i128 %m496, 1512366075204170965779099443392688656
  %ok496 = and i1 %rok496, %mok496
  call void @check(i1 %ok496, ptr @rmw_add_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r497 = call i128 @rmw_add(ptr @cell, i128 0)
  %rok497 = icmp eq i128 %r497, 18446744073709551615
  %m497 = load i128, ptr @cell, align 16
  %mok497 = icmp eq i128 %m497, 18446744073709551615
  %ok497 = and i1 %rok497, %mok497
  call void @check(i1 %ok497, ptr @rmw_add_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r498 = call i128 @rmw_add(ptr @cell, i128 1)
  %rok498 = icmp eq i128 %r498, 18446744073709551615
  %m498 = load i128, ptr @cell, align 16
  %mok498 = icmp eq i128 %m498, 18446744073709551616
  %ok498 = and i1 %rok498, %mok498
  call void @check(i1 %ok498, ptr @rmw_add_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r499 = call i128 @rmw_add(ptr @cell, i128 -1)
  %rok499 = icmp eq i128 %r499, 18446744073709551615
  %m499 = load i128, ptr @cell, align 16
  %mok499 = icmp eq i128 %m499, 18446744073709551614
  %ok499 = and i1 %rok499, %mok499
  call void @check(i1 %ok499, ptr @rmw_add_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r500 = call i128 @rmw_add(ptr @cell, i128 18446744073709551616)
  %rok500 = icmp eq i128 %r500, 18446744073709551615
  %m500 = load i128, ptr @cell, align 16
  %mok500 = icmp eq i128 %m500, 36893488147419103231
  %ok500 = and i1 %rok500, %mok500
  call void @check(i1 %ok500, ptr @rmw_add_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r501 = call i128 @rmw_add(ptr @cell, i128 18446744073709551615)
  %rok501 = icmp eq i128 %r501, 18446744073709551615
  %m501 = load i128, ptr @cell, align 16
  %mok501 = icmp eq i128 %m501, 36893488147419103230
  %ok501 = and i1 %rok501, %mok501
  call void @check(i1 %ok501, ptr @rmw_add_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r502 = call i128 @rmw_add(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok502 = icmp eq i128 %r502, 18446744073709551615
  %m502 = load i128, ptr @cell, align 16
  %mok502 = icmp eq i128 %m502, -170141183460469231713240559642174554113
  %ok502 = and i1 %rok502, %mok502
  call void @check(i1 %ok502, ptr @rmw_add_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r503 = call i128 @rmw_add(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok503 = icmp eq i128 %r503, 18446744073709551615
  %m503 = load i128, ptr @cell, align 16
  %mok503 = icmp eq i128 %m503, -170141183460469231713240559642174554114
  %ok503 = and i1 %rok503, %mok503
  call void @check(i1 %ok503, ptr @rmw_add_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r504 = call i128 @rmw_add(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok504 = icmp eq i128 %r504, 18446744073709551615
  %m504 = load i128, ptr @cell, align 16
  %mok504 = icmp eq i128 %m504, 1512366075204170965779099443392688655
  %ok504 = and i1 %rok504, %mok504
  call void @check(i1 %ok504, ptr @rmw_add_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r505 = call i128 @rmw_add(ptr @cell, i128 0)
  %rok505 = icmp eq i128 %r505, -170141183460469231731687303715884105728
  %m505 = load i128, ptr @cell, align 16
  %mok505 = icmp eq i128 %m505, -170141183460469231731687303715884105728
  %ok505 = and i1 %rok505, %mok505
  call void @check(i1 %ok505, ptr @rmw_add_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r506 = call i128 @rmw_add(ptr @cell, i128 1)
  %rok506 = icmp eq i128 %r506, -170141183460469231731687303715884105728
  %m506 = load i128, ptr @cell, align 16
  %mok506 = icmp eq i128 %m506, -170141183460469231731687303715884105727
  %ok506 = and i1 %rok506, %mok506
  call void @check(i1 %ok506, ptr @rmw_add_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r507 = call i128 @rmw_add(ptr @cell, i128 -1)
  %rok507 = icmp eq i128 %r507, -170141183460469231731687303715884105728
  %m507 = load i128, ptr @cell, align 16
  %mok507 = icmp eq i128 %m507, 170141183460469231731687303715884105727
  %ok507 = and i1 %rok507, %mok507
  call void @check(i1 %ok507, ptr @rmw_add_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r508 = call i128 @rmw_add(ptr @cell, i128 18446744073709551616)
  %rok508 = icmp eq i128 %r508, -170141183460469231731687303715884105728
  %m508 = load i128, ptr @cell, align 16
  %mok508 = icmp eq i128 %m508, -170141183460469231713240559642174554112
  %ok508 = and i1 %rok508, %mok508
  call void @check(i1 %ok508, ptr @rmw_add_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r509 = call i128 @rmw_add(ptr @cell, i128 18446744073709551615)
  %rok509 = icmp eq i128 %r509, -170141183460469231731687303715884105728
  %m509 = load i128, ptr @cell, align 16
  %mok509 = icmp eq i128 %m509, -170141183460469231713240559642174554113
  %ok509 = and i1 %rok509, %mok509
  call void @check(i1 %ok509, ptr @rmw_add_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r510 = call i128 @rmw_add(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok510 = icmp eq i128 %r510, -170141183460469231731687303715884105728
  %m510 = load i128, ptr @cell, align 16
  %mok510 = icmp eq i128 %m510, 0
  %ok510 = and i1 %rok510, %mok510
  call void @check(i1 %ok510, ptr @rmw_add_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r511 = call i128 @rmw_add(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok511 = icmp eq i128 %r511, -170141183460469231731687303715884105728
  %m511 = load i128, ptr @cell, align 16
  %mok511 = icmp eq i128 %m511, -1
  %ok511 = and i1 %rok511, %mok511
  call void @check(i1 %ok511, ptr @rmw_add_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r512 = call i128 @rmw_add(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok512 = icmp eq i128 %r512, -170141183460469231731687303715884105728
  %m512 = load i128, ptr @cell, align 16
  %mok512 = icmp eq i128 %m512, -168628817385265060784354948346200968688
  %ok512 = and i1 %rok512, %mok512
  call void @check(i1 %ok512, ptr @rmw_add_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r513 = call i128 @rmw_add(ptr @cell, i128 0)
  %rok513 = icmp eq i128 %r513, 170141183460469231731687303715884105727
  %m513 = load i128, ptr @cell, align 16
  %mok513 = icmp eq i128 %m513, 170141183460469231731687303715884105727
  %ok513 = and i1 %rok513, %mok513
  call void @check(i1 %ok513, ptr @rmw_add_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r514 = call i128 @rmw_add(ptr @cell, i128 1)
  %rok514 = icmp eq i128 %r514, 170141183460469231731687303715884105727
  %m514 = load i128, ptr @cell, align 16
  %mok514 = icmp eq i128 %m514, -170141183460469231731687303715884105728
  %ok514 = and i1 %rok514, %mok514
  call void @check(i1 %ok514, ptr @rmw_add_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r515 = call i128 @rmw_add(ptr @cell, i128 -1)
  %rok515 = icmp eq i128 %r515, 170141183460469231731687303715884105727
  %m515 = load i128, ptr @cell, align 16
  %mok515 = icmp eq i128 %m515, 170141183460469231731687303715884105726
  %ok515 = and i1 %rok515, %mok515
  call void @check(i1 %ok515, ptr @rmw_add_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r516 = call i128 @rmw_add(ptr @cell, i128 18446744073709551616)
  %rok516 = icmp eq i128 %r516, 170141183460469231731687303715884105727
  %m516 = load i128, ptr @cell, align 16
  %mok516 = icmp eq i128 %m516, -170141183460469231713240559642174554113
  %ok516 = and i1 %rok516, %mok516
  call void @check(i1 %ok516, ptr @rmw_add_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r517 = call i128 @rmw_add(ptr @cell, i128 18446744073709551615)
  %rok517 = icmp eq i128 %r517, 170141183460469231731687303715884105727
  %m517 = load i128, ptr @cell, align 16
  %mok517 = icmp eq i128 %m517, -170141183460469231713240559642174554114
  %ok517 = and i1 %rok517, %mok517
  call void @check(i1 %ok517, ptr @rmw_add_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r518 = call i128 @rmw_add(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok518 = icmp eq i128 %r518, 170141183460469231731687303715884105727
  %m518 = load i128, ptr @cell, align 16
  %mok518 = icmp eq i128 %m518, -1
  %ok518 = and i1 %rok518, %mok518
  call void @check(i1 %ok518, ptr @rmw_add_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r519 = call i128 @rmw_add(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok519 = icmp eq i128 %r519, 170141183460469231731687303715884105727
  %m519 = load i128, ptr @cell, align 16
  %mok519 = icmp eq i128 %m519, -2
  %ok519 = and i1 %rok519, %mok519
  call void @check(i1 %ok519, ptr @rmw_add_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r520 = call i128 @rmw_add(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok520 = icmp eq i128 %r520, 170141183460469231731687303715884105727
  %m520 = load i128, ptr @cell, align 16
  %mok520 = icmp eq i128 %m520, -168628817385265060784354948346200968689
  %ok520 = and i1 %rok520, %mok520
  call void @check(i1 %ok520, ptr @rmw_add_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r521 = call i128 @rmw_add(ptr @cell, i128 0)
  %rok521 = icmp eq i128 %r521, 1512366075204170947332355369683137040
  %m521 = load i128, ptr @cell, align 16
  %mok521 = icmp eq i128 %m521, 1512366075204170947332355369683137040
  %ok521 = and i1 %rok521, %mok521
  call void @check(i1 %ok521, ptr @rmw_add_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r522 = call i128 @rmw_add(ptr @cell, i128 1)
  %rok522 = icmp eq i128 %r522, 1512366075204170947332355369683137040
  %m522 = load i128, ptr @cell, align 16
  %mok522 = icmp eq i128 %m522, 1512366075204170947332355369683137041
  %ok522 = and i1 %rok522, %mok522
  call void @check(i1 %ok522, ptr @rmw_add_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r523 = call i128 @rmw_add(ptr @cell, i128 -1)
  %rok523 = icmp eq i128 %r523, 1512366075204170947332355369683137040
  %m523 = load i128, ptr @cell, align 16
  %mok523 = icmp eq i128 %m523, 1512366075204170947332355369683137039
  %ok523 = and i1 %rok523, %mok523
  call void @check(i1 %ok523, ptr @rmw_add_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r524 = call i128 @rmw_add(ptr @cell, i128 18446744073709551616)
  %rok524 = icmp eq i128 %r524, 1512366075204170947332355369683137040
  %m524 = load i128, ptr @cell, align 16
  %mok524 = icmp eq i128 %m524, 1512366075204170965779099443392688656
  %ok524 = and i1 %rok524, %mok524
  call void @check(i1 %ok524, ptr @rmw_add_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r525 = call i128 @rmw_add(ptr @cell, i128 18446744073709551615)
  %rok525 = icmp eq i128 %r525, 1512366075204170947332355369683137040
  %m525 = load i128, ptr @cell, align 16
  %mok525 = icmp eq i128 %m525, 1512366075204170965779099443392688655
  %ok525 = and i1 %rok525, %mok525
  call void @check(i1 %ok525, ptr @rmw_add_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r526 = call i128 @rmw_add(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok526 = icmp eq i128 %r526, 1512366075204170947332355369683137040
  %m526 = load i128, ptr @cell, align 16
  %mok526 = icmp eq i128 %m526, -168628817385265060784354948346200968688
  %ok526 = and i1 %rok526, %mok526
  call void @check(i1 %ok526, ptr @rmw_add_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r527 = call i128 @rmw_add(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok527 = icmp eq i128 %r527, 1512366075204170947332355369683137040
  %m527 = load i128, ptr @cell, align 16
  %mok527 = icmp eq i128 %m527, -168628817385265060784354948346200968689
  %ok527 = and i1 %rok527, %mok527
  call void @check(i1 %ok527, ptr @rmw_add_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r528 = call i128 @rmw_add(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok528 = icmp eq i128 %r528, 1512366075204170947332355369683137040
  %m528 = load i128, ptr @cell, align 16
  %mok528 = icmp eq i128 %m528, 3024732150408341894664710739366274080
  %ok528 = and i1 %rok528, %mok528
  call void @check(i1 %ok528, ptr @rmw_add_name)
  store i128 0, ptr @cell, align 16
  %r529 = call i128 @rmw_sub(ptr @cell, i128 0)
  %rok529 = icmp eq i128 %r529, 0
  %m529 = load i128, ptr @cell, align 16
  %mok529 = icmp eq i128 %m529, 0
  %ok529 = and i1 %rok529, %mok529
  call void @check(i1 %ok529, ptr @rmw_sub_name)
  store i128 0, ptr @cell, align 16
  %r530 = call i128 @rmw_sub(ptr @cell, i128 1)
  %rok530 = icmp eq i128 %r530, 0
  %m530 = load i128, ptr @cell, align 16
  %mok530 = icmp eq i128 %m530, -1
  %ok530 = and i1 %rok530, %mok530
  call void @check(i1 %ok530, ptr @rmw_sub_name)
  store i128 0, ptr @cell, align 16
  %r531 = call i128 @rmw_sub(ptr @cell, i128 -1)
  %rok531 = icmp eq i128 %r531, 0
  %m531 = load i128, ptr @cell, align 16
  %mok531 = icmp eq i128 %m531, 1
  %ok531 = and i1 %rok531, %mok531
  call void @check(i1 %ok531, ptr @rmw_sub_name)
  store i128 0, ptr @cell, align 16
  %r532 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551616)
  %rok532 = icmp eq i128 %r532, 0
  %m532 = load i128, ptr @cell, align 16
  %mok532 = icmp eq i128 %m532, -18446744073709551616
  %ok532 = and i1 %rok532, %mok532
  call void @check(i1 %ok532, ptr @rmw_sub_name)
  store i128 0, ptr @cell, align 16
  %r533 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551615)
  %rok533 = icmp eq i128 %r533, 0
  %m533 = load i128, ptr @cell, align 16
  %mok533 = icmp eq i128 %m533, -18446744073709551615
  %ok533 = and i1 %rok533, %mok533
  call void @check(i1 %ok533, ptr @rmw_sub_name)
  store i128 0, ptr @cell, align 16
  %r534 = call i128 @rmw_sub(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok534 = icmp eq i128 %r534, 0
  %m534 = load i128, ptr @cell, align 16
  %mok534 = icmp eq i128 %m534, -170141183460469231731687303715884105728
  %ok534 = and i1 %rok534, %mok534
  call void @check(i1 %ok534, ptr @rmw_sub_name)
  store i128 0, ptr @cell, align 16
  %r535 = call i128 @rmw_sub(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok535 = icmp eq i128 %r535, 0
  %m535 = load i128, ptr @cell, align 16
  %mok535 = icmp eq i128 %m535, -170141183460469231731687303715884105727
  %ok535 = and i1 %rok535, %mok535
  call void @check(i1 %ok535, ptr @rmw_sub_name)
  store i128 0, ptr @cell, align 16
  %r536 = call i128 @rmw_sub(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok536 = icmp eq i128 %r536, 0
  %m536 = load i128, ptr @cell, align 16
  %mok536 = icmp eq i128 %m536, -1512366075204170947332355369683137040
  %ok536 = and i1 %rok536, %mok536
  call void @check(i1 %ok536, ptr @rmw_sub_name)
  store i128 1, ptr @cell, align 16
  %r537 = call i128 @rmw_sub(ptr @cell, i128 0)
  %rok537 = icmp eq i128 %r537, 1
  %m537 = load i128, ptr @cell, align 16
  %mok537 = icmp eq i128 %m537, 1
  %ok537 = and i1 %rok537, %mok537
  call void @check(i1 %ok537, ptr @rmw_sub_name)
  store i128 1, ptr @cell, align 16
  %r538 = call i128 @rmw_sub(ptr @cell, i128 1)
  %rok538 = icmp eq i128 %r538, 1
  %m538 = load i128, ptr @cell, align 16
  %mok538 = icmp eq i128 %m538, 0
  %ok538 = and i1 %rok538, %mok538
  call void @check(i1 %ok538, ptr @rmw_sub_name)
  store i128 1, ptr @cell, align 16
  %r539 = call i128 @rmw_sub(ptr @cell, i128 -1)
  %rok539 = icmp eq i128 %r539, 1
  %m539 = load i128, ptr @cell, align 16
  %mok539 = icmp eq i128 %m539, 2
  %ok539 = and i1 %rok539, %mok539
  call void @check(i1 %ok539, ptr @rmw_sub_name)
  store i128 1, ptr @cell, align 16
  %r540 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551616)
  %rok540 = icmp eq i128 %r540, 1
  %m540 = load i128, ptr @cell, align 16
  %mok540 = icmp eq i128 %m540, -18446744073709551615
  %ok540 = and i1 %rok540, %mok540
  call void @check(i1 %ok540, ptr @rmw_sub_name)
  store i128 1, ptr @cell, align 16
  %r541 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551615)
  %rok541 = icmp eq i128 %r541, 1
  %m541 = load i128, ptr @cell, align 16
  %mok541 = icmp eq i128 %m541, -18446744073709551614
  %ok541 = and i1 %rok541, %mok541
  call void @check(i1 %ok541, ptr @rmw_sub_name)
  store i128 1, ptr @cell, align 16
  %r542 = call i128 @rmw_sub(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok542 = icmp eq i128 %r542, 1
  %m542 = load i128, ptr @cell, align 16
  %mok542 = icmp eq i128 %m542, -170141183460469231731687303715884105727
  %ok542 = and i1 %rok542, %mok542
  call void @check(i1 %ok542, ptr @rmw_sub_name)
  store i128 1, ptr @cell, align 16
  %r543 = call i128 @rmw_sub(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok543 = icmp eq i128 %r543, 1
  %m543 = load i128, ptr @cell, align 16
  %mok543 = icmp eq i128 %m543, -170141183460469231731687303715884105726
  %ok543 = and i1 %rok543, %mok543
  call void @check(i1 %ok543, ptr @rmw_sub_name)
  store i128 1, ptr @cell, align 16
  %r544 = call i128 @rmw_sub(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok544 = icmp eq i128 %r544, 1
  %m544 = load i128, ptr @cell, align 16
  %mok544 = icmp eq i128 %m544, -1512366075204170947332355369683137039
  %ok544 = and i1 %rok544, %mok544
  call void @check(i1 %ok544, ptr @rmw_sub_name)
  store i128 -1, ptr @cell, align 16
  %r545 = call i128 @rmw_sub(ptr @cell, i128 0)
  %rok545 = icmp eq i128 %r545, -1
  %m545 = load i128, ptr @cell, align 16
  %mok545 = icmp eq i128 %m545, -1
  %ok545 = and i1 %rok545, %mok545
  call void @check(i1 %ok545, ptr @rmw_sub_name)
  store i128 -1, ptr @cell, align 16
  %r546 = call i128 @rmw_sub(ptr @cell, i128 1)
  %rok546 = icmp eq i128 %r546, -1
  %m546 = load i128, ptr @cell, align 16
  %mok546 = icmp eq i128 %m546, -2
  %ok546 = and i1 %rok546, %mok546
  call void @check(i1 %ok546, ptr @rmw_sub_name)
  store i128 -1, ptr @cell, align 16
  %r547 = call i128 @rmw_sub(ptr @cell, i128 -1)
  %rok547 = icmp eq i128 %r547, -1
  %m547 = load i128, ptr @cell, align 16
  %mok547 = icmp eq i128 %m547, 0
  %ok547 = and i1 %rok547, %mok547
  call void @check(i1 %ok547, ptr @rmw_sub_name)
  store i128 -1, ptr @cell, align 16
  %r548 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551616)
  %rok548 = icmp eq i128 %r548, -1
  %m548 = load i128, ptr @cell, align 16
  %mok548 = icmp eq i128 %m548, -18446744073709551617
  %ok548 = and i1 %rok548, %mok548
  call void @check(i1 %ok548, ptr @rmw_sub_name)
  store i128 -1, ptr @cell, align 16
  %r549 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551615)
  %rok549 = icmp eq i128 %r549, -1
  %m549 = load i128, ptr @cell, align 16
  %mok549 = icmp eq i128 %m549, -18446744073709551616
  %ok549 = and i1 %rok549, %mok549
  call void @check(i1 %ok549, ptr @rmw_sub_name)
  store i128 -1, ptr @cell, align 16
  %r550 = call i128 @rmw_sub(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok550 = icmp eq i128 %r550, -1
  %m550 = load i128, ptr @cell, align 16
  %mok550 = icmp eq i128 %m550, 170141183460469231731687303715884105727
  %ok550 = and i1 %rok550, %mok550
  call void @check(i1 %ok550, ptr @rmw_sub_name)
  store i128 -1, ptr @cell, align 16
  %r551 = call i128 @rmw_sub(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok551 = icmp eq i128 %r551, -1
  %m551 = load i128, ptr @cell, align 16
  %mok551 = icmp eq i128 %m551, -170141183460469231731687303715884105728
  %ok551 = and i1 %rok551, %mok551
  call void @check(i1 %ok551, ptr @rmw_sub_name)
  store i128 -1, ptr @cell, align 16
  %r552 = call i128 @rmw_sub(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok552 = icmp eq i128 %r552, -1
  %m552 = load i128, ptr @cell, align 16
  %mok552 = icmp eq i128 %m552, -1512366075204170947332355369683137041
  %ok552 = and i1 %rok552, %mok552
  call void @check(i1 %ok552, ptr @rmw_sub_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r553 = call i128 @rmw_sub(ptr @cell, i128 0)
  %rok553 = icmp eq i128 %r553, 18446744073709551616
  %m553 = load i128, ptr @cell, align 16
  %mok553 = icmp eq i128 %m553, 18446744073709551616
  %ok553 = and i1 %rok553, %mok553
  call void @check(i1 %ok553, ptr @rmw_sub_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r554 = call i128 @rmw_sub(ptr @cell, i128 1)
  %rok554 = icmp eq i128 %r554, 18446744073709551616
  %m554 = load i128, ptr @cell, align 16
  %mok554 = icmp eq i128 %m554, 18446744073709551615
  %ok554 = and i1 %rok554, %mok554
  call void @check(i1 %ok554, ptr @rmw_sub_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r555 = call i128 @rmw_sub(ptr @cell, i128 -1)
  %rok555 = icmp eq i128 %r555, 18446744073709551616
  %m555 = load i128, ptr @cell, align 16
  %mok555 = icmp eq i128 %m555, 18446744073709551617
  %ok555 = and i1 %rok555, %mok555
  call void @check(i1 %ok555, ptr @rmw_sub_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r556 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551616)
  %rok556 = icmp eq i128 %r556, 18446744073709551616
  %m556 = load i128, ptr @cell, align 16
  %mok556 = icmp eq i128 %m556, 0
  %ok556 = and i1 %rok556, %mok556
  call void @check(i1 %ok556, ptr @rmw_sub_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r557 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551615)
  %rok557 = icmp eq i128 %r557, 18446744073709551616
  %m557 = load i128, ptr @cell, align 16
  %mok557 = icmp eq i128 %m557, 1
  %ok557 = and i1 %rok557, %mok557
  call void @check(i1 %ok557, ptr @rmw_sub_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r558 = call i128 @rmw_sub(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok558 = icmp eq i128 %r558, 18446744073709551616
  %m558 = load i128, ptr @cell, align 16
  %mok558 = icmp eq i128 %m558, -170141183460469231713240559642174554112
  %ok558 = and i1 %rok558, %mok558
  call void @check(i1 %ok558, ptr @rmw_sub_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r559 = call i128 @rmw_sub(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok559 = icmp eq i128 %r559, 18446744073709551616
  %m559 = load i128, ptr @cell, align 16
  %mok559 = icmp eq i128 %m559, -170141183460469231713240559642174554111
  %ok559 = and i1 %rok559, %mok559
  call void @check(i1 %ok559, ptr @rmw_sub_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r560 = call i128 @rmw_sub(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok560 = icmp eq i128 %r560, 18446744073709551616
  %m560 = load i128, ptr @cell, align 16
  %mok560 = icmp eq i128 %m560, -1512366075204170928885611295973585424
  %ok560 = and i1 %rok560, %mok560
  call void @check(i1 %ok560, ptr @rmw_sub_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r561 = call i128 @rmw_sub(ptr @cell, i128 0)
  %rok561 = icmp eq i128 %r561, 18446744073709551615
  %m561 = load i128, ptr @cell, align 16
  %mok561 = icmp eq i128 %m561, 18446744073709551615
  %ok561 = and i1 %rok561, %mok561
  call void @check(i1 %ok561, ptr @rmw_sub_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r562 = call i128 @rmw_sub(ptr @cell, i128 1)
  %rok562 = icmp eq i128 %r562, 18446744073709551615
  %m562 = load i128, ptr @cell, align 16
  %mok562 = icmp eq i128 %m562, 18446744073709551614
  %ok562 = and i1 %rok562, %mok562
  call void @check(i1 %ok562, ptr @rmw_sub_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r563 = call i128 @rmw_sub(ptr @cell, i128 -1)
  %rok563 = icmp eq i128 %r563, 18446744073709551615
  %m563 = load i128, ptr @cell, align 16
  %mok563 = icmp eq i128 %m563, 18446744073709551616
  %ok563 = and i1 %rok563, %mok563
  call void @check(i1 %ok563, ptr @rmw_sub_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r564 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551616)
  %rok564 = icmp eq i128 %r564, 18446744073709551615
  %m564 = load i128, ptr @cell, align 16
  %mok564 = icmp eq i128 %m564, -1
  %ok564 = and i1 %rok564, %mok564
  call void @check(i1 %ok564, ptr @rmw_sub_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r565 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551615)
  %rok565 = icmp eq i128 %r565, 18446744073709551615
  %m565 = load i128, ptr @cell, align 16
  %mok565 = icmp eq i128 %m565, 0
  %ok565 = and i1 %rok565, %mok565
  call void @check(i1 %ok565, ptr @rmw_sub_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r566 = call i128 @rmw_sub(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok566 = icmp eq i128 %r566, 18446744073709551615
  %m566 = load i128, ptr @cell, align 16
  %mok566 = icmp eq i128 %m566, -170141183460469231713240559642174554113
  %ok566 = and i1 %rok566, %mok566
  call void @check(i1 %ok566, ptr @rmw_sub_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r567 = call i128 @rmw_sub(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok567 = icmp eq i128 %r567, 18446744073709551615
  %m567 = load i128, ptr @cell, align 16
  %mok567 = icmp eq i128 %m567, -170141183460469231713240559642174554112
  %ok567 = and i1 %rok567, %mok567
  call void @check(i1 %ok567, ptr @rmw_sub_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r568 = call i128 @rmw_sub(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok568 = icmp eq i128 %r568, 18446744073709551615
  %m568 = load i128, ptr @cell, align 16
  %mok568 = icmp eq i128 %m568, -1512366075204170928885611295973585425
  %ok568 = and i1 %rok568, %mok568
  call void @check(i1 %ok568, ptr @rmw_sub_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r569 = call i128 @rmw_sub(ptr @cell, i128 0)
  %rok569 = icmp eq i128 %r569, -170141183460469231731687303715884105728
  %m569 = load i128, ptr @cell, align 16
  %mok569 = icmp eq i128 %m569, -170141183460469231731687303715884105728
  %ok569 = and i1 %rok569, %mok569
  call void @check(i1 %ok569, ptr @rmw_sub_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r570 = call i128 @rmw_sub(ptr @cell, i128 1)
  %rok570 = icmp eq i128 %r570, -170141183460469231731687303715884105728
  %m570 = load i128, ptr @cell, align 16
  %mok570 = icmp eq i128 %m570, 170141183460469231731687303715884105727
  %ok570 = and i1 %rok570, %mok570
  call void @check(i1 %ok570, ptr @rmw_sub_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r571 = call i128 @rmw_sub(ptr @cell, i128 -1)
  %rok571 = icmp eq i128 %r571, -170141183460469231731687303715884105728
  %m571 = load i128, ptr @cell, align 16
  %mok571 = icmp eq i128 %m571, -170141183460469231731687303715884105727
  %ok571 = and i1 %rok571, %mok571
  call void @check(i1 %ok571, ptr @rmw_sub_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r572 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551616)
  %rok572 = icmp eq i128 %r572, -170141183460469231731687303715884105728
  %m572 = load i128, ptr @cell, align 16
  %mok572 = icmp eq i128 %m572, 170141183460469231713240559642174554112
  %ok572 = and i1 %rok572, %mok572
  call void @check(i1 %ok572, ptr @rmw_sub_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r573 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551615)
  %rok573 = icmp eq i128 %r573, -170141183460469231731687303715884105728
  %m573 = load i128, ptr @cell, align 16
  %mok573 = icmp eq i128 %m573, 170141183460469231713240559642174554113
  %ok573 = and i1 %rok573, %mok573
  call void @check(i1 %ok573, ptr @rmw_sub_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r574 = call i128 @rmw_sub(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok574 = icmp eq i128 %r574, -170141183460469231731687303715884105728
  %m574 = load i128, ptr @cell, align 16
  %mok574 = icmp eq i128 %m574, 0
  %ok574 = and i1 %rok574, %mok574
  call void @check(i1 %ok574, ptr @rmw_sub_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r575 = call i128 @rmw_sub(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok575 = icmp eq i128 %r575, -170141183460469231731687303715884105728
  %m575 = load i128, ptr @cell, align 16
  %mok575 = icmp eq i128 %m575, 1
  %ok575 = and i1 %rok575, %mok575
  call void @check(i1 %ok575, ptr @rmw_sub_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r576 = call i128 @rmw_sub(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok576 = icmp eq i128 %r576, -170141183460469231731687303715884105728
  %m576 = load i128, ptr @cell, align 16
  %mok576 = icmp eq i128 %m576, 168628817385265060784354948346200968688
  %ok576 = and i1 %rok576, %mok576
  call void @check(i1 %ok576, ptr @rmw_sub_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r577 = call i128 @rmw_sub(ptr @cell, i128 0)
  %rok577 = icmp eq i128 %r577, 170141183460469231731687303715884105727
  %m577 = load i128, ptr @cell, align 16
  %mok577 = icmp eq i128 %m577, 170141183460469231731687303715884105727
  %ok577 = and i1 %rok577, %mok577
  call void @check(i1 %ok577, ptr @rmw_sub_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r578 = call i128 @rmw_sub(ptr @cell, i128 1)
  %rok578 = icmp eq i128 %r578, 170141183460469231731687303715884105727
  %m578 = load i128, ptr @cell, align 16
  %mok578 = icmp eq i128 %m578, 170141183460469231731687303715884105726
  %ok578 = and i1 %rok578, %mok578
  call void @check(i1 %ok578, ptr @rmw_sub_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r579 = call i128 @rmw_sub(ptr @cell, i128 -1)
  %rok579 = icmp eq i128 %r579, 170141183460469231731687303715884105727
  %m579 = load i128, ptr @cell, align 16
  %mok579 = icmp eq i128 %m579, -170141183460469231731687303715884105728
  %ok579 = and i1 %rok579, %mok579
  call void @check(i1 %ok579, ptr @rmw_sub_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r580 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551616)
  %rok580 = icmp eq i128 %r580, 170141183460469231731687303715884105727
  %m580 = load i128, ptr @cell, align 16
  %mok580 = icmp eq i128 %m580, 170141183460469231713240559642174554111
  %ok580 = and i1 %rok580, %mok580
  call void @check(i1 %ok580, ptr @rmw_sub_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r581 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551615)
  %rok581 = icmp eq i128 %r581, 170141183460469231731687303715884105727
  %m581 = load i128, ptr @cell, align 16
  %mok581 = icmp eq i128 %m581, 170141183460469231713240559642174554112
  %ok581 = and i1 %rok581, %mok581
  call void @check(i1 %ok581, ptr @rmw_sub_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r582 = call i128 @rmw_sub(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok582 = icmp eq i128 %r582, 170141183460469231731687303715884105727
  %m582 = load i128, ptr @cell, align 16
  %mok582 = icmp eq i128 %m582, -1
  %ok582 = and i1 %rok582, %mok582
  call void @check(i1 %ok582, ptr @rmw_sub_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r583 = call i128 @rmw_sub(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok583 = icmp eq i128 %r583, 170141183460469231731687303715884105727
  %m583 = load i128, ptr @cell, align 16
  %mok583 = icmp eq i128 %m583, 0
  %ok583 = and i1 %rok583, %mok583
  call void @check(i1 %ok583, ptr @rmw_sub_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r584 = call i128 @rmw_sub(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok584 = icmp eq i128 %r584, 170141183460469231731687303715884105727
  %m584 = load i128, ptr @cell, align 16
  %mok584 = icmp eq i128 %m584, 168628817385265060784354948346200968687
  %ok584 = and i1 %rok584, %mok584
  call void @check(i1 %ok584, ptr @rmw_sub_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r585 = call i128 @rmw_sub(ptr @cell, i128 0)
  %rok585 = icmp eq i128 %r585, 1512366075204170947332355369683137040
  %m585 = load i128, ptr @cell, align 16
  %mok585 = icmp eq i128 %m585, 1512366075204170947332355369683137040
  %ok585 = and i1 %rok585, %mok585
  call void @check(i1 %ok585, ptr @rmw_sub_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r586 = call i128 @rmw_sub(ptr @cell, i128 1)
  %rok586 = icmp eq i128 %r586, 1512366075204170947332355369683137040
  %m586 = load i128, ptr @cell, align 16
  %mok586 = icmp eq i128 %m586, 1512366075204170947332355369683137039
  %ok586 = and i1 %rok586, %mok586
  call void @check(i1 %ok586, ptr @rmw_sub_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r587 = call i128 @rmw_sub(ptr @cell, i128 -1)
  %rok587 = icmp eq i128 %r587, 1512366075204170947332355369683137040
  %m587 = load i128, ptr @cell, align 16
  %mok587 = icmp eq i128 %m587, 1512366075204170947332355369683137041
  %ok587 = and i1 %rok587, %mok587
  call void @check(i1 %ok587, ptr @rmw_sub_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r588 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551616)
  %rok588 = icmp eq i128 %r588, 1512366075204170947332355369683137040
  %m588 = load i128, ptr @cell, align 16
  %mok588 = icmp eq i128 %m588, 1512366075204170928885611295973585424
  %ok588 = and i1 %rok588, %mok588
  call void @check(i1 %ok588, ptr @rmw_sub_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r589 = call i128 @rmw_sub(ptr @cell, i128 18446744073709551615)
  %rok589 = icmp eq i128 %r589, 1512366075204170947332355369683137040
  %m589 = load i128, ptr @cell, align 16
  %mok589 = icmp eq i128 %m589, 1512366075204170928885611295973585425
  %ok589 = and i1 %rok589, %mok589
  call void @check(i1 %ok589, ptr @rmw_sub_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r590 = call i128 @rmw_sub(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok590 = icmp eq i128 %r590, 1512366075204170947332355369683137040
  %m590 = load i128, ptr @cell, align 16
  %mok590 = icmp eq i128 %m590, -168628817385265060784354948346200968688
  %ok590 = and i1 %rok590, %mok590
  call void @check(i1 %ok590, ptr @rmw_sub_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r591 = call i128 @rmw_sub(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok591 = icmp eq i128 %r591, 1512366075204170947332355369683137040
  %m591 = load i128, ptr @cell, align 16
  %mok591 = icmp eq i128 %m591, -168628817385265060784354948346200968687
  %ok591 = and i1 %rok591, %mok591
  call void @check(i1 %ok591, ptr @rmw_sub_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r592 = call i128 @rmw_sub(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok592 = icmp eq i128 %r592, 1512366075204170947332355369683137040
  %m592 = load i128, ptr @cell, align 16
  %mok592 = icmp eq i128 %m592, 0
  %ok592 = and i1 %rok592, %mok592
  call void @check(i1 %ok592, ptr @rmw_sub_name)
  store i128 0, ptr @cell, align 16
  %r593 = call i128 @rmw_and(ptr @cell, i128 0)
  %rok593 = icmp eq i128 %r593, 0
  %m593 = load i128, ptr @cell, align 16
  %mok593 = icmp eq i128 %m593, 0
  %ok593 = and i1 %rok593, %mok593
  call void @check(i1 %ok593, ptr @rmw_and_name)
  store i128 0, ptr @cell, align 16
  %r594 = call i128 @rmw_and(ptr @cell, i128 1)
  %rok594 = icmp eq i128 %r594, 0
  %m594 = load i128, ptr @cell, align 16
  %mok594 = icmp eq i128 %m594, 0
  %ok594 = and i1 %rok594, %mok594
  call void @check(i1 %ok594, ptr @rmw_and_name)
  store i128 0, ptr @cell, align 16
  %r595 = call i128 @rmw_and(ptr @cell, i128 -1)
  %rok595 = icmp eq i128 %r595, 0
  %m595 = load i128, ptr @cell, align 16
  %mok595 = icmp eq i128 %m595, 0
  %ok595 = and i1 %rok595, %mok595
  call void @check(i1 %ok595, ptr @rmw_and_name)
  store i128 0, ptr @cell, align 16
  %r596 = call i128 @rmw_and(ptr @cell, i128 18446744073709551616)
  %rok596 = icmp eq i128 %r596, 0
  %m596 = load i128, ptr @cell, align 16
  %mok596 = icmp eq i128 %m596, 0
  %ok596 = and i1 %rok596, %mok596
  call void @check(i1 %ok596, ptr @rmw_and_name)
  store i128 0, ptr @cell, align 16
  %r597 = call i128 @rmw_and(ptr @cell, i128 18446744073709551615)
  %rok597 = icmp eq i128 %r597, 0
  %m597 = load i128, ptr @cell, align 16
  %mok597 = icmp eq i128 %m597, 0
  %ok597 = and i1 %rok597, %mok597
  call void @check(i1 %ok597, ptr @rmw_and_name)
  store i128 0, ptr @cell, align 16
  %r598 = call i128 @rmw_and(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok598 = icmp eq i128 %r598, 0
  %m598 = load i128, ptr @cell, align 16
  %mok598 = icmp eq i128 %m598, 0
  %ok598 = and i1 %rok598, %mok598
  call void @check(i1 %ok598, ptr @rmw_and_name)
  store i128 0, ptr @cell, align 16
  %r599 = call i128 @rmw_and(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok599 = icmp eq i128 %r599, 0
  %m599 = load i128, ptr @cell, align 16
  %mok599 = icmp eq i128 %m599, 0
  %ok599 = and i1 %rok599, %mok599
  call void @check(i1 %ok599, ptr @rmw_and_name)
  store i128 0, ptr @cell, align 16
  %r600 = call i128 @rmw_and(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok600 = icmp eq i128 %r600, 0
  %m600 = load i128, ptr @cell, align 16
  %mok600 = icmp eq i128 %m600, 0
  %ok600 = and i1 %rok600, %mok600
  call void @check(i1 %ok600, ptr @rmw_and_name)
  store i128 1, ptr @cell, align 16
  %r601 = call i128 @rmw_and(ptr @cell, i128 0)
  %rok601 = icmp eq i128 %r601, 1
  %m601 = load i128, ptr @cell, align 16
  %mok601 = icmp eq i128 %m601, 0
  %ok601 = and i1 %rok601, %mok601
  call void @check(i1 %ok601, ptr @rmw_and_name)
  store i128 1, ptr @cell, align 16
  %r602 = call i128 @rmw_and(ptr @cell, i128 1)
  %rok602 = icmp eq i128 %r602, 1
  %m602 = load i128, ptr @cell, align 16
  %mok602 = icmp eq i128 %m602, 1
  %ok602 = and i1 %rok602, %mok602
  call void @check(i1 %ok602, ptr @rmw_and_name)
  store i128 1, ptr @cell, align 16
  %r603 = call i128 @rmw_and(ptr @cell, i128 -1)
  %rok603 = icmp eq i128 %r603, 1
  %m603 = load i128, ptr @cell, align 16
  %mok603 = icmp eq i128 %m603, 1
  %ok603 = and i1 %rok603, %mok603
  call void @check(i1 %ok603, ptr @rmw_and_name)
  store i128 1, ptr @cell, align 16
  %r604 = call i128 @rmw_and(ptr @cell, i128 18446744073709551616)
  %rok604 = icmp eq i128 %r604, 1
  %m604 = load i128, ptr @cell, align 16
  %mok604 = icmp eq i128 %m604, 0
  %ok604 = and i1 %rok604, %mok604
  call void @check(i1 %ok604, ptr @rmw_and_name)
  store i128 1, ptr @cell, align 16
  %r605 = call i128 @rmw_and(ptr @cell, i128 18446744073709551615)
  %rok605 = icmp eq i128 %r605, 1
  %m605 = load i128, ptr @cell, align 16
  %mok605 = icmp eq i128 %m605, 1
  %ok605 = and i1 %rok605, %mok605
  call void @check(i1 %ok605, ptr @rmw_and_name)
  store i128 1, ptr @cell, align 16
  %r606 = call i128 @rmw_and(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok606 = icmp eq i128 %r606, 1
  %m606 = load i128, ptr @cell, align 16
  %mok606 = icmp eq i128 %m606, 0
  %ok606 = and i1 %rok606, %mok606
  call void @check(i1 %ok606, ptr @rmw_and_name)
  store i128 1, ptr @cell, align 16
  %r607 = call i128 @rmw_and(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok607 = icmp eq i128 %r607, 1
  %m607 = load i128, ptr @cell, align 16
  %mok607 = icmp eq i128 %m607, 1
  %ok607 = and i1 %rok607, %mok607
  call void @check(i1 %ok607, ptr @rmw_and_name)
  store i128 1, ptr @cell, align 16
  %r608 = call i128 @rmw_and(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok608 = icmp eq i128 %r608, 1
  %m608 = load i128, ptr @cell, align 16
  %mok608 = icmp eq i128 %m608, 0
  %ok608 = and i1 %rok608, %mok608
  call void @check(i1 %ok608, ptr @rmw_and_name)
  store i128 -1, ptr @cell, align 16
  %r609 = call i128 @rmw_and(ptr @cell, i128 0)
  %rok609 = icmp eq i128 %r609, -1
  %m609 = load i128, ptr @cell, align 16
  %mok609 = icmp eq i128 %m609, 0
  %ok609 = and i1 %rok609, %mok609
  call void @check(i1 %ok609, ptr @rmw_and_name)
  store i128 -1, ptr @cell, align 16
  %r610 = call i128 @rmw_and(ptr @cell, i128 1)
  %rok610 = icmp eq i128 %r610, -1
  %m610 = load i128, ptr @cell, align 16
  %mok610 = icmp eq i128 %m610, 1
  %ok610 = and i1 %rok610, %mok610
  call void @check(i1 %ok610, ptr @rmw_and_name)
  store i128 -1, ptr @cell, align 16
  %r611 = call i128 @rmw_and(ptr @cell, i128 -1)
  %rok611 = icmp eq i128 %r611, -1
  %m611 = load i128, ptr @cell, align 16
  %mok611 = icmp eq i128 %m611, -1
  %ok611 = and i1 %rok611, %mok611
  call void @check(i1 %ok611, ptr @rmw_and_name)
  store i128 -1, ptr @cell, align 16
  %r612 = call i128 @rmw_and(ptr @cell, i128 18446744073709551616)
  %rok612 = icmp eq i128 %r612, -1
  %m612 = load i128, ptr @cell, align 16
  %mok612 = icmp eq i128 %m612, 18446744073709551616
  %ok612 = and i1 %rok612, %mok612
  call void @check(i1 %ok612, ptr @rmw_and_name)
  store i128 -1, ptr @cell, align 16
  %r613 = call i128 @rmw_and(ptr @cell, i128 18446744073709551615)
  %rok613 = icmp eq i128 %r613, -1
  %m613 = load i128, ptr @cell, align 16
  %mok613 = icmp eq i128 %m613, 18446744073709551615
  %ok613 = and i1 %rok613, %mok613
  call void @check(i1 %ok613, ptr @rmw_and_name)
  store i128 -1, ptr @cell, align 16
  %r614 = call i128 @rmw_and(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok614 = icmp eq i128 %r614, -1
  %m614 = load i128, ptr @cell, align 16
  %mok614 = icmp eq i128 %m614, -170141183460469231731687303715884105728
  %ok614 = and i1 %rok614, %mok614
  call void @check(i1 %ok614, ptr @rmw_and_name)
  store i128 -1, ptr @cell, align 16
  %r615 = call i128 @rmw_and(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok615 = icmp eq i128 %r615, -1
  %m615 = load i128, ptr @cell, align 16
  %mok615 = icmp eq i128 %m615, 170141183460469231731687303715884105727
  %ok615 = and i1 %rok615, %mok615
  call void @check(i1 %ok615, ptr @rmw_and_name)
  store i128 -1, ptr @cell, align 16
  %r616 = call i128 @rmw_and(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok616 = icmp eq i128 %r616, -1
  %m616 = load i128, ptr @cell, align 16
  %mok616 = icmp eq i128 %m616, 1512366075204170947332355369683137040
  %ok616 = and i1 %rok616, %mok616
  call void @check(i1 %ok616, ptr @rmw_and_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r617 = call i128 @rmw_and(ptr @cell, i128 0)
  %rok617 = icmp eq i128 %r617, 18446744073709551616
  %m617 = load i128, ptr @cell, align 16
  %mok617 = icmp eq i128 %m617, 0
  %ok617 = and i1 %rok617, %mok617
  call void @check(i1 %ok617, ptr @rmw_and_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r618 = call i128 @rmw_and(ptr @cell, i128 1)
  %rok618 = icmp eq i128 %r618, 18446744073709551616
  %m618 = load i128, ptr @cell, align 16
  %mok618 = icmp eq i128 %m618, 0
  %ok618 = and i1 %rok618, %mok618
  call void @check(i1 %ok618, ptr @rmw_and_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r619 = call i128 @rmw_and(ptr @cell, i128 -1)
  %rok619 = icmp eq i128 %r619, 18446744073709551616
  %m619 = load i128, ptr @cell, align 16
  %mok619 = icmp eq i128 %m619, 18446744073709551616
  %ok619 = and i1 %rok619, %mok619
  call void @check(i1 %ok619, ptr @rmw_and_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r620 = call i128 @rmw_and(ptr @cell, i128 18446744073709551616)
  %rok620 = icmp eq i128 %r620, 18446744073709551616
  %m620 = load i128, ptr @cell, align 16
  %mok620 = icmp eq i128 %m620, 18446744073709551616
  %ok620 = and i1 %rok620, %mok620
  call void @check(i1 %ok620, ptr @rmw_and_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r621 = call i128 @rmw_and(ptr @cell, i128 18446744073709551615)
  %rok621 = icmp eq i128 %r621, 18446744073709551616
  %m621 = load i128, ptr @cell, align 16
  %mok621 = icmp eq i128 %m621, 0
  %ok621 = and i1 %rok621, %mok621
  call void @check(i1 %ok621, ptr @rmw_and_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r622 = call i128 @rmw_and(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok622 = icmp eq i128 %r622, 18446744073709551616
  %m622 = load i128, ptr @cell, align 16
  %mok622 = icmp eq i128 %m622, 0
  %ok622 = and i1 %rok622, %mok622
  call void @check(i1 %ok622, ptr @rmw_and_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r623 = call i128 @rmw_and(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok623 = icmp eq i128 %r623, 18446744073709551616
  %m623 = load i128, ptr @cell, align 16
  %mok623 = icmp eq i128 %m623, 18446744073709551616
  %ok623 = and i1 %rok623, %mok623
  call void @check(i1 %ok623, ptr @rmw_and_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r624 = call i128 @rmw_and(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok624 = icmp eq i128 %r624, 18446744073709551616
  %m624 = load i128, ptr @cell, align 16
  %mok624 = icmp eq i128 %m624, 18446744073709551616
  %ok624 = and i1 %rok624, %mok624
  call void @check(i1 %ok624, ptr @rmw_and_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r625 = call i128 @rmw_and(ptr @cell, i128 0)
  %rok625 = icmp eq i128 %r625, 18446744073709551615
  %m625 = load i128, ptr @cell, align 16
  %mok625 = icmp eq i128 %m625, 0
  %ok625 = and i1 %rok625, %mok625
  call void @check(i1 %ok625, ptr @rmw_and_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r626 = call i128 @rmw_and(ptr @cell, i128 1)
  %rok626 = icmp eq i128 %r626, 18446744073709551615
  %m626 = load i128, ptr @cell, align 16
  %mok626 = icmp eq i128 %m626, 1
  %ok626 = and i1 %rok626, %mok626
  call void @check(i1 %ok626, ptr @rmw_and_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r627 = call i128 @rmw_and(ptr @cell, i128 -1)
  %rok627 = icmp eq i128 %r627, 18446744073709551615
  %m627 = load i128, ptr @cell, align 16
  %mok627 = icmp eq i128 %m627, 18446744073709551615
  %ok627 = and i1 %rok627, %mok627
  call void @check(i1 %ok627, ptr @rmw_and_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r628 = call i128 @rmw_and(ptr @cell, i128 18446744073709551616)
  %rok628 = icmp eq i128 %r628, 18446744073709551615
  %m628 = load i128, ptr @cell, align 16
  %mok628 = icmp eq i128 %m628, 0
  %ok628 = and i1 %rok628, %mok628
  call void @check(i1 %ok628, ptr @rmw_and_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r629 = call i128 @rmw_and(ptr @cell, i128 18446744073709551615)
  %rok629 = icmp eq i128 %r629, 18446744073709551615
  %m629 = load i128, ptr @cell, align 16
  %mok629 = icmp eq i128 %m629, 18446744073709551615
  %ok629 = and i1 %rok629, %mok629
  call void @check(i1 %ok629, ptr @rmw_and_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r630 = call i128 @rmw_and(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok630 = icmp eq i128 %r630, 18446744073709551615
  %m630 = load i128, ptr @cell, align 16
  %mok630 = icmp eq i128 %m630, 0
  %ok630 = and i1 %rok630, %mok630
  call void @check(i1 %ok630, ptr @rmw_and_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r631 = call i128 @rmw_and(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok631 = icmp eq i128 %r631, 18446744073709551615
  %m631 = load i128, ptr @cell, align 16
  %mok631 = icmp eq i128 %m631, 18446744073709551615
  %ok631 = and i1 %rok631, %mok631
  call void @check(i1 %ok631, ptr @rmw_and_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r632 = call i128 @rmw_and(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok632 = icmp eq i128 %r632, 18446744073709551615
  %m632 = load i128, ptr @cell, align 16
  %mok632 = icmp eq i128 %m632, 18364758544493064720
  %ok632 = and i1 %rok632, %mok632
  call void @check(i1 %ok632, ptr @rmw_and_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r633 = call i128 @rmw_and(ptr @cell, i128 0)
  %rok633 = icmp eq i128 %r633, -170141183460469231731687303715884105728
  %m633 = load i128, ptr @cell, align 16
  %mok633 = icmp eq i128 %m633, 0
  %ok633 = and i1 %rok633, %mok633
  call void @check(i1 %ok633, ptr @rmw_and_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r634 = call i128 @rmw_and(ptr @cell, i128 1)
  %rok634 = icmp eq i128 %r634, -170141183460469231731687303715884105728
  %m634 = load i128, ptr @cell, align 16
  %mok634 = icmp eq i128 %m634, 0
  %ok634 = and i1 %rok634, %mok634
  call void @check(i1 %ok634, ptr @rmw_and_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r635 = call i128 @rmw_and(ptr @cell, i128 -1)
  %rok635 = icmp eq i128 %r635, -170141183460469231731687303715884105728
  %m635 = load i128, ptr @cell, align 16
  %mok635 = icmp eq i128 %m635, -170141183460469231731687303715884105728
  %ok635 = and i1 %rok635, %mok635
  call void @check(i1 %ok635, ptr @rmw_and_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r636 = call i128 @rmw_and(ptr @cell, i128 18446744073709551616)
  %rok636 = icmp eq i128 %r636, -170141183460469231731687303715884105728
  %m636 = load i128, ptr @cell, align 16
  %mok636 = icmp eq i128 %m636, 0
  %ok636 = and i1 %rok636, %mok636
  call void @check(i1 %ok636, ptr @rmw_and_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r637 = call i128 @rmw_and(ptr @cell, i128 18446744073709551615)
  %rok637 = icmp eq i128 %r637, -170141183460469231731687303715884105728
  %m637 = load i128, ptr @cell, align 16
  %mok637 = icmp eq i128 %m637, 0
  %ok637 = and i1 %rok637, %mok637
  call void @check(i1 %ok637, ptr @rmw_and_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r638 = call i128 @rmw_and(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok638 = icmp eq i128 %r638, -170141183460469231731687303715884105728
  %m638 = load i128, ptr @cell, align 16
  %mok638 = icmp eq i128 %m638, -170141183460469231731687303715884105728
  %ok638 = and i1 %rok638, %mok638
  call void @check(i1 %ok638, ptr @rmw_and_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r639 = call i128 @rmw_and(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok639 = icmp eq i128 %r639, -170141183460469231731687303715884105728
  %m639 = load i128, ptr @cell, align 16
  %mok639 = icmp eq i128 %m639, 0
  %ok639 = and i1 %rok639, %mok639
  call void @check(i1 %ok639, ptr @rmw_and_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r640 = call i128 @rmw_and(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok640 = icmp eq i128 %r640, -170141183460469231731687303715884105728
  %m640 = load i128, ptr @cell, align 16
  %mok640 = icmp eq i128 %m640, 0
  %ok640 = and i1 %rok640, %mok640
  call void @check(i1 %ok640, ptr @rmw_and_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r641 = call i128 @rmw_and(ptr @cell, i128 0)
  %rok641 = icmp eq i128 %r641, 170141183460469231731687303715884105727
  %m641 = load i128, ptr @cell, align 16
  %mok641 = icmp eq i128 %m641, 0
  %ok641 = and i1 %rok641, %mok641
  call void @check(i1 %ok641, ptr @rmw_and_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r642 = call i128 @rmw_and(ptr @cell, i128 1)
  %rok642 = icmp eq i128 %r642, 170141183460469231731687303715884105727
  %m642 = load i128, ptr @cell, align 16
  %mok642 = icmp eq i128 %m642, 1
  %ok642 = and i1 %rok642, %mok642
  call void @check(i1 %ok642, ptr @rmw_and_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r643 = call i128 @rmw_and(ptr @cell, i128 -1)
  %rok643 = icmp eq i128 %r643, 170141183460469231731687303715884105727
  %m643 = load i128, ptr @cell, align 16
  %mok643 = icmp eq i128 %m643, 170141183460469231731687303715884105727
  %ok643 = and i1 %rok643, %mok643
  call void @check(i1 %ok643, ptr @rmw_and_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r644 = call i128 @rmw_and(ptr @cell, i128 18446744073709551616)
  %rok644 = icmp eq i128 %r644, 170141183460469231731687303715884105727
  %m644 = load i128, ptr @cell, align 16
  %mok644 = icmp eq i128 %m644, 18446744073709551616
  %ok644 = and i1 %rok644, %mok644
  call void @check(i1 %ok644, ptr @rmw_and_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r645 = call i128 @rmw_and(ptr @cell, i128 18446744073709551615)
  %rok645 = icmp eq i128 %r645, 170141183460469231731687303715884105727
  %m645 = load i128, ptr @cell, align 16
  %mok645 = icmp eq i128 %m645, 18446744073709551615
  %ok645 = and i1 %rok645, %mok645
  call void @check(i1 %ok645, ptr @rmw_and_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r646 = call i128 @rmw_and(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok646 = icmp eq i128 %r646, 170141183460469231731687303715884105727
  %m646 = load i128, ptr @cell, align 16
  %mok646 = icmp eq i128 %m646, 0
  %ok646 = and i1 %rok646, %mok646
  call void @check(i1 %ok646, ptr @rmw_and_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r647 = call i128 @rmw_and(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok647 = icmp eq i128 %r647, 170141183460469231731687303715884105727
  %m647 = load i128, ptr @cell, align 16
  %mok647 = icmp eq i128 %m647, 170141183460469231731687303715884105727
  %ok647 = and i1 %rok647, %mok647
  call void @check(i1 %ok647, ptr @rmw_and_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r648 = call i128 @rmw_and(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok648 = icmp eq i128 %r648, 170141183460469231731687303715884105727
  %m648 = load i128, ptr @cell, align 16
  %mok648 = icmp eq i128 %m648, 1512366075204170947332355369683137040
  %ok648 = and i1 %rok648, %mok648
  call void @check(i1 %ok648, ptr @rmw_and_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r649 = call i128 @rmw_and(ptr @cell, i128 0)
  %rok649 = icmp eq i128 %r649, 1512366075204170947332355369683137040
  %m649 = load i128, ptr @cell, align 16
  %mok649 = icmp eq i128 %m649, 0
  %ok649 = and i1 %rok649, %mok649
  call void @check(i1 %ok649, ptr @rmw_and_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r650 = call i128 @rmw_and(ptr @cell, i128 1)
  %rok650 = icmp eq i128 %r650, 1512366075204170947332355369683137040
  %m650 = load i128, ptr @cell, align 16
  %mok650 = icmp eq i128 %m650, 0
  %ok650 = and i1 %rok650, %mok650
  call void @check(i1 %ok650, ptr @rmw_and_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r651 = call i128 @rmw_and(ptr @cell, i128 -1)
  %rok651 = icmp eq i128 %r651, 1512366075204170947332355369683137040
  %m651 = load i128, ptr @cell, align 16
  %mok651 = icmp eq i128 %m651, 1512366075204170947332355369683137040
  %ok651 = and i1 %rok651, %mok651
  call void @check(i1 %ok651, ptr @rmw_and_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r652 = call i128 @rmw_and(ptr @cell, i128 18446744073709551616)
  %rok652 = icmp eq i128 %r652, 1512366075204170947332355369683137040
  %m652 = load i128, ptr @cell, align 16
  %mok652 = icmp eq i128 %m652, 18446744073709551616
  %ok652 = and i1 %rok652, %mok652
  call void @check(i1 %ok652, ptr @rmw_and_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r653 = call i128 @rmw_and(ptr @cell, i128 18446744073709551615)
  %rok653 = icmp eq i128 %r653, 1512366075204170947332355369683137040
  %m653 = load i128, ptr @cell, align 16
  %mok653 = icmp eq i128 %m653, 18364758544493064720
  %ok653 = and i1 %rok653, %mok653
  call void @check(i1 %ok653, ptr @rmw_and_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r654 = call i128 @rmw_and(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok654 = icmp eq i128 %r654, 1512366075204170947332355369683137040
  %m654 = load i128, ptr @cell, align 16
  %mok654 = icmp eq i128 %m654, 0
  %ok654 = and i1 %rok654, %mok654
  call void @check(i1 %ok654, ptr @rmw_and_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r655 = call i128 @rmw_and(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok655 = icmp eq i128 %r655, 1512366075204170947332355369683137040
  %m655 = load i128, ptr @cell, align 16
  %mok655 = icmp eq i128 %m655, 1512366075204170947332355369683137040
  %ok655 = and i1 %rok655, %mok655
  call void @check(i1 %ok655, ptr @rmw_and_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r656 = call i128 @rmw_and(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok656 = icmp eq i128 %r656, 1512366075204170947332355369683137040
  %m656 = load i128, ptr @cell, align 16
  %mok656 = icmp eq i128 %m656, 1512366075204170947332355369683137040
  %ok656 = and i1 %rok656, %mok656
  call void @check(i1 %ok656, ptr @rmw_and_name)
  store i128 0, ptr @cell, align 16
  %r657 = call i128 @rmw_or(ptr @cell, i128 0)
  %rok657 = icmp eq i128 %r657, 0
  %m657 = load i128, ptr @cell, align 16
  %mok657 = icmp eq i128 %m657, 0
  %ok657 = and i1 %rok657, %mok657
  call void @check(i1 %ok657, ptr @rmw_or_name)
  store i128 0, ptr @cell, align 16
  %r658 = call i128 @rmw_or(ptr @cell, i128 1)
  %rok658 = icmp eq i128 %r658, 0
  %m658 = load i128, ptr @cell, align 16
  %mok658 = icmp eq i128 %m658, 1
  %ok658 = and i1 %rok658, %mok658
  call void @check(i1 %ok658, ptr @rmw_or_name)
  store i128 0, ptr @cell, align 16
  %r659 = call i128 @rmw_or(ptr @cell, i128 -1)
  %rok659 = icmp eq i128 %r659, 0
  %m659 = load i128, ptr @cell, align 16
  %mok659 = icmp eq i128 %m659, -1
  %ok659 = and i1 %rok659, %mok659
  call void @check(i1 %ok659, ptr @rmw_or_name)
  store i128 0, ptr @cell, align 16
  %r660 = call i128 @rmw_or(ptr @cell, i128 18446744073709551616)
  %rok660 = icmp eq i128 %r660, 0
  %m660 = load i128, ptr @cell, align 16
  %mok660 = icmp eq i128 %m660, 18446744073709551616
  %ok660 = and i1 %rok660, %mok660
  call void @check(i1 %ok660, ptr @rmw_or_name)
  store i128 0, ptr @cell, align 16
  %r661 = call i128 @rmw_or(ptr @cell, i128 18446744073709551615)
  %rok661 = icmp eq i128 %r661, 0
  %m661 = load i128, ptr @cell, align 16
  %mok661 = icmp eq i128 %m661, 18446744073709551615
  %ok661 = and i1 %rok661, %mok661
  call void @check(i1 %ok661, ptr @rmw_or_name)
  store i128 0, ptr @cell, align 16
  %r662 = call i128 @rmw_or(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok662 = icmp eq i128 %r662, 0
  %m662 = load i128, ptr @cell, align 16
  %mok662 = icmp eq i128 %m662, -170141183460469231731687303715884105728
  %ok662 = and i1 %rok662, %mok662
  call void @check(i1 %ok662, ptr @rmw_or_name)
  store i128 0, ptr @cell, align 16
  %r663 = call i128 @rmw_or(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok663 = icmp eq i128 %r663, 0
  %m663 = load i128, ptr @cell, align 16
  %mok663 = icmp eq i128 %m663, 170141183460469231731687303715884105727
  %ok663 = and i1 %rok663, %mok663
  call void @check(i1 %ok663, ptr @rmw_or_name)
  store i128 0, ptr @cell, align 16
  %r664 = call i128 @rmw_or(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok664 = icmp eq i128 %r664, 0
  %m664 = load i128, ptr @cell, align 16
  %mok664 = icmp eq i128 %m664, 1512366075204170947332355369683137040
  %ok664 = and i1 %rok664, %mok664
  call void @check(i1 %ok664, ptr @rmw_or_name)
  store i128 1, ptr @cell, align 16
  %r665 = call i128 @rmw_or(ptr @cell, i128 0)
  %rok665 = icmp eq i128 %r665, 1
  %m665 = load i128, ptr @cell, align 16
  %mok665 = icmp eq i128 %m665, 1
  %ok665 = and i1 %rok665, %mok665
  call void @check(i1 %ok665, ptr @rmw_or_name)
  store i128 1, ptr @cell, align 16
  %r666 = call i128 @rmw_or(ptr @cell, i128 1)
  %rok666 = icmp eq i128 %r666, 1
  %m666 = load i128, ptr @cell, align 16
  %mok666 = icmp eq i128 %m666, 1
  %ok666 = and i1 %rok666, %mok666
  call void @check(i1 %ok666, ptr @rmw_or_name)
  store i128 1, ptr @cell, align 16
  %r667 = call i128 @rmw_or(ptr @cell, i128 -1)
  %rok667 = icmp eq i128 %r667, 1
  %m667 = load i128, ptr @cell, align 16
  %mok667 = icmp eq i128 %m667, -1
  %ok667 = and i1 %rok667, %mok667
  call void @check(i1 %ok667, ptr @rmw_or_name)
  store i128 1, ptr @cell, align 16
  %r668 = call i128 @rmw_or(ptr @cell, i128 18446744073709551616)
  %rok668 = icmp eq i128 %r668, 1
  %m668 = load i128, ptr @cell, align 16
  %mok668 = icmp eq i128 %m668, 18446744073709551617
  %ok668 = and i1 %rok668, %mok668
  call void @check(i1 %ok668, ptr @rmw_or_name)
  store i128 1, ptr @cell, align 16
  %r669 = call i128 @rmw_or(ptr @cell, i128 18446744073709551615)
  %rok669 = icmp eq i128 %r669, 1
  %m669 = load i128, ptr @cell, align 16
  %mok669 = icmp eq i128 %m669, 18446744073709551615
  %ok669 = and i1 %rok669, %mok669
  call void @check(i1 %ok669, ptr @rmw_or_name)
  store i128 1, ptr @cell, align 16
  %r670 = call i128 @rmw_or(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok670 = icmp eq i128 %r670, 1
  %m670 = load i128, ptr @cell, align 16
  %mok670 = icmp eq i128 %m670, -170141183460469231731687303715884105727
  %ok670 = and i1 %rok670, %mok670
  call void @check(i1 %ok670, ptr @rmw_or_name)
  store i128 1, ptr @cell, align 16
  %r671 = call i128 @rmw_or(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok671 = icmp eq i128 %r671, 1
  %m671 = load i128, ptr @cell, align 16
  %mok671 = icmp eq i128 %m671, 170141183460469231731687303715884105727
  %ok671 = and i1 %rok671, %mok671
  call void @check(i1 %ok671, ptr @rmw_or_name)
  store i128 1, ptr @cell, align 16
  %r672 = call i128 @rmw_or(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok672 = icmp eq i128 %r672, 1
  %m672 = load i128, ptr @cell, align 16
  %mok672 = icmp eq i128 %m672, 1512366075204170947332355369683137041
  %ok672 = and i1 %rok672, %mok672
  call void @check(i1 %ok672, ptr @rmw_or_name)
  store i128 -1, ptr @cell, align 16
  %r673 = call i128 @rmw_or(ptr @cell, i128 0)
  %rok673 = icmp eq i128 %r673, -1
  %m673 = load i128, ptr @cell, align 16
  %mok673 = icmp eq i128 %m673, -1
  %ok673 = and i1 %rok673, %mok673
  call void @check(i1 %ok673, ptr @rmw_or_name)
  store i128 -1, ptr @cell, align 16
  %r674 = call i128 @rmw_or(ptr @cell, i128 1)
  %rok674 = icmp eq i128 %r674, -1
  %m674 = load i128, ptr @cell, align 16
  %mok674 = icmp eq i128 %m674, -1
  %ok674 = and i1 %rok674, %mok674
  call void @check(i1 %ok674, ptr @rmw_or_name)
  store i128 -1, ptr @cell, align 16
  %r675 = call i128 @rmw_or(ptr @cell, i128 -1)
  %rok675 = icmp eq i128 %r675, -1
  %m675 = load i128, ptr @cell, align 16
  %mok675 = icmp eq i128 %m675, -1
  %ok675 = and i1 %rok675, %mok675
  call void @check(i1 %ok675, ptr @rmw_or_name)
  store i128 -1, ptr @cell, align 16
  %r676 = call i128 @rmw_or(ptr @cell, i128 18446744073709551616)
  %rok676 = icmp eq i128 %r676, -1
  %m676 = load i128, ptr @cell, align 16
  %mok676 = icmp eq i128 %m676, -1
  %ok676 = and i1 %rok676, %mok676
  call void @check(i1 %ok676, ptr @rmw_or_name)
  store i128 -1, ptr @cell, align 16
  %r677 = call i128 @rmw_or(ptr @cell, i128 18446744073709551615)
  %rok677 = icmp eq i128 %r677, -1
  %m677 = load i128, ptr @cell, align 16
  %mok677 = icmp eq i128 %m677, -1
  %ok677 = and i1 %rok677, %mok677
  call void @check(i1 %ok677, ptr @rmw_or_name)
  store i128 -1, ptr @cell, align 16
  %r678 = call i128 @rmw_or(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok678 = icmp eq i128 %r678, -1
  %m678 = load i128, ptr @cell, align 16
  %mok678 = icmp eq i128 %m678, -1
  %ok678 = and i1 %rok678, %mok678
  call void @check(i1 %ok678, ptr @rmw_or_name)
  store i128 -1, ptr @cell, align 16
  %r679 = call i128 @rmw_or(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok679 = icmp eq i128 %r679, -1
  %m679 = load i128, ptr @cell, align 16
  %mok679 = icmp eq i128 %m679, -1
  %ok679 = and i1 %rok679, %mok679
  call void @check(i1 %ok679, ptr @rmw_or_name)
  store i128 -1, ptr @cell, align 16
  %r680 = call i128 @rmw_or(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok680 = icmp eq i128 %r680, -1
  %m680 = load i128, ptr @cell, align 16
  %mok680 = icmp eq i128 %m680, -1
  %ok680 = and i1 %rok680, %mok680
  call void @check(i1 %ok680, ptr @rmw_or_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r681 = call i128 @rmw_or(ptr @cell, i128 0)
  %rok681 = icmp eq i128 %r681, 18446744073709551616
  %m681 = load i128, ptr @cell, align 16
  %mok681 = icmp eq i128 %m681, 18446744073709551616
  %ok681 = and i1 %rok681, %mok681
  call void @check(i1 %ok681, ptr @rmw_or_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r682 = call i128 @rmw_or(ptr @cell, i128 1)
  %rok682 = icmp eq i128 %r682, 18446744073709551616
  %m682 = load i128, ptr @cell, align 16
  %mok682 = icmp eq i128 %m682, 18446744073709551617
  %ok682 = and i1 %rok682, %mok682
  call void @check(i1 %ok682, ptr @rmw_or_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r683 = call i128 @rmw_or(ptr @cell, i128 -1)
  %rok683 = icmp eq i128 %r683, 18446744073709551616
  %m683 = load i128, ptr @cell, align 16
  %mok683 = icmp eq i128 %m683, -1
  %ok683 = and i1 %rok683, %mok683
  call void @check(i1 %ok683, ptr @rmw_or_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r684 = call i128 @rmw_or(ptr @cell, i128 18446744073709551616)
  %rok684 = icmp eq i128 %r684, 18446744073709551616
  %m684 = load i128, ptr @cell, align 16
  %mok684 = icmp eq i128 %m684, 18446744073709551616
  %ok684 = and i1 %rok684, %mok684
  call void @check(i1 %ok684, ptr @rmw_or_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r685 = call i128 @rmw_or(ptr @cell, i128 18446744073709551615)
  %rok685 = icmp eq i128 %r685, 18446744073709551616
  %m685 = load i128, ptr @cell, align 16
  %mok685 = icmp eq i128 %m685, 36893488147419103231
  %ok685 = and i1 %rok685, %mok685
  call void @check(i1 %ok685, ptr @rmw_or_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r686 = call i128 @rmw_or(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok686 = icmp eq i128 %r686, 18446744073709551616
  %m686 = load i128, ptr @cell, align 16
  %mok686 = icmp eq i128 %m686, -170141183460469231713240559642174554112
  %ok686 = and i1 %rok686, %mok686
  call void @check(i1 %ok686, ptr @rmw_or_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r687 = call i128 @rmw_or(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok687 = icmp eq i128 %r687, 18446744073709551616
  %m687 = load i128, ptr @cell, align 16
  %mok687 = icmp eq i128 %m687, 170141183460469231731687303715884105727
  %ok687 = and i1 %rok687, %mok687
  call void @check(i1 %ok687, ptr @rmw_or_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r688 = call i128 @rmw_or(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok688 = icmp eq i128 %r688, 18446744073709551616
  %m688 = load i128, ptr @cell, align 16
  %mok688 = icmp eq i128 %m688, 1512366075204170947332355369683137040
  %ok688 = and i1 %rok688, %mok688
  call void @check(i1 %ok688, ptr @rmw_or_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r689 = call i128 @rmw_or(ptr @cell, i128 0)
  %rok689 = icmp eq i128 %r689, 18446744073709551615
  %m689 = load i128, ptr @cell, align 16
  %mok689 = icmp eq i128 %m689, 18446744073709551615
  %ok689 = and i1 %rok689, %mok689
  call void @check(i1 %ok689, ptr @rmw_or_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r690 = call i128 @rmw_or(ptr @cell, i128 1)
  %rok690 = icmp eq i128 %r690, 18446744073709551615
  %m690 = load i128, ptr @cell, align 16
  %mok690 = icmp eq i128 %m690, 18446744073709551615
  %ok690 = and i1 %rok690, %mok690
  call void @check(i1 %ok690, ptr @rmw_or_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r691 = call i128 @rmw_or(ptr @cell, i128 -1)
  %rok691 = icmp eq i128 %r691, 18446744073709551615
  %m691 = load i128, ptr @cell, align 16
  %mok691 = icmp eq i128 %m691, -1
  %ok691 = and i1 %rok691, %mok691
  call void @check(i1 %ok691, ptr @rmw_or_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r692 = call i128 @rmw_or(ptr @cell, i128 18446744073709551616)
  %rok692 = icmp eq i128 %r692, 18446744073709551615
  %m692 = load i128, ptr @cell, align 16
  %mok692 = icmp eq i128 %m692, 36893488147419103231
  %ok692 = and i1 %rok692, %mok692
  call void @check(i1 %ok692, ptr @rmw_or_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r693 = call i128 @rmw_or(ptr @cell, i128 18446744073709551615)
  %rok693 = icmp eq i128 %r693, 18446744073709551615
  %m693 = load i128, ptr @cell, align 16
  %mok693 = icmp eq i128 %m693, 18446744073709551615
  %ok693 = and i1 %rok693, %mok693
  call void @check(i1 %ok693, ptr @rmw_or_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r694 = call i128 @rmw_or(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok694 = icmp eq i128 %r694, 18446744073709551615
  %m694 = load i128, ptr @cell, align 16
  %mok694 = icmp eq i128 %m694, -170141183460469231713240559642174554113
  %ok694 = and i1 %rok694, %mok694
  call void @check(i1 %ok694, ptr @rmw_or_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r695 = call i128 @rmw_or(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok695 = icmp eq i128 %r695, 18446744073709551615
  %m695 = load i128, ptr @cell, align 16
  %mok695 = icmp eq i128 %m695, 170141183460469231731687303715884105727
  %ok695 = and i1 %rok695, %mok695
  call void @check(i1 %ok695, ptr @rmw_or_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r696 = call i128 @rmw_or(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok696 = icmp eq i128 %r696, 18446744073709551615
  %m696 = load i128, ptr @cell, align 16
  %mok696 = icmp eq i128 %m696, 1512366075204170947414340898899623935
  %ok696 = and i1 %rok696, %mok696
  call void @check(i1 %ok696, ptr @rmw_or_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r697 = call i128 @rmw_or(ptr @cell, i128 0)
  %rok697 = icmp eq i128 %r697, -170141183460469231731687303715884105728
  %m697 = load i128, ptr @cell, align 16
  %mok697 = icmp eq i128 %m697, -170141183460469231731687303715884105728
  %ok697 = and i1 %rok697, %mok697
  call void @check(i1 %ok697, ptr @rmw_or_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r698 = call i128 @rmw_or(ptr @cell, i128 1)
  %rok698 = icmp eq i128 %r698, -170141183460469231731687303715884105728
  %m698 = load i128, ptr @cell, align 16
  %mok698 = icmp eq i128 %m698, -170141183460469231731687303715884105727
  %ok698 = and i1 %rok698, %mok698
  call void @check(i1 %ok698, ptr @rmw_or_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r699 = call i128 @rmw_or(ptr @cell, i128 -1)
  %rok699 = icmp eq i128 %r699, -170141183460469231731687303715884105728
  %m699 = load i128, ptr @cell, align 16
  %mok699 = icmp eq i128 %m699, -1
  %ok699 = and i1 %rok699, %mok699
  call void @check(i1 %ok699, ptr @rmw_or_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r700 = call i128 @rmw_or(ptr @cell, i128 18446744073709551616)
  %rok700 = icmp eq i128 %r700, -170141183460469231731687303715884105728
  %m700 = load i128, ptr @cell, align 16
  %mok700 = icmp eq i128 %m700, -170141183460469231713240559642174554112
  %ok700 = and i1 %rok700, %mok700
  call void @check(i1 %ok700, ptr @rmw_or_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r701 = call i128 @rmw_or(ptr @cell, i128 18446744073709551615)
  %rok701 = icmp eq i128 %r701, -170141183460469231731687303715884105728
  %m701 = load i128, ptr @cell, align 16
  %mok701 = icmp eq i128 %m701, -170141183460469231713240559642174554113
  %ok701 = and i1 %rok701, %mok701
  call void @check(i1 %ok701, ptr @rmw_or_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r702 = call i128 @rmw_or(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok702 = icmp eq i128 %r702, -170141183460469231731687303715884105728
  %m702 = load i128, ptr @cell, align 16
  %mok702 = icmp eq i128 %m702, -170141183460469231731687303715884105728
  %ok702 = and i1 %rok702, %mok702
  call void @check(i1 %ok702, ptr @rmw_or_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r703 = call i128 @rmw_or(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok703 = icmp eq i128 %r703, -170141183460469231731687303715884105728
  %m703 = load i128, ptr @cell, align 16
  %mok703 = icmp eq i128 %m703, -1
  %ok703 = and i1 %rok703, %mok703
  call void @check(i1 %ok703, ptr @rmw_or_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r704 = call i128 @rmw_or(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok704 = icmp eq i128 %r704, -170141183460469231731687303715884105728
  %m704 = load i128, ptr @cell, align 16
  %mok704 = icmp eq i128 %m704, -168628817385265060784354948346200968688
  %ok704 = and i1 %rok704, %mok704
  call void @check(i1 %ok704, ptr @rmw_or_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r705 = call i128 @rmw_or(ptr @cell, i128 0)
  %rok705 = icmp eq i128 %r705, 170141183460469231731687303715884105727
  %m705 = load i128, ptr @cell, align 16
  %mok705 = icmp eq i128 %m705, 170141183460469231731687303715884105727
  %ok705 = and i1 %rok705, %mok705
  call void @check(i1 %ok705, ptr @rmw_or_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r706 = call i128 @rmw_or(ptr @cell, i128 1)
  %rok706 = icmp eq i128 %r706, 170141183460469231731687303715884105727
  %m706 = load i128, ptr @cell, align 16
  %mok706 = icmp eq i128 %m706, 170141183460469231731687303715884105727
  %ok706 = and i1 %rok706, %mok706
  call void @check(i1 %ok706, ptr @rmw_or_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r707 = call i128 @rmw_or(ptr @cell, i128 -1)
  %rok707 = icmp eq i128 %r707, 170141183460469231731687303715884105727
  %m707 = load i128, ptr @cell, align 16
  %mok707 = icmp eq i128 %m707, -1
  %ok707 = and i1 %rok707, %mok707
  call void @check(i1 %ok707, ptr @rmw_or_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r708 = call i128 @rmw_or(ptr @cell, i128 18446744073709551616)
  %rok708 = icmp eq i128 %r708, 170141183460469231731687303715884105727
  %m708 = load i128, ptr @cell, align 16
  %mok708 = icmp eq i128 %m708, 170141183460469231731687303715884105727
  %ok708 = and i1 %rok708, %mok708
  call void @check(i1 %ok708, ptr @rmw_or_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r709 = call i128 @rmw_or(ptr @cell, i128 18446744073709551615)
  %rok709 = icmp eq i128 %r709, 170141183460469231731687303715884105727
  %m709 = load i128, ptr @cell, align 16
  %mok709 = icmp eq i128 %m709, 170141183460469231731687303715884105727
  %ok709 = and i1 %rok709, %mok709
  call void @check(i1 %ok709, ptr @rmw_or_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r710 = call i128 @rmw_or(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok710 = icmp eq i128 %r710, 170141183460469231731687303715884105727
  %m710 = load i128, ptr @cell, align 16
  %mok710 = icmp eq i128 %m710, -1
  %ok710 = and i1 %rok710, %mok710
  call void @check(i1 %ok710, ptr @rmw_or_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r711 = call i128 @rmw_or(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok711 = icmp eq i128 %r711, 170141183460469231731687303715884105727
  %m711 = load i128, ptr @cell, align 16
  %mok711 = icmp eq i128 %m711, 170141183460469231731687303715884105727
  %ok711 = and i1 %rok711, %mok711
  call void @check(i1 %ok711, ptr @rmw_or_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r712 = call i128 @rmw_or(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok712 = icmp eq i128 %r712, 170141183460469231731687303715884105727
  %m712 = load i128, ptr @cell, align 16
  %mok712 = icmp eq i128 %m712, 170141183460469231731687303715884105727
  %ok712 = and i1 %rok712, %mok712
  call void @check(i1 %ok712, ptr @rmw_or_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r713 = call i128 @rmw_or(ptr @cell, i128 0)
  %rok713 = icmp eq i128 %r713, 1512366075204170947332355369683137040
  %m713 = load i128, ptr @cell, align 16
  %mok713 = icmp eq i128 %m713, 1512366075204170947332355369683137040
  %ok713 = and i1 %rok713, %mok713
  call void @check(i1 %ok713, ptr @rmw_or_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r714 = call i128 @rmw_or(ptr @cell, i128 1)
  %rok714 = icmp eq i128 %r714, 1512366075204170947332355369683137040
  %m714 = load i128, ptr @cell, align 16
  %mok714 = icmp eq i128 %m714, 1512366075204170947332355369683137041
  %ok714 = and i1 %rok714, %mok714
  call void @check(i1 %ok714, ptr @rmw_or_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r715 = call i128 @rmw_or(ptr @cell, i128 -1)
  %rok715 = icmp eq i128 %r715, 1512366075204170947332355369683137040
  %m715 = load i128, ptr @cell, align 16
  %mok715 = icmp eq i128 %m715, -1
  %ok715 = and i1 %rok715, %mok715
  call void @check(i1 %ok715, ptr @rmw_or_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r716 = call i128 @rmw_or(ptr @cell, i128 18446744073709551616)
  %rok716 = icmp eq i128 %r716, 1512366075204170947332355369683137040
  %m716 = load i128, ptr @cell, align 16
  %mok716 = icmp eq i128 %m716, 1512366075204170947332355369683137040
  %ok716 = and i1 %rok716, %mok716
  call void @check(i1 %ok716, ptr @rmw_or_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r717 = call i128 @rmw_or(ptr @cell, i128 18446744073709551615)
  %rok717 = icmp eq i128 %r717, 1512366075204170947332355369683137040
  %m717 = load i128, ptr @cell, align 16
  %mok717 = icmp eq i128 %m717, 1512366075204170947414340898899623935
  %ok717 = and i1 %rok717, %mok717
  call void @check(i1 %ok717, ptr @rmw_or_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r718 = call i128 @rmw_or(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok718 = icmp eq i128 %r718, 1512366075204170947332355369683137040
  %m718 = load i128, ptr @cell, align 16
  %mok718 = icmp eq i128 %m718, -168628817385265060784354948346200968688
  %ok718 = and i1 %rok718, %mok718
  call void @check(i1 %ok718, ptr @rmw_or_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r719 = call i128 @rmw_or(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok719 = icmp eq i128 %r719, 1512366075204170947332355369683137040
  %m719 = load i128, ptr @cell, align 16
  %mok719 = icmp eq i128 %m719, 170141183460469231731687303715884105727
  %ok719 = and i1 %rok719, %mok719
  call void @check(i1 %ok719, ptr @rmw_or_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r720 = call i128 @rmw_or(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok720 = icmp eq i128 %r720, 1512366075204170947332355369683137040
  %m720 = load i128, ptr @cell, align 16
  %mok720 = icmp eq i128 %m720, 1512366075204170947332355369683137040
  %ok720 = and i1 %rok720, %mok720
  call void @check(i1 %ok720, ptr @rmw_or_name)
  store i128 0, ptr @cell, align 16
  %r721 = call i128 @rmw_xor(ptr @cell, i128 0)
  %rok721 = icmp eq i128 %r721, 0
  %m721 = load i128, ptr @cell, align 16
  %mok721 = icmp eq i128 %m721, 0
  %ok721 = and i1 %rok721, %mok721
  call void @check(i1 %ok721, ptr @rmw_xor_name)
  store i128 0, ptr @cell, align 16
  %r722 = call i128 @rmw_xor(ptr @cell, i128 1)
  %rok722 = icmp eq i128 %r722, 0
  %m722 = load i128, ptr @cell, align 16
  %mok722 = icmp eq i128 %m722, 1
  %ok722 = and i1 %rok722, %mok722
  call void @check(i1 %ok722, ptr @rmw_xor_name)
  store i128 0, ptr @cell, align 16
  %r723 = call i128 @rmw_xor(ptr @cell, i128 -1)
  %rok723 = icmp eq i128 %r723, 0
  %m723 = load i128, ptr @cell, align 16
  %mok723 = icmp eq i128 %m723, -1
  %ok723 = and i1 %rok723, %mok723
  call void @check(i1 %ok723, ptr @rmw_xor_name)
  store i128 0, ptr @cell, align 16
  %r724 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551616)
  %rok724 = icmp eq i128 %r724, 0
  %m724 = load i128, ptr @cell, align 16
  %mok724 = icmp eq i128 %m724, 18446744073709551616
  %ok724 = and i1 %rok724, %mok724
  call void @check(i1 %ok724, ptr @rmw_xor_name)
  store i128 0, ptr @cell, align 16
  %r725 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551615)
  %rok725 = icmp eq i128 %r725, 0
  %m725 = load i128, ptr @cell, align 16
  %mok725 = icmp eq i128 %m725, 18446744073709551615
  %ok725 = and i1 %rok725, %mok725
  call void @check(i1 %ok725, ptr @rmw_xor_name)
  store i128 0, ptr @cell, align 16
  %r726 = call i128 @rmw_xor(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok726 = icmp eq i128 %r726, 0
  %m726 = load i128, ptr @cell, align 16
  %mok726 = icmp eq i128 %m726, -170141183460469231731687303715884105728
  %ok726 = and i1 %rok726, %mok726
  call void @check(i1 %ok726, ptr @rmw_xor_name)
  store i128 0, ptr @cell, align 16
  %r727 = call i128 @rmw_xor(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok727 = icmp eq i128 %r727, 0
  %m727 = load i128, ptr @cell, align 16
  %mok727 = icmp eq i128 %m727, 170141183460469231731687303715884105727
  %ok727 = and i1 %rok727, %mok727
  call void @check(i1 %ok727, ptr @rmw_xor_name)
  store i128 0, ptr @cell, align 16
  %r728 = call i128 @rmw_xor(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok728 = icmp eq i128 %r728, 0
  %m728 = load i128, ptr @cell, align 16
  %mok728 = icmp eq i128 %m728, 1512366075204170947332355369683137040
  %ok728 = and i1 %rok728, %mok728
  call void @check(i1 %ok728, ptr @rmw_xor_name)
  store i128 1, ptr @cell, align 16
  %r729 = call i128 @rmw_xor(ptr @cell, i128 0)
  %rok729 = icmp eq i128 %r729, 1
  %m729 = load i128, ptr @cell, align 16
  %mok729 = icmp eq i128 %m729, 1
  %ok729 = and i1 %rok729, %mok729
  call void @check(i1 %ok729, ptr @rmw_xor_name)
  store i128 1, ptr @cell, align 16
  %r730 = call i128 @rmw_xor(ptr @cell, i128 1)
  %rok730 = icmp eq i128 %r730, 1
  %m730 = load i128, ptr @cell, align 16
  %mok730 = icmp eq i128 %m730, 0
  %ok730 = and i1 %rok730, %mok730
  call void @check(i1 %ok730, ptr @rmw_xor_name)
  store i128 1, ptr @cell, align 16
  %r731 = call i128 @rmw_xor(ptr @cell, i128 -1)
  %rok731 = icmp eq i128 %r731, 1
  %m731 = load i128, ptr @cell, align 16
  %mok731 = icmp eq i128 %m731, -2
  %ok731 = and i1 %rok731, %mok731
  call void @check(i1 %ok731, ptr @rmw_xor_name)
  store i128 1, ptr @cell, align 16
  %r732 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551616)
  %rok732 = icmp eq i128 %r732, 1
  %m732 = load i128, ptr @cell, align 16
  %mok732 = icmp eq i128 %m732, 18446744073709551617
  %ok732 = and i1 %rok732, %mok732
  call void @check(i1 %ok732, ptr @rmw_xor_name)
  store i128 1, ptr @cell, align 16
  %r733 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551615)
  %rok733 = icmp eq i128 %r733, 1
  %m733 = load i128, ptr @cell, align 16
  %mok733 = icmp eq i128 %m733, 18446744073709551614
  %ok733 = and i1 %rok733, %mok733
  call void @check(i1 %ok733, ptr @rmw_xor_name)
  store i128 1, ptr @cell, align 16
  %r734 = call i128 @rmw_xor(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok734 = icmp eq i128 %r734, 1
  %m734 = load i128, ptr @cell, align 16
  %mok734 = icmp eq i128 %m734, -170141183460469231731687303715884105727
  %ok734 = and i1 %rok734, %mok734
  call void @check(i1 %ok734, ptr @rmw_xor_name)
  store i128 1, ptr @cell, align 16
  %r735 = call i128 @rmw_xor(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok735 = icmp eq i128 %r735, 1
  %m735 = load i128, ptr @cell, align 16
  %mok735 = icmp eq i128 %m735, 170141183460469231731687303715884105726
  %ok735 = and i1 %rok735, %mok735
  call void @check(i1 %ok735, ptr @rmw_xor_name)
  store i128 1, ptr @cell, align 16
  %r736 = call i128 @rmw_xor(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok736 = icmp eq i128 %r736, 1
  %m736 = load i128, ptr @cell, align 16
  %mok736 = icmp eq i128 %m736, 1512366075204170947332355369683137041
  %ok736 = and i1 %rok736, %mok736
  call void @check(i1 %ok736, ptr @rmw_xor_name)
  store i128 -1, ptr @cell, align 16
  %r737 = call i128 @rmw_xor(ptr @cell, i128 0)
  %rok737 = icmp eq i128 %r737, -1
  %m737 = load i128, ptr @cell, align 16
  %mok737 = icmp eq i128 %m737, -1
  %ok737 = and i1 %rok737, %mok737
  call void @check(i1 %ok737, ptr @rmw_xor_name)
  store i128 -1, ptr @cell, align 16
  %r738 = call i128 @rmw_xor(ptr @cell, i128 1)
  %rok738 = icmp eq i128 %r738, -1
  %m738 = load i128, ptr @cell, align 16
  %mok738 = icmp eq i128 %m738, -2
  %ok738 = and i1 %rok738, %mok738
  call void @check(i1 %ok738, ptr @rmw_xor_name)
  store i128 -1, ptr @cell, align 16
  %r739 = call i128 @rmw_xor(ptr @cell, i128 -1)
  %rok739 = icmp eq i128 %r739, -1
  %m739 = load i128, ptr @cell, align 16
  %mok739 = icmp eq i128 %m739, 0
  %ok739 = and i1 %rok739, %mok739
  call void @check(i1 %ok739, ptr @rmw_xor_name)
  store i128 -1, ptr @cell, align 16
  %r740 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551616)
  %rok740 = icmp eq i128 %r740, -1
  %m740 = load i128, ptr @cell, align 16
  %mok740 = icmp eq i128 %m740, -18446744073709551617
  %ok740 = and i1 %rok740, %mok740
  call void @check(i1 %ok740, ptr @rmw_xor_name)
  store i128 -1, ptr @cell, align 16
  %r741 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551615)
  %rok741 = icmp eq i128 %r741, -1
  %m741 = load i128, ptr @cell, align 16
  %mok741 = icmp eq i128 %m741, -18446744073709551616
  %ok741 = and i1 %rok741, %mok741
  call void @check(i1 %ok741, ptr @rmw_xor_name)
  store i128 -1, ptr @cell, align 16
  %r742 = call i128 @rmw_xor(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok742 = icmp eq i128 %r742, -1
  %m742 = load i128, ptr @cell, align 16
  %mok742 = icmp eq i128 %m742, 170141183460469231731687303715884105727
  %ok742 = and i1 %rok742, %mok742
  call void @check(i1 %ok742, ptr @rmw_xor_name)
  store i128 -1, ptr @cell, align 16
  %r743 = call i128 @rmw_xor(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok743 = icmp eq i128 %r743, -1
  %m743 = load i128, ptr @cell, align 16
  %mok743 = icmp eq i128 %m743, -170141183460469231731687303715884105728
  %ok743 = and i1 %rok743, %mok743
  call void @check(i1 %ok743, ptr @rmw_xor_name)
  store i128 -1, ptr @cell, align 16
  %r744 = call i128 @rmw_xor(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok744 = icmp eq i128 %r744, -1
  %m744 = load i128, ptr @cell, align 16
  %mok744 = icmp eq i128 %m744, -1512366075204170947332355369683137041
  %ok744 = and i1 %rok744, %mok744
  call void @check(i1 %ok744, ptr @rmw_xor_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r745 = call i128 @rmw_xor(ptr @cell, i128 0)
  %rok745 = icmp eq i128 %r745, 18446744073709551616
  %m745 = load i128, ptr @cell, align 16
  %mok745 = icmp eq i128 %m745, 18446744073709551616
  %ok745 = and i1 %rok745, %mok745
  call void @check(i1 %ok745, ptr @rmw_xor_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r746 = call i128 @rmw_xor(ptr @cell, i128 1)
  %rok746 = icmp eq i128 %r746, 18446744073709551616
  %m746 = load i128, ptr @cell, align 16
  %mok746 = icmp eq i128 %m746, 18446744073709551617
  %ok746 = and i1 %rok746, %mok746
  call void @check(i1 %ok746, ptr @rmw_xor_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r747 = call i128 @rmw_xor(ptr @cell, i128 -1)
  %rok747 = icmp eq i128 %r747, 18446744073709551616
  %m747 = load i128, ptr @cell, align 16
  %mok747 = icmp eq i128 %m747, -18446744073709551617
  %ok747 = and i1 %rok747, %mok747
  call void @check(i1 %ok747, ptr @rmw_xor_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r748 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551616)
  %rok748 = icmp eq i128 %r748, 18446744073709551616
  %m748 = load i128, ptr @cell, align 16
  %mok748 = icmp eq i128 %m748, 0
  %ok748 = and i1 %rok748, %mok748
  call void @check(i1 %ok748, ptr @rmw_xor_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r749 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551615)
  %rok749 = icmp eq i128 %r749, 18446744073709551616
  %m749 = load i128, ptr @cell, align 16
  %mok749 = icmp eq i128 %m749, 36893488147419103231
  %ok749 = and i1 %rok749, %mok749
  call void @check(i1 %ok749, ptr @rmw_xor_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r750 = call i128 @rmw_xor(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok750 = icmp eq i128 %r750, 18446744073709551616
  %m750 = load i128, ptr @cell, align 16
  %mok750 = icmp eq i128 %m750, -170141183460469231713240559642174554112
  %ok750 = and i1 %rok750, %mok750
  call void @check(i1 %ok750, ptr @rmw_xor_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r751 = call i128 @rmw_xor(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok751 = icmp eq i128 %r751, 18446744073709551616
  %m751 = load i128, ptr @cell, align 16
  %mok751 = icmp eq i128 %m751, 170141183460469231713240559642174554111
  %ok751 = and i1 %rok751, %mok751
  call void @check(i1 %ok751, ptr @rmw_xor_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r752 = call i128 @rmw_xor(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok752 = icmp eq i128 %r752, 18446744073709551616
  %m752 = load i128, ptr @cell, align 16
  %mok752 = icmp eq i128 %m752, 1512366075204170928885611295973585424
  %ok752 = and i1 %rok752, %mok752
  call void @check(i1 %ok752, ptr @rmw_xor_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r753 = call i128 @rmw_xor(ptr @cell, i128 0)
  %rok753 = icmp eq i128 %r753, 18446744073709551615
  %m753 = load i128, ptr @cell, align 16
  %mok753 = icmp eq i128 %m753, 18446744073709551615
  %ok753 = and i1 %rok753, %mok753
  call void @check(i1 %ok753, ptr @rmw_xor_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r754 = call i128 @rmw_xor(ptr @cell, i128 1)
  %rok754 = icmp eq i128 %r754, 18446744073709551615
  %m754 = load i128, ptr @cell, align 16
  %mok754 = icmp eq i128 %m754, 18446744073709551614
  %ok754 = and i1 %rok754, %mok754
  call void @check(i1 %ok754, ptr @rmw_xor_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r755 = call i128 @rmw_xor(ptr @cell, i128 -1)
  %rok755 = icmp eq i128 %r755, 18446744073709551615
  %m755 = load i128, ptr @cell, align 16
  %mok755 = icmp eq i128 %m755, -18446744073709551616
  %ok755 = and i1 %rok755, %mok755
  call void @check(i1 %ok755, ptr @rmw_xor_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r756 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551616)
  %rok756 = icmp eq i128 %r756, 18446744073709551615
  %m756 = load i128, ptr @cell, align 16
  %mok756 = icmp eq i128 %m756, 36893488147419103231
  %ok756 = and i1 %rok756, %mok756
  call void @check(i1 %ok756, ptr @rmw_xor_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r757 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551615)
  %rok757 = icmp eq i128 %r757, 18446744073709551615
  %m757 = load i128, ptr @cell, align 16
  %mok757 = icmp eq i128 %m757, 0
  %ok757 = and i1 %rok757, %mok757
  call void @check(i1 %ok757, ptr @rmw_xor_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r758 = call i128 @rmw_xor(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok758 = icmp eq i128 %r758, 18446744073709551615
  %m758 = load i128, ptr @cell, align 16
  %mok758 = icmp eq i128 %m758, -170141183460469231713240559642174554113
  %ok758 = and i1 %rok758, %mok758
  call void @check(i1 %ok758, ptr @rmw_xor_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r759 = call i128 @rmw_xor(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok759 = icmp eq i128 %r759, 18446744073709551615
  %m759 = load i128, ptr @cell, align 16
  %mok759 = icmp eq i128 %m759, 170141183460469231713240559642174554112
  %ok759 = and i1 %rok759, %mok759
  call void @check(i1 %ok759, ptr @rmw_xor_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r760 = call i128 @rmw_xor(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok760 = icmp eq i128 %r760, 18446744073709551615
  %m760 = load i128, ptr @cell, align 16
  %mok760 = icmp eq i128 %m760, 1512366075204170929049582354406559215
  %ok760 = and i1 %rok760, %mok760
  call void @check(i1 %ok760, ptr @rmw_xor_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r761 = call i128 @rmw_xor(ptr @cell, i128 0)
  %rok761 = icmp eq i128 %r761, -170141183460469231731687303715884105728
  %m761 = load i128, ptr @cell, align 16
  %mok761 = icmp eq i128 %m761, -170141183460469231731687303715884105728
  %ok761 = and i1 %rok761, %mok761
  call void @check(i1 %ok761, ptr @rmw_xor_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r762 = call i128 @rmw_xor(ptr @cell, i128 1)
  %rok762 = icmp eq i128 %r762, -170141183460469231731687303715884105728
  %m762 = load i128, ptr @cell, align 16
  %mok762 = icmp eq i128 %m762, -170141183460469231731687303715884105727
  %ok762 = and i1 %rok762, %mok762
  call void @check(i1 %ok762, ptr @rmw_xor_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r763 = call i128 @rmw_xor(ptr @cell, i128 -1)
  %rok763 = icmp eq i128 %r763, -170141183460469231731687303715884105728
  %m763 = load i128, ptr @cell, align 16
  %mok763 = icmp eq i128 %m763, 170141183460469231731687303715884105727
  %ok763 = and i1 %rok763, %mok763
  call void @check(i1 %ok763, ptr @rmw_xor_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r764 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551616)
  %rok764 = icmp eq i128 %r764, -170141183460469231731687303715884105728
  %m764 = load i128, ptr @cell, align 16
  %mok764 = icmp eq i128 %m764, -170141183460469231713240559642174554112
  %ok764 = and i1 %rok764, %mok764
  call void @check(i1 %ok764, ptr @rmw_xor_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r765 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551615)
  %rok765 = icmp eq i128 %r765, -170141183460469231731687303715884105728
  %m765 = load i128, ptr @cell, align 16
  %mok765 = icmp eq i128 %m765, -170141183460469231713240559642174554113
  %ok765 = and i1 %rok765, %mok765
  call void @check(i1 %ok765, ptr @rmw_xor_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r766 = call i128 @rmw_xor(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok766 = icmp eq i128 %r766, -170141183460469231731687303715884105728
  %m766 = load i128, ptr @cell, align 16
  %mok766 = icmp eq i128 %m766, 0
  %ok766 = and i1 %rok766, %mok766
  call void @check(i1 %ok766, ptr @rmw_xor_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r767 = call i128 @rmw_xor(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok767 = icmp eq i128 %r767, -170141183460469231731687303715884105728
  %m767 = load i128, ptr @cell, align 16
  %mok767 = icmp eq i128 %m767, -1
  %ok767 = and i1 %rok767, %mok767
  call void @check(i1 %ok767, ptr @rmw_xor_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r768 = call i128 @rmw_xor(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok768 = icmp eq i128 %r768, -170141183460469231731687303715884105728
  %m768 = load i128, ptr @cell, align 16
  %mok768 = icmp eq i128 %m768, -168628817385265060784354948346200968688
  %ok768 = and i1 %rok768, %mok768
  call void @check(i1 %ok768, ptr @rmw_xor_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r769 = call i128 @rmw_xor(ptr @cell, i128 0)
  %rok769 = icmp eq i128 %r769, 170141183460469231731687303715884105727
  %m769 = load i128, ptr @cell, align 16
  %mok769 = icmp eq i128 %m769, 170141183460469231731687303715884105727
  %ok769 = and i1 %rok769, %mok769
  call void @check(i1 %ok769, ptr @rmw_xor_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r770 = call i128 @rmw_xor(ptr @cell, i128 1)
  %rok770 = icmp eq i128 %r770, 170141183460469231731687303715884105727
  %m770 = load i128, ptr @cell, align 16
  %mok770 = icmp eq i128 %m770, 170141183460469231731687303715884105726
  %ok770 = and i1 %rok770, %mok770
  call void @check(i1 %ok770, ptr @rmw_xor_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r771 = call i128 @rmw_xor(ptr @cell, i128 -1)
  %rok771 = icmp eq i128 %r771, 170141183460469231731687303715884105727
  %m771 = load i128, ptr @cell, align 16
  %mok771 = icmp eq i128 %m771, -170141183460469231731687303715884105728
  %ok771 = and i1 %rok771, %mok771
  call void @check(i1 %ok771, ptr @rmw_xor_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r772 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551616)
  %rok772 = icmp eq i128 %r772, 170141183460469231731687303715884105727
  %m772 = load i128, ptr @cell, align 16
  %mok772 = icmp eq i128 %m772, 170141183460469231713240559642174554111
  %ok772 = and i1 %rok772, %mok772
  call void @check(i1 %ok772, ptr @rmw_xor_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r773 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551615)
  %rok773 = icmp eq i128 %r773, 170141183460469231731687303715884105727
  %m773 = load i128, ptr @cell, align 16
  %mok773 = icmp eq i128 %m773, 170141183460469231713240559642174554112
  %ok773 = and i1 %rok773, %mok773
  call void @check(i1 %ok773, ptr @rmw_xor_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r774 = call i128 @rmw_xor(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok774 = icmp eq i128 %r774, 170141183460469231731687303715884105727
  %m774 = load i128, ptr @cell, align 16
  %mok774 = icmp eq i128 %m774, -1
  %ok774 = and i1 %rok774, %mok774
  call void @check(i1 %ok774, ptr @rmw_xor_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r775 = call i128 @rmw_xor(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok775 = icmp eq i128 %r775, 170141183460469231731687303715884105727
  %m775 = load i128, ptr @cell, align 16
  %mok775 = icmp eq i128 %m775, 0
  %ok775 = and i1 %rok775, %mok775
  call void @check(i1 %ok775, ptr @rmw_xor_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r776 = call i128 @rmw_xor(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok776 = icmp eq i128 %r776, 170141183460469231731687303715884105727
  %m776 = load i128, ptr @cell, align 16
  %mok776 = icmp eq i128 %m776, 168628817385265060784354948346200968687
  %ok776 = and i1 %rok776, %mok776
  call void @check(i1 %ok776, ptr @rmw_xor_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r777 = call i128 @rmw_xor(ptr @cell, i128 0)
  %rok777 = icmp eq i128 %r777, 1512366075204170947332355369683137040
  %m777 = load i128, ptr @cell, align 16
  %mok777 = icmp eq i128 %m777, 1512366075204170947332355369683137040
  %ok777 = and i1 %rok777, %mok777
  call void @check(i1 %ok777, ptr @rmw_xor_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r778 = call i128 @rmw_xor(ptr @cell, i128 1)
  %rok778 = icmp eq i128 %r778, 1512366075204170947332355369683137040
  %m778 = load i128, ptr @cell, align 16
  %mok778 = icmp eq i128 %m778, 1512366075204170947332355369683137041
  %ok778 = and i1 %rok778, %mok778
  call void @check(i1 %ok778, ptr @rmw_xor_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r779 = call i128 @rmw_xor(ptr @cell, i128 -1)
  %rok779 = icmp eq i128 %r779, 1512366075204170947332355369683137040
  %m779 = load i128, ptr @cell, align 16
  %mok779 = icmp eq i128 %m779, -1512366075204170947332355369683137041
  %ok779 = and i1 %rok779, %mok779
  call void @check(i1 %ok779, ptr @rmw_xor_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r780 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551616)
  %rok780 = icmp eq i128 %r780, 1512366075204170947332355369683137040
  %m780 = load i128, ptr @cell, align 16
  %mok780 = icmp eq i128 %m780, 1512366075204170928885611295973585424
  %ok780 = and i1 %rok780, %mok780
  call void @check(i1 %ok780, ptr @rmw_xor_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r781 = call i128 @rmw_xor(ptr @cell, i128 18446744073709551615)
  %rok781 = icmp eq i128 %r781, 1512366075204170947332355369683137040
  %m781 = load i128, ptr @cell, align 16
  %mok781 = icmp eq i128 %m781, 1512366075204170929049582354406559215
  %ok781 = and i1 %rok781, %mok781
  call void @check(i1 %ok781, ptr @rmw_xor_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r782 = call i128 @rmw_xor(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok782 = icmp eq i128 %r782, 1512366075204170947332355369683137040
  %m782 = load i128, ptr @cell, align 16
  %mok782 = icmp eq i128 %m782, -168628817385265060784354948346200968688
  %ok782 = and i1 %rok782, %mok782
  call void @check(i1 %ok782, ptr @rmw_xor_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r783 = call i128 @rmw_xor(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok783 = icmp eq i128 %r783, 1512366075204170947332355369683137040
  %m783 = load i128, ptr @cell, align 16
  %mok783 = icmp eq i128 %m783, 168628817385265060784354948346200968687
  %ok783 = and i1 %rok783, %mok783
  call void @check(i1 %ok783, ptr @rmw_xor_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r784 = call i128 @rmw_xor(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok784 = icmp eq i128 %r784, 1512366075204170947332355369683137040
  %m784 = load i128, ptr @cell, align 16
  %mok784 = icmp eq i128 %m784, 0
  %ok784 = and i1 %rok784, %mok784
  call void @check(i1 %ok784, ptr @rmw_xor_name)
  store i128 0, ptr @cell, align 16
  %r785 = call i128 @rmw_nand(ptr @cell, i128 0)
  %rok785 = icmp eq i128 %r785, 0
  %m785 = load i128, ptr @cell, align 16
  %mok785 = icmp eq i128 %m785, -1
  %ok785 = and i1 %rok785, %mok785
  call void @check(i1 %ok785, ptr @rmw_nand_name)
  store i128 0, ptr @cell, align 16
  %r786 = call i128 @rmw_nand(ptr @cell, i128 1)
  %rok786 = icmp eq i128 %r786, 0
  %m786 = load i128, ptr @cell, align 16
  %mok786 = icmp eq i128 %m786, -1
  %ok786 = and i1 %rok786, %mok786
  call void @check(i1 %ok786, ptr @rmw_nand_name)
  store i128 0, ptr @cell, align 16
  %r787 = call i128 @rmw_nand(ptr @cell, i128 -1)
  %rok787 = icmp eq i128 %r787, 0
  %m787 = load i128, ptr @cell, align 16
  %mok787 = icmp eq i128 %m787, -1
  %ok787 = and i1 %rok787, %mok787
  call void @check(i1 %ok787, ptr @rmw_nand_name)
  store i128 0, ptr @cell, align 16
  %r788 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551616)
  %rok788 = icmp eq i128 %r788, 0
  %m788 = load i128, ptr @cell, align 16
  %mok788 = icmp eq i128 %m788, -1
  %ok788 = and i1 %rok788, %mok788
  call void @check(i1 %ok788, ptr @rmw_nand_name)
  store i128 0, ptr @cell, align 16
  %r789 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551615)
  %rok789 = icmp eq i128 %r789, 0
  %m789 = load i128, ptr @cell, align 16
  %mok789 = icmp eq i128 %m789, -1
  %ok789 = and i1 %rok789, %mok789
  call void @check(i1 %ok789, ptr @rmw_nand_name)
  store i128 0, ptr @cell, align 16
  %r790 = call i128 @rmw_nand(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok790 = icmp eq i128 %r790, 0
  %m790 = load i128, ptr @cell, align 16
  %mok790 = icmp eq i128 %m790, -1
  %ok790 = and i1 %rok790, %mok790
  call void @check(i1 %ok790, ptr @rmw_nand_name)
  store i128 0, ptr @cell, align 16
  %r791 = call i128 @rmw_nand(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok791 = icmp eq i128 %r791, 0
  %m791 = load i128, ptr @cell, align 16
  %mok791 = icmp eq i128 %m791, -1
  %ok791 = and i1 %rok791, %mok791
  call void @check(i1 %ok791, ptr @rmw_nand_name)
  store i128 0, ptr @cell, align 16
  %r792 = call i128 @rmw_nand(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok792 = icmp eq i128 %r792, 0
  %m792 = load i128, ptr @cell, align 16
  %mok792 = icmp eq i128 %m792, -1
  %ok792 = and i1 %rok792, %mok792
  call void @check(i1 %ok792, ptr @rmw_nand_name)
  store i128 1, ptr @cell, align 16
  %r793 = call i128 @rmw_nand(ptr @cell, i128 0)
  %rok793 = icmp eq i128 %r793, 1
  %m793 = load i128, ptr @cell, align 16
  %mok793 = icmp eq i128 %m793, -1
  %ok793 = and i1 %rok793, %mok793
  call void @check(i1 %ok793, ptr @rmw_nand_name)
  store i128 1, ptr @cell, align 16
  %r794 = call i128 @rmw_nand(ptr @cell, i128 1)
  %rok794 = icmp eq i128 %r794, 1
  %m794 = load i128, ptr @cell, align 16
  %mok794 = icmp eq i128 %m794, -2
  %ok794 = and i1 %rok794, %mok794
  call void @check(i1 %ok794, ptr @rmw_nand_name)
  store i128 1, ptr @cell, align 16
  %r795 = call i128 @rmw_nand(ptr @cell, i128 -1)
  %rok795 = icmp eq i128 %r795, 1
  %m795 = load i128, ptr @cell, align 16
  %mok795 = icmp eq i128 %m795, -2
  %ok795 = and i1 %rok795, %mok795
  call void @check(i1 %ok795, ptr @rmw_nand_name)
  store i128 1, ptr @cell, align 16
  %r796 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551616)
  %rok796 = icmp eq i128 %r796, 1
  %m796 = load i128, ptr @cell, align 16
  %mok796 = icmp eq i128 %m796, -1
  %ok796 = and i1 %rok796, %mok796
  call void @check(i1 %ok796, ptr @rmw_nand_name)
  store i128 1, ptr @cell, align 16
  %r797 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551615)
  %rok797 = icmp eq i128 %r797, 1
  %m797 = load i128, ptr @cell, align 16
  %mok797 = icmp eq i128 %m797, -2
  %ok797 = and i1 %rok797, %mok797
  call void @check(i1 %ok797, ptr @rmw_nand_name)
  store i128 1, ptr @cell, align 16
  %r798 = call i128 @rmw_nand(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok798 = icmp eq i128 %r798, 1
  %m798 = load i128, ptr @cell, align 16
  %mok798 = icmp eq i128 %m798, -1
  %ok798 = and i1 %rok798, %mok798
  call void @check(i1 %ok798, ptr @rmw_nand_name)
  store i128 1, ptr @cell, align 16
  %r799 = call i128 @rmw_nand(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok799 = icmp eq i128 %r799, 1
  %m799 = load i128, ptr @cell, align 16
  %mok799 = icmp eq i128 %m799, -2
  %ok799 = and i1 %rok799, %mok799
  call void @check(i1 %ok799, ptr @rmw_nand_name)
  store i128 1, ptr @cell, align 16
  %r800 = call i128 @rmw_nand(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok800 = icmp eq i128 %r800, 1
  %m800 = load i128, ptr @cell, align 16
  %mok800 = icmp eq i128 %m800, -1
  %ok800 = and i1 %rok800, %mok800
  call void @check(i1 %ok800, ptr @rmw_nand_name)
  store i128 -1, ptr @cell, align 16
  %r801 = call i128 @rmw_nand(ptr @cell, i128 0)
  %rok801 = icmp eq i128 %r801, -1
  %m801 = load i128, ptr @cell, align 16
  %mok801 = icmp eq i128 %m801, -1
  %ok801 = and i1 %rok801, %mok801
  call void @check(i1 %ok801, ptr @rmw_nand_name)
  store i128 -1, ptr @cell, align 16
  %r802 = call i128 @rmw_nand(ptr @cell, i128 1)
  %rok802 = icmp eq i128 %r802, -1
  %m802 = load i128, ptr @cell, align 16
  %mok802 = icmp eq i128 %m802, -2
  %ok802 = and i1 %rok802, %mok802
  call void @check(i1 %ok802, ptr @rmw_nand_name)
  store i128 -1, ptr @cell, align 16
  %r803 = call i128 @rmw_nand(ptr @cell, i128 -1)
  %rok803 = icmp eq i128 %r803, -1
  %m803 = load i128, ptr @cell, align 16
  %mok803 = icmp eq i128 %m803, 0
  %ok803 = and i1 %rok803, %mok803
  call void @check(i1 %ok803, ptr @rmw_nand_name)
  store i128 -1, ptr @cell, align 16
  %r804 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551616)
  %rok804 = icmp eq i128 %r804, -1
  %m804 = load i128, ptr @cell, align 16
  %mok804 = icmp eq i128 %m804, -18446744073709551617
  %ok804 = and i1 %rok804, %mok804
  call void @check(i1 %ok804, ptr @rmw_nand_name)
  store i128 -1, ptr @cell, align 16
  %r805 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551615)
  %rok805 = icmp eq i128 %r805, -1
  %m805 = load i128, ptr @cell, align 16
  %mok805 = icmp eq i128 %m805, -18446744073709551616
  %ok805 = and i1 %rok805, %mok805
  call void @check(i1 %ok805, ptr @rmw_nand_name)
  store i128 -1, ptr @cell, align 16
  %r806 = call i128 @rmw_nand(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok806 = icmp eq i128 %r806, -1
  %m806 = load i128, ptr @cell, align 16
  %mok806 = icmp eq i128 %m806, 170141183460469231731687303715884105727
  %ok806 = and i1 %rok806, %mok806
  call void @check(i1 %ok806, ptr @rmw_nand_name)
  store i128 -1, ptr @cell, align 16
  %r807 = call i128 @rmw_nand(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok807 = icmp eq i128 %r807, -1
  %m807 = load i128, ptr @cell, align 16
  %mok807 = icmp eq i128 %m807, -170141183460469231731687303715884105728
  %ok807 = and i1 %rok807, %mok807
  call void @check(i1 %ok807, ptr @rmw_nand_name)
  store i128 -1, ptr @cell, align 16
  %r808 = call i128 @rmw_nand(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok808 = icmp eq i128 %r808, -1
  %m808 = load i128, ptr @cell, align 16
  %mok808 = icmp eq i128 %m808, -1512366075204170947332355369683137041
  %ok808 = and i1 %rok808, %mok808
  call void @check(i1 %ok808, ptr @rmw_nand_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r809 = call i128 @rmw_nand(ptr @cell, i128 0)
  %rok809 = icmp eq i128 %r809, 18446744073709551616
  %m809 = load i128, ptr @cell, align 16
  %mok809 = icmp eq i128 %m809, -1
  %ok809 = and i1 %rok809, %mok809
  call void @check(i1 %ok809, ptr @rmw_nand_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r810 = call i128 @rmw_nand(ptr @cell, i128 1)
  %rok810 = icmp eq i128 %r810, 18446744073709551616
  %m810 = load i128, ptr @cell, align 16
  %mok810 = icmp eq i128 %m810, -1
  %ok810 = and i1 %rok810, %mok810
  call void @check(i1 %ok810, ptr @rmw_nand_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r811 = call i128 @rmw_nand(ptr @cell, i128 -1)
  %rok811 = icmp eq i128 %r811, 18446744073709551616
  %m811 = load i128, ptr @cell, align 16
  %mok811 = icmp eq i128 %m811, -18446744073709551617
  %ok811 = and i1 %rok811, %mok811
  call void @check(i1 %ok811, ptr @rmw_nand_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r812 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551616)
  %rok812 = icmp eq i128 %r812, 18446744073709551616
  %m812 = load i128, ptr @cell, align 16
  %mok812 = icmp eq i128 %m812, -18446744073709551617
  %ok812 = and i1 %rok812, %mok812
  call void @check(i1 %ok812, ptr @rmw_nand_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r813 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551615)
  %rok813 = icmp eq i128 %r813, 18446744073709551616
  %m813 = load i128, ptr @cell, align 16
  %mok813 = icmp eq i128 %m813, -1
  %ok813 = and i1 %rok813, %mok813
  call void @check(i1 %ok813, ptr @rmw_nand_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r814 = call i128 @rmw_nand(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok814 = icmp eq i128 %r814, 18446744073709551616
  %m814 = load i128, ptr @cell, align 16
  %mok814 = icmp eq i128 %m814, -1
  %ok814 = and i1 %rok814, %mok814
  call void @check(i1 %ok814, ptr @rmw_nand_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r815 = call i128 @rmw_nand(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok815 = icmp eq i128 %r815, 18446744073709551616
  %m815 = load i128, ptr @cell, align 16
  %mok815 = icmp eq i128 %m815, -18446744073709551617
  %ok815 = and i1 %rok815, %mok815
  call void @check(i1 %ok815, ptr @rmw_nand_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r816 = call i128 @rmw_nand(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok816 = icmp eq i128 %r816, 18446744073709551616
  %m816 = load i128, ptr @cell, align 16
  %mok816 = icmp eq i128 %m816, -18446744073709551617
  %ok816 = and i1 %rok816, %mok816
  call void @check(i1 %ok816, ptr @rmw_nand_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r817 = call i128 @rmw_nand(ptr @cell, i128 0)
  %rok817 = icmp eq i128 %r817, 18446744073709551615
  %m817 = load i128, ptr @cell, align 16
  %mok817 = icmp eq i128 %m817, -1
  %ok817 = and i1 %rok817, %mok817
  call void @check(i1 %ok817, ptr @rmw_nand_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r818 = call i128 @rmw_nand(ptr @cell, i128 1)
  %rok818 = icmp eq i128 %r818, 18446744073709551615
  %m818 = load i128, ptr @cell, align 16
  %mok818 = icmp eq i128 %m818, -2
  %ok818 = and i1 %rok818, %mok818
  call void @check(i1 %ok818, ptr @rmw_nand_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r819 = call i128 @rmw_nand(ptr @cell, i128 -1)
  %rok819 = icmp eq i128 %r819, 18446744073709551615
  %m819 = load i128, ptr @cell, align 16
  %mok819 = icmp eq i128 %m819, -18446744073709551616
  %ok819 = and i1 %rok819, %mok819
  call void @check(i1 %ok819, ptr @rmw_nand_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r820 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551616)
  %rok820 = icmp eq i128 %r820, 18446744073709551615
  %m820 = load i128, ptr @cell, align 16
  %mok820 = icmp eq i128 %m820, -1
  %ok820 = and i1 %rok820, %mok820
  call void @check(i1 %ok820, ptr @rmw_nand_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r821 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551615)
  %rok821 = icmp eq i128 %r821, 18446744073709551615
  %m821 = load i128, ptr @cell, align 16
  %mok821 = icmp eq i128 %m821, -18446744073709551616
  %ok821 = and i1 %rok821, %mok821
  call void @check(i1 %ok821, ptr @rmw_nand_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r822 = call i128 @rmw_nand(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok822 = icmp eq i128 %r822, 18446744073709551615
  %m822 = load i128, ptr @cell, align 16
  %mok822 = icmp eq i128 %m822, -1
  %ok822 = and i1 %rok822, %mok822
  call void @check(i1 %ok822, ptr @rmw_nand_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r823 = call i128 @rmw_nand(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok823 = icmp eq i128 %r823, 18446744073709551615
  %m823 = load i128, ptr @cell, align 16
  %mok823 = icmp eq i128 %m823, -18446744073709551616
  %ok823 = and i1 %rok823, %mok823
  call void @check(i1 %ok823, ptr @rmw_nand_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r824 = call i128 @rmw_nand(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok824 = icmp eq i128 %r824, 18446744073709551615
  %m824 = load i128, ptr @cell, align 16
  %mok824 = icmp eq i128 %m824, -18364758544493064721
  %ok824 = and i1 %rok824, %mok824
  call void @check(i1 %ok824, ptr @rmw_nand_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r825 = call i128 @rmw_nand(ptr @cell, i128 0)
  %rok825 = icmp eq i128 %r825, -170141183460469231731687303715884105728
  %m825 = load i128, ptr @cell, align 16
  %mok825 = icmp eq i128 %m825, -1
  %ok825 = and i1 %rok825, %mok825
  call void @check(i1 %ok825, ptr @rmw_nand_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r826 = call i128 @rmw_nand(ptr @cell, i128 1)
  %rok826 = icmp eq i128 %r826, -170141183460469231731687303715884105728
  %m826 = load i128, ptr @cell, align 16
  %mok826 = icmp eq i128 %m826, -1
  %ok826 = and i1 %rok826, %mok826
  call void @check(i1 %ok826, ptr @rmw_nand_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r827 = call i128 @rmw_nand(ptr @cell, i128 -1)
  %rok827 = icmp eq i128 %r827, -170141183460469231731687303715884105728
  %m827 = load i128, ptr @cell, align 16
  %mok827 = icmp eq i128 %m827, 170141183460469231731687303715884105727
  %ok827 = and i1 %rok827, %mok827
  call void @check(i1 %ok827, ptr @rmw_nand_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r828 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551616)
  %rok828 = icmp eq i128 %r828, -170141183460469231731687303715884105728
  %m828 = load i128, ptr @cell, align 16
  %mok828 = icmp eq i128 %m828, -1
  %ok828 = and i1 %rok828, %mok828
  call void @check(i1 %ok828, ptr @rmw_nand_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r829 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551615)
  %rok829 = icmp eq i128 %r829, -170141183460469231731687303715884105728
  %m829 = load i128, ptr @cell, align 16
  %mok829 = icmp eq i128 %m829, -1
  %ok829 = and i1 %rok829, %mok829
  call void @check(i1 %ok829, ptr @rmw_nand_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r830 = call i128 @rmw_nand(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok830 = icmp eq i128 %r830, -170141183460469231731687303715884105728
  %m830 = load i128, ptr @cell, align 16
  %mok830 = icmp eq i128 %m830, 170141183460469231731687303715884105727
  %ok830 = and i1 %rok830, %mok830
  call void @check(i1 %ok830, ptr @rmw_nand_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r831 = call i128 @rmw_nand(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok831 = icmp eq i128 %r831, -170141183460469231731687303715884105728
  %m831 = load i128, ptr @cell, align 16
  %mok831 = icmp eq i128 %m831, -1
  %ok831 = and i1 %rok831, %mok831
  call void @check(i1 %ok831, ptr @rmw_nand_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r832 = call i128 @rmw_nand(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok832 = icmp eq i128 %r832, -170141183460469231731687303715884105728
  %m832 = load i128, ptr @cell, align 16
  %mok832 = icmp eq i128 %m832, -1
  %ok832 = and i1 %rok832, %mok832
  call void @check(i1 %ok832, ptr @rmw_nand_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r833 = call i128 @rmw_nand(ptr @cell, i128 0)
  %rok833 = icmp eq i128 %r833, 170141183460469231731687303715884105727
  %m833 = load i128, ptr @cell, align 16
  %mok833 = icmp eq i128 %m833, -1
  %ok833 = and i1 %rok833, %mok833
  call void @check(i1 %ok833, ptr @rmw_nand_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r834 = call i128 @rmw_nand(ptr @cell, i128 1)
  %rok834 = icmp eq i128 %r834, 170141183460469231731687303715884105727
  %m834 = load i128, ptr @cell, align 16
  %mok834 = icmp eq i128 %m834, -2
  %ok834 = and i1 %rok834, %mok834
  call void @check(i1 %ok834, ptr @rmw_nand_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r835 = call i128 @rmw_nand(ptr @cell, i128 -1)
  %rok835 = icmp eq i128 %r835, 170141183460469231731687303715884105727
  %m835 = load i128, ptr @cell, align 16
  %mok835 = icmp eq i128 %m835, -170141183460469231731687303715884105728
  %ok835 = and i1 %rok835, %mok835
  call void @check(i1 %ok835, ptr @rmw_nand_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r836 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551616)
  %rok836 = icmp eq i128 %r836, 170141183460469231731687303715884105727
  %m836 = load i128, ptr @cell, align 16
  %mok836 = icmp eq i128 %m836, -18446744073709551617
  %ok836 = and i1 %rok836, %mok836
  call void @check(i1 %ok836, ptr @rmw_nand_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r837 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551615)
  %rok837 = icmp eq i128 %r837, 170141183460469231731687303715884105727
  %m837 = load i128, ptr @cell, align 16
  %mok837 = icmp eq i128 %m837, -18446744073709551616
  %ok837 = and i1 %rok837, %mok837
  call void @check(i1 %ok837, ptr @rmw_nand_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r838 = call i128 @rmw_nand(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok838 = icmp eq i128 %r838, 170141183460469231731687303715884105727
  %m838 = load i128, ptr @cell, align 16
  %mok838 = icmp eq i128 %m838, -1
  %ok838 = and i1 %rok838, %mok838
  call void @check(i1 %ok838, ptr @rmw_nand_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r839 = call i128 @rmw_nand(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok839 = icmp eq i128 %r839, 170141183460469231731687303715884105727
  %m839 = load i128, ptr @cell, align 16
  %mok839 = icmp eq i128 %m839, -170141183460469231731687303715884105728
  %ok839 = and i1 %rok839, %mok839
  call void @check(i1 %ok839, ptr @rmw_nand_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r840 = call i128 @rmw_nand(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok840 = icmp eq i128 %r840, 170141183460469231731687303715884105727
  %m840 = load i128, ptr @cell, align 16
  %mok840 = icmp eq i128 %m840, -1512366075204170947332355369683137041
  %ok840 = and i1 %rok840, %mok840
  call void @check(i1 %ok840, ptr @rmw_nand_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r841 = call i128 @rmw_nand(ptr @cell, i128 0)
  %rok841 = icmp eq i128 %r841, 1512366075204170947332355369683137040
  %m841 = load i128, ptr @cell, align 16
  %mok841 = icmp eq i128 %m841, -1
  %ok841 = and i1 %rok841, %mok841
  call void @check(i1 %ok841, ptr @rmw_nand_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r842 = call i128 @rmw_nand(ptr @cell, i128 1)
  %rok842 = icmp eq i128 %r842, 1512366075204170947332355369683137040
  %m842 = load i128, ptr @cell, align 16
  %mok842 = icmp eq i128 %m842, -1
  %ok842 = and i1 %rok842, %mok842
  call void @check(i1 %ok842, ptr @rmw_nand_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r843 = call i128 @rmw_nand(ptr @cell, i128 -1)
  %rok843 = icmp eq i128 %r843, 1512366075204170947332355369683137040
  %m843 = load i128, ptr @cell, align 16
  %mok843 = icmp eq i128 %m843, -1512366075204170947332355369683137041
  %ok843 = and i1 %rok843, %mok843
  call void @check(i1 %ok843, ptr @rmw_nand_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r844 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551616)
  %rok844 = icmp eq i128 %r844, 1512366075204170947332355369683137040
  %m844 = load i128, ptr @cell, align 16
  %mok844 = icmp eq i128 %m844, -18446744073709551617
  %ok844 = and i1 %rok844, %mok844
  call void @check(i1 %ok844, ptr @rmw_nand_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r845 = call i128 @rmw_nand(ptr @cell, i128 18446744073709551615)
  %rok845 = icmp eq i128 %r845, 1512366075204170947332355369683137040
  %m845 = load i128, ptr @cell, align 16
  %mok845 = icmp eq i128 %m845, -18364758544493064721
  %ok845 = and i1 %rok845, %mok845
  call void @check(i1 %ok845, ptr @rmw_nand_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r846 = call i128 @rmw_nand(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok846 = icmp eq i128 %r846, 1512366075204170947332355369683137040
  %m846 = load i128, ptr @cell, align 16
  %mok846 = icmp eq i128 %m846, -1
  %ok846 = and i1 %rok846, %mok846
  call void @check(i1 %ok846, ptr @rmw_nand_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r847 = call i128 @rmw_nand(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok847 = icmp eq i128 %r847, 1512366075204170947332355369683137040
  %m847 = load i128, ptr @cell, align 16
  %mok847 = icmp eq i128 %m847, -1512366075204170947332355369683137041
  %ok847 = and i1 %rok847, %mok847
  call void @check(i1 %ok847, ptr @rmw_nand_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r848 = call i128 @rmw_nand(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok848 = icmp eq i128 %r848, 1512366075204170947332355369683137040
  %m848 = load i128, ptr @cell, align 16
  %mok848 = icmp eq i128 %m848, -1512366075204170947332355369683137041
  %ok848 = and i1 %rok848, %mok848
  call void @check(i1 %ok848, ptr @rmw_nand_name)
  store i128 0, ptr @cell, align 16
  %r849 = call i128 @rmw_max(ptr @cell, i128 0)
  %rok849 = icmp eq i128 %r849, 0
  %m849 = load i128, ptr @cell, align 16
  %mok849 = icmp eq i128 %m849, 0
  %ok849 = and i1 %rok849, %mok849
  call void @check(i1 %ok849, ptr @rmw_max_name)
  store i128 0, ptr @cell, align 16
  %r850 = call i128 @rmw_max(ptr @cell, i128 1)
  %rok850 = icmp eq i128 %r850, 0
  %m850 = load i128, ptr @cell, align 16
  %mok850 = icmp eq i128 %m850, 1
  %ok850 = and i1 %rok850, %mok850
  call void @check(i1 %ok850, ptr @rmw_max_name)
  store i128 0, ptr @cell, align 16
  %r851 = call i128 @rmw_max(ptr @cell, i128 -1)
  %rok851 = icmp eq i128 %r851, 0
  %m851 = load i128, ptr @cell, align 16
  %mok851 = icmp eq i128 %m851, 0
  %ok851 = and i1 %rok851, %mok851
  call void @check(i1 %ok851, ptr @rmw_max_name)
  store i128 0, ptr @cell, align 16
  %r852 = call i128 @rmw_max(ptr @cell, i128 18446744073709551616)
  %rok852 = icmp eq i128 %r852, 0
  %m852 = load i128, ptr @cell, align 16
  %mok852 = icmp eq i128 %m852, 18446744073709551616
  %ok852 = and i1 %rok852, %mok852
  call void @check(i1 %ok852, ptr @rmw_max_name)
  store i128 0, ptr @cell, align 16
  %r853 = call i128 @rmw_max(ptr @cell, i128 18446744073709551615)
  %rok853 = icmp eq i128 %r853, 0
  %m853 = load i128, ptr @cell, align 16
  %mok853 = icmp eq i128 %m853, 18446744073709551615
  %ok853 = and i1 %rok853, %mok853
  call void @check(i1 %ok853, ptr @rmw_max_name)
  store i128 0, ptr @cell, align 16
  %r854 = call i128 @rmw_max(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok854 = icmp eq i128 %r854, 0
  %m854 = load i128, ptr @cell, align 16
  %mok854 = icmp eq i128 %m854, 0
  %ok854 = and i1 %rok854, %mok854
  call void @check(i1 %ok854, ptr @rmw_max_name)
  store i128 0, ptr @cell, align 16
  %r855 = call i128 @rmw_max(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok855 = icmp eq i128 %r855, 0
  %m855 = load i128, ptr @cell, align 16
  %mok855 = icmp eq i128 %m855, 170141183460469231731687303715884105727
  %ok855 = and i1 %rok855, %mok855
  call void @check(i1 %ok855, ptr @rmw_max_name)
  store i128 0, ptr @cell, align 16
  %r856 = call i128 @rmw_max(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok856 = icmp eq i128 %r856, 0
  %m856 = load i128, ptr @cell, align 16
  %mok856 = icmp eq i128 %m856, 1512366075204170947332355369683137040
  %ok856 = and i1 %rok856, %mok856
  call void @check(i1 %ok856, ptr @rmw_max_name)
  store i128 1, ptr @cell, align 16
  %r857 = call i128 @rmw_max(ptr @cell, i128 0)
  %rok857 = icmp eq i128 %r857, 1
  %m857 = load i128, ptr @cell, align 16
  %mok857 = icmp eq i128 %m857, 1
  %ok857 = and i1 %rok857, %mok857
  call void @check(i1 %ok857, ptr @rmw_max_name)
  store i128 1, ptr @cell, align 16
  %r858 = call i128 @rmw_max(ptr @cell, i128 1)
  %rok858 = icmp eq i128 %r858, 1
  %m858 = load i128, ptr @cell, align 16
  %mok858 = icmp eq i128 %m858, 1
  %ok858 = and i1 %rok858, %mok858
  call void @check(i1 %ok858, ptr @rmw_max_name)
  store i128 1, ptr @cell, align 16
  %r859 = call i128 @rmw_max(ptr @cell, i128 -1)
  %rok859 = icmp eq i128 %r859, 1
  %m859 = load i128, ptr @cell, align 16
  %mok859 = icmp eq i128 %m859, 1
  %ok859 = and i1 %rok859, %mok859
  call void @check(i1 %ok859, ptr @rmw_max_name)
  store i128 1, ptr @cell, align 16
  %r860 = call i128 @rmw_max(ptr @cell, i128 18446744073709551616)
  %rok860 = icmp eq i128 %r860, 1
  %m860 = load i128, ptr @cell, align 16
  %mok860 = icmp eq i128 %m860, 18446744073709551616
  %ok860 = and i1 %rok860, %mok860
  call void @check(i1 %ok860, ptr @rmw_max_name)
  store i128 1, ptr @cell, align 16
  %r861 = call i128 @rmw_max(ptr @cell, i128 18446744073709551615)
  %rok861 = icmp eq i128 %r861, 1
  %m861 = load i128, ptr @cell, align 16
  %mok861 = icmp eq i128 %m861, 18446744073709551615
  %ok861 = and i1 %rok861, %mok861
  call void @check(i1 %ok861, ptr @rmw_max_name)
  store i128 1, ptr @cell, align 16
  %r862 = call i128 @rmw_max(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok862 = icmp eq i128 %r862, 1
  %m862 = load i128, ptr @cell, align 16
  %mok862 = icmp eq i128 %m862, 1
  %ok862 = and i1 %rok862, %mok862
  call void @check(i1 %ok862, ptr @rmw_max_name)
  store i128 1, ptr @cell, align 16
  %r863 = call i128 @rmw_max(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok863 = icmp eq i128 %r863, 1
  %m863 = load i128, ptr @cell, align 16
  %mok863 = icmp eq i128 %m863, 170141183460469231731687303715884105727
  %ok863 = and i1 %rok863, %mok863
  call void @check(i1 %ok863, ptr @rmw_max_name)
  store i128 1, ptr @cell, align 16
  %r864 = call i128 @rmw_max(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok864 = icmp eq i128 %r864, 1
  %m864 = load i128, ptr @cell, align 16
  %mok864 = icmp eq i128 %m864, 1512366075204170947332355369683137040
  %ok864 = and i1 %rok864, %mok864
  call void @check(i1 %ok864, ptr @rmw_max_name)
  store i128 -1, ptr @cell, align 16
  %r865 = call i128 @rmw_max(ptr @cell, i128 0)
  %rok865 = icmp eq i128 %r865, -1
  %m865 = load i128, ptr @cell, align 16
  %mok865 = icmp eq i128 %m865, 0
  %ok865 = and i1 %rok865, %mok865
  call void @check(i1 %ok865, ptr @rmw_max_name)
  store i128 -1, ptr @cell, align 16
  %r866 = call i128 @rmw_max(ptr @cell, i128 1)
  %rok866 = icmp eq i128 %r866, -1
  %m866 = load i128, ptr @cell, align 16
  %mok866 = icmp eq i128 %m866, 1
  %ok866 = and i1 %rok866, %mok866
  call void @check(i1 %ok866, ptr @rmw_max_name)
  store i128 -1, ptr @cell, align 16
  %r867 = call i128 @rmw_max(ptr @cell, i128 -1)
  %rok867 = icmp eq i128 %r867, -1
  %m867 = load i128, ptr @cell, align 16
  %mok867 = icmp eq i128 %m867, -1
  %ok867 = and i1 %rok867, %mok867
  call void @check(i1 %ok867, ptr @rmw_max_name)
  store i128 -1, ptr @cell, align 16
  %r868 = call i128 @rmw_max(ptr @cell, i128 18446744073709551616)
  %rok868 = icmp eq i128 %r868, -1
  %m868 = load i128, ptr @cell, align 16
  %mok868 = icmp eq i128 %m868, 18446744073709551616
  %ok868 = and i1 %rok868, %mok868
  call void @check(i1 %ok868, ptr @rmw_max_name)
  store i128 -1, ptr @cell, align 16
  %r869 = call i128 @rmw_max(ptr @cell, i128 18446744073709551615)
  %rok869 = icmp eq i128 %r869, -1
  %m869 = load i128, ptr @cell, align 16
  %mok869 = icmp eq i128 %m869, 18446744073709551615
  %ok869 = and i1 %rok869, %mok869
  call void @check(i1 %ok869, ptr @rmw_max_name)
  store i128 -1, ptr @cell, align 16
  %r870 = call i128 @rmw_max(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok870 = icmp eq i128 %r870, -1
  %m870 = load i128, ptr @cell, align 16
  %mok870 = icmp eq i128 %m870, -1
  %ok870 = and i1 %rok870, %mok870
  call void @check(i1 %ok870, ptr @rmw_max_name)
  store i128 -1, ptr @cell, align 16
  %r871 = call i128 @rmw_max(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok871 = icmp eq i128 %r871, -1
  %m871 = load i128, ptr @cell, align 16
  %mok871 = icmp eq i128 %m871, 170141183460469231731687303715884105727
  %ok871 = and i1 %rok871, %mok871
  call void @check(i1 %ok871, ptr @rmw_max_name)
  store i128 -1, ptr @cell, align 16
  %r872 = call i128 @rmw_max(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok872 = icmp eq i128 %r872, -1
  %m872 = load i128, ptr @cell, align 16
  %mok872 = icmp eq i128 %m872, 1512366075204170947332355369683137040
  %ok872 = and i1 %rok872, %mok872
  call void @check(i1 %ok872, ptr @rmw_max_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r873 = call i128 @rmw_max(ptr @cell, i128 0)
  %rok873 = icmp eq i128 %r873, 18446744073709551616
  %m873 = load i128, ptr @cell, align 16
  %mok873 = icmp eq i128 %m873, 18446744073709551616
  %ok873 = and i1 %rok873, %mok873
  call void @check(i1 %ok873, ptr @rmw_max_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r874 = call i128 @rmw_max(ptr @cell, i128 1)
  %rok874 = icmp eq i128 %r874, 18446744073709551616
  %m874 = load i128, ptr @cell, align 16
  %mok874 = icmp eq i128 %m874, 18446744073709551616
  %ok874 = and i1 %rok874, %mok874
  call void @check(i1 %ok874, ptr @rmw_max_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r875 = call i128 @rmw_max(ptr @cell, i128 -1)
  %rok875 = icmp eq i128 %r875, 18446744073709551616
  %m875 = load i128, ptr @cell, align 16
  %mok875 = icmp eq i128 %m875, 18446744073709551616
  %ok875 = and i1 %rok875, %mok875
  call void @check(i1 %ok875, ptr @rmw_max_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r876 = call i128 @rmw_max(ptr @cell, i128 18446744073709551616)
  %rok876 = icmp eq i128 %r876, 18446744073709551616
  %m876 = load i128, ptr @cell, align 16
  %mok876 = icmp eq i128 %m876, 18446744073709551616
  %ok876 = and i1 %rok876, %mok876
  call void @check(i1 %ok876, ptr @rmw_max_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r877 = call i128 @rmw_max(ptr @cell, i128 18446744073709551615)
  %rok877 = icmp eq i128 %r877, 18446744073709551616
  %m877 = load i128, ptr @cell, align 16
  %mok877 = icmp eq i128 %m877, 18446744073709551616
  %ok877 = and i1 %rok877, %mok877
  call void @check(i1 %ok877, ptr @rmw_max_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r878 = call i128 @rmw_max(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok878 = icmp eq i128 %r878, 18446744073709551616
  %m878 = load i128, ptr @cell, align 16
  %mok878 = icmp eq i128 %m878, 18446744073709551616
  %ok878 = and i1 %rok878, %mok878
  call void @check(i1 %ok878, ptr @rmw_max_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r879 = call i128 @rmw_max(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok879 = icmp eq i128 %r879, 18446744073709551616
  %m879 = load i128, ptr @cell, align 16
  %mok879 = icmp eq i128 %m879, 170141183460469231731687303715884105727
  %ok879 = and i1 %rok879, %mok879
  call void @check(i1 %ok879, ptr @rmw_max_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r880 = call i128 @rmw_max(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok880 = icmp eq i128 %r880, 18446744073709551616
  %m880 = load i128, ptr @cell, align 16
  %mok880 = icmp eq i128 %m880, 1512366075204170947332355369683137040
  %ok880 = and i1 %rok880, %mok880
  call void @check(i1 %ok880, ptr @rmw_max_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r881 = call i128 @rmw_max(ptr @cell, i128 0)
  %rok881 = icmp eq i128 %r881, 18446744073709551615
  %m881 = load i128, ptr @cell, align 16
  %mok881 = icmp eq i128 %m881, 18446744073709551615
  %ok881 = and i1 %rok881, %mok881
  call void @check(i1 %ok881, ptr @rmw_max_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r882 = call i128 @rmw_max(ptr @cell, i128 1)
  %rok882 = icmp eq i128 %r882, 18446744073709551615
  %m882 = load i128, ptr @cell, align 16
  %mok882 = icmp eq i128 %m882, 18446744073709551615
  %ok882 = and i1 %rok882, %mok882
  call void @check(i1 %ok882, ptr @rmw_max_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r883 = call i128 @rmw_max(ptr @cell, i128 -1)
  %rok883 = icmp eq i128 %r883, 18446744073709551615
  %m883 = load i128, ptr @cell, align 16
  %mok883 = icmp eq i128 %m883, 18446744073709551615
  %ok883 = and i1 %rok883, %mok883
  call void @check(i1 %ok883, ptr @rmw_max_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r884 = call i128 @rmw_max(ptr @cell, i128 18446744073709551616)
  %rok884 = icmp eq i128 %r884, 18446744073709551615
  %m884 = load i128, ptr @cell, align 16
  %mok884 = icmp eq i128 %m884, 18446744073709551616
  %ok884 = and i1 %rok884, %mok884
  call void @check(i1 %ok884, ptr @rmw_max_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r885 = call i128 @rmw_max(ptr @cell, i128 18446744073709551615)
  %rok885 = icmp eq i128 %r885, 18446744073709551615
  %m885 = load i128, ptr @cell, align 16
  %mok885 = icmp eq i128 %m885, 18446744073709551615
  %ok885 = and i1 %rok885, %mok885
  call void @check(i1 %ok885, ptr @rmw_max_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r886 = call i128 @rmw_max(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok886 = icmp eq i128 %r886, 18446744073709551615
  %m886 = load i128, ptr @cell, align 16
  %mok886 = icmp eq i128 %m886, 18446744073709551615
  %ok886 = and i1 %rok886, %mok886
  call void @check(i1 %ok886, ptr @rmw_max_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r887 = call i128 @rmw_max(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok887 = icmp eq i128 %r887, 18446744073709551615
  %m887 = load i128, ptr @cell, align 16
  %mok887 = icmp eq i128 %m887, 170141183460469231731687303715884105727
  %ok887 = and i1 %rok887, %mok887
  call void @check(i1 %ok887, ptr @rmw_max_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r888 = call i128 @rmw_max(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok888 = icmp eq i128 %r888, 18446744073709551615
  %m888 = load i128, ptr @cell, align 16
  %mok888 = icmp eq i128 %m888, 1512366075204170947332355369683137040
  %ok888 = and i1 %rok888, %mok888
  call void @check(i1 %ok888, ptr @rmw_max_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r889 = call i128 @rmw_max(ptr @cell, i128 0)
  %rok889 = icmp eq i128 %r889, -170141183460469231731687303715884105728
  %m889 = load i128, ptr @cell, align 16
  %mok889 = icmp eq i128 %m889, 0
  %ok889 = and i1 %rok889, %mok889
  call void @check(i1 %ok889, ptr @rmw_max_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r890 = call i128 @rmw_max(ptr @cell, i128 1)
  %rok890 = icmp eq i128 %r890, -170141183460469231731687303715884105728
  %m890 = load i128, ptr @cell, align 16
  %mok890 = icmp eq i128 %m890, 1
  %ok890 = and i1 %rok890, %mok890
  call void @check(i1 %ok890, ptr @rmw_max_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r891 = call i128 @rmw_max(ptr @cell, i128 -1)
  %rok891 = icmp eq i128 %r891, -170141183460469231731687303715884105728
  %m891 = load i128, ptr @cell, align 16
  %mok891 = icmp eq i128 %m891, -1
  %ok891 = and i1 %rok891, %mok891
  call void @check(i1 %ok891, ptr @rmw_max_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r892 = call i128 @rmw_max(ptr @cell, i128 18446744073709551616)
  %rok892 = icmp eq i128 %r892, -170141183460469231731687303715884105728
  %m892 = load i128, ptr @cell, align 16
  %mok892 = icmp eq i128 %m892, 18446744073709551616
  %ok892 = and i1 %rok892, %mok892
  call void @check(i1 %ok892, ptr @rmw_max_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r893 = call i128 @rmw_max(ptr @cell, i128 18446744073709551615)
  %rok893 = icmp eq i128 %r893, -170141183460469231731687303715884105728
  %m893 = load i128, ptr @cell, align 16
  %mok893 = icmp eq i128 %m893, 18446744073709551615
  %ok893 = and i1 %rok893, %mok893
  call void @check(i1 %ok893, ptr @rmw_max_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r894 = call i128 @rmw_max(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok894 = icmp eq i128 %r894, -170141183460469231731687303715884105728
  %m894 = load i128, ptr @cell, align 16
  %mok894 = icmp eq i128 %m894, -170141183460469231731687303715884105728
  %ok894 = and i1 %rok894, %mok894
  call void @check(i1 %ok894, ptr @rmw_max_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r895 = call i128 @rmw_max(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok895 = icmp eq i128 %r895, -170141183460469231731687303715884105728
  %m895 = load i128, ptr @cell, align 16
  %mok895 = icmp eq i128 %m895, 170141183460469231731687303715884105727
  %ok895 = and i1 %rok895, %mok895
  call void @check(i1 %ok895, ptr @rmw_max_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r896 = call i128 @rmw_max(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok896 = icmp eq i128 %r896, -170141183460469231731687303715884105728
  %m896 = load i128, ptr @cell, align 16
  %mok896 = icmp eq i128 %m896, 1512366075204170947332355369683137040
  %ok896 = and i1 %rok896, %mok896
  call void @check(i1 %ok896, ptr @rmw_max_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r897 = call i128 @rmw_max(ptr @cell, i128 0)
  %rok897 = icmp eq i128 %r897, 170141183460469231731687303715884105727
  %m897 = load i128, ptr @cell, align 16
  %mok897 = icmp eq i128 %m897, 170141183460469231731687303715884105727
  %ok897 = and i1 %rok897, %mok897
  call void @check(i1 %ok897, ptr @rmw_max_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r898 = call i128 @rmw_max(ptr @cell, i128 1)
  %rok898 = icmp eq i128 %r898, 170141183460469231731687303715884105727
  %m898 = load i128, ptr @cell, align 16
  %mok898 = icmp eq i128 %m898, 170141183460469231731687303715884105727
  %ok898 = and i1 %rok898, %mok898
  call void @check(i1 %ok898, ptr @rmw_max_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r899 = call i128 @rmw_max(ptr @cell, i128 -1)
  %rok899 = icmp eq i128 %r899, 170141183460469231731687303715884105727
  %m899 = load i128, ptr @cell, align 16
  %mok899 = icmp eq i128 %m899, 170141183460469231731687303715884105727
  %ok899 = and i1 %rok899, %mok899
  call void @check(i1 %ok899, ptr @rmw_max_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r900 = call i128 @rmw_max(ptr @cell, i128 18446744073709551616)
  %rok900 = icmp eq i128 %r900, 170141183460469231731687303715884105727
  %m900 = load i128, ptr @cell, align 16
  %mok900 = icmp eq i128 %m900, 170141183460469231731687303715884105727
  %ok900 = and i1 %rok900, %mok900
  call void @check(i1 %ok900, ptr @rmw_max_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r901 = call i128 @rmw_max(ptr @cell, i128 18446744073709551615)
  %rok901 = icmp eq i128 %r901, 170141183460469231731687303715884105727
  %m901 = load i128, ptr @cell, align 16
  %mok901 = icmp eq i128 %m901, 170141183460469231731687303715884105727
  %ok901 = and i1 %rok901, %mok901
  call void @check(i1 %ok901, ptr @rmw_max_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r902 = call i128 @rmw_max(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok902 = icmp eq i128 %r902, 170141183460469231731687303715884105727
  %m902 = load i128, ptr @cell, align 16
  %mok902 = icmp eq i128 %m902, 170141183460469231731687303715884105727
  %ok902 = and i1 %rok902, %mok902
  call void @check(i1 %ok902, ptr @rmw_max_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r903 = call i128 @rmw_max(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok903 = icmp eq i128 %r903, 170141183460469231731687303715884105727
  %m903 = load i128, ptr @cell, align 16
  %mok903 = icmp eq i128 %m903, 170141183460469231731687303715884105727
  %ok903 = and i1 %rok903, %mok903
  call void @check(i1 %ok903, ptr @rmw_max_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r904 = call i128 @rmw_max(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok904 = icmp eq i128 %r904, 170141183460469231731687303715884105727
  %m904 = load i128, ptr @cell, align 16
  %mok904 = icmp eq i128 %m904, 170141183460469231731687303715884105727
  %ok904 = and i1 %rok904, %mok904
  call void @check(i1 %ok904, ptr @rmw_max_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r905 = call i128 @rmw_max(ptr @cell, i128 0)
  %rok905 = icmp eq i128 %r905, 1512366075204170947332355369683137040
  %m905 = load i128, ptr @cell, align 16
  %mok905 = icmp eq i128 %m905, 1512366075204170947332355369683137040
  %ok905 = and i1 %rok905, %mok905
  call void @check(i1 %ok905, ptr @rmw_max_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r906 = call i128 @rmw_max(ptr @cell, i128 1)
  %rok906 = icmp eq i128 %r906, 1512366075204170947332355369683137040
  %m906 = load i128, ptr @cell, align 16
  %mok906 = icmp eq i128 %m906, 1512366075204170947332355369683137040
  %ok906 = and i1 %rok906, %mok906
  call void @check(i1 %ok906, ptr @rmw_max_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r907 = call i128 @rmw_max(ptr @cell, i128 -1)
  %rok907 = icmp eq i128 %r907, 1512366075204170947332355369683137040
  %m907 = load i128, ptr @cell, align 16
  %mok907 = icmp eq i128 %m907, 1512366075204170947332355369683137040
  %ok907 = and i1 %rok907, %mok907
  call void @check(i1 %ok907, ptr @rmw_max_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r908 = call i128 @rmw_max(ptr @cell, i128 18446744073709551616)
  %rok908 = icmp eq i128 %r908, 1512366075204170947332355369683137040
  %m908 = load i128, ptr @cell, align 16
  %mok908 = icmp eq i128 %m908, 1512366075204170947332355369683137040
  %ok908 = and i1 %rok908, %mok908
  call void @check(i1 %ok908, ptr @rmw_max_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r909 = call i128 @rmw_max(ptr @cell, i128 18446744073709551615)
  %rok909 = icmp eq i128 %r909, 1512366075204170947332355369683137040
  %m909 = load i128, ptr @cell, align 16
  %mok909 = icmp eq i128 %m909, 1512366075204170947332355369683137040
  %ok909 = and i1 %rok909, %mok909
  call void @check(i1 %ok909, ptr @rmw_max_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r910 = call i128 @rmw_max(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok910 = icmp eq i128 %r910, 1512366075204170947332355369683137040
  %m910 = load i128, ptr @cell, align 16
  %mok910 = icmp eq i128 %m910, 1512366075204170947332355369683137040
  %ok910 = and i1 %rok910, %mok910
  call void @check(i1 %ok910, ptr @rmw_max_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r911 = call i128 @rmw_max(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok911 = icmp eq i128 %r911, 1512366075204170947332355369683137040
  %m911 = load i128, ptr @cell, align 16
  %mok911 = icmp eq i128 %m911, 170141183460469231731687303715884105727
  %ok911 = and i1 %rok911, %mok911
  call void @check(i1 %ok911, ptr @rmw_max_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r912 = call i128 @rmw_max(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok912 = icmp eq i128 %r912, 1512366075204170947332355369683137040
  %m912 = load i128, ptr @cell, align 16
  %mok912 = icmp eq i128 %m912, 1512366075204170947332355369683137040
  %ok912 = and i1 %rok912, %mok912
  call void @check(i1 %ok912, ptr @rmw_max_name)
  store i128 0, ptr @cell, align 16
  %r913 = call i128 @rmw_min(ptr @cell, i128 0)
  %rok913 = icmp eq i128 %r913, 0
  %m913 = load i128, ptr @cell, align 16
  %mok913 = icmp eq i128 %m913, 0
  %ok913 = and i1 %rok913, %mok913
  call void @check(i1 %ok913, ptr @rmw_min_name)
  store i128 0, ptr @cell, align 16
  %r914 = call i128 @rmw_min(ptr @cell, i128 1)
  %rok914 = icmp eq i128 %r914, 0
  %m914 = load i128, ptr @cell, align 16
  %mok914 = icmp eq i128 %m914, 0
  %ok914 = and i1 %rok914, %mok914
  call void @check(i1 %ok914, ptr @rmw_min_name)
  store i128 0, ptr @cell, align 16
  %r915 = call i128 @rmw_min(ptr @cell, i128 -1)
  %rok915 = icmp eq i128 %r915, 0
  %m915 = load i128, ptr @cell, align 16
  %mok915 = icmp eq i128 %m915, -1
  %ok915 = and i1 %rok915, %mok915
  call void @check(i1 %ok915, ptr @rmw_min_name)
  store i128 0, ptr @cell, align 16
  %r916 = call i128 @rmw_min(ptr @cell, i128 18446744073709551616)
  %rok916 = icmp eq i128 %r916, 0
  %m916 = load i128, ptr @cell, align 16
  %mok916 = icmp eq i128 %m916, 0
  %ok916 = and i1 %rok916, %mok916
  call void @check(i1 %ok916, ptr @rmw_min_name)
  store i128 0, ptr @cell, align 16
  %r917 = call i128 @rmw_min(ptr @cell, i128 18446744073709551615)
  %rok917 = icmp eq i128 %r917, 0
  %m917 = load i128, ptr @cell, align 16
  %mok917 = icmp eq i128 %m917, 0
  %ok917 = and i1 %rok917, %mok917
  call void @check(i1 %ok917, ptr @rmw_min_name)
  store i128 0, ptr @cell, align 16
  %r918 = call i128 @rmw_min(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok918 = icmp eq i128 %r918, 0
  %m918 = load i128, ptr @cell, align 16
  %mok918 = icmp eq i128 %m918, -170141183460469231731687303715884105728
  %ok918 = and i1 %rok918, %mok918
  call void @check(i1 %ok918, ptr @rmw_min_name)
  store i128 0, ptr @cell, align 16
  %r919 = call i128 @rmw_min(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok919 = icmp eq i128 %r919, 0
  %m919 = load i128, ptr @cell, align 16
  %mok919 = icmp eq i128 %m919, 0
  %ok919 = and i1 %rok919, %mok919
  call void @check(i1 %ok919, ptr @rmw_min_name)
  store i128 0, ptr @cell, align 16
  %r920 = call i128 @rmw_min(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok920 = icmp eq i128 %r920, 0
  %m920 = load i128, ptr @cell, align 16
  %mok920 = icmp eq i128 %m920, 0
  %ok920 = and i1 %rok920, %mok920
  call void @check(i1 %ok920, ptr @rmw_min_name)
  store i128 1, ptr @cell, align 16
  %r921 = call i128 @rmw_min(ptr @cell, i128 0)
  %rok921 = icmp eq i128 %r921, 1
  %m921 = load i128, ptr @cell, align 16
  %mok921 = icmp eq i128 %m921, 0
  %ok921 = and i1 %rok921, %mok921
  call void @check(i1 %ok921, ptr @rmw_min_name)
  store i128 1, ptr @cell, align 16
  %r922 = call i128 @rmw_min(ptr @cell, i128 1)
  %rok922 = icmp eq i128 %r922, 1
  %m922 = load i128, ptr @cell, align 16
  %mok922 = icmp eq i128 %m922, 1
  %ok922 = and i1 %rok922, %mok922
  call void @check(i1 %ok922, ptr @rmw_min_name)
  store i128 1, ptr @cell, align 16
  %r923 = call i128 @rmw_min(ptr @cell, i128 -1)
  %rok923 = icmp eq i128 %r923, 1
  %m923 = load i128, ptr @cell, align 16
  %mok923 = icmp eq i128 %m923, -1
  %ok923 = and i1 %rok923, %mok923
  call void @check(i1 %ok923, ptr @rmw_min_name)
  store i128 1, ptr @cell, align 16
  %r924 = call i128 @rmw_min(ptr @cell, i128 18446744073709551616)
  %rok924 = icmp eq i128 %r924, 1
  %m924 = load i128, ptr @cell, align 16
  %mok924 = icmp eq i128 %m924, 1
  %ok924 = and i1 %rok924, %mok924
  call void @check(i1 %ok924, ptr @rmw_min_name)
  store i128 1, ptr @cell, align 16
  %r925 = call i128 @rmw_min(ptr @cell, i128 18446744073709551615)
  %rok925 = icmp eq i128 %r925, 1
  %m925 = load i128, ptr @cell, align 16
  %mok925 = icmp eq i128 %m925, 1
  %ok925 = and i1 %rok925, %mok925
  call void @check(i1 %ok925, ptr @rmw_min_name)
  store i128 1, ptr @cell, align 16
  %r926 = call i128 @rmw_min(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok926 = icmp eq i128 %r926, 1
  %m926 = load i128, ptr @cell, align 16
  %mok926 = icmp eq i128 %m926, -170141183460469231731687303715884105728
  %ok926 = and i1 %rok926, %mok926
  call void @check(i1 %ok926, ptr @rmw_min_name)
  store i128 1, ptr @cell, align 16
  %r927 = call i128 @rmw_min(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok927 = icmp eq i128 %r927, 1
  %m927 = load i128, ptr @cell, align 16
  %mok927 = icmp eq i128 %m927, 1
  %ok927 = and i1 %rok927, %mok927
  call void @check(i1 %ok927, ptr @rmw_min_name)
  store i128 1, ptr @cell, align 16
  %r928 = call i128 @rmw_min(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok928 = icmp eq i128 %r928, 1
  %m928 = load i128, ptr @cell, align 16
  %mok928 = icmp eq i128 %m928, 1
  %ok928 = and i1 %rok928, %mok928
  call void @check(i1 %ok928, ptr @rmw_min_name)
  store i128 -1, ptr @cell, align 16
  %r929 = call i128 @rmw_min(ptr @cell, i128 0)
  %rok929 = icmp eq i128 %r929, -1
  %m929 = load i128, ptr @cell, align 16
  %mok929 = icmp eq i128 %m929, -1
  %ok929 = and i1 %rok929, %mok929
  call void @check(i1 %ok929, ptr @rmw_min_name)
  store i128 -1, ptr @cell, align 16
  %r930 = call i128 @rmw_min(ptr @cell, i128 1)
  %rok930 = icmp eq i128 %r930, -1
  %m930 = load i128, ptr @cell, align 16
  %mok930 = icmp eq i128 %m930, -1
  %ok930 = and i1 %rok930, %mok930
  call void @check(i1 %ok930, ptr @rmw_min_name)
  store i128 -1, ptr @cell, align 16
  %r931 = call i128 @rmw_min(ptr @cell, i128 -1)
  %rok931 = icmp eq i128 %r931, -1
  %m931 = load i128, ptr @cell, align 16
  %mok931 = icmp eq i128 %m931, -1
  %ok931 = and i1 %rok931, %mok931
  call void @check(i1 %ok931, ptr @rmw_min_name)
  store i128 -1, ptr @cell, align 16
  %r932 = call i128 @rmw_min(ptr @cell, i128 18446744073709551616)
  %rok932 = icmp eq i128 %r932, -1
  %m932 = load i128, ptr @cell, align 16
  %mok932 = icmp eq i128 %m932, -1
  %ok932 = and i1 %rok932, %mok932
  call void @check(i1 %ok932, ptr @rmw_min_name)
  store i128 -1, ptr @cell, align 16
  %r933 = call i128 @rmw_min(ptr @cell, i128 18446744073709551615)
  %rok933 = icmp eq i128 %r933, -1
  %m933 = load i128, ptr @cell, align 16
  %mok933 = icmp eq i128 %m933, -1
  %ok933 = and i1 %rok933, %mok933
  call void @check(i1 %ok933, ptr @rmw_min_name)
  store i128 -1, ptr @cell, align 16
  %r934 = call i128 @rmw_min(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok934 = icmp eq i128 %r934, -1
  %m934 = load i128, ptr @cell, align 16
  %mok934 = icmp eq i128 %m934, -170141183460469231731687303715884105728
  %ok934 = and i1 %rok934, %mok934
  call void @check(i1 %ok934, ptr @rmw_min_name)
  store i128 -1, ptr @cell, align 16
  %r935 = call i128 @rmw_min(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok935 = icmp eq i128 %r935, -1
  %m935 = load i128, ptr @cell, align 16
  %mok935 = icmp eq i128 %m935, -1
  %ok935 = and i1 %rok935, %mok935
  call void @check(i1 %ok935, ptr @rmw_min_name)
  store i128 -1, ptr @cell, align 16
  %r936 = call i128 @rmw_min(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok936 = icmp eq i128 %r936, -1
  %m936 = load i128, ptr @cell, align 16
  %mok936 = icmp eq i128 %m936, -1
  %ok936 = and i1 %rok936, %mok936
  call void @check(i1 %ok936, ptr @rmw_min_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r937 = call i128 @rmw_min(ptr @cell, i128 0)
  %rok937 = icmp eq i128 %r937, 18446744073709551616
  %m937 = load i128, ptr @cell, align 16
  %mok937 = icmp eq i128 %m937, 0
  %ok937 = and i1 %rok937, %mok937
  call void @check(i1 %ok937, ptr @rmw_min_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r938 = call i128 @rmw_min(ptr @cell, i128 1)
  %rok938 = icmp eq i128 %r938, 18446744073709551616
  %m938 = load i128, ptr @cell, align 16
  %mok938 = icmp eq i128 %m938, 1
  %ok938 = and i1 %rok938, %mok938
  call void @check(i1 %ok938, ptr @rmw_min_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r939 = call i128 @rmw_min(ptr @cell, i128 -1)
  %rok939 = icmp eq i128 %r939, 18446744073709551616
  %m939 = load i128, ptr @cell, align 16
  %mok939 = icmp eq i128 %m939, -1
  %ok939 = and i1 %rok939, %mok939
  call void @check(i1 %ok939, ptr @rmw_min_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r940 = call i128 @rmw_min(ptr @cell, i128 18446744073709551616)
  %rok940 = icmp eq i128 %r940, 18446744073709551616
  %m940 = load i128, ptr @cell, align 16
  %mok940 = icmp eq i128 %m940, 18446744073709551616
  %ok940 = and i1 %rok940, %mok940
  call void @check(i1 %ok940, ptr @rmw_min_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r941 = call i128 @rmw_min(ptr @cell, i128 18446744073709551615)
  %rok941 = icmp eq i128 %r941, 18446744073709551616
  %m941 = load i128, ptr @cell, align 16
  %mok941 = icmp eq i128 %m941, 18446744073709551615
  %ok941 = and i1 %rok941, %mok941
  call void @check(i1 %ok941, ptr @rmw_min_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r942 = call i128 @rmw_min(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok942 = icmp eq i128 %r942, 18446744073709551616
  %m942 = load i128, ptr @cell, align 16
  %mok942 = icmp eq i128 %m942, -170141183460469231731687303715884105728
  %ok942 = and i1 %rok942, %mok942
  call void @check(i1 %ok942, ptr @rmw_min_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r943 = call i128 @rmw_min(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok943 = icmp eq i128 %r943, 18446744073709551616
  %m943 = load i128, ptr @cell, align 16
  %mok943 = icmp eq i128 %m943, 18446744073709551616
  %ok943 = and i1 %rok943, %mok943
  call void @check(i1 %ok943, ptr @rmw_min_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r944 = call i128 @rmw_min(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok944 = icmp eq i128 %r944, 18446744073709551616
  %m944 = load i128, ptr @cell, align 16
  %mok944 = icmp eq i128 %m944, 18446744073709551616
  %ok944 = and i1 %rok944, %mok944
  call void @check(i1 %ok944, ptr @rmw_min_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r945 = call i128 @rmw_min(ptr @cell, i128 0)
  %rok945 = icmp eq i128 %r945, 18446744073709551615
  %m945 = load i128, ptr @cell, align 16
  %mok945 = icmp eq i128 %m945, 0
  %ok945 = and i1 %rok945, %mok945
  call void @check(i1 %ok945, ptr @rmw_min_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r946 = call i128 @rmw_min(ptr @cell, i128 1)
  %rok946 = icmp eq i128 %r946, 18446744073709551615
  %m946 = load i128, ptr @cell, align 16
  %mok946 = icmp eq i128 %m946, 1
  %ok946 = and i1 %rok946, %mok946
  call void @check(i1 %ok946, ptr @rmw_min_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r947 = call i128 @rmw_min(ptr @cell, i128 -1)
  %rok947 = icmp eq i128 %r947, 18446744073709551615
  %m947 = load i128, ptr @cell, align 16
  %mok947 = icmp eq i128 %m947, -1
  %ok947 = and i1 %rok947, %mok947
  call void @check(i1 %ok947, ptr @rmw_min_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r948 = call i128 @rmw_min(ptr @cell, i128 18446744073709551616)
  %rok948 = icmp eq i128 %r948, 18446744073709551615
  %m948 = load i128, ptr @cell, align 16
  %mok948 = icmp eq i128 %m948, 18446744073709551615
  %ok948 = and i1 %rok948, %mok948
  call void @check(i1 %ok948, ptr @rmw_min_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r949 = call i128 @rmw_min(ptr @cell, i128 18446744073709551615)
  %rok949 = icmp eq i128 %r949, 18446744073709551615
  %m949 = load i128, ptr @cell, align 16
  %mok949 = icmp eq i128 %m949, 18446744073709551615
  %ok949 = and i1 %rok949, %mok949
  call void @check(i1 %ok949, ptr @rmw_min_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r950 = call i128 @rmw_min(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok950 = icmp eq i128 %r950, 18446744073709551615
  %m950 = load i128, ptr @cell, align 16
  %mok950 = icmp eq i128 %m950, -170141183460469231731687303715884105728
  %ok950 = and i1 %rok950, %mok950
  call void @check(i1 %ok950, ptr @rmw_min_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r951 = call i128 @rmw_min(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok951 = icmp eq i128 %r951, 18446744073709551615
  %m951 = load i128, ptr @cell, align 16
  %mok951 = icmp eq i128 %m951, 18446744073709551615
  %ok951 = and i1 %rok951, %mok951
  call void @check(i1 %ok951, ptr @rmw_min_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r952 = call i128 @rmw_min(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok952 = icmp eq i128 %r952, 18446744073709551615
  %m952 = load i128, ptr @cell, align 16
  %mok952 = icmp eq i128 %m952, 18446744073709551615
  %ok952 = and i1 %rok952, %mok952
  call void @check(i1 %ok952, ptr @rmw_min_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r953 = call i128 @rmw_min(ptr @cell, i128 0)
  %rok953 = icmp eq i128 %r953, -170141183460469231731687303715884105728
  %m953 = load i128, ptr @cell, align 16
  %mok953 = icmp eq i128 %m953, -170141183460469231731687303715884105728
  %ok953 = and i1 %rok953, %mok953
  call void @check(i1 %ok953, ptr @rmw_min_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r954 = call i128 @rmw_min(ptr @cell, i128 1)
  %rok954 = icmp eq i128 %r954, -170141183460469231731687303715884105728
  %m954 = load i128, ptr @cell, align 16
  %mok954 = icmp eq i128 %m954, -170141183460469231731687303715884105728
  %ok954 = and i1 %rok954, %mok954
  call void @check(i1 %ok954, ptr @rmw_min_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r955 = call i128 @rmw_min(ptr @cell, i128 -1)
  %rok955 = icmp eq i128 %r955, -170141183460469231731687303715884105728
  %m955 = load i128, ptr @cell, align 16
  %mok955 = icmp eq i128 %m955, -170141183460469231731687303715884105728
  %ok955 = and i1 %rok955, %mok955
  call void @check(i1 %ok955, ptr @rmw_min_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r956 = call i128 @rmw_min(ptr @cell, i128 18446744073709551616)
  %rok956 = icmp eq i128 %r956, -170141183460469231731687303715884105728
  %m956 = load i128, ptr @cell, align 16
  %mok956 = icmp eq i128 %m956, -170141183460469231731687303715884105728
  %ok956 = and i1 %rok956, %mok956
  call void @check(i1 %ok956, ptr @rmw_min_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r957 = call i128 @rmw_min(ptr @cell, i128 18446744073709551615)
  %rok957 = icmp eq i128 %r957, -170141183460469231731687303715884105728
  %m957 = load i128, ptr @cell, align 16
  %mok957 = icmp eq i128 %m957, -170141183460469231731687303715884105728
  %ok957 = and i1 %rok957, %mok957
  call void @check(i1 %ok957, ptr @rmw_min_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r958 = call i128 @rmw_min(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok958 = icmp eq i128 %r958, -170141183460469231731687303715884105728
  %m958 = load i128, ptr @cell, align 16
  %mok958 = icmp eq i128 %m958, -170141183460469231731687303715884105728
  %ok958 = and i1 %rok958, %mok958
  call void @check(i1 %ok958, ptr @rmw_min_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r959 = call i128 @rmw_min(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok959 = icmp eq i128 %r959, -170141183460469231731687303715884105728
  %m959 = load i128, ptr @cell, align 16
  %mok959 = icmp eq i128 %m959, -170141183460469231731687303715884105728
  %ok959 = and i1 %rok959, %mok959
  call void @check(i1 %ok959, ptr @rmw_min_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r960 = call i128 @rmw_min(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok960 = icmp eq i128 %r960, -170141183460469231731687303715884105728
  %m960 = load i128, ptr @cell, align 16
  %mok960 = icmp eq i128 %m960, -170141183460469231731687303715884105728
  %ok960 = and i1 %rok960, %mok960
  call void @check(i1 %ok960, ptr @rmw_min_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r961 = call i128 @rmw_min(ptr @cell, i128 0)
  %rok961 = icmp eq i128 %r961, 170141183460469231731687303715884105727
  %m961 = load i128, ptr @cell, align 16
  %mok961 = icmp eq i128 %m961, 0
  %ok961 = and i1 %rok961, %mok961
  call void @check(i1 %ok961, ptr @rmw_min_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r962 = call i128 @rmw_min(ptr @cell, i128 1)
  %rok962 = icmp eq i128 %r962, 170141183460469231731687303715884105727
  %m962 = load i128, ptr @cell, align 16
  %mok962 = icmp eq i128 %m962, 1
  %ok962 = and i1 %rok962, %mok962
  call void @check(i1 %ok962, ptr @rmw_min_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r963 = call i128 @rmw_min(ptr @cell, i128 -1)
  %rok963 = icmp eq i128 %r963, 170141183460469231731687303715884105727
  %m963 = load i128, ptr @cell, align 16
  %mok963 = icmp eq i128 %m963, -1
  %ok963 = and i1 %rok963, %mok963
  call void @check(i1 %ok963, ptr @rmw_min_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r964 = call i128 @rmw_min(ptr @cell, i128 18446744073709551616)
  %rok964 = icmp eq i128 %r964, 170141183460469231731687303715884105727
  %m964 = load i128, ptr @cell, align 16
  %mok964 = icmp eq i128 %m964, 18446744073709551616
  %ok964 = and i1 %rok964, %mok964
  call void @check(i1 %ok964, ptr @rmw_min_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r965 = call i128 @rmw_min(ptr @cell, i128 18446744073709551615)
  %rok965 = icmp eq i128 %r965, 170141183460469231731687303715884105727
  %m965 = load i128, ptr @cell, align 16
  %mok965 = icmp eq i128 %m965, 18446744073709551615
  %ok965 = and i1 %rok965, %mok965
  call void @check(i1 %ok965, ptr @rmw_min_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r966 = call i128 @rmw_min(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok966 = icmp eq i128 %r966, 170141183460469231731687303715884105727
  %m966 = load i128, ptr @cell, align 16
  %mok966 = icmp eq i128 %m966, -170141183460469231731687303715884105728
  %ok966 = and i1 %rok966, %mok966
  call void @check(i1 %ok966, ptr @rmw_min_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r967 = call i128 @rmw_min(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok967 = icmp eq i128 %r967, 170141183460469231731687303715884105727
  %m967 = load i128, ptr @cell, align 16
  %mok967 = icmp eq i128 %m967, 170141183460469231731687303715884105727
  %ok967 = and i1 %rok967, %mok967
  call void @check(i1 %ok967, ptr @rmw_min_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r968 = call i128 @rmw_min(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok968 = icmp eq i128 %r968, 170141183460469231731687303715884105727
  %m968 = load i128, ptr @cell, align 16
  %mok968 = icmp eq i128 %m968, 1512366075204170947332355369683137040
  %ok968 = and i1 %rok968, %mok968
  call void @check(i1 %ok968, ptr @rmw_min_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r969 = call i128 @rmw_min(ptr @cell, i128 0)
  %rok969 = icmp eq i128 %r969, 1512366075204170947332355369683137040
  %m969 = load i128, ptr @cell, align 16
  %mok969 = icmp eq i128 %m969, 0
  %ok969 = and i1 %rok969, %mok969
  call void @check(i1 %ok969, ptr @rmw_min_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r970 = call i128 @rmw_min(ptr @cell, i128 1)
  %rok970 = icmp eq i128 %r970, 1512366075204170947332355369683137040
  %m970 = load i128, ptr @cell, align 16
  %mok970 = icmp eq i128 %m970, 1
  %ok970 = and i1 %rok970, %mok970
  call void @check(i1 %ok970, ptr @rmw_min_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r971 = call i128 @rmw_min(ptr @cell, i128 -1)
  %rok971 = icmp eq i128 %r971, 1512366075204170947332355369683137040
  %m971 = load i128, ptr @cell, align 16
  %mok971 = icmp eq i128 %m971, -1
  %ok971 = and i1 %rok971, %mok971
  call void @check(i1 %ok971, ptr @rmw_min_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r972 = call i128 @rmw_min(ptr @cell, i128 18446744073709551616)
  %rok972 = icmp eq i128 %r972, 1512366075204170947332355369683137040
  %m972 = load i128, ptr @cell, align 16
  %mok972 = icmp eq i128 %m972, 18446744073709551616
  %ok972 = and i1 %rok972, %mok972
  call void @check(i1 %ok972, ptr @rmw_min_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r973 = call i128 @rmw_min(ptr @cell, i128 18446744073709551615)
  %rok973 = icmp eq i128 %r973, 1512366075204170947332355369683137040
  %m973 = load i128, ptr @cell, align 16
  %mok973 = icmp eq i128 %m973, 18446744073709551615
  %ok973 = and i1 %rok973, %mok973
  call void @check(i1 %ok973, ptr @rmw_min_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r974 = call i128 @rmw_min(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok974 = icmp eq i128 %r974, 1512366075204170947332355369683137040
  %m974 = load i128, ptr @cell, align 16
  %mok974 = icmp eq i128 %m974, -170141183460469231731687303715884105728
  %ok974 = and i1 %rok974, %mok974
  call void @check(i1 %ok974, ptr @rmw_min_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r975 = call i128 @rmw_min(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok975 = icmp eq i128 %r975, 1512366075204170947332355369683137040
  %m975 = load i128, ptr @cell, align 16
  %mok975 = icmp eq i128 %m975, 1512366075204170947332355369683137040
  %ok975 = and i1 %rok975, %mok975
  call void @check(i1 %ok975, ptr @rmw_min_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r976 = call i128 @rmw_min(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok976 = icmp eq i128 %r976, 1512366075204170947332355369683137040
  %m976 = load i128, ptr @cell, align 16
  %mok976 = icmp eq i128 %m976, 1512366075204170947332355369683137040
  %ok976 = and i1 %rok976, %mok976
  call void @check(i1 %ok976, ptr @rmw_min_name)
  store i128 0, ptr @cell, align 16
  %r977 = call i128 @rmw_umax(ptr @cell, i128 0)
  %rok977 = icmp eq i128 %r977, 0
  %m977 = load i128, ptr @cell, align 16
  %mok977 = icmp eq i128 %m977, 0
  %ok977 = and i1 %rok977, %mok977
  call void @check(i1 %ok977, ptr @rmw_umax_name)
  store i128 0, ptr @cell, align 16
  %r978 = call i128 @rmw_umax(ptr @cell, i128 1)
  %rok978 = icmp eq i128 %r978, 0
  %m978 = load i128, ptr @cell, align 16
  %mok978 = icmp eq i128 %m978, 1
  %ok978 = and i1 %rok978, %mok978
  call void @check(i1 %ok978, ptr @rmw_umax_name)
  store i128 0, ptr @cell, align 16
  %r979 = call i128 @rmw_umax(ptr @cell, i128 -1)
  %rok979 = icmp eq i128 %r979, 0
  %m979 = load i128, ptr @cell, align 16
  %mok979 = icmp eq i128 %m979, -1
  %ok979 = and i1 %rok979, %mok979
  call void @check(i1 %ok979, ptr @rmw_umax_name)
  store i128 0, ptr @cell, align 16
  %r980 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551616)
  %rok980 = icmp eq i128 %r980, 0
  %m980 = load i128, ptr @cell, align 16
  %mok980 = icmp eq i128 %m980, 18446744073709551616
  %ok980 = and i1 %rok980, %mok980
  call void @check(i1 %ok980, ptr @rmw_umax_name)
  store i128 0, ptr @cell, align 16
  %r981 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551615)
  %rok981 = icmp eq i128 %r981, 0
  %m981 = load i128, ptr @cell, align 16
  %mok981 = icmp eq i128 %m981, 18446744073709551615
  %ok981 = and i1 %rok981, %mok981
  call void @check(i1 %ok981, ptr @rmw_umax_name)
  store i128 0, ptr @cell, align 16
  %r982 = call i128 @rmw_umax(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok982 = icmp eq i128 %r982, 0
  %m982 = load i128, ptr @cell, align 16
  %mok982 = icmp eq i128 %m982, -170141183460469231731687303715884105728
  %ok982 = and i1 %rok982, %mok982
  call void @check(i1 %ok982, ptr @rmw_umax_name)
  store i128 0, ptr @cell, align 16
  %r983 = call i128 @rmw_umax(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok983 = icmp eq i128 %r983, 0
  %m983 = load i128, ptr @cell, align 16
  %mok983 = icmp eq i128 %m983, 170141183460469231731687303715884105727
  %ok983 = and i1 %rok983, %mok983
  call void @check(i1 %ok983, ptr @rmw_umax_name)
  store i128 0, ptr @cell, align 16
  %r984 = call i128 @rmw_umax(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok984 = icmp eq i128 %r984, 0
  %m984 = load i128, ptr @cell, align 16
  %mok984 = icmp eq i128 %m984, 1512366075204170947332355369683137040
  %ok984 = and i1 %rok984, %mok984
  call void @check(i1 %ok984, ptr @rmw_umax_name)
  store i128 1, ptr @cell, align 16
  %r985 = call i128 @rmw_umax(ptr @cell, i128 0)
  %rok985 = icmp eq i128 %r985, 1
  %m985 = load i128, ptr @cell, align 16
  %mok985 = icmp eq i128 %m985, 1
  %ok985 = and i1 %rok985, %mok985
  call void @check(i1 %ok985, ptr @rmw_umax_name)
  store i128 1, ptr @cell, align 16
  %r986 = call i128 @rmw_umax(ptr @cell, i128 1)
  %rok986 = icmp eq i128 %r986, 1
  %m986 = load i128, ptr @cell, align 16
  %mok986 = icmp eq i128 %m986, 1
  %ok986 = and i1 %rok986, %mok986
  call void @check(i1 %ok986, ptr @rmw_umax_name)
  store i128 1, ptr @cell, align 16
  %r987 = call i128 @rmw_umax(ptr @cell, i128 -1)
  %rok987 = icmp eq i128 %r987, 1
  %m987 = load i128, ptr @cell, align 16
  %mok987 = icmp eq i128 %m987, -1
  %ok987 = and i1 %rok987, %mok987
  call void @check(i1 %ok987, ptr @rmw_umax_name)
  store i128 1, ptr @cell, align 16
  %r988 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551616)
  %rok988 = icmp eq i128 %r988, 1
  %m988 = load i128, ptr @cell, align 16
  %mok988 = icmp eq i128 %m988, 18446744073709551616
  %ok988 = and i1 %rok988, %mok988
  call void @check(i1 %ok988, ptr @rmw_umax_name)
  store i128 1, ptr @cell, align 16
  %r989 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551615)
  %rok989 = icmp eq i128 %r989, 1
  %m989 = load i128, ptr @cell, align 16
  %mok989 = icmp eq i128 %m989, 18446744073709551615
  %ok989 = and i1 %rok989, %mok989
  call void @check(i1 %ok989, ptr @rmw_umax_name)
  store i128 1, ptr @cell, align 16
  %r990 = call i128 @rmw_umax(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok990 = icmp eq i128 %r990, 1
  %m990 = load i128, ptr @cell, align 16
  %mok990 = icmp eq i128 %m990, -170141183460469231731687303715884105728
  %ok990 = and i1 %rok990, %mok990
  call void @check(i1 %ok990, ptr @rmw_umax_name)
  store i128 1, ptr @cell, align 16
  %r991 = call i128 @rmw_umax(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok991 = icmp eq i128 %r991, 1
  %m991 = load i128, ptr @cell, align 16
  %mok991 = icmp eq i128 %m991, 170141183460469231731687303715884105727
  %ok991 = and i1 %rok991, %mok991
  call void @check(i1 %ok991, ptr @rmw_umax_name)
  store i128 1, ptr @cell, align 16
  %r992 = call i128 @rmw_umax(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok992 = icmp eq i128 %r992, 1
  %m992 = load i128, ptr @cell, align 16
  %mok992 = icmp eq i128 %m992, 1512366075204170947332355369683137040
  %ok992 = and i1 %rok992, %mok992
  call void @check(i1 %ok992, ptr @rmw_umax_name)
  store i128 -1, ptr @cell, align 16
  %r993 = call i128 @rmw_umax(ptr @cell, i128 0)
  %rok993 = icmp eq i128 %r993, -1
  %m993 = load i128, ptr @cell, align 16
  %mok993 = icmp eq i128 %m993, -1
  %ok993 = and i1 %rok993, %mok993
  call void @check(i1 %ok993, ptr @rmw_umax_name)
  store i128 -1, ptr @cell, align 16
  %r994 = call i128 @rmw_umax(ptr @cell, i128 1)
  %rok994 = icmp eq i128 %r994, -1
  %m994 = load i128, ptr @cell, align 16
  %mok994 = icmp eq i128 %m994, -1
  %ok994 = and i1 %rok994, %mok994
  call void @check(i1 %ok994, ptr @rmw_umax_name)
  store i128 -1, ptr @cell, align 16
  %r995 = call i128 @rmw_umax(ptr @cell, i128 -1)
  %rok995 = icmp eq i128 %r995, -1
  %m995 = load i128, ptr @cell, align 16
  %mok995 = icmp eq i128 %m995, -1
  %ok995 = and i1 %rok995, %mok995
  call void @check(i1 %ok995, ptr @rmw_umax_name)
  store i128 -1, ptr @cell, align 16
  %r996 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551616)
  %rok996 = icmp eq i128 %r996, -1
  %m996 = load i128, ptr @cell, align 16
  %mok996 = icmp eq i128 %m996, -1
  %ok996 = and i1 %rok996, %mok996
  call void @check(i1 %ok996, ptr @rmw_umax_name)
  store i128 -1, ptr @cell, align 16
  %r997 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551615)
  %rok997 = icmp eq i128 %r997, -1
  %m997 = load i128, ptr @cell, align 16
  %mok997 = icmp eq i128 %m997, -1
  %ok997 = and i1 %rok997, %mok997
  call void @check(i1 %ok997, ptr @rmw_umax_name)
  store i128 -1, ptr @cell, align 16
  %r998 = call i128 @rmw_umax(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok998 = icmp eq i128 %r998, -1
  %m998 = load i128, ptr @cell, align 16
  %mok998 = icmp eq i128 %m998, -1
  %ok998 = and i1 %rok998, %mok998
  call void @check(i1 %ok998, ptr @rmw_umax_name)
  store i128 -1, ptr @cell, align 16
  %r999 = call i128 @rmw_umax(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok999 = icmp eq i128 %r999, -1
  %m999 = load i128, ptr @cell, align 16
  %mok999 = icmp eq i128 %m999, -1
  %ok999 = and i1 %rok999, %mok999
  call void @check(i1 %ok999, ptr @rmw_umax_name)
  store i128 -1, ptr @cell, align 16
  %r1000 = call i128 @rmw_umax(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1000 = icmp eq i128 %r1000, -1
  %m1000 = load i128, ptr @cell, align 16
  %mok1000 = icmp eq i128 %m1000, -1
  %ok1000 = and i1 %rok1000, %mok1000
  call void @check(i1 %ok1000, ptr @rmw_umax_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1001 = call i128 @rmw_umax(ptr @cell, i128 0)
  %rok1001 = icmp eq i128 %r1001, 18446744073709551616
  %m1001 = load i128, ptr @cell, align 16
  %mok1001 = icmp eq i128 %m1001, 18446744073709551616
  %ok1001 = and i1 %rok1001, %mok1001
  call void @check(i1 %ok1001, ptr @rmw_umax_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1002 = call i128 @rmw_umax(ptr @cell, i128 1)
  %rok1002 = icmp eq i128 %r1002, 18446744073709551616
  %m1002 = load i128, ptr @cell, align 16
  %mok1002 = icmp eq i128 %m1002, 18446744073709551616
  %ok1002 = and i1 %rok1002, %mok1002
  call void @check(i1 %ok1002, ptr @rmw_umax_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1003 = call i128 @rmw_umax(ptr @cell, i128 -1)
  %rok1003 = icmp eq i128 %r1003, 18446744073709551616
  %m1003 = load i128, ptr @cell, align 16
  %mok1003 = icmp eq i128 %m1003, -1
  %ok1003 = and i1 %rok1003, %mok1003
  call void @check(i1 %ok1003, ptr @rmw_umax_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1004 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551616)
  %rok1004 = icmp eq i128 %r1004, 18446744073709551616
  %m1004 = load i128, ptr @cell, align 16
  %mok1004 = icmp eq i128 %m1004, 18446744073709551616
  %ok1004 = and i1 %rok1004, %mok1004
  call void @check(i1 %ok1004, ptr @rmw_umax_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1005 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551615)
  %rok1005 = icmp eq i128 %r1005, 18446744073709551616
  %m1005 = load i128, ptr @cell, align 16
  %mok1005 = icmp eq i128 %m1005, 18446744073709551616
  %ok1005 = and i1 %rok1005, %mok1005
  call void @check(i1 %ok1005, ptr @rmw_umax_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1006 = call i128 @rmw_umax(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1006 = icmp eq i128 %r1006, 18446744073709551616
  %m1006 = load i128, ptr @cell, align 16
  %mok1006 = icmp eq i128 %m1006, -170141183460469231731687303715884105728
  %ok1006 = and i1 %rok1006, %mok1006
  call void @check(i1 %ok1006, ptr @rmw_umax_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1007 = call i128 @rmw_umax(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1007 = icmp eq i128 %r1007, 18446744073709551616
  %m1007 = load i128, ptr @cell, align 16
  %mok1007 = icmp eq i128 %m1007, 170141183460469231731687303715884105727
  %ok1007 = and i1 %rok1007, %mok1007
  call void @check(i1 %ok1007, ptr @rmw_umax_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1008 = call i128 @rmw_umax(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1008 = icmp eq i128 %r1008, 18446744073709551616
  %m1008 = load i128, ptr @cell, align 16
  %mok1008 = icmp eq i128 %m1008, 1512366075204170947332355369683137040
  %ok1008 = and i1 %rok1008, %mok1008
  call void @check(i1 %ok1008, ptr @rmw_umax_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1009 = call i128 @rmw_umax(ptr @cell, i128 0)
  %rok1009 = icmp eq i128 %r1009, 18446744073709551615
  %m1009 = load i128, ptr @cell, align 16
  %mok1009 = icmp eq i128 %m1009, 18446744073709551615
  %ok1009 = and i1 %rok1009, %mok1009
  call void @check(i1 %ok1009, ptr @rmw_umax_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1010 = call i128 @rmw_umax(ptr @cell, i128 1)
  %rok1010 = icmp eq i128 %r1010, 18446744073709551615
  %m1010 = load i128, ptr @cell, align 16
  %mok1010 = icmp eq i128 %m1010, 18446744073709551615
  %ok1010 = and i1 %rok1010, %mok1010
  call void @check(i1 %ok1010, ptr @rmw_umax_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1011 = call i128 @rmw_umax(ptr @cell, i128 -1)
  %rok1011 = icmp eq i128 %r1011, 18446744073709551615
  %m1011 = load i128, ptr @cell, align 16
  %mok1011 = icmp eq i128 %m1011, -1
  %ok1011 = and i1 %rok1011, %mok1011
  call void @check(i1 %ok1011, ptr @rmw_umax_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1012 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551616)
  %rok1012 = icmp eq i128 %r1012, 18446744073709551615
  %m1012 = load i128, ptr @cell, align 16
  %mok1012 = icmp eq i128 %m1012, 18446744073709551616
  %ok1012 = and i1 %rok1012, %mok1012
  call void @check(i1 %ok1012, ptr @rmw_umax_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1013 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551615)
  %rok1013 = icmp eq i128 %r1013, 18446744073709551615
  %m1013 = load i128, ptr @cell, align 16
  %mok1013 = icmp eq i128 %m1013, 18446744073709551615
  %ok1013 = and i1 %rok1013, %mok1013
  call void @check(i1 %ok1013, ptr @rmw_umax_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1014 = call i128 @rmw_umax(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1014 = icmp eq i128 %r1014, 18446744073709551615
  %m1014 = load i128, ptr @cell, align 16
  %mok1014 = icmp eq i128 %m1014, -170141183460469231731687303715884105728
  %ok1014 = and i1 %rok1014, %mok1014
  call void @check(i1 %ok1014, ptr @rmw_umax_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1015 = call i128 @rmw_umax(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1015 = icmp eq i128 %r1015, 18446744073709551615
  %m1015 = load i128, ptr @cell, align 16
  %mok1015 = icmp eq i128 %m1015, 170141183460469231731687303715884105727
  %ok1015 = and i1 %rok1015, %mok1015
  call void @check(i1 %ok1015, ptr @rmw_umax_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1016 = call i128 @rmw_umax(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1016 = icmp eq i128 %r1016, 18446744073709551615
  %m1016 = load i128, ptr @cell, align 16
  %mok1016 = icmp eq i128 %m1016, 1512366075204170947332355369683137040
  %ok1016 = and i1 %rok1016, %mok1016
  call void @check(i1 %ok1016, ptr @rmw_umax_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1017 = call i128 @rmw_umax(ptr @cell, i128 0)
  %rok1017 = icmp eq i128 %r1017, -170141183460469231731687303715884105728
  %m1017 = load i128, ptr @cell, align 16
  %mok1017 = icmp eq i128 %m1017, -170141183460469231731687303715884105728
  %ok1017 = and i1 %rok1017, %mok1017
  call void @check(i1 %ok1017, ptr @rmw_umax_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1018 = call i128 @rmw_umax(ptr @cell, i128 1)
  %rok1018 = icmp eq i128 %r1018, -170141183460469231731687303715884105728
  %m1018 = load i128, ptr @cell, align 16
  %mok1018 = icmp eq i128 %m1018, -170141183460469231731687303715884105728
  %ok1018 = and i1 %rok1018, %mok1018
  call void @check(i1 %ok1018, ptr @rmw_umax_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1019 = call i128 @rmw_umax(ptr @cell, i128 -1)
  %rok1019 = icmp eq i128 %r1019, -170141183460469231731687303715884105728
  %m1019 = load i128, ptr @cell, align 16
  %mok1019 = icmp eq i128 %m1019, -1
  %ok1019 = and i1 %rok1019, %mok1019
  call void @check(i1 %ok1019, ptr @rmw_umax_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1020 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551616)
  %rok1020 = icmp eq i128 %r1020, -170141183460469231731687303715884105728
  %m1020 = load i128, ptr @cell, align 16
  %mok1020 = icmp eq i128 %m1020, -170141183460469231731687303715884105728
  %ok1020 = and i1 %rok1020, %mok1020
  call void @check(i1 %ok1020, ptr @rmw_umax_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1021 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551615)
  %rok1021 = icmp eq i128 %r1021, -170141183460469231731687303715884105728
  %m1021 = load i128, ptr @cell, align 16
  %mok1021 = icmp eq i128 %m1021, -170141183460469231731687303715884105728
  %ok1021 = and i1 %rok1021, %mok1021
  call void @check(i1 %ok1021, ptr @rmw_umax_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1022 = call i128 @rmw_umax(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1022 = icmp eq i128 %r1022, -170141183460469231731687303715884105728
  %m1022 = load i128, ptr @cell, align 16
  %mok1022 = icmp eq i128 %m1022, -170141183460469231731687303715884105728
  %ok1022 = and i1 %rok1022, %mok1022
  call void @check(i1 %ok1022, ptr @rmw_umax_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1023 = call i128 @rmw_umax(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1023 = icmp eq i128 %r1023, -170141183460469231731687303715884105728
  %m1023 = load i128, ptr @cell, align 16
  %mok1023 = icmp eq i128 %m1023, -170141183460469231731687303715884105728
  %ok1023 = and i1 %rok1023, %mok1023
  call void @check(i1 %ok1023, ptr @rmw_umax_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1024 = call i128 @rmw_umax(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1024 = icmp eq i128 %r1024, -170141183460469231731687303715884105728
  %m1024 = load i128, ptr @cell, align 16
  %mok1024 = icmp eq i128 %m1024, -170141183460469231731687303715884105728
  %ok1024 = and i1 %rok1024, %mok1024
  call void @check(i1 %ok1024, ptr @rmw_umax_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1025 = call i128 @rmw_umax(ptr @cell, i128 0)
  %rok1025 = icmp eq i128 %r1025, 170141183460469231731687303715884105727
  %m1025 = load i128, ptr @cell, align 16
  %mok1025 = icmp eq i128 %m1025, 170141183460469231731687303715884105727
  %ok1025 = and i1 %rok1025, %mok1025
  call void @check(i1 %ok1025, ptr @rmw_umax_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1026 = call i128 @rmw_umax(ptr @cell, i128 1)
  %rok1026 = icmp eq i128 %r1026, 170141183460469231731687303715884105727
  %m1026 = load i128, ptr @cell, align 16
  %mok1026 = icmp eq i128 %m1026, 170141183460469231731687303715884105727
  %ok1026 = and i1 %rok1026, %mok1026
  call void @check(i1 %ok1026, ptr @rmw_umax_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1027 = call i128 @rmw_umax(ptr @cell, i128 -1)
  %rok1027 = icmp eq i128 %r1027, 170141183460469231731687303715884105727
  %m1027 = load i128, ptr @cell, align 16
  %mok1027 = icmp eq i128 %m1027, -1
  %ok1027 = and i1 %rok1027, %mok1027
  call void @check(i1 %ok1027, ptr @rmw_umax_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1028 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551616)
  %rok1028 = icmp eq i128 %r1028, 170141183460469231731687303715884105727
  %m1028 = load i128, ptr @cell, align 16
  %mok1028 = icmp eq i128 %m1028, 170141183460469231731687303715884105727
  %ok1028 = and i1 %rok1028, %mok1028
  call void @check(i1 %ok1028, ptr @rmw_umax_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1029 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551615)
  %rok1029 = icmp eq i128 %r1029, 170141183460469231731687303715884105727
  %m1029 = load i128, ptr @cell, align 16
  %mok1029 = icmp eq i128 %m1029, 170141183460469231731687303715884105727
  %ok1029 = and i1 %rok1029, %mok1029
  call void @check(i1 %ok1029, ptr @rmw_umax_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1030 = call i128 @rmw_umax(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1030 = icmp eq i128 %r1030, 170141183460469231731687303715884105727
  %m1030 = load i128, ptr @cell, align 16
  %mok1030 = icmp eq i128 %m1030, -170141183460469231731687303715884105728
  %ok1030 = and i1 %rok1030, %mok1030
  call void @check(i1 %ok1030, ptr @rmw_umax_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1031 = call i128 @rmw_umax(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1031 = icmp eq i128 %r1031, 170141183460469231731687303715884105727
  %m1031 = load i128, ptr @cell, align 16
  %mok1031 = icmp eq i128 %m1031, 170141183460469231731687303715884105727
  %ok1031 = and i1 %rok1031, %mok1031
  call void @check(i1 %ok1031, ptr @rmw_umax_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1032 = call i128 @rmw_umax(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1032 = icmp eq i128 %r1032, 170141183460469231731687303715884105727
  %m1032 = load i128, ptr @cell, align 16
  %mok1032 = icmp eq i128 %m1032, 170141183460469231731687303715884105727
  %ok1032 = and i1 %rok1032, %mok1032
  call void @check(i1 %ok1032, ptr @rmw_umax_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1033 = call i128 @rmw_umax(ptr @cell, i128 0)
  %rok1033 = icmp eq i128 %r1033, 1512366075204170947332355369683137040
  %m1033 = load i128, ptr @cell, align 16
  %mok1033 = icmp eq i128 %m1033, 1512366075204170947332355369683137040
  %ok1033 = and i1 %rok1033, %mok1033
  call void @check(i1 %ok1033, ptr @rmw_umax_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1034 = call i128 @rmw_umax(ptr @cell, i128 1)
  %rok1034 = icmp eq i128 %r1034, 1512366075204170947332355369683137040
  %m1034 = load i128, ptr @cell, align 16
  %mok1034 = icmp eq i128 %m1034, 1512366075204170947332355369683137040
  %ok1034 = and i1 %rok1034, %mok1034
  call void @check(i1 %ok1034, ptr @rmw_umax_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1035 = call i128 @rmw_umax(ptr @cell, i128 -1)
  %rok1035 = icmp eq i128 %r1035, 1512366075204170947332355369683137040
  %m1035 = load i128, ptr @cell, align 16
  %mok1035 = icmp eq i128 %m1035, -1
  %ok1035 = and i1 %rok1035, %mok1035
  call void @check(i1 %ok1035, ptr @rmw_umax_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1036 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551616)
  %rok1036 = icmp eq i128 %r1036, 1512366075204170947332355369683137040
  %m1036 = load i128, ptr @cell, align 16
  %mok1036 = icmp eq i128 %m1036, 1512366075204170947332355369683137040
  %ok1036 = and i1 %rok1036, %mok1036
  call void @check(i1 %ok1036, ptr @rmw_umax_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1037 = call i128 @rmw_umax(ptr @cell, i128 18446744073709551615)
  %rok1037 = icmp eq i128 %r1037, 1512366075204170947332355369683137040
  %m1037 = load i128, ptr @cell, align 16
  %mok1037 = icmp eq i128 %m1037, 1512366075204170947332355369683137040
  %ok1037 = and i1 %rok1037, %mok1037
  call void @check(i1 %ok1037, ptr @rmw_umax_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1038 = call i128 @rmw_umax(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1038 = icmp eq i128 %r1038, 1512366075204170947332355369683137040
  %m1038 = load i128, ptr @cell, align 16
  %mok1038 = icmp eq i128 %m1038, -170141183460469231731687303715884105728
  %ok1038 = and i1 %rok1038, %mok1038
  call void @check(i1 %ok1038, ptr @rmw_umax_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1039 = call i128 @rmw_umax(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1039 = icmp eq i128 %r1039, 1512366075204170947332355369683137040
  %m1039 = load i128, ptr @cell, align 16
  %mok1039 = icmp eq i128 %m1039, 170141183460469231731687303715884105727
  %ok1039 = and i1 %rok1039, %mok1039
  call void @check(i1 %ok1039, ptr @rmw_umax_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1040 = call i128 @rmw_umax(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1040 = icmp eq i128 %r1040, 1512366075204170947332355369683137040
  %m1040 = load i128, ptr @cell, align 16
  %mok1040 = icmp eq i128 %m1040, 1512366075204170947332355369683137040
  %ok1040 = and i1 %rok1040, %mok1040
  call void @check(i1 %ok1040, ptr @rmw_umax_name)
  store i128 0, ptr @cell, align 16
  %r1041 = call i128 @rmw_umin(ptr @cell, i128 0)
  %rok1041 = icmp eq i128 %r1041, 0
  %m1041 = load i128, ptr @cell, align 16
  %mok1041 = icmp eq i128 %m1041, 0
  %ok1041 = and i1 %rok1041, %mok1041
  call void @check(i1 %ok1041, ptr @rmw_umin_name)
  store i128 0, ptr @cell, align 16
  %r1042 = call i128 @rmw_umin(ptr @cell, i128 1)
  %rok1042 = icmp eq i128 %r1042, 0
  %m1042 = load i128, ptr @cell, align 16
  %mok1042 = icmp eq i128 %m1042, 0
  %ok1042 = and i1 %rok1042, %mok1042
  call void @check(i1 %ok1042, ptr @rmw_umin_name)
  store i128 0, ptr @cell, align 16
  %r1043 = call i128 @rmw_umin(ptr @cell, i128 -1)
  %rok1043 = icmp eq i128 %r1043, 0
  %m1043 = load i128, ptr @cell, align 16
  %mok1043 = icmp eq i128 %m1043, 0
  %ok1043 = and i1 %rok1043, %mok1043
  call void @check(i1 %ok1043, ptr @rmw_umin_name)
  store i128 0, ptr @cell, align 16
  %r1044 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551616)
  %rok1044 = icmp eq i128 %r1044, 0
  %m1044 = load i128, ptr @cell, align 16
  %mok1044 = icmp eq i128 %m1044, 0
  %ok1044 = and i1 %rok1044, %mok1044
  call void @check(i1 %ok1044, ptr @rmw_umin_name)
  store i128 0, ptr @cell, align 16
  %r1045 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551615)
  %rok1045 = icmp eq i128 %r1045, 0
  %m1045 = load i128, ptr @cell, align 16
  %mok1045 = icmp eq i128 %m1045, 0
  %ok1045 = and i1 %rok1045, %mok1045
  call void @check(i1 %ok1045, ptr @rmw_umin_name)
  store i128 0, ptr @cell, align 16
  %r1046 = call i128 @rmw_umin(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1046 = icmp eq i128 %r1046, 0
  %m1046 = load i128, ptr @cell, align 16
  %mok1046 = icmp eq i128 %m1046, 0
  %ok1046 = and i1 %rok1046, %mok1046
  call void @check(i1 %ok1046, ptr @rmw_umin_name)
  store i128 0, ptr @cell, align 16
  %r1047 = call i128 @rmw_umin(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1047 = icmp eq i128 %r1047, 0
  %m1047 = load i128, ptr @cell, align 16
  %mok1047 = icmp eq i128 %m1047, 0
  %ok1047 = and i1 %rok1047, %mok1047
  call void @check(i1 %ok1047, ptr @rmw_umin_name)
  store i128 0, ptr @cell, align 16
  %r1048 = call i128 @rmw_umin(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1048 = icmp eq i128 %r1048, 0
  %m1048 = load i128, ptr @cell, align 16
  %mok1048 = icmp eq i128 %m1048, 0
  %ok1048 = and i1 %rok1048, %mok1048
  call void @check(i1 %ok1048, ptr @rmw_umin_name)
  store i128 1, ptr @cell, align 16
  %r1049 = call i128 @rmw_umin(ptr @cell, i128 0)
  %rok1049 = icmp eq i128 %r1049, 1
  %m1049 = load i128, ptr @cell, align 16
  %mok1049 = icmp eq i128 %m1049, 0
  %ok1049 = and i1 %rok1049, %mok1049
  call void @check(i1 %ok1049, ptr @rmw_umin_name)
  store i128 1, ptr @cell, align 16
  %r1050 = call i128 @rmw_umin(ptr @cell, i128 1)
  %rok1050 = icmp eq i128 %r1050, 1
  %m1050 = load i128, ptr @cell, align 16
  %mok1050 = icmp eq i128 %m1050, 1
  %ok1050 = and i1 %rok1050, %mok1050
  call void @check(i1 %ok1050, ptr @rmw_umin_name)
  store i128 1, ptr @cell, align 16
  %r1051 = call i128 @rmw_umin(ptr @cell, i128 -1)
  %rok1051 = icmp eq i128 %r1051, 1
  %m1051 = load i128, ptr @cell, align 16
  %mok1051 = icmp eq i128 %m1051, 1
  %ok1051 = and i1 %rok1051, %mok1051
  call void @check(i1 %ok1051, ptr @rmw_umin_name)
  store i128 1, ptr @cell, align 16
  %r1052 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551616)
  %rok1052 = icmp eq i128 %r1052, 1
  %m1052 = load i128, ptr @cell, align 16
  %mok1052 = icmp eq i128 %m1052, 1
  %ok1052 = and i1 %rok1052, %mok1052
  call void @check(i1 %ok1052, ptr @rmw_umin_name)
  store i128 1, ptr @cell, align 16
  %r1053 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551615)
  %rok1053 = icmp eq i128 %r1053, 1
  %m1053 = load i128, ptr @cell, align 16
  %mok1053 = icmp eq i128 %m1053, 1
  %ok1053 = and i1 %rok1053, %mok1053
  call void @check(i1 %ok1053, ptr @rmw_umin_name)
  store i128 1, ptr @cell, align 16
  %r1054 = call i128 @rmw_umin(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1054 = icmp eq i128 %r1054, 1
  %m1054 = load i128, ptr @cell, align 16
  %mok1054 = icmp eq i128 %m1054, 1
  %ok1054 = and i1 %rok1054, %mok1054
  call void @check(i1 %ok1054, ptr @rmw_umin_name)
  store i128 1, ptr @cell, align 16
  %r1055 = call i128 @rmw_umin(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1055 = icmp eq i128 %r1055, 1
  %m1055 = load i128, ptr @cell, align 16
  %mok1055 = icmp eq i128 %m1055, 1
  %ok1055 = and i1 %rok1055, %mok1055
  call void @check(i1 %ok1055, ptr @rmw_umin_name)
  store i128 1, ptr @cell, align 16
  %r1056 = call i128 @rmw_umin(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1056 = icmp eq i128 %r1056, 1
  %m1056 = load i128, ptr @cell, align 16
  %mok1056 = icmp eq i128 %m1056, 1
  %ok1056 = and i1 %rok1056, %mok1056
  call void @check(i1 %ok1056, ptr @rmw_umin_name)
  store i128 -1, ptr @cell, align 16
  %r1057 = call i128 @rmw_umin(ptr @cell, i128 0)
  %rok1057 = icmp eq i128 %r1057, -1
  %m1057 = load i128, ptr @cell, align 16
  %mok1057 = icmp eq i128 %m1057, 0
  %ok1057 = and i1 %rok1057, %mok1057
  call void @check(i1 %ok1057, ptr @rmw_umin_name)
  store i128 -1, ptr @cell, align 16
  %r1058 = call i128 @rmw_umin(ptr @cell, i128 1)
  %rok1058 = icmp eq i128 %r1058, -1
  %m1058 = load i128, ptr @cell, align 16
  %mok1058 = icmp eq i128 %m1058, 1
  %ok1058 = and i1 %rok1058, %mok1058
  call void @check(i1 %ok1058, ptr @rmw_umin_name)
  store i128 -1, ptr @cell, align 16
  %r1059 = call i128 @rmw_umin(ptr @cell, i128 -1)
  %rok1059 = icmp eq i128 %r1059, -1
  %m1059 = load i128, ptr @cell, align 16
  %mok1059 = icmp eq i128 %m1059, -1
  %ok1059 = and i1 %rok1059, %mok1059
  call void @check(i1 %ok1059, ptr @rmw_umin_name)
  store i128 -1, ptr @cell, align 16
  %r1060 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551616)
  %rok1060 = icmp eq i128 %r1060, -1
  %m1060 = load i128, ptr @cell, align 16
  %mok1060 = icmp eq i128 %m1060, 18446744073709551616
  %ok1060 = and i1 %rok1060, %mok1060
  call void @check(i1 %ok1060, ptr @rmw_umin_name)
  store i128 -1, ptr @cell, align 16
  %r1061 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551615)
  %rok1061 = icmp eq i128 %r1061, -1
  %m1061 = load i128, ptr @cell, align 16
  %mok1061 = icmp eq i128 %m1061, 18446744073709551615
  %ok1061 = and i1 %rok1061, %mok1061
  call void @check(i1 %ok1061, ptr @rmw_umin_name)
  store i128 -1, ptr @cell, align 16
  %r1062 = call i128 @rmw_umin(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1062 = icmp eq i128 %r1062, -1
  %m1062 = load i128, ptr @cell, align 16
  %mok1062 = icmp eq i128 %m1062, -170141183460469231731687303715884105728
  %ok1062 = and i1 %rok1062, %mok1062
  call void @check(i1 %ok1062, ptr @rmw_umin_name)
  store i128 -1, ptr @cell, align 16
  %r1063 = call i128 @rmw_umin(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1063 = icmp eq i128 %r1063, -1
  %m1063 = load i128, ptr @cell, align 16
  %mok1063 = icmp eq i128 %m1063, 170141183460469231731687303715884105727
  %ok1063 = and i1 %rok1063, %mok1063
  call void @check(i1 %ok1063, ptr @rmw_umin_name)
  store i128 -1, ptr @cell, align 16
  %r1064 = call i128 @rmw_umin(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1064 = icmp eq i128 %r1064, -1
  %m1064 = load i128, ptr @cell, align 16
  %mok1064 = icmp eq i128 %m1064, 1512366075204170947332355369683137040
  %ok1064 = and i1 %rok1064, %mok1064
  call void @check(i1 %ok1064, ptr @rmw_umin_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1065 = call i128 @rmw_umin(ptr @cell, i128 0)
  %rok1065 = icmp eq i128 %r1065, 18446744073709551616
  %m1065 = load i128, ptr @cell, align 16
  %mok1065 = icmp eq i128 %m1065, 0
  %ok1065 = and i1 %rok1065, %mok1065
  call void @check(i1 %ok1065, ptr @rmw_umin_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1066 = call i128 @rmw_umin(ptr @cell, i128 1)
  %rok1066 = icmp eq i128 %r1066, 18446744073709551616
  %m1066 = load i128, ptr @cell, align 16
  %mok1066 = icmp eq i128 %m1066, 1
  %ok1066 = and i1 %rok1066, %mok1066
  call void @check(i1 %ok1066, ptr @rmw_umin_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1067 = call i128 @rmw_umin(ptr @cell, i128 -1)
  %rok1067 = icmp eq i128 %r1067, 18446744073709551616
  %m1067 = load i128, ptr @cell, align 16
  %mok1067 = icmp eq i128 %m1067, 18446744073709551616
  %ok1067 = and i1 %rok1067, %mok1067
  call void @check(i1 %ok1067, ptr @rmw_umin_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1068 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551616)
  %rok1068 = icmp eq i128 %r1068, 18446744073709551616
  %m1068 = load i128, ptr @cell, align 16
  %mok1068 = icmp eq i128 %m1068, 18446744073709551616
  %ok1068 = and i1 %rok1068, %mok1068
  call void @check(i1 %ok1068, ptr @rmw_umin_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1069 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551615)
  %rok1069 = icmp eq i128 %r1069, 18446744073709551616
  %m1069 = load i128, ptr @cell, align 16
  %mok1069 = icmp eq i128 %m1069, 18446744073709551615
  %ok1069 = and i1 %rok1069, %mok1069
  call void @check(i1 %ok1069, ptr @rmw_umin_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1070 = call i128 @rmw_umin(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1070 = icmp eq i128 %r1070, 18446744073709551616
  %m1070 = load i128, ptr @cell, align 16
  %mok1070 = icmp eq i128 %m1070, 18446744073709551616
  %ok1070 = and i1 %rok1070, %mok1070
  call void @check(i1 %ok1070, ptr @rmw_umin_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1071 = call i128 @rmw_umin(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1071 = icmp eq i128 %r1071, 18446744073709551616
  %m1071 = load i128, ptr @cell, align 16
  %mok1071 = icmp eq i128 %m1071, 18446744073709551616
  %ok1071 = and i1 %rok1071, %mok1071
  call void @check(i1 %ok1071, ptr @rmw_umin_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1072 = call i128 @rmw_umin(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1072 = icmp eq i128 %r1072, 18446744073709551616
  %m1072 = load i128, ptr @cell, align 16
  %mok1072 = icmp eq i128 %m1072, 18446744073709551616
  %ok1072 = and i1 %rok1072, %mok1072
  call void @check(i1 %ok1072, ptr @rmw_umin_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1073 = call i128 @rmw_umin(ptr @cell, i128 0)
  %rok1073 = icmp eq i128 %r1073, 18446744073709551615
  %m1073 = load i128, ptr @cell, align 16
  %mok1073 = icmp eq i128 %m1073, 0
  %ok1073 = and i1 %rok1073, %mok1073
  call void @check(i1 %ok1073, ptr @rmw_umin_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1074 = call i128 @rmw_umin(ptr @cell, i128 1)
  %rok1074 = icmp eq i128 %r1074, 18446744073709551615
  %m1074 = load i128, ptr @cell, align 16
  %mok1074 = icmp eq i128 %m1074, 1
  %ok1074 = and i1 %rok1074, %mok1074
  call void @check(i1 %ok1074, ptr @rmw_umin_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1075 = call i128 @rmw_umin(ptr @cell, i128 -1)
  %rok1075 = icmp eq i128 %r1075, 18446744073709551615
  %m1075 = load i128, ptr @cell, align 16
  %mok1075 = icmp eq i128 %m1075, 18446744073709551615
  %ok1075 = and i1 %rok1075, %mok1075
  call void @check(i1 %ok1075, ptr @rmw_umin_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1076 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551616)
  %rok1076 = icmp eq i128 %r1076, 18446744073709551615
  %m1076 = load i128, ptr @cell, align 16
  %mok1076 = icmp eq i128 %m1076, 18446744073709551615
  %ok1076 = and i1 %rok1076, %mok1076
  call void @check(i1 %ok1076, ptr @rmw_umin_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1077 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551615)
  %rok1077 = icmp eq i128 %r1077, 18446744073709551615
  %m1077 = load i128, ptr @cell, align 16
  %mok1077 = icmp eq i128 %m1077, 18446744073709551615
  %ok1077 = and i1 %rok1077, %mok1077
  call void @check(i1 %ok1077, ptr @rmw_umin_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1078 = call i128 @rmw_umin(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1078 = icmp eq i128 %r1078, 18446744073709551615
  %m1078 = load i128, ptr @cell, align 16
  %mok1078 = icmp eq i128 %m1078, 18446744073709551615
  %ok1078 = and i1 %rok1078, %mok1078
  call void @check(i1 %ok1078, ptr @rmw_umin_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1079 = call i128 @rmw_umin(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1079 = icmp eq i128 %r1079, 18446744073709551615
  %m1079 = load i128, ptr @cell, align 16
  %mok1079 = icmp eq i128 %m1079, 18446744073709551615
  %ok1079 = and i1 %rok1079, %mok1079
  call void @check(i1 %ok1079, ptr @rmw_umin_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1080 = call i128 @rmw_umin(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1080 = icmp eq i128 %r1080, 18446744073709551615
  %m1080 = load i128, ptr @cell, align 16
  %mok1080 = icmp eq i128 %m1080, 18446744073709551615
  %ok1080 = and i1 %rok1080, %mok1080
  call void @check(i1 %ok1080, ptr @rmw_umin_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1081 = call i128 @rmw_umin(ptr @cell, i128 0)
  %rok1081 = icmp eq i128 %r1081, -170141183460469231731687303715884105728
  %m1081 = load i128, ptr @cell, align 16
  %mok1081 = icmp eq i128 %m1081, 0
  %ok1081 = and i1 %rok1081, %mok1081
  call void @check(i1 %ok1081, ptr @rmw_umin_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1082 = call i128 @rmw_umin(ptr @cell, i128 1)
  %rok1082 = icmp eq i128 %r1082, -170141183460469231731687303715884105728
  %m1082 = load i128, ptr @cell, align 16
  %mok1082 = icmp eq i128 %m1082, 1
  %ok1082 = and i1 %rok1082, %mok1082
  call void @check(i1 %ok1082, ptr @rmw_umin_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1083 = call i128 @rmw_umin(ptr @cell, i128 -1)
  %rok1083 = icmp eq i128 %r1083, -170141183460469231731687303715884105728
  %m1083 = load i128, ptr @cell, align 16
  %mok1083 = icmp eq i128 %m1083, -170141183460469231731687303715884105728
  %ok1083 = and i1 %rok1083, %mok1083
  call void @check(i1 %ok1083, ptr @rmw_umin_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1084 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551616)
  %rok1084 = icmp eq i128 %r1084, -170141183460469231731687303715884105728
  %m1084 = load i128, ptr @cell, align 16
  %mok1084 = icmp eq i128 %m1084, 18446744073709551616
  %ok1084 = and i1 %rok1084, %mok1084
  call void @check(i1 %ok1084, ptr @rmw_umin_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1085 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551615)
  %rok1085 = icmp eq i128 %r1085, -170141183460469231731687303715884105728
  %m1085 = load i128, ptr @cell, align 16
  %mok1085 = icmp eq i128 %m1085, 18446744073709551615
  %ok1085 = and i1 %rok1085, %mok1085
  call void @check(i1 %ok1085, ptr @rmw_umin_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1086 = call i128 @rmw_umin(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1086 = icmp eq i128 %r1086, -170141183460469231731687303715884105728
  %m1086 = load i128, ptr @cell, align 16
  %mok1086 = icmp eq i128 %m1086, -170141183460469231731687303715884105728
  %ok1086 = and i1 %rok1086, %mok1086
  call void @check(i1 %ok1086, ptr @rmw_umin_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1087 = call i128 @rmw_umin(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1087 = icmp eq i128 %r1087, -170141183460469231731687303715884105728
  %m1087 = load i128, ptr @cell, align 16
  %mok1087 = icmp eq i128 %m1087, 170141183460469231731687303715884105727
  %ok1087 = and i1 %rok1087, %mok1087
  call void @check(i1 %ok1087, ptr @rmw_umin_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1088 = call i128 @rmw_umin(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1088 = icmp eq i128 %r1088, -170141183460469231731687303715884105728
  %m1088 = load i128, ptr @cell, align 16
  %mok1088 = icmp eq i128 %m1088, 1512366075204170947332355369683137040
  %ok1088 = and i1 %rok1088, %mok1088
  call void @check(i1 %ok1088, ptr @rmw_umin_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1089 = call i128 @rmw_umin(ptr @cell, i128 0)
  %rok1089 = icmp eq i128 %r1089, 170141183460469231731687303715884105727
  %m1089 = load i128, ptr @cell, align 16
  %mok1089 = icmp eq i128 %m1089, 0
  %ok1089 = and i1 %rok1089, %mok1089
  call void @check(i1 %ok1089, ptr @rmw_umin_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1090 = call i128 @rmw_umin(ptr @cell, i128 1)
  %rok1090 = icmp eq i128 %r1090, 170141183460469231731687303715884105727
  %m1090 = load i128, ptr @cell, align 16
  %mok1090 = icmp eq i128 %m1090, 1
  %ok1090 = and i1 %rok1090, %mok1090
  call void @check(i1 %ok1090, ptr @rmw_umin_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1091 = call i128 @rmw_umin(ptr @cell, i128 -1)
  %rok1091 = icmp eq i128 %r1091, 170141183460469231731687303715884105727
  %m1091 = load i128, ptr @cell, align 16
  %mok1091 = icmp eq i128 %m1091, 170141183460469231731687303715884105727
  %ok1091 = and i1 %rok1091, %mok1091
  call void @check(i1 %ok1091, ptr @rmw_umin_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1092 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551616)
  %rok1092 = icmp eq i128 %r1092, 170141183460469231731687303715884105727
  %m1092 = load i128, ptr @cell, align 16
  %mok1092 = icmp eq i128 %m1092, 18446744073709551616
  %ok1092 = and i1 %rok1092, %mok1092
  call void @check(i1 %ok1092, ptr @rmw_umin_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1093 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551615)
  %rok1093 = icmp eq i128 %r1093, 170141183460469231731687303715884105727
  %m1093 = load i128, ptr @cell, align 16
  %mok1093 = icmp eq i128 %m1093, 18446744073709551615
  %ok1093 = and i1 %rok1093, %mok1093
  call void @check(i1 %ok1093, ptr @rmw_umin_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1094 = call i128 @rmw_umin(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1094 = icmp eq i128 %r1094, 170141183460469231731687303715884105727
  %m1094 = load i128, ptr @cell, align 16
  %mok1094 = icmp eq i128 %m1094, 170141183460469231731687303715884105727
  %ok1094 = and i1 %rok1094, %mok1094
  call void @check(i1 %ok1094, ptr @rmw_umin_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1095 = call i128 @rmw_umin(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1095 = icmp eq i128 %r1095, 170141183460469231731687303715884105727
  %m1095 = load i128, ptr @cell, align 16
  %mok1095 = icmp eq i128 %m1095, 170141183460469231731687303715884105727
  %ok1095 = and i1 %rok1095, %mok1095
  call void @check(i1 %ok1095, ptr @rmw_umin_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1096 = call i128 @rmw_umin(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1096 = icmp eq i128 %r1096, 170141183460469231731687303715884105727
  %m1096 = load i128, ptr @cell, align 16
  %mok1096 = icmp eq i128 %m1096, 1512366075204170947332355369683137040
  %ok1096 = and i1 %rok1096, %mok1096
  call void @check(i1 %ok1096, ptr @rmw_umin_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1097 = call i128 @rmw_umin(ptr @cell, i128 0)
  %rok1097 = icmp eq i128 %r1097, 1512366075204170947332355369683137040
  %m1097 = load i128, ptr @cell, align 16
  %mok1097 = icmp eq i128 %m1097, 0
  %ok1097 = and i1 %rok1097, %mok1097
  call void @check(i1 %ok1097, ptr @rmw_umin_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1098 = call i128 @rmw_umin(ptr @cell, i128 1)
  %rok1098 = icmp eq i128 %r1098, 1512366075204170947332355369683137040
  %m1098 = load i128, ptr @cell, align 16
  %mok1098 = icmp eq i128 %m1098, 1
  %ok1098 = and i1 %rok1098, %mok1098
  call void @check(i1 %ok1098, ptr @rmw_umin_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1099 = call i128 @rmw_umin(ptr @cell, i128 -1)
  %rok1099 = icmp eq i128 %r1099, 1512366075204170947332355369683137040
  %m1099 = load i128, ptr @cell, align 16
  %mok1099 = icmp eq i128 %m1099, 1512366075204170947332355369683137040
  %ok1099 = and i1 %rok1099, %mok1099
  call void @check(i1 %ok1099, ptr @rmw_umin_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1100 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551616)
  %rok1100 = icmp eq i128 %r1100, 1512366075204170947332355369683137040
  %m1100 = load i128, ptr @cell, align 16
  %mok1100 = icmp eq i128 %m1100, 18446744073709551616
  %ok1100 = and i1 %rok1100, %mok1100
  call void @check(i1 %ok1100, ptr @rmw_umin_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1101 = call i128 @rmw_umin(ptr @cell, i128 18446744073709551615)
  %rok1101 = icmp eq i128 %r1101, 1512366075204170947332355369683137040
  %m1101 = load i128, ptr @cell, align 16
  %mok1101 = icmp eq i128 %m1101, 18446744073709551615
  %ok1101 = and i1 %rok1101, %mok1101
  call void @check(i1 %ok1101, ptr @rmw_umin_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1102 = call i128 @rmw_umin(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1102 = icmp eq i128 %r1102, 1512366075204170947332355369683137040
  %m1102 = load i128, ptr @cell, align 16
  %mok1102 = icmp eq i128 %m1102, 1512366075204170947332355369683137040
  %ok1102 = and i1 %rok1102, %mok1102
  call void @check(i1 %ok1102, ptr @rmw_umin_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1103 = call i128 @rmw_umin(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1103 = icmp eq i128 %r1103, 1512366075204170947332355369683137040
  %m1103 = load i128, ptr @cell, align 16
  %mok1103 = icmp eq i128 %m1103, 1512366075204170947332355369683137040
  %ok1103 = and i1 %rok1103, %mok1103
  call void @check(i1 %ok1103, ptr @rmw_umin_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1104 = call i128 @rmw_umin(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1104 = icmp eq i128 %r1104, 1512366075204170947332355369683137040
  %m1104 = load i128, ptr @cell, align 16
  %mok1104 = icmp eq i128 %m1104, 1512366075204170947332355369683137040
  %ok1104 = and i1 %rok1104, %mok1104
  call void @check(i1 %ok1104, ptr @rmw_umin_name)
  store i128 0, ptr @cell, align 16
  %r1105 = call i128 @rmw_uinc_wrap(ptr @cell, i128 0)
  %rok1105 = icmp eq i128 %r1105, 0
  %m1105 = load i128, ptr @cell, align 16
  %mok1105 = icmp eq i128 %m1105, 0
  %ok1105 = and i1 %rok1105, %mok1105
  call void @check(i1 %ok1105, ptr @rmw_uinc_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1106 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1)
  %rok1106 = icmp eq i128 %r1106, 0
  %m1106 = load i128, ptr @cell, align 16
  %mok1106 = icmp eq i128 %m1106, 1
  %ok1106 = and i1 %rok1106, %mok1106
  call void @check(i1 %ok1106, ptr @rmw_uinc_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1107 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -1)
  %rok1107 = icmp eq i128 %r1107, 0
  %m1107 = load i128, ptr @cell, align 16
  %mok1107 = icmp eq i128 %m1107, 1
  %ok1107 = and i1 %rok1107, %mok1107
  call void @check(i1 %ok1107, ptr @rmw_uinc_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1108 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551616)
  %rok1108 = icmp eq i128 %r1108, 0
  %m1108 = load i128, ptr @cell, align 16
  %mok1108 = icmp eq i128 %m1108, 1
  %ok1108 = and i1 %rok1108, %mok1108
  call void @check(i1 %ok1108, ptr @rmw_uinc_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1109 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551615)
  %rok1109 = icmp eq i128 %r1109, 0
  %m1109 = load i128, ptr @cell, align 16
  %mok1109 = icmp eq i128 %m1109, 1
  %ok1109 = and i1 %rok1109, %mok1109
  call void @check(i1 %ok1109, ptr @rmw_uinc_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1110 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1110 = icmp eq i128 %r1110, 0
  %m1110 = load i128, ptr @cell, align 16
  %mok1110 = icmp eq i128 %m1110, 1
  %ok1110 = and i1 %rok1110, %mok1110
  call void @check(i1 %ok1110, ptr @rmw_uinc_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1111 = call i128 @rmw_uinc_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1111 = icmp eq i128 %r1111, 0
  %m1111 = load i128, ptr @cell, align 16
  %mok1111 = icmp eq i128 %m1111, 1
  %ok1111 = and i1 %rok1111, %mok1111
  call void @check(i1 %ok1111, ptr @rmw_uinc_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1112 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1112 = icmp eq i128 %r1112, 0
  %m1112 = load i128, ptr @cell, align 16
  %mok1112 = icmp eq i128 %m1112, 1
  %ok1112 = and i1 %rok1112, %mok1112
  call void @check(i1 %ok1112, ptr @rmw_uinc_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1113 = call i128 @rmw_uinc_wrap(ptr @cell, i128 0)
  %rok1113 = icmp eq i128 %r1113, 1
  %m1113 = load i128, ptr @cell, align 16
  %mok1113 = icmp eq i128 %m1113, 0
  %ok1113 = and i1 %rok1113, %mok1113
  call void @check(i1 %ok1113, ptr @rmw_uinc_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1114 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1)
  %rok1114 = icmp eq i128 %r1114, 1
  %m1114 = load i128, ptr @cell, align 16
  %mok1114 = icmp eq i128 %m1114, 0
  %ok1114 = and i1 %rok1114, %mok1114
  call void @check(i1 %ok1114, ptr @rmw_uinc_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1115 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -1)
  %rok1115 = icmp eq i128 %r1115, 1
  %m1115 = load i128, ptr @cell, align 16
  %mok1115 = icmp eq i128 %m1115, 2
  %ok1115 = and i1 %rok1115, %mok1115
  call void @check(i1 %ok1115, ptr @rmw_uinc_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1116 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551616)
  %rok1116 = icmp eq i128 %r1116, 1
  %m1116 = load i128, ptr @cell, align 16
  %mok1116 = icmp eq i128 %m1116, 2
  %ok1116 = and i1 %rok1116, %mok1116
  call void @check(i1 %ok1116, ptr @rmw_uinc_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1117 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551615)
  %rok1117 = icmp eq i128 %r1117, 1
  %m1117 = load i128, ptr @cell, align 16
  %mok1117 = icmp eq i128 %m1117, 2
  %ok1117 = and i1 %rok1117, %mok1117
  call void @check(i1 %ok1117, ptr @rmw_uinc_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1118 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1118 = icmp eq i128 %r1118, 1
  %m1118 = load i128, ptr @cell, align 16
  %mok1118 = icmp eq i128 %m1118, 2
  %ok1118 = and i1 %rok1118, %mok1118
  call void @check(i1 %ok1118, ptr @rmw_uinc_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1119 = call i128 @rmw_uinc_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1119 = icmp eq i128 %r1119, 1
  %m1119 = load i128, ptr @cell, align 16
  %mok1119 = icmp eq i128 %m1119, 2
  %ok1119 = and i1 %rok1119, %mok1119
  call void @check(i1 %ok1119, ptr @rmw_uinc_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1120 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1120 = icmp eq i128 %r1120, 1
  %m1120 = load i128, ptr @cell, align 16
  %mok1120 = icmp eq i128 %m1120, 2
  %ok1120 = and i1 %rok1120, %mok1120
  call void @check(i1 %ok1120, ptr @rmw_uinc_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1121 = call i128 @rmw_uinc_wrap(ptr @cell, i128 0)
  %rok1121 = icmp eq i128 %r1121, -1
  %m1121 = load i128, ptr @cell, align 16
  %mok1121 = icmp eq i128 %m1121, 0
  %ok1121 = and i1 %rok1121, %mok1121
  call void @check(i1 %ok1121, ptr @rmw_uinc_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1122 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1)
  %rok1122 = icmp eq i128 %r1122, -1
  %m1122 = load i128, ptr @cell, align 16
  %mok1122 = icmp eq i128 %m1122, 0
  %ok1122 = and i1 %rok1122, %mok1122
  call void @check(i1 %ok1122, ptr @rmw_uinc_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1123 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -1)
  %rok1123 = icmp eq i128 %r1123, -1
  %m1123 = load i128, ptr @cell, align 16
  %mok1123 = icmp eq i128 %m1123, 0
  %ok1123 = and i1 %rok1123, %mok1123
  call void @check(i1 %ok1123, ptr @rmw_uinc_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1124 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551616)
  %rok1124 = icmp eq i128 %r1124, -1
  %m1124 = load i128, ptr @cell, align 16
  %mok1124 = icmp eq i128 %m1124, 0
  %ok1124 = and i1 %rok1124, %mok1124
  call void @check(i1 %ok1124, ptr @rmw_uinc_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1125 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551615)
  %rok1125 = icmp eq i128 %r1125, -1
  %m1125 = load i128, ptr @cell, align 16
  %mok1125 = icmp eq i128 %m1125, 0
  %ok1125 = and i1 %rok1125, %mok1125
  call void @check(i1 %ok1125, ptr @rmw_uinc_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1126 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1126 = icmp eq i128 %r1126, -1
  %m1126 = load i128, ptr @cell, align 16
  %mok1126 = icmp eq i128 %m1126, 0
  %ok1126 = and i1 %rok1126, %mok1126
  call void @check(i1 %ok1126, ptr @rmw_uinc_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1127 = call i128 @rmw_uinc_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1127 = icmp eq i128 %r1127, -1
  %m1127 = load i128, ptr @cell, align 16
  %mok1127 = icmp eq i128 %m1127, 0
  %ok1127 = and i1 %rok1127, %mok1127
  call void @check(i1 %ok1127, ptr @rmw_uinc_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1128 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1128 = icmp eq i128 %r1128, -1
  %m1128 = load i128, ptr @cell, align 16
  %mok1128 = icmp eq i128 %m1128, 0
  %ok1128 = and i1 %rok1128, %mok1128
  call void @check(i1 %ok1128, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1129 = call i128 @rmw_uinc_wrap(ptr @cell, i128 0)
  %rok1129 = icmp eq i128 %r1129, 18446744073709551616
  %m1129 = load i128, ptr @cell, align 16
  %mok1129 = icmp eq i128 %m1129, 0
  %ok1129 = and i1 %rok1129, %mok1129
  call void @check(i1 %ok1129, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1130 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1)
  %rok1130 = icmp eq i128 %r1130, 18446744073709551616
  %m1130 = load i128, ptr @cell, align 16
  %mok1130 = icmp eq i128 %m1130, 0
  %ok1130 = and i1 %rok1130, %mok1130
  call void @check(i1 %ok1130, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1131 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -1)
  %rok1131 = icmp eq i128 %r1131, 18446744073709551616
  %m1131 = load i128, ptr @cell, align 16
  %mok1131 = icmp eq i128 %m1131, 18446744073709551617
  %ok1131 = and i1 %rok1131, %mok1131
  call void @check(i1 %ok1131, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1132 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551616)
  %rok1132 = icmp eq i128 %r1132, 18446744073709551616
  %m1132 = load i128, ptr @cell, align 16
  %mok1132 = icmp eq i128 %m1132, 0
  %ok1132 = and i1 %rok1132, %mok1132
  call void @check(i1 %ok1132, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1133 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551615)
  %rok1133 = icmp eq i128 %r1133, 18446744073709551616
  %m1133 = load i128, ptr @cell, align 16
  %mok1133 = icmp eq i128 %m1133, 0
  %ok1133 = and i1 %rok1133, %mok1133
  call void @check(i1 %ok1133, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1134 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1134 = icmp eq i128 %r1134, 18446744073709551616
  %m1134 = load i128, ptr @cell, align 16
  %mok1134 = icmp eq i128 %m1134, 18446744073709551617
  %ok1134 = and i1 %rok1134, %mok1134
  call void @check(i1 %ok1134, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1135 = call i128 @rmw_uinc_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1135 = icmp eq i128 %r1135, 18446744073709551616
  %m1135 = load i128, ptr @cell, align 16
  %mok1135 = icmp eq i128 %m1135, 18446744073709551617
  %ok1135 = and i1 %rok1135, %mok1135
  call void @check(i1 %ok1135, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1136 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1136 = icmp eq i128 %r1136, 18446744073709551616
  %m1136 = load i128, ptr @cell, align 16
  %mok1136 = icmp eq i128 %m1136, 18446744073709551617
  %ok1136 = and i1 %rok1136, %mok1136
  call void @check(i1 %ok1136, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1137 = call i128 @rmw_uinc_wrap(ptr @cell, i128 0)
  %rok1137 = icmp eq i128 %r1137, 18446744073709551615
  %m1137 = load i128, ptr @cell, align 16
  %mok1137 = icmp eq i128 %m1137, 0
  %ok1137 = and i1 %rok1137, %mok1137
  call void @check(i1 %ok1137, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1138 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1)
  %rok1138 = icmp eq i128 %r1138, 18446744073709551615
  %m1138 = load i128, ptr @cell, align 16
  %mok1138 = icmp eq i128 %m1138, 0
  %ok1138 = and i1 %rok1138, %mok1138
  call void @check(i1 %ok1138, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1139 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -1)
  %rok1139 = icmp eq i128 %r1139, 18446744073709551615
  %m1139 = load i128, ptr @cell, align 16
  %mok1139 = icmp eq i128 %m1139, 18446744073709551616
  %ok1139 = and i1 %rok1139, %mok1139
  call void @check(i1 %ok1139, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1140 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551616)
  %rok1140 = icmp eq i128 %r1140, 18446744073709551615
  %m1140 = load i128, ptr @cell, align 16
  %mok1140 = icmp eq i128 %m1140, 18446744073709551616
  %ok1140 = and i1 %rok1140, %mok1140
  call void @check(i1 %ok1140, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1141 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551615)
  %rok1141 = icmp eq i128 %r1141, 18446744073709551615
  %m1141 = load i128, ptr @cell, align 16
  %mok1141 = icmp eq i128 %m1141, 0
  %ok1141 = and i1 %rok1141, %mok1141
  call void @check(i1 %ok1141, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1142 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1142 = icmp eq i128 %r1142, 18446744073709551615
  %m1142 = load i128, ptr @cell, align 16
  %mok1142 = icmp eq i128 %m1142, 18446744073709551616
  %ok1142 = and i1 %rok1142, %mok1142
  call void @check(i1 %ok1142, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1143 = call i128 @rmw_uinc_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1143 = icmp eq i128 %r1143, 18446744073709551615
  %m1143 = load i128, ptr @cell, align 16
  %mok1143 = icmp eq i128 %m1143, 18446744073709551616
  %ok1143 = and i1 %rok1143, %mok1143
  call void @check(i1 %ok1143, ptr @rmw_uinc_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1144 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1144 = icmp eq i128 %r1144, 18446744073709551615
  %m1144 = load i128, ptr @cell, align 16
  %mok1144 = icmp eq i128 %m1144, 18446744073709551616
  %ok1144 = and i1 %rok1144, %mok1144
  call void @check(i1 %ok1144, ptr @rmw_uinc_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1145 = call i128 @rmw_uinc_wrap(ptr @cell, i128 0)
  %rok1145 = icmp eq i128 %r1145, -170141183460469231731687303715884105728
  %m1145 = load i128, ptr @cell, align 16
  %mok1145 = icmp eq i128 %m1145, 0
  %ok1145 = and i1 %rok1145, %mok1145
  call void @check(i1 %ok1145, ptr @rmw_uinc_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1146 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1)
  %rok1146 = icmp eq i128 %r1146, -170141183460469231731687303715884105728
  %m1146 = load i128, ptr @cell, align 16
  %mok1146 = icmp eq i128 %m1146, 0
  %ok1146 = and i1 %rok1146, %mok1146
  call void @check(i1 %ok1146, ptr @rmw_uinc_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1147 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -1)
  %rok1147 = icmp eq i128 %r1147, -170141183460469231731687303715884105728
  %m1147 = load i128, ptr @cell, align 16
  %mok1147 = icmp eq i128 %m1147, -170141183460469231731687303715884105727
  %ok1147 = and i1 %rok1147, %mok1147
  call void @check(i1 %ok1147, ptr @rmw_uinc_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1148 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551616)
  %rok1148 = icmp eq i128 %r1148, -170141183460469231731687303715884105728
  %m1148 = load i128, ptr @cell, align 16
  %mok1148 = icmp eq i128 %m1148, 0
  %ok1148 = and i1 %rok1148, %mok1148
  call void @check(i1 %ok1148, ptr @rmw_uinc_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1149 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551615)
  %rok1149 = icmp eq i128 %r1149, -170141183460469231731687303715884105728
  %m1149 = load i128, ptr @cell, align 16
  %mok1149 = icmp eq i128 %m1149, 0
  %ok1149 = and i1 %rok1149, %mok1149
  call void @check(i1 %ok1149, ptr @rmw_uinc_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1150 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1150 = icmp eq i128 %r1150, -170141183460469231731687303715884105728
  %m1150 = load i128, ptr @cell, align 16
  %mok1150 = icmp eq i128 %m1150, 0
  %ok1150 = and i1 %rok1150, %mok1150
  call void @check(i1 %ok1150, ptr @rmw_uinc_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1151 = call i128 @rmw_uinc_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1151 = icmp eq i128 %r1151, -170141183460469231731687303715884105728
  %m1151 = load i128, ptr @cell, align 16
  %mok1151 = icmp eq i128 %m1151, 0
  %ok1151 = and i1 %rok1151, %mok1151
  call void @check(i1 %ok1151, ptr @rmw_uinc_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1152 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1152 = icmp eq i128 %r1152, -170141183460469231731687303715884105728
  %m1152 = load i128, ptr @cell, align 16
  %mok1152 = icmp eq i128 %m1152, 0
  %ok1152 = and i1 %rok1152, %mok1152
  call void @check(i1 %ok1152, ptr @rmw_uinc_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1153 = call i128 @rmw_uinc_wrap(ptr @cell, i128 0)
  %rok1153 = icmp eq i128 %r1153, 170141183460469231731687303715884105727
  %m1153 = load i128, ptr @cell, align 16
  %mok1153 = icmp eq i128 %m1153, 0
  %ok1153 = and i1 %rok1153, %mok1153
  call void @check(i1 %ok1153, ptr @rmw_uinc_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1154 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1)
  %rok1154 = icmp eq i128 %r1154, 170141183460469231731687303715884105727
  %m1154 = load i128, ptr @cell, align 16
  %mok1154 = icmp eq i128 %m1154, 0
  %ok1154 = and i1 %rok1154, %mok1154
  call void @check(i1 %ok1154, ptr @rmw_uinc_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1155 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -1)
  %rok1155 = icmp eq i128 %r1155, 170141183460469231731687303715884105727
  %m1155 = load i128, ptr @cell, align 16
  %mok1155 = icmp eq i128 %m1155, -170141183460469231731687303715884105728
  %ok1155 = and i1 %rok1155, %mok1155
  call void @check(i1 %ok1155, ptr @rmw_uinc_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1156 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551616)
  %rok1156 = icmp eq i128 %r1156, 170141183460469231731687303715884105727
  %m1156 = load i128, ptr @cell, align 16
  %mok1156 = icmp eq i128 %m1156, 0
  %ok1156 = and i1 %rok1156, %mok1156
  call void @check(i1 %ok1156, ptr @rmw_uinc_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1157 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551615)
  %rok1157 = icmp eq i128 %r1157, 170141183460469231731687303715884105727
  %m1157 = load i128, ptr @cell, align 16
  %mok1157 = icmp eq i128 %m1157, 0
  %ok1157 = and i1 %rok1157, %mok1157
  call void @check(i1 %ok1157, ptr @rmw_uinc_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1158 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1158 = icmp eq i128 %r1158, 170141183460469231731687303715884105727
  %m1158 = load i128, ptr @cell, align 16
  %mok1158 = icmp eq i128 %m1158, -170141183460469231731687303715884105728
  %ok1158 = and i1 %rok1158, %mok1158
  call void @check(i1 %ok1158, ptr @rmw_uinc_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1159 = call i128 @rmw_uinc_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1159 = icmp eq i128 %r1159, 170141183460469231731687303715884105727
  %m1159 = load i128, ptr @cell, align 16
  %mok1159 = icmp eq i128 %m1159, 0
  %ok1159 = and i1 %rok1159, %mok1159
  call void @check(i1 %ok1159, ptr @rmw_uinc_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1160 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1160 = icmp eq i128 %r1160, 170141183460469231731687303715884105727
  %m1160 = load i128, ptr @cell, align 16
  %mok1160 = icmp eq i128 %m1160, 0
  %ok1160 = and i1 %rok1160, %mok1160
  call void @check(i1 %ok1160, ptr @rmw_uinc_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1161 = call i128 @rmw_uinc_wrap(ptr @cell, i128 0)
  %rok1161 = icmp eq i128 %r1161, 1512366075204170947332355369683137040
  %m1161 = load i128, ptr @cell, align 16
  %mok1161 = icmp eq i128 %m1161, 0
  %ok1161 = and i1 %rok1161, %mok1161
  call void @check(i1 %ok1161, ptr @rmw_uinc_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1162 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1)
  %rok1162 = icmp eq i128 %r1162, 1512366075204170947332355369683137040
  %m1162 = load i128, ptr @cell, align 16
  %mok1162 = icmp eq i128 %m1162, 0
  %ok1162 = and i1 %rok1162, %mok1162
  call void @check(i1 %ok1162, ptr @rmw_uinc_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1163 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -1)
  %rok1163 = icmp eq i128 %r1163, 1512366075204170947332355369683137040
  %m1163 = load i128, ptr @cell, align 16
  %mok1163 = icmp eq i128 %m1163, 1512366075204170947332355369683137041
  %ok1163 = and i1 %rok1163, %mok1163
  call void @check(i1 %ok1163, ptr @rmw_uinc_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1164 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551616)
  %rok1164 = icmp eq i128 %r1164, 1512366075204170947332355369683137040
  %m1164 = load i128, ptr @cell, align 16
  %mok1164 = icmp eq i128 %m1164, 0
  %ok1164 = and i1 %rok1164, %mok1164
  call void @check(i1 %ok1164, ptr @rmw_uinc_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1165 = call i128 @rmw_uinc_wrap(ptr @cell, i128 18446744073709551615)
  %rok1165 = icmp eq i128 %r1165, 1512366075204170947332355369683137040
  %m1165 = load i128, ptr @cell, align 16
  %mok1165 = icmp eq i128 %m1165, 0
  %ok1165 = and i1 %rok1165, %mok1165
  call void @check(i1 %ok1165, ptr @rmw_uinc_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1166 = call i128 @rmw_uinc_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1166 = icmp eq i128 %r1166, 1512366075204170947332355369683137040
  %m1166 = load i128, ptr @cell, align 16
  %mok1166 = icmp eq i128 %m1166, 1512366075204170947332355369683137041
  %ok1166 = and i1 %rok1166, %mok1166
  call void @check(i1 %ok1166, ptr @rmw_uinc_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1167 = call i128 @rmw_uinc_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1167 = icmp eq i128 %r1167, 1512366075204170947332355369683137040
  %m1167 = load i128, ptr @cell, align 16
  %mok1167 = icmp eq i128 %m1167, 1512366075204170947332355369683137041
  %ok1167 = and i1 %rok1167, %mok1167
  call void @check(i1 %ok1167, ptr @rmw_uinc_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1168 = call i128 @rmw_uinc_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1168 = icmp eq i128 %r1168, 1512366075204170947332355369683137040
  %m1168 = load i128, ptr @cell, align 16
  %mok1168 = icmp eq i128 %m1168, 0
  %ok1168 = and i1 %rok1168, %mok1168
  call void @check(i1 %ok1168, ptr @rmw_uinc_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1169 = call i128 @rmw_udec_wrap(ptr @cell, i128 0)
  %rok1169 = icmp eq i128 %r1169, 0
  %m1169 = load i128, ptr @cell, align 16
  %mok1169 = icmp eq i128 %m1169, 0
  %ok1169 = and i1 %rok1169, %mok1169
  call void @check(i1 %ok1169, ptr @rmw_udec_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1170 = call i128 @rmw_udec_wrap(ptr @cell, i128 1)
  %rok1170 = icmp eq i128 %r1170, 0
  %m1170 = load i128, ptr @cell, align 16
  %mok1170 = icmp eq i128 %m1170, 1
  %ok1170 = and i1 %rok1170, %mok1170
  call void @check(i1 %ok1170, ptr @rmw_udec_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1171 = call i128 @rmw_udec_wrap(ptr @cell, i128 -1)
  %rok1171 = icmp eq i128 %r1171, 0
  %m1171 = load i128, ptr @cell, align 16
  %mok1171 = icmp eq i128 %m1171, -1
  %ok1171 = and i1 %rok1171, %mok1171
  call void @check(i1 %ok1171, ptr @rmw_udec_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1172 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551616)
  %rok1172 = icmp eq i128 %r1172, 0
  %m1172 = load i128, ptr @cell, align 16
  %mok1172 = icmp eq i128 %m1172, 18446744073709551616
  %ok1172 = and i1 %rok1172, %mok1172
  call void @check(i1 %ok1172, ptr @rmw_udec_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1173 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551615)
  %rok1173 = icmp eq i128 %r1173, 0
  %m1173 = load i128, ptr @cell, align 16
  %mok1173 = icmp eq i128 %m1173, 18446744073709551615
  %ok1173 = and i1 %rok1173, %mok1173
  call void @check(i1 %ok1173, ptr @rmw_udec_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1174 = call i128 @rmw_udec_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1174 = icmp eq i128 %r1174, 0
  %m1174 = load i128, ptr @cell, align 16
  %mok1174 = icmp eq i128 %m1174, -170141183460469231731687303715884105728
  %ok1174 = and i1 %rok1174, %mok1174
  call void @check(i1 %ok1174, ptr @rmw_udec_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1175 = call i128 @rmw_udec_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1175 = icmp eq i128 %r1175, 0
  %m1175 = load i128, ptr @cell, align 16
  %mok1175 = icmp eq i128 %m1175, 170141183460469231731687303715884105727
  %ok1175 = and i1 %rok1175, %mok1175
  call void @check(i1 %ok1175, ptr @rmw_udec_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1176 = call i128 @rmw_udec_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1176 = icmp eq i128 %r1176, 0
  %m1176 = load i128, ptr @cell, align 16
  %mok1176 = icmp eq i128 %m1176, 1512366075204170947332355369683137040
  %ok1176 = and i1 %rok1176, %mok1176
  call void @check(i1 %ok1176, ptr @rmw_udec_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1177 = call i128 @rmw_udec_wrap(ptr @cell, i128 0)
  %rok1177 = icmp eq i128 %r1177, 1
  %m1177 = load i128, ptr @cell, align 16
  %mok1177 = icmp eq i128 %m1177, 0
  %ok1177 = and i1 %rok1177, %mok1177
  call void @check(i1 %ok1177, ptr @rmw_udec_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1178 = call i128 @rmw_udec_wrap(ptr @cell, i128 1)
  %rok1178 = icmp eq i128 %r1178, 1
  %m1178 = load i128, ptr @cell, align 16
  %mok1178 = icmp eq i128 %m1178, 0
  %ok1178 = and i1 %rok1178, %mok1178
  call void @check(i1 %ok1178, ptr @rmw_udec_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1179 = call i128 @rmw_udec_wrap(ptr @cell, i128 -1)
  %rok1179 = icmp eq i128 %r1179, 1
  %m1179 = load i128, ptr @cell, align 16
  %mok1179 = icmp eq i128 %m1179, 0
  %ok1179 = and i1 %rok1179, %mok1179
  call void @check(i1 %ok1179, ptr @rmw_udec_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1180 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551616)
  %rok1180 = icmp eq i128 %r1180, 1
  %m1180 = load i128, ptr @cell, align 16
  %mok1180 = icmp eq i128 %m1180, 0
  %ok1180 = and i1 %rok1180, %mok1180
  call void @check(i1 %ok1180, ptr @rmw_udec_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1181 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551615)
  %rok1181 = icmp eq i128 %r1181, 1
  %m1181 = load i128, ptr @cell, align 16
  %mok1181 = icmp eq i128 %m1181, 0
  %ok1181 = and i1 %rok1181, %mok1181
  call void @check(i1 %ok1181, ptr @rmw_udec_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1182 = call i128 @rmw_udec_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1182 = icmp eq i128 %r1182, 1
  %m1182 = load i128, ptr @cell, align 16
  %mok1182 = icmp eq i128 %m1182, 0
  %ok1182 = and i1 %rok1182, %mok1182
  call void @check(i1 %ok1182, ptr @rmw_udec_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1183 = call i128 @rmw_udec_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1183 = icmp eq i128 %r1183, 1
  %m1183 = load i128, ptr @cell, align 16
  %mok1183 = icmp eq i128 %m1183, 0
  %ok1183 = and i1 %rok1183, %mok1183
  call void @check(i1 %ok1183, ptr @rmw_udec_wrap_name)
  store i128 1, ptr @cell, align 16
  %r1184 = call i128 @rmw_udec_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1184 = icmp eq i128 %r1184, 1
  %m1184 = load i128, ptr @cell, align 16
  %mok1184 = icmp eq i128 %m1184, 0
  %ok1184 = and i1 %rok1184, %mok1184
  call void @check(i1 %ok1184, ptr @rmw_udec_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1185 = call i128 @rmw_udec_wrap(ptr @cell, i128 0)
  %rok1185 = icmp eq i128 %r1185, -1
  %m1185 = load i128, ptr @cell, align 16
  %mok1185 = icmp eq i128 %m1185, 0
  %ok1185 = and i1 %rok1185, %mok1185
  call void @check(i1 %ok1185, ptr @rmw_udec_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1186 = call i128 @rmw_udec_wrap(ptr @cell, i128 1)
  %rok1186 = icmp eq i128 %r1186, -1
  %m1186 = load i128, ptr @cell, align 16
  %mok1186 = icmp eq i128 %m1186, 1
  %ok1186 = and i1 %rok1186, %mok1186
  call void @check(i1 %ok1186, ptr @rmw_udec_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1187 = call i128 @rmw_udec_wrap(ptr @cell, i128 -1)
  %rok1187 = icmp eq i128 %r1187, -1
  %m1187 = load i128, ptr @cell, align 16
  %mok1187 = icmp eq i128 %m1187, -2
  %ok1187 = and i1 %rok1187, %mok1187
  call void @check(i1 %ok1187, ptr @rmw_udec_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1188 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551616)
  %rok1188 = icmp eq i128 %r1188, -1
  %m1188 = load i128, ptr @cell, align 16
  %mok1188 = icmp eq i128 %m1188, 18446744073709551616
  %ok1188 = and i1 %rok1188, %mok1188
  call void @check(i1 %ok1188, ptr @rmw_udec_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1189 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551615)
  %rok1189 = icmp eq i128 %r1189, -1
  %m1189 = load i128, ptr @cell, align 16
  %mok1189 = icmp eq i128 %m1189, 18446744073709551615
  %ok1189 = and i1 %rok1189, %mok1189
  call void @check(i1 %ok1189, ptr @rmw_udec_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1190 = call i128 @rmw_udec_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1190 = icmp eq i128 %r1190, -1
  %m1190 = load i128, ptr @cell, align 16
  %mok1190 = icmp eq i128 %m1190, -170141183460469231731687303715884105728
  %ok1190 = and i1 %rok1190, %mok1190
  call void @check(i1 %ok1190, ptr @rmw_udec_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1191 = call i128 @rmw_udec_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1191 = icmp eq i128 %r1191, -1
  %m1191 = load i128, ptr @cell, align 16
  %mok1191 = icmp eq i128 %m1191, 170141183460469231731687303715884105727
  %ok1191 = and i1 %rok1191, %mok1191
  call void @check(i1 %ok1191, ptr @rmw_udec_wrap_name)
  store i128 -1, ptr @cell, align 16
  %r1192 = call i128 @rmw_udec_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1192 = icmp eq i128 %r1192, -1
  %m1192 = load i128, ptr @cell, align 16
  %mok1192 = icmp eq i128 %m1192, 1512366075204170947332355369683137040
  %ok1192 = and i1 %rok1192, %mok1192
  call void @check(i1 %ok1192, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1193 = call i128 @rmw_udec_wrap(ptr @cell, i128 0)
  %rok1193 = icmp eq i128 %r1193, 18446744073709551616
  %m1193 = load i128, ptr @cell, align 16
  %mok1193 = icmp eq i128 %m1193, 0
  %ok1193 = and i1 %rok1193, %mok1193
  call void @check(i1 %ok1193, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1194 = call i128 @rmw_udec_wrap(ptr @cell, i128 1)
  %rok1194 = icmp eq i128 %r1194, 18446744073709551616
  %m1194 = load i128, ptr @cell, align 16
  %mok1194 = icmp eq i128 %m1194, 1
  %ok1194 = and i1 %rok1194, %mok1194
  call void @check(i1 %ok1194, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1195 = call i128 @rmw_udec_wrap(ptr @cell, i128 -1)
  %rok1195 = icmp eq i128 %r1195, 18446744073709551616
  %m1195 = load i128, ptr @cell, align 16
  %mok1195 = icmp eq i128 %m1195, 18446744073709551615
  %ok1195 = and i1 %rok1195, %mok1195
  call void @check(i1 %ok1195, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1196 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551616)
  %rok1196 = icmp eq i128 %r1196, 18446744073709551616
  %m1196 = load i128, ptr @cell, align 16
  %mok1196 = icmp eq i128 %m1196, 18446744073709551615
  %ok1196 = and i1 %rok1196, %mok1196
  call void @check(i1 %ok1196, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1197 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551615)
  %rok1197 = icmp eq i128 %r1197, 18446744073709551616
  %m1197 = load i128, ptr @cell, align 16
  %mok1197 = icmp eq i128 %m1197, 18446744073709551615
  %ok1197 = and i1 %rok1197, %mok1197
  call void @check(i1 %ok1197, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1198 = call i128 @rmw_udec_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1198 = icmp eq i128 %r1198, 18446744073709551616
  %m1198 = load i128, ptr @cell, align 16
  %mok1198 = icmp eq i128 %m1198, 18446744073709551615
  %ok1198 = and i1 %rok1198, %mok1198
  call void @check(i1 %ok1198, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1199 = call i128 @rmw_udec_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1199 = icmp eq i128 %r1199, 18446744073709551616
  %m1199 = load i128, ptr @cell, align 16
  %mok1199 = icmp eq i128 %m1199, 18446744073709551615
  %ok1199 = and i1 %rok1199, %mok1199
  call void @check(i1 %ok1199, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1200 = call i128 @rmw_udec_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1200 = icmp eq i128 %r1200, 18446744073709551616
  %m1200 = load i128, ptr @cell, align 16
  %mok1200 = icmp eq i128 %m1200, 18446744073709551615
  %ok1200 = and i1 %rok1200, %mok1200
  call void @check(i1 %ok1200, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1201 = call i128 @rmw_udec_wrap(ptr @cell, i128 0)
  %rok1201 = icmp eq i128 %r1201, 18446744073709551615
  %m1201 = load i128, ptr @cell, align 16
  %mok1201 = icmp eq i128 %m1201, 0
  %ok1201 = and i1 %rok1201, %mok1201
  call void @check(i1 %ok1201, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1202 = call i128 @rmw_udec_wrap(ptr @cell, i128 1)
  %rok1202 = icmp eq i128 %r1202, 18446744073709551615
  %m1202 = load i128, ptr @cell, align 16
  %mok1202 = icmp eq i128 %m1202, 1
  %ok1202 = and i1 %rok1202, %mok1202
  call void @check(i1 %ok1202, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1203 = call i128 @rmw_udec_wrap(ptr @cell, i128 -1)
  %rok1203 = icmp eq i128 %r1203, 18446744073709551615
  %m1203 = load i128, ptr @cell, align 16
  %mok1203 = icmp eq i128 %m1203, 18446744073709551614
  %ok1203 = and i1 %rok1203, %mok1203
  call void @check(i1 %ok1203, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1204 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551616)
  %rok1204 = icmp eq i128 %r1204, 18446744073709551615
  %m1204 = load i128, ptr @cell, align 16
  %mok1204 = icmp eq i128 %m1204, 18446744073709551614
  %ok1204 = and i1 %rok1204, %mok1204
  call void @check(i1 %ok1204, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1205 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551615)
  %rok1205 = icmp eq i128 %r1205, 18446744073709551615
  %m1205 = load i128, ptr @cell, align 16
  %mok1205 = icmp eq i128 %m1205, 18446744073709551614
  %ok1205 = and i1 %rok1205, %mok1205
  call void @check(i1 %ok1205, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1206 = call i128 @rmw_udec_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1206 = icmp eq i128 %r1206, 18446744073709551615
  %m1206 = load i128, ptr @cell, align 16
  %mok1206 = icmp eq i128 %m1206, 18446744073709551614
  %ok1206 = and i1 %rok1206, %mok1206
  call void @check(i1 %ok1206, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1207 = call i128 @rmw_udec_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1207 = icmp eq i128 %r1207, 18446744073709551615
  %m1207 = load i128, ptr @cell, align 16
  %mok1207 = icmp eq i128 %m1207, 18446744073709551614
  %ok1207 = and i1 %rok1207, %mok1207
  call void @check(i1 %ok1207, ptr @rmw_udec_wrap_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1208 = call i128 @rmw_udec_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1208 = icmp eq i128 %r1208, 18446744073709551615
  %m1208 = load i128, ptr @cell, align 16
  %mok1208 = icmp eq i128 %m1208, 18446744073709551614
  %ok1208 = and i1 %rok1208, %mok1208
  call void @check(i1 %ok1208, ptr @rmw_udec_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1209 = call i128 @rmw_udec_wrap(ptr @cell, i128 0)
  %rok1209 = icmp eq i128 %r1209, -170141183460469231731687303715884105728
  %m1209 = load i128, ptr @cell, align 16
  %mok1209 = icmp eq i128 %m1209, 0
  %ok1209 = and i1 %rok1209, %mok1209
  call void @check(i1 %ok1209, ptr @rmw_udec_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1210 = call i128 @rmw_udec_wrap(ptr @cell, i128 1)
  %rok1210 = icmp eq i128 %r1210, -170141183460469231731687303715884105728
  %m1210 = load i128, ptr @cell, align 16
  %mok1210 = icmp eq i128 %m1210, 1
  %ok1210 = and i1 %rok1210, %mok1210
  call void @check(i1 %ok1210, ptr @rmw_udec_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1211 = call i128 @rmw_udec_wrap(ptr @cell, i128 -1)
  %rok1211 = icmp eq i128 %r1211, -170141183460469231731687303715884105728
  %m1211 = load i128, ptr @cell, align 16
  %mok1211 = icmp eq i128 %m1211, 170141183460469231731687303715884105727
  %ok1211 = and i1 %rok1211, %mok1211
  call void @check(i1 %ok1211, ptr @rmw_udec_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1212 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551616)
  %rok1212 = icmp eq i128 %r1212, -170141183460469231731687303715884105728
  %m1212 = load i128, ptr @cell, align 16
  %mok1212 = icmp eq i128 %m1212, 18446744073709551616
  %ok1212 = and i1 %rok1212, %mok1212
  call void @check(i1 %ok1212, ptr @rmw_udec_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1213 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551615)
  %rok1213 = icmp eq i128 %r1213, -170141183460469231731687303715884105728
  %m1213 = load i128, ptr @cell, align 16
  %mok1213 = icmp eq i128 %m1213, 18446744073709551615
  %ok1213 = and i1 %rok1213, %mok1213
  call void @check(i1 %ok1213, ptr @rmw_udec_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1214 = call i128 @rmw_udec_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1214 = icmp eq i128 %r1214, -170141183460469231731687303715884105728
  %m1214 = load i128, ptr @cell, align 16
  %mok1214 = icmp eq i128 %m1214, 170141183460469231731687303715884105727
  %ok1214 = and i1 %rok1214, %mok1214
  call void @check(i1 %ok1214, ptr @rmw_udec_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1215 = call i128 @rmw_udec_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1215 = icmp eq i128 %r1215, -170141183460469231731687303715884105728
  %m1215 = load i128, ptr @cell, align 16
  %mok1215 = icmp eq i128 %m1215, 170141183460469231731687303715884105727
  %ok1215 = and i1 %rok1215, %mok1215
  call void @check(i1 %ok1215, ptr @rmw_udec_wrap_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1216 = call i128 @rmw_udec_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1216 = icmp eq i128 %r1216, -170141183460469231731687303715884105728
  %m1216 = load i128, ptr @cell, align 16
  %mok1216 = icmp eq i128 %m1216, 1512366075204170947332355369683137040
  %ok1216 = and i1 %rok1216, %mok1216
  call void @check(i1 %ok1216, ptr @rmw_udec_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1217 = call i128 @rmw_udec_wrap(ptr @cell, i128 0)
  %rok1217 = icmp eq i128 %r1217, 170141183460469231731687303715884105727
  %m1217 = load i128, ptr @cell, align 16
  %mok1217 = icmp eq i128 %m1217, 0
  %ok1217 = and i1 %rok1217, %mok1217
  call void @check(i1 %ok1217, ptr @rmw_udec_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1218 = call i128 @rmw_udec_wrap(ptr @cell, i128 1)
  %rok1218 = icmp eq i128 %r1218, 170141183460469231731687303715884105727
  %m1218 = load i128, ptr @cell, align 16
  %mok1218 = icmp eq i128 %m1218, 1
  %ok1218 = and i1 %rok1218, %mok1218
  call void @check(i1 %ok1218, ptr @rmw_udec_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1219 = call i128 @rmw_udec_wrap(ptr @cell, i128 -1)
  %rok1219 = icmp eq i128 %r1219, 170141183460469231731687303715884105727
  %m1219 = load i128, ptr @cell, align 16
  %mok1219 = icmp eq i128 %m1219, 170141183460469231731687303715884105726
  %ok1219 = and i1 %rok1219, %mok1219
  call void @check(i1 %ok1219, ptr @rmw_udec_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1220 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551616)
  %rok1220 = icmp eq i128 %r1220, 170141183460469231731687303715884105727
  %m1220 = load i128, ptr @cell, align 16
  %mok1220 = icmp eq i128 %m1220, 18446744073709551616
  %ok1220 = and i1 %rok1220, %mok1220
  call void @check(i1 %ok1220, ptr @rmw_udec_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1221 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551615)
  %rok1221 = icmp eq i128 %r1221, 170141183460469231731687303715884105727
  %m1221 = load i128, ptr @cell, align 16
  %mok1221 = icmp eq i128 %m1221, 18446744073709551615
  %ok1221 = and i1 %rok1221, %mok1221
  call void @check(i1 %ok1221, ptr @rmw_udec_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1222 = call i128 @rmw_udec_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1222 = icmp eq i128 %r1222, 170141183460469231731687303715884105727
  %m1222 = load i128, ptr @cell, align 16
  %mok1222 = icmp eq i128 %m1222, 170141183460469231731687303715884105726
  %ok1222 = and i1 %rok1222, %mok1222
  call void @check(i1 %ok1222, ptr @rmw_udec_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1223 = call i128 @rmw_udec_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1223 = icmp eq i128 %r1223, 170141183460469231731687303715884105727
  %m1223 = load i128, ptr @cell, align 16
  %mok1223 = icmp eq i128 %m1223, 170141183460469231731687303715884105726
  %ok1223 = and i1 %rok1223, %mok1223
  call void @check(i1 %ok1223, ptr @rmw_udec_wrap_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1224 = call i128 @rmw_udec_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1224 = icmp eq i128 %r1224, 170141183460469231731687303715884105727
  %m1224 = load i128, ptr @cell, align 16
  %mok1224 = icmp eq i128 %m1224, 1512366075204170947332355369683137040
  %ok1224 = and i1 %rok1224, %mok1224
  call void @check(i1 %ok1224, ptr @rmw_udec_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1225 = call i128 @rmw_udec_wrap(ptr @cell, i128 0)
  %rok1225 = icmp eq i128 %r1225, 1512366075204170947332355369683137040
  %m1225 = load i128, ptr @cell, align 16
  %mok1225 = icmp eq i128 %m1225, 0
  %ok1225 = and i1 %rok1225, %mok1225
  call void @check(i1 %ok1225, ptr @rmw_udec_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1226 = call i128 @rmw_udec_wrap(ptr @cell, i128 1)
  %rok1226 = icmp eq i128 %r1226, 1512366075204170947332355369683137040
  %m1226 = load i128, ptr @cell, align 16
  %mok1226 = icmp eq i128 %m1226, 1
  %ok1226 = and i1 %rok1226, %mok1226
  call void @check(i1 %ok1226, ptr @rmw_udec_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1227 = call i128 @rmw_udec_wrap(ptr @cell, i128 -1)
  %rok1227 = icmp eq i128 %r1227, 1512366075204170947332355369683137040
  %m1227 = load i128, ptr @cell, align 16
  %mok1227 = icmp eq i128 %m1227, 1512366075204170947332355369683137039
  %ok1227 = and i1 %rok1227, %mok1227
  call void @check(i1 %ok1227, ptr @rmw_udec_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1228 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551616)
  %rok1228 = icmp eq i128 %r1228, 1512366075204170947332355369683137040
  %m1228 = load i128, ptr @cell, align 16
  %mok1228 = icmp eq i128 %m1228, 18446744073709551616
  %ok1228 = and i1 %rok1228, %mok1228
  call void @check(i1 %ok1228, ptr @rmw_udec_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1229 = call i128 @rmw_udec_wrap(ptr @cell, i128 18446744073709551615)
  %rok1229 = icmp eq i128 %r1229, 1512366075204170947332355369683137040
  %m1229 = load i128, ptr @cell, align 16
  %mok1229 = icmp eq i128 %m1229, 18446744073709551615
  %ok1229 = and i1 %rok1229, %mok1229
  call void @check(i1 %ok1229, ptr @rmw_udec_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1230 = call i128 @rmw_udec_wrap(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1230 = icmp eq i128 %r1230, 1512366075204170947332355369683137040
  %m1230 = load i128, ptr @cell, align 16
  %mok1230 = icmp eq i128 %m1230, 1512366075204170947332355369683137039
  %ok1230 = and i1 %rok1230, %mok1230
  call void @check(i1 %ok1230, ptr @rmw_udec_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1231 = call i128 @rmw_udec_wrap(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1231 = icmp eq i128 %r1231, 1512366075204170947332355369683137040
  %m1231 = load i128, ptr @cell, align 16
  %mok1231 = icmp eq i128 %m1231, 1512366075204170947332355369683137039
  %ok1231 = and i1 %rok1231, %mok1231
  call void @check(i1 %ok1231, ptr @rmw_udec_wrap_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1232 = call i128 @rmw_udec_wrap(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1232 = icmp eq i128 %r1232, 1512366075204170947332355369683137040
  %m1232 = load i128, ptr @cell, align 16
  %mok1232 = icmp eq i128 %m1232, 1512366075204170947332355369683137039
  %ok1232 = and i1 %rok1232, %mok1232
  call void @check(i1 %ok1232, ptr @rmw_udec_wrap_name)
  store i128 0, ptr @cell, align 16
  %r1233 = call i128 @rmw_usub_cond(ptr @cell, i128 0)
  %rok1233 = icmp eq i128 %r1233, 0
  %m1233 = load i128, ptr @cell, align 16
  %mok1233 = icmp eq i128 %m1233, 0
  %ok1233 = and i1 %rok1233, %mok1233
  call void @check(i1 %ok1233, ptr @rmw_usub_cond_name)
  store i128 0, ptr @cell, align 16
  %r1234 = call i128 @rmw_usub_cond(ptr @cell, i128 1)
  %rok1234 = icmp eq i128 %r1234, 0
  %m1234 = load i128, ptr @cell, align 16
  %mok1234 = icmp eq i128 %m1234, 0
  %ok1234 = and i1 %rok1234, %mok1234
  call void @check(i1 %ok1234, ptr @rmw_usub_cond_name)
  store i128 0, ptr @cell, align 16
  %r1235 = call i128 @rmw_usub_cond(ptr @cell, i128 -1)
  %rok1235 = icmp eq i128 %r1235, 0
  %m1235 = load i128, ptr @cell, align 16
  %mok1235 = icmp eq i128 %m1235, 0
  %ok1235 = and i1 %rok1235, %mok1235
  call void @check(i1 %ok1235, ptr @rmw_usub_cond_name)
  store i128 0, ptr @cell, align 16
  %r1236 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551616)
  %rok1236 = icmp eq i128 %r1236, 0
  %m1236 = load i128, ptr @cell, align 16
  %mok1236 = icmp eq i128 %m1236, 0
  %ok1236 = and i1 %rok1236, %mok1236
  call void @check(i1 %ok1236, ptr @rmw_usub_cond_name)
  store i128 0, ptr @cell, align 16
  %r1237 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551615)
  %rok1237 = icmp eq i128 %r1237, 0
  %m1237 = load i128, ptr @cell, align 16
  %mok1237 = icmp eq i128 %m1237, 0
  %ok1237 = and i1 %rok1237, %mok1237
  call void @check(i1 %ok1237, ptr @rmw_usub_cond_name)
  store i128 0, ptr @cell, align 16
  %r1238 = call i128 @rmw_usub_cond(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1238 = icmp eq i128 %r1238, 0
  %m1238 = load i128, ptr @cell, align 16
  %mok1238 = icmp eq i128 %m1238, 0
  %ok1238 = and i1 %rok1238, %mok1238
  call void @check(i1 %ok1238, ptr @rmw_usub_cond_name)
  store i128 0, ptr @cell, align 16
  %r1239 = call i128 @rmw_usub_cond(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1239 = icmp eq i128 %r1239, 0
  %m1239 = load i128, ptr @cell, align 16
  %mok1239 = icmp eq i128 %m1239, 0
  %ok1239 = and i1 %rok1239, %mok1239
  call void @check(i1 %ok1239, ptr @rmw_usub_cond_name)
  store i128 0, ptr @cell, align 16
  %r1240 = call i128 @rmw_usub_cond(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1240 = icmp eq i128 %r1240, 0
  %m1240 = load i128, ptr @cell, align 16
  %mok1240 = icmp eq i128 %m1240, 0
  %ok1240 = and i1 %rok1240, %mok1240
  call void @check(i1 %ok1240, ptr @rmw_usub_cond_name)
  store i128 1, ptr @cell, align 16
  %r1241 = call i128 @rmw_usub_cond(ptr @cell, i128 0)
  %rok1241 = icmp eq i128 %r1241, 1
  %m1241 = load i128, ptr @cell, align 16
  %mok1241 = icmp eq i128 %m1241, 1
  %ok1241 = and i1 %rok1241, %mok1241
  call void @check(i1 %ok1241, ptr @rmw_usub_cond_name)
  store i128 1, ptr @cell, align 16
  %r1242 = call i128 @rmw_usub_cond(ptr @cell, i128 1)
  %rok1242 = icmp eq i128 %r1242, 1
  %m1242 = load i128, ptr @cell, align 16
  %mok1242 = icmp eq i128 %m1242, 0
  %ok1242 = and i1 %rok1242, %mok1242
  call void @check(i1 %ok1242, ptr @rmw_usub_cond_name)
  store i128 1, ptr @cell, align 16
  %r1243 = call i128 @rmw_usub_cond(ptr @cell, i128 -1)
  %rok1243 = icmp eq i128 %r1243, 1
  %m1243 = load i128, ptr @cell, align 16
  %mok1243 = icmp eq i128 %m1243, 1
  %ok1243 = and i1 %rok1243, %mok1243
  call void @check(i1 %ok1243, ptr @rmw_usub_cond_name)
  store i128 1, ptr @cell, align 16
  %r1244 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551616)
  %rok1244 = icmp eq i128 %r1244, 1
  %m1244 = load i128, ptr @cell, align 16
  %mok1244 = icmp eq i128 %m1244, 1
  %ok1244 = and i1 %rok1244, %mok1244
  call void @check(i1 %ok1244, ptr @rmw_usub_cond_name)
  store i128 1, ptr @cell, align 16
  %r1245 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551615)
  %rok1245 = icmp eq i128 %r1245, 1
  %m1245 = load i128, ptr @cell, align 16
  %mok1245 = icmp eq i128 %m1245, 1
  %ok1245 = and i1 %rok1245, %mok1245
  call void @check(i1 %ok1245, ptr @rmw_usub_cond_name)
  store i128 1, ptr @cell, align 16
  %r1246 = call i128 @rmw_usub_cond(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1246 = icmp eq i128 %r1246, 1
  %m1246 = load i128, ptr @cell, align 16
  %mok1246 = icmp eq i128 %m1246, 1
  %ok1246 = and i1 %rok1246, %mok1246
  call void @check(i1 %ok1246, ptr @rmw_usub_cond_name)
  store i128 1, ptr @cell, align 16
  %r1247 = call i128 @rmw_usub_cond(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1247 = icmp eq i128 %r1247, 1
  %m1247 = load i128, ptr @cell, align 16
  %mok1247 = icmp eq i128 %m1247, 1
  %ok1247 = and i1 %rok1247, %mok1247
  call void @check(i1 %ok1247, ptr @rmw_usub_cond_name)
  store i128 1, ptr @cell, align 16
  %r1248 = call i128 @rmw_usub_cond(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1248 = icmp eq i128 %r1248, 1
  %m1248 = load i128, ptr @cell, align 16
  %mok1248 = icmp eq i128 %m1248, 1
  %ok1248 = and i1 %rok1248, %mok1248
  call void @check(i1 %ok1248, ptr @rmw_usub_cond_name)
  store i128 -1, ptr @cell, align 16
  %r1249 = call i128 @rmw_usub_cond(ptr @cell, i128 0)
  %rok1249 = icmp eq i128 %r1249, -1
  %m1249 = load i128, ptr @cell, align 16
  %mok1249 = icmp eq i128 %m1249, -1
  %ok1249 = and i1 %rok1249, %mok1249
  call void @check(i1 %ok1249, ptr @rmw_usub_cond_name)
  store i128 -1, ptr @cell, align 16
  %r1250 = call i128 @rmw_usub_cond(ptr @cell, i128 1)
  %rok1250 = icmp eq i128 %r1250, -1
  %m1250 = load i128, ptr @cell, align 16
  %mok1250 = icmp eq i128 %m1250, -2
  %ok1250 = and i1 %rok1250, %mok1250
  call void @check(i1 %ok1250, ptr @rmw_usub_cond_name)
  store i128 -1, ptr @cell, align 16
  %r1251 = call i128 @rmw_usub_cond(ptr @cell, i128 -1)
  %rok1251 = icmp eq i128 %r1251, -1
  %m1251 = load i128, ptr @cell, align 16
  %mok1251 = icmp eq i128 %m1251, 0
  %ok1251 = and i1 %rok1251, %mok1251
  call void @check(i1 %ok1251, ptr @rmw_usub_cond_name)
  store i128 -1, ptr @cell, align 16
  %r1252 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551616)
  %rok1252 = icmp eq i128 %r1252, -1
  %m1252 = load i128, ptr @cell, align 16
  %mok1252 = icmp eq i128 %m1252, -18446744073709551617
  %ok1252 = and i1 %rok1252, %mok1252
  call void @check(i1 %ok1252, ptr @rmw_usub_cond_name)
  store i128 -1, ptr @cell, align 16
  %r1253 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551615)
  %rok1253 = icmp eq i128 %r1253, -1
  %m1253 = load i128, ptr @cell, align 16
  %mok1253 = icmp eq i128 %m1253, -18446744073709551616
  %ok1253 = and i1 %rok1253, %mok1253
  call void @check(i1 %ok1253, ptr @rmw_usub_cond_name)
  store i128 -1, ptr @cell, align 16
  %r1254 = call i128 @rmw_usub_cond(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1254 = icmp eq i128 %r1254, -1
  %m1254 = load i128, ptr @cell, align 16
  %mok1254 = icmp eq i128 %m1254, 170141183460469231731687303715884105727
  %ok1254 = and i1 %rok1254, %mok1254
  call void @check(i1 %ok1254, ptr @rmw_usub_cond_name)
  store i128 -1, ptr @cell, align 16
  %r1255 = call i128 @rmw_usub_cond(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1255 = icmp eq i128 %r1255, -1
  %m1255 = load i128, ptr @cell, align 16
  %mok1255 = icmp eq i128 %m1255, -170141183460469231731687303715884105728
  %ok1255 = and i1 %rok1255, %mok1255
  call void @check(i1 %ok1255, ptr @rmw_usub_cond_name)
  store i128 -1, ptr @cell, align 16
  %r1256 = call i128 @rmw_usub_cond(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1256 = icmp eq i128 %r1256, -1
  %m1256 = load i128, ptr @cell, align 16
  %mok1256 = icmp eq i128 %m1256, -1512366075204170947332355369683137041
  %ok1256 = and i1 %rok1256, %mok1256
  call void @check(i1 %ok1256, ptr @rmw_usub_cond_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1257 = call i128 @rmw_usub_cond(ptr @cell, i128 0)
  %rok1257 = icmp eq i128 %r1257, 18446744073709551616
  %m1257 = load i128, ptr @cell, align 16
  %mok1257 = icmp eq i128 %m1257, 18446744073709551616
  %ok1257 = and i1 %rok1257, %mok1257
  call void @check(i1 %ok1257, ptr @rmw_usub_cond_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1258 = call i128 @rmw_usub_cond(ptr @cell, i128 1)
  %rok1258 = icmp eq i128 %r1258, 18446744073709551616
  %m1258 = load i128, ptr @cell, align 16
  %mok1258 = icmp eq i128 %m1258, 18446744073709551615
  %ok1258 = and i1 %rok1258, %mok1258
  call void @check(i1 %ok1258, ptr @rmw_usub_cond_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1259 = call i128 @rmw_usub_cond(ptr @cell, i128 -1)
  %rok1259 = icmp eq i128 %r1259, 18446744073709551616
  %m1259 = load i128, ptr @cell, align 16
  %mok1259 = icmp eq i128 %m1259, 18446744073709551616
  %ok1259 = and i1 %rok1259, %mok1259
  call void @check(i1 %ok1259, ptr @rmw_usub_cond_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1260 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551616)
  %rok1260 = icmp eq i128 %r1260, 18446744073709551616
  %m1260 = load i128, ptr @cell, align 16
  %mok1260 = icmp eq i128 %m1260, 0
  %ok1260 = and i1 %rok1260, %mok1260
  call void @check(i1 %ok1260, ptr @rmw_usub_cond_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1261 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551615)
  %rok1261 = icmp eq i128 %r1261, 18446744073709551616
  %m1261 = load i128, ptr @cell, align 16
  %mok1261 = icmp eq i128 %m1261, 1
  %ok1261 = and i1 %rok1261, %mok1261
  call void @check(i1 %ok1261, ptr @rmw_usub_cond_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1262 = call i128 @rmw_usub_cond(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1262 = icmp eq i128 %r1262, 18446744073709551616
  %m1262 = load i128, ptr @cell, align 16
  %mok1262 = icmp eq i128 %m1262, 18446744073709551616
  %ok1262 = and i1 %rok1262, %mok1262
  call void @check(i1 %ok1262, ptr @rmw_usub_cond_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1263 = call i128 @rmw_usub_cond(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1263 = icmp eq i128 %r1263, 18446744073709551616
  %m1263 = load i128, ptr @cell, align 16
  %mok1263 = icmp eq i128 %m1263, 18446744073709551616
  %ok1263 = and i1 %rok1263, %mok1263
  call void @check(i1 %ok1263, ptr @rmw_usub_cond_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1264 = call i128 @rmw_usub_cond(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1264 = icmp eq i128 %r1264, 18446744073709551616
  %m1264 = load i128, ptr @cell, align 16
  %mok1264 = icmp eq i128 %m1264, 18446744073709551616
  %ok1264 = and i1 %rok1264, %mok1264
  call void @check(i1 %ok1264, ptr @rmw_usub_cond_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1265 = call i128 @rmw_usub_cond(ptr @cell, i128 0)
  %rok1265 = icmp eq i128 %r1265, 18446744073709551615
  %m1265 = load i128, ptr @cell, align 16
  %mok1265 = icmp eq i128 %m1265, 18446744073709551615
  %ok1265 = and i1 %rok1265, %mok1265
  call void @check(i1 %ok1265, ptr @rmw_usub_cond_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1266 = call i128 @rmw_usub_cond(ptr @cell, i128 1)
  %rok1266 = icmp eq i128 %r1266, 18446744073709551615
  %m1266 = load i128, ptr @cell, align 16
  %mok1266 = icmp eq i128 %m1266, 18446744073709551614
  %ok1266 = and i1 %rok1266, %mok1266
  call void @check(i1 %ok1266, ptr @rmw_usub_cond_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1267 = call i128 @rmw_usub_cond(ptr @cell, i128 -1)
  %rok1267 = icmp eq i128 %r1267, 18446744073709551615
  %m1267 = load i128, ptr @cell, align 16
  %mok1267 = icmp eq i128 %m1267, 18446744073709551615
  %ok1267 = and i1 %rok1267, %mok1267
  call void @check(i1 %ok1267, ptr @rmw_usub_cond_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1268 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551616)
  %rok1268 = icmp eq i128 %r1268, 18446744073709551615
  %m1268 = load i128, ptr @cell, align 16
  %mok1268 = icmp eq i128 %m1268, 18446744073709551615
  %ok1268 = and i1 %rok1268, %mok1268
  call void @check(i1 %ok1268, ptr @rmw_usub_cond_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1269 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551615)
  %rok1269 = icmp eq i128 %r1269, 18446744073709551615
  %m1269 = load i128, ptr @cell, align 16
  %mok1269 = icmp eq i128 %m1269, 0
  %ok1269 = and i1 %rok1269, %mok1269
  call void @check(i1 %ok1269, ptr @rmw_usub_cond_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1270 = call i128 @rmw_usub_cond(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1270 = icmp eq i128 %r1270, 18446744073709551615
  %m1270 = load i128, ptr @cell, align 16
  %mok1270 = icmp eq i128 %m1270, 18446744073709551615
  %ok1270 = and i1 %rok1270, %mok1270
  call void @check(i1 %ok1270, ptr @rmw_usub_cond_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1271 = call i128 @rmw_usub_cond(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1271 = icmp eq i128 %r1271, 18446744073709551615
  %m1271 = load i128, ptr @cell, align 16
  %mok1271 = icmp eq i128 %m1271, 18446744073709551615
  %ok1271 = and i1 %rok1271, %mok1271
  call void @check(i1 %ok1271, ptr @rmw_usub_cond_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1272 = call i128 @rmw_usub_cond(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1272 = icmp eq i128 %r1272, 18446744073709551615
  %m1272 = load i128, ptr @cell, align 16
  %mok1272 = icmp eq i128 %m1272, 18446744073709551615
  %ok1272 = and i1 %rok1272, %mok1272
  call void @check(i1 %ok1272, ptr @rmw_usub_cond_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1273 = call i128 @rmw_usub_cond(ptr @cell, i128 0)
  %rok1273 = icmp eq i128 %r1273, -170141183460469231731687303715884105728
  %m1273 = load i128, ptr @cell, align 16
  %mok1273 = icmp eq i128 %m1273, -170141183460469231731687303715884105728
  %ok1273 = and i1 %rok1273, %mok1273
  call void @check(i1 %ok1273, ptr @rmw_usub_cond_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1274 = call i128 @rmw_usub_cond(ptr @cell, i128 1)
  %rok1274 = icmp eq i128 %r1274, -170141183460469231731687303715884105728
  %m1274 = load i128, ptr @cell, align 16
  %mok1274 = icmp eq i128 %m1274, 170141183460469231731687303715884105727
  %ok1274 = and i1 %rok1274, %mok1274
  call void @check(i1 %ok1274, ptr @rmw_usub_cond_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1275 = call i128 @rmw_usub_cond(ptr @cell, i128 -1)
  %rok1275 = icmp eq i128 %r1275, -170141183460469231731687303715884105728
  %m1275 = load i128, ptr @cell, align 16
  %mok1275 = icmp eq i128 %m1275, -170141183460469231731687303715884105728
  %ok1275 = and i1 %rok1275, %mok1275
  call void @check(i1 %ok1275, ptr @rmw_usub_cond_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1276 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551616)
  %rok1276 = icmp eq i128 %r1276, -170141183460469231731687303715884105728
  %m1276 = load i128, ptr @cell, align 16
  %mok1276 = icmp eq i128 %m1276, 170141183460469231713240559642174554112
  %ok1276 = and i1 %rok1276, %mok1276
  call void @check(i1 %ok1276, ptr @rmw_usub_cond_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1277 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551615)
  %rok1277 = icmp eq i128 %r1277, -170141183460469231731687303715884105728
  %m1277 = load i128, ptr @cell, align 16
  %mok1277 = icmp eq i128 %m1277, 170141183460469231713240559642174554113
  %ok1277 = and i1 %rok1277, %mok1277
  call void @check(i1 %ok1277, ptr @rmw_usub_cond_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1278 = call i128 @rmw_usub_cond(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1278 = icmp eq i128 %r1278, -170141183460469231731687303715884105728
  %m1278 = load i128, ptr @cell, align 16
  %mok1278 = icmp eq i128 %m1278, 0
  %ok1278 = and i1 %rok1278, %mok1278
  call void @check(i1 %ok1278, ptr @rmw_usub_cond_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1279 = call i128 @rmw_usub_cond(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1279 = icmp eq i128 %r1279, -170141183460469231731687303715884105728
  %m1279 = load i128, ptr @cell, align 16
  %mok1279 = icmp eq i128 %m1279, 1
  %ok1279 = and i1 %rok1279, %mok1279
  call void @check(i1 %ok1279, ptr @rmw_usub_cond_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1280 = call i128 @rmw_usub_cond(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1280 = icmp eq i128 %r1280, -170141183460469231731687303715884105728
  %m1280 = load i128, ptr @cell, align 16
  %mok1280 = icmp eq i128 %m1280, 168628817385265060784354948346200968688
  %ok1280 = and i1 %rok1280, %mok1280
  call void @check(i1 %ok1280, ptr @rmw_usub_cond_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1281 = call i128 @rmw_usub_cond(ptr @cell, i128 0)
  %rok1281 = icmp eq i128 %r1281, 170141183460469231731687303715884105727
  %m1281 = load i128, ptr @cell, align 16
  %mok1281 = icmp eq i128 %m1281, 170141183460469231731687303715884105727
  %ok1281 = and i1 %rok1281, %mok1281
  call void @check(i1 %ok1281, ptr @rmw_usub_cond_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1282 = call i128 @rmw_usub_cond(ptr @cell, i128 1)
  %rok1282 = icmp eq i128 %r1282, 170141183460469231731687303715884105727
  %m1282 = load i128, ptr @cell, align 16
  %mok1282 = icmp eq i128 %m1282, 170141183460469231731687303715884105726
  %ok1282 = and i1 %rok1282, %mok1282
  call void @check(i1 %ok1282, ptr @rmw_usub_cond_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1283 = call i128 @rmw_usub_cond(ptr @cell, i128 -1)
  %rok1283 = icmp eq i128 %r1283, 170141183460469231731687303715884105727
  %m1283 = load i128, ptr @cell, align 16
  %mok1283 = icmp eq i128 %m1283, 170141183460469231731687303715884105727
  %ok1283 = and i1 %rok1283, %mok1283
  call void @check(i1 %ok1283, ptr @rmw_usub_cond_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1284 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551616)
  %rok1284 = icmp eq i128 %r1284, 170141183460469231731687303715884105727
  %m1284 = load i128, ptr @cell, align 16
  %mok1284 = icmp eq i128 %m1284, 170141183460469231713240559642174554111
  %ok1284 = and i1 %rok1284, %mok1284
  call void @check(i1 %ok1284, ptr @rmw_usub_cond_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1285 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551615)
  %rok1285 = icmp eq i128 %r1285, 170141183460469231731687303715884105727
  %m1285 = load i128, ptr @cell, align 16
  %mok1285 = icmp eq i128 %m1285, 170141183460469231713240559642174554112
  %ok1285 = and i1 %rok1285, %mok1285
  call void @check(i1 %ok1285, ptr @rmw_usub_cond_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1286 = call i128 @rmw_usub_cond(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1286 = icmp eq i128 %r1286, 170141183460469231731687303715884105727
  %m1286 = load i128, ptr @cell, align 16
  %mok1286 = icmp eq i128 %m1286, 170141183460469231731687303715884105727
  %ok1286 = and i1 %rok1286, %mok1286
  call void @check(i1 %ok1286, ptr @rmw_usub_cond_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1287 = call i128 @rmw_usub_cond(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1287 = icmp eq i128 %r1287, 170141183460469231731687303715884105727
  %m1287 = load i128, ptr @cell, align 16
  %mok1287 = icmp eq i128 %m1287, 0
  %ok1287 = and i1 %rok1287, %mok1287
  call void @check(i1 %ok1287, ptr @rmw_usub_cond_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1288 = call i128 @rmw_usub_cond(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1288 = icmp eq i128 %r1288, 170141183460469231731687303715884105727
  %m1288 = load i128, ptr @cell, align 16
  %mok1288 = icmp eq i128 %m1288, 168628817385265060784354948346200968687
  %ok1288 = and i1 %rok1288, %mok1288
  call void @check(i1 %ok1288, ptr @rmw_usub_cond_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1289 = call i128 @rmw_usub_cond(ptr @cell, i128 0)
  %rok1289 = icmp eq i128 %r1289, 1512366075204170947332355369683137040
  %m1289 = load i128, ptr @cell, align 16
  %mok1289 = icmp eq i128 %m1289, 1512366075204170947332355369683137040
  %ok1289 = and i1 %rok1289, %mok1289
  call void @check(i1 %ok1289, ptr @rmw_usub_cond_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1290 = call i128 @rmw_usub_cond(ptr @cell, i128 1)
  %rok1290 = icmp eq i128 %r1290, 1512366075204170947332355369683137040
  %m1290 = load i128, ptr @cell, align 16
  %mok1290 = icmp eq i128 %m1290, 1512366075204170947332355369683137039
  %ok1290 = and i1 %rok1290, %mok1290
  call void @check(i1 %ok1290, ptr @rmw_usub_cond_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1291 = call i128 @rmw_usub_cond(ptr @cell, i128 -1)
  %rok1291 = icmp eq i128 %r1291, 1512366075204170947332355369683137040
  %m1291 = load i128, ptr @cell, align 16
  %mok1291 = icmp eq i128 %m1291, 1512366075204170947332355369683137040
  %ok1291 = and i1 %rok1291, %mok1291
  call void @check(i1 %ok1291, ptr @rmw_usub_cond_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1292 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551616)
  %rok1292 = icmp eq i128 %r1292, 1512366075204170947332355369683137040
  %m1292 = load i128, ptr @cell, align 16
  %mok1292 = icmp eq i128 %m1292, 1512366075204170928885611295973585424
  %ok1292 = and i1 %rok1292, %mok1292
  call void @check(i1 %ok1292, ptr @rmw_usub_cond_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1293 = call i128 @rmw_usub_cond(ptr @cell, i128 18446744073709551615)
  %rok1293 = icmp eq i128 %r1293, 1512366075204170947332355369683137040
  %m1293 = load i128, ptr @cell, align 16
  %mok1293 = icmp eq i128 %m1293, 1512366075204170928885611295973585425
  %ok1293 = and i1 %rok1293, %mok1293
  call void @check(i1 %ok1293, ptr @rmw_usub_cond_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1294 = call i128 @rmw_usub_cond(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1294 = icmp eq i128 %r1294, 1512366075204170947332355369683137040
  %m1294 = load i128, ptr @cell, align 16
  %mok1294 = icmp eq i128 %m1294, 1512366075204170947332355369683137040
  %ok1294 = and i1 %rok1294, %mok1294
  call void @check(i1 %ok1294, ptr @rmw_usub_cond_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1295 = call i128 @rmw_usub_cond(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1295 = icmp eq i128 %r1295, 1512366075204170947332355369683137040
  %m1295 = load i128, ptr @cell, align 16
  %mok1295 = icmp eq i128 %m1295, 1512366075204170947332355369683137040
  %ok1295 = and i1 %rok1295, %mok1295
  call void @check(i1 %ok1295, ptr @rmw_usub_cond_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1296 = call i128 @rmw_usub_cond(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1296 = icmp eq i128 %r1296, 1512366075204170947332355369683137040
  %m1296 = load i128, ptr @cell, align 16
  %mok1296 = icmp eq i128 %m1296, 0
  %ok1296 = and i1 %rok1296, %mok1296
  call void @check(i1 %ok1296, ptr @rmw_usub_cond_name)
  store i128 0, ptr @cell, align 16
  %r1297 = call i128 @rmw_usub_sat(ptr @cell, i128 0)
  %rok1297 = icmp eq i128 %r1297, 0
  %m1297 = load i128, ptr @cell, align 16
  %mok1297 = icmp eq i128 %m1297, 0
  %ok1297 = and i1 %rok1297, %mok1297
  call void @check(i1 %ok1297, ptr @rmw_usub_sat_name)
  store i128 0, ptr @cell, align 16
  %r1298 = call i128 @rmw_usub_sat(ptr @cell, i128 1)
  %rok1298 = icmp eq i128 %r1298, 0
  %m1298 = load i128, ptr @cell, align 16
  %mok1298 = icmp eq i128 %m1298, 0
  %ok1298 = and i1 %rok1298, %mok1298
  call void @check(i1 %ok1298, ptr @rmw_usub_sat_name)
  store i128 0, ptr @cell, align 16
  %r1299 = call i128 @rmw_usub_sat(ptr @cell, i128 -1)
  %rok1299 = icmp eq i128 %r1299, 0
  %m1299 = load i128, ptr @cell, align 16
  %mok1299 = icmp eq i128 %m1299, 0
  %ok1299 = and i1 %rok1299, %mok1299
  call void @check(i1 %ok1299, ptr @rmw_usub_sat_name)
  store i128 0, ptr @cell, align 16
  %r1300 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551616)
  %rok1300 = icmp eq i128 %r1300, 0
  %m1300 = load i128, ptr @cell, align 16
  %mok1300 = icmp eq i128 %m1300, 0
  %ok1300 = and i1 %rok1300, %mok1300
  call void @check(i1 %ok1300, ptr @rmw_usub_sat_name)
  store i128 0, ptr @cell, align 16
  %r1301 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551615)
  %rok1301 = icmp eq i128 %r1301, 0
  %m1301 = load i128, ptr @cell, align 16
  %mok1301 = icmp eq i128 %m1301, 0
  %ok1301 = and i1 %rok1301, %mok1301
  call void @check(i1 %ok1301, ptr @rmw_usub_sat_name)
  store i128 0, ptr @cell, align 16
  %r1302 = call i128 @rmw_usub_sat(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1302 = icmp eq i128 %r1302, 0
  %m1302 = load i128, ptr @cell, align 16
  %mok1302 = icmp eq i128 %m1302, 0
  %ok1302 = and i1 %rok1302, %mok1302
  call void @check(i1 %ok1302, ptr @rmw_usub_sat_name)
  store i128 0, ptr @cell, align 16
  %r1303 = call i128 @rmw_usub_sat(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1303 = icmp eq i128 %r1303, 0
  %m1303 = load i128, ptr @cell, align 16
  %mok1303 = icmp eq i128 %m1303, 0
  %ok1303 = and i1 %rok1303, %mok1303
  call void @check(i1 %ok1303, ptr @rmw_usub_sat_name)
  store i128 0, ptr @cell, align 16
  %r1304 = call i128 @rmw_usub_sat(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1304 = icmp eq i128 %r1304, 0
  %m1304 = load i128, ptr @cell, align 16
  %mok1304 = icmp eq i128 %m1304, 0
  %ok1304 = and i1 %rok1304, %mok1304
  call void @check(i1 %ok1304, ptr @rmw_usub_sat_name)
  store i128 1, ptr @cell, align 16
  %r1305 = call i128 @rmw_usub_sat(ptr @cell, i128 0)
  %rok1305 = icmp eq i128 %r1305, 1
  %m1305 = load i128, ptr @cell, align 16
  %mok1305 = icmp eq i128 %m1305, 1
  %ok1305 = and i1 %rok1305, %mok1305
  call void @check(i1 %ok1305, ptr @rmw_usub_sat_name)
  store i128 1, ptr @cell, align 16
  %r1306 = call i128 @rmw_usub_sat(ptr @cell, i128 1)
  %rok1306 = icmp eq i128 %r1306, 1
  %m1306 = load i128, ptr @cell, align 16
  %mok1306 = icmp eq i128 %m1306, 0
  %ok1306 = and i1 %rok1306, %mok1306
  call void @check(i1 %ok1306, ptr @rmw_usub_sat_name)
  store i128 1, ptr @cell, align 16
  %r1307 = call i128 @rmw_usub_sat(ptr @cell, i128 -1)
  %rok1307 = icmp eq i128 %r1307, 1
  %m1307 = load i128, ptr @cell, align 16
  %mok1307 = icmp eq i128 %m1307, 0
  %ok1307 = and i1 %rok1307, %mok1307
  call void @check(i1 %ok1307, ptr @rmw_usub_sat_name)
  store i128 1, ptr @cell, align 16
  %r1308 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551616)
  %rok1308 = icmp eq i128 %r1308, 1
  %m1308 = load i128, ptr @cell, align 16
  %mok1308 = icmp eq i128 %m1308, 0
  %ok1308 = and i1 %rok1308, %mok1308
  call void @check(i1 %ok1308, ptr @rmw_usub_sat_name)
  store i128 1, ptr @cell, align 16
  %r1309 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551615)
  %rok1309 = icmp eq i128 %r1309, 1
  %m1309 = load i128, ptr @cell, align 16
  %mok1309 = icmp eq i128 %m1309, 0
  %ok1309 = and i1 %rok1309, %mok1309
  call void @check(i1 %ok1309, ptr @rmw_usub_sat_name)
  store i128 1, ptr @cell, align 16
  %r1310 = call i128 @rmw_usub_sat(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1310 = icmp eq i128 %r1310, 1
  %m1310 = load i128, ptr @cell, align 16
  %mok1310 = icmp eq i128 %m1310, 0
  %ok1310 = and i1 %rok1310, %mok1310
  call void @check(i1 %ok1310, ptr @rmw_usub_sat_name)
  store i128 1, ptr @cell, align 16
  %r1311 = call i128 @rmw_usub_sat(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1311 = icmp eq i128 %r1311, 1
  %m1311 = load i128, ptr @cell, align 16
  %mok1311 = icmp eq i128 %m1311, 0
  %ok1311 = and i1 %rok1311, %mok1311
  call void @check(i1 %ok1311, ptr @rmw_usub_sat_name)
  store i128 1, ptr @cell, align 16
  %r1312 = call i128 @rmw_usub_sat(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1312 = icmp eq i128 %r1312, 1
  %m1312 = load i128, ptr @cell, align 16
  %mok1312 = icmp eq i128 %m1312, 0
  %ok1312 = and i1 %rok1312, %mok1312
  call void @check(i1 %ok1312, ptr @rmw_usub_sat_name)
  store i128 -1, ptr @cell, align 16
  %r1313 = call i128 @rmw_usub_sat(ptr @cell, i128 0)
  %rok1313 = icmp eq i128 %r1313, -1
  %m1313 = load i128, ptr @cell, align 16
  %mok1313 = icmp eq i128 %m1313, -1
  %ok1313 = and i1 %rok1313, %mok1313
  call void @check(i1 %ok1313, ptr @rmw_usub_sat_name)
  store i128 -1, ptr @cell, align 16
  %r1314 = call i128 @rmw_usub_sat(ptr @cell, i128 1)
  %rok1314 = icmp eq i128 %r1314, -1
  %m1314 = load i128, ptr @cell, align 16
  %mok1314 = icmp eq i128 %m1314, -2
  %ok1314 = and i1 %rok1314, %mok1314
  call void @check(i1 %ok1314, ptr @rmw_usub_sat_name)
  store i128 -1, ptr @cell, align 16
  %r1315 = call i128 @rmw_usub_sat(ptr @cell, i128 -1)
  %rok1315 = icmp eq i128 %r1315, -1
  %m1315 = load i128, ptr @cell, align 16
  %mok1315 = icmp eq i128 %m1315, 0
  %ok1315 = and i1 %rok1315, %mok1315
  call void @check(i1 %ok1315, ptr @rmw_usub_sat_name)
  store i128 -1, ptr @cell, align 16
  %r1316 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551616)
  %rok1316 = icmp eq i128 %r1316, -1
  %m1316 = load i128, ptr @cell, align 16
  %mok1316 = icmp eq i128 %m1316, -18446744073709551617
  %ok1316 = and i1 %rok1316, %mok1316
  call void @check(i1 %ok1316, ptr @rmw_usub_sat_name)
  store i128 -1, ptr @cell, align 16
  %r1317 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551615)
  %rok1317 = icmp eq i128 %r1317, -1
  %m1317 = load i128, ptr @cell, align 16
  %mok1317 = icmp eq i128 %m1317, -18446744073709551616
  %ok1317 = and i1 %rok1317, %mok1317
  call void @check(i1 %ok1317, ptr @rmw_usub_sat_name)
  store i128 -1, ptr @cell, align 16
  %r1318 = call i128 @rmw_usub_sat(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1318 = icmp eq i128 %r1318, -1
  %m1318 = load i128, ptr @cell, align 16
  %mok1318 = icmp eq i128 %m1318, 170141183460469231731687303715884105727
  %ok1318 = and i1 %rok1318, %mok1318
  call void @check(i1 %ok1318, ptr @rmw_usub_sat_name)
  store i128 -1, ptr @cell, align 16
  %r1319 = call i128 @rmw_usub_sat(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1319 = icmp eq i128 %r1319, -1
  %m1319 = load i128, ptr @cell, align 16
  %mok1319 = icmp eq i128 %m1319, -170141183460469231731687303715884105728
  %ok1319 = and i1 %rok1319, %mok1319
  call void @check(i1 %ok1319, ptr @rmw_usub_sat_name)
  store i128 -1, ptr @cell, align 16
  %r1320 = call i128 @rmw_usub_sat(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1320 = icmp eq i128 %r1320, -1
  %m1320 = load i128, ptr @cell, align 16
  %mok1320 = icmp eq i128 %m1320, -1512366075204170947332355369683137041
  %ok1320 = and i1 %rok1320, %mok1320
  call void @check(i1 %ok1320, ptr @rmw_usub_sat_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1321 = call i128 @rmw_usub_sat(ptr @cell, i128 0)
  %rok1321 = icmp eq i128 %r1321, 18446744073709551616
  %m1321 = load i128, ptr @cell, align 16
  %mok1321 = icmp eq i128 %m1321, 18446744073709551616
  %ok1321 = and i1 %rok1321, %mok1321
  call void @check(i1 %ok1321, ptr @rmw_usub_sat_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1322 = call i128 @rmw_usub_sat(ptr @cell, i128 1)
  %rok1322 = icmp eq i128 %r1322, 18446744073709551616
  %m1322 = load i128, ptr @cell, align 16
  %mok1322 = icmp eq i128 %m1322, 18446744073709551615
  %ok1322 = and i1 %rok1322, %mok1322
  call void @check(i1 %ok1322, ptr @rmw_usub_sat_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1323 = call i128 @rmw_usub_sat(ptr @cell, i128 -1)
  %rok1323 = icmp eq i128 %r1323, 18446744073709551616
  %m1323 = load i128, ptr @cell, align 16
  %mok1323 = icmp eq i128 %m1323, 0
  %ok1323 = and i1 %rok1323, %mok1323
  call void @check(i1 %ok1323, ptr @rmw_usub_sat_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1324 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551616)
  %rok1324 = icmp eq i128 %r1324, 18446744073709551616
  %m1324 = load i128, ptr @cell, align 16
  %mok1324 = icmp eq i128 %m1324, 0
  %ok1324 = and i1 %rok1324, %mok1324
  call void @check(i1 %ok1324, ptr @rmw_usub_sat_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1325 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551615)
  %rok1325 = icmp eq i128 %r1325, 18446744073709551616
  %m1325 = load i128, ptr @cell, align 16
  %mok1325 = icmp eq i128 %m1325, 1
  %ok1325 = and i1 %rok1325, %mok1325
  call void @check(i1 %ok1325, ptr @rmw_usub_sat_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1326 = call i128 @rmw_usub_sat(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1326 = icmp eq i128 %r1326, 18446744073709551616
  %m1326 = load i128, ptr @cell, align 16
  %mok1326 = icmp eq i128 %m1326, 0
  %ok1326 = and i1 %rok1326, %mok1326
  call void @check(i1 %ok1326, ptr @rmw_usub_sat_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1327 = call i128 @rmw_usub_sat(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1327 = icmp eq i128 %r1327, 18446744073709551616
  %m1327 = load i128, ptr @cell, align 16
  %mok1327 = icmp eq i128 %m1327, 0
  %ok1327 = and i1 %rok1327, %mok1327
  call void @check(i1 %ok1327, ptr @rmw_usub_sat_name)
  store i128 18446744073709551616, ptr @cell, align 16
  %r1328 = call i128 @rmw_usub_sat(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1328 = icmp eq i128 %r1328, 18446744073709551616
  %m1328 = load i128, ptr @cell, align 16
  %mok1328 = icmp eq i128 %m1328, 0
  %ok1328 = and i1 %rok1328, %mok1328
  call void @check(i1 %ok1328, ptr @rmw_usub_sat_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1329 = call i128 @rmw_usub_sat(ptr @cell, i128 0)
  %rok1329 = icmp eq i128 %r1329, 18446744073709551615
  %m1329 = load i128, ptr @cell, align 16
  %mok1329 = icmp eq i128 %m1329, 18446744073709551615
  %ok1329 = and i1 %rok1329, %mok1329
  call void @check(i1 %ok1329, ptr @rmw_usub_sat_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1330 = call i128 @rmw_usub_sat(ptr @cell, i128 1)
  %rok1330 = icmp eq i128 %r1330, 18446744073709551615
  %m1330 = load i128, ptr @cell, align 16
  %mok1330 = icmp eq i128 %m1330, 18446744073709551614
  %ok1330 = and i1 %rok1330, %mok1330
  call void @check(i1 %ok1330, ptr @rmw_usub_sat_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1331 = call i128 @rmw_usub_sat(ptr @cell, i128 -1)
  %rok1331 = icmp eq i128 %r1331, 18446744073709551615
  %m1331 = load i128, ptr @cell, align 16
  %mok1331 = icmp eq i128 %m1331, 0
  %ok1331 = and i1 %rok1331, %mok1331
  call void @check(i1 %ok1331, ptr @rmw_usub_sat_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1332 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551616)
  %rok1332 = icmp eq i128 %r1332, 18446744073709551615
  %m1332 = load i128, ptr @cell, align 16
  %mok1332 = icmp eq i128 %m1332, 0
  %ok1332 = and i1 %rok1332, %mok1332
  call void @check(i1 %ok1332, ptr @rmw_usub_sat_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1333 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551615)
  %rok1333 = icmp eq i128 %r1333, 18446744073709551615
  %m1333 = load i128, ptr @cell, align 16
  %mok1333 = icmp eq i128 %m1333, 0
  %ok1333 = and i1 %rok1333, %mok1333
  call void @check(i1 %ok1333, ptr @rmw_usub_sat_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1334 = call i128 @rmw_usub_sat(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1334 = icmp eq i128 %r1334, 18446744073709551615
  %m1334 = load i128, ptr @cell, align 16
  %mok1334 = icmp eq i128 %m1334, 0
  %ok1334 = and i1 %rok1334, %mok1334
  call void @check(i1 %ok1334, ptr @rmw_usub_sat_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1335 = call i128 @rmw_usub_sat(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1335 = icmp eq i128 %r1335, 18446744073709551615
  %m1335 = load i128, ptr @cell, align 16
  %mok1335 = icmp eq i128 %m1335, 0
  %ok1335 = and i1 %rok1335, %mok1335
  call void @check(i1 %ok1335, ptr @rmw_usub_sat_name)
  store i128 18446744073709551615, ptr @cell, align 16
  %r1336 = call i128 @rmw_usub_sat(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1336 = icmp eq i128 %r1336, 18446744073709551615
  %m1336 = load i128, ptr @cell, align 16
  %mok1336 = icmp eq i128 %m1336, 0
  %ok1336 = and i1 %rok1336, %mok1336
  call void @check(i1 %ok1336, ptr @rmw_usub_sat_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1337 = call i128 @rmw_usub_sat(ptr @cell, i128 0)
  %rok1337 = icmp eq i128 %r1337, -170141183460469231731687303715884105728
  %m1337 = load i128, ptr @cell, align 16
  %mok1337 = icmp eq i128 %m1337, -170141183460469231731687303715884105728
  %ok1337 = and i1 %rok1337, %mok1337
  call void @check(i1 %ok1337, ptr @rmw_usub_sat_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1338 = call i128 @rmw_usub_sat(ptr @cell, i128 1)
  %rok1338 = icmp eq i128 %r1338, -170141183460469231731687303715884105728
  %m1338 = load i128, ptr @cell, align 16
  %mok1338 = icmp eq i128 %m1338, 170141183460469231731687303715884105727
  %ok1338 = and i1 %rok1338, %mok1338
  call void @check(i1 %ok1338, ptr @rmw_usub_sat_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1339 = call i128 @rmw_usub_sat(ptr @cell, i128 -1)
  %rok1339 = icmp eq i128 %r1339, -170141183460469231731687303715884105728
  %m1339 = load i128, ptr @cell, align 16
  %mok1339 = icmp eq i128 %m1339, 0
  %ok1339 = and i1 %rok1339, %mok1339
  call void @check(i1 %ok1339, ptr @rmw_usub_sat_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1340 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551616)
  %rok1340 = icmp eq i128 %r1340, -170141183460469231731687303715884105728
  %m1340 = load i128, ptr @cell, align 16
  %mok1340 = icmp eq i128 %m1340, 170141183460469231713240559642174554112
  %ok1340 = and i1 %rok1340, %mok1340
  call void @check(i1 %ok1340, ptr @rmw_usub_sat_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1341 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551615)
  %rok1341 = icmp eq i128 %r1341, -170141183460469231731687303715884105728
  %m1341 = load i128, ptr @cell, align 16
  %mok1341 = icmp eq i128 %m1341, 170141183460469231713240559642174554113
  %ok1341 = and i1 %rok1341, %mok1341
  call void @check(i1 %ok1341, ptr @rmw_usub_sat_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1342 = call i128 @rmw_usub_sat(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1342 = icmp eq i128 %r1342, -170141183460469231731687303715884105728
  %m1342 = load i128, ptr @cell, align 16
  %mok1342 = icmp eq i128 %m1342, 0
  %ok1342 = and i1 %rok1342, %mok1342
  call void @check(i1 %ok1342, ptr @rmw_usub_sat_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1343 = call i128 @rmw_usub_sat(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1343 = icmp eq i128 %r1343, -170141183460469231731687303715884105728
  %m1343 = load i128, ptr @cell, align 16
  %mok1343 = icmp eq i128 %m1343, 1
  %ok1343 = and i1 %rok1343, %mok1343
  call void @check(i1 %ok1343, ptr @rmw_usub_sat_name)
  store i128 -170141183460469231731687303715884105728, ptr @cell, align 16
  %r1344 = call i128 @rmw_usub_sat(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1344 = icmp eq i128 %r1344, -170141183460469231731687303715884105728
  %m1344 = load i128, ptr @cell, align 16
  %mok1344 = icmp eq i128 %m1344, 168628817385265060784354948346200968688
  %ok1344 = and i1 %rok1344, %mok1344
  call void @check(i1 %ok1344, ptr @rmw_usub_sat_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1345 = call i128 @rmw_usub_sat(ptr @cell, i128 0)
  %rok1345 = icmp eq i128 %r1345, 170141183460469231731687303715884105727
  %m1345 = load i128, ptr @cell, align 16
  %mok1345 = icmp eq i128 %m1345, 170141183460469231731687303715884105727
  %ok1345 = and i1 %rok1345, %mok1345
  call void @check(i1 %ok1345, ptr @rmw_usub_sat_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1346 = call i128 @rmw_usub_sat(ptr @cell, i128 1)
  %rok1346 = icmp eq i128 %r1346, 170141183460469231731687303715884105727
  %m1346 = load i128, ptr @cell, align 16
  %mok1346 = icmp eq i128 %m1346, 170141183460469231731687303715884105726
  %ok1346 = and i1 %rok1346, %mok1346
  call void @check(i1 %ok1346, ptr @rmw_usub_sat_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1347 = call i128 @rmw_usub_sat(ptr @cell, i128 -1)
  %rok1347 = icmp eq i128 %r1347, 170141183460469231731687303715884105727
  %m1347 = load i128, ptr @cell, align 16
  %mok1347 = icmp eq i128 %m1347, 0
  %ok1347 = and i1 %rok1347, %mok1347
  call void @check(i1 %ok1347, ptr @rmw_usub_sat_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1348 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551616)
  %rok1348 = icmp eq i128 %r1348, 170141183460469231731687303715884105727
  %m1348 = load i128, ptr @cell, align 16
  %mok1348 = icmp eq i128 %m1348, 170141183460469231713240559642174554111
  %ok1348 = and i1 %rok1348, %mok1348
  call void @check(i1 %ok1348, ptr @rmw_usub_sat_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1349 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551615)
  %rok1349 = icmp eq i128 %r1349, 170141183460469231731687303715884105727
  %m1349 = load i128, ptr @cell, align 16
  %mok1349 = icmp eq i128 %m1349, 170141183460469231713240559642174554112
  %ok1349 = and i1 %rok1349, %mok1349
  call void @check(i1 %ok1349, ptr @rmw_usub_sat_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1350 = call i128 @rmw_usub_sat(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1350 = icmp eq i128 %r1350, 170141183460469231731687303715884105727
  %m1350 = load i128, ptr @cell, align 16
  %mok1350 = icmp eq i128 %m1350, 0
  %ok1350 = and i1 %rok1350, %mok1350
  call void @check(i1 %ok1350, ptr @rmw_usub_sat_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1351 = call i128 @rmw_usub_sat(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1351 = icmp eq i128 %r1351, 170141183460469231731687303715884105727
  %m1351 = load i128, ptr @cell, align 16
  %mok1351 = icmp eq i128 %m1351, 0
  %ok1351 = and i1 %rok1351, %mok1351
  call void @check(i1 %ok1351, ptr @rmw_usub_sat_name)
  store i128 170141183460469231731687303715884105727, ptr @cell, align 16
  %r1352 = call i128 @rmw_usub_sat(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1352 = icmp eq i128 %r1352, 170141183460469231731687303715884105727
  %m1352 = load i128, ptr @cell, align 16
  %mok1352 = icmp eq i128 %m1352, 168628817385265060784354948346200968687
  %ok1352 = and i1 %rok1352, %mok1352
  call void @check(i1 %ok1352, ptr @rmw_usub_sat_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1353 = call i128 @rmw_usub_sat(ptr @cell, i128 0)
  %rok1353 = icmp eq i128 %r1353, 1512366075204170947332355369683137040
  %m1353 = load i128, ptr @cell, align 16
  %mok1353 = icmp eq i128 %m1353, 1512366075204170947332355369683137040
  %ok1353 = and i1 %rok1353, %mok1353
  call void @check(i1 %ok1353, ptr @rmw_usub_sat_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1354 = call i128 @rmw_usub_sat(ptr @cell, i128 1)
  %rok1354 = icmp eq i128 %r1354, 1512366075204170947332355369683137040
  %m1354 = load i128, ptr @cell, align 16
  %mok1354 = icmp eq i128 %m1354, 1512366075204170947332355369683137039
  %ok1354 = and i1 %rok1354, %mok1354
  call void @check(i1 %ok1354, ptr @rmw_usub_sat_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1355 = call i128 @rmw_usub_sat(ptr @cell, i128 -1)
  %rok1355 = icmp eq i128 %r1355, 1512366075204170947332355369683137040
  %m1355 = load i128, ptr @cell, align 16
  %mok1355 = icmp eq i128 %m1355, 0
  %ok1355 = and i1 %rok1355, %mok1355
  call void @check(i1 %ok1355, ptr @rmw_usub_sat_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1356 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551616)
  %rok1356 = icmp eq i128 %r1356, 1512366075204170947332355369683137040
  %m1356 = load i128, ptr @cell, align 16
  %mok1356 = icmp eq i128 %m1356, 1512366075204170928885611295973585424
  %ok1356 = and i1 %rok1356, %mok1356
  call void @check(i1 %ok1356, ptr @rmw_usub_sat_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1357 = call i128 @rmw_usub_sat(ptr @cell, i128 18446744073709551615)
  %rok1357 = icmp eq i128 %r1357, 1512366075204170947332355369683137040
  %m1357 = load i128, ptr @cell, align 16
  %mok1357 = icmp eq i128 %m1357, 1512366075204170928885611295973585425
  %ok1357 = and i1 %rok1357, %mok1357
  call void @check(i1 %ok1357, ptr @rmw_usub_sat_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1358 = call i128 @rmw_usub_sat(ptr @cell, i128 -170141183460469231731687303715884105728)
  %rok1358 = icmp eq i128 %r1358, 1512366075204170947332355369683137040
  %m1358 = load i128, ptr @cell, align 16
  %mok1358 = icmp eq i128 %m1358, 0
  %ok1358 = and i1 %rok1358, %mok1358
  call void @check(i1 %ok1358, ptr @rmw_usub_sat_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1359 = call i128 @rmw_usub_sat(ptr @cell, i128 170141183460469231731687303715884105727)
  %rok1359 = icmp eq i128 %r1359, 1512366075204170947332355369683137040
  %m1359 = load i128, ptr @cell, align 16
  %mok1359 = icmp eq i128 %m1359, 0
  %ok1359 = and i1 %rok1359, %mok1359
  call void @check(i1 %ok1359, ptr @rmw_usub_sat_name)
  store i128 1512366075204170947332355369683137040, ptr @cell, align 16
  %r1360 = call i128 @rmw_usub_sat(ptr @cell, i128 1512366075204170947332355369683137040)
  %rok1360 = icmp eq i128 %r1360, 1512366075204170947332355369683137040
  %m1360 = load i128, ptr @cell, align 16
  %mok1360 = icmp eq i128 %m1360, 0
  %ok1360 = and i1 %rok1360, %mok1360
  call void @check(i1 %ok1360, ptr @rmw_usub_sat_name)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
