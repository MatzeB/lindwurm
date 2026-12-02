; Execution checker compiled by cg_test.py, independently of the tested module.
; A failed check prints its name; main returns the number of failures.
; The reference converts with the signed conversion only: directly below
; 2**63, and above it from (x >> 1) | (x & 1), doubled, which keeps the
; rounding of the halved value exact.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)
declare double @u64_to_double(i64)
declare double @u64_to_double_avx(i64)

@sse2 = private constant [5 x i8] c"sse2\00"
@avx = private constant [4 x i8] c"avx\00"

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

define internal double @reference(i64 %x) {
entry:
  %negative = icmp slt i64 %x, 0
  br i1 %negative, label %large, label %small
small:
  %s = sitofp i64 %x to double
  ret double %s
large:
  %half = lshr i64 %x, 1
  %sticky = and i64 %x, 1
  %rounded = or i64 %half, %sticky
  %h = sitofp i64 %rounded to double
  %l = fadd double %h, %h
  ret double %l
}

define internal void @compare(i64 %x, i1 %avx) {
entry:
  %expected = call double @reference(i64 %x)
  %e = bitcast double %expected to i64
  %a = call double @u64_to_double(i64 %x)
  %ab = bitcast double %a to i64
  %ok = icmp eq i64 %ab, %e
  call void @check(i1 %ok, ptr @sse2)
  br i1 %avx, label %vex, label %done
vex:
  %b = call double @u64_to_double_avx(i64 %x)
  %bb = bitcast double %b to i64
  %ok2 = icmp eq i64 %bb, %e
  call void @check(i1 %ok2, ptr @avx)
  br label %done
done:
  ret void
}

@edges = internal constant [16 x i64] [i64 0, i64 1, i64 4503599627370495, i64 4503599627370496, i64 9007199254740991, i64 9007199254740993, i64 9007199254740995, i64 9223372036854775807, i64 -9223372036854775808, i64 -9223372036854775807, i64 -9223372036854774785, i64 -9223372036854774784, i64 -9223372036854774783, i64 -2049, i64 -1025, i64 -1]

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %avx = icmp sgt i32 %argc, 1
  br label %edge
edge:
  %i = phi i64 [ 0, %entry ], [ %i.next, %edge ]
  %addr = getelementptr [16 x i64], ptr @edges, i64 0, i64 %i
  %x = load i64, ptr %addr
  call void @compare(i64 %x, i1 %avx)
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 16
  br i1 %more, label %edge, label %random
random:
  %j = phi i64 [ 0, %edge ], [ %j.next, %random ]
  %seed = phi i64 [ 88172645463325252, %edge ], [ %s3, %random ]
  %t1 = shl i64 %seed, 13
  %s1 = xor i64 %seed, %t1
  %t2 = lshr i64 %s1, 7
  %s2 = xor i64 %s1, %t2
  %t3 = shl i64 %s2, 17
  %s3 = xor i64 %s2, %t3
  %shift = and i64 %s3, 63
  %value = lshr i64 %s3, %shift
  call void @compare(i64 %s3, i1 %avx)
  call void @compare(i64 %value, i1 %avx)
  %j.next = add i64 %j, 1
  %again = icmp ult i64 %j.next, 200000
  br i1 %again, label %random, label %exit
exit:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
