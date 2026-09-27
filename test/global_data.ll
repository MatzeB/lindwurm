; Global data of every kind the emitter writes (x86/emit_data.py): scalars,
; floating point, aggregates with padding, addresses with offsets, relative
; offsets, zeros, weak and hidden symbols, common symbols, a constructor,
; sections and comdats, quoted and unnamed names. global_data_check.ll reads
; them back.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

$grp = comdat any

%struct.padded = type { i8, i32, double, i16 }
%struct.nested = type { [3 x i16], %struct.padded, ptr }

@i8v = global i8 -5
@i16v = global i16 -300
@i64v = global i64 -1234567890123
@i128v = global i128 170141183460469231731687303715884105727
@f32v = global float 1.5
@f64v = global double -2.25
@f80v = global x86_fp80 0xK4000C000000000000000
@nullv = global ptr null
@undefv = global i32 undef
@zerov = global [100 x i32] zeroinitializer
@doubles = constant [4 x double] [double 1.0, double 2.5, double -0.0, double 0x7FF0000000000000]
@ints = global [5 x i32] [i32 1, i32 -2, i32 0, i32 2147483647, i32 7]
@padded = global %struct.padded { i8 1, i32 2, double 3.0, i16 4 }
@nested = constant %struct.nested { [3 x i16] [i16 10, i16 20, i16 30], %struct.padded { i8 5, i32 6, double 7.0, i16 8 }, ptr getelementptr (i8, ptr @ints, i64 8) }
@packed = global <{ i8, i32 }> <{ i8 9, i32 10 }>
@vector = global <4 x i32> <i32 11, i32 12, i32 13, i32 14>
@to_global = global ptr @padded
@to_field = global ptr getelementptr inbounds (%struct.padded, ptr @padded, i64 0, i32 2)
@to_function = constant ptr @answer
@to_element = global ptr getelementptr inbounds ([5 x i32], ptr @ints, i64 0, i64 3)
@string = private unnamed_addr constant [6 x i8] c"hello\00"
@to_string = global ptr @string
@weak = linkonce_odr global i32 42
@hidden = hidden global i32 43
@common = common global i64 0, align 8
@constructed = global i32 0
@in_section = global i32 44, section ".mydata"
@in_comdat = linkonce_odr global i32 45, comdat($grp)
@"quoted name" = global i32 46
@0 = global i32 47
@to_unnamed = global ptr @0
@relative = constant i32 trunc (i64 sub (i64 ptrtoint (ptr @ints to i64), i64 ptrtoint (ptr @relative to i64)) to i32)
@float_bits = global i32 bitcast (float 1.0 to i32)
@extracted = global i32 extractelement (<2 x i32> <i32 48, i32 49>, i32 1)

@llvm.global_ctors = appending global [1 x { i32, ptr, ptr }] [{ i32, ptr, ptr } { i32 65535, ptr @construct, ptr null }]
@llvm.used = appending global [1 x ptr] [ptr @hidden], section "llvm.metadata"

define i32 @answer() {
  ret i32 42
}

define internal void @construct() {
  store i32 99, ptr @constructed
  ret void
}
