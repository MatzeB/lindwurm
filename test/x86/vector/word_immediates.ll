; Word permutations and scalar-built zero vectors without constant masks.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define void @word_low(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = shufflevector <8 x i16> %x, <8 x i16> %y, <8 x i32> <i32 3, i32 2, i32 0, i32 1, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @word_high(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = shufflevector <8 x i16> %x, <8 x i16> %y, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 7, i32 4, i32 6, i32 5>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @word_short(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <4 x i16>, ptr %a, align 1
  %y = load <4 x i16>, ptr %b, align 1
  %r = shufflevector <4 x i16> %x, <4 x i16> %y, <4 x i32> <i32 0, i32 1, i32 0, i32 0>
  store <4 x i16> %r, ptr %out, align 1
  ret void
}

define void @word_second(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = shufflevector <8 x i16> %x, <8 x i16> %y, <8 x i32> <i32 9, i32 8, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @word_cross(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = shufflevector <8 x i16> %x, <8 x i16> %y, <8 x i32> <i32 4, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @word_both(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = shufflevector <8 x i16> %x, <8 x i16> %y, <8 x i32> <i32 3, i32 2, i32 0, i32 1, i32 7, i32 4, i32 6, i32 5>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @word_mixed(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = shufflevector <8 x i16> %x, <8 x i16> %y, <8 x i32> <i32 0, i32 9, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @word_undef(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = shufflevector <8 x i16> %x, <8 x i16> %y, <8 x i32> <i32 poison, i32 2, i32 0, i32 poison, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @build_byte(i32 %v, ptr %out) #0 {
  %n = trunc i32 %v to i8
  %r = insertelement <16 x i8> zeroinitializer, i8 %n, i64 0
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @build_word(i32 %v, ptr %out) #0 {
  %n = trunc i32 %v to i16
  %r = insertelement <8 x i16> zeroinitializer, i16 %n, i64 0
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @build_dword(i32 %v, ptr %out) #1 {
  %r = insertelement <4 x i32> zeroinitializer, i32 %v, i64 0
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @build_qword(i64 %v, ptr %out) #1 {
  %r = insertelement <2 x i64> zeroinitializer, i64 %v, i64 0
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @build_byte_load(ptr %in, ptr %out) #1 {
  %v = load i8, ptr %in, align 1
  %r = insertelement <16 x i8> zeroinitializer, i8 %v, i64 0
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @build_word_load(ptr %in, ptr %out) #1 {
  %v = load i16, ptr %in, align 1
  %r = insertelement <8 x i16> zeroinitializer, i16 %v, i64 0
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @build_dword_load(ptr %in, ptr %out) #1 {
  %v = load i32, ptr %in, align 1
  %r = insertelement <4 x i32> zeroinitializer, i32 %v, i64 0
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @build_qword_load(ptr %in, ptr %out) #1 {
  %v = load i64, ptr %in, align 1
  %r = insertelement <2 x i64> zeroinitializer, i64 %v, i64 0
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

; Defined nonzero lanes and nonzero insertion indices must survive.
define void @word_nonzero(i32 %v, ptr %out) #0 {
  %n = trunc i32 %v to i16
  %r = insertelement <8 x i16> <i16 0, i16 7, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0>, i16 %n, i64 0
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @word_other_index(i32 %v, ptr %out) #0 {
  %n = trunc i32 %v to i16
  %r = insertelement <8 x i16> zeroinitializer, i16 %n, i64 2
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

; PAQ8p ContextMap::mix1's null-state update builds <v, 0, v, v>.
define void @word_paq(i32 %v, ptr %out) #1 {
  %n = trunc i32 %v to i16
  %r = insertelement <4 x i16> <i16 poison, i16 0, i16 poison, i16 poison>, i16 %n, i64 0
  %s = shufflevector <4 x i16> %r, <4 x i16> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 0>
  store <4 x i16> %s, ptr %out, align 1
  ret void
}

attributes #0 = { "target-cpu"="x86-64" }
attributes #1 = { "target-cpu"="haswell" }

; An escaping inserted vector retains its own defined zero lane.
define void @word_paq_shared(i32 %v, ptr %out) #1 {
  %n = trunc i32 %v to i16
  %r = insertelement <4 x i16> <i16 poison, i16 0, i16 poison, i16 poison>, i16 %n, i64 0
  %s = shufflevector <4 x i16> %r, <4 x i16> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 0>
  %save = getelementptr i8, ptr %out, i64 8
  store <4 x i16> %r, ptr %save, align 1
  store <4 x i16> %s, ptr %out, align 1
  ret void
}

; Upper scalar repetitions cannot be replaced by MOVD's high zero words.
define void @word_scalar_upper(i32 %v, ptr %out) #1 {
  %n = trunc i32 %v to i16
  %r = insertelement <8 x i16> zeroinitializer, i16 %n, i64 0
  %s = shufflevector <8 x i16> %r, <8 x i16> poison, <8 x i32> <i32 0, i32 1, i32 0, i32 0, i32 0, i32 5, i32 6, i32 7>
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @word_nonzero_shuffle(i32 %v, ptr %out) #1 {
  %n = trunc i32 %v to i16
  %r = insertelement <4 x i16> <i16 0, i16 7, i16 0, i16 0>, i16 %n, i64 0
  %s = shufflevector <4 x i16> %r, <4 x i16> poison, <4 x i32> <i32 0, i32 1, i32 0, i32 0>
  store <4 x i16> %s, ptr %out, align 1
  ret void
}

; MOVD also supplies the zero high half of a full XMM result.
define void @word_scalar_wide(i32 %v, ptr %out) #1 {
  %n = trunc i32 %v to i16
  %r = insertelement <8 x i16> zeroinitializer, i16 %n, i64 0
  %s = shufflevector <8 x i16> %r, <8 x i16> poison, <8 x i32> <i32 0, i32 1, i32 0, i32 0, i32 4, i32 5, i32 6, i32 7>
  store <8 x i16> %s, ptr %out, align 1
  ret void
}
