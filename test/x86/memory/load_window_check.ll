; Scalar oracle caches all input lanes before an aliased packed write.
; Compare source/output buffers and canaries byte for byte.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@actual = internal global [514 x i8] zeroinitializer
@expected = internal global [514 x i8] zeroinitializer
@failures = internal global i32 0
@label = private constant [20 x i8] c"shifted load window\00"
declare i32 @puts(ptr)
declare void @shifted_window_f64(ptr, ptr, i64)
declare void @shifted_window_f32(ptr, ptr, i64)

define internal void @check(i1 %ok) {
entry:
  br i1 %ok, label %done, label %bad
bad:
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  %unused = call i32 @puts(ptr @label)
  br label %done
done:
  ret void
}

define internal void @reset() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = getelementptr i8, ptr @actual, i64 %i
  %b = getelementptr i8, ptr @expected, i64 %i
  store i8 -91, ptr %a
  store i8 -91, ptr %b
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 514
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @compare() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = getelementptr i8, ptr @actual, i64 %i
  %b = getelementptr i8, ptr @expected, i64 %i
  %av = load i8, ptr %a
  %bv = load i8, ptr %b
  %eq = icmp eq i8 %av, %bv
  call void @check(i1 %eq)
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 514
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @fill_f64(ptr %base, i32 %seed) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %small = trunc i64 %i to i32
  %varied = xor i32 %seed, %small
  %masked = and i32 %varied, 15
  %signed = sub i32 %masked, 7
  %number = sitofp i32 %signed to double
  %p = getelementptr double, ptr %base, i64 %i
  store double %number, ptr %p, align 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @reference_f64(ptr %base, ptr %out, i64 %index) {
entry:
  %cache = alloca [4 x double], align 8
  %p = getelementptr double, ptr %base, i64 %index
  %prior = getelementptr double, ptr %p, i64 -2
  %written = getelementptr double, ptr %p, i64 -1
  %nextp = getelementptr double, ptr %p, i64 1
  %old = load double, ptr %p, align 1
  %factor = load double, ptr %prior, align 1
  %update = fmul double %old, %factor
  store double %update, ptr %written, align 1
  br label %read
read:
  %i = phi i64 [0, %entry], [%ni, %read]
  %src = getelementptr double, ptr %nextp, i64 %i
  %dst = getelementptr double, ptr %cache, i64 %i
  %value = load double, ptr %src, align 1
  store double %value, ptr %dst, align 1
  %ni = add i64 %i, 1
  %more = icmp ult i64 %ni, 4
  br i1 %more, label %read, label %start
start:
  br label %write
write:
  %j = phi i64 [0, %start], [%nj, %emit]
  %fp = getelementptr double, ptr %cache, i64 %j
  %f = load double, ptr %fp, align 1
  %first = icmp eq i64 %j, 0
  br i1 %first, label %prefix, label %body
prefix:
  br label %emit
body:
  %previous = sub i64 %j, 1
  %bp = getelementptr double, ptr %cache, i64 %previous
  %b = load double, ptr %bp, align 1
  br label %emit
emit:
  %term = phi double [%old, %prefix], [%b, %body]
  %result = fmul double %f, %term
  %op = getelementptr double, ptr %out, i64 %j
  store double %result, ptr %op, align 1
  %nj = add i64 %j, 1
  %keep = icmp ult i64 %nj, 4
  br i1 %keep, label %write, label %done
done:
  ret void
}

