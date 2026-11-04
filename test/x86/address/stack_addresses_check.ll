; Exact integer-valued floating arithmetic and private-copy canaries.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
%Key = type { [8 x float] }
%Entry = type { i64, %Key, i64 }
@a = internal global %Entry zeroinitializer, align 16
@b = internal global %Entry zeroinitializer, align 16
@failures = internal global i32 0
@name = private constant [24 x i8] c"stack address selection\00"
declare i32 @puts(ptr)
declare float @stack_copies(ptr byval(%Entry) align 8, ptr byval(%Entry) align 8)
declare float @stack_copies_fp(ptr byval(%Entry) align 8, ptr byval(%Entry) align 8)
declare float @dynamic_forward(ptr byval(%Entry) align 8, i64)
declare float @ordinary_offset(ptr)
define void @check(i1 %ok) {
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr @name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

; All lanes are initialized. Mutating the byval input also exercises reading
; its updated contents after make_key and preserving the caller's original.
define void @make_key(ptr %a, ptr %b, ptr %out) {
  %ap0 = getelementptr float, ptr %a, i64 0
  %bp0 = getelementptr float, ptr %b, i64 0
  %op0 = getelementptr float, ptr %out, i64 0
  %av0 = load float, ptr %ap0, align 4
  %bv0 = load float, ptr %bp0, align 4
  %v0 = fadd float %av0, %bv0
  store float %v0, ptr %op0, align 4
  %ap1 = getelementptr float, ptr %a, i64 1
  %bp1 = getelementptr float, ptr %b, i64 1
  %op1 = getelementptr float, ptr %out, i64 1
  %av1 = load float, ptr %ap1, align 4
  %bv1 = load float, ptr %bp1, align 4
  %v1 = fadd float %av1, %bv1
  store float %v1, ptr %op1, align 4
  %ap2 = getelementptr float, ptr %a, i64 2
  %bp2 = getelementptr float, ptr %b, i64 2
  %op2 = getelementptr float, ptr %out, i64 2
  %av2 = load float, ptr %ap2, align 4
  %bv2 = load float, ptr %bp2, align 4
  %v2 = fadd float %av2, %bv2
  store float %v2, ptr %op2, align 4
  %ap3 = getelementptr float, ptr %a, i64 3
  %bp3 = getelementptr float, ptr %b, i64 3
  %op3 = getelementptr float, ptr %out, i64 3
  %av3 = load float, ptr %ap3, align 4
  %bv3 = load float, ptr %bp3, align 4
  %v3 = fadd float %av3, %bv3
  store float %v3, ptr %op3, align 4
  %ap4 = getelementptr float, ptr %a, i64 4
  %bp4 = getelementptr float, ptr %b, i64 4
  %op4 = getelementptr float, ptr %out, i64 4
  %av4 = load float, ptr %ap4, align 4
  %bv4 = load float, ptr %bp4, align 4
  %v4 = fadd float %av4, %bv4
  store float %v4, ptr %op4, align 4
  %ap5 = getelementptr float, ptr %a, i64 5
  %bp5 = getelementptr float, ptr %b, i64 5
  %op5 = getelementptr float, ptr %out, i64 5
  %av5 = load float, ptr %ap5, align 4
  %bv5 = load float, ptr %bp5, align 4
  %v5 = fadd float %av5, %bv5
  store float %v5, ptr %op5, align 4
  %ap6 = getelementptr float, ptr %a, i64 6
  %bp6 = getelementptr float, ptr %b, i64 6
  %op6 = getelementptr float, ptr %out, i64 6
  %av6 = load float, ptr %ap6, align 4
  %bv6 = load float, ptr %bp6, align 4
  %v6 = fadd float %av6, %bv6
  store float %v6, ptr %op6, align 4
  %ap7 = getelementptr float, ptr %a, i64 7
  %bp7 = getelementptr float, ptr %b, i64 7
  %op7 = getelementptr float, ptr %out, i64 7
  %av7 = load float, ptr %ap7, align 4
  %bv7 = load float, ptr %bp7, align 4
  %v7 = fadd float %av7, %bv7
  store float %v7, ptr %op7, align 4
  store float 3.0, ptr %a, align 4
  ret void
}
define float @measure_key(ptr byval(%Key) align 8 %key) {
  %first = load float, ptr %key
  %lastp = getelementptr float, ptr %key, i64 7
  %last = load float, ptr %lastp
  %r = fadd float %first, %last
  ; The callee owns its copy and is allowed to overwrite it.
  store float 99.0, ptr %key
  ret float %r
}
define i32 @main() {
  br label %loop
loop:
  %seed = phi i64 [ 0, %0 ], [ %next, %loop ]
  %f = uitofp i64 %seed to float
  %g = fadd float %f, 1.0
  %ap0 = getelementptr %Entry, ptr @a, i64 0, i32 1, i32 0, i64 0
  store float %f, ptr %ap0
  %ap1 = getelementptr %Entry, ptr @a, i64 0, i32 1, i32 0, i64 1
  store float %f, ptr %ap1
  %ap2 = getelementptr %Entry, ptr @a, i64 0, i32 1, i32 0, i64 2
  store float %f, ptr %ap2
  %ap3 = getelementptr %Entry, ptr @a, i64 0, i32 1, i32 0, i64 3
  store float %f, ptr %ap3
  %ap4 = getelementptr %Entry, ptr @a, i64 0, i32 1, i32 0, i64 4
  store float %f, ptr %ap4
  %ap5 = getelementptr %Entry, ptr @a, i64 0, i32 1, i32 0, i64 5
  store float %f, ptr %ap5
  %ap6 = getelementptr %Entry, ptr @a, i64 0, i32 1, i32 0, i64 6
  store float %f, ptr %ap6
  %ap7 = getelementptr %Entry, ptr @a, i64 0, i32 1, i32 0, i64 7
  store float %f, ptr %ap7
  %bp0 = getelementptr %Entry, ptr @b, i64 0, i32 1, i32 0, i64 0
  store float %g, ptr %bp0
  %bp1 = getelementptr %Entry, ptr @b, i64 0, i32 1, i32 0, i64 1
  store float %g, ptr %bp1
  %bp2 = getelementptr %Entry, ptr @b, i64 0, i32 1, i32 0, i64 2
  store float %g, ptr %bp2
  %bp3 = getelementptr %Entry, ptr @b, i64 0, i32 1, i32 0, i64 3
  store float %g, ptr %bp3
  %bp4 = getelementptr %Entry, ptr @b, i64 0, i32 1, i32 0, i64 4
  store float %g, ptr %bp4
  %bp5 = getelementptr %Entry, ptr @b, i64 0, i32 1, i32 0, i64 5
  store float %g, ptr %bp5
  %bp6 = getelementptr %Entry, ptr @b, i64 0, i32 1, i32 0, i64 6
  store float %g, ptr %bp6
  %bp7 = getelementptr %Entry, ptr @b, i64 0, i32 1, i32 0, i64 7
  store float %g, ptr %bp7
  ; volume(a+b) - volume(modified a) = 3*seed - 1, exactly representable.
  %three = mul i64 %seed, 3
  %expectedint = sub i64 %three, 1
  %expected = sitofp i64 %expectedint to float
  %stack_copies = call float @stack_copies(ptr byval(%Entry) align 8 @a, ptr byval(%Entry) align 8 @b)
  %stack_copiesok = fcmp oeq float %stack_copies, %expected
  call void @check(i1 %stack_copiesok)
  %stack_copies_fp = call float @stack_copies_fp(ptr byval(%Entry) align 8 @a, ptr byval(%Entry) align 8 @b)
  %stack_copies_fpok = fcmp oeq float %stack_copies_fp, %expected
  call void @check(i1 %stack_copies_fpok)
  %size = add i64 %seed, 17
  %dynamic = call float @dynamic_forward(ptr byval(%Entry) align 8 @a, i64 %size)
  %twice = fadd float %f, %f
  %dynexpected = fadd float %twice, 42.0
  %dynok = fcmp oeq float %dynamic, %dynexpected
  call void @check(i1 %dynok)
  %ordinary = call float @ordinary_offset(ptr @a)
  %four = fadd float %twice, %twice
  %ordinaryok = fcmp oeq float %ordinary, %four
  call void @check(i1 %ordinaryok)
  %av = load float, ptr %ap0
  %bv = load float, ptr %bp0
  %aok = fcmp oeq float %av, %f
  %bok = fcmp oeq float %bv, %g
  call void @check(i1 %aok)
  call void @check(i1 %bok)
  %next = add i64 %seed, 1
  %more = icmp ult i64 %next, 128
  br i1 %more, label %loop, label %done
done:
  %failed = load i32, ptr @failures
  ret i32 %failed
}
