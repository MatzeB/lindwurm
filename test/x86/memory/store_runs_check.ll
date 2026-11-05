; Runtime checks of test/x86/memory/store_runs.ll: the bytes each function
; leaves in a buffer filled with 0xaa, word by word, and in the second buffer
; where it writes one. The exit status is the number of failures; each
; failure prints its name.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@marker = global i8 0
@o = internal global [72 x i8] zeroinitializer, align 16
@q = internal global [72 x i8] zeroinitializer, align 16
@failures = internal global i32 0

declare i32 @puts(ptr)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
declare void @init_object(ptr)
declare void @double_zeros(ptr)
declare void @float_pair(ptr)
declare void @mixed_widths(ptr)
declare void @variable_between(ptr, i32)
declare void @noalias_between(ptr, ptr, i32)
declare void @zero_words(ptr)
declare void @aliased_between(ptr, ptr, i32)
declare void @overlapping(ptr)
declare void @volatile_between(ptr, ptr)
declare void @gap(ptr)

define internal void @check(i1 %ok, ptr %label) {
entry:
  br i1 %ok, label %done, label %bad
bad:
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  %unused = call i32 @puts(ptr %label)
  br label %done
done:
  ret void
}

define internal void @reset() {
  call void @llvm.memset.p0.i64(ptr @o, i8 -86, i64 72, i1 false)
  call void @llvm.memset.p0.i64(ptr @q, i8 -86, i64 72, i1 false)
  ret void
}

@label0 = private constant [12 x i8] c"init_object\00"
@label1 = private constant [13 x i8] c"double_zeros\00"
@label2 = private constant [11 x i8] c"float_pair\00"
@label3 = private constant [13 x i8] c"mixed_widths\00"
@label4 = private constant [17 x i8] c"variable_between\00"
@label5 = private constant [16 x i8] c"noalias_between\00"
@label6 = private constant [11 x i8] c"zero_words\00"
@label7 = private constant [27 x i8] c"aliased_between same field\00"
@label8 = private constant [28 x i8] c"aliased_between first field\00"
@label9 = private constant [12 x i8] c"overlapping\00"
@label10 = private constant [17 x i8] c"volatile_between\00"
@label11 = private constant [4 x i8] c"gap\00"
define internal void @check0() {
  call void @reset()
  call void @init_object(ptr @o)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @o, i64 0), align 8
  %e0 = icmp eq i64 %w0, -6148914691236517206
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @o, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914694083073366
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @o, i64 16), align 8
  %e2 = icmp eq i64 %w2, 0
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @o, i64 24), align 8
  %e3 = icmp eq i64 %w3, 0
  %ok4 = and i1 %ok3, %e3
  %w4 = load ptr, ptr getelementptr (i8, ptr @o, i64 32), align 8
  %e4 = icmp eq ptr %w4, @marker
  %ok5 = and i1 %ok4, %e4
  %w5 = load i64, ptr getelementptr (i8, ptr @o, i64 40), align 8
  %e5 = icmp eq i64 %w5, -6148914691236517206
  %ok6 = and i1 %ok5, %e5
  %w6 = load i64, ptr getelementptr (i8, ptr @o, i64 48), align 8
  %e6 = icmp eq i64 %w6, -6148914691236517206
  %ok7 = and i1 %ok6, %e6
  %w7 = load i64, ptr getelementptr (i8, ptr @o, i64 56), align 8
  %e7 = icmp eq i64 %w7, -6148914694099828736
  %ok8 = and i1 %ok7, %e7
  %w8 = load i64, ptr getelementptr (i8, ptr @o, i64 64), align 8
  %e8 = icmp eq i64 %w8, -6148914691236517206
  %ok9 = and i1 %ok8, %e8
  %w9 = load i64, ptr getelementptr (i8, ptr @q, i64 0), align 8
  %e9 = icmp eq i64 %w9, -6148914691236517206
  %ok10 = and i1 %ok9, %e9
  %w10 = load i64, ptr getelementptr (i8, ptr @q, i64 8), align 8
  %e10 = icmp eq i64 %w10, -6148914691236517206
  %ok11 = and i1 %ok10, %e10
  %w11 = load i64, ptr getelementptr (i8, ptr @q, i64 16), align 8
  %e11 = icmp eq i64 %w11, -6148914691236517206
  %ok12 = and i1 %ok11, %e11
  %w12 = load i64, ptr getelementptr (i8, ptr @q, i64 24), align 8
  %e12 = icmp eq i64 %w12, -6148914691236517206
  %ok13 = and i1 %ok12, %e12
  %w13 = load i64, ptr getelementptr (i8, ptr @q, i64 32), align 8
  %e13 = icmp eq i64 %w13, -6148914691236517206
  %ok14 = and i1 %ok13, %e13
  %w14 = load i64, ptr getelementptr (i8, ptr @q, i64 40), align 8
  %e14 = icmp eq i64 %w14, -6148914691236517206
  %ok15 = and i1 %ok14, %e14
  %w15 = load i64, ptr getelementptr (i8, ptr @q, i64 48), align 8
  %e15 = icmp eq i64 %w15, -6148914691236517206
  %ok16 = and i1 %ok15, %e15
  %w16 = load i64, ptr getelementptr (i8, ptr @q, i64 56), align 8
  %e16 = icmp eq i64 %w16, -6148914691236517206
  %ok17 = and i1 %ok16, %e16
  %w17 = load i64, ptr getelementptr (i8, ptr @q, i64 64), align 8
  %e17 = icmp eq i64 %w17, -6148914691236517206
  %ok18 = and i1 %ok17, %e17
  call void @check(i1 %ok18, ptr @label0)
  ret void
}

