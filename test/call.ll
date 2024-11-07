declare i32 @_puts(ptr)


@.str = private unnamed_addr constant [8 x i8] c"JoJoJo!\00", align 1

define i32 @_main(i32 %argc, ptr %argv) {
  call i32 @_puts(ptr @.str)
  ret i32 %argc
}
