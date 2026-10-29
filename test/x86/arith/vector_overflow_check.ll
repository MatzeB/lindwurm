; The checker of vector_overflow.ll: each function's lanes and flags against
; those computed for them; the functions for AVX2 run with an argument,
; where the CPU has it. The exit status is the number of failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

@umul_v8i64.a = private constant [8 x i64] [i64 -9223372036854775807, i64 -1, i64 2, i64 4294967297, i64 0, i64 1, i64 4611686018427387904, i64 4294967296]
@umul_v8i64.b = private constant [8 x i64] [i64 1, i64 -9223372036854775807, i64 4294967295, i64 0, i64 7, i64 4294967296, i64 -9223372036854775808, i64 0]
@umul_v8i64.r = private constant [8 x i64] [i64 -9223372036854775807, i64 9223372036854775807, i64 8589934590, i64 0, i64 0, i64 4294967296, i64 0, i64 0]
@umul_v8i64.o = private constant [8 x i8] [i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0]
@umul_v8i64.name = private constant [11 x i8] c"umul_v8i64\00"
declare void @umul_v8i64(ptr, ptr, ptr, ptr)
@smul_v2i64.a = private constant [2 x i64] [i64 -9223372036854775808, i64 1]
@smul_v2i64.b = private constant [2 x i64] [i64 4294967296, i64 2]
@smul_v2i64.r = private constant [2 x i64] [i64 0, i64 2]
@smul_v2i64.o = private constant [2 x i8] [i8 1, i8 0]
@smul_v2i64.name = private constant [11 x i8] c"smul_v2i64\00"
declare void @smul_v2i64(ptr, ptr, ptr, ptr)
@uadd_v2i64.a = private constant [2 x i64] [i64 4611686018427387904, i64 -1]
@uadd_v2i64.b = private constant [2 x i64] [i64 9223372036854775807, i64 2]
@uadd_v2i64.r = private constant [2 x i64] [i64 -4611686018427387905, i64 1]
@uadd_v2i64.o = private constant [2 x i8] [i8 0, i8 1]
@uadd_v2i64.name = private constant [11 x i8] c"uadd_v2i64\00"
declare void @uadd_v2i64(ptr, ptr, ptr, ptr)
@usub_v2i64.a = private constant [2 x i64] [i64 9223372036854775807, i64 4294967296]
@usub_v2i64.b = private constant [2 x i64] [i64 4611686018427387904, i64 4294967297]
@usub_v2i64.r = private constant [2 x i64] [i64 4611686018427387903, i64 -1]
@usub_v2i64.o = private constant [2 x i8] [i8 0, i8 1]
@usub_v2i64.name = private constant [11 x i8] c"usub_v2i64\00"
declare void @usub_v2i64(ptr, ptr, ptr, ptr)
@sadd_v2i64.a = private constant [2 x i64] [i64 -9223372036854775808, i64 1]
@sadd_v2i64.b = private constant [2 x i64] [i64 4294967295, i64 9223372036854775807]
@sadd_v2i64.r = private constant [2 x i64] [i64 -9223372032559808513, i64 -9223372036854775808]
@sadd_v2i64.o = private constant [2 x i8] [i8 0, i8 1]
@sadd_v2i64.name = private constant [11 x i8] c"sadd_v2i64\00"
declare void @sadd_v2i64(ptr, ptr, ptr, ptr)
@ssub_v2i64.a = private constant [2 x i64] [i64 4294967296, i64 3]
@ssub_v2i64.b = private constant [2 x i64] [i64 7, i64 -9223372036854775807]
@ssub_v2i64.r = private constant [2 x i64] [i64 4294967289, i64 -9223372036854775806]
@ssub_v2i64.o = private constant [2 x i8] [i8 0, i8 1]
@ssub_v2i64.name = private constant [11 x i8] c"ssub_v2i64\00"
declare void @ssub_v2i64(ptr, ptr, ptr, ptr)
@uadd_v4i32.a = private constant [4 x i32] [i32 -1, i32 5, i32 -2147483647, i32 -1]
@uadd_v4i32.b = private constant [4 x i32] [i32 7, i32 3, i32 2, i32 0]
@uadd_v4i32.r = private constant [4 x i32] [i32 6, i32 8, i32 -2147483645, i32 -1]
@uadd_v4i32.o = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@uadd_v4i32.name = private constant [11 x i8] c"uadd_v4i32\00"
declare void @uadd_v4i32(ptr, ptr, ptr, ptr)
@usub_v4i32.a = private constant [4 x i32] [i32 65537, i32 1, i32 5, i32 65536]
@usub_v4i32.b = private constant [4 x i32] [i32 65535, i32 5, i32 7, i32 1073741824]
@usub_v4i32.r = private constant [4 x i32] [i32 2, i32 -4, i32 -2, i32 -1073676288]
@usub_v4i32.o = private constant [4 x i8] [i8 0, i8 1, i8 1, i8 1]
@usub_v4i32.name = private constant [11 x i8] c"usub_v4i32\00"
declare void @usub_v4i32(ptr, ptr, ptr, ptr)
@sadd_v4i32.a = private constant [4 x i32] [i32 3, i32 1, i32 1073741824, i32 1]
@sadd_v4i32.b = private constant [4 x i32] [i32 2147483647, i32 3, i32 -2, i32 65537]
@sadd_v4i32.r = private constant [4 x i32] [i32 -2147483646, i32 4, i32 1073741822, i32 65538]
@sadd_v4i32.o = private constant [4 x i8] [i8 1, i8 0, i8 0, i8 0]
@sadd_v4i32.name = private constant [11 x i8] c"sadd_v4i32\00"
declare void @sadd_v4i32(ptr, ptr, ptr, ptr)
@ssub_v4i32.a = private constant [4 x i32] [i32 0, i32 3, i32 -2147483647, i32 -1]
@ssub_v4i32.b = private constant [4 x i32] [i32 65535, i32 1, i32 3, i32 0]
@ssub_v4i32.r = private constant [4 x i32] [i32 -65535, i32 2, i32 2147483646, i32 -1]
@ssub_v4i32.o = private constant [4 x i8] [i8 0, i8 0, i8 1, i8 0]
@ssub_v4i32.name = private constant [11 x i8] c"ssub_v4i32\00"
declare void @ssub_v4i32(ptr, ptr, ptr, ptr)
@umul_v4i32.a = private constant [4 x i32] [i32 -2147483648, i32 5, i32 2147483647, i32 -1]
@umul_v4i32.b = private constant [4 x i32] [i32 -2, i32 -2147483648, i32 2, i32 2]
@umul_v4i32.r = private constant [4 x i32] [i32 0, i32 -2147483648, i32 -2, i32 -2]
@umul_v4i32.o = private constant [4 x i8] [i8 1, i8 1, i8 0, i8 1]
@umul_v4i32.name = private constant [11 x i8] c"umul_v4i32\00"
declare void @umul_v4i32(ptr, ptr, ptr, ptr)
@smul_v4i32.a = private constant [4 x i32] [i32 7, i32 1073741824, i32 3, i32 1]
@smul_v4i32.b = private constant [4 x i32] [i32 -1, i32 3, i32 2, i32 65536]
@smul_v4i32.r = private constant [4 x i32] [i32 -7, i32 -1073741824, i32 6, i32 65536]
@smul_v4i32.o = private constant [4 x i8] [i8 0, i8 1, i8 0, i8 0]
@smul_v4i32.name = private constant [11 x i8] c"smul_v4i32\00"
declare void @smul_v4i32(ptr, ptr, ptr, ptr)
@umul_v8i16.a = private constant [8 x i16] [i16 32767, i16 7, i16 -1, i16 16384, i16 2, i16 16384, i16 256, i16 32767]
@umul_v8i16.b = private constant [8 x i16] [i16 -2, i16 2, i16 -32767, i16 257, i16 7, i16 2, i16 -32768, i16 -1]
@umul_v8i16.r = private constant [8 x i16] [i16 2, i16 14, i16 32767, i16 16384, i16 14, i16 -32768, i16 0, i16 -32767]
@umul_v8i16.o = private constant [8 x i8] [i8 1, i8 0, i8 1, i8 1, i8 0, i8 0, i8 1, i8 1]
@umul_v8i16.name = private constant [11 x i8] c"umul_v8i16\00"
declare void @umul_v8i16(ptr, ptr, ptr, ptr)
@smul_v8i16.a = private constant [8 x i16] [i16 1, i16 -1, i16 -1, i16 -32768, i16 257, i16 -32768, i16 0, i16 3]
@smul_v8i16.b = private constant [8 x i16] [i16 16384, i16 255, i16 -1, i16 32767, i16 32767, i16 0, i16 -1, i16 2]
@smul_v8i16.r = private constant [8 x i16] [i16 16384, i16 -255, i16 1, i16 -32768, i16 32511, i16 0, i16 0, i16 6]
@smul_v8i16.o = private constant [8 x i8] [i8 0, i8 0, i8 0, i8 1, i8 1, i8 0, i8 0, i8 0]
@smul_v8i16.name = private constant [11 x i8] c"smul_v8i16\00"
declare void @smul_v8i16(ptr, ptr, ptr, ptr)
@umul_v16i8.a = private constant [16 x i8] [i8 16, i8 -127, i8 15, i8 15, i8 -127, i8 -1, i8 -2, i8 64, i8 16, i8 15, i8 17, i8 17, i8 -2, i8 0, i8 3, i8 7]
@umul_v16i8.b = private constant [16 x i8] [i8 64, i8 5, i8 64, i8 17, i8 5, i8 16, i8 2, i8 2, i8 2, i8 2, i8 1, i8 3, i8 17, i8 2, i8 0, i8 -128]
@umul_v16i8.r = private constant [16 x i8] [i8 0, i8 -123, i8 -64, i8 -1, i8 -123, i8 -16, i8 -4, i8 -128, i8 32, i8 30, i8 17, i8 51, i8 -34, i8 0, i8 0, i8 -128]
@umul_v16i8.o = private constant [16 x i8] [i8 1, i8 1, i8 1, i8 0, i8 1, i8 1, i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 1]
@umul_v16i8.name = private constant [11 x i8] c"umul_v16i8\00"
declare void @umul_v16i8(ptr, ptr, ptr, ptr)
@smul_v16i8.a = private constant [16 x i8] [i8 1, i8 -128, i8 3, i8 -1, i8 1, i8 -127, i8 15, i8 0, i8 1, i8 0, i8 15, i8 -1, i8 16, i8 1, i8 -127, i8 15]
@smul_v16i8.b = private constant [16 x i8] [i8 0, i8 1, i8 64, i8 -128, i8 15, i8 2, i8 -1, i8 17, i8 127, i8 -127, i8 15, i8 -127, i8 3, i8 1, i8 1, i8 64]
@smul_v16i8.r = private constant [16 x i8] [i8 0, i8 -128, i8 -64, i8 -128, i8 15, i8 2, i8 -15, i8 0, i8 127, i8 0, i8 -31, i8 127, i8 48, i8 1, i8 -127, i8 -64]
@smul_v16i8.o = private constant [16 x i8] [i8 0, i8 0, i8 1, i8 1, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 0, i8 1]
@smul_v16i8.name = private constant [11 x i8] c"smul_v16i8\00"
declare void @smul_v16i8(ptr, ptr, ptr, ptr)
@umul_v16i16.a = private constant [16 x i16] [i16 3, i16 3, i16 3, i16 3, i16 32767, i16 1, i16 -1, i16 1, i16 -2, i16 -32767, i16 -2, i16 32767, i16 3, i16 16384, i16 -2, i16 -1]
@umul_v16i16.b = private constant [16 x i16] [i16 256, i16 0, i16 -32768, i16 256, i16 -32767, i16 -1, i16 -2, i16 256, i16 7, i16 0, i16 5, i16 256, i16 32767, i16 257, i16 16384, i16 1]
@umul_v16i16.r = private constant [16 x i16] [i16 768, i16 0, i16 -32768, i16 768, i16 -1, i16 -1, i16 2, i16 256, i16 -14, i16 0, i16 -10, i16 -256, i16 32765, i16 16384, i16 -32768, i16 -1]
@umul_v16i16.o = private constant [16 x i8] [i8 0, i8 0, i8 1, i8 0, i8 1, i8 0, i8 1, i8 0, i8 1, i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0]
@umul_v16i16.name = private constant [12 x i8] c"umul_v16i16\00"
declare void @umul_v16i16(ptr, ptr, ptr, ptr)
@smul_v16i16.a = private constant [16 x i16] [i16 -2, i16 16384, i16 32767, i16 256, i16 -32767, i16 7, i16 -1, i16 -32767, i16 5, i16 -32768, i16 256, i16 256, i16 5, i16 256, i16 -32767, i16 257]
@smul_v16i16.b = private constant [16 x i16] [i16 -32768, i16 255, i16 5, i16 5, i16 5, i16 16384, i16 -32768, i16 5, i16 -32768, i16 16384, i16 2, i16 -2, i16 5, i16 -32768, i16 -32768, i16 256]
@smul_v16i16.r = private constant [16 x i16] [i16 0, i16 -16384, i16 32763, i16 1280, i16 -32763, i16 -16384, i16 -32768, i16 -32763, i16 -32768, i16 0, i16 512, i16 -512, i16 25, i16 0, i16 -32768, i16 256]
@smul_v16i16.o = private constant [16 x i8] [i8 1, i8 1, i8 1, i8 0, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 0, i8 0, i8 0, i8 1, i8 1, i8 1]
@smul_v16i16.name = private constant [12 x i8] c"smul_v16i16\00"
declare void @smul_v16i16(ptr, ptr, ptr, ptr)
declare i32 @umul_v8i64_lane0(ptr, ptr, ptr)
@umul_v8i64_lane0.name = private constant [17 x i8] c"umul_v8i64_lane0\00"

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %out = alloca [64 x i8], align 16
  %flags = alloca [16 x i8], align 16
  call void @umul_v8i64(ptr %out, ptr %flags, ptr @umul_v8i64.a, ptr @umul_v8i64.b)
  %umul_v8i64.c1 = call i32 @memcmp(ptr %out, ptr @umul_v8i64.r, i64 64)
  %umul_v8i64.c2 = call i32 @memcmp(ptr %flags, ptr @umul_v8i64.o, i64 8)
  %umul_v8i64.c = or i32 %umul_v8i64.c1, %umul_v8i64.c2
  %umul_v8i64.ok = icmp eq i32 %umul_v8i64.c, 0
  %umul_v8i64.f = call i32 @check(i1 %umul_v8i64.ok, ptr @umul_v8i64.name)
  call void @smul_v2i64(ptr %out, ptr %flags, ptr @smul_v2i64.a, ptr @smul_v2i64.b)
  %smul_v2i64.c1 = call i32 @memcmp(ptr %out, ptr @smul_v2i64.r, i64 16)
  %smul_v2i64.c2 = call i32 @memcmp(ptr %flags, ptr @smul_v2i64.o, i64 2)
  %smul_v2i64.c = or i32 %smul_v2i64.c1, %smul_v2i64.c2
  %smul_v2i64.ok = icmp eq i32 %smul_v2i64.c, 0
  %smul_v2i64.f = call i32 @check(i1 %smul_v2i64.ok, ptr @smul_v2i64.name)
  call void @uadd_v2i64(ptr %out, ptr %flags, ptr @uadd_v2i64.a, ptr @uadd_v2i64.b)
  %uadd_v2i64.c1 = call i32 @memcmp(ptr %out, ptr @uadd_v2i64.r, i64 16)
  %uadd_v2i64.c2 = call i32 @memcmp(ptr %flags, ptr @uadd_v2i64.o, i64 2)
  %uadd_v2i64.c = or i32 %uadd_v2i64.c1, %uadd_v2i64.c2
  %uadd_v2i64.ok = icmp eq i32 %uadd_v2i64.c, 0
  %uadd_v2i64.f = call i32 @check(i1 %uadd_v2i64.ok, ptr @uadd_v2i64.name)
  call void @usub_v2i64(ptr %out, ptr %flags, ptr @usub_v2i64.a, ptr @usub_v2i64.b)
  %usub_v2i64.c1 = call i32 @memcmp(ptr %out, ptr @usub_v2i64.r, i64 16)
  %usub_v2i64.c2 = call i32 @memcmp(ptr %flags, ptr @usub_v2i64.o, i64 2)
  %usub_v2i64.c = or i32 %usub_v2i64.c1, %usub_v2i64.c2
  %usub_v2i64.ok = icmp eq i32 %usub_v2i64.c, 0
  %usub_v2i64.f = call i32 @check(i1 %usub_v2i64.ok, ptr @usub_v2i64.name)
  call void @sadd_v2i64(ptr %out, ptr %flags, ptr @sadd_v2i64.a, ptr @sadd_v2i64.b)
  %sadd_v2i64.c1 = call i32 @memcmp(ptr %out, ptr @sadd_v2i64.r, i64 16)
  %sadd_v2i64.c2 = call i32 @memcmp(ptr %flags, ptr @sadd_v2i64.o, i64 2)
  %sadd_v2i64.c = or i32 %sadd_v2i64.c1, %sadd_v2i64.c2
  %sadd_v2i64.ok = icmp eq i32 %sadd_v2i64.c, 0
  %sadd_v2i64.f = call i32 @check(i1 %sadd_v2i64.ok, ptr @sadd_v2i64.name)
  call void @ssub_v2i64(ptr %out, ptr %flags, ptr @ssub_v2i64.a, ptr @ssub_v2i64.b)
  %ssub_v2i64.c1 = call i32 @memcmp(ptr %out, ptr @ssub_v2i64.r, i64 16)
  %ssub_v2i64.c2 = call i32 @memcmp(ptr %flags, ptr @ssub_v2i64.o, i64 2)
  %ssub_v2i64.c = or i32 %ssub_v2i64.c1, %ssub_v2i64.c2
  %ssub_v2i64.ok = icmp eq i32 %ssub_v2i64.c, 0
  %ssub_v2i64.f = call i32 @check(i1 %ssub_v2i64.ok, ptr @ssub_v2i64.name)
  call void @uadd_v4i32(ptr %out, ptr %flags, ptr @uadd_v4i32.a, ptr @uadd_v4i32.b)
  %uadd_v4i32.c1 = call i32 @memcmp(ptr %out, ptr @uadd_v4i32.r, i64 16)
  %uadd_v4i32.c2 = call i32 @memcmp(ptr %flags, ptr @uadd_v4i32.o, i64 4)
  %uadd_v4i32.c = or i32 %uadd_v4i32.c1, %uadd_v4i32.c2
  %uadd_v4i32.ok = icmp eq i32 %uadd_v4i32.c, 0
  %uadd_v4i32.f = call i32 @check(i1 %uadd_v4i32.ok, ptr @uadd_v4i32.name)
  call void @usub_v4i32(ptr %out, ptr %flags, ptr @usub_v4i32.a, ptr @usub_v4i32.b)
  %usub_v4i32.c1 = call i32 @memcmp(ptr %out, ptr @usub_v4i32.r, i64 16)
  %usub_v4i32.c2 = call i32 @memcmp(ptr %flags, ptr @usub_v4i32.o, i64 4)
  %usub_v4i32.c = or i32 %usub_v4i32.c1, %usub_v4i32.c2
  %usub_v4i32.ok = icmp eq i32 %usub_v4i32.c, 0
  %usub_v4i32.f = call i32 @check(i1 %usub_v4i32.ok, ptr @usub_v4i32.name)
  call void @sadd_v4i32(ptr %out, ptr %flags, ptr @sadd_v4i32.a, ptr @sadd_v4i32.b)
  %sadd_v4i32.c1 = call i32 @memcmp(ptr %out, ptr @sadd_v4i32.r, i64 16)
  %sadd_v4i32.c2 = call i32 @memcmp(ptr %flags, ptr @sadd_v4i32.o, i64 4)
  %sadd_v4i32.c = or i32 %sadd_v4i32.c1, %sadd_v4i32.c2
  %sadd_v4i32.ok = icmp eq i32 %sadd_v4i32.c, 0
  %sadd_v4i32.f = call i32 @check(i1 %sadd_v4i32.ok, ptr @sadd_v4i32.name)
  call void @ssub_v4i32(ptr %out, ptr %flags, ptr @ssub_v4i32.a, ptr @ssub_v4i32.b)
  %ssub_v4i32.c1 = call i32 @memcmp(ptr %out, ptr @ssub_v4i32.r, i64 16)
  %ssub_v4i32.c2 = call i32 @memcmp(ptr %flags, ptr @ssub_v4i32.o, i64 4)
  %ssub_v4i32.c = or i32 %ssub_v4i32.c1, %ssub_v4i32.c2
  %ssub_v4i32.ok = icmp eq i32 %ssub_v4i32.c, 0
  %ssub_v4i32.f = call i32 @check(i1 %ssub_v4i32.ok, ptr @ssub_v4i32.name)
  call void @umul_v4i32(ptr %out, ptr %flags, ptr @umul_v4i32.a, ptr @umul_v4i32.b)
  %umul_v4i32.c1 = call i32 @memcmp(ptr %out, ptr @umul_v4i32.r, i64 16)
  %umul_v4i32.c2 = call i32 @memcmp(ptr %flags, ptr @umul_v4i32.o, i64 4)
  %umul_v4i32.c = or i32 %umul_v4i32.c1, %umul_v4i32.c2
  %umul_v4i32.ok = icmp eq i32 %umul_v4i32.c, 0
  %umul_v4i32.f = call i32 @check(i1 %umul_v4i32.ok, ptr @umul_v4i32.name)
  call void @smul_v4i32(ptr %out, ptr %flags, ptr @smul_v4i32.a, ptr @smul_v4i32.b)
  %smul_v4i32.c1 = call i32 @memcmp(ptr %out, ptr @smul_v4i32.r, i64 16)
  %smul_v4i32.c2 = call i32 @memcmp(ptr %flags, ptr @smul_v4i32.o, i64 4)
  %smul_v4i32.c = or i32 %smul_v4i32.c1, %smul_v4i32.c2
  %smul_v4i32.ok = icmp eq i32 %smul_v4i32.c, 0
  %smul_v4i32.f = call i32 @check(i1 %smul_v4i32.ok, ptr @smul_v4i32.name)
  call void @umul_v8i16(ptr %out, ptr %flags, ptr @umul_v8i16.a, ptr @umul_v8i16.b)
  %umul_v8i16.c1 = call i32 @memcmp(ptr %out, ptr @umul_v8i16.r, i64 16)
  %umul_v8i16.c2 = call i32 @memcmp(ptr %flags, ptr @umul_v8i16.o, i64 8)
  %umul_v8i16.c = or i32 %umul_v8i16.c1, %umul_v8i16.c2
  %umul_v8i16.ok = icmp eq i32 %umul_v8i16.c, 0
  %umul_v8i16.f = call i32 @check(i1 %umul_v8i16.ok, ptr @umul_v8i16.name)
  call void @smul_v8i16(ptr %out, ptr %flags, ptr @smul_v8i16.a, ptr @smul_v8i16.b)
  %smul_v8i16.c1 = call i32 @memcmp(ptr %out, ptr @smul_v8i16.r, i64 16)
  %smul_v8i16.c2 = call i32 @memcmp(ptr %flags, ptr @smul_v8i16.o, i64 8)
  %smul_v8i16.c = or i32 %smul_v8i16.c1, %smul_v8i16.c2
  %smul_v8i16.ok = icmp eq i32 %smul_v8i16.c, 0
  %smul_v8i16.f = call i32 @check(i1 %smul_v8i16.ok, ptr @smul_v8i16.name)
  call void @umul_v16i8(ptr %out, ptr %flags, ptr @umul_v16i8.a, ptr @umul_v16i8.b)
  %umul_v16i8.c1 = call i32 @memcmp(ptr %out, ptr @umul_v16i8.r, i64 16)
  %umul_v16i8.c2 = call i32 @memcmp(ptr %flags, ptr @umul_v16i8.o, i64 16)
  %umul_v16i8.c = or i32 %umul_v16i8.c1, %umul_v16i8.c2
  %umul_v16i8.ok = icmp eq i32 %umul_v16i8.c, 0
  %umul_v16i8.f = call i32 @check(i1 %umul_v16i8.ok, ptr @umul_v16i8.name)
  call void @smul_v16i8(ptr %out, ptr %flags, ptr @smul_v16i8.a, ptr @smul_v16i8.b)
  %smul_v16i8.c1 = call i32 @memcmp(ptr %out, ptr @smul_v16i8.r, i64 16)
  %smul_v16i8.c2 = call i32 @memcmp(ptr %flags, ptr @smul_v16i8.o, i64 16)
  %smul_v16i8.c = or i32 %smul_v16i8.c1, %smul_v16i8.c2
  %smul_v16i8.ok = icmp eq i32 %smul_v16i8.c, 0
  %smul_v16i8.f = call i32 @check(i1 %smul_v16i8.ok, ptr @smul_v16i8.name)
  %lane0 = call i32 @umul_v8i64_lane0(ptr %out, ptr @umul_v8i64.a, ptr @umul_v8i64.b)
  %lane0.c = call i32 @memcmp(ptr %out, ptr @umul_v8i64.r, i64 64)
  %lane0.r = icmp eq i32 %lane0.c, 0
  %lane0.e = load i8, ptr @umul_v8i64.o
  %lane0.e32 = zext i8 %lane0.e to i32
  %lane0.o = icmp eq i32 %lane0, %lane0.e32
  %lane0.ok = and i1 %lane0.r, %lane0.o
  %lane0.f = call i32 @check(i1 %lane0.ok, ptr @umul_v8i64_lane0.name)
  %sum.0 = add i32 0, %umul_v8i64.f
  %sum.1 = add i32 %sum.0, %smul_v2i64.f
  %sum.2 = add i32 %sum.1, %uadd_v2i64.f
  %sum.3 = add i32 %sum.2, %usub_v2i64.f
  %sum.4 = add i32 %sum.3, %sadd_v2i64.f
  %sum.5 = add i32 %sum.4, %ssub_v2i64.f
  %sum.6 = add i32 %sum.5, %uadd_v4i32.f
  %sum.7 = add i32 %sum.6, %usub_v4i32.f
  %sum.8 = add i32 %sum.7, %sadd_v4i32.f
  %sum.9 = add i32 %sum.8, %ssub_v4i32.f
  %sum.10 = add i32 %sum.9, %umul_v4i32.f
  %sum.11 = add i32 %sum.10, %smul_v4i32.f
  %sum.12 = add i32 %sum.11, %umul_v8i16.f
  %sum.13 = add i32 %sum.12, %smul_v8i16.f
  %sum.14 = add i32 %sum.13, %umul_v16i8.f
  %sum.15 = add i32 %sum.14, %smul_v16i8.f
  %sum.16 = add i32 %sum.15, %lane0.f
  %with_avx2 = icmp sgt i32 %argc, 1
  br i1 %with_avx2, label %avx2, label %done