define internal void @check1() {
  call void @reset()
  call void @double_zeros(ptr @o)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @o, i64 0), align 8
  %e0 = icmp eq i64 %w0, 0
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @o, i64 8), align 8
  %e1 = icmp eq i64 %w1, 0
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @o, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @o, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  %w4 = load i64, ptr getelementptr (i8, ptr @o, i64 32), align 8
  %e4 = icmp eq i64 %w4, -6148914691236517206
  %ok5 = and i1 %ok4, %e4
  %w5 = load i64, ptr getelementptr (i8, ptr @o, i64 40), align 8
  %e5 = icmp eq i64 %w5, -6148914691236517206
  %ok6 = and i1 %ok5, %e5
  %w6 = load i64, ptr getelementptr (i8, ptr @o, i64 48), align 8
  %e6 = icmp eq i64 %w6, -6148914691236517206
  %ok7 = and i1 %ok6, %e6
  %w7 = load i64, ptr getelementptr (i8, ptr @o, i64 56), align 8
  %e7 = icmp eq i64 %w7, -6148914691236517206
  %ok8 = and i1 %ok7, %e7
  %w8 = load i64, ptr getelementptr (i8, ptr @o, i64 64), align 8
  %e8 = icmp eq i64 %w8, -6148914691236517206
  %ok9 = and i1 %ok8, %e8
  %w9 = load i64, ptr getelementptr (i8, ptr @q, i64 0), align 8
  %e9 = icmp eq i64 %w9, -6148914691236517206
  %ok10 = and i1 %ok9, %e9
  %w10 = load i64, ptr getelementptr (i8, ptr @q, i64 8), align 8
  %e10 = icmp eq i64 %w10, -6148914691236517206
  %ok11 = and i1 %ok10, %e10
  %w11 = load i64, ptr getelementptr (i8, ptr @q, i64 16), align 8
  %e11 = icmp eq i64 %w11, -6148914691236517206
  %ok12 = and i1 %ok11, %e11
  %w12 = load i64, ptr getelementptr (i8, ptr @q, i64 24), align 8
  %e12 = icmp eq i64 %w12, -6148914691236517206
  %ok13 = and i1 %ok12, %e12
  %w13 = load i64, ptr getelementptr (i8, ptr @q, i64 32), align 8
  %e13 = icmp eq i64 %w13, -6148914691236517206
  %ok14 = and i1 %ok13, %e13
  %w14 = load i64, ptr getelementptr (i8, ptr @q, i64 40), align 8
  %e14 = icmp eq i64 %w14, -6148914691236517206
  %ok15 = and i1 %ok14, %e14
  %w15 = load i64, ptr getelementptr (i8, ptr @q, i64 48), align 8
  %e15 = icmp eq i64 %w15, -6148914691236517206
  %ok16 = and i1 %ok15, %e15
  %w16 = load i64, ptr getelementptr (i8, ptr @q, i64 56), align 8
  %e16 = icmp eq i64 %w16, -6148914691236517206
  %ok17 = and i1 %ok16, %e16
  %w17 = load i64, ptr getelementptr (i8, ptr @q, i64 64), align 8
  %e17 = icmp eq i64 %w17, -6148914691236517206
  %ok18 = and i1 %ok17, %e17
  call void @check(i1 %ok18, ptr @label1)
  ret void
}

