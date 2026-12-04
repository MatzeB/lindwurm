target triple = "x86_64-unknown-linux-gnu"

@depth = internal global i32 0
@exchanged_rbx = internal global i64 0
@exchanged_r14 = internal global i64 0
@matched = internal global i1 false
@failure = private constant [16 x i8] c"unwind exchange\00"

declare void @unwind_exchange()
declare i32 @_Unwind_Backtrace(ptr, ptr)
declare i64 @_Unwind_GetGR(ptr, i32)
declare i32 @puts(ptr)

define i32 @inspect_frame(ptr %context, ptr %unused) {
entry:
  %current = load i32, ptr @depth
  %next = add i32 %current, 1
  store i32 %next, ptr @depth
  switch i32 %current, label %done [
    i32 1, label %save
    i32 2, label %compare
  ]
save:
  %rbx = call i64 @_Unwind_GetGR(ptr %context, i32 3)
  %r14 = call i64 @_Unwind_GetGR(ptr %context, i32 14)
  store i64 %rbx, ptr @exchanged_rbx
  store i64 %r14, ptr @exchanged_r14
  ret i32 0
compare:
  %expected_r14 = load i64, ptr @exchanged_rbx
  %expected_rbx = load i64, ptr @exchanged_r14
  %actual_rbx = call i64 @_Unwind_GetGR(ptr %context, i32 3)
  %actual_r14 = call i64 @_Unwind_GetGR(ptr %context, i32 14)
  %a = icmp eq i64 %actual_rbx, %expected_rbx
  %b = icmp eq i64 %actual_r14, %expected_r14
  %distinct = icmp ne i64 %actual_rbx, %actual_r14
  %both = and i1 %a, %b
  %correct = and i1 %both, %distinct
  store i1 %correct, ptr @matched
  ret i32 5
done:
  ret i32 0
}

define void @observe_exchange() uwtable "disable-tail-calls"="true" {
  call i32 @_Unwind_Backtrace(ptr @inspect_frame, ptr null)
  ret void
}

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() uwtable {
  call void asm sideeffect "movq $$123, %rbx\0Amovq $$456, %r14", "~{rbx},~{r14}"()
  call void @unwind_exchange()
  %ok = load i1, ptr @matched
  %failed = call i32 @check(i1 %ok, ptr @failure)
  ret i32 %failed
}
