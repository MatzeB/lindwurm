target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@real_seen = global double 0.0
@imag_seen = global double 0.0
@failure = private constant [20 x i8] c"call argument order\00"
declare i32 @puts(ptr)
declare double @call_pair(double, double, double, double, ptr)
declare double @call_pair_dependent(double, double)
declare double @call_pair_loads(ptr, ptr)
declare double @call_pair_shared(double, double)

define double @observe_pair(double %real, double %imag) {
  store volatile double %real, ptr @real_seen
  store volatile double %imag, ptr @imag_seen
  %r = fsub double %real, %imag
  ret double %r
}

define i32 @check(i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %ignored = call i32 @puts(ptr @failure)
  %more = add i32 %failures, 1
  ret i32 %more
pass:
  ret i32 %failures
}

define i32 @main() {
  %out = alloca [2 x double]
  %r = call double @call_pair(double 1.0, double 2.0, double 4.0, double 8.0, ptr %out)
  %ok = fcmp oeq double %r, -9.0
  %f0 = call i32 @check(i1 %ok, i32 0)
  %real = load volatile double, ptr @real_seen
  %imag = load volatile double, ptr @imag_seen
  %rok = fcmp oeq double %real, 3.0
  %iok = fcmp oeq double %imag, 12.0
  %both = and i1 %rok, %iok
  %f1 = call i32 @check(i1 %both, i32 %f0)
  %savedreal = load volatile double, ptr %out
  %next = getelementptr double, ptr %out, i64 1
  %savedimag = load volatile double, ptr %next
  %srok = fcmp oeq double %savedreal, 3.0
  %siok = fcmp oeq double %savedimag, 12.0
  %savedok = and i1 %srok, %siok
  %f2 = call i32 @check(i1 %savedok, i32 %f1)
  %dep = call double @call_pair_dependent(double 4.0, double 2.0)
  %depok = fcmp oeq double %dep, 18.0
  %f3 = call i32 @check(i1 %depok, i32 %f2)
  %loads = call double @call_pair_loads(ptr %out, ptr %next)
  %loadsok = fcmp oeq double %loads, 9.0
  %f4 = call i32 @check(i1 %loadsok, i32 %f3)
  %shared = call double @call_pair_shared(double 4.0, double 2.0)
  %sharedok = fcmp oeq double %shared, 0.0
  %f5 = call i32 @check(i1 %sharedok, i32 %f4)
  ret i32 %f5
}
