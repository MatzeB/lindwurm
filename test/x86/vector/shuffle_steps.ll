; Shuffles of two vectors in memory that take one or a few of the steps of
; plan_shuffle() (x86/isel/shuffle_plan.py), in XMM, YMM and ZMM registers: the
; suffix names the CPU, x86-64 (sse2), x86-64-v2, haswell (v3), skylake-avx512
; (skx, no VBMI) and znver4. The one function that reads each vector folds its
; load where the instruction has it as its last operand.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @unpack_low_bytes_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = shufflevector <16 x i8> %x, <16 x i8> %y,
    <16 x i32> <i32 0, i32 16, i32 1, i32 17, i32 2, i32 18, i32 3, i32 19, i32 4, i32 20, i32 5, i32 21, i32 6, i32 22, i32 7, i32 23>
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @unpack_high_words_swapped_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = shufflevector <8 x i16> %x, <8 x i16> %y,
    <8 x i32> <i32 12, i32 4, i32 13, i32 5, i32 14, i32 6, i32 15, i32 7>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @unpack_low_floats_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <4 x float>, ptr %a, align 1
  %y = load <4 x float>, ptr %b, align 1
  %r = shufflevector <4 x float> %x, <4 x float> %y,
    <4 x i32> <i32 0, i32 4, i32 1, i32 5>
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @unpack_high_doubles_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <2 x double>, ptr %a, align 1
  %y = load <2 x double>, ptr %b, align 1
  %r = shufflevector <2 x double> %x, <2 x double> %y,
    <2 x i32> <i32 1, i32 3>
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @align_bytes_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = shufflevector <16 x i8> %x, <16 x i8> %y,
    <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20>
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @low_words_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <8 x i16>, ptr %a, align 1
  %r = shufflevector <8 x i16> %x, <8 x i16> poison,
    <8 x i32> <i32 2, i32 0, i32 3, i32 1, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @bytes_one_input_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <16 x i8>, ptr %a, align 1
  %r = shufflevector <16 x i8> %x, <16 x i8> poison,
    <16 x i32> <i32 10, i32 4, i32 12, i32 1, i32 2, i32 3, i32 11, i32 1, i32 6, i32 1, i32 2, i32 13, i32 13, i32 2, i32 7, i32 2>
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @bytes_two_inputs_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = shufflevector <16 x i8> %x, <16 x i8> %y,
    <16 x i32> <i32 13, i32 3, i32 17, i32 1, i32 1, i32 25, i32 4, i32 9, i32 3, i32 11, i32 2, i32 22, i32 29, i32 30, i32 27, i32 7>
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @shufps_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <4 x float>, ptr %a, align 1
  %y = load <4 x float>, ptr %b, align 1
  %r = shufflevector <4 x float> %x, <4 x float> %y,
    <4 x i32> <i32 1, i32 3, i32 6, i32 4>
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @bytes_in_place_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = shufflevector <16 x i8> %x, <16 x i8> %y,
    <16 x i32> <i32 0, i32 1, i32 18, i32 19, i32 20, i32 21, i32 22, i32 7, i32 8, i32 25, i32 10, i32 27, i32 12, i32 29, i32 30, i32 15>
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @dwords_twice_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <4 x i32>, ptr %a, align 1
  %r = shufflevector <4 x i32> %x, <4 x i32> poison,
    <4 x i32> <i32 0, i32 0, i32 1, i32 1>
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @qwords_reversed_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <2 x double>, ptr %a, align 1
  %r = shufflevector <2 x double> %x, <2 x double> poison,
    <2 x i32> <i32 1, i32 0>
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @unpack_low_bytes_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <32 x i8>, ptr %a, align 1
  %y = load <32 x i8>, ptr %b, align 1
  %r = shufflevector <32 x i8> %x, <32 x i8> %y,
    <32 x i32> <i32 0, i32 32, i32 1, i32 33, i32 2, i32 34, i32 3, i32 35, i32 4, i32 36, i32 5, i32 37, i32 6, i32 38, i32 7, i32 39, i32 16, i32 48, i32 17, i32 49, i32 18, i32 50, i32 19, i32 51, i32 20, i32 52, i32 21, i32 53, i32 22, i32 54, i32 23, i32 55>
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @unpack_high_words_swapped_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <16 x i16>, ptr %a, align 1
  %y = load <16 x i16>, ptr %b, align 1
  %r = shufflevector <16 x i16> %x, <16 x i16> %y,
    <16 x i32> <i32 20, i32 4, i32 21, i32 5, i32 22, i32 6, i32 23, i32 7, i32 28, i32 12, i32 29, i32 13, i32 30, i32 14, i32 31, i32 15>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @unpack_low_floats_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <8 x float>, ptr %a, align 1
  %y = load <8 x float>, ptr %b, align 1
  %r = shufflevector <8 x float> %x, <8 x float> %y,
    <8 x i32> <i32 0, i32 8, i32 1, i32 9, i32 4, i32 12, i32 5, i32 13>
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @unpack_high_doubles_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <4 x double>, ptr %a, align 1
  %y = load <4 x double>, ptr %b, align 1
  %r = shufflevector <4 x double> %x, <4 x double> %y,
    <4 x i32> <i32 1, i32 5, i32 3, i32 7>
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @align_bytes_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <32 x i8>, ptr %a, align 1
  %y = load <32 x i8>, ptr %b, align 1
  %r = shufflevector <32 x i8> %x, <32 x i8> %y,
    <32 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 32, i32 33, i32 34, i32 35, i32 36, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31, i32 48, i32 49, i32 50, i32 51, i32 52>
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @low_words_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <16 x i16>, ptr %a, align 1
  %r = shufflevector <16 x i16> %x, <16 x i16> poison,
    <16 x i32> <i32 2, i32 0, i32 3, i32 1, i32 4, i32 5, i32 6, i32 7, i32 10, i32 8, i32 11, i32 9, i32 12, i32 13, i32 14, i32 15>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @bytes_one_input_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <32 x i8>, ptr %a, align 1
  %r = shufflevector <32 x i8> %x, <32 x i8> poison,
    <32 x i32> <i32 2, i32 10, i32 10, i32 11, i32 15, i32 14, i32 2, i32 2, i32 8, i32 15, i32 2, i32 1, i32 9, i32 14, i32 9, i32 12, i32 27, i32 16, i32 30, i32 27, i32 21, i32 19, i32 31, i32 17, i32 22, i32 25, i32 20, i32 23, i32 28, i32 28, i32 31, i32 18>
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @bytes_two_inputs_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <32 x i8>, ptr %a, align 1
  %y = load <32 x i8>, ptr %b, align 1
  %r = shufflevector <32 x i8> %x, <32 x i8> %y,
    <32 x i32> <i32 37, i32 44, i32 36, i32 40, i32 43, i32 7, i32 2, i32 4, i32 7, i32 15, i32 40, i32 0, i32 45, i32 10, i32 33, i32 44, i32 60, i32 51, i32 28, i32 22, i32 54, i32 21, i32 26, i32 19, i32 20, i32 27, i32 18, i32 28, i32 56, i32 59, i32 19, i32 63>
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @shufps_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <8 x float>, ptr %a, align 1
  %y = load <8 x float>, ptr %b, align 1
  %r = shufflevector <8 x float> %x, <8 x float> %y,
    <8 x i32> <i32 1, i32 3, i32 10, i32 8, i32 5, i32 7, i32 14, i32 12>
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @bytes_in_place_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <32 x i8>, ptr %a, align 1
  %y = load <32 x i8>, ptr %b, align 1
  %r = shufflevector <32 x i8> %x, <32 x i8> %y,
    <32 x i32> <i32 32, i32 33, i32 34, i32 3, i32 4, i32 5, i32 38, i32 39, i32 40, i32 9, i32 10, i32 11, i32 44, i32 13, i32 14, i32 47, i32 16, i32 49, i32 50, i32 19, i32 52, i32 21, i32 54, i32 23, i32 24, i32 25, i32 58, i32 27, i32 28, i32 61, i32 62, i32 31>
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @dwords_twice_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <8 x i32>, ptr %a, align 1
  %r = shufflevector <8 x i32> %x, <8 x i32> poison,
    <8 x i32> <i32 0, i32 0, i32 1, i32 1, i32 4, i32 4, i32 5, i32 5>
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @qwords_reversed_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <4 x double>, ptr %a, align 1
  %r = shufflevector <4 x double> %x, <4 x double> poison,
    <4 x i32> <i32 1, i32 0, i32 3, i32 2>
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @unpack_low_bytes_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = shufflevector <64 x i8> %x, <64 x i8> %y,
    <64 x i32> <i32 0, i32 64, i32 1, i32 65, i32 2, i32 66, i32 3, i32 67, i32 4, i32 68, i32 5, i32 69, i32 6, i32 70, i32 7, i32 71, i32 16, i32 80, i32 17, i32 81, i32 18, i32 82, i32 19, i32 83, i32 20, i32 84, i32 21, i32 85, i32 22, i32 86, i32 23, i32 87, i32 32, i32 96, i32 33, i32 97, i32 34, i32 98, i32 35, i32 99, i32 36, i32 100, i32 37, i32 101, i32 38, i32 102, i32 39, i32 103, i32 48, i32 112, i32 49, i32 113, i32 50, i32 114, i32 51, i32 115, i32 52, i32 116, i32 53, i32 117, i32 54, i32 118, i32 55, i32 119>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @unpack_high_words_swapped_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <32 x i16>, ptr %a, align 1
  %y = load <32 x i16>, ptr %b, align 1
  %r = shufflevector <32 x i16> %x, <32 x i16> %y,
    <32 x i32> <i32 36, i32 4, i32 37, i32 5, i32 38, i32 6, i32 39, i32 7, i32 44, i32 12, i32 45, i32 13, i32 46, i32 14, i32 47, i32 15, i32 52, i32 20, i32 53, i32 21, i32 54, i32 22, i32 55, i32 23, i32 60, i32 28, i32 61, i32 29, i32 62, i32 30, i32 63, i32 31>
  store <32 x i16> %r, ptr %out, align 1
  ret void
}

