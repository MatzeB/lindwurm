target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Inline assembly with NEON operands: w by size, x in V0 to V15, named V
; registers, ties and early clobbers, integers moved over to V registers.
; Each function takes two i64 and returns one, so that the checker can
; compare it with llc's copy.

define internal <2 x i64> @pair(i64 %a, i64 %b) {
  %v0 = insertelement <2 x i64> poison, i64 %a, i64 0
  %v1 = insertelement <2 x i64> %v0, i64 %b, i64 1
  ret <2 x i64> %v1
}

define internal i64 @fold(<2 x i64> %v) {
  %x = extractelement <2 x i64> %v, i64 0
  %y = extractelement <2 x i64> %v, i64 1
  %m = mul i64 %y, 1000003
  %r = xor i64 %x, %m
  ret i64 %r
}

define i64 @add4(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %q = call <2 x i64> @pair(i64 %b, i64 %a)
  %p4 = bitcast <2 x i64> %p to <4 x i32>
  %q4 = bitcast <2 x i64> %q to <4 x i32>
  %s = call <4 x i32> asm "add $0.4s, $1.4s, $2.4s", "=w,w,w"(<4 x i32> %p4, <4 x i32> %q4)
  %s2 = bitcast <4 x i32> %s to <2 x i64>
  %r = call i64 @fold(<2 x i64> %s2)
  ret i64 %r
}

define i64 @fadd_d(i64 %a, i64 %b) {
  %x = bitcast i64 %a to double
  %y = bitcast i64 %b to double
  %s = call double asm "fadd ${0:d}, ${1:d}, ${2:d}", "=w,w,w"(double %x, double %y)
  %r = bitcast double %s to i64
  ret i64 %r
}

define i64 @fneg_s(i64 %a, i64 %b) {
  %t = trunc i64 %a to i32
  %x = bitcast i32 %t to float
  %s = call float asm "fneg ${0:s}, ${1:s}", "=&w,w"(float %x)
  %i = bitcast float %s to i32
  %r = zext i32 %i to i64
  ret i64 %r
}

define i64 @cnt(i64 %a, i64 %b) {
  %s = call i64 asm "cnt ${0}.8b, ${1}.8b", "=w,w"(i64 %a)
  %r = add i64 %s, %b
  ret i64 %r
}

define i64 @word(i64 %a, i64 %b) {
  %t = trunc i64 %a to i32
  %u = trunc i64 %b to i32
  %s = call i32 asm "add ${0}.8b, ${1}.8b, ${2}.8b", "=w,w,w"(i32 %t, i32 %u)
  %r = sext i32 %s to i64
  ret i64 %r
}

define i64 @table(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %t = call <2 x i64> asm "mov $0.16b, $1.16b", "={v20},w"(<2 x i64> %p)
  %t16 = bitcast <2 x i64> %t to <16 x i8>
  %i0 = and i64 %b, 2242545357980376863
  %i = call <2 x i64> @pair(i64 %i0, i64 %a)
  %i16 = bitcast <2 x i64> %i to <16 x i8>
  %s = call <16 x i8> asm "tbl $0.16b, {$1.16b}, $2.16b", "=w,x,w"(<16 x i8> %t16, <16 x i8> %i16)
  %s2 = bitcast <16 x i8> %s to <2 x i64>
  %r = call i64 @fold(<2 x i64> %s2)
  ret i64 %r
}

define i64 @fixed(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %s = call <2 x i64> asm "ext $0.16b, $1.16b, $1.16b, #3", "={v3},{v20}"(<2 x i64> %p)
  %r = call i64 @fold(<2 x i64> %s)
  ret i64 %r
}

define i64 @tied(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %q = call <2 x i64> @pair(i64 %b, i64 %b)
  %s = call <2 x i64> asm "sri $0.2d, $2.2d, #3", "=w,0,w"(<2 x i64> %p, <2 x i64> %q)
  %r = call i64 @fold(<2 x i64> %s)
  ret i64 %r
}

define i64 @two(i64 %a, i64 %b) {
  %p = call <2 x i64> @pair(i64 %a, i64 %b)
  %s = call { <2 x i64>, <2 x i64> } asm "rev64 $0.4s, $2.4s\0Aext $1.16b, $2.16b, $2.16b, #8", "=&w,=&w,w"(<2 x i64> %p)
  %s0 = extractvalue { <2 x i64>, <2 x i64> } %s, 0
  %s1 = extractvalue { <2 x i64>, <2 x i64> } %s, 1
  %d = sub <2 x i64> %s0, %s1
  %r = call i64 @fold(<2 x i64> %d)
  ret i64 %r
}

define i64 @scalar_fixed(i64 %a, i64 %b) {
  %x = bitcast i64 %a to double
  %s = call double asm "fabs ${0:d}, ${1:d}", "={v9},{v8}"(double %x)
  %i = bitcast double %s to i64
  %r = xor i64 %i, %b
  ret i64 %r
}
