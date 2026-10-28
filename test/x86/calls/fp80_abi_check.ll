target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@failures = internal global i32 0
@name = private constant [9 x i8] c"fp80.abi\00"
declare i32 @puts(ptr)
declare {x86_fp80, i64} @mixed_return80(x86_fp80)
declare x86_fp80 @independent_calls80(x86_fp80)
declare i32 @invoke_check80(i1)
declare i1 @discard80(x86_fp80)
declare {x86_fp80, x86_fp80} @invoke_pair80(x86_fp80, x86_fp80)
declare x86_fp80 @invoke_phi80(i1, x86_fp80)
declare x86_fp80 @variadic80(i32, ...)
declare x86_fp80 @identity80(x86_fp80)
declare x86_fp80 @sum80(x86_fp80, x86_fp80)
declare x86_fp80 @calls80(x86_fp80)
declare {x86_fp80, x86_fp80} @pair80(x86_fp80, x86_fp80)
declare {double, double, double, double} @quad80(double, double, double, double)
declare {x86_fp80, x86_fp80, x86_fp80} @memory80(x86_fp80)
declare double @sine80(double)
declare x86_fp80 @fused80(x86_fp80, x86_fp80, x86_fp80)
declare x86_fp80 @remainder80(x86_fp80, x86_fp80)
declare x86_fp80 @mixed80(i64, i64, i64, i64, i64, i64, i64, x86_fp80, i32, x86_fp80)

define i1 @stack_empty() noinline {
  %buffer = alloca [512 x i8], align 16
  call void asm sideeffect "fxsave ($0)", "r,~{memory}"(ptr %buffer)
  %tagp = getelementptr i8, ptr %buffer, i64 4
  %tag = load i8, ptr %tagp
  %empty = icmp eq i8 %tag, 0
  ret i1 %empty
}
define internal void @check(i1 %ok) {
  br i1 %ok, label %done, label %bad
bad:
  %ignored = call i32 @puts(ptr @name)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}
