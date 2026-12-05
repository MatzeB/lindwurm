target triple = "x86_64-unknown-linux-gnu"

@flags = private constant [4 x i8] [i8 0, i8 1, i8 0, i8 0]
@output = private global [8 x i32] zeroinitializer, align 16
@expected = private constant [8 x i32] [i32 0, i32 1, i32 2, i32 3, i32 4, i32 0, i32 0, i32 0]
@ticks = private global i32 0
@lanes_name = private constant [21 x i8] c"guarded recipe lanes\00"
@ticks_name = private constant [21 x i8] c"guarded recipe calls\00"
@failures = private global i32 0

declare void @store_rare(ptr, i64, ptr)
declare i32 @puts(ptr)

define void @tick() {
entry:
  call void asm sideeffect "pxor %xmm0, %xmm0", "~{xmm0}"()
  %old = load i32, ptr @ticks
  %new = add i32 %old, 1
  store i32 %new, ptr @ticks
  ret void
}

define private void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
entry:
  call void @store_rare(ptr @flags, i64 4, ptr @output)
  %count = load i32, ptr @ticks
  %count_ok = icmp eq i32 %count, 3
  call void @check(i1 %count_ok, ptr @ticks_name)
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %got_ptr = getelementptr [8 x i32], ptr @output, i64 0, i64 %i
  %expected_ptr = getelementptr [8 x i32], ptr @expected, i64 0, i64 %i
  %got = load i32, ptr %got_ptr
  %want = load i32, ptr %expected_ptr
  %lanes_ok = icmp eq i32 %got, %want
  call void @check(i1 %lanes_ok, ptr @lanes_name)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 8
  br i1 %done, label %exit, label %loop
exit:
  %result = load i32, ptr @failures
  ret i32 %result
}