define void @unpack_low_floats_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <16 x float>, ptr %a, align 1
  %y = load <16 x float>, ptr %b, align 1
  %r = shufflevector <16 x float> %x, <16 x float> %y,
    <16 x i32> <i32 0, i32 16, i32 1, i32 17, i32 4, i32 20, i32 5, i32 21, i32 8, i32 24, i32 9, i32 25, i32 12, i32 28, i32 13, i32 29>
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @unpack_high_doubles_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <8 x double>, ptr %a, align 1
  %y = load <8 x double>, ptr %b, align 1
  %r = shufflevector <8 x double> %x, <8 x double> %y,
    <8 x i32> <i32 1, i32 9, i32 3, i32 11, i32 5, i32 13, i32 7, i32 15>
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @align_bytes_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = shufflevector <64 x i8> %x, <64 x i8> %y,
    <64 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 64, i32 65, i32 66, i32 67, i32 68, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31, i32 80, i32 81, i32 82, i32 83, i32 84, i32 37, i32 38, i32 39, i32 40, i32 41, i32 42, i32 43, i32 44, i32 45, i32 46, i32 47, i32 96, i32 97, i32 98, i32 99, i32 100, i32 53, i32 54, i32 55, i32 56, i32 57, i32 58, i32 59, i32 60, i32 61, i32 62, i32 63, i32 112, i32 113, i32 114, i32 115, i32 116>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @low_words_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <32 x i16>, ptr %a, align 1
  %r = shufflevector <32 x i16> %x, <32 x i16> poison,
    <32 x i32> <i32 2, i32 0, i32 3, i32 1, i32 4, i32 5, i32 6, i32 7, i32 10, i32 8, i32 11, i32 9, i32 12, i32 13, i32 14, i32 15, i32 18, i32 16, i32 19, i32 17, i32 20, i32 21, i32 22, i32 23, i32 26, i32 24, i32 27, i32 25, i32 28, i32 29, i32 30, i32 31>
  store <32 x i16> %r, ptr %out, align 1
  ret void
}