define internal void @check2() {
  call void @reset()
  call void @float_pair(ptr @o)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @o, i64 0), align 8
  %e0 = icmp eq i64 %w0, -4611686017362034688
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @o, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @o, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @o, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  %w4 = load i64, ptr getelementptr (i8, ptr @o, i64 32), align 8
  %e4 = icmp eq i64 %w4, -6148914691236517206
  %ok5 = and i1 %ok4, %e4
  %w5 = load i64, ptr getelementptr (i8, ptr @o, i64 40), align 8
  %e5 = icmp eq i64 %w5, -6148914691236517206
  %ok6 = and i1 %ok5, %e5
  %w6 = load i64, ptr getelementptr (i8, ptr @o, i64 48), align 8
  %e6 = icmp eq i64 %w6, -6148914691236517206
  %ok7 = and i1 %ok6, %e6
  %w7 = load i64, ptr getelementptr (i8, ptr @o, i64 56), align 8
  %e7 = icmp eq i64 %w7, -6148914691236517206
  %ok8 = and i1 %ok7, %e7
  %w8 = load i64, ptr getelementptr (i8, ptr @o, i64 64), align 8
  %e8 = icmp eq i64 %w8, -6148914691236517206
  %ok9 = and i1 %ok8, %e8
  %w9 = load i64, ptr getelementptr (i8, ptr @q, i64 0), align 8
  %e9 = icmp eq i64 %w9, -6148914691236517206
  %ok10 = and i1 %ok9, %e9
  %w10 = load i64, ptr getelementptr (i8, ptr @q, i64 8), align 8
  %e10 = icmp eq i64 %w10, -6148914691236517206
  %ok11 = and i1 %ok10, %e10
  %w11 = load i64, ptr getelementptr (i8, ptr @q, i64 16), align 8
  %e11 = icmp eq i64 %w11, -6148914691236517206
  %ok12 = and i1 %ok11, %e11
  %w12 = load i64, ptr getelementptr (i8, ptr @q, i64 24), align 8
  %e12 = icmp eq i64 %w12, -6148914691236517206
  %ok13 = and i1 %ok12, %e12
  %w13 = load i64, ptr getelementptr (i8, ptr @q, i64 32), align 8
  %e13 = icmp eq i64 %w13, -6148914691236517206
  %ok14 = and i1 %ok13, %e13
  %w14 = load i64, ptr getelementptr (i8, ptr @q, i64 40), align 8
  %e14 = icmp eq i64 %w14, -6148914691236517206
  %ok15 = and i1 %ok14, %e14
  %w15 = load i64, ptr getelementptr (i8, ptr @q, i64 48), align 8
  %e15 = icmp eq i64 %w15, -6148914691236517206
  %ok16 = and i1 %ok15, %e15
  %w16 = load i64, ptr getelementptr (i8, ptr @q, i64 56), align 8
  %e16 = icmp eq i64 %w16, -6148914691236517206
  %ok17 = and i1 %ok16, %e16
  %w17 = load i64, ptr getelementptr (i8, ptr @q, i64 64), align 8
  %e17 = icmp eq i64 %w17, -6148914691236517206
  %ok18 = and i1 %ok17, %e17
  call void @check(i1 %ok18, ptr @label2)
  ret void
}

define internal void @check3() {
  call void @reset()
  call void @mixed_widths(ptr @o)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @o, i64 0), align 8
  %e0 = icmp eq i64 %w0, -6148914694049234431
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @o, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @o, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @o, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  %w4 = load i64, ptr getelementptr (i8, ptr @o, i64 32), align 8
  %e4 = icmp eq i64 %w4, -6148914691236517206
  %ok5 = and i1 %ok4, %e4
  %w5 = load i64, ptr getelementptr (i8, ptr @o, i64 40), align 8
  %e5 = icmp eq i64 %w5, -6148914691236517206
  %ok6 = and i1 %ok5, %e5
  %w6 = load i64, ptr getelementptr (i8, ptr @o, i64 48), align 8
  %e6 = icmp eq i64 %w6, -6148914691236517206
  %ok7 = and i1 %ok6, %e6
  %w7 = load i64, ptr getelementptr (i8, ptr @o, i64 56), align 8
  %e7 = icmp eq i64 %w7, -6148914691236517206
  %ok8 = and i1 %ok7, %e7
  %w8 = load i64, ptr getelementptr (i8, ptr @o, i64 64), align 8
  %e8 = icmp eq i64 %w8, -6148914691236517206
  %ok9 = and i1 %ok8, %e8
  %w9 = load i64, ptr getelementptr (i8, ptr @q, i64 0), align 8
  %e9 = icmp eq i64 %w9, -6148914691236517206
  %ok10 = and i1 %ok9, %e9
  %w10 = load i64, ptr getelementptr (i8, ptr @q, i64 8), align 8
  %e10 = icmp eq i64 %w10, -6148914691236517206
  %ok11 = and i1 %ok10, %e10
  %w11 = load i64, ptr getelementptr (i8, ptr @q, i64 16), align 8
  %e11 = icmp eq i64 %w11, -6148914691236517206
  %ok12 = and i1 %ok11, %e11
  %w12 = load i64, ptr getelementptr (i8, ptr @q, i64 24), align 8
  %e12 = icmp eq i64 %w12, -6148914691236517206
  %ok13 = and i1 %ok12, %e12
  %w13 = load i64, ptr getelementptr (i8, ptr @q, i64 32), align 8
  %e13 = icmp eq i64 %w13, -6148914691236517206
  %ok14 = and i1 %ok13, %e13
  %w14 = load i64, ptr getelementptr (i8, ptr @q, i64 40), align 8
  %e14 = icmp eq i64 %w14, -6148914691236517206
  %ok15 = and i1 %ok14, %e14
  %w15 = load i64, ptr getelementptr (i8, ptr @q, i64 48), align 8
  %e15 = icmp eq i64 %w15, -6148914691236517206
  %ok16 = and i1 %ok15, %e15
  %w16 = load i64, ptr getelementptr (i8, ptr @q, i64 56), align 8
  %e16 = icmp eq i64 %w16, -6148914691236517206
  %ok17 = and i1 %ok16, %e16
  %w17 = load i64, ptr getelementptr (i8, ptr @q, i64 64), align 8
  %e17 = icmp eq i64 %w17, -6148914691236517206
  %ok18 = and i1 %ok17, %e17
  call void @check(i1 %ok18, ptr @label3)
  ret void
}

