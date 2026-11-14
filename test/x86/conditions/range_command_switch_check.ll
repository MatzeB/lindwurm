target triple = "x86_64-unknown-linux-gnu"
@failure = private constant [30 x i8] c"range command dispatch failed\00"
declare i32 @puts(ptr)
declare void @range_command_switch(i32, ptr)
define void @command_zero(ptr %p) {
  store i32 0, ptr %p
  ret void
}
define void @command_one(ptr %p) {
  store i32 1, ptr %p
  ret void
}
define void @command_two(ptr %p) {
  store i32 2, ptr %p
  ret void
}
define void @command_three(ptr %p) {
  store i32 3, ptr %p
  ret void
}
define void @command_four(ptr %p) {
  store i32 4, ptr %p
  ret void
}
define void @command_invalid(ptr %p) {
  store i32 99, ptr %p
  ret void
}
define i32 @main() {
entry:
  %p = alloca i32, align 4
  call void @range_command_switch(i32 -1, ptr %p)
  %v0 = load i32, ptr %p
  %ok0 = icmp eq i32 %v0, 99
  call void @range_command_switch(i32 0, ptr %p)
  %v1 = load i32, ptr %p
  %ok1 = icmp eq i32 %v1, 0
  %all1 = and i1 %ok0, %ok1
  call void @range_command_switch(i32 1, ptr %p)
  %v2 = load i32, ptr %p
  %ok2 = icmp eq i32 %v2, 1
  %all2 = and i1 %all1, %ok2
  call void @range_command_switch(i32 2, ptr %p)
  %v3 = load i32, ptr %p
  %ok3 = icmp eq i32 %v3, 2
  %all3 = and i1 %all2, %ok3
  call void @range_command_switch(i32 3, ptr %p)
  %v4 = load i32, ptr %p
  %ok4 = icmp eq i32 %v4, 3
  %all4 = and i1 %all3, %ok4
  call void @range_command_switch(i32 4, ptr %p)
  %v5 = load i32, ptr %p
  %ok5 = icmp eq i32 %v5, 4
  %all5 = and i1 %all4, %ok5
  call void @range_command_switch(i32 5, ptr %p)
  %v6 = load i32, ptr %p
  %ok6 = icmp eq i32 %v6, 99
  %all6 = and i1 %all5, %ok6
  call void @range_command_switch(i32 -2147483648, ptr %p)
  %v7 = load i32, ptr %p
  %ok7 = icmp eq i32 %v7, 99
  %all7 = and i1 %all6, %ok7
  call void @range_command_switch(i32 2147483647, ptr %p)
  %v8 = load i32, ptr %p
  %ok8 = icmp eq i32 %v8, 99
  %all8 = and i1 %all7, %ok8
  br i1 %all8, label %good, label %bad
bad:
  %r = call i32 @puts(ptr @failure)
  ret i32 1
good:
  ret i32 0
}
