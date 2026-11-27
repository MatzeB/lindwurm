; A switch on a constant becomes a jump in switch lowering. Here the jump
; takes the loop's only way out away: %record reached %finish and %end
; through the switch, and after lowering %record, %block and %body form a
; loop that cannot be left. Switch lowering gives it its never-taken exit
; (g.loop_infinite), as the transfer does for the loops it finds, so the
; caller's values of the callee-saved registers stay alive through the loop
; and the unwind rows can name them at each call. Without that exit the
; arguments %in, %out, %table and %start took R12 to R15 in the loop
; without saving them first. Reduced from Prolangs-C/assembler (pass2.c).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @start()
declare void @emit(i32)
declare ptr @fetch(ptr, ptr)
declare i32 @store(ptr, ptr)
declare void @flush()

define i32 @pass(ptr %in, ptr %out, ptr %table, ptr %start, i1 %enter) {
entry:
  call void @start()
  br i1 %enter, label %record, label %finish

record:
  switch i32 0, label %finish [
    i32 69, label %end
    i32 0, label %block
  ]

block:
  call void @emit(i32 68)
  br label %body

body:
  %item = call ptr @fetch(ptr %in, ptr %table)
  %stored = call i32 @store(ptr %out, ptr %start)
  %again = icmp eq i32 %stored, 0
  br i1 %again, label %body, label %record

end:
  call void @flush()
  ret i32 1

finish:
  ret i32 0
}