define internal void @check4() {
  call void @reset()
  call void @variable_between(ptr @o, i32 1515852340)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @o, i64 0), align 8
  %e0 = icmp eq i64 %w0, 8589934593
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @o, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914692583976396
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @o, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @o, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  %w4 = load i64, ptr getelementptr (i8, ptr @o, i64 32), align 8
  %e4 = icmp eq i64 %w4, -6148914691236517206
  %ok5 = and i1 %ok4, %e4
  %w5 = load i64, ptr getelementptr (i8, ptr @o, i64 40), align 8
  %e5 = icmp eq i64 %w5, -6148914691236517206
  %ok6 = and i1 %ok5, %e5
  %w6 = load i64, ptr getelementptr (i8, ptr @o, i64 48), align 8
  %e6 = icmp eq i64 %w6, -6148914691236517206
  %ok7 = and i1 %ok6, %e6
  %w7 = load i64, ptr getelementptr (i8, ptr @o, i64 56), align 8
  %e7 = icmp eq i64 %w7, -6148914691236517206
  %ok8 = and i1 %ok7, %e7
  %w8 = load i64, ptr getelementptr (i8, ptr @o, i64 64), align 8
  %e8 = icmp eq i64 %w8, -6148914691236517206
  %ok9 = and i1 %ok8, %e8
  %w9 = load i64, ptr getelementptr (i8, ptr @q, i64 0), align 8
  %e9 = icmp eq i64 %w9, -6148914691236517206
  %ok10 = and i1 %ok9, %e9
  %w10 = load i64, ptr getelementptr (i8, ptr @q, i64 8), align 8
  %e10 = icmp eq i64 %w10, -6148914691236517206
  %ok11 = and i1 %ok10, %e10
  %w11 = load i64, ptr getelementptr (i8, ptr @q, i64 16), align 8
  %e11 = icmp eq i64 %w11, -6148914691236517206
  %ok12 = and i1 %ok11, %e11
  %w12 = load i64, ptr getelementptr (i8, ptr @q, i64 24), align 8
  %e12 = icmp eq i64 %w12, -6148914691236517206
  %ok13 = and i1 %ok12, %e12
  %w13 = load i64, ptr getelementptr (i8, ptr @q, i64 32), align 8
  %e13 = icmp eq i64 %w13, -6148914691236517206
  %ok14 = and i1 %ok13, %e13
  %w14 = load i64, ptr getelementptr (i8, ptr @q, i64 40), align 8
  %e14 = icmp eq i64 %w14, -6148914691236517206
  %ok15 = and i1 %ok14, %e14
  %w15 = load i64, ptr getelementptr (i8, ptr @q, i64 48), align 8
  %e15 = icmp eq i64 %w15, -6148914691236517206
  %ok16 = and i1 %ok15, %e15
  %w16 = load i64, ptr getelementptr (i8, ptr @q, i64 56), align 8
  %e16 = icmp eq i64 %w16, -6148914691236517206
  %ok17 = and i1 %ok16, %e16
  %w17 = load i64, ptr getelementptr (i8, ptr @q, i64 64), align 8
  %e17 = icmp eq i64 %w17, -6148914691236517206
  %ok18 = and i1 %ok17, %e17
  call void @check(i1 %ok18, ptr @label4)
  ret void
}

define internal void @check5() {
  call void @reset()
  call void @noalias_between(ptr @o, ptr @q, i32 1515852340)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @o, i64 0), align 8
  %e0 = icmp eq i64 %w0, 8589934593
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @o, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @o, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @o, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  %w4 = load i64, ptr getelementptr (i8, ptr @o, i64 32), align 8
  %e4 = icmp eq i64 %w4, -6148914691236517206
  %ok5 = and i1 %ok4, %e4
  %w5 = load i64, ptr getelementptr (i8, ptr @o, i64 40), align 8
  %e5 = icmp eq i64 %w5, -6148914691236517206
  %ok6 = and i1 %ok5, %e5
  %w6 = load i64, ptr getelementptr (i8, ptr @o, i64 48), align 8
  %e6 = icmp eq i64 %w6, -6148914691236517206
  %ok7 = and i1 %ok6, %e6
  %w7 = load i64, ptr getelementptr (i8, ptr @o, i64 56), align 8
  %e7 = icmp eq i64 %w7, -6148914691236517206
  %ok8 = and i1 %ok7, %e7
  %w8 = load i64, ptr getelementptr (i8, ptr @o, i64 64), align 8
  %e8 = icmp eq i64 %w8, -6148914691236517206
  %ok9 = and i1 %ok8, %e8
  %w9 = load i64, ptr getelementptr (i8, ptr @q, i64 0), align 8
  %e9 = icmp eq i64 %w9, -6148914692583976396
  %ok10 = and i1 %ok9, %e9
  %w10 = load i64, ptr getelementptr (i8, ptr @q, i64 8), align 8
  %e10 = icmp eq i64 %w10, -6148914691236517206
  %ok11 = and i1 %ok10, %e10
  %w11 = load i64, ptr getelementptr (i8, ptr @q, i64 16), align 8
  %e11 = icmp eq i64 %w11, -6148914691236517206
  %ok12 = and i1 %ok11, %e11
  %w12 = load i64, ptr getelementptr (i8, ptr @q, i64 24), align 8
  %e12 = icmp eq i64 %w12, -6148914691236517206
  %ok13 = and i1 %ok12, %e12
  %w13 = load i64, ptr getelementptr (i8, ptr @q, i64 32), align 8
  %e13 = icmp eq i64 %w13, -6148914691236517206
  %ok14 = and i1 %ok13, %e13
  %w14 = load i64, ptr getelementptr (i8, ptr @q, i64 40), align 8
  %e14 = icmp eq i64 %w14, -6148914691236517206
  %ok15 = and i1 %ok14, %e14
  %w15 = load i64, ptr getelementptr (i8, ptr @q, i64 48), align 8
  %e15 = icmp eq i64 %w15, -6148914691236517206
  %ok16 = and i1 %ok15, %e15
  %w16 = load i64, ptr getelementptr (i8, ptr @q, i64 56), align 8
  %e16 = icmp eq i64 %w16, -6148914691236517206
  %ok17 = and i1 %ok16, %e16
  %w17 = load i64, ptr getelementptr (i8, ptr @q, i64 64), align 8
  %e17 = icmp eq i64 %w17, -6148914691236517206
  %ok18 = and i1 %ok17, %e17
  call void @check(i1 %ok18, ptr @label5)
  ret void
}

