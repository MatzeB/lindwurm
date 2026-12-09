target triple = "x86_64-unknown-linux-gnu"

@failure0 = private unnamed_addr constant [16 x i8] c"fp80 first lane\00"
@failure1 = private unnamed_addr constant [17 x i8] c"fp80 second lane\00"
@failure2 = private unnamed_addr constant [17 x i8] c"fp80 store bound\00"

@a = private global [20 x i8] zeroinitializer, align 16
@b = private global [20 x i8] zeroinitializer, align 16
@c = private global [21 x i8] zeroinitializer, align 16

define void @add_fp80(ptr %out, ptr %p, ptr %q) {
  %a = load <2 x x86_fp80>, ptr %p, align 16
  %b = load <2 x x86_fp80>, ptr %q, align 16
  %c = fadd <2 x x86_fp80> %a, %b
  store <2 x x86_fp80> %c, ptr %out, align 16
  ret void
}

declare i32 @puts(ptr)

define internal i32 @check(i1 %bad, ptr %message) {
  br i1 %bad, label %fail, label %pass
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  store x86_fp80 0xK3FFF8000000000000000, ptr @a, align 16
  store x86_fp80 0xK4000C000000000000000, ptr getelementptr (i8, ptr @a, i64 10), align 2
  store x86_fp80 0xK40008000000000000000, ptr @b, align 16
  store x86_fp80 0xKC0008000000000000000, ptr getelementptr (i8, ptr @b, i64 10), align 2
  store i8 27, ptr getelementptr (i8, ptr @c, i64 20), align 4
  call void @add_fp80(ptr @c, ptr @a, ptr @b)
  %first = load x86_fp80, ptr @c, align 16
  %second = load x86_fp80, ptr getelementptr (i8, ptr @c, i64 10), align 2
  %end = load i8, ptr getelementptr (i8, ptr @c, i64 20), align 4
  %bad1 = fcmp une x86_fp80 %first, 0xK4000C000000000000000
  %bad2 = fcmp une x86_fp80 %second, 0xK3FFF8000000000000000
  %bad3 = icmp ne i8 %end, 27
  %one = call i32 @check(i1 %bad1, ptr @failure0)
  %two = call i32 @check(i1 %bad2, ptr @failure1)
  %three = call i32 @check(i1 %bad3, ptr @failure2)
  %sum = add i32 %one, %two
  %status = add i32 %sum, %three
  ret i32 %status
}
