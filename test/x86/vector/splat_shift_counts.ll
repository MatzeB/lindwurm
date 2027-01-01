; Vector shifts whose count is a loaded integer in every lane. The shift
; takes the scalar behind the splat, which then has to be in a general
; register: such a read is no broadcast from memory, also where the splat
; has other readers, is split, or is read in another block.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define <8 x i32> @shl_i32(ptr %p, <8 x i32> %x) #0 {
  %v = load i32, ptr %p, align 4
  %i = insertelement <8 x i32> poison, i32 %v, i64 0
  %s = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %r = shl <8 x i32> %x, %s
  ret <8 x i32> %r
}

define <2 x i64> @lshr_i64(ptr %p, <2 x i64> %x) #0 {
  %v = load i64, ptr %p, align 8
  %i = insertelement <2 x i64> poison, i64 %v, i64 0
  %s = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %r = lshr <2 x i64> %x, %s
  ret <2 x i64> %r
}

define <8 x i16> @ashr_i16_and_add(ptr %p, <8 x i16> %x) #0 {
  %v = load i16, ptr %p, align 2
  %i = insertelement <8 x i16> poison, i16 %v, i64 0
  %s = shufflevector <8 x i16> %i, <8 x i16> poison, <8 x i32> zeroinitializer
  %a = ashr <8 x i16> %x, %s
  %r = add <8 x i16> %a, %s
  ret <8 x i16> %r
}

define <4 x i32> @low_half(ptr %p, <4 x i32> %x) #0 {
  %v = load i32, ptr %p, align 4
  %i = insertelement <8 x i32> poison, i32 %v, i64 0
  %s = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %h = shufflevector <8 x i32> %s, <8 x i32> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %r = shl <4 x i32> %x, %h
  ret <4 x i32> %r
}

define <4 x i32> @other_block(ptr %p, <4 x i32> %x, i1 %c) #0 {
  %v = load i32, ptr %p, align 4
  %i = insertelement <4 x i32> poison, i32 %v, i64 0
  %s = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  br i1 %c, label %shift, label %done
shift:
  %a = lshr <4 x i32> %x, %s
  br label %done
done:
  %r = phi <4 x i32> [ %a, %shift ], [ %x, %0 ]
  ret <4 x i32> %r
}

; The value shifted may still be broadcast.
define <4 x i32> @shifted(ptr %p, <4 x i32> %x) #0 {
  %v = load i32, ptr %p, align 4
  %i = insertelement <4 x i32> poison, i32 %v, i64 0
  %s = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %r = shl <4 x i32> %s, %x
  ret <4 x i32> %r
}

attributes #0 = { nounwind "target-cpu"="haswell" }
