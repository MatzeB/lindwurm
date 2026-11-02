; Overwrite both the original memory and every caller-saved vector register.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@calls = global i32 0
@source = global <8 x i32> <i32 1, i32 11, i32 21, i32 31, i32 41, i32 51, i32 61, i32 71>
@out = global [48 x i32] zeroinitializer
@empty_name = private constant [6 x i8] c"empty\00"
@lane_name = private constant [5 x i8] c"lane\00"
@calls_name = private constant [6 x i8] c"calls\00"
declare void @call_loop(ptr, ptr, i64)
declare i32 @puts(ptr)
define i32 @overwrite(ptr %source) #0 {
  store <8 x i32> zeroinitializer, ptr %source, align 1
  call void asm sideeffect "vpxord %zmm0, %zmm0, %zmm0\0A\09vpxord %zmm1, %zmm1, %zmm1\0A\09vpxord %zmm2, %zmm2, %zmm2\0A\09vpxord %zmm3, %zmm3, %zmm3\0A\09vpxord %zmm4, %zmm4, %zmm4\0A\09vpxord %zmm5, %zmm5, %zmm5\0A\09vpxord %zmm6, %zmm6, %zmm6\0A\09vpxord %zmm7, %zmm7, %zmm7\0A\09vpxord %zmm8, %zmm8, %zmm8\0A\09vpxord %zmm9, %zmm9, %zmm9\0A\09vpxord %zmm10, %zmm10, %zmm10\0A\09vpxord %zmm11, %zmm11, %zmm11\0A\09vpxord %zmm12, %zmm12, %zmm12\0A\09vpxord %zmm13, %zmm13, %zmm13\0A\09vpxord %zmm14, %zmm14, %zmm14\0A\09vpxord %zmm15, %zmm15, %zmm15\0A\09vpxord %zmm16, %zmm16, %zmm16\0A\09vpxord %zmm17, %zmm17, %zmm17\0A\09vpxord %zmm18, %zmm18, %zmm18\0A\09vpxord %zmm19, %zmm19, %zmm19\0A\09vpxord %zmm20, %zmm20, %zmm20\0A\09vpxord %zmm21, %zmm21, %zmm21\0A\09vpxord %zmm22, %zmm22, %zmm22\0A\09vpxord %zmm23, %zmm23, %zmm23\0A\09vpxord %zmm24, %zmm24, %zmm24\0A\09vpxord %zmm25, %zmm25, %zmm25\0A\09vpxord %zmm26, %zmm26, %zmm26\0A\09vpxord %zmm27, %zmm27, %zmm27\0A\09vpxord %zmm28, %zmm28, %zmm28\0A\09vpxord %zmm29, %zmm29, %zmm29\0A\09vpxord %zmm30, %zmm30, %zmm30\0A\09vpxord %zmm31, %zmm31, %zmm31", "~{xmm0},~{xmm1},~{xmm2},~{xmm3},~{xmm4},~{xmm5},~{xmm6},~{xmm7},~{xmm8},~{xmm9},~{xmm10},~{xmm11},~{xmm12},~{xmm13},~{xmm14},~{xmm15},~{xmm16},~{xmm17},~{xmm18},~{xmm19},~{xmm20},~{xmm21},~{xmm22},~{xmm23},~{xmm24},~{xmm25},~{xmm26},~{xmm27},~{xmm28},~{xmm29},~{xmm30},~{xmm31}"()
  %old = load i32, ptr @calls
  %new = add i32 %old, 1
  store i32 %new, ptr @calls
  %flag = and i32 %new, 1
  ret i32 %flag
}
define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  %ignored = call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}
define i32 @main() {
entry:
  call void @call_loop(ptr @source, ptr @out, i64 0)
  %empty_calls = load i32, ptr @calls
  %empty_ok = icmp eq i32 %empty_calls, 0
  %e = call i32 @check(i1 %empty_ok, ptr @empty_name)
  call void @call_loop(ptr @source, ptr @out, i64 6)
  %calls = load i32, ptr @calls
  %calls_ok = icmp eq i32 %calls, 6
  %c = call i32 @check(i1 %calls_ok, ptr @calls_name)
  %start = add i32 %e, %c
  br label %loop
loop:
  %k = phi i64 [0, %entry], [%next, %loop]
  %errors = phi i32 [%start, %entry], [%sum, %loop]
  %i = udiv i64 %k, 8
  %lane = urem i64 %k, 8
  %lane32 = trunc i64 %lane to i32
  %lane10 = mul i32 %lane32, 10
  %initial = add i32 %lane10, 1
  %updates64 = udiv i64 %i, 2
  %updates = trunc i64 %updates64 to i32
  %nupdates = add i32 %updates, 1
  %delta = mul i32 %nupdates, 3
  %value = add i32 %initial, %delta
  %odd = and i64 %i, 1
  %changed = icmp eq i64 %odd, 0
  %expected = select i1 %changed, i32 %value, i32 0
  %p = getelementptr i32, ptr @out, i64 %k
  %actual = load i32, ptr %p
  %ok = icmp eq i32 %actual, %expected
  %err = call i32 @check(i1 %ok, ptr @lane_name)
  %sum = add i32 %errors, %err
  %next = add i64 %k, 1
  %done = icmp eq i64 %next, 48
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %sum
}
attributes #0 = { "target-cpu"="znver4" }
