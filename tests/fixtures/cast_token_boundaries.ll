%"struct to name" = type { i32 }
@to = external global i8
@a = global i32 trunc(i64 4294967297 to	i32)
@b = global ptr inttoptr(i64 8 to%"struct to name"*)
@c = global i32 trunc(i64 ptrtoint(ptr @to to i64)to i32)
define i32 @f(ptr %to) {
entry:
  %p = ptrtoint ptr %to to	i64
  %v = trunc i64 %p to	i32
  ret i32 %v
}
