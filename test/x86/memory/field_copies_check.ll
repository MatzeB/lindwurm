; Runtime checks of test/x86/memory/field_copies.ll: the 32 bytes of the
; target after each copy from a patterned source, the target filled with
; 0xaa before, and a copy within one buffer whose first store writes the
; second source field. The exit status is the number of failures; each
; failure prints its name.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@s = internal global [32 x i8] [i8 11, i8 48, i8 85, i8 122, i8 -97, i8 -60, i8 -23, i8 14, i8 51, i8 88, i8 125, i8 -94, i8 -57, i8 -20, i8 17, i8 54, i8 91, i8 -128, i8 -91, i8 -54, i8 -17, i8 20, i8 57, i8 94, i8 -125, i8 -88, i8 -51, i8 -14, i8 23, i8 60, i8 97, i8 -122], align 16
@d = internal global [32 x i8] zeroinitializer, align 16
@m = internal global [3 x i32] zeroinitializer, align 4
@failures = internal global i32 0

declare i32 @puts(ptr)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
declare void @pointers(ptr, ptr)
declare void @interleaved(ptr, ptr)
declare void @doubles(ptr, ptr)
declare void @high_first(ptr, ptr)
declare void @words(ptr, ptr)
declare void @interleaved_aliased(ptr, ptr)
declare void @crossed(ptr, ptr)
declare i32 @value_used(ptr, ptr)
declare void @mixed_types(ptr, ptr)
declare void @volatile_load(ptr, ptr)
declare void @gap(ptr, ptr)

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

@label0 = private constant [9 x i8] c"pointers\00"
@label1 = private constant [12 x i8] c"interleaved\00"
@label2 = private constant [8 x i8] c"doubles\00"
@label3 = private constant [21 x i8] c"high_first unaligned\00"
@label4 = private constant [6 x i8] c"words\00"
@label5 = private constant [26 x i8] c"interleaved_aliased apart\00"
@label6 = private constant [8 x i8] c"crossed\00"
@label7 = private constant [11 x i8] c"value_used\00"
@label8 = private constant [12 x i8] c"mixed_types\00"
@label9 = private constant [14 x i8] c"volatile_load\00"
@label10 = private constant [4 x i8] c"gap\00"
@label_overlap = private constant [28 x i8] c"interleaved_aliased overlap\00"
define internal void @check0() {
  call void @llvm.memset.p0.i64(ptr @d, i8 -86, i64 32, i1 false)
  call void @pointers(ptr @d, ptr @s)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @d, i64 0), align 8
  %e0 = icmp eq i64 %w0, 1074606175335821323
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @d, i64 8), align 8
  %e1 = icmp eq i64 %w1, 3896155494820960307
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @d, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @d, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  call void @check(i1 %ok4, ptr @label0)
  ret void
}

define internal void @check1() {
  call void @llvm.memset.p0.i64(ptr @d, i8 -86, i64 32, i1 false)
  call void @interleaved(ptr @d, ptr @s)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @d, i64 0), align 8
  %e0 = icmp eq i64 %w0, 1074606175335821323
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @d, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @d, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @d, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  call void @check(i1 %ok4, ptr @label1)
  ret void
}

define internal void @check2() {
  call void @llvm.memset.p0.i64(ptr @d, i8 -86, i64 32, i1 false)
  call void @doubles(ptr @d, ptr @s)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @d, i64 0), align 8
  %e0 = icmp eq i64 %w0, 1074606175335821323
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @d, i64 8), align 8
  %e1 = icmp eq i64 %w1, 3896155494820960307
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @d, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @d, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  call void @check(i1 %ok4, ptr @label2)
  ret void
}

define internal void @check3() {
  call void @llvm.memset.p0.i64(ptr @d, i8 -86, i64 32, i1 false)
  call void @high_first(ptr getelementptr (i8, ptr @d, i64 1), ptr getelementptr (i8, ptr @s, i64 3))
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @d, i64 0), align 8
  %e0 = icmp eq i64 %w0, 6355439896338856618
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @d, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517251
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @d, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @d, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  call void @check(i1 %ok4, ptr @label3)
  ret void
}

define internal void @check4() {
  call void @llvm.memset.p0.i64(ptr @d, i8 -86, i64 32, i1 false)
  call void @words(ptr @d, ptr @s)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @d, i64 0), align 8
  %e0 = icmp eq i64 %w0, 1074606175335821323
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @d, i64 8), align 8
  %e1 = icmp eq i64 %w1, 3896155494820960307
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @d, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @d, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  call void @check(i1 %ok4, ptr @label4)
  ret void
}

