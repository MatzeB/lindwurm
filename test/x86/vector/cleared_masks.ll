; Masks whose bits a truncation and extension, a constant or a shift clears in
; part, and vectors of their lanes that a bitcast regroups. An instruction may
; only take the mask register of a classification or a compare whole where the
; lanes it reads are all still there.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float>, <16 x float>, i16, i32 immarg)
declare <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float>, i32 immarg)
declare <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float>, <4 x float>, i8)
declare <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float>, i32 immarg)
declare <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float>, <8 x float>, i8)
declare <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float>, i32 immarg)

define void @t_class4_half_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %t = trunc i4 %b to i2
  %m = zext i2 %t to i4
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_half_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %t = trunc i4 %b to i2
  %m = zext i2 %t to i4
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_most_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %t = trunc i4 %b to i3
  %m = zext i3 %t to i4
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_most_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %t = trunc i4 %b to i3
  %m = zext i3 %t to i4
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_signed_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %t = trunc i4 %b to i2
  %m = sext i2 %t to i4
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_signed_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %t = trunc i4 %b to i2
  %m = sext i2 %t to i4
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_and_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %m = and i4 %b, 3
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_and_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %m = and i4 %b, 3
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_holes_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %m = and i4 %b, 10
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_holes_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %m = and i4 %b, 10
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_down_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %m = lshr i4 %b, 2
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_down_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %m = lshr i4 %b, 2
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_up_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %m = shl i4 %b, 2
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_up_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %m = shl i4 %b, 2
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_wide_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %t = zext i4 %b to i8
  %m = trunc i8 %t to i4
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class4_wide_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = call <4 x i1> @llvm.x86.avx512.fpclass.ps.128(<4 x float> %x, i32 64)
  %b = bitcast <4 x i1> %c to i4
  %t = zext i4 %b to i8
  %m = trunc i8 %t to i4
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_half_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %t = trunc i4 %b to i2
  %m = zext i2 %t to i4
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_half_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %t = trunc i4 %b to i2
  %m = zext i2 %t to i4
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_most_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %t = trunc i4 %b to i3
  %m = zext i3 %t to i4
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_most_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %t = trunc i4 %b to i3
  %m = zext i3 %t to i4
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_signed_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %t = trunc i4 %b to i2
  %m = sext i2 %t to i4
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_signed_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %t = trunc i4 %b to i2
  %m = sext i2 %t to i4
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_and_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %m = and i4 %b, 3
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_and_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %m = and i4 %b, 3
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_holes_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %m = and i4 %b, 10
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_holes_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %m = and i4 %b, 10
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_down_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %m = lshr i4 %b, 2
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_down_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %m = lshr i4 %b, 2
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_up_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %m = shl i4 %b, 2
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_up_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %m = shl i4 %b, 2
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_wide_select(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %t = zext i4 %b to i8
  %m = trunc i8 %t to i4
  %k = bitcast i4 %m to <4 x i1>
  %r = select <4 x i1> %k, <4 x float> zeroinitializer, <4 x float> %x
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare4_wide_masked(ptr %p, ptr %q) #0 {
  %x = load <4 x float>, ptr %p, align 1
  %c = fcmp olt <4 x float> %x, zeroinitializer
  %b = bitcast <4 x i1> %c to i4
  %t = zext i4 %b to i8
  %m = trunc i8 %t to i4
  %w = zext i4 %m to i8
  %r = call <4 x float> @llvm.x86.avx512.mask.getexp.ps.128(<4 x float> %x, <4 x float> %x, i8 %w)
  store <4 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_half_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %t = trunc i8 %b to i4
  %m = zext i4 %t to i8
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_half_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %t = trunc i8 %b to i4
  %m = zext i4 %t to i8
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_most_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %t = trunc i8 %b to i7
  %m = zext i7 %t to i8
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_most_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %t = trunc i8 %b to i7
  %m = zext i7 %t to i8
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_signed_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %t = trunc i8 %b to i4
  %m = sext i4 %t to i8
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_signed_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %t = trunc i8 %b to i4
  %m = sext i4 %t to i8
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_and_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %m = and i8 %b, 15
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_and_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %m = and i8 %b, 15
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_holes_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %m = and i8 %b, 170
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_holes_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %m = and i8 %b, 170
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_down_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %m = lshr i8 %b, 4
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_down_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %m = lshr i8 %b, 4
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_up_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %m = shl i8 %b, 4
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_up_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %m = shl i8 %b, 4
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_wide_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %t = zext i8 %b to i16
  %m = trunc i16 %t to i8
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class8_wide_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = call <8 x i1> @llvm.x86.avx512.fpclass.ps.256(<8 x float> %x, i32 64)
  %b = bitcast <8 x i1> %c to i8
  %t = zext i8 %b to i16
  %m = trunc i16 %t to i8
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_half_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %t = trunc i8 %b to i4
  %m = zext i4 %t to i8
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_half_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %t = trunc i8 %b to i4
  %m = zext i4 %t to i8
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_most_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %t = trunc i8 %b to i7
  %m = zext i7 %t to i8
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_most_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %t = trunc i8 %b to i7
  %m = zext i7 %t to i8
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_signed_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %t = trunc i8 %b to i4
  %m = sext i4 %t to i8
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_signed_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %t = trunc i8 %b to i4
  %m = sext i4 %t to i8
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_and_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %m = and i8 %b, 15
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_and_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %m = and i8 %b, 15
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_holes_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %m = and i8 %b, 170
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_holes_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %m = and i8 %b, 170
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_down_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %m = lshr i8 %b, 4
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_down_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %m = lshr i8 %b, 4
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_up_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %m = shl i8 %b, 4
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_up_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %m = shl i8 %b, 4
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_wide_select(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %t = zext i8 %b to i16
  %m = trunc i16 %t to i8
  %k = bitcast i8 %m to <8 x i1>
  %r = select <8 x i1> %k, <8 x float> zeroinitializer, <8 x float> %x
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare8_wide_masked(ptr %p, ptr %q) #0 {
  %x = load <8 x float>, ptr %p, align 1
  %c = fcmp olt <8 x float> %x, zeroinitializer
  %b = bitcast <8 x i1> %c to i8
  %t = zext i8 %b to i16
  %m = trunc i16 %t to i8
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %x, <8 x float> %x, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_half_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %t = trunc i16 %b to i8
  %m = zext i8 %t to i16
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_half_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %t = trunc i16 %b to i8
  %m = zext i8 %t to i16
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_most_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %t = trunc i16 %b to i15
  %m = zext i15 %t to i16
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_most_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %t = trunc i16 %b to i15
  %m = zext i15 %t to i16
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_signed_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %t = trunc i16 %b to i8
  %m = sext i8 %t to i16
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_signed_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %t = trunc i16 %b to i8
  %m = sext i8 %t to i16
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_and_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %m = and i16 %b, 255
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_and_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %m = and i16 %b, 255
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_holes_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %m = and i16 %b, 43690
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_holes_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %m = and i16 %b, 43690
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_down_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %m = lshr i16 %b, 8
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_down_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %m = lshr i16 %b, 8
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_up_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %m = shl i16 %b, 8
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_up_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %m = shl i16 %b, 8
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_wide_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %t = zext i16 %b to i32
  %m = trunc i32 %t to i16
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_wide_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %t = zext i16 %b to i32
  %m = trunc i32 %t to i16
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_half_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %t = trunc i16 %b to i8
  %m = zext i8 %t to i16
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_half_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %t = trunc i16 %b to i8
  %m = zext i8 %t to i16
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_most_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %t = trunc i16 %b to i15
  %m = zext i15 %t to i16
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_most_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %t = trunc i16 %b to i15
  %m = zext i15 %t to i16
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_signed_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %t = trunc i16 %b to i8
  %m = sext i8 %t to i16
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_signed_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %t = trunc i16 %b to i8
  %m = sext i8 %t to i16
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_and_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %m = and i16 %b, 255
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_and_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %m = and i16 %b, 255
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_holes_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %m = and i16 %b, 43690
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_holes_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %m = and i16 %b, 43690
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_down_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %m = lshr i16 %b, 8
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_down_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %m = lshr i16 %b, 8
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_up_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %m = shl i16 %b, 8
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_up_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %m = shl i16 %b, 8
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_wide_select(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %t = zext i16 %b to i32
  %m = trunc i32 %t to i16
  %k = bitcast i16 %m to <16 x i1>
  %r = select <16 x i1> %k, <16 x float> zeroinitializer, <16 x float> %x
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_wide_masked(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %t = zext i16 %b to i32
  %m = trunc i32 %t to i16
  %r = call <16 x float> @llvm.x86.avx512.mask.getexp.ps.512(<16 x float> %x, <16 x float> %x, i16 %m, i32 4)
  store <16 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_low_of_8(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %m = trunc i16 %b to i8
  %y = load <8 x float>, ptr %p, align 1
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %y, <8 x float> %y, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_low_half_of_8(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %u = trunc i16 %b to i4
  %m = zext i4 %u to i8
  %y = load <8 x float>, ptr %p, align 1
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %y, <8 x float> %y, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_class16_high_of_8(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = call <16 x i1> @llvm.x86.avx512.fpclass.ps.512(<16 x float> %x, i32 64)
  %b = bitcast <16 x i1> %c to i16
  %u = lshr i16 %b, 8
  %m = trunc i16 %u to i8
  %y = load <8 x float>, ptr %p, align 1
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %y, <8 x float> %y, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_low_of_8(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %m = trunc i16 %b to i8
  %y = load <8 x float>, ptr %p, align 1
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %y, <8 x float> %y, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_low_half_of_8(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %u = trunc i16 %b to i4
  %m = zext i4 %u to i8
  %y = load <8 x float>, ptr %p, align 1
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %y, <8 x float> %y, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_compare16_high_of_8(ptr %p, ptr %q) #0 {
  %x = load <16 x float>, ptr %p, align 1
  %c = fcmp olt <16 x float> %x, zeroinitializer
  %b = bitcast <16 x i1> %c to i16
  %u = lshr i16 %b, 8
  %m = trunc i16 %u to i8
  %y = load <8 x float>, ptr %p, align 1
  %r = call <8 x float> @llvm.x86.avx512.mask.getexp.ps.256(<8 x float> %y, <8 x float> %y, i8 %m)
  store <8 x float> %r, ptr %q, align 1
  ret void
}

define void @t_regrouped_wide(ptr %p, ptr %q) #0 {
  %b = load i16, ptr %p, align 1
  %c = bitcast i16 %b to <16 x i1>
  %s = sext <16 x i1> %c to <16 x i32>
  %g = bitcast <16 x i32> %s to <8 x i64>
  %k = icmp slt <8 x i64> %g, zeroinitializer
  %x = load <8 x double>, ptr %p, align 1
  %r = select <8 x i1> %k, <8 x double> zeroinitializer, <8 x double> %x
  store <8 x double> %r, ptr %q, align 1
  ret void
}

define void @t_regrouped_compare(ptr %p, ptr %q) #0 {
  %x = load <16 x i32>, ptr %p, align 1
  %c = icmp slt <16 x i32> %x, zeroinitializer
  %s = sext <16 x i1> %c to <16 x i32>
  %g = bitcast <16 x i32> %s to <8 x i64>
  %t = trunc <8 x i64> %g to <8 x i32>
  %h = bitcast <8 x i32> %t to <16 x i16>
  %k = icmp slt <16 x i16> %h, zeroinitializer
  %y = load <16 x i16>, ptr %p, align 1
  %r = select <16 x i1> %k, <16 x i16> zeroinitializer, <16 x i16> %y
  store <16 x i16> %r, ptr %q, align 1
  ret void
}

attributes #0 = { nounwind "target-features"="+avx512f,+avx512bw,+avx512dq,+avx512vl" }