define void @bytes_one_input_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %r = shufflevector <64 x i8> %x, <64 x i8> poison,
    <64 x i32> <i32 0, i32 8, i32 15, i32 8, i32 6, i32 11, i32 14, i32 11, i32 11, i32 2, i32 7, i32 3, i32 7, i32 15, i32 6, i32 10, i32 22, i32 31, i32 16, i32 31, i32 27, i32 18, i32 19, i32 28, i32 22, i32 31, i32 21, i32 29, i32 26, i32 18, i32 28, i32 30, i32 44, i32 34, i32 37, i32 37, i32 36, i32 32, i32 36, i32 46, i32 36, i32 47, i32 43, i32 36, i32 36, i32 32, i32 32, i32 35, i32 52, i32 61, i32 54, i32 54, i32 48, i32 56, i32 54, i32 57, i32 55, i32 58, i32 56, i32 61, i32 52, i32 49, i32 59, i32 62>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @bytes_two_inputs_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = shufflevector <64 x i8> %x, <64 x i8> %y,
    <64 x i32> <i32 13, i32 4, i32 14, i32 0, i32 5, i32 15, i32 65, i32 15, i32 1, i32 70, i32 1, i32 14, i32 66, i32 10, i32 72, i32 15, i32 24, i32 30, i32 29, i32 92, i32 26, i32 87, i32 18, i32 25, i32 84, i32 84, i32 84, i32 23, i32 92, i32 21, i32 85, i32 92, i32 45, i32 107, i32 98, i32 96, i32 110, i32 96, i32 106, i32 34, i32 39, i32 98, i32 40, i32 101, i32 100, i32 104, i32 100, i32 42, i32 56, i32 117, i32 114, i32 48, i32 56, i32 55, i32 56, i32 62, i32 122, i32 56, i32 49, i32 51, i32 56, i32 53, i32 121, i32 118>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @shufps_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <16 x float>, ptr %a, align 1
  %y = load <16 x float>, ptr %b, align 1
  %r = shufflevector <16 x float> %x, <16 x float> %y,
    <16 x i32> <i32 1, i32 3, i32 18, i32 16, i32 5, i32 7, i32 22, i32 20, i32 9, i32 11, i32 26, i32 24, i32 13, i32 15, i32 30, i32 28>
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @bytes_in_place_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = shufflevector <64 x i8> %x, <64 x i8> %y,
    <64 x i32> <i32 64, i32 1, i32 66, i32 67, i32 4, i32 69, i32 6, i32 7, i32 8, i32 9, i32 74, i32 11, i32 76, i32 13, i32 78, i32 79, i32 80, i32 81, i32 18, i32 19, i32 84, i32 21, i32 22, i32 87, i32 88, i32 25, i32 26, i32 27, i32 28, i32 93, i32 94, i32 31, i32 32, i32 33, i32 98, i32 99, i32 36, i32 101, i32 38, i32 103, i32 40, i32 41, i32 106, i32 107, i32 44, i32 109, i32 110, i32 111, i32 112, i32 49, i32 50, i32 115, i32 52, i32 117, i32 54, i32 55, i32 120, i32 121, i32 58, i32 123, i32 124, i32 61, i32 62, i32 63>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @dwords_twice_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <16 x i32>, ptr %a, align 1
  %r = shufflevector <16 x i32> %x, <16 x i32> poison,
    <16 x i32> <i32 0, i32 0, i32 1, i32 1, i32 4, i32 4, i32 5, i32 5, i32 8, i32 8, i32 9, i32 9, i32 12, i32 12, i32 13, i32 13>
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @qwords_reversed_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <8 x double>, ptr %a, align 1
  %r = shufflevector <8 x double> %x, <8 x double> poison,
    <8 x i32> <i32 1, i32 0, i32 3, i32 2, i32 5, i32 4, i32 7, i32 6>
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @lanes_one_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <8 x i64>, ptr %a, align 1
  %r = shufflevector <8 x i64> %x, <8 x i64> poison,
    <8 x i32> <i32 6, i32 7, i32 2, i32 3, i32 0, i32 1, i32 4, i32 5>
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @lanes_two_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <16 x float>, ptr %a, align 1
  %y = load <16 x float>, ptr %b, align 1
  %r = shufflevector <16 x float> %x, <16 x float> %y,
    <16 x i32> <i32 8, i32 9, i32 10, i32 11, i32 0, i32 1, i32 2, i32 3, i32 20, i32 21, i32 22, i32 23, i32 28, i32 29, i32 30, i32 31>
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @rotate_dwords_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <16 x i32>, ptr %a, align 1
  %y = load <16 x i32>, ptr %b, align 1
  %r = shufflevector <16 x i32> %x, <16 x i32> %y,
    <16 x i32> <i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20>
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @rotate_bytes_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = shufflevector <64 x i8> %x, <64 x i8> %y,
    <64 x i32> <i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31, i32 32, i32 33, i32 34, i32 35, i32 36, i32 37, i32 38, i32 39, i32 40, i32 41, i32 42, i32 43, i32 44, i32 45, i32 46, i32 47, i32 48, i32 49, i32 50, i32 51, i32 52, i32 53, i32 54, i32 55, i32 56, i32 57, i32 58, i32 59, i32 60, i32 61, i32 62, i32 63, i32 64, i32 65, i32 66, i32 67, i32 68, i32 69, i32 70, i32 71, i32 72, i32 73, i32 74, i32 75, i32 76, i32 77, i32 78, i32 79, i32 80, i32 81, i32 82, i32 83, i32 84>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @rotate_one_bytes_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %r = shufflevector <64 x i8> %x, <64 x i8> poison,
    <64 x i32> <i32 53, i32 54, i32 55, i32 56, i32 57, i32 58, i32 59, i32 60, i32 61, i32 62, i32 63, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30, i32 31, i32 32, i32 33, i32 34, i32 35, i32 36, i32 37, i32 38, i32 39, i32 40, i32 41, i32 42, i32 43, i32 44, i32 45, i32 46, i32 47, i32 48, i32 49, i32 50, i32 51, i32 52>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @reverse_bytes_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %r = shufflevector <64 x i8> %x, <64 x i8> poison,
    <64 x i32> <i32 63, i32 62, i32 61, i32 60, i32 59, i32 58, i32 57, i32 56, i32 55, i32 54, i32 53, i32 52, i32 51, i32 50, i32 49, i32 48, i32 47, i32 46, i32 45, i32 44, i32 43, i32 42, i32 41, i32 40, i32 39, i32 38, i32 37, i32 36, i32 35, i32 34, i32 33, i32 32, i32 31, i32 30, i32 29, i32 28, i32 27, i32 26, i32 25, i32 24, i32 23, i32 22, i32 21, i32 20, i32 19, i32 18, i32 17, i32 16, i32 15, i32 14, i32 13, i32 12, i32 11, i32 10, i32 9, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @even_bytes_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = shufflevector <64 x i8> %x, <64 x i8> %y,
    <64 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14, i32 16, i32 18, i32 20, i32 22, i32 24, i32 26, i32 28, i32 30, i32 32, i32 34, i32 36, i32 38, i32 40, i32 42, i32 44, i32 46, i32 48, i32 50, i32 52, i32 54, i32 56, i32 58, i32 60, i32 62, i32 64, i32 66, i32 68, i32 70, i32 72, i32 74, i32 76, i32 78, i32 80, i32 82, i32 84, i32 86, i32 88, i32 90, i32 92, i32 94, i32 96, i32 98, i32 100, i32 102, i32 104, i32 106, i32 108, i32 110, i32 112, i32 114, i32 116, i32 118, i32 120, i32 122, i32 124, i32 126>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @any_bytes_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = shufflevector <64 x i8> %x, <64 x i8> %y,
    <64 x i32> <i32 23, i32 67, i32 22, i32 36, i32 102, i32 10, i32 100, i32 5, i32 76, i32 77, i32 59, i32 21, i32 39, i32 99, i32 83, i32 126, i32 38, i32 72, i32 37, i32 11, i32 109, i32 35, i32 4, i32 58, i32 21, i32 7, i32 10, i32 34, i32 92, i32 26, i32 96, i32 115, i32 12, i32 4, i32 62, i32 125, i32 67, i32 0, i32 116, i32 17, i32 23, i32 16, i32 121, i32 64, i32 19, i32 67, i32 60, i32 52, i32 59, i32 117, i32 126, i32 97, i32 19, i32 122, i32 73, i32 11, i32 50, i32 19, i32 37, i32 84, i32 65, i32 77, i32 34, i32 3>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @any_bytes_one_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %r = shufflevector <64 x i8> %x, <64 x i8> poison,
    <64 x i32> <i32 61, i32 7, i32 62, i32 34, i32 12, i32 27, i32 62, i32 37, i32 36, i32 59, i32 59, i32 59, i32 15, i32 25, i32 39, i32 10, i32 60, i32 2, i32 37, i32 58, i32 9, i32 57, i32 34, i32 49, i32 26, i32 26, i32 9, i32 11, i32 18, i32 33, i32 46, i32 16, i32 35, i32 14, i32 46, i32 29, i32 63, i32 62, i32 50, i32 3, i32 20, i32 0, i32 62, i32 57, i32 51, i32 38, i32 18, i32 53, i32 44, i32 48, i32 40, i32 15, i32 42, i32 0, i32 41, i32 43, i32 50, i32 15, i32 25, i32 1, i32 37, i32 32, i32 47, i32 8>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @any_bytes_512_zn4(ptr %out, ptr %a, ptr %b) #2 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = shufflevector <64 x i8> %x, <64 x i8> %y,
    <64 x i32> <i32 100, i32 99, i32 19, i32 92, i32 109, i32 70, i32 12, i32 71, i32 26, i32 13, i32 73, i32 38, i32 63, i32 68, i32 111, i32 80, i32 48, i32 95, i32 109, i32 7, i32 102, i32 52, i32 20, i32 12, i32 105, i32 115, i32 35, i32 73, i32 124, i32 12, i32 32, i32 43, i32 120, i32 106, i32 87, i32 72, i32 76, i32 65, i32 66, i32 103, i32 61, i32 77, i32 123, i32 100, i32 30, i32 42, i32 41, i32 19, i32 53, i32 127, i32 56, i32 115, i32 85, i32 115, i32 109, i32 35, i32 49, i32 62, i32 23, i32 44, i32 87, i32 23, i32 81, i32 61>
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @any_words_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <32 x i16>, ptr %a, align 1
  %y = load <32 x i16>, ptr %b, align 1
  %r = shufflevector <32 x i16> %x, <32 x i16> %y,
    <32 x i32> <i32 47, i32 33, i32 25, i32 2, i32 52, i32 49, i32 52, i32 26, i32 48, i32 34, i32 43, i32 7, i32 63, i32 35, i32 46, i32 16, i32 27, i32 11, i32 34, i32 31, i32 49, i32 51, i32 57, i32 55, i32 39, i32 2, i32 16, i32 4, i32 54, i32 60, i32 62, i32 0>
  store <32 x i16> %r, ptr %out, align 1
  ret void
}

