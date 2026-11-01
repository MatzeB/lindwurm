; Runs evex_registers.ll (cg.evex_registers.t) against a reference without
; AVX-512, bit for bit; @clobber overwrites xmm16 to xmm31 as a callee may.
; The exit status is the number of failed checks.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@poly_name = private constant [5 x i8] c"poly\00"
@poly_call_name = private constant [10 x i8] c"poly_call\00"
@floor_mixed_name = private constant [12 x i8] c"floor_mixed\00"
@poly8_name = private constant [6 x i8] c"poly8\00"

declare void @poly(ptr, ptr, ptr, i64)
declare void @poly_call(ptr, ptr, ptr, i64)
declare void @floor_mixed(ptr, ptr, ptr, i64)
declare void @poly8(ptr, ptr, ptr, i64)
declare i32 @puts(ptr)
declare float @llvm.floor.f32(float)

define void @clobber() #0 {
  call void asm sideeffect "vpternlogd $$0xff, %zmm16, %zmm16, %zmm16\0A\09vmovaps %zmm16, %zmm17\0A\09vmovaps %zmm16, %zmm18\0A\09vmovaps %zmm16, %zmm19\0A\09vmovaps %zmm16, %zmm20\0A\09vmovaps %zmm16, %zmm21\0A\09vmovaps %zmm16, %zmm22\0A\09vmovaps %zmm16, %zmm23\0A\09vmovaps %zmm16, %zmm24\0A\09vmovaps %zmm16, %zmm25\0A\09vmovaps %zmm16, %zmm26\0A\09vmovaps %zmm16, %zmm27\0A\09vmovaps %zmm16, %zmm28\0A\09vmovaps %zmm16, %zmm29\0A\09vmovaps %zmm16, %zmm30\0A\09vmovaps %zmm16, %zmm31", "~{xmm16},~{xmm17},~{xmm18},~{xmm19},~{xmm20},~{xmm21},~{xmm22},~{xmm23},~{xmm24},~{xmm25},~{xmm26},~{xmm27},~{xmm28},~{xmm29},~{xmm30},~{xmm31}"()
  ret void
}

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  %ignored = call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

; Horner's rule as evex_registers.ll computes it: x times coefficient
; `top`, plus `top - 1`, then times x plus each lower one, coefficient k at
; c[k * stride]; the floor of the sum after adding coefficient `floor_k`.
define float @reference(float %x, ptr %c, i64 %top, i64 %stride, i64 %floor_k) {
entry:
  %top_index = mul i64 %top, %stride
  %ptop = getelementptr float, ptr %c, i64 %top_index
  %ctop = load float, ptr %ptop
  %h = fmul float %x, %ctop
  br label %loop

loop:
  %k = phi i64 [ %top, %entry ], [ %k.next, %next ]
  %acc = phi float [ %h, %entry ], [ %product, %next ]
  %k.next = sub i64 %k, 1
  %index = mul i64 %k.next, %stride
  %pk = getelementptr float, ptr %c, i64 %index
  %ck = load float, ptr %pk
  %sum = fadd float %acc, %ck
  %at_floor = icmp eq i64 %k.next, %floor_k
  %floored = call float @llvm.floor.f32(float %sum)
  %s = select i1 %at_floor, float %floored, float %sum
  %last = icmp eq i64 %k.next, 0
  br i1 %last, label %exit, label %next

next:
  %product = fmul float %s, %x
  br label %loop

exit:
  ret float %s
}

; Whether out[i * lanes + j] is the reference of in[i * lanes + j] with the
; coefficients of lane j, for n * lanes values.
define i1 @matches(ptr %out, ptr %in, ptr %c, i64 %n, i64 %lanes, i64 %top, i64 %floor_k) {
entry:
  %count = mul i64 %n, %lanes
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %lane = urem i64 %i, %lanes
  %pin = getelementptr float, ptr %in, i64 %i
  %x = load float, ptr %pin
  %cl = getelementptr float, ptr %c, i64 %lane
  %expected = call float @reference(float %x, ptr %cl, i64 %top, i64 %lanes, i64 %floor_k)
  %pout = getelementptr float, ptr %out, i64 %i
  %got = load float, ptr %pout
  %eb = bitcast float %expected to i32
  %gb = bitcast float %got to i32
  %ok = icmp eq i32 %eb, %gb
  br i1 %ok, label %next, label %bad

next:
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %count
  br i1 %done, label %good, label %loop

good:
  ret i1 true

bad:
  ret i1 false
}

; values[k] = base + k * step, for count floats.
define void @fill(ptr %values, i64 %count, float %base, float %step) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 0, %entry ], [ %k.next, %loop ]
  %kf = uitofp i64 %k to float
  %scaled = fmul float %kf, %step
  %value = fadd float %base, %scaled
  %p = getelementptr float, ptr %values, i64 %k
  store float %value, ptr %p
  %k.next = add i64 %k, 1
  %done = icmp eq i64 %k.next, %count
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

define i32 @main() {
  %c = alloca [144 x float], align 32
  %in = alloca [32 x float], align 32
  %out = alloca [32 x float], align 32
  call void @fill(ptr %c, i64 144, float -0.75, float 0.0625)
  call void @fill(ptr %in, i64 32, float 0.5, float 0.03125)

  call void @poly(ptr %out, ptr %in, ptr %c, i64 8)
  %poly_ok = call i1 @matches(ptr %out, ptr %in, ptr %c, i64 8, i64 1, i64 19, i64 -1)
  %c0 = call i32 @check(i1 %poly_ok, ptr @poly_name)

  call void @poly_call(ptr %out, ptr %in, ptr %c, i64 8)
  %poly_call_ok = call i1 @matches(ptr %out, ptr %in, ptr %c, i64 8, i64 1, i64 19, i64 -1)
  %c1 = call i32 @check(i1 %poly_call_ok, ptr @poly_call_name)
  %sum1 = add i32 %c0, %c1

  call void @floor_mixed(ptr %out, ptr %in, ptr %c, i64 8)
  %floor_ok = call i1 @matches(ptr %out, ptr %in, ptr %c, i64 8, i64 1, i64 16, i64 12)
  %c2 = call i32 @check(i1 %floor_ok, ptr @floor_mixed_name)
  %sum2 = add i32 %sum1, %c2

  call void @poly8(ptr %out, ptr %in, ptr %c, i64 4)
  %poly8_ok = call i1 @matches(ptr %out, ptr %in, ptr %c, i64 4, i64 8, i64 17, i64 -1)
  %c3 = call i32 @check(i1 %poly8_ok, ptr @poly8_name)
  %sum3 = add i32 %sum2, %c3
  ret i32 %sum3
}

attributes #0 = { "target-features"="+avx2,+avx512f,+avx512vl" }