define i32 @main() {
  %mixedret = call {x86_fp80, i64} @mixed_return80(x86_fp80 0xK40008000000000000000)
  %retfp = extractvalue {x86_fp80, i64} %mixedret, 0
  %retint = extractvalue {x86_fp80, i64} %mixedret, 1
  %retfpok = fcmp oeq x86_fp80 %retfp, 0xK40008000000000000000
  %retintok = icmp eq i64 %retint, 2
  %retok = and i1 %retfpok, %retintok
  call void @check(i1 %retok)
  %independent = call x86_fp80 @independent_calls80(x86_fp80 0xK00000000000000000000)
  %indok = fcmp oeq x86_fp80 %independent, 0xK00000000000000000000
  call void @check(i1 %indok)
  %id = call x86_fp80 @identity80(x86_fp80 0xK403E8000000000000001)
  %idok = fcmp oeq x86_fp80 %id, 0xK403E8000000000000001
  call void @check(i1 %idok)
  %sum = call x86_fp80 @sum80(x86_fp80 0xK403E8000000000000000, x86_fp80 0xK3FFF8000000000000000)
  %sumok = fcmp oeq x86_fp80 %sum, 0xK403E8000000000000001
  call void @check(i1 %sumok)
  %calls = call x86_fp80 @calls80(x86_fp80 0xK403E8000000000000000)
  %callsok = fcmp oeq x86_fp80 %calls, 0xK403E8000000000000001
  call void @check(i1 %callsok)
  %pair = call {x86_fp80, x86_fp80} @pair80(x86_fp80 0xK403E8000000000000001, x86_fp80 0xK3FFF8000000000000000)
  %p0 = extractvalue {x86_fp80, x86_fp80} %pair, 0
  %p1 = extractvalue {x86_fp80, x86_fp80} %pair, 1
  %p0ok = fcmp oeq x86_fp80 %p0, 0xK403E8000000000000001
  %p1ok = fcmp oeq x86_fp80 %p1, 0xK3FFF8000000000000000
  %pair_ok = and i1 %p0ok, %p1ok
  call void @check(i1 %pair_ok)
  %quad = call {double, double, double, double} @quad80(double 1.0, double 2.0, double 3.0, double 4.0)
  %q0 = extractvalue {double, double, double, double} %quad, 0
  %q1 = extractvalue {double, double, double, double} %quad, 1
  %q2 = extractvalue {double, double, double, double} %quad, 2
  %q3 = extractvalue {double, double, double, double} %quad, 3
  %q0ok = fcmp oeq double %q0, 1.0
  %q1ok = fcmp oeq double %q1, 2.0
  %q2ok = fcmp oeq double %q2, 3.0
  %q3ok = fcmp oeq double %q3, 4.0
  %q01 = and i1 %q0ok, %q1ok
  %q23 = and i1 %q2ok, %q3ok
  %quadok = and i1 %q01, %q23
  call void @check(i1 %quadok)
  %memory = call {x86_fp80, x86_fp80, x86_fp80} @memory80(x86_fp80 0xK403E8000000000000000)
  %m0 = extractvalue {x86_fp80, x86_fp80, x86_fp80} %memory, 0
  %m1 = extractvalue {x86_fp80, x86_fp80, x86_fp80} %memory, 1
  %m2 = extractvalue {x86_fp80, x86_fp80, x86_fp80} %memory, 2
  %m0ok = fcmp oeq x86_fp80 %m0, 0xK403E8000000000000000
  %m1ok = fcmp oeq x86_fp80 %m1, 0xK403E8000000000000001
  %m2ok = fcmp oeq x86_fp80 %m2, 0xK403E8000000000000002
  %m01 = and i1 %m0ok, %m1ok
  %memok = and i1 %m01, %m2ok
  call void @check(i1 %memok)
  %sine = call double @sine80(double 0.0)
  %sinok = fcmp oeq double %sine, 0.0
  call void @check(i1 %sinok)
  %fused = call x86_fp80 @fused80(x86_fp80 0xK401F8000000080000000, x86_fp80 0xK401F8000000080000000, x86_fp80 0xKC03F8000000100000000)
  %fusedok = fcmp oeq x86_fp80 %fused, 0xK3FFF8000000000000000
  call void @check(i1 %fusedok)
  %remainder = call x86_fp80 @remainder80(x86_fp80 0xK403E8000000000000002, x86_fp80 0xK4000C000000000000000)
  %remok = fcmp oeq x86_fp80 %remainder, 0xK3FFF8000000000000000
  call void @check(i1 %remok)
  %mixed = call x86_fp80 @mixed80(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, x86_fp80 0xK403E8000000000000000, i32 3, x86_fp80 0xK3FFF8000000000000000)
  %mixedok = fcmp oeq x86_fp80 %mixed, 0xK403E800000000000000B
  call void @check(i1 %mixedok)
  %va = call x86_fp80 (i32, ...) @variadic80(i32 1, x86_fp80 0xK403E8000000000000000, x86_fp80 0xK3FFF8000000000000000)
  %vaok = fcmp oeq x86_fp80 %va, 0xK403E8000000000000001
  call void @check(i1 %vaok)
  %empty = call i1 @stack_empty()
  call void @check(i1 %empty)
  %normal = call i32 @invoke_check80(i1 false)
  %normalok = icmp eq i32 %normal, 0
  call void @check(i1 %normalok)
  %caught = call i32 @invoke_check80(i1 true)
  %caughtok = icmp eq i32 %caught, 0
  call void @check(i1 %caughtok)
  %ipair = call {x86_fp80, x86_fp80} @invoke_pair80(x86_fp80 0xK403E8000000000000001, x86_fp80 0xK3FFF8000000000000000)
  %ip0 = extractvalue {x86_fp80, x86_fp80} %ipair, 0
  %ip1 = extractvalue {x86_fp80, x86_fp80} %ipair, 1
  %ip0ok = fcmp oeq x86_fp80 %ip0, 0xK403E8000000000000001
  %ip1ok = fcmp oeq x86_fp80 %ip1, 0xK3FFF8000000000000000
  %ipairok = and i1 %ip0ok, %ip1ok
  call void @check(i1 %ipairok)
  %phi = call x86_fp80 @invoke_phi80(i1 true, x86_fp80 0xK403E8000000000000001)
  %phiok = fcmp oeq x86_fp80 %phi, 0xK403E8000000000000001
  call void @check(i1 %phiok)
  %discarded = call i1 @discard80(x86_fp80 0xK403E8000000000000001)
  call void @check(i1 %discarded)
  %encoded = alloca [16 x i8], align 16
  %negative_zero = call x86_fp80 @identity80(x86_fp80 0xK80000000000000000000)
  store x86_fp80 %negative_zero, ptr %encoded, align 16
  %exponent_address = getelementptr i8, ptr %encoded, i64 8
  %zero_exponent = load i16, ptr %exponent_address
  %negative_ok = icmp eq i16 %zero_exponent, -32768
  call void @check(i1 %negative_ok)
  %nan = call x86_fp80 @identity80(x86_fp80 0xKFFFFC00000000000007B)
  store x86_fp80 %nan, ptr %encoded, align 16
  %nan_bits = load i64, ptr %encoded
  %nan_exponent = load i16, ptr %exponent_address
  %nan_bits_ok = icmp eq i64 %nan_bits, -4611686018427387781
  %nan_exp_ok = icmp eq i16 %nan_exponent, -1
  %nan_ok = and i1 %nan_bits_ok, %nan_exp_ok
  call void @check(i1 %nan_ok)
  %large = call x86_fp80 @identity80(x86_fp80 0xK6EDF8000000000000000)
  %large_ok = fcmp oeq x86_fp80 %large, 0xK6EDF8000000000000000
  call void @check(i1 %large_ok)
  %status = load i32, ptr @failures
  ret i32 %status
}
