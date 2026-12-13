target triple = "x86_64-unknown-linux-gnu"

define <4 x i32> @vpdpbusd_128_evex(<4 x i32> %acc, <4 x i32> %x, <4 x i32> %y) #0 {
  %r = call <4 x i32> @llvm.x86.avx512.vpdpbusd.128(<4 x i32> %acc, <4 x i32> %x, <4 x i32> %y)
  ret <4 x i32> %r
}

define <8 x i32> @vpdpbusd_256_evex(<8 x i32> %acc, <8 x i32> %x, <8 x i32> %y) #0 {
  %r = call <8 x i32> @llvm.x86.avx512.vpdpbusd.256(<8 x i32> %acc, <8 x i32> %x, <8 x i32> %y)
  ret <8 x i32> %r
}

define <16 x i32> @vpdpbusd_512_wide(<16 x i32> %acc, <16 x i32> %x, <16 x i32> %y) #1 {
  %r = call <16 x i32> @llvm.x86.avx512.vpdpbusd.512(<16 x i32> %acc, <16 x i32> %x, <16 x i32> %y)
  ret <16 x i32> %r
}

define <4 x i32> @vpdpbusd_128_vex(<4 x i32> %acc, <4 x i32> %x, <4 x i32> %y) #2 {
  %r = call <4 x i32> @llvm.x86.avx512.vpdpbusd.128(<4 x i32> %acc, <4 x i32> %x, <4 x i32> %y)
  ret <4 x i32> %r
}

define <8 x i32> @vpdpbusd_256_vex(<8 x i32> %acc, <8 x i32> %x, <8 x i32> %y) #2 {
  %r = call <8 x i32> @llvm.x86.avx512.vpdpbusd.256(<8 x i32> %acc, <8 x i32> %x, <8 x i32> %y)
  ret <8 x i32> %r
}

define <4 x i32> @vpdpbusds_128_evex(<4 x i32> %acc, <4 x i32> %x, ptr %p) #0 {
  %y = load <4 x i32>, ptr %p, align 1
  %r = call <4 x i32> @llvm.x86.avx512.vpdpbusds.128(<4 x i32> %acc, <4 x i32> %x, <4 x i32> %y)
  ret <4 x i32> %r
}

define <8 x i32> @vpdpbusds_256_evex(<8 x i32> %acc, <8 x i32> %x, ptr %p) #0 {
  %y = load <8 x i32>, ptr %p, align 1
  %r = call <8 x i32> @llvm.x86.avx512.vpdpbusds.256(<8 x i32> %acc, <8 x i32> %x, <8 x i32> %y)
  ret <8 x i32> %r
}

define <16 x i32> @vpdpbusds_512_wide(<16 x i32> %acc, <16 x i32> %x, ptr %p) #1 {
  %y = load <16 x i32>, ptr %p, align 1
  %r = call <16 x i32> @llvm.x86.avx512.vpdpbusds.512(<16 x i32> %acc, <16 x i32> %x, <16 x i32> %y)
  ret <16 x i32> %r
}

define <4 x i32> @vpdpbusds_128_vex(<4 x i32> %acc, <4 x i32> %x, ptr %p) #2 {
  %y = load <4 x i32>, ptr %p, align 1
  %r = call <4 x i32> @llvm.x86.avx512.vpdpbusds.128(<4 x i32> %acc, <4 x i32> %x, <4 x i32> %y)
  ret <4 x i32> %r
}

define <8 x i32> @vpdpbusds_256_vex(<8 x i32> %acc, <8 x i32> %x, ptr %p) #2 {
  %y = load <8 x i32>, ptr %p, align 1
  %r = call <8 x i32> @llvm.x86.avx512.vpdpbusds.256(<8 x i32> %acc, <8 x i32> %x, <8 x i32> %y)
  ret <8 x i32> %r
}

define <4 x i32> @vpdpwssd_128_evex(<4 x i32> %acc, <4 x i32> %x, <4 x i32> %y) #0 {
  %r = call <4 x i32> @llvm.x86.avx512.vpdpwssd.128(<4 x i32> %acc, <4 x i32> %x, <4 x i32> %y)
  ret <4 x i32> %r
}

define <8 x i32> @vpdpwssd_256_evex(<8 x i32> %acc, <8 x i32> %x, <8 x i32> %y) #0 {
  %r = call <8 x i32> @llvm.x86.avx512.vpdpwssd.256(<8 x i32> %acc, <8 x i32> %x, <8 x i32> %y)
  ret <8 x i32> %r
}

