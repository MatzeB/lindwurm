; Runs the narrowed compare masks and truncations of mask_truncation.ll
; against their expected results, which a signed pack that saturated a
; lane would miss.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare void @lt_pd_dwords(ptr, ptr, ptr, ptr)
declare void @lt_pd_words(ptr, ptr, ptr, ptr)
declare void @lt_ps_words(ptr, ptr, ptr, ptr)
declare void @lt_ps_words_sse(ptr, ptr, ptr, ptr)
declare void @lt_pd_qwords(ptr, ptr, ptr, ptr)
declare void @lt_ps_words_pieces(ptr, ptr, ptr, ptr)
declare void @high_words(ptr, ptr)
declare void @high_bits17(ptr, ptr)

@pd = private constant [4 x double] [double -1.0, double 2.0, double -0.0, double -3.5], align 32
@ps = private constant [8 x float] [float -1.0, float 1.0, float -2.0, float 2.0, float 0.0, float -0.5, float 3.0, float -4.0], align 32
@x32 = private constant [4 x i32] [i32 10, i32 11, i32 12, i32 13], align 16
@y32 = private constant [4 x i32] [i32 20, i32 21, i32 22, i32 23], align 16
@x16 = private constant [8 x i16] [i16 1, i16 2, i16 3, i16 4, i16 5, i16 6, i16 7, i16 8], align 16
@y16 = private constant [8 x i16] [i16 101, i16 102, i16 103, i16 104, i16 105, i16 106, i16 107, i16 108], align 16
@x64 = private constant [4 x i64] [i64 10, i64 -11, i64 12, i64 13], align 32
@y64 = private constant [4 x i64] [i64 20, i64 21, i64 -22, i64 23], align 32
@dwords = private constant [8 x i32] [i32 2147483647, i32 -2147483648, i32 305419896, i32 -1, i32 -65536, i32 131071, i32 0, i32 -19088744], align 32

@pd.dwords = private constant [4 x i32] [i32 10, i32 21, i32 22, i32 13]
@pd.words = private constant [4 x i16] [i16 1, i16 102, i16 103, i16 4]
@ps.words = private constant [8 x i16] [i16 1, i16 102, i16 3, i16 104, i16 105, i16 6, i16 107, i16 8]
@pd.qwords = private constant [4 x i64] [i64 10, i64 21, i64 -22, i64 13]
@high.words = private constant [8 x i16] [i16 32767, i16 -32768, i16 4660, i16 -1, i16 -1, i16 1, i16 0, i16 -292]
@high.bits17 = private constant [8 x i16] [i16 -1, i16 0, i16 9320, i16 -1, i16 -2, i16 3, i16 0, i16 -583]

@name.pd_dwords = private constant [13 x i8] c"lt_pd_dwords\00"
@name.pd_words = private constant [12 x i8] c"lt_pd_words\00"
@name.ps_words = private constant [12 x i8] c"lt_ps_words\00"
@name.ps_words_sse = private constant [16 x i8] c"lt_ps_words_sse\00"
@name.pd_qwords = private constant [13 x i8] c"lt_pd_qwords\00"
@name.ps_words_pieces = private constant [19 x i8] c"lt_ps_words_pieces\00"
@name.high_words = private constant [11 x i8] c"high_words\00"
@name.high_bits17 = private constant [12 x i8] c"high_bits17\00"

define i32 @check(ptr %got, ptr %want, i64 %size, ptr %name) {
  %d = call i32 @memcmp(ptr %got, ptr %want, i64 %size)
  %ok = icmp eq i32 %d, 0
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %o32 = alloca [4 x i32], align 16
  %o16 = alloca [8 x i16], align 16
  %o64 = alloca [4 x i64], align 32
  call void @lt_pd_dwords(ptr @pd, ptr @x32, ptr @y32, ptr %o32)
  %f0 = call i32 @check(ptr %o32, ptr @pd.dwords, i64 16, ptr @name.pd_dwords)
  call void @lt_pd_words(ptr @pd, ptr @x16, ptr @y16, ptr %o16)
  %f1 = call i32 @check(ptr %o16, ptr @pd.words, i64 8, ptr @name.pd_words)
  call void @lt_ps_words(ptr @ps, ptr @x16, ptr @y16, ptr %o16)
  %f2 = call i32 @check(ptr %o16, ptr @ps.words, i64 16, ptr @name.ps_words)
  call void @lt_ps_words_sse(ptr @ps, ptr @x16, ptr @y16, ptr %o16)
  %f3 = call i32 @check(ptr %o16, ptr @ps.words, i64 8, ptr @name.ps_words_sse)
  call void @high_words(ptr @dwords, ptr %o16)
  %f4 = call i32 @check(ptr %o16, ptr @high.words, i64 16, ptr @name.high_words)
  call void @high_bits17(ptr @dwords, ptr %o16)
  %f5 = call i32 @check(ptr %o16, ptr @high.bits17, i64 16, ptr @name.high_bits17)
  %s1 = add i32 %f0, %f1
  %s2 = add i32 %s1, %f2
  %s3 = add i32 %s2, %f3
  %s4 = add i32 %s3, %f4
  call void @lt_pd_qwords(ptr @pd, ptr @x64, ptr @y64, ptr %o64)
  %f6 = call i32 @check(ptr %o64, ptr @pd.qwords, i64 32, ptr @name.pd_qwords)
  call void @lt_ps_words_pieces(ptr @ps, ptr @x16, ptr @y16, ptr %o16)
  %f7 = call i32 @check(ptr %o16, ptr @ps.words, i64 16, ptr @name.ps_words_pieces)
  %s5 = add i32 %s4, %f5
  %s6 = add i32 %s5, %f6
  %s7 = add i32 %s6, %f7
  ret i32 %s7
}
