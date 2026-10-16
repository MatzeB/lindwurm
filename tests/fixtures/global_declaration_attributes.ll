@a = external global i32 #0
@b = extern_weak constant i32 "declaration"="external" #1
@defined = global i32 0, align 8 #0
@"quoted symbol" = external global i8
@pointer = global ptr @"quoted symbol" #1
@bytes = global [4 x i8] c"q\22#\00" #1
@flagged = external global i32 nounwind
@memory = global i32 0 memory(none)
@tagged = global i8 0, sanitize_memtag nounwind
attributes #0 = { align=4 }
attributes #1 = { "tag"="present" }
define i32 @f() {
entry:
  %v = load i32, ptr @a, align 4
  ret i32 %v
}
