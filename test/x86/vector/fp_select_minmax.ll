target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
define void @minmax_sse2_32_2_olt_0(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp olt <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_olt_1(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp olt <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %y, <2 x float> %x
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx_32_2_olt_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp olt <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_ogt_0(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ogt <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_ogt_1(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ogt <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %y, <2 x float> %x
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx_32_2_ogt_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ogt <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_ule_0(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ule <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_ule_1(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ule <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %y, <2 x float> %x
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx_32_2_ule_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ule <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_uge_0(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp uge <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_uge_1(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp uge <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %y, <2 x float> %x
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx_32_2_uge_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp uge <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_ole_0(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ole <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_ole_1(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ole <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %y, <2 x float> %x
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx_32_2_ole_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ole <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_oge_0(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp oge <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_oge_1(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp oge <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %y, <2 x float> %x
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx_32_2_oge_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp oge <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_ult_0(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ult <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_ult_1(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ult <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %y, <2 x float> %x
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx_32_2_ult_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ult <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_ugt_0(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ugt <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_sse2_32_2_ugt_1(ptr %a, ptr %b, ptr %out) "target-features"="+sse2,-avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ugt <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %y, <2 x float> %x
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx_32_2_ugt_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx" {
  %x = load <2 x float>, ptr %a, align 1
  %y = load <2 x float>, ptr %b, align 1
  %c = fcmp ugt <2 x float> %x, %y
  %r = select <2 x i1> %c, <2 x float> %x, <2 x float> %y
  store <2 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_32_4_olt_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <4 x float>, ptr %a, align 1
  %y = load <4 x float>, ptr %b, align 1
  %c = fcmp olt <4 x float> %x, %y
  %r = select <4 x i1> %c, <4 x float> %x, <4 x float> %y
  store <4 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_32_4_olt_1(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <4 x float>, ptr %a, align 1
  %y = load <4 x float>, ptr %b, align 1
  %c = fcmp olt <4 x float> %x, %y
  %r = select <4 x i1> %c, <4 x float> %y, <4 x float> %x
  store <4 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_32_4_uge_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <4 x float>, ptr %a, align 1
  %y = load <4 x float>, ptr %b, align 1
  %c = fcmp uge <4 x float> %x, %y
  %r = select <4 x i1> %c, <4 x float> %x, <4 x float> %y
  store <4 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_32_4_uge_1(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <4 x float>, ptr %a, align 1
  %y = load <4 x float>, ptr %b, align 1
  %c = fcmp uge <4 x float> %x, %y
  %r = select <4 x i1> %c, <4 x float> %y, <4 x float> %x
  store <4 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_32_8_olt_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <8 x float>, ptr %a, align 1
  %y = load <8 x float>, ptr %b, align 1
  %c = fcmp olt <8 x float> %x, %y
  %r = select <8 x i1> %c, <8 x float> %x, <8 x float> %y
  store <8 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_32_8_olt_1(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <8 x float>, ptr %a, align 1
  %y = load <8 x float>, ptr %b, align 1
  %c = fcmp olt <8 x float> %x, %y
  %r = select <8 x i1> %c, <8 x float> %y, <8 x float> %x
  store <8 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_32_8_uge_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <8 x float>, ptr %a, align 1
  %y = load <8 x float>, ptr %b, align 1
  %c = fcmp uge <8 x float> %x, %y
  %r = select <8 x i1> %c, <8 x float> %x, <8 x float> %y
  store <8 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_32_8_uge_1(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <8 x float>, ptr %a, align 1
  %y = load <8 x float>, ptr %b, align 1
  %c = fcmp uge <8 x float> %x, %y
  %r = select <8 x i1> %c, <8 x float> %y, <8 x float> %x
  store <8 x float> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_64_2_olt_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <2 x double>, ptr %a, align 1
  %y = load <2 x double>, ptr %b, align 1
  %c = fcmp olt <2 x double> %x, %y
  %r = select <2 x i1> %c, <2 x double> %x, <2 x double> %y
  store <2 x double> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_64_2_olt_1(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <2 x double>, ptr %a, align 1
  %y = load <2 x double>, ptr %b, align 1
  %c = fcmp olt <2 x double> %x, %y
  %r = select <2 x i1> %c, <2 x double> %y, <2 x double> %x
  store <2 x double> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_64_2_uge_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <2 x double>, ptr %a, align 1
  %y = load <2 x double>, ptr %b, align 1
  %c = fcmp uge <2 x double> %x, %y
  %r = select <2 x i1> %c, <2 x double> %x, <2 x double> %y
  store <2 x double> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_64_2_uge_1(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <2 x double>, ptr %a, align 1
  %y = load <2 x double>, ptr %b, align 1
  %c = fcmp uge <2 x double> %x, %y
  %r = select <2 x i1> %c, <2 x double> %y, <2 x double> %x
  store <2 x double> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_64_4_olt_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <4 x double>, ptr %a, align 1
  %y = load <4 x double>, ptr %b, align 1
  %c = fcmp olt <4 x double> %x, %y
  %r = select <4 x i1> %c, <4 x double> %x, <4 x double> %y
  store <4 x double> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_64_4_olt_1(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <4 x double>, ptr %a, align 1
  %y = load <4 x double>, ptr %b, align 1
  %c = fcmp olt <4 x double> %x, %y
  %r = select <4 x i1> %c, <4 x double> %y, <4 x double> %x
  store <4 x double> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_64_4_uge_0(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <4 x double>, ptr %a, align 1
  %y = load <4 x double>, ptr %b, align 1
  %c = fcmp uge <4 x double> %x, %y
  %r = select <4 x i1> %c, <4 x double> %x, <4 x double> %y
  store <4 x double> %r, ptr %out, align 1
  ret void
}
define void @minmax_avx2_64_4_uge_1(ptr %a, ptr %b, ptr %out) "target-features"="+avx,+avx2" {
  %x = load <4 x double>, ptr %a, align 1
  %y = load <4 x double>, ptr %b, align 1
  %c = fcmp uge <4 x double> %x, %y
  %r = select <4 x i1> %c, <4 x double> %y, <4 x double> %x
  store <4 x double> %r, ptr %out, align 1
  ret void
}
