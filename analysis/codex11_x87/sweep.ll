target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i16 @fptosi16_sse3(double %x) "target-features"="+sse3" {
 %v = fpext double %x to x86_fp80
 %r = fptosi x86_fp80 %v to i16
 ret i16 %r
}

define i16 @fptoui16_sse3(double %x) "target-features"="+sse3" {
 %v = fpext double %x to x86_fp80
 %r = fptoui x86_fp80 %v to i16
 ret i16 %r
}

define double @sitofp16_sse3(i16 %x) "target-features"="+sse3" {
 %v = sitofp i16 %x to x86_fp80
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

define double @uitofp16_sse3(i16 %x) "target-features"="+sse3" {
 %v = uitofp i16 %x to x86_fp80
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

define i32 @fptosi32_sse3(double %x) "target-features"="+sse3" {
 %v = fpext double %x to x86_fp80
 %r = fptosi x86_fp80 %v to i32
 ret i32 %r
}

define i32 @fptoui32_sse3(double %x) "target-features"="+sse3" {
 %v = fpext double %x to x86_fp80
 %r = fptoui x86_fp80 %v to i32
 ret i32 %r
}

define double @sitofp32_sse3(i32 %x) "target-features"="+sse3" {
 %v = sitofp i32 %x to x86_fp80
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

define double @uitofp32_sse3(i32 %x) "target-features"="+sse3" {
 %v = uitofp i32 %x to x86_fp80
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

define i64 @fptosi64_sse3(double %x) "target-features"="+sse3" {
 %v = fpext double %x to x86_fp80
 %r = fptosi x86_fp80 %v to i64
 ret i64 %r
}

define i64 @fptoui64_sse3(double %x) "target-features"="+sse3" {
 %v = fpext double %x to x86_fp80
 %r = fptoui x86_fp80 %v to i64
 ret i64 %r
}

define double @sitofp64_sse3(i64 %x) "target-features"="+sse3" {
 %v = sitofp i64 %x to x86_fp80
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

define double @uitofp64_sse3(i64 %x) "target-features"="+sse3" {
 %v = uitofp i64 %x to x86_fp80
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

define i16 @fptosi16_sse2(double %x) "target-features"="-sse3" {
 %v = fpext double %x to x86_fp80
 %r = fptosi x86_fp80 %v to i16
 ret i16 %r
}

define i16 @fptoui16_sse2(double %x) "target-features"="-sse3" {
 %v = fpext double %x to x86_fp80
 %r = fptoui x86_fp80 %v to i16
 ret i16 %r
}

define double @sitofp16_sse2(i16 %x) "target-features"="-sse3" {
 %v = sitofp i16 %x to x86_fp80
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

define double @uitofp16_sse2(i16 %x) "target-features"="-sse3" {
 %v = uitofp i16 %x to x86_fp80
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

define i32 @fptosi32_sse2(double %x) "target-features"="-sse3" {
 %v = fpext double %x to x86_fp80
 %r = fptosi x86_fp80 %v to i32
 ret i32 %r
}

define i32 @fptoui32_sse2(double %x) "target-features"="-sse3" {
 %v = fpext double %x to x86_fp80
 %r = fptoui x86_fp80 %v to i32
 ret i32 %r
}

define double @sitofp32_sse2(i32 %x) "target-features"="-sse3" {
 %v = sitofp i32 %x to x86_fp80
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

define double @uitofp32_sse2(i32 %x) "target-features"="-sse3" {
 %v = uitofp i32 %x to x86_fp80
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

define i64 @fptosi64_sse2(double %x) "target-features"="-sse3" {
 %v = fpext double %x to x86_fp80
 %r = fptosi x86_fp80 %v to i64
 ret i64 %r
}

define i64 @fptoui64_sse2(double %x) "target-features"="-sse3" {
 %v = fpext double %x to x86_fp80
 %r = fptoui x86_fp80 %v to i64
 ret i64 %r
}

define double @sitofp64_sse2(i64 %x) "target-features"="-sse3" {
 %v = sitofp i64 %x to x86_fp80
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

define double @uitofp64_sse2(i64 %x) "target-features"="-sse3" {
 %v = uitofp i64 %x to x86_fp80
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

define double @chain(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %c = fadd x86_fp80 %a, %b
 %d = fmul x86_fp80 %c, %b
 %e = fsub x86_fp80 %d, %a
 %r = fptrunc x86_fp80 %e to double
 ret double %r
}
define double @load80(ptr %p) {
 %v = load x86_fp80, ptr %p, align 1
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}
define void @store80(double %x, ptr %p) {
 %v = fpext double %x to x86_fp80
 store x86_fp80 %v, ptr %p, align 1
 ret void
}
define x86_fp80 @return80(double %x) {
 %v = fpext double %x to x86_fp80
 ret x86_fp80 %v
}
define double @arg80(x86_fp80 %x) {
 %r = fptrunc x86_fp80 %x to double
 ret double %r
}
declare x86_fp80 @sinl(x86_fp80)
define double @libm80(double %x) {
 %v = fpext double %x to x86_fp80
 %s = call x86_fp80 @sinl(x86_fp80 %v)
 %r = fptrunc x86_fp80 %s to double
 ret double %r
}
declare x86_fp80 @llvm.fabs.f80(x86_fp80)
define double @fabs80(double %x) {
 %v = fpext double %x to x86_fp80
 %s = call x86_fp80 @llvm.fabs.f80(x86_fp80 %v)
 %r = fptrunc x86_fp80 %s to double
 ret double %r
}

define i1 @cmp_oeq(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp oeq x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_one(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp one x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_olt(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp olt x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_ole(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp ole x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_ogt(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp ogt x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_oge(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp oge x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_ueq(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp ueq x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_une(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp une x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_ult(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp ult x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_ule(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp ule x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_ugt(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp ugt x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_uge(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp uge x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_ord(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp ord x86_fp80 %a, %b
 ret i1 %r
}

define i1 @cmp_uno(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %r = fcmp uno x86_fp80 %a, %b
 ret i1 %r
}

define double @neg_select(double %x, double %y, i1 %c) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %n = fneg x86_fp80 %a
 %v = select i1 %c, x86_fp80 %n, x86_fp80 %b
 %r = fptrunc x86_fp80 %v to double
 ret double %r
}

; Float-width bridges and division complete the internal operation sweep.
define float @bridge32(float %x, float %y) {
 %a = fpext float %x to x86_fp80
 %b = fpext float %y to x86_fp80
 %c = fadd x86_fp80 %a, %b
 %r = fptrunc x86_fp80 %c to float
 ret float %r
}
define double @divide80(double %x, double %y) {
 %a = fpext double %x to x86_fp80
 %b = fpext double %y to x86_fp80
 %c = fdiv x86_fp80 %a, %b
 %r = fptrunc x86_fp80 %c to double
 ret double %r
}