define internal void @check6() {
  call void @reset()
  call void @zero_words(ptr @o)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @o, i64 0), align 8
  %e0 = icmp eq i64 %w0, 0
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @o, i64 8), align 8
  %e1 = icmp eq i64 %w1, 0
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @o, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @o, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  %w4 = load i64, ptr getelementptr (i8, ptr @o, i64 32), align 8
  %e4 = icmp eq i64 %w4, -6148914691236517206
  %ok5 = and i1 %ok4, %e4
  %w5 = load i64, ptr getelementptr (i8, ptr @o, i64 40), align 8
  %e5 = icmp eq i64 %w5, -6148914691236517206
  %ok6 = and i1 %ok5, %e5
  %w6 = load i64, ptr getelementptr (i8, ptr @o, i64 48), align 8
  %e6 = icmp eq i64 %w6, -6148914691236517206
  %ok7 = and i1 %ok6, %e6
  %w7 = load i64, ptr getelementptr (i8, ptr @o, i64 56), align 8
  %e7 = icmp eq i64 %w7, -6148914691236517206
  %ok8 = and i1 %ok7, %e7
  %w8 = load i64, ptr getelementptr (i8, ptr @o, i64 64), align 8
  %e8 = icmp eq i64 %w8, -6148914691236517206
  %ok9 = and i1 %ok8, %e8
  %w9 = load i64, ptr getelementptr (i8, ptr @q, i64 0), align 8
  %e9 = icmp eq i64 %w9, -6148914691236517206
  %ok10 = and i1 %ok9, %e9
  %w10 = load i64, ptr getelementptr (i8, ptr @q, i64 8), align 8
  %e10 = icmp eq i64 %w10, -6148914691236517206
  %ok11 = and i1 %ok10, %e10
  %w11 = load i64, ptr getelementptr (i8, ptr @q, i64 16), align 8
  %e11 = icmp eq i64 %w11, -6148914691236517206
  %ok12 = and i1 %ok11, %e11
  %w12 = load i64, ptr getelementptr (i8, ptr @q, i64 24), align 8
  %e12 = icmp eq i64 %w12, -6148914691236517206
  %ok13 = and i1 %ok12, %e12
  %w13 = load i64, ptr getelementptr (i8, ptr @q, i64 32), align 8
  %e13 = icmp eq i64 %w13, -6148914691236517206
  %ok14 = and i1 %ok13, %e13
  %w14 = load i64, ptr getelementptr (i8, ptr @q, i64 40), align 8
  %e14 = icmp eq i64 %w14, -6148914691236517206
  %ok15 = and i1 %ok14, %e14
  %w15 = load i64, ptr getelementptr (i8, ptr @q, i64 48), align 8
  %e15 = icmp eq i64 %w15, -6148914691236517206
  %ok16 = and i1 %ok15, %e15
  %w16 = load i64, ptr getelementptr (i8, ptr @q, i64 56), align 8
  %e16 = icmp eq i64 %w16, -6148914691236517206
  %ok17 = and i1 %ok16, %e16
  %w17 = load i64, ptr getelementptr (i8, ptr @q, i64 64), align 8
  %e17 = icmp eq i64 %w17, -6148914691236517206
  %ok18 = and i1 %ok17, %e17
  call void @check(i1 %ok18, ptr @label6)
  ret void
}

