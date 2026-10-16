; A fake declaration in a comment: @ignored = global i8 0
@a = global i32 7, align 4@b = global ptr @a @bytes = global [14 x i8] c"@fake = global"
%S = type { ptr }
@aggregate = global %S { ptr @b }@forward = global ptr @later@later = global i8 0
@"quoted @name = text" = external global i8@attrs = external global i32 "text"="@fake = global"@after_attrs = global i8 0
module asm "first
@not_a_definition = literal
last"
define i32 @f() {
entry:
  %v = load i32, ptr @a, align 4
  ret i32 %v
}@after_function = global ptr @a
