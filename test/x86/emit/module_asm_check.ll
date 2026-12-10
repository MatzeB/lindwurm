target triple = "x86_64-unknown-linux-gnu"

@module_asm_alias = external global i32
@name_read = private constant [20 x i8] c"module assembly sum\00"
@name_again = private constant [22 x i8] c"module assembly macro\00"
@name_alias = private constant [22 x i8] c"module assembly alias\00"

declare i32 @module_asm_read()
declare i32 @module_asm_again()
declare i32 @puts(ptr)

define internal i32 @check(i32 %actual, i32 %expected, ptr %name) {
  %ok = icmp eq i32 %actual, %expected
  br i1 %ok, label %success, label %failure
success:
  ret i32 0
failure:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %sum = call i32 @module_asm_read()
  %two = call i32 @module_asm_again()
  %alias = load i32, ptr @module_asm_alias
  %e0 = call i32 @check(i32 %sum, i32 42, ptr @name_read)
  %e1 = call i32 @check(i32 %two, i32 2, ptr @name_again)
  %e2 = call i32 @check(i32 %alias, i32 17, ptr @name_alias)
  %e01 = add i32 %e0, %e1
  %errors = add i32 %e01, %e2
  ret i32 %errors
}
