target triple = "aarch64-unknown-linux-gnu"

declare void @format(ptr, ptr, ptr, ...)
declare void @integer_call(ptr, ptr, ptr)
declare i32 @strcmp(ptr, ptr)
declare i32 @puts(ptr)

@a = global [128 x i8] zeroinitializer
@b = global [128 x i8] zeroinitializer
@int_fmt = constant [17 x i8] c"%d%d%d%d%d%d%d%d\00"
@int_text = constant [13 x i8] c"8-76-54-32-1\00"
@mixed_fmt = constant [55 x i8] c"%d%.0f%d%.0f%d%.0f%d%.0f%d%.0f%d%.0f%d%.0f%d%.0f%d%.0f\00"
@mixed_text = constant [28 x i8] c"110211312413514615716817918\00"
@int_copy = constant [13 x i8] c"integer copy\00"
@int_restart = constant [16 x i8] c"integer restart\00"
@mixed_copy = constant [11 x i8] c"mixed copy\00"
@mixed_restart = constant [14 x i8] c"mixed restart\00"

; A call before va_start may overwrite all of the incoming argument registers.
define void @clobber() {
  call void asm sideeffect "mov x3, xzr; mov x7, xzr; fmov d0, xzr; fmov d7, xzr", "~{x3},~{x7},~{v0},~{v7}"()
  ret void
}

define i32 @check(ptr %got, ptr %expected, ptr %name) {
  %r = call i32 @strcmp(ptr %got, ptr %expected)
  %ok = icmp eq i32 %r, 0
  br i1 %ok, label %good, label %bad
good:
  ret i32 0
bad:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  call void @integer_call(ptr @a, ptr @b, ptr @int_fmt)
  %i = call i32 @check(ptr @a, ptr @int_text, ptr @int_copy)
  %j = call i32 @check(ptr @b, ptr @int_text, ptr @int_restart)
  call void (ptr, ptr, ptr, ...) @format(ptr @a, ptr @b, ptr @mixed_fmt,
      i32 1, double 10.0, i32 2, double 11.0, i32 3, double 12.0,
      i32 4, double 13.0, i32 5, double 14.0, i32 6, double 15.0,
      i32 7, double 16.0, i32 8, double 17.0, i32 9, double 18.0)
  %m = call i32 @check(ptr @a, ptr @mixed_text, ptr @mixed_copy)
  %n = call i32 @check(ptr @b, ptr @mixed_text, ptr @mixed_restart)
  %x = add i32 %i, %j
  %y = add i32 %m, %n
  %errors = add i32 %x, %y
  ret i32 %errors
}
