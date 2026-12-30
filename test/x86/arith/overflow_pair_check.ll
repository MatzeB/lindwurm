target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Compares the whole pairs of overflow_pair.ll with the parts extracted
; here, on edge values.

declare i32 @puts(ptr)
declare { i128, i1 } @llvm.uadd.with.overflow.i128(i128, i128)
declare { i128, i1 } @llvm.smul.with.overflow.i128(i128, i128)
declare { i100, i1 } @llvm.ssub.with.overflow.i100(i100, i100)
declare { i128, i1 } @ret_pair(i128, i128)
declare { i128, i1 } @ret_smul(i128, i128)
declare void @pass_pair(i128, i128)
declare { i100, i1 } @ret_i100(i100, i100)

@ret_pair_name = private constant [9 x i8] c"ret_pair\00"
@ret_smul_name = private constant [9 x i8] c"ret_smul\00"
@pass_pair_name = private constant [10 x i8] c"pass_pair\00"
@ret_i100_name = private constant [9 x i8] c"ret_i100\00"
@values = private constant [6 x i128] [i128 0, i128 1, i128 -1, i128 18446744073709551616, i128 170141183460469231731687303715884105727, i128 -170141183460469231731687303715884105728]
@taken = global { i128, i1 } zeroinitializer

define void @take({ i128, i1 } %p) {
  store { i128, i1 } %p, ptr @taken
  ret void
}

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

define internal i1 @same({ i128, i1 } %got, { i128, i1 } %want) {
  %gv = extractvalue { i128, i1 } %got, 0
  %wv = extractvalue { i128, i1 } %want, 0
  %go = extractvalue { i128, i1 } %got, 1
  %wo = extractvalue { i128, i1 } %want, 1
  %v = icmp eq i128 %gv, %wv
  %o = icmp eq i1 %go, %wo
  %r = and i1 %v, %o
  ret i1 %r
}

define i32 @main() {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %k.next, %loop ]
  %bad = phi i32 [ 0, %entry ], [ %bad.next, %loop ]
  %i = udiv i64 %k, 6
  %j = urem i64 %k, 6
  %pa = getelementptr [6 x i128], ptr @values, i64 0, i64 %i
  %a = load i128, ptr %pa
  %pb = getelementptr [6 x i128], ptr @values, i64 0, i64 %j
  %b = load i128, ptr %pb
  %u = call { i128, i1 } @llvm.uadd.with.overflow.i128(i128 %a, i128 %b)
  %uv = extractvalue { i128, i1 } %u, 0
  %uo = extractvalue { i128, i1 } %u, 1
  %u0 = insertvalue { i128, i1 } poison, i128 %uv, 0
  %uw = insertvalue { i128, i1 } %u0, i1 %uo, 1
  %r1 = call { i128, i1 } @ret_pair(i128 %a, i128 %b)
  %k1 = call i1 @same({ i128, i1 } %r1, { i128, i1 } %uw)
  %c1 = call i32 @check(i1 %k1, ptr @ret_pair_name)
  call void @pass_pair(i128 %a, i128 %b)
  %r2 = load { i128, i1 }, ptr @taken
  %k2 = call i1 @same({ i128, i1 } %r2, { i128, i1 } %uw)
  %c2 = call i32 @check(i1 %k2, ptr @pass_pair_name)
  %s = call { i128, i1 } @llvm.smul.with.overflow.i128(i128 %a, i128 %b)
  %sv = extractvalue { i128, i1 } %s, 0
  %so = extractvalue { i128, i1 } %s, 1
  %sz = select i1 %so, i128 0, i128 %sv
  %s0 = insertvalue { i128, i1 } poison, i128 %sz, 0
  %sw = insertvalue { i128, i1 } %s0, i1 false, 1
  %r3 = call { i128, i1 } @ret_smul(i128 %a, i128 %b)
  %k3 = call i1 @same({ i128, i1 } %r3, { i128, i1 } %sw)
  %c3 = call i32 @check(i1 %k3, ptr @ret_smul_name)
  %na = trunc i128 %a to i100
  %nb = trunc i128 %b to i100
  %n = call { i100, i1 } @llvm.ssub.with.overflow.i100(i100 %na, i100 %nb)
  %r4 = call { i100, i1 } @ret_i100(i100 %na, i100 %nb)
  %nv = extractvalue { i100, i1 } %n, 0
  %no = extractvalue { i100, i1 } %n, 1
  %gv = extractvalue { i100, i1 } %r4, 0
  %go = extractvalue { i100, i1 } %r4, 1
  %e1 = icmp eq i100 %nv, %gv
  %e2 = icmp eq i1 %no, %go
  %k4 = and i1 %e1, %e2
  %c4 = call i32 @check(i1 %k4, ptr @ret_i100_name)
  %s12 = add i32 %c1, %c2
  %s34 = add i32 %c3, %c4
  %sum = add i32 %s12, %s34
  %bad.next = add i32 %bad, %sum
  %k.next = add i64 %k, 1
  %more = icmp ult i64 %k.next, 36
  br i1 %more, label %loop, label %exit
exit:
  ret i32 %bad.next
}