define <16 x i32> @vpdpwssd_512_wide(<16 x i32> %acc, <16 x i32> %x, <16 x i32> %y) #1 {
  %r = call <16 x i32> @llvm.x86.avx512.vpdpwssd.512(<16 x i32> %acc, <16 x i32> %x, <16 x i32> %y)
  ret <16 x i32> %r
}

define <4 x i32> @vpdpwssd_128_vex(<4 x i32> %acc, <4 x i32> %x, <4 x i32> %y) #2 {
  %r = call <4 x i32> @llvm.x86.avx512.vpdpwssd.128(<4 x i32> %acc, <4 x i32> %x, <4 x i32> %y)
  ret <4 x i32> %r
}

define <8 x i32> @vpdpwssd_256_vex(<8 x i32> %acc, <8 x i32> %x, <8 x i32> %y) #2 {
  %r = call <8 x i32> @llvm.x86.avx512.vpdpwssd.256(<8 x i32> %acc, <8 x i32> %x, <8 x i32> %y)
  ret <8 x i32> %r
}

define <4 x i32> @vpdpwssds_128_evex(<4 x i32> %acc, <4 x i32> %x, ptr %p) #0 {
  %y = load <4 x i32>, ptr %p, align 1
  %r = call <4 x i32> @llvm.x86.avx512.vpdpwssds.128(<4 x i32> %acc, <4 x i32> %x, <4 x i32> %y)
  ret <4 x i32> %r
}

define <8 x i32> @vpdpwssds_256_evex(<8 x i32> %acc, <8 x i32> %x, ptr %p) #0 {
  %y = load <8 x i32>, ptr %p, align 1
  %r = call <8 x i32> @llvm.x86.avx512.vpdpwssds.256(<8 x i32> %acc, <8 x i32> %x, <8 x i32> %y)
  ret <8 x i32> %r
}

define <16 x i32> @vpdpwssds_512_wide(<16 x i32> %acc, <16 x i32> %x, ptr %p) #1 {
  %y = load <16 x i32>, ptr %p, align 1
  %r = call <16 x i32> @llvm.x86.avx512.vpdpwssds.512(<16 x i32> %acc, <16 x i32> %x, <16 x i32> %y)
  ret <16 x i32> %r
}

define <4 x i32> @vpdpwssds_128_vex(<4 x i32> %acc, <4 x i32> %x, ptr %p) #2 {
  %y = load <4 x i32>, ptr %p, align 1
  %r = call <4 x i32> @llvm.x86.avx512.vpdpwssds.128(<4 x i32> %acc, <4 x i32> %x, <4 x i32> %y)
  ret <4 x i32> %r
}

define <8 x i32> @vpdpwssds_256_vex(<8 x i32> %acc, <8 x i32> %x, ptr %p) #2 {
  %y = load <8 x i32>, ptr %p, align 1
  %r = call <8 x i32> @llvm.x86.avx512.vpdpwssds.256(<8 x i32> %acc, <8 x i32> %x, <8 x i32> %y)
  ret <8 x i32> %r
}

declare <4 x i32> @llvm.x86.avx512.vpdpbusd.128(<4 x i32>, <4 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx512.vpdpbusd.256(<8 x i32>, <8 x i32>, <8 x i32>)
declare <16 x i32> @llvm.x86.avx512.vpdpbusd.512(<16 x i32>, <16 x i32>, <16 x i32>)
declare <4 x i32> @llvm.x86.avx512.vpdpbusds.128(<4 x i32>, <4 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx512.vpdpbusds.256(<8 x i32>, <8 x i32>, <8 x i32>)
declare <16 x i32> @llvm.x86.avx512.vpdpbusds.512(<16 x i32>, <16 x i32>, <16 x i32>)
declare <4 x i32> @llvm.x86.avx512.vpdpwssd.128(<4 x i32>, <4 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx512.vpdpwssd.256(<8 x i32>, <8 x i32>, <8 x i32>)
declare <16 x i32> @llvm.x86.avx512.vpdpwssd.512(<16 x i32>, <16 x i32>, <16 x i32>)
declare <4 x i32> @llvm.x86.avx512.vpdpwssds.128(<4 x i32>, <4 x i32>, <4 x i32>)
declare <8 x i32> @llvm.x86.avx512.vpdpwssds.256(<8 x i32>, <8 x i32>, <8 x i32>)
declare <16 x i32> @llvm.x86.avx512.vpdpwssds.512(<16 x i32>, <16 x i32>, <16 x i32>)

attributes #0 = { "target-features"="+avx512f,+avx512vl,+avx512vnni" }
attributes #1 = { "target-features"="+avx512f,+avx512vnni" }
attributes #2 = { "target-features"="+avxvnni" }
