; Reduced from Prolangs-C/assembler (pass2.c). The inner loop %body reads the
; incoming arguments across its calls and carries them in registers of its
; own (regalloc/loop_invariants.py). Rebuilding SSA joins each carried copy
; with the argument it stands in for where %record is entered again. Such a
; join is fed by a value fixed to its incoming register; when the join lives
; in memory and the argument in a slot of its own, the edge copies it from
; slot to slot through a scratch register, which for a value fixed to one
; register comes from the class a copy of it may use.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%struct.buffer = type { ptr, ptr, i32 }

@buffer = external global %struct.buffer
@main_routine = external global [9 x i8]

declare void @start(...)
declare void @flush(ptr, ptr, i32, ...)
declare i32 @lookup(ptr, ptr)
declare i32 @emit(i32, ptr)
declare ptr @fetch(ptr, ptr, ptr, ...)
declare i32 @store(ptr, ptr, ...)
declare i64 @size(ptr)
declare ptr @copy(ptr, ptr, i64)

define i32 @pass(ptr %in, ptr %out, ptr %table, ptr %start, ptr %next) {
entry:
  %saved = alloca ptr, align 8
  %count = alloca i32, align 4
  %flag = alloca i8, align 1
  tail call void (...) @start()
  br i1 false, label %record, label %done

record:
  ; Frozen so that simplification leaves the switch on a value, as in
  ; the reduced program.
  %kind = freeze i32 0
  switch i32 %kind, label %finish [
    i32 112, label %finish
    i32 1, label %record
    i32 116, label %text_end
    i32 69, label %end
    i32 115, label %text
    i32 77, label %record
    i32 0, label %block
  ]

finish:
  %result = load i32, ptr %count, align 4
  ret i32 %result

text_end:
  %seen = load i8, ptr %flag, align 1
  ret i32 0

end:
  call void (ptr, ptr, i32, ...) @flush(ptr @buffer, ptr null, i32 0)
  %found = call i32 @lookup(ptr @main_routine, ptr null)
  ret i32 0

block:
  %header = call i32 @emit(i32 68, ptr null)
  %unused = load ptr, ptr %saved, align 8
  br label %body

body:
  %item = call ptr (ptr, ptr, ptr, ...) @fetch(ptr null, ptr %in, ptr %table)
  %stored = call i32 (ptr, ptr, ...) @store(ptr %out, ptr null, ptr %start)
  %more = load ptr, ptr %next, align 8
  br i1 false, label %body, label %record

text:
  %source = load ptr, ptr null, align 8
  %length = call i64 @size(ptr null)
  %copied = call ptr @copy(ptr %in, ptr %source, i64 0)
  br label %record

done:
  ret i32 0
}