define internal void @check7() {
  call void @reset()
  call void @aliased_between(ptr @o, ptr getelementptr (i8, ptr @o, i64 4), i32 1515852340)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @o, i64 0), align 8
  %e0 = icmp eq i64 %w0, 8589934593
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @o, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @o, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @o, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  %w4 = load i64, ptr getelementptr (i8, ptr @o, i64 32), align 8
  %e4 = icmp eq i64 %w4, -6148914691236517206
  %ok5 = and i1 %ok4, %e4
  %w5 = load i64, ptr getelementptr (i8, ptr @o, i64 40), align 8
  %e5 = icmp eq i64 %w5, -6148914691236517206
  %ok6 = and i1 %ok5, %e5
  %w6 = load i64, ptr getelementptr (i8, ptr @o, i64 48), align 8
  %e6 = icmp eq i64 %w6, -6148914691236517206
  %ok7 = and i1 %ok6, %e6
  %w7 = load i64, ptr getelementptr (i8, ptr @o, i64 56), align 8
  %e7 = icmp eq i64 %w7, -6148914691236517206
  %ok8 = and i1 %ok7, %e7
  %w8 = load i64, ptr getelementptr (i8, ptr @o, i64 64), align 8
  %e8 = icmp eq i64 %w8, -6148914691236517206
  %ok9 = and i1 %ok8, %e8
  %w9 = load i64, ptr getelementptr (i8, ptr @q, i64 0), align 8
  %e9 = icmp eq i64 %w9, -6148914691236517206
  %ok10 = and i1 %ok9, %e9
  %w10 = load i64, ptr getelementptr (i8, ptr @q, i64 8), align 8
  %e10 = icmp eq i64 %w10, -6148914691236517206
  %ok11 = and i1 %ok10, %e10
  %w11 = load i64, ptr getelementptr (i8, ptr @q, i64 16), align 8
  %e11 = icmp eq i64 %w11, -6148914691236517206
  %ok12 = and i1 %ok11, %e11
  %w12 = load i64, ptr getelementptr (i8, ptr @q, i64 24), align 8
  %e12 = icmp eq i64 %w12, -6148914691236517206
  %ok13 = and i1 %ok12, %e12
  %w13 = load i64, ptr getelementptr (i8, ptr @q, i64 32), align 8
  %e13 = icmp eq i64 %w13, -6148914691236517206
  %ok14 = and i1 %ok13, %e13
  %w14 = load i64, ptr getelementptr (i8, ptr @q, i64 40), align 8
  %e14 = icmp eq i64 %w14, -6148914691236517206
  %ok15 = and i1 %ok14, %e14
  %w15 = load i64, ptr getelementptr (i8, ptr @q, i64 48), align 8
  %e15 = icmp eq i64 %w15, -6148914691236517206
  %ok16 = and i1 %ok15, %e15
  %w16 = load i64, ptr getelementptr (i8, ptr @q, i64 56), align 8
  %e16 = icmp eq i64 %w16, -6148914691236517206
  %ok17 = and i1 %ok16, %e16
  %w17 = load i64, ptr getelementptr (i8, ptr @q, i64 64), align 8
  %e17 = icmp eq i64 %w17, -6148914691236517206
  %ok18 = and i1 %ok17, %e17
  call void @check(i1 %ok18, ptr @label7)
  ret void
}

define internal void @check8() {
  call void @reset()
  call void @aliased_between(ptr @o, ptr @o, i32 1515852340)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @o, i64 0), align 8
  %e0 = icmp eq i64 %w0, 10105786932
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @o, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @o, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @o, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  %w4 = load i64, ptr getelementptr (i8, ptr @o, i64 32), align 8
  %e4 = icmp eq i64 %w4, -6148914691236517206
  %ok5 = and i1 %ok4, %e4
  %w5 = load i64, ptr getelementptr (i8, ptr @o, i64 40), align 8
  %e5 = icmp eq i64 %w5, -6148914691236517206
  %ok6 = and i1 %ok5, %e5
  %w6 = load i64, ptr getelementptr (i8, ptr @o, i64 48), align 8
  %e6 = icmp eq i64 %w6, -6148914691236517206
  %ok7 = and i1 %ok6, %e6
  %w7 = load i64, ptr getelementptr (i8, ptr @o, i64 56), align 8
  %e7 = icmp eq i64 %w7, -6148914691236517206
  %ok8 = and i1 %ok7, %e7
  %w8 = load i64, ptr getelementptr (i8, ptr @o, i64 64), align 8
  %e8 = icmp eq i64 %w8, -6148914691236517206
  %ok9 = and i1 %ok8, %e8
  %w9 = load i64, ptr getelementptr (i8, ptr @q, i64 0), align 8
  %e9 = icmp eq i64 %w9, -6148914691236517206
  %ok10 = and i1 %ok9, %e9
  %w10 = load i64, ptr getelementptr (i8, ptr @q, i64 8), align 8
  %e10 = icmp eq i64 %w10, -6148914691236517206
  %ok11 = and i1 %ok10, %e10
  %w11 = load i64, ptr getelementptr (i8, ptr @q, i64 16), align 8
  %e11 = icmp eq i64 %w11, -6148914691236517206
  %ok12 = and i1 %ok11, %e11
  %w12 = load i64, ptr getelementptr (i8, ptr @q, i64 24), align 8
  %e12 = icmp eq i64 %w12, -6148914691236517206
  %ok13 = and i1 %ok12, %e12
  %w13 = load i64, ptr getelementptr (i8, ptr @q, i64 32), align 8
  %e13 = icmp eq i64 %w13, -6148914691236517206
  %ok14 = and i1 %ok13, %e13
  %w14 = load i64, ptr getelementptr (i8, ptr @q, i64 40), align 8
  %e14 = icmp eq i64 %w14, -6148914691236517206
  %ok15 = and i1 %ok14, %e14
  %w15 = load i64, ptr getelementptr (i8, ptr @q, i64 48), align 8
  %e15 = icmp eq i64 %w15, -6148914691236517206
  %ok16 = and i1 %ok15, %e15
  %w16 = load i64, ptr getelementptr (i8, ptr @q, i64 56), align 8
  %e16 = icmp eq i64 %w16, -6148914691236517206
  %ok17 = and i1 %ok16, %e16
  %w17 = load i64, ptr getelementptr (i8, ptr @q, i64 64), align 8
  %e17 = icmp eq i64 %w17, -6148914691236517206
  %ok18 = and i1 %ok17, %e17
  call void @check(i1 %ok18, ptr @label8)
  ret void
}

