; Checks odd_shuffles.ll against the bytes of its input.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
@input = global [128 x i8] c"\03\3C\11\BC\1F\3C\2D\BC\3B\3C\49\50\57\5E\65\6C\73\02\09\10\17\1E\25\2C\33\3A\41\48\4F\56\5D\64\6B\72\01\08\0F\16\1D\24\2B\32\39\40\47\4E\55\5C\63\6A\71\00\07\0E\15\1C\23\2A\31\38\3F\46\4D\54\5B\62\69\70\77\06\0D\14\1B\22\29\30\37\3E\45\4C\53\5A\61\68\6F\76\05\0C\13\1A\21\28\2F\36\3D\44\4B\52\59\60\67\6E\75\04\0B\12\19\20\27\2E\35\3C\43\4A\51\58\5F\66\6D\74\03\0A\11\18\1F\26\2D\34"
declare void @half_v14_v8(ptr, ptr)
@name.half_v14_v8 = private constant [12 x i8] c"half_v14_v8\00"
@want.half_v14_v8 = private constant [16 x i8] c"\41\48\33\3A\09\10\73\02\49\50\3B\3C\11\BC\03\3C"
declare void @mask_v5_v2(ptr, ptr)
@name.mask_v5_v2 = private constant [11 x i8] c"mask_v5_v2\00"
@want.mask_v5_v2 = private constant [16 x i8] c"\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF"
declare void @word_v13_v5(ptr, ptr)
@name.word_v13_v5 = private constant [12 x i8] c"word_v13_v5\00"
@want.word_v13_v5 = private constant [10 x i8] c"\33\3A\03\3C\65\6C\09\10\2D\BC"
declare void @word_v14_v14(ptr, ptr)
@name.word_v14_v14 = private constant [13 x i8] c"word_v14_v14\00"
@want.word_v14_v14 = private constant [28 x i8] c"\41\48\11\BC\21\28\2D\BC\69\70\49\50\57\5E\37\3E\73\02\09\10\03\3C\25\2C\33\3A\13\1A"
declare void @byte_v27_v9(ptr, ptr)
@name.byte_v27_v9 = private constant [12 x i8] c"byte_v27_v9\00"
@want.byte_v27_v9 = private constant [9 x i8] c"\41\03\02\BC\73\6C\3C\3C\3A"
declare void @dword_v7_v3(ptr, ptr)
@name.dword_v7_v3 = private constant [12 x i8] c"dword_v7_v3\00"
@want.dword_v7_v3 = private constant [12 x i8] c"\33\3A\41\48\03\3C\11\BC\17\1E\25\2C"
declare void @float_v6_v4(ptr, ptr)
@name.float_v6_v4 = private constant [12 x i8] c"float_v6_v4\00"
@want.float_v6_v4 = private constant [16 x i8] c"\17\1E\25\2C\77\06\0D\14\03\3C\11\BC\53\5A\61\68"
declare void @qword_v3_v2(ptr, ptr)
@name.qword_v3_v2 = private constant [12 x i8] c"qword_v3_v2\00"
@want.qword_v3_v2 = private constant [16 x i8] c"\73\02\09\10\17\1E\25\2C\03\3C\11\BC\1F\3C\2D\BC"
define internal i32 @check(i32 %difference, ptr %name) {
  %same = icmp eq i32 %difference, 0
  br i1 %same, label %good, label %bad
bad:
  %p = call i32 @puts(ptr %name)
  ret i32 1
good:
  ret i32 0
}
define i32 @main() {
  %out = alloca [64 x i8], align 64
  %sum.0 = add i32 0, 0
  call void @half_v14_v8(ptr %out, ptr @input)
  %d0 = call i32 @memcmp(ptr %out, ptr @want.half_v14_v8, i64 16)
  %f0 = call i32 @check(i32 %d0, ptr @name.half_v14_v8)
  %sum.1 = add i32 %sum.0, %f0
  call void @mask_v5_v2(ptr %out, ptr @input)
  %d1 = call i32 @memcmp(ptr %out, ptr @want.mask_v5_v2, i64 16)
  %f1 = call i32 @check(i32 %d1, ptr @name.mask_v5_v2)
  %sum.2 = add i32 %sum.1, %f1
  call void @word_v13_v5(ptr %out, ptr @input)
  %d2 = call i32 @memcmp(ptr %out, ptr @want.word_v13_v5, i64 10)
  %f2 = call i32 @check(i32 %d2, ptr @name.word_v13_v5)
  %sum.3 = add i32 %sum.2, %f2
  call void @word_v14_v14(ptr %out, ptr @input)
  %d3 = call i32 @memcmp(ptr %out, ptr @want.word_v14_v14, i64 28)
  %f3 = call i32 @check(i32 %d3, ptr @name.word_v14_v14)
  %sum.4 = add i32 %sum.3, %f3
  call void @byte_v27_v9(ptr %out, ptr @input)
  %d4 = call i32 @memcmp(ptr %out, ptr @want.byte_v27_v9, i64 9)
  %f4 = call i32 @check(i32 %d4, ptr @name.byte_v27_v9)
  %sum.5 = add i32 %sum.4, %f4
  call void @dword_v7_v3(ptr %out, ptr @input)
  %d5 = call i32 @memcmp(ptr %out, ptr @want.dword_v7_v3, i64 12)
  %f5 = call i32 @check(i32 %d5, ptr @name.dword_v7_v3)
  %sum.6 = add i32 %sum.5, %f5
  call void @float_v6_v4(ptr %out, ptr @input)
  %d6 = call i32 @memcmp(ptr %out, ptr @want.float_v6_v4, i64 16)
  %f6 = call i32 @check(i32 %d6, ptr @name.float_v6_v4)
  %sum.7 = add i32 %sum.6, %f6
  call void @qword_v3_v2(ptr %out, ptr @input)
  %d7 = call i32 @memcmp(ptr %out, ptr @want.qword_v3_v2, i64 16)
  %f7 = call i32 @check(i32 %d7, ptr @name.qword_v3_v2)
  %sum.8 = add i32 %sum.7, %f7
  ret i32 %sum.8
}
