; Explicit same-block store histories, with independent volatile oracles.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
declare double @llvm.fma.f64(double, double, double)
declare float @llvm.fma.f32(float, float, float)
declare void @forward_mutate(ptr)

define void @forward_steps_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store double %r0, ptr %a, align 1
  %far = getelementptr double, ptr %a, i64 2
  store double 4.0, ptr %far, align 1
  %again = getelementptr double, ptr %a, i64 0
  %reloaded = load double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_rows_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store double %r0, ptr %a, align 1
  %again = getelementptr double, ptr %b, i64 -4
  %reloaded = load double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_unequal_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store double %r0, ptr %a, align 1
  %again = getelementptr double, ptr %b, i64 -4
  %reloaded = load double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 2
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_unknown_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store double %r0, ptr %a, align 1
  store double 8.0, ptr %q, align 1
  %again = getelementptr double, ptr %b, i64 -4
  %reloaded = load double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_partial_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store double %r0, ptr %a, align 1
  %byte = getelementptr i8, ptr %a, i64 1
  store i8 85, ptr %byte, align 1
  %again = getelementptr double, ptr %b, i64 -4
  %reloaded = load double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_call_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store double %r0, ptr %a, align 1
  call void @forward_mutate(ptr %a)
  %again = getelementptr double, ptr %b, i64 -4
  %reloaded = load double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_volatile_f64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr double, ptr %base, i64 4
  %startb = getelementptr double, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load double, ptr %a, align 1
  %r0 = call double @llvm.fma.f64(double %x, double 2.0, double 1.0)
  store double %r0, ptr %a, align 1
  %again = getelementptr double, ptr %b, i64 -4
  %reloaded = load volatile double, ptr %again, align 1
  %r1 = call double @llvm.fma.f64(double 0.5, double %x, double %reloaded)
  store double %r1, ptr %b, align 1
  %nexta = getelementptr double, ptr %a, i64 1
  %nextb = getelementptr double, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_steps_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store float %r0, ptr %a, align 1
  %far = getelementptr float, ptr %a, i64 2
  store float 4.0, ptr %far, align 1
  %again = getelementptr float, ptr %a, i64 0
  %reloaded = load float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_rows_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store float %r0, ptr %a, align 1
  %again = getelementptr float, ptr %b, i64 -4
  %reloaded = load float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_unequal_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store float %r0, ptr %a, align 1
  %again = getelementptr float, ptr %b, i64 -4
  %reloaded = load float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 2
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_unknown_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store float %r0, ptr %a, align 1
  store float 8.0, ptr %q, align 1
  %again = getelementptr float, ptr %b, i64 -4
  %reloaded = load float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_partial_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store float %r0, ptr %a, align 1
  %byte = getelementptr i8, ptr %a, i64 1
  store i8 85, ptr %byte, align 1
  %again = getelementptr float, ptr %b, i64 -4
  %reloaded = load float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_call_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store float %r0, ptr %a, align 1
  call void @forward_mutate(ptr %a)
  %again = getelementptr float, ptr %b, i64 -4
  %reloaded = load float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_volatile_f32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  %starta = getelementptr float, ptr %base, i64 4
  %startb = getelementptr float, ptr %base, i64 8
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = phi ptr [%starta, %entry], [%nexta, %loop]
  %b = phi ptr [%startb, %entry], [%nextb, %loop]
  %x = load float, ptr %a, align 1
  %r0 = call float @llvm.fma.f32(float %x, float 2.0, float 1.0)
  store float %r0, ptr %a, align 1
  %again = getelementptr float, ptr %b, i64 -4
  %reloaded = load volatile float, ptr %again, align 1
  %r1 = call float @llvm.fma.f32(float 0.5, float %x, float %reloaded)
  store float %r1, ptr %b, align 1
  %nexta = getelementptr float, ptr %a, i64 1
  %nextb = getelementptr float, ptr %b, i64 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @forward_raw_i8(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store i8 -1, ptr %base, align 1
  %v = load i8, ptr %base, align 1
  store i8 %v, ptr %q, align 1
  ret void
}

define void @forward_raw_i16(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store i16 -1, ptr %base, align 1
  %v = load i16, ptr %base, align 1
  store i16 %v, ptr %q, align 1
  ret void
}

define void @forward_raw_i32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store i32 -1, ptr %base, align 1
  %v = load i32, ptr %base, align 1
  store i32 %v, ptr %q, align 1
  ret void
}

define void @forward_raw_i64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store i64 -1, ptr %base, align 1
  %v = load i64, ptr %base, align 1
  store i64 %v, ptr %q, align 1
  ret void
}

define void @forward_raw_v4i32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store <4 x i32> <i32 2147483647, i32 -2147483648, i32 0, i32 -1>, ptr %base, align 1
  %v = load <4 x i32>, ptr %base, align 1
  store <4 x i32> %v, ptr %q, align 1
  ret void
}

define void @forward_raw_bits64(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store double 0xFFF0000000000001, ptr %base, align 1
  %v = load double, ptr %base, align 1
  store double %v, ptr %q, align 1
  ret void
}

define void @forward_raw_bits32(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store float 0xFFF8000020000000, ptr %base, align 1
  %v = load float, ptr %base, align 1
  store float %v, ptr %q, align 1
  ret void
}

define void @forward_mixed_type(ptr %base, ptr %q, i64 %n) #0 {
entry:
  store i32 -2147483648, ptr %base, align 1
  %v = load float, ptr %base, align 1
  store float %v, ptr %q, align 1
  ret void
}
attributes #0 = { "target-features"="+sse2,+sse4.1,+avx,+avx2,+fma" }
