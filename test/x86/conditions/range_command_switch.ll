; Original five-command dispatch shape, independent of codec sources.
; Opaque calls prevent a constant result table from hiding the dispatch.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
declare void @command_zero(ptr)
declare void @command_one(ptr)
declare void @command_two(ptr)
declare void @command_three(ptr)
declare void @command_four(ptr)
declare void @command_invalid(ptr)
define void @range_command_switch(i32 %command, ptr %state) {
entry:
  switch i32 %command, label %invalid [
    i32 0, label %zero
    i32 1, label %one
    i32 2, label %two
    i32 3, label %three
    i32 4, label %four
  ]
zero:
  call void @command_zero(ptr %state)
  ret void
one:
  call void @command_one(ptr %state)
  ret void
two:
  call void @command_two(ptr %state)
  ret void
three:
  call void @command_three(ptr %state)
  ret void
four:
  call void @command_four(ptr %state)
  ret void
invalid:
  call void @command_invalid(ptr %state)
  ret void
}
