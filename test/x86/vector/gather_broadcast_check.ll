; Checks gather_broadcast.ll: lanes with a positive key hold the key plus the
; value at the broadcast address, the others -1.
target triple = "x86_64-unknown-linux-gnu"
@failures = internal global i32 0
@value = internal global i32 1000, align 4
@keys = private constant [8 x i32] [i32 1, i32 0, i32 -5, i32 7, i32 2147483647, i32 -2147483648, i32 3, i32 0], align 4
@expected = private constant [8 x i32] [i32 1001, i32 -1, i32 -1, i32 1007, i32 -2147482649, i32 -1, i32 1003, i32 -1], align 4
@out = internal global [8 x i32] zeroinitializer, align 4
@name = private constant [17 x i8] c"gather.broadcast\00"
declare void @broadcast_where(ptr, ptr, ptr, i1)
declare i32 @puts(ptr)

define internal void @check(i1 %ok) {
  br i1 %ok, label %done, label %bad
bad:
  %ignore = call i32 @puts(ptr @name)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
entry:
  call void @broadcast_where(ptr @value, ptr @keys, ptr @out, i1 true)
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %got.ptr = getelementptr [8 x i32], ptr @out, i64 0, i64 %i
  %want.ptr = getelementptr [8 x i32], ptr @expected, i64 0, i64 %i
  %got = load i32, ptr %got.ptr
  %want = load i32, ptr %want.ptr
  %ok = icmp eq i32 %got, %want
  call void @check(i1 %ok)
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 8
  br i1 %more, label %loop, label %done
done:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
