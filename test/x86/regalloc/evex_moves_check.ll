; Runs evex_moves.ll (cg.evex_moves.t) against the same functions compiled
; without AVX-512, which cg.evex_moves.t makes of it as @ref_*, bit for bit.
; @clobber overwrites xmm16 to xmm31 as a callee may. The exit status is
; the number of failed checks.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@tie_copy_ymm_name = private constant [13 x i8] c"tie_copy_ymm\00"
@tie_copy_xmm_name = private constant [13 x i8] c"tie_copy_xmm\00"
@tie_zero_name = private constant [9 x i8] c"tie_zero\00"
@tie_ones_name = private constant [9 x i8] c"tie_ones\00"
@tie_reload_name = private constant [11 x i8] c"tie_reload\00"
@edge_name = private constant [5 x i8] c"edge\00"

declare void @tie_copy_ymm(ptr, ptr, ptr, i64)
declare void @ref_tie_copy_ymm(ptr, ptr, ptr, i64)
declare void @tie_copy_xmm(ptr, ptr, ptr, i64)
declare void @ref_tie_copy_xmm(ptr, ptr, ptr, i64)
declare void @tie_zero(ptr, ptr, ptr, i64)
declare void @ref_tie_zero(ptr, ptr, ptr, i64)
declare void @tie_ones(ptr, ptr, ptr, i64)
declare void @ref_tie_ones(ptr, ptr, ptr, i64)
declare void @tie_reload(ptr, ptr)
declare void @ref_tie_reload(ptr, ptr)
declare void @edge(ptr, ptr, i64)
declare void @ref_edge(ptr, ptr, i64)
declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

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

; 128 doubles of 1 + (t mod %period) / %scale: near 1, so that the long
; products stay finite.
define void @fill(ptr %p, i64 %period, double %scale) {
entry:
  br label %loop
loop:
  %t = phi i64 [0, %entry], [%t.next, %loop]
  %r = urem i64 %t, %period
  %rf = uitofp i64 %r to double
  %q = fdiv double %rf, %scale
  %v = fadd double %q, 1.0
  %slot = getelementptr double, ptr %p, i64 %t
  store double %v, ptr %slot
  %t.next = add i64 %t, 1
  %done = icmp eq i64 %t.next, 128
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; Compares the 1024 bytes the two calls left in %a and %b.
define i32 @same(ptr %a, ptr %b, ptr %name) {
  %c = call i32 @memcmp(ptr %a, ptr %b, i64 1024)
  %ok = icmp eq i32 %c, 0
  %f = call i32 @check(i1 %ok, ptr %name)
  ret i32 %f
}

define i32 @main() {
  %in = alloca [128 x double], align 32
  %c = alloca [128 x double], align 32
  %a = alloca [1024 x i8], align 32
  %b = alloca [1024 x i8], align 32
  call void @fill(ptr %in, i64 7, double 64.0)
  call void @fill(ptr %c, i64 5, double 128.0)

  call void @llvm.memset.p0.i64(ptr %a, i8 0, i64 1024, i1 false)
  call void @llvm.memset.p0.i64(ptr %b, i8 0, i64 1024, i1 false)
  call void @tie_copy_ymm(ptr %a, ptr %in, ptr %c, i64 8)
  call void @ref_tie_copy_ymm(ptr %b, ptr %in, ptr %c, i64 8)
  %f0 = call i32 @same(ptr %a, ptr %b, ptr @tie_copy_ymm_name)

  call void @llvm.memset.p0.i64(ptr %a, i8 0, i64 1024, i1 false)
  call void @llvm.memset.p0.i64(ptr %b, i8 0, i64 1024, i1 false)
  call void @tie_copy_xmm(ptr %a, ptr %in, ptr %c, i64 8)
  call void @ref_tie_copy_xmm(ptr %b, ptr %in, ptr %c, i64 8)
  %f1 = call i32 @same(ptr %a, ptr %b, ptr @tie_copy_xmm_name)

  call void @llvm.memset.p0.i64(ptr %a, i8 0, i64 1024, i1 false)
  call void @llvm.memset.p0.i64(ptr %b, i8 0, i64 1024, i1 false)
  call void @tie_zero(ptr %a, ptr %in, ptr %c, i64 8)
  call void @ref_tie_zero(ptr %b, ptr %in, ptr %c, i64 8)
  %f2 = call i32 @same(ptr %a, ptr %b, ptr @tie_zero_name)

  call void @llvm.memset.p0.i64(ptr %a, i8 0, i64 1024, i1 false)
  call void @llvm.memset.p0.i64(ptr %b, i8 0, i64 1024, i1 false)
  call void @tie_ones(ptr %a, ptr %in, ptr %c, i64 8)
  call void @ref_tie_ones(ptr %b, ptr %in, ptr %c, i64 8)
  %f5 = call i32 @same(ptr %a, ptr %b, ptr @tie_ones_name)

  call void @llvm.memset.p0.i64(ptr %a, i8 0, i64 1024, i1 false)
  call void @llvm.memset.p0.i64(ptr %b, i8 0, i64 1024, i1 false)
  call void @tie_reload(ptr %a, ptr %in)
  call void @ref_tie_reload(ptr %b, ptr %in)
  %f3 = call i32 @same(ptr %a, ptr %b, ptr @tie_reload_name)

  call void @llvm.memset.p0.i64(ptr %a, i8 0, i64 1024, i1 false)
  call void @llvm.memset.p0.i64(ptr %b, i8 0, i64 1024, i1 false)
  call void @edge(ptr %a, ptr %c, i64 8)
  call void @ref_edge(ptr %b, ptr %c, i64 8)
  %f4 = call i32 @same(ptr %a, ptr %b, ptr @edge_name)

  %s1 = add i32 %f0, %f1
  %s2 = add i32 %s1, %f2
  %s3 = add i32 %s2, %f3
  %s4 = add i32 %s3, %f4
  %s5 = add i32 %s4, %f5
  ret i32 %s5
}

attributes #0 = { "target-features"="+avx512f,+avx512vl" }
