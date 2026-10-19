target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i65 @add65(i65 %a, i65 %b) {
  %r = add i65 %a, %b
  ret i65 %r
}

define i65 @sub65(i65 %a, i65 %b) {
  %r = sub i65 %a, %b
  ret i65 %r
}

define i65 @mul65(i65 %a, i65 %b) {
  %r = mul i65 %a, %b
  ret i65 %r
}

define i65 @shl65(i65 %a, i65 %b) {
  %r = shl i65 %a, %b
  ret i65 %r
}

define i65 @lshr65(i65 %a, i65 %b) {
  %r = lshr i65 %a, %b
  ret i65 %r
}

define i65 @ashr65(i65 %a, i65 %b) {
  %r = ashr i65 %a, %b
  ret i65 %r
}

define i1 @slt65(i65 %a, i65 %b) {
  %r = icmp slt i65 %a, %b
  ret i1 %r
}

define i1 @sle65(i65 %a, i65 %b) {
  %r = icmp sle i65 %a, %b
  ret i1 %r
}

define i1 @sgt65(i65 %a, i65 %b) {
  %r = icmp sgt i65 %a, %b
  ret i1 %r
}

define i1 @sge65(i65 %a, i65 %b) {
  %r = icmp sge i65 %a, %b
  ret i1 %r
}

define i1 @ult65(i65 %a, i65 %b) {
  %r = icmp ult i65 %a, %b
  ret i1 %r
}

define i1 @ule65(i65 %a, i65 %b) {
  %r = icmp ule i65 %a, %b
  ret i1 %r
}

define i1 @ugt65(i65 %a, i65 %b) {
  %r = icmp ugt i65 %a, %b
  ret i1 %r
}

define i1 @uge65(i65 %a, i65 %b) {
  %r = icmp uge i65 %a, %b
  ret i1 %r
}

define i1 @eq65(i65 %a, i65 %b) {
  %r = icmp eq i65 %a, %b
  ret i1 %r
}

define i1 @ne65(i65 %a, i65 %b) {
  %r = icmp ne i65 %a, %b
  ret i1 %r
}

define i128 @zext65(i65 %a) {
  %r = zext i65 %a to i128
  ret i128 %r
}

define i128 @sext65(i65 %a) {
  %r = sext i65 %a to i128
  ret i128 %r
}

define i65 @trunc65(i128 %a) {
  %r = trunc i128 %a to i65
  ret i65 %r
}
define i65 @stack65(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i65 %x, i64 %last) {
  %v = zext i64 %last to i65
  %r = add i65 %x, %v
  ret i65 %r
}
define i65 @relay65(i65 %x, i64 %last) {
  %r = call i65 @stack65(i64 1, i64 2, i64 3, i64 4, i64 5, i65 %x, i64 %last)
  ret i65 %r
}

define i80 @add80(i80 %a, i80 %b) {
  %r = add i80 %a, %b
  ret i80 %r
}

define i80 @sub80(i80 %a, i80 %b) {
  %r = sub i80 %a, %b
  ret i80 %r
}

define i80 @mul80(i80 %a, i80 %b) {
  %r = mul i80 %a, %b
  ret i80 %r
}

define i80 @shl80(i80 %a, i80 %b) {
  %r = shl i80 %a, %b
  ret i80 %r
}

define i80 @lshr80(i80 %a, i80 %b) {
  %r = lshr i80 %a, %b
  ret i80 %r
}

define i80 @ashr80(i80 %a, i80 %b) {
  %r = ashr i80 %a, %b
  ret i80 %r
}

define i1 @slt80(i80 %a, i80 %b) {
  %r = icmp slt i80 %a, %b
  ret i1 %r
}

define i1 @sle80(i80 %a, i80 %b) {
  %r = icmp sle i80 %a, %b
  ret i1 %r
}

define i1 @sgt80(i80 %a, i80 %b) {
  %r = icmp sgt i80 %a, %b
  ret i1 %r
}