define internal void @check9() {
  call void @reset()
  call void @overlapping(ptr @o)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @o, i64 0), align 8
  %e0 = icmp eq i64 %w0, -6149102315451239612
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @o, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @o, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @o, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  %w4 = load i64, ptr getelementptr (i8, ptr @o, i64 32), align 8
  %e4 = icmp eq i64 %w4, -6148914691236517206
  %ok5 = and i1 %ok4, %e4
  %w5 = load i64, ptr getelementptr (i8, ptr @o, i64 40), align 8
  %e5 = icmp eq i64 %w5, -6148914691236517206
  %ok6 = and i1 %ok5, %e5
  %w6 = load i64, ptr getelementptr (i8, ptr @o, i64 48), align 8
  %e6 = icmp eq i64 %w6, -6148914691236517206
  %ok7 = and i1 %ok6, %e6
  %w7 = load i64, ptr getelementptr (i8, ptr @o, i64 56), align 8
  %e7 = icmp eq i64 %w7, -6148914691236517206
  %ok8 = and i1 %ok7, %e7
  %w8 = load i64, ptr getelementptr (i8, ptr @o, i64 64), align 8
  %e8 = icmp eq i64 %w8, -6148914691236517206
  %ok9 = and i1 %ok8, %e8
  %w9 = load i64, ptr getelementptr (i8, ptr @q, i64 0), align 8
  %e9 = icmp eq i64 %w9, -6148914691236517206
  %ok10 = and i1 %ok9, %e9
  %w10 = load i64, ptr getelementptr (i8, ptr @q, i64 8), align 8
  %e10 = icmp eq i64 %w10, -6148914691236517206
  %ok11 = and i1 %ok10, %e10
  %w11 = load i64, ptr getelementptr (i8, ptr @q, i64 16), align 8
  %e11 = icmp eq i64 %w11, -6148914691236517206
  %ok12 = and i1 %ok11, %e11
  %w12 = load i64, ptr getelementptr (i8, ptr @q, i64 24), align 8
  %e12 = icmp eq i64 %w12, -6148914691236517206
  %ok13 = and i1 %ok12, %e12
  %w13 = load i64, ptr getelementptr (i8, ptr @q, i64 32), align 8
  %e13 = icmp eq i64 %w13, -6148914691236517206
  %ok14 = and i1 %ok13, %e13
  %w14 = load i64, ptr getelementptr (i8, ptr @q, i64 40), align 8
  %e14 = icmp eq i64 %w14, -6148914691236517206
  %ok15 = and i1 %ok14, %e14
  %w15 = load i64, ptr getelementptr (i8, ptr @q, i64 48), align 8
  %e15 = icmp eq i64 %w15, -6148914691236517206
  %ok16 = and i1 %ok15, %e15
  %w16 = load i64, ptr getelementptr (i8, ptr @q, i64 56), align 8
  %e16 = icmp eq i64 %w16, -6148914691236517206
  %ok17 = and i1 %ok16, %e16
  %w17 = load i64, ptr getelementptr (i8, ptr @q, i64 64), align 8
  %e17 = icmp eq i64 %w17, -6148914691236517206
  %ok18 = and i1 %ok17, %e17
  call void @check(i1 %ok18, ptr @label9)
  ret void
}