define internal void @fill_f32(ptr %base, i32 %seed) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %small = trunc i64 %i to i32
  %varied = xor i32 %seed, %small
  %masked = and i32 %varied, 15
  %signed = sub i32 %masked, 7
  %number = sitofp i32 %signed to float
  %p = getelementptr float, ptr %base, i64 %i
  store float %number, ptr %p, align 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @reference_f32(ptr %base, ptr %out, i64 %index) {
entry:
  %cache = alloca [4 x float], align 8
  %p = getelementptr float, ptr %base, i64 %index
  %prior = getelementptr float, ptr %p, i64 -2
  %written = getelementptr float, ptr %p, i64 -1
  %nextp = getelementptr float, ptr %p, i64 1
  %old = load float, ptr %p, align 1
  %factor = load float, ptr %prior, align 1
  %update = fmul float %old, %factor
  store float %update, ptr %written, align 1
  br label %read
read:
  %i = phi i64 [0, %entry], [%ni, %read]
  %src = getelementptr float, ptr %nextp, i64 %i
  %dst = getelementptr float, ptr %cache, i64 %i
  %value = load float, ptr %src, align 1
  store float %value, ptr %dst, align 1
  %ni = add i64 %i, 1
  %more = icmp ult i64 %ni, 4
  br i1 %more, label %read, label %start
start:
  br label %write
write:
  %j = phi i64 [0, %start], [%nj, %emit]
  %fp = getelementptr float, ptr %cache, i64 %j
  %f = load float, ptr %fp, align 1
  %first = icmp eq i64 %j, 0
  br i1 %first, label %prefix, label %body
prefix:
  br label %emit
body:
  %previous = sub i64 %j, 1
  %bp = getelementptr float, ptr %cache, i64 %previous
  %b = load float, ptr %bp, align 1
  br label %emit
emit:
  %term = phi float [%old, %prefix], [%b, %body]
  %result = fmul float %f, %term
  %op = getelementptr float, ptr %out, i64 %j
  store float %result, ptr %op, align 1
  %nj = add i64 %j, 1
  %keep = icmp ult i64 %nj, 4
  br i1 %keep, label %write, label %done
done:
  ret void
}

define i32 @main() {
entry:
  %basea = getelementptr i8, ptr @actual, i64 1
  %baseb = getelementptr i8, ptr @expected, i64 1
  br label %loop
loop:
  %case = phi i32 [0, %entry], [%next, %loop]
  %seed = lshr i32 %case, 2
  %small = and i32 %case, 7
  %wide = zext i32 %small to i64
  %index = add i64 %wide, 2
  %mode = and i32 %case, 3
  %m0 = icmp eq i32 %mode, 0
  %m1 = icmp eq i32 %mode, 1
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed)
  call void @fill_f64(ptr %baseb, i32 %seed)
  %samea_f64 = getelementptr double, ptr %basea, i64 %index
  %sameb_f64 = getelementptr double, ptr %baseb, i64 %index
  %shifta_f64 = getelementptr double, ptr %samea_f64, i64 1
  %shiftb_f64 = getelementptr double, ptr %sameb_f64, i64 1
  %sepa_f64 = getelementptr double, ptr %basea, i64 32
  %sepb_f64 = getelementptr double, ptr %baseb, i64 32
  %outa1_f64 = select i1 %m1, ptr %shifta_f64, ptr %sepa_f64
  %outb1_f64 = select i1 %m1, ptr %shiftb_f64, ptr %sepb_f64
  %outa_f64 = select i1 %m0, ptr %samea_f64, ptr %outa1_f64
  %outb_f64 = select i1 %m0, ptr %sameb_f64, ptr %outb1_f64
  call void @shifted_window_f64(ptr %basea, ptr %outa_f64, i64 %index)
  call void @reference_f64(ptr %baseb, ptr %outb_f64, i64 %index)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %basea, i32 %seed)
  call void @fill_f32(ptr %baseb, i32 %seed)
  %samea_f32 = getelementptr float, ptr %basea, i64 %index
  %sameb_f32 = getelementptr float, ptr %baseb, i64 %index
  %shifta_f32 = getelementptr float, ptr %samea_f32, i64 1
  %shiftb_f32 = getelementptr float, ptr %sameb_f32, i64 1
  %sepa_f32 = getelementptr float, ptr %basea, i64 32
  %sepb_f32 = getelementptr float, ptr %baseb, i64 32
  %outa1_f32 = select i1 %m1, ptr %shifta_f32, ptr %sepa_f32
  %outb1_f32 = select i1 %m1, ptr %shiftb_f32, ptr %sepb_f32
  %outa_f32 = select i1 %m0, ptr %samea_f32, ptr %outa1_f32
  %outb_f32 = select i1 %m0, ptr %sameb_f32, ptr %outb1_f32
  call void @shifted_window_f32(ptr %basea, ptr %outa_f32, i64 %index)
  call void @reference_f32(ptr %baseb, ptr %outb_f32, i64 %index)
  call void @compare()
  %next = add i32 %case, 1
  %more = icmp ult i32 %next, 128
  br i1 %more, label %loop, label %done
done:
  %result = load i32, ptr @failures
  ret i32 %result
}
