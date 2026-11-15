; Runs the masks of mask_widths.ll against their expected lanes. The lanes
; differ from one another and from their mirror image, so that a mask
; combined in the wrong lane order, or at a width that drops a lane, shows.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @narrow_and(ptr, ptr, ptr, ptr)
declare void @narrow_chain(ptr, ptr, ptr, ptr)
declare void @wide_and(ptr, ptr, ptr, ptr, ptr, ptr, ptr)
declare void @both_widths(ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr)

; Lanes 0, 1, 3 and 6 are active (lane 6 by an unsigned compare with -1),
; and of those lanes 1 and 3 hold the -1 that is not stored to.
@indexes = private constant [8 x i64] [i64 0, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7], align 32
@lasts = private constant [8 x i64] [i64 9, i64 9, i64 1, i64 9, i64 3, i64 4, i64 -1, i64 6], align 32
@steps = private constant [8 x i32] [i32 100, i32 200, i32 300, i32 400, i32 500, i32 600, i32 700, i32 800], align 32
@olds = private constant [8 x i32] [i32 10, i32 -1, i32 12, i32 -1, i32 14, i32 15, i32 16, i32 -1], align 32
@stored = private constant [8 x i32] [i32 110, i32 -1, i32 12, i32 -1, i32 14, i32 15, i32 716, i32 -1], align 32

; a < b in lanes 0, 2, 4, 6, 7; x < y (signed) in lanes 0, 1, 3, 4, 7.
@a = private constant [8 x i32] [i32 1, i32 5, i32 3, i32 7, i32 2, i32 9, i32 4, i32 8], align 32
@b = private constant [8 x i32] [i32 2, i32 4, i32 6, i32 6, i32 3, i32 8, i32 5, i32 9], align 32
@x = private constant [8 x i64] [i64 0, i64 0, i64 5, i64 5, i64 -1, i64 9, i64 1, i64 7], align 32
@y = private constant [8 x i64] [i64 1, i64 1, i64 4, i64 6, i64 0, i64 8, i64 0, i64 8], align 32
@u = private constant [8 x i64] [i64 11, i64 12, i64 13, i64 14, i64 15, i64 16, i64 17, i64 18], align 32
@v = private constant [8 x i64] [i64 21, i64 22, i64 23, i64 24, i64 25, i64 26, i64 27, i64 28], align 32
@anded = private constant [8 x i64] [i64 11, i64 22, i64 23, i64 24, i64 15, i64 26, i64 27, i64 18], align 32
@ored = private constant [8 x i64] [i64 11, i64 12, i64 13, i64 14, i64 15, i64 26, i64 17, i64 18], align 32
@ored32 = private constant [8 x i32] [i32 1, i32 5, i32 3, i32 7, i32 2, i32 8, i32 4, i32 8], align 32

@name.narrow_and = private constant [11 x i8] c"narrow_and\00"
@name.narrow_chain = private constant [13 x i8] c"narrow_chain\00"
@name.wide_and = private constant [9 x i8] c"wide_and\00"
@name.both_widths = private constant [12 x i8] c"both_widths\00"
@name.both_widths32 = private constant [21 x i8] c"both_widths (dwords)\00"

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
  %p = alloca [8 x i32], align 32
  %o = alloca [8 x i64], align 32
  %o32 = alloca [8 x i32], align 32
  call void @llvm.memcpy.p0.p0.i64(ptr %p, ptr @olds, i64 32, i1 false)
  call void @narrow_and(ptr %p, ptr @indexes, ptr @lasts, ptr @steps)
  %f1 = call i32 @check(ptr %p, ptr @stored, i64 32, ptr @name.narrow_and)
  call void @llvm.memcpy.p0.p0.i64(ptr %p, ptr @olds, i64 32, i1 false)
  call void @narrow_chain(ptr %p, ptr @indexes, ptr @lasts, ptr @steps)
  %f2 = call i32 @check(ptr %p, ptr @stored, i64 32, ptr @name.narrow_chain)
  call void @wide_and(ptr %o, ptr @a, ptr @b, ptr @x, ptr @y, ptr @u, ptr @v)
  %f3 = call i32 @check(ptr %o, ptr @anded, i64 64, ptr @name.wide_and)
  call void @both_widths(ptr %o, ptr %o32, ptr @a, ptr @b, ptr @x, ptr @y, ptr @u, ptr @v)
  %f4 = call i32 @check(ptr %o, ptr @ored, i64 64, ptr @name.both_widths)
  %f5 = call i32 @check(ptr %o32, ptr @ored32, i64 32, ptr @name.both_widths32)
  %s1 = add i32 %f1, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  %s4 = add i32 %s3, %f5
  ret i32 %s4
}