define internal void @check10() {
  call void @reset()
  call void @volatile_between(ptr @o, ptr @q)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @o, i64 0), align 8
  %e0 = icmp eq i64 %w0, 8589934593
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @o, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @o, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @o, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  %w4 = load i64, ptr getelementptr (i8, ptr @o, i64 32), align 8
  %e4 = icmp eq i64 %w4, -6148914691236517206
  %ok5 = and i1 %ok4, %e4
  %w5 = load i64, ptr getelementptr (i8, ptr @o, i64 40), align 8
  %e5 = icmp eq i64 %w5, -6148914691236517206
  %ok6 = and i1 %ok5, %e5
  %w6 = load i64, ptr getelementptr (i8, ptr @o, i64 48), align 8
  %e6 = icmp eq i64 %w6, -6148914691236517206
  %ok7 = and i1 %ok6, %e6
  %w7 = load i64, ptr getelementptr (i8, ptr @o, i64 56), align 8
  %e7 = icmp eq i64 %w7, -6148914691236517206
  %ok8 = and i1 %ok7, %e7
  %w8 = load i64, ptr getelementptr (i8, ptr @o, i64 64), align 8
  %e8 = icmp eq i64 %w8, -6148914691236517206
  %ok9 = and i1 %ok8, %e8
  %w9 = load i64, ptr getelementptr (i8, ptr @q, i64 0), align 8
  %e9 = icmp eq i64 %w9, -6148914694099828733
  %ok10 = and i1 %ok9, %e9
  %w10 = load i64, ptr getelementptr (i8, ptr @q, i64 8), align 8
  %e10 = icmp eq i64 %w10, -6148914691236517206
  %ok11 = and i1 %ok10, %e10
  %w11 = load i64, ptr getelementptr (i8, ptr @q, i64 16), align 8
  %e11 = icmp eq i64 %w11, -6148914691236517206
  %ok12 = and i1 %ok11, %e11
  %w12 = load i64, ptr getelementptr (i8, ptr @q, i64 24), align 8
  %e12 = icmp eq i64 %w12, -6148914691236517206
  %ok13 = and i1 %ok12, %e12
  %w13 = load i64, ptr getelementptr (i8, ptr @q, i64 32), align 8
  %e13 = icmp eq i64 %w13, -6148914691236517206
  %ok14 = and i1 %ok13, %e13
  %w14 = load i64, ptr getelementptr (i8, ptr @q, i64 40), align 8
  %e14 = icmp eq i64 %w14, -6148914691236517206
  %ok15 = and i1 %ok14, %e14
  %w15 = load i64, ptr getelementptr (i8, ptr @q, i64 48), align 8
  %e15 = icmp eq i64 %w15, -6148914691236517206
  %ok16 = and i1 %ok15, %e15
  %w16 = load i64, ptr getelementptr (i8, ptr @q, i64 56), align 8
  %e16 = icmp eq i64 %w16, -6148914691236517206
  %ok17 = and i1 %ok16, %e16
  %w17 = load i64, ptr getelementptr (i8, ptr @q, i64 64), align 8
  %e17 = icmp eq i64 %w17, -6148914691236517206
  %ok18 = and i1 %ok17, %e17
  call void @check(i1 %ok18, ptr @label10)
  ret void
}

define internal void @check11() {
  call void @reset()
  call void @gap(ptr @o)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @o, i64 0), align 8
  %e0 = icmp eq i64 %w0, -6148914694099828735
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @o, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914694099828734
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @o, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @o, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  %w4 = load i64, ptr getelementptr (i8, ptr @o, i64 32), align 8
  %e4 = icmp eq i64 %w4, -6148914691236517206
  %ok5 = and i1 %ok4, %e4
  %w5 = load i64, ptr getelementptr (i8, ptr @o, i64 40), align 8
  %e5 = icmp eq i64 %w5, -6148914691236517206
  %ok6 = and i1 %ok5, %e5
  %w6 = load i64, ptr getelementptr (i8, ptr @o, i64 48), align 8
  %e6 = icmp eq i64 %w6, -6148914691236517206
  %ok7 = and i1 %ok6, %e6
  %w7 = load i64, ptr getelementptr (i8, ptr @o, i64 56), align 8
  %e7 = icmp eq i64 %w7, -6148914691236517206
  %ok8 = and i1 %ok7, %e7
  %w8 = load i64, ptr getelementptr (i8, ptr @o, i64 64), align 8
  %e8 = icmp eq i64 %w8, -6148914691236517206
  %ok9 = and i1 %ok8, %e8
  %w9 = load i64, ptr getelementptr (i8, ptr @q, i64 0), align 8
  %e9 = icmp eq i64 %w9, -6148914691236517206
  %ok10 = and i1 %ok9, %e9
  %w10 = load i64, ptr getelementptr (i8, ptr @q, i64 8), align 8
  %e10 = icmp eq i64 %w10, -6148914691236517206
  %ok11 = and i1 %ok10, %e10
  %w11 = load i64, ptr getelementptr (i8, ptr @q, i64 16), align 8
  %e11 = icmp eq i64 %w11, -6148914691236517206
  %ok12 = and i1 %ok11, %e11
  %w12 = load i64, ptr getelementptr (i8, ptr @q, i64 24), align 8
  %e12 = icmp eq i64 %w12, -6148914691236517206
  %ok13 = and i1 %ok12, %e12
  %w13 = load i64, ptr getelementptr (i8, ptr @q, i64 32), align 8
  %e13 = icmp eq i64 %w13, -6148914691236517206
  %ok14 = and i1 %ok13, %e13
  %w14 = load i64, ptr getelementptr (i8, ptr @q, i64 40), align 8
  %e14 = icmp eq i64 %w14, -6148914691236517206
  %ok15 = and i1 %ok14, %e14
  %w15 = load i64, ptr getelementptr (i8, ptr @q, i64 48), align 8
  %e15 = icmp eq i64 %w15, -6148914691236517206
  %ok16 = and i1 %ok15, %e15
  %w16 = load i64, ptr getelementptr (i8, ptr @q, i64 56), align 8
  %e16 = icmp eq i64 %w16, -6148914691236517206
  %ok17 = and i1 %ok16, %e16
  %w17 = load i64, ptr getelementptr (i8, ptr @q, i64 64), align 8
  %e17 = icmp eq i64 %w17, -6148914691236517206
  %ok18 = and i1 %ok17, %e17
  call void @check(i1 %ok18, ptr @label11)
  ret void
}

define i32 @main() {
  call void @check0()
  call void @check1()
  call void @check2()
  call void @check3()
  call void @check4()
  call void @check5()
  call void @check6()
  call void @check7()
  call void @check8()
  call void @check9()
  call void @check10()
  call void @check11()
  %n = load i32, ptr @failures
  ret i32 %n
}
