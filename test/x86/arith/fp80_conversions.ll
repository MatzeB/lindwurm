; Signed/unsigned extended conversions, with SSE3 and the older-target fallback.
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


define i64 @roundtrip_u64(i64 %x) "target-features"="+sse3" {
 %v = uitofp i64 %x to x86_fp80
 %r = fptoui x86_fp80 %v to i64
 ret i64 %r
}
define i64 @roundtrip_i64(i64 %x) "target-features"="+sse3" {
 %v = sitofp i64 %x to x86_fp80
 %r = fptosi x86_fp80 %v to i64
 ret i64 %r
}
