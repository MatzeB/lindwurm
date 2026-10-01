; Intrinsics that are one or two instructions on baseline x86-64, or a libm
; call: x86/isel/_isel_intrinsics.py. The functions ending in p have zero as poison.

define i64 @clz64(i64 %x) {
  %r = call i64 @llvm.ctlz.i64(i64 %x, i1 false)
  ret i64 %r
}

define i64 @clz64p(i64 %x) {
  %r = call i64 @llvm.ctlz.i64(i64 %x, i1 true)
  ret i64 %r
}

define i32 @clz32(i32 %x) {
  %r = call i32 @llvm.ctlz.i32(i32 %x, i1 false)
  ret i32 %r
}

define i16 @clz16(i16 %x) {
  %r = call i16 @llvm.ctlz.i16(i16 %x, i1 false)
  ret i16 %r
}

define i8 @clz8(i8 %x) {
  %r = call i8 @llvm.ctlz.i8(i8 %x, i1 false)
  ret i8 %r
}

define i8 @clz8p(i8 %x) {
  %r = call i8 @llvm.ctlz.i8(i8 %x, i1 true)
  ret i8 %r
}

define i64 @ctz64(i64 %x) {
  %r = call i64 @llvm.cttz.i64(i64 %x, i1 false)
  ret i64 %r
}

define i64 @ctz64p(i64 %x) {
  %r = call i64 @llvm.cttz.i64(i64 %x, i1 true)
  ret i64 %r
}

define i16 @ctz16(i16 %x) {
  %r = call i16 @llvm.cttz.i16(i16 %x, i1 false)
  ret i16 %r
}

define i8 @ctz8(i8 %x) {
  %r = call i8 @llvm.cttz.i8(i8 %x, i1 false)
  ret i8 %r
}

define i16 @bswap16(i16 %x) {
  %r = call i16 @llvm.bswap.i16(i16 %x)
  ret i16 %r
}

define i64 @bswap64(i64 %x) {
  %r = call i64 @llvm.bswap.i64(i64 %x)
  ret i64 %r
}

define i1 @umulo2(i64 %x, i64 %y, ptr %p) {
  %r = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %x, i64 %y)
  %v = extractvalue { i64, i1 } %r, 0
  store i64 %v, ptr %p
  %o = extractvalue { i64, i1 } %r, 1
  ret i1 %o
}

define i1 @smulo32(i32 %x, i32 %y, ptr %p) {
  %r = call { i32, i1 } @llvm.smul.with.overflow.i32(i32 %x, i32 %y)
  %v = extractvalue { i32, i1 } %r, 0
  store i32 %v, ptr %p
  %o = extractvalue { i32, i1 } %r, 1
  ret i1 %o
}

define i1 @uaddo8(i8 %x, i8 %y, ptr %p) {
  %r = call { i8, i1 } @llvm.uadd.with.overflow.i8(i8 %x, i8 %y)
  %v = extractvalue { i8, i1 } %r, 0
  store i8 %v, ptr %p
  %o = extractvalue { i8, i1 } %r, 1
  ret i1 %o
}

define double @call_floor(double %x) {
  %r = call double @llvm.floor.f64(double %x)
  ret double %r
}

define void @trap() {
  call void @llvm.trap()
  unreachable
}

define float @call_floorf(float %x) {
  %r = call float @llvm.floor.f32(float %x)
  ret float %r
}

define double @call_pow(double %x, double %y) {
  %r = call double @llvm.pow.f64(double %x, double %y)
  ret double %r
}

define i32 @inv(ptr %p) {
  %t = call ptr @llvm.invariant.start.p0(i64 4, ptr %p)
  %v = load i32, ptr %p
  call void @llvm.invariant.end.p0(ptr %t, i64 4, ptr %p)
  ret i32 %v
}

; bitreverse: bswap, then nibbles, pairs of bits and bits swapped with masks.
define i8 @bitreverse8(i8 %x) {
  %r = call i8 @llvm.bitreverse.i8(i8 %x)
  ret i8 %r
}
define i16 @bitreverse16(i16 %x) {
  %r = call i16 @llvm.bitreverse.i16(i16 %x)
  ret i16 %r
}
define i32 @bitreverse32(i32 %x) {
  %r = call i32 @llvm.bitreverse.i32(i32 %x)
  ret i32 %r
}
define i64 @bitreverse64(i64 %x) {
  %r = call i64 @llvm.bitreverse.i64(i64 %x)
  ret i64 %r
}

declare i16 @llvm.bswap.i16(i16)
declare i64 @llvm.bswap.i64(i64)
declare i16 @llvm.ctlz.i16(i16, i1)
declare i32 @llvm.ctlz.i32(i32, i1)
declare i64 @llvm.ctlz.i64(i64, i1)
declare i8 @llvm.ctlz.i8(i8, i1)
declare i16 @llvm.cttz.i16(i16, i1)
declare i64 @llvm.cttz.i64(i64, i1)
declare i8 @llvm.cttz.i8(i8, i1)
declare float @llvm.floor.f32(float)
declare double @llvm.floor.f64(double)
declare void @llvm.invariant.end.p0(ptr, i64, ptr)
declare ptr @llvm.invariant.start.p0(i64, ptr)
declare double @llvm.pow.f64(double, double)
declare { i32, i1 } @llvm.smul.with.overflow.i32(i32, i32)
declare void @llvm.trap()
declare { i8, i1 } @llvm.uadd.with.overflow.i8(i8, i8)
declare { i64, i1 } @llvm.umul.with.overflow.i64(i64, i64)
declare i8 @llvm.bitreverse.i8(i8)
declare i16 @llvm.bitreverse.i16(i16)
declare i32 @llvm.bitreverse.i32(i32)
declare i64 @llvm.bitreverse.i64(i64)
