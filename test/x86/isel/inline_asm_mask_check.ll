target triple = "x86_64-unknown-linux-gnu"

@wide = private constant [11 x i8] c"named mask\00"
@classes = private constant [11 x i8] c"class mask\00"
@foundation = private constant [16 x i8] c"foundation mask\00"
@bit = private constant [9 x i8] c"mask bit\00"

declare i64 @named_mask(i64)
declare i32 @class_mask(i32, i32)
declare i16 @foundation_only(i16)
declare i1 @mask_bit(i1)
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %message)
  ret i32 1
}

define i32 @main() {
  %a = call i64 @named_mask(i64 1311768467463790320)
  %ac = icmp eq i64 %a, -1311768467463790321
  %af = call i32 @check(i1 %ac, ptr @wide)
  %b = call i32 @class_mask(i32 -1, i32 255)
  %bc = icmp eq i32 %b, -256
  %bf = call i32 @check(i1 %bc, ptr @classes)
  %c = call i16 @foundation_only(i16 42330)
  %cc = icmp eq i16 %c, 42330
  %cf = call i32 @check(i1 %cc, ptr @foundation)
  %d = call i1 @mask_bit(i1 false)
  %df = call i32 @check(i1 %d, ptr @bit)
  %ab = add i32 %af, %bf
  %cd = add i32 %cf, %df
  %failures = add i32 %ab, %cd
  ret i32 %failures
}
