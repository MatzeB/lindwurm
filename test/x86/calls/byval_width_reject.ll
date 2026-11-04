; Handwritten aggregate-copy shapes. Sources are private byval snapshots;
; separate arguments may originate from overlapping input ranges.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
%B16 = type { [16 x i8] }
%B32 = type { [32 x i8] }
%B48 = type { [48 x i8] }
%B64 = type { [64 x i8] }
%B31 = type { [31 x i8] }
%B63 = type { [63 x i8] }
declare i64 @overaligned(ptr byval(%B32) align 32)
define i64 @copy_align32(ptr %p) #0 {
  %r = call i64 @overaligned(ptr byval(%B32) align 32 %p)
  ret i64 %r
}

attributes #0 = { "target-features"="+avx2" "min-legal-vector-width"="0" }
attributes #1 = { "target-features"="+sse2,-avx,-avx2" }
attributes #2 = { "target-features"="+avx,-avx2" }
attributes #3 = { "target-features"="-sse,-sse2,-avx,-avx2" }
attributes #4 = { "target-features"="+avx2,+slow-unaligned-mem-32" }
attributes #5 = { "target-features"="+avx2,+slow-unaligned-mem-16" }