define i1 @sge80(i80 %a, i80 %b) {
  %r = icmp sge i80 %a, %b
  ret i1 %r
}

define i1 @ult80(i80 %a, i80 %b) {
  %r = icmp ult i80 %a, %b
  ret i1 %r
}

define i1 @ule80(i80 %a, i80 %b) {
  %r = icmp ule i80 %a, %b
  ret i1 %r
}

define i1 @ugt80(i80 %a, i80 %b) {
  %r = icmp ugt i80 %a, %b
  ret i1 %r
}

define i1 @uge80(i80 %a, i80 %b) {
  %r = icmp uge i80 %a, %b
  ret i1 %r
}

define i1 @eq80(i80 %a, i80 %b) {
  %r = icmp eq i80 %a, %b
  ret i1 %r
}

define i1 @ne80(i80 %a, i80 %b) {
  %r = icmp ne i80 %a, %b
  ret i1 %r
}

define i128 @zext80(i80 %a) {
  %r = zext i80 %a to i128
  ret i128 %r
}

define i128 @sext80(i80 %a) {
  %r = sext i80 %a to i128
  ret i128 %r
}

define i80 @trunc80(i128 %a) {
  %r = trunc i128 %a to i80
  ret i80 %r
}
define i80 @stack80(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i80 %x, i64 %last) {
  %v = zext i64 %last to i80
  %r = add i80 %x, %v
  ret i80 %r
}
define i80 @relay80(i80 %x, i64 %last) {
  %r = call i80 @stack80(i64 1, i64 2, i64 3, i64 4, i64 5, i80 %x, i64 %last)
  ret i80 %r
}

define i96 @add96(i96 %a, i96 %b) {
  %r = add i96 %a, %b
  ret i96 %r
}

define i96 @sub96(i96 %a, i96 %b) {
  %r = sub i96 %a, %b
  ret i96 %r
}

define i96 @mul96(i96 %a, i96 %b) {
  %r = mul i96 %a, %b
  ret i96 %r
}

define i96 @shl96(i96 %a, i96 %b) {
  %r = shl i96 %a, %b
  ret i96 %r
}

define i96 @lshr96(i96 %a, i96 %b) {
  %r = lshr i96 %a, %b
  ret i96 %r
}

define i96 @ashr96(i96 %a, i96 %b) {
  %r = ashr i96 %a, %b
  ret i96 %r
}

define i1 @slt96(i96 %a, i96 %b) {
  %r = icmp slt i96 %a, %b
  ret i1 %r
}

define i1 @sle96(i96 %a, i96 %b) {
  %r = icmp sle i96 %a, %b
  ret i1 %r
}

define i1 @sgt96(i96 %a, i96 %b) {
  %r = icmp sgt i96 %a, %b
  ret i1 %r
}

define i1 @sge96(i96 %a, i96 %b) {
  %r = icmp sge i96 %a, %b
  ret i1 %r
}

define i1 @ult96(i96 %a, i96 %b) {
  %r = icmp ult i96 %a, %b
  ret i1 %r
}

define i1 @ule96(i96 %a, i96 %b) {
  %r = icmp ule i96 %a, %b
  ret i1 %r
}

define i1 @ugt96(i96 %a, i96 %b) {
  %r = icmp ugt i96 %a, %b
  ret i1 %r
}

define i1 @uge96(i96 %a, i96 %b) {
  %r = icmp uge i96 %a, %b
  ret i1 %r
}

define i1 @eq96(i96 %a, i96 %b) {
  %r = icmp eq i96 %a, %b
  ret i1 %r
}

define i1 @ne96(i96 %a, i96 %b) {
  %r = icmp ne i96 %a, %b
  ret i1 %r
}

define i128 @zext96(i96 %a) {
  %r = zext i96 %a to i128
  ret i128 %r
}

