; The vectorizer's early exit joins two exit tests with an `or`: whether any
; lane matched, and whether the counter reached the end. Strength reduction
; makes the counter's compare a post-increment use all the same, as LLVM's
; OptimizeLoopTermCond() does for a compare that is the branch condition, so
; the old and the incremented counter are not live together. The exit
; block reads the counter too. A compare of the counter before its
; increment stays one, as with llc.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@data = global [64 x double] zeroinitializer, align 32

declare i64 @llvm.experimental.cttz.elts.i64.v4i1(<4 x i1>, i1)
declare i32 @puts(ptr)

; The index of the first element of @data above %t, or -1.
define i64 @first_above(double %t) #0 {
entry:
  %head = insertelement <4 x double> poison, double %t, i64 0
  %splat = shufflevector <4 x double> %head, <4 x double> poison, <4 x i32> zeroinitializer
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %p = getelementptr inbounds double, ptr @data, i64 %i
  %v = load <4 x double>, ptr %p, align 32
  %m = fcmp ogt <4 x double> %v, %splat
  %i.next = add nuw i64 %i, 4
  %bits = bitcast <4 x i1> %m to i4
  %any = icmp ne i4 %bits, 0
  %end = icmp eq i64 %i.next, 64
  %stop = or i1 %any, %end
  br i1 %stop, label %exit, label %loop

exit:
  br i1 %any, label %found, label %done

found:
  %lane = call i64 @llvm.experimental.cttz.elts.i64.v4i1(<4 x i1> %m, i1 true)
  %index = add i64 %i, %lane
  br label %done

done:
  %r = phi i64 [ %index, %found ], [ -1, %exit ]
  ret i64 %r
}

; The first element of @data above %t, or -1.0: the found lane extracted at
; a variable index.
define double @value_above(double %t) #0 {
entry:
  %head = insertelement <4 x double> poison, double %t, i64 0
  %splat = shufflevector <4 x double> %head, <4 x double> poison, <4 x i32> zeroinitializer
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %p = getelementptr inbounds double, ptr @data, i64 %i
  %v = load <4 x double>, ptr %p, align 32
  %m = fcmp ogt <4 x double> %v, %splat
  %i.next = add nuw i64 %i, 4
  %bits = bitcast <4 x i1> %m to i4
  %any = icmp ne i4 %bits, 0
  %end = icmp eq i64 %i.next, 64
  %stop = or i1 %any, %end
  br i1 %stop, label %exit, label %loop

exit:
  br i1 %any, label %found, label %done

found:
  %lane = call i64 @llvm.experimental.cttz.elts.i64.v4i1(<4 x i1> %m, i1 true)
  %value = extractelement <4 x double> %v, i64 %lane
  br label %done

done:
  %r = phi double [ %value, %found ], [ -1.000000e+00, %exit ]
  ret double %r
}

; The same search one element at a time, the joined test an `and`.
define i64 @first_above_scalar(double %t) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %p = getelementptr inbounds double, ptr @data, i64 %i
  %v = load double, ptr %p, align 8
  %below = fcmp ole double %v, %t
  %i.next = add nuw i64 %i, 1
  %more = icmp ne i64 %i.next, 64
  %go = and i1 %below, %more
  br i1 %go, label %loop, label %exit

exit:
  %r = select i1 %below, i64 -1, i64 %i
  ret i64 %r
}

; The first index from %from on below %to whose element is not %x, or %to:
; the joined compare reads the counter before the increment.
define i64 @skip_equal(i64 %from, i64 %to, double %x) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ %from, %entry ], [ %i.next, %loop ]
  %p = getelementptr inbounds double, ptr @data, i64 %i
  %v = load double, ptr %p, align 8
  %same = fcmp oeq double %v, %x
  %inside = icmp slt i64 %i, %to
  %keep = and i1 %inside, %same
  %i.next = add nsw i64 %i, 1
  br i1 %keep, label %loop, label %exit

exit:
  ret i64 %i
}

@name.vector = private constant [12 x i8] c"first_above\00"
@name.scalar = private constant [19 x i8] c"first_above_scalar\00"
@name.value = private constant [12 x i8] c"value_above\00"
@name.skip = private constant [11 x i8] c"skip_equal\00"

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

; Searches for each threshold with each function: the elements are their
; indices, so the first above %t is floor(%t) + 1, or none from 63 on.
define i32 @main() {
entry:
  br label %fill

fill:
  %k = phi i64 [ 0, %entry ], [ %k.next, %fill ]
  %slot = getelementptr inbounds double, ptr @data, i64 %k
  %value = sitofp i64 %k to double
  store double %value, ptr %slot, align 8
  %k.next = add i64 %k, 1
  %filled = icmp eq i64 %k.next, 64
  br i1 %filled, label %search, label %fill

search:
  %n = phi i64 [ -1, %fill ], [ %n.next, %search ]
  %failures = phi i32 [ 0, %fill ], [ %failures.next, %search ]
  %t = sitofp i64 %n to double
  %t.half = fadd double %t, 5.000000e-01
  %expected.found = add i64 %n, 1
  %none = icmp sge i64 %n, 63
  %expected = select i1 %none, i64 -1, i64 %expected.found
  %vector = call i64 @first_above(double %t.half)
  %scalar = call i64 @first_above_scalar(double %t.half)
  %vector.ok = icmp eq i64 %vector, %expected
  %scalar.ok = icmp eq i64 %scalar, %expected
  %f0 = call i32 @check(i1 %vector.ok, ptr @name.vector)
  %f1 = call i32 @check(i1 %scalar.ok, ptr @name.scalar)
  %found.value = call double @value_above(double %t.half)
  %expected.value = sitofp i64 %expected to double
  %value.ok = fcmp oeq double %found.value, %expected.value
  %f2 = call i32 @check(i1 %value.ok, ptr @name.value)
  %f01 = add i32 %f0, %f1
  %f012 = add i32 %f01, %f2
  %failures.next = add i32 %failures, %f012
  %n.next = add i64 %n, 1
  %searched = icmp eq i64 %n.next, 65
  br i1 %searched, label %exit, label %search

exit:
  %skipped = call i64 @skip_equal(i64 5, i64 9, double 5.000000e+00)
  %skipped.ok = icmp eq i64 %skipped, 6
  %f3 = call i32 @check(i1 %skipped.ok, ptr @name.skip)
  %empty = call i64 @skip_equal(i64 7, i64 7, double 7.000000e+00)
  %empty.ok = icmp eq i64 %empty, 7
  %f4 = call i32 @check(i1 %empty.ok, ptr @name.skip)
  %f34 = add i32 %f3, %f4
  %failures.all = add i32 %failures.next, %f34
  ret i32 %failures.all
}

attributes #0 = { "target-cpu"="haswell" }
