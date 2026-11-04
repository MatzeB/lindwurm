; Explicit same-block store histories, with independent volatile oracles.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
declare double @llvm.fma.f64(double, double, double)
declare float @llvm.fma.f32(float, float, float)
@actual = internal global [1024 x i8] zeroinitializer
@expected = internal global [1024 x i8] zeroinitializer
@failures = internal global i32 0
@label = private constant [19 x i8] c"stored value check\00"
declare i32 @puts(ptr)
declare void @forward_steps_f64(ptr, ptr, i64)
declare void @forward_rows_f64(ptr, ptr, i64)
declare void @forward_unequal_f64(ptr, ptr, i64)
declare void @forward_unknown_f64(ptr, ptr, i64)
declare void @forward_partial_f64(ptr, ptr, i64)
declare void @forward_call_f64(ptr, ptr, i64)
declare void @forward_volatile_f64(ptr, ptr, i64)
declare void @forward_steps_f32(ptr, ptr, i64)
declare void @forward_rows_f32(ptr, ptr, i64)
declare void @forward_unequal_f32(ptr, ptr, i64)
declare void @forward_unknown_f32(ptr, ptr, i64)
declare void @forward_partial_f32(ptr, ptr, i64)
declare void @forward_call_f32(ptr, ptr, i64)
declare void @forward_volatile_f32(ptr, ptr, i64)
declare void @forward_raw_i8(ptr, ptr, i64)
declare void @forward_raw_i16(ptr, ptr, i64)
declare void @forward_raw_i32(ptr, ptr, i64)
declare void @forward_raw_i64(ptr, ptr, i64)
declare void @forward_raw_v4i32(ptr, ptr, i64)
declare void @forward_raw_bits64(ptr, ptr, i64)
declare void @forward_raw_bits32(ptr, ptr, i64)
declare void @forward_mixed_type(ptr, ptr, i64)

define void @forward_mutate(ptr %p) {
entry:
  store i8 12, ptr %p, align 1
  ret void
}
define internal void @check(i1 %ok) {
entry:
  br i1 %ok, label %done, label %fail
fail:
  %old = load i32, ptr @failures
  %n = add i32 %old, 1
  store i32 %n, ptr @failures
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
  %more = icmp ult i64 %next, 1024
  br i1 %more, label %loop, label %done
done:
  ret void
}
define internal void @compare() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %ap = getelementptr i8, ptr @actual, i64 %i
  %bp = getelementptr i8, ptr @expected, i64 %i
  %av = load i8, ptr %ap
  %bv = load i8, ptr %bp
  %ok = icmp eq i8 %av, %bv
  call void @check(i1 %ok)
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 1024
  br i1 %more, label %loop, label %done
done:
  ret void
}
define internal void @fill_f64(ptr %p, i64 %seed) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = add i64 %i, %seed
  %val = and i64 %sum, 15
  %v = uitofp i64 %val to double
  %dest = getelementptr double, ptr %p, i64 %i
  store double %v, ptr %dest, align 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %loop, label %done
done:
  ret void
}
define internal void @fill_f32(ptr %p, i64 %seed) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = add i64 %i, %seed
  %val = and i64 %sum, 15
  %v = uitofp i64 %val to float
  %dest = getelementptr float, ptr %p, i64 %i
  store float %v, ptr %dest, align 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %loop, label %done