avx2:
  call void @umul_v16i16(ptr %out, ptr %flags, ptr @umul_v16i16.a, ptr @umul_v16i16.b)
  %umul_v16i16.c1 = call i32 @memcmp(ptr %out, ptr @umul_v16i16.r, i64 32)
  %umul_v16i16.c2 = call i32 @memcmp(ptr %flags, ptr @umul_v16i16.o, i64 16)
  %umul_v16i16.c = or i32 %umul_v16i16.c1, %umul_v16i16.c2
  %umul_v16i16.ok = icmp eq i32 %umul_v16i16.c, 0
  %umul_v16i16.f = call i32 @check(i1 %umul_v16i16.ok, ptr @umul_v16i16.name)
  call void @smul_v16i16(ptr %out, ptr %flags, ptr @smul_v16i16.a, ptr @smul_v16i16.b)
  %smul_v16i16.c1 = call i32 @memcmp(ptr %out, ptr @smul_v16i16.r, i64 32)
  %smul_v16i16.c2 = call i32 @memcmp(ptr %flags, ptr @smul_v16i16.o, i64 16)
  %smul_v16i16.c = or i32 %smul_v16i16.c1, %smul_v16i16.c2
  %smul_v16i16.ok = icmp eq i32 %smul_v16i16.c, 0
  %smul_v16i16.f = call i32 @check(i1 %smul_v16i16.ok, ptr @smul_v16i16.name)
  %avx.0 = add i32 %sum.16, %umul_v16i16.f
  %avx.1 = add i32 %avx.0, %smul_v16i16.f
  br label %done
done:
  %failures = phi i32 [ %sum.16, %entry ], [ %avx.1, %avx2 ]
  ret i32 %failures
}
