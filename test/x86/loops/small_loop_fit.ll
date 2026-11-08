target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare double @llvm.fma.f64(double, double, double)

define void @indexed_dot_rows(ptr %indices, ptr %x, ptr %values, ptr %out, i64 %rows, i64 %count) #0 {
entry:
  %empty = icmp eq i64 %rows, 0
  br i1 %empty, label %exit, label %row
row:
  %r = phi i64 [0, %entry], [%rn, %end]
  br label %dot
dot:
  %i = phi i64 [0, %row], [%in, %dot]
  %left = phi i64 [%count, %row], [%ln, %dot]
  %sum = phi double [0.0, %row], [%s, %dot]
  %p = getelementptr i32, ptr %indices, i64 %i
  %j = load i32, ptr %p
  %wide = sext i32 %j to i64
  %q = getelementptr double, ptr %x, i64 %wide
  %a = load double, ptr %q
  %vp = getelementptr double, ptr %values, i64 %i
  %v = load double, ptr %vp
  %s = call double @llvm.fma.f64(double %a, double %v, double %sum)
  %in = add i64 %i, 1
  %ln = add i64 %left, -1
  %again = icmp ne i64 %ln, 0
  br i1 %again, label %dot, label %end
end:
  %op = getelementptr double, ptr %out, i64 %r
  store double %s, ptr %op
  %rn = add i64 %r, 1
  %more = icmp ne i64 %rn, %rows
  br i1 %more, label %row, label %exit
exit:
  ret void
}
define void @wide_dot_rows(ptr %indices, ptr %x, ptr %values, ptr %out, i64 %rows, i64 %count) #0 {
entry:
  %empty = icmp eq i64 %rows, 0
  br i1 %empty, label %exit, label %row
row:
  %r = phi i64 [0, %entry], [%rn, %end]
  br label %dot
dot:
  %i = phi i64 [0, %row], [%in, %dot]
  %left = phi i64 [%count, %row], [%ln, %dot]
  %sum = phi double [0.0, %row], [%s, %dot]
  %p = getelementptr i32, ptr %indices, i64 %i
  %j = load i32, ptr %p
  %wide = sext i32 %j to i64
  %q = getelementptr double, ptr %x, i64 %wide
  %a = load double, ptr %q
  %vp = getelementptr double, ptr %values, i64 %i
  %v = load double, ptr %vp
  %s0 = call double @llvm.fma.f64(double %a, double %v, double %sum)
  %s = call double @llvm.fma.f64(double %a, double %v, double %s0)
  %in = add i64 %i, 1
  %ln = add i64 %left, -1
  %again = icmp ne i64 %ln, 0
  br i1 %again, label %dot, label %end
end:
  %op = getelementptr double, ptr %out, i64 %r
  store double %s, ptr %op
  %rn = add i64 %r, 1
  %more = icmp ne i64 %rn, %rows
  br i1 %more, label %row, label %exit
exit:
  ret void
}
define void @size_dot_rows(ptr %indices, ptr %x, ptr %values, ptr %out, i64 %rows, i64 %count) #1 {
entry:
  %empty = icmp eq i64 %rows, 0
  br i1 %empty, label %exit, label %row
row:
  %r = phi i64 [0, %entry], [%rn, %end]
  br label %dot
dot:
  %i = phi i64 [0, %row], [%in, %dot]
  %left = phi i64 [%count, %row], [%ln, %dot]
  %sum = phi double [0.0, %row], [%s, %dot]
  %p = getelementptr i32, ptr %indices, i64 %i
  %j = load i32, ptr %p
  %wide = sext i32 %j to i64
  %q = getelementptr double, ptr %x, i64 %wide
  %a = load double, ptr %q
  %vp = getelementptr double, ptr %values, i64 %i
  %v = load double, ptr %vp
  %s = call double @llvm.fma.f64(double %a, double %v, double %sum)
  %in = add i64 %i, 1
  %ln = add i64 %left, -1
  %again = icmp ne i64 %ln, 0
  br i1 %again, label %dot, label %end
end:
  %op = getelementptr double, ptr %out, i64 %r
  store double %s, ptr %op
  %rn = add i64 %r, 1
  %more = icmp ne i64 %rn, %rows
  br i1 %more, label %row, label %exit
exit:
  ret void
}
define void @direct_dot_rows(ptr %indices, ptr %x, ptr %values, ptr %out, i64 %rows, i64 %count) #0 {
entry:
  %empty = icmp eq i64 %rows, 0
  br i1 %empty, label %exit, label %row
row:
  %r = phi i64 [0, %entry], [%rn, %end]
  br label %dot
dot:
  %i = phi i64 [0, %row], [%in, %dot]
  %left = phi i64 [%count, %row], [%ln, %dot]
  %sum = phi double [0.0, %row], [%s, %dot]
  %p = getelementptr i32, ptr %indices, i64 %i
  %wide = add i64 %i, 0
  %q = getelementptr double, ptr %x, i64 %wide
  %a = load double, ptr %q
  %vp = getelementptr double, ptr %values, i64 %i
  %v = load double, ptr %vp
  %s = call double @llvm.fma.f64(double %a, double %v, double %sum)
  %in = add i64 %i, 1
  %ln = add i64 %left, -1
  %again = icmp ne i64 %ln, 0
  br i1 %again, label %dot, label %end
end:
  %op = getelementptr double, ptr %out, i64 %r
  store double %s, ptr %op
  %rn = add i64 %r, 1
  %more = icmp ne i64 %rn, %rows
  br i1 %more, label %row, label %exit
exit:
  ret void
}
attributes #0 = { "target-features"="+avx2,+fma" }
attributes #1 = { optsize "target-features"="+avx2,+fma" }

define void @tiny_sum_rows(ptr %in, ptr %out, i64 %rows, i64 %count) #0 {
entry:
  br label %row
row:
  %r = phi i64 [0, %entry], [%rn, %end]
  br label %sum
sum:
  %i = phi i64 [0, %row], [%inext, %sum]
  %acc = phi i64 [0, %row], [%a, %sum]
  %p = getelementptr i64, ptr %in, i64 %i
  %v = load volatile i64, ptr %p
  %a = add i64 %v, %acc
  %inext = add i64 %i, 1
  %again = icmp ne i64 %inext, %count
  br i1 %again, label %sum, label %end
end:
  %q = getelementptr i64, ptr %out, i64 %r
  store i64 %a, ptr %q
  %rn = add i64 %r, 1
  %more = icmp ne i64 %rn, %rows
  br i1 %more, label %row, label %exit
exit:
  ret void
}
