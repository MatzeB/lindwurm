target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare i32 @puts(ptr)
declare i32 @cold_join(i1, ptr, ptr)
declare i32 @live_upper_join(i1, ptr, ptr)
declare i32 @two_dirty_join(i32, ptr, ptr)
@input = global [8 x i32] [i32 -1, i32 2, i32 4, i32 -8, i32 16, i32 -32, i32 64, i32 12345], align 32
@output = global [8 x i32] zeroinitializer, align 32
@name = private constant [5 x i8] c"join\00"
define i32 @observe(ptr %p) {
 %x = load i32, ptr %p, align 1
 ret i32 %x
}
define i32 @check(i1 %ok) {
 br i1 %ok, label %yes, label %no
yes:
 ret i32 0
no:
 %p = call i32 @puts(ptr @name)
 ret i32 1
}
define i32 @main() {
 %a = call i32 @cold_join(i1 false, ptr @input, ptr @output)
 %ca = icmp eq i32 %a, 18
 %fa = call i32 @check(i1 %ca)
 %b = call i32 @cold_join(i1 true, ptr @input, ptr @output)
 %cb = icmp eq i32 %b, 7
 %fb = call i32 @check(i1 %cb)
 %top_p = getelementptr [8 x i32], ptr @output, i64 0, i64 7
 %top = load i32, ptr %top_p
 %ct = icmp eq i32 %top, 12353
 %ft = call i32 @check(i1 %ct)
 %c = call i32 @live_upper_join(i1 false, ptr @input, ptr @output)
 %cc = icmp eq i32 %c, 7
 %fc = call i32 @check(i1 %cc)
 %d = call i32 @live_upper_join(i1 true, ptr @input, ptr @output)
 %cd = icmp eq i32 %d, 12360
 %fd = call i32 @check(i1 %cd)
 %f0 = add i32 %fa, %fb
 %f1 = add i32 %f0, %ft
 %f2 = add i32 %f1, %fc
 %f3 = add i32 %f2, %fd
 %m0 = call i32 @two_dirty_join(i32 0, ptr @input, ptr @output)
 %cm0 = icmp eq i32 %m0, 18
 %fm0 = call i32 @check(i1 %cm0)
 %sm0 = add i32 %f3, %fm0
 %m1 = call i32 @two_dirty_join(i32 1, ptr @input, ptr @output)
 %cm1 = icmp eq i32 %m1, 7
 %fm1 = call i32 @check(i1 %cm1)
 %sm1 = add i32 %sm0, %fm1
 %m2 = call i32 @two_dirty_join(i32 2, ptr @input, ptr @output)
 %cm2 = icmp eq i32 %m2, 5
 %fm2 = call i32 @check(i1 %cm2)
 %sm2 = add i32 %sm1, %fm2
 ret i32 %sm2
}