define i128 @sext96(i96 %a) {
  %r = sext i96 %a to i128
  ret i128 %r
}

define i96 @trunc96(i128 %a) {
  %r = trunc i128 %a to i96
  ret i96 %r
}
define i96 @stack96(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i96 %x, i64 %last) {
  %v = zext i64 %last to i96
  %r = add i96 %x, %v
  ret i96 %r
}
define i96 @relay96(i96 %x, i64 %last) {
  %r = call i96 @stack96(i64 1, i64 2, i64 3, i64 4, i64 5, i96 %x, i64 %last)
  ret i96 %r
}

define i127 @add127(i127 %a, i127 %b) {
  %r = add i127 %a, %b
  ret i127 %r
}

define i127 @sub127(i127 %a, i127 %b) {
  %r = sub i127 %a, %b
  ret i127 %r
}

define i127 @mul127(i127 %a, i127 %b) {
  %r = mul i127 %a, %b
  ret i127 %r
}

define i127 @shl127(i127 %a, i127 %b) {
  %r = shl i127 %a, %b
  ret i127 %r
}

define i127 @lshr127(i127 %a, i127 %b) {
  %r = lshr i127 %a, %b
  ret i127 %r
}

define i127 @ashr127(i127 %a, i127 %b) {
  %r = ashr i127 %a, %b
  ret i127 %r
}

define i1 @slt127(i127 %a, i127 %b) {
  %r = icmp slt i127 %a, %b
  ret i1 %r
}

define i1 @sle127(i127 %a, i127 %b) {
  %r = icmp sle i127 %a, %b
  ret i1 %r
}

define i1 @sgt127(i127 %a, i127 %b) {
  %r = icmp sgt i127 %a, %b
  ret i1 %r
}

define i1 @sge127(i127 %a, i127 %b) {
  %r = icmp sge i127 %a, %b
  ret i1 %r
}

define i1 @ult127(i127 %a, i127 %b) {
  %r = icmp ult i127 %a, %b
  ret i1 %r
}

define i1 @ule127(i127 %a, i127 %b) {
  %r = icmp ule i127 %a, %b
  ret i1 %r
}

define i1 @ugt127(i127 %a, i127 %b) {
  %r = icmp ugt i127 %a, %b
  ret i1 %r
}

define i1 @uge127(i127 %a, i127 %b) {
  %r = icmp uge i127 %a, %b
  ret i1 %r
}

define i1 @eq127(i127 %a, i127 %b) {
  %r = icmp eq i127 %a, %b
  ret i1 %r
}

define i1 @ne127(i127 %a, i127 %b) {
  %r = icmp ne i127 %a, %b
  ret i1 %r
}

define i128 @zext127(i127 %a) {
  %r = zext i127 %a to i128
  ret i128 %r
}

define i128 @sext127(i127 %a) {
  %r = sext i127 %a to i128
  ret i128 %r
}

define i127 @trunc127(i128 %a) {
  %r = trunc i128 %a to i127
  ret i127 %r
}
define i127 @stack127(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i127 %x, i64 %last) {
  %v = zext i64 %last to i127
  %r = add i127 %x, %v
  ret i127 %r
}
define i127 @relay127(i127 %x, i64 %last) {
  %r = call i127 @stack127(i64 1, i64 2, i64 3, i64 4, i64 5, i127 %x, i64 %last)
  ret i127 %r
}

define i96 @extend65to96(i65 %x) {
  %r = sext i65 %x to i96
  ret i96 %r
}

define i65 @loop65(i65 %start, i32 %count) {
  br label %loop
loop:
  %x = phi i65 [ %start, %0 ], [ %next, %body ]
  %n = phi i32 [ %count, %0 ], [ %dec, %body ]
  %done = icmp eq i32 %n, 0
  br i1 %done, label %exit, label %body
body:
  %next = add i65 %x, 1
  %dec = sub i32 %n, 1
  br label %loop
exit:
  ret i65 %x
}
