target triple = "aarch64-unknown-linux-gnu"

@outer = global [512 x i8] zeroinitializer, align 16
@inner = global [512 x i8] zeroinitializer, align 16
@n = private constant [7 x i8] c"nested\00"
@p = private constant [6 x i8] c"parts\00"
declare i32 @puts(ptr)
declare void @longjmp(ptr, i32) noreturn
declare i64 @nested(ptr,ptr,ptr,i64,i64,i64,i64,i64,i64)
declare i64 @parts(ptr)
declare i64 @small(ptr, i1)
@s = private constant [6 x i8] c"small\00"

define i32 @dirty() {
  %v = call i32 asm sideeffect "mov x0, #-1", "={w0}"()
  ret i32 %v
}

define void @jump(ptr %env, i32 %n) noreturn {
  call void @longjmp(ptr %env, i32 %n)
  unreachable
}

define void @indirect(ptr %env, i64, i64, i64, i64, i64, i64, i64, i32 %n) {
  call void @jump(ptr %env, i32 %n)
  unreachable
}

define [9 x i64] @nine(i64 %x) {
  %r = insertvalue [9 x i64] zeroinitializer, i64 %x, 8
  ret [9 x i64] %r
}

define { i64, i64 } @two(i128 %x) {
  %h = lshr i128 %x, 64
  %v = trunc i128 %h to i64
  %r = insertvalue { i64, i64 } zeroinitializer, i64 %v, 1
  ret { i64, i64 } %r
}

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
good:
  ret i32 0
bad:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %x = call i64 @nested(ptr @outer, ptr @inner, ptr @indirect,
                       i64 1, i64 2, i64 3, i64 4, i64 5, i64 6)
  %a = icmp eq i64 %x, 90
  %u = call i32 @check(i1 %a, ptr @n)
  %y = call i64 @parts(ptr @outer)
  %b = icmp eq i64 %y, 12
  %v = call i32 @check(i1 %b, ptr @p)
  %e = add i32 %u, %v
  %z = call i64 @small(ptr @inner, i1 false)
  %c = icmp eq i64 %z, 4294967300
  %skip = call i64 @small(ptr @inner, i1 true)
  %d = icmp eq i64 %skip, -1
  %ok = and i1 %c, %d
  %w = call i32 @check(i1 %ok, ptr @s)
  %errors = add i32 %e, %w
  ret i32 %errors
}