done:
  ret void
}
define internal void @fill_integer(ptr %p, i64 %seed) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = add i64 %i, %seed
  %val = and i64 %sum, 15
  %v = trunc i64 %val to i32
  %dest = getelementptr i32, ptr %p, i64 %i
  store i32 %v, ptr %dest, align 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_steps_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store volatile double %r0, ptr %a, align 1
  %far = getelementptr double, ptr %a, i64 2
  store volatile double 4.0, ptr %far, align 1
  %again = getelementptr double, ptr %a, i64 0
  %reloaded = load volatile double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store volatile double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_rows_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store volatile double %r0, ptr %a, align 1
  %again = getelementptr double, ptr %b, i64 -4
  %reloaded = load volatile double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store volatile double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_unequal_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store volatile double %r0, ptr %a, align 1
  %again = getelementptr double, ptr %b, i64 -4
  %reloaded = load volatile double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store volatile double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 2
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_unknown_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store volatile double %r0, ptr %a, align 1
  store volatile double 8.0, ptr %q, align 1
  %again = getelementptr double, ptr %b, i64 -4
  %reloaded = load volatile double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store volatile double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_partial_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store volatile double %r0, ptr %a, align 1
  %byte = getelementptr i8, ptr %a, i64 1
  store volatile i8 85, ptr %byte, align 1
  %again = getelementptr double, ptr %b, i64 -4
  %reloaded = load volatile double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store volatile double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_call_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store volatile double %r0, ptr %a, align 1
  call void @forward_mutate(ptr %a)
  %again = getelementptr double, ptr %b, i64 -4
  %reloaded = load volatile double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store volatile double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_volatile_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store volatile double %r0, ptr %a, align 1
  %again = getelementptr double, ptr %b, i64 -4
  %reloaded = load volatile double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store volatile double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_steps_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store volatile float %r0, ptr %a, align 1
  %far = getelementptr float, ptr %a, i64 2
  store volatile float 4.0, ptr %far, align 1
  %again = getelementptr float, ptr %a, i64 0
  %reloaded = load volatile float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store volatile float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_rows_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store volatile float %r0, ptr %a, align 1
  %again = getelementptr float, ptr %b, i64 -4
  %reloaded = load volatile float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store volatile float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_unequal_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store volatile float %r0, ptr %a, align 1
  %again = getelementptr float, ptr %b, i64 -4
  %reloaded = load volatile float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store volatile float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 2
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_unknown_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store volatile float %r0, ptr %a, align 1
  store volatile float 8.0, ptr %q, align 1
  %again = getelementptr float, ptr %b, i64 -4
  %reloaded = load volatile float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store volatile float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_partial_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store volatile float %r0, ptr %a, align 1
  %byte = getelementptr i8, ptr %a, i64 1
  store volatile i8 85, ptr %byte, align 1
  %again = getelementptr float, ptr %b, i64 -4
  %reloaded = load volatile float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store volatile float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_call_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store volatile float %r0, ptr %a, align 1
  call void @forward_mutate(ptr %a)
  %again = getelementptr float, ptr %b, i64 -4
  %reloaded = load volatile float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store volatile float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_volatile_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load volatile float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store volatile float %r0, ptr %a, align 1
  %again = getelementptr float, ptr %b, i64 -4
  %reloaded = load volatile float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store volatile float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_raw_i8(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store volatile i8 -1, ptr %base, align 1
  %v = load volatile i8, ptr %base, align 1
  store volatile i8 %v, ptr %q, align 1
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_raw_i16(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store volatile i16 -1, ptr %base, align 1
  %v = load volatile i16, ptr %base, align 1
  store volatile i16 %v, ptr %q, align 1
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_raw_i32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store volatile i32 -1, ptr %base, align 1
  %v = load volatile i32, ptr %base, align 1
  store volatile i32 %v, ptr %q, align 1
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_raw_i64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store volatile i64 -1, ptr %base, align 1
  %v = load volatile i64, ptr %base, align 1
  store volatile i64 %v, ptr %q, align 1
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_raw_v4i32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store volatile <4 x i32> <i32 2147483647, i32 -2147483648, i32 0, i32 -1>, ptr %base, align 1
  %v = load volatile <4 x i32>, ptr %base, align 1
  store volatile <4 x i32> %v, ptr %q, align 1
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_raw_bits64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store volatile double 0xFFF0000000000001, ptr %base, align 1
  %v = load volatile double, ptr %base, align 1
  store volatile double %v, ptr %q, align 1
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_raw_bits32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store volatile float 0xFFF8000020000000, ptr %base, align 1
  %v = load volatile float, ptr %base, align 1
  store volatile float %v, ptr %q, align 1
  ret void
}

; Deliberately volatile: independently reread every source byte.
define internal void @oracle_mixed_type(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store volatile i32 -2147483648, ptr %base, align 1
  %v = load volatile float, ptr %base, align 1
  store volatile float %v, ptr %q, align 1
  ret void
}

define i32 @main() {
entry:
  %a = getelementptr i8, ptr @actual, i64 1
  %b = getelementptr i8, ptr @expected, i64 1
  br label %loop
loop:
  %case = phi i64 [0, %entry], [%next, %loop]
  %seed = and i64 %case, 3
  %part = lshr i64 %case, 2
  %alias = and i64 %part, 3
  %count0 = lshr i64 %case, 4
  %n = add i64 %count0, 1
  %qoff = mul i64 %alias, 16
  %qa = getelementptr i8, ptr %a, i64 %qoff
  %qb = getelementptr i8, ptr %b, i64 %qoff
  call void @reset()
  call void @fill_f64(ptr %a, i64 %seed)
  call void @fill_f64(ptr %b, i64 %seed)
  call void @forward_steps_f64(ptr %a, ptr %qa, i64 %n)
  call void @oracle_steps_f64(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %a, i64 %seed)
  call void @fill_f64(ptr %b, i64 %seed)
  call void @forward_rows_f64(ptr %a, ptr %qa, i64 %n)
  call void @oracle_rows_f64(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %a, i64 %seed)
  call void @fill_f64(ptr %b, i64 %seed)
  call void @forward_unequal_f64(ptr %a, ptr %qa, i64 %n)
  call void @oracle_unequal_f64(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %a, i64 %seed)
  call void @fill_f64(ptr %b, i64 %seed)
  call void @forward_unknown_f64(ptr %a, ptr %qa, i64 %n)
  call void @oracle_unknown_f64(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %a, i64 %seed)
  call void @fill_f64(ptr %b, i64 %seed)
  call void @forward_partial_f64(ptr %a, ptr %qa, i64 %n)
  call void @oracle_partial_f64(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %a, i64 %seed)
  call void @fill_f64(ptr %b, i64 %seed)
  call void @forward_call_f64(ptr %a, ptr %qa, i64 %n)
  call void @oracle_call_f64(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %a, i64 %seed)
  call void @fill_f64(ptr %b, i64 %seed)
  call void @forward_volatile_f64(ptr %a, ptr %qa, i64 %n)
  call void @oracle_volatile_f64(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %a, i64 %seed)
  call void @fill_f32(ptr %b, i64 %seed)
  call void @forward_steps_f32(ptr %a, ptr %qa, i64 %n)
  call void @oracle_steps_f32(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %a, i64 %seed)
  call void @fill_f32(ptr %b, i64 %seed)
  call void @forward_rows_f32(ptr %a, ptr %qa, i64 %n)
  call void @oracle_rows_f32(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %a, i64 %seed)
  call void @fill_f32(ptr %b, i64 %seed)
  call void @forward_unequal_f32(ptr %a, ptr %qa, i64 %n)
  call void @oracle_unequal_f32(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %a, i64 %seed)
  call void @fill_f32(ptr %b, i64 %seed)
  call void @forward_unknown_f32(ptr %a, ptr %qa, i64 %n)
  call void @oracle_unknown_f32(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %a, i64 %seed)
  call void @fill_f32(ptr %b, i64 %seed)
  call void @forward_partial_f32(ptr %a, ptr %qa, i64 %n)
  call void @oracle_partial_f32(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %a, i64 %seed)
  call void @fill_f32(ptr %b, i64 %seed)
  call void @forward_call_f32(ptr %a, ptr %qa, i64 %n)
  call void @oracle_call_f32(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %a, i64 %seed)
  call void @fill_f32(ptr %b, i64 %seed)
  call void @forward_volatile_f32(ptr %a, ptr %qa, i64 %n)
  call void @oracle_volatile_f32(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_integer(ptr %a, i64 %seed)
  call void @fill_integer(ptr %b, i64 %seed)
  call void @forward_raw_i8(ptr %a, ptr %qa, i64 %n)
  call void @oracle_raw_i8(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_integer(ptr %a, i64 %seed)
  call void @fill_integer(ptr %b, i64 %seed)
  call void @forward_raw_i16(ptr %a, ptr %qa, i64 %n)
  call void @oracle_raw_i16(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_integer(ptr %a, i64 %seed)
  call void @fill_integer(ptr %b, i64 %seed)
  call void @forward_raw_i32(ptr %a, ptr %qa, i64 %n)
  call void @oracle_raw_i32(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_integer(ptr %a, i64 %seed)
  call void @fill_integer(ptr %b, i64 %seed)
  call void @forward_raw_i64(ptr %a, ptr %qa, i64 %n)
  call void @oracle_raw_i64(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_integer(ptr %a, i64 %seed)
  call void @fill_integer(ptr %b, i64 %seed)
  call void @forward_raw_v4i32(ptr %a, ptr %qa, i64 %n)
  call void @oracle_raw_v4i32(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %a, i64 %seed)
  call void @fill_f64(ptr %b, i64 %seed)
  call void @forward_raw_bits64(ptr %a, ptr %qa, i64 %n)
  call void @oracle_raw_bits64(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %a, i64 %seed)
  call void @fill_f32(ptr %b, i64 %seed)
  call void @forward_raw_bits32(ptr %a, ptr %qa, i64 %n)
  call void @oracle_raw_bits32(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  call void @reset()
  call void @fill_integer(ptr %a, i64 %seed)
  call void @fill_integer(ptr %b, i64 %seed)
  call void @forward_mixed_type(ptr %a, ptr %qa, i64 %n)
  call void @oracle_mixed_type(ptr %b, ptr %qb, i64 %n)
  call void @compare()
  %next = add i64 %case, 1
  %more = icmp ult i64 %next, 128
  br i1 %more, label %loop, label %done
done:
  %failed = load i32, ptr @failures
  ret i32 %failed
}
attributes #0 = { "target-features"="+sse2,+sse4.1,+avx,+avx2,+fma" }
