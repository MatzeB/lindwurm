; Runs aligned_pointer.ll: a failed check prints its name, and main returns
; the number of failures.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)
declare i64 @int_sub(i64)
declare i64 @int_add_neg(i64, i64)
declare ptr @int_ptr(ptr)
declare i64 @loaded(ptr, i64)

@failures = internal global i32 0
@pages = internal global [1024 x i64] zeroinitializer, align 4096
@slot = internal global ptr null
@name0 = private constant [8 x i8] c"int_sub\00"
@name1 = private constant [12 x i8] c"int_add_neg\00"
@name2 = private constant [8 x i8] c"int_ptr\00"
@name3 = private constant [7 x i8] c"loaded\00"
@name4 = private constant [14 x i8] c"int_sub_exact\00"

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed

failed:
  %puts = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

define i32 @main() {
entry:
  %a = call i64 @int_sub(i64 1234567)
  %ok0 = icmp eq i64 %a, 1232896
  call void @check(i1 %ok0, ptr @name0)
  %a1 = call i64 @int_sub(i64 -4096)
  %ok4 = icmp eq i64 %a1, -4096
  call void @check(i1 %ok4, ptr @name4)
  %b = call i64 @int_add_neg(i64 -1, i64 5)
  %ok1 = icmp eq i64 %b, -4091
  call void @check(i1 %ok1, ptr @name1)
  %p = getelementptr inbounds i8, ptr @pages, i64 100
  %c = call ptr @int_ptr(ptr %p)
  %want = getelementptr inbounds i8, ptr @pages, i64 64
  %ok2 = icmp eq ptr %c, %want
  call void @check(i1 %ok2, ptr @name2)
  %marked = getelementptr inbounds i8, ptr @pages, i64 4104
  store i64 77, ptr %marked
  %inside = getelementptr inbounds i8, ptr @pages, i64 2000
  store ptr %inside, ptr @slot
  %d = call i64 @loaded(ptr @slot, i64 4100)
  %ok3 = icmp eq i64 %d, 77
  call void @check(i1 %ok3, ptr @name3)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
