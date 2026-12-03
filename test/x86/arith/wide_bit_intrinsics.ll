target triple = "x86_64-unknown-linux-gnu"

declare i128 @llvm.ctlz.i128(i128, i1 immarg)
declare i128 @llvm.cttz.i128(i128, i1 immarg)
declare i128 @llvm.ctpop.i128(i128)
declare i128 @llvm.bswap.i128(i128)
declare i128 @llvm.bitreverse.i128(i128)

define i128 @clz128(i128 %x) #0 {
  %result = call i128 @llvm.ctlz.i128(i128 %x, i1 false)
  ret i128 %result
}

define i128 @clzu128(i128 %x) #0 {
  %result = call i128 @llvm.ctlz.i128(i128 %x, i1 true)
  ret i128 %result
}

define i128 @ctz128(i128 %x) #0 {
  %result = call i128 @llvm.cttz.i128(i128 %x, i1 false)
  ret i128 %result
}

define i128 @ctzu128(i128 %x) #0 {
  %result = call i128 @llvm.cttz.i128(i128 %x, i1 true)
  ret i128 %result
}

define i128 @pop128(i128 %x) #0 {
  %result = call i128 @llvm.ctpop.i128(i128 %x)
  ret i128 %result
}

define i128 @swap128(i128 %x) #0 {
  %result = call i128 @llvm.bswap.i128(i128 %x)
  ret i128 %result
}

define i128 @reverse128(i128 %x) #0 {
  %result = call i128 @llvm.bitreverse.i128(i128 %x)
  ret i128 %result
}

define i128 @clz128_native(i128 %x) #1 {
  %result = call i128 @llvm.ctlz.i128(i128 %x, i1 false)
  ret i128 %result
}

define i128 @clzu128_native(i128 %x) #1 {
  %result = call i128 @llvm.ctlz.i128(i128 %x, i1 true)
  ret i128 %result
}

define i128 @ctz128_native(i128 %x) #1 {
  %result = call i128 @llvm.cttz.i128(i128 %x, i1 false)
  ret i128 %result
}

define i128 @ctzu128_native(i128 %x) #1 {
  %result = call i128 @llvm.cttz.i128(i128 %x, i1 true)
  ret i128 %result
}

define i128 @pop128_native(i128 %x) #1 {
  %result = call i128 @llvm.ctpop.i128(i128 %x)
  ret i128 %result
}

define i128 @swap128_native(i128 %x) #1 {
  %result = call i128 @llvm.bswap.i128(i128 %x)
  ret i128 %result
}

define i128 @reverse128_native(i128 %x) #1 {
  %result = call i128 @llvm.bitreverse.i128(i128 %x)
  ret i128 %result
}

attributes #0 = { "target-cpu"="x86-64" }
attributes #1 = { "target-features"="+lzcnt,+bmi,+popcnt,+ssse3" }