define internal void @check5() {
  call void @llvm.memset.p0.i64(ptr @d, i8 -86, i64 32, i1 false)
  call void @interleaved_aliased(ptr @d, ptr @s)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @d, i64 0), align 8
  %e0 = icmp eq i64 %w0, 1074606175335821323
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @d, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @d, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @d, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  call void @check(i1 %ok4, ptr @label5)
  ret void
}

define internal void @check6() {
  call void @llvm.memset.p0.i64(ptr @d, i8 -86, i64 32, i1 false)
  call void @crossed(ptr @d, ptr @s)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @d, i64 0), align 8
  %e0 = icmp eq i64 %w0, 8815004669700588703
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @d, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @d, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @d, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  call void @check(i1 %ok4, ptr @label6)
  ret void
}

define internal void @check7() {
  call void @llvm.memset.p0.i64(ptr @d, i8 -86, i64 32, i1 false)
  %r = call i32 @value_used(ptr @d, ptr @s)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @d, i64 0), align 8
  %e0 = icmp eq i64 %w0, 1074606175335821323
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @d, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @d, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @d, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  call void @check(i1 %ok4, ptr @label7)
  ret void
}

define internal void @check8() {
  call void @llvm.memset.p0.i64(ptr @d, i8 -86, i64 32, i1 false)
  call void @mixed_types(ptr @d, ptr @s)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @d, i64 0), align 8
  %e0 = icmp eq i64 %w0, 1074606175335821323
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @d, i64 8), align 8
  %e1 = icmp eq i64 %w1, 3896155494820960307
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @d, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @d, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  call void @check(i1 %ok4, ptr @label8)
  ret void
}

define internal void @check9() {
  call void @llvm.memset.p0.i64(ptr @d, i8 -86, i64 32, i1 false)
  call void @volatile_load(ptr @d, ptr @s)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @d, i64 0), align 8
  %e0 = icmp eq i64 %w0, 1074606175335821323
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @d, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @d, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @d, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  call void @check(i1 %ok4, ptr @label9)
  ret void
}

define internal void @check10() {
  call void @llvm.memset.p0.i64(ptr @d, i8 -86, i64 32, i1 false)
  call void @gap(ptr @d, ptr @s)
  %ok0 = icmp eq i1 true, true
  %w0 = load i64, ptr getelementptr (i8, ptr @d, i64 0), align 8
  %e0 = icmp eq i64 %w0, -6738132489357414389
  %ok1 = and i1 %ok0, %e0
  %w1 = load i64, ptr getelementptr (i8, ptr @d, i64 8), align 8
  %e1 = icmp eq i64 %w1, -6148914691236517206
  %ok2 = and i1 %ok1, %e1
  %w2 = load i64, ptr getelementptr (i8, ptr @d, i64 16), align 8
  %e2 = icmp eq i64 %w2, -6148914691236517206
  %ok3 = and i1 %ok2, %e2
  %w3 = load i64, ptr getelementptr (i8, ptr @d, i64 24), align 8
  %e3 = icmp eq i64 %w3, -6148914691236517206
  %ok4 = and i1 %ok3, %e3
  call void @check(i1 %ok4, ptr @label10)
  ret void
}

define internal void @check_overlap() {
  store i32 1, ptr @m, align 4
  store i32 2, ptr getelementptr (i8, ptr @m, i64 4), align 4
  store i32 3, ptr getelementptr (i8, ptr @m, i64 8), align 4
  call void @interleaved_aliased(ptr getelementptr (i8, ptr @m, i64 4), ptr @m)
  %a = load i32, ptr @m, align 4
  %b = load i32, ptr getelementptr (i8, ptr @m, i64 4), align 4
  %c = load i32, ptr getelementptr (i8, ptr @m, i64 8), align 4
  %ea = icmp eq i32 %a, 1
  %eb = icmp eq i32 %b, 1
  %ec = icmp eq i32 %c, 1
  %ab = and i1 %ea, %eb
  %ok = and i1 %ab, %ec
  call void @check(i1 %ok, ptr @label_overlap)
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
  call void @check_overlap()
  %n = load i32, ptr @failures
  ret i32 %n
}