define void @splat_word_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <32 x i16>, ptr %a, align 1
  %r = shufflevector <32 x i16> %x, <32 x i16> poison,
    <32 x i32> <i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0>
  store <32 x i16> %r, ptr %out, align 1
  ret void
}

define void @qwords_by_immediate_512_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <8 x double>, ptr %a, align 1
  %r = shufflevector <8 x double> %x, <8 x double> poison,
    <8 x i32> <i32 2, i32 0, i32 3, i32 3, i32 6, i32 4, i32 7, i32 7>
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @halves_one_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <4 x i64>, ptr %a, align 1
  %r = shufflevector <4 x i64> %x, <4 x i64> poison,
    <4 x i32> <i32 2, i32 3, i32 2, i32 3>
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @halves_two_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <4 x i64>, ptr %a, align 1
  %y = load <4 x i64>, ptr %b, align 1
  %r = shufflevector <4 x i64> %x, <4 x i64> %y,
    <4 x i32> <i32 6, i32 7, i32 0, i32 1>
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @halves_two_swapped_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <4 x double>, ptr %a, align 1
  %y = load <4 x double>, ptr %b, align 1
  %r = shufflevector <4 x double> %x, <4 x double> %y,
    <4 x i32> <i32 2, i32 3, i32 4, i32 5>
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @any_bytes_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <32 x i8>, ptr %a, align 1
  %y = load <32 x i8>, ptr %b, align 1
  %r = shufflevector <32 x i8> %x, <32 x i8> %y,
    <32 x i32> <i32 9, i32 50, i32 59, i32 57, i32 31, i32 13, i32 28, i32 19, i32 19, i32 13, i32 58, i32 10, i32 5, i32 0, i32 16, i32 29, i32 4, i32 38, i32 16, i32 32, i32 55, i32 14, i32 12, i32 9, i32 38, i32 24, i32 49, i32 33, i32 28, i32 0, i32 1, i32 38>
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @any_bytes_256_zn4(ptr %out, ptr %a, ptr %b) #2 {
  %x = load <32 x i8>, ptr %a, align 1
  %y = load <32 x i8>, ptr %b, align 1
  %r = shufflevector <32 x i8> %x, <32 x i8> %y,
    <32 x i32> <i32 58, i32 35, i32 40, i32 31, i32 60, i32 30, i32 31, i32 3, i32 52, i32 39, i32 7, i32 2, i32 24, i32 63, i32 53, i32 10, i32 32, i32 29, i32 54, i32 47, i32 29, i32 63, i32 4, i32 43, i32 53, i32 46, i32 50, i32 25, i32 0, i32 37, i32 8, i32 26>
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @any_words_256_skx(ptr %out, ptr %a, ptr %b) #1 {
  %x = load <16 x i16>, ptr %a, align 1
  %y = load <16 x i16>, ptr %b, align 1
  %r = shufflevector <16 x i16> %x, <16 x i16> %y,
    <16 x i32> <i32 31, i32 12, i32 19, i32 12, i32 14, i32 29, i32 14, i32 16, i32 18, i32 6, i32 31, i32 11, i32 14, i32 31, i32 26, i32 3>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @any_words_one_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <16 x i16>, ptr %a, align 1
  %r = shufflevector <16 x i16> %x, <16 x i16> poison,
    <16 x i32> <i32 4, i32 12, i32 1, i32 6, i32 0, i32 4, i32 13, i32 1, i32 1, i32 5, i32 12, i32 14, i32 10, i32 3, i32 2, i32 5>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @words_in_place_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <16 x i16>, ptr %a, align 1
  %y = load <16 x i16>, ptr %b, align 1
  %r = shufflevector <16 x i16> %x, <16 x i16> %y,
    <16 x i32> <i32 0, i32 17, i32 18, i32 3, i32 20, i32 5, i32 6, i32 23, i32 8, i32 25, i32 26, i32 11, i32 28, i32 13, i32 14, i32 31>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @interleave_dwords_256_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <8 x i32>, ptr %a, align 1
  %y = load <8 x i32>, ptr %b, align 1
  %r = shufflevector <8 x i32> %x, <8 x i32> %y,
    <8 x i32> <i32 0, i32 8, i32 1, i32 9, i32 2, i32 10, i32 3, i32 11>
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @insert_float_128_v2(ptr %out, ptr %a, ptr %b) #3 {
  %x = load <4 x float>, ptr %a, align 1
  %y = load <4 x float>, ptr %b, align 1
  %r = shufflevector <4 x float> %x, <4 x float> %y,
    <4 x i32> <i32 0, i32 1, i32 7, i32 3>
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @words_in_place_128_v2(ptr %out, ptr %a, ptr %b) #3 {
  %x = load <8 x i16>, ptr %a, align 16
  %y = load <8 x i16>, ptr %b, align 16
  %r = shufflevector <8 x i16> %x, <8 x i16> %y,
    <8 x i32> <i32 0, i32 9, i32 10, i32 3, i32 12, i32 5, i32 6, i32 15>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @insert_float_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <4 x float>, ptr %a, align 1
  %y = load <4 x float>, ptr %b, align 1
  %r = shufflevector <4 x float> %x, <4 x float> %y,
    <4 x i32> <i32 0, i32 1, i32 7, i32 3>
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @words_in_place_128_v3(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <8 x i16>, ptr %a, align 16
  %y = load <8 x i16>, ptr %b, align 16
  %r = shufflevector <8 x i16> %x, <8 x i16> %y,
    <8 x i32> <i32 0, i32 9, i32 10, i32 3, i32 12, i32 5, i32 6, i32 15>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @any_words_128_zn4(ptr %out, ptr %a, ptr %b) #2 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = shufflevector <8 x i16> %x, <8 x i16> %y,
    <8 x i32> <i32 10, i32 6, i32 5, i32 14, i32 1, i32 9, i32 12, i32 11>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @align_words_128_v2(ptr %out, ptr %a, ptr %b) #3 {
  %x = load <8 x i16>, ptr %a, align 16
  %y = load <8 x i16>, ptr %b, align 16
  %r = shufflevector <8 x i16> %x, <8 x i16> %y,
    <8 x i32> <i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @align_words_unaligned_128_v2(ptr %out, ptr %a, ptr %b) #3 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = shufflevector <8 x i16> %x, <8 x i16> %y,
    <8 x i32> <i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @bytes_in_place_128_sse2(ptr %out, ptr %a, ptr %b) #4 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = shufflevector <16 x i8> %x, <16 x i8> %y,
    <16 x i32> <i32 16, i32 17, i32 2, i32 3, i32 4, i32 5, i32 22, i32 7, i32 24, i32 25, i32 10, i32 11, i32 28, i32 29, i32 30, i32 31>
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @words_two_inputs_128_sse2(ptr %out, ptr %a, ptr %b) #4 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = shufflevector <8 x i16> %x, <8 x i16> %y,
    <8 x i32> <i32 1, i32 7, i32 13, i32 11, i32 13, i32 8, i32 11, i32 8>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @unpack_low_bytes_128_sse2(ptr %out, ptr %a, ptr %b) #4 {
  %x = load <16 x i8>, ptr %a, align 16
  %y = load <16 x i8>, ptr %b, align 16
  %r = shufflevector <16 x i8> %x, <16 x i8> %y,
    <16 x i32> <i32 0, i32 16, i32 1, i32 17, i32 2, i32 18, i32 3, i32 19, i32 4, i32 20, i32 5, i32 21, i32 6, i32 22, i32 7, i32 23>
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

attributes #0 = { nounwind "target-cpu"="haswell" }
attributes #1 = { nounwind "min-legal-vector-width"="512" "target-cpu"="skylake-avx512" }
attributes #2 = { nounwind "min-legal-vector-width"="512" "target-cpu"="znver4" }
attributes #3 = { nounwind "target-cpu"="x86-64-v2" }
attributes #4 = { nounwind "target-cpu"="x86-64" }
