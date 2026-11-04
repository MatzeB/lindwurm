@value = external global i64
@direct_name = private constant [14 x i8] c"direct resume\00"
@indirect_name = private constant [16 x i8] c"indirect resume\00"
declare i64 @guarded_setjmp()
declare i64 @guarded_setjmp_indirect(ptr)
declare i32 @_setjmp(ptr) returns_twice
declare i32 @puts(ptr)
declare i64 @stack_restore_barrier(i64, i1)
@stack_name = private constant [15 x i8] c"stack lifetime\00"

define void @fill(ptr %p) {
  store i64 7, ptr %p, align 8
  ret void
}

; The query-only subjects declare these conservatively as returning twice.
define i32 @resume_decl() { ret i32 0 }
define i32 @resume_site() { ret i32 0 }

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
bad:
  call i32 @puts(ptr %name)
  ret i32 1
good:
  ret i32 0
}

define i32 @main() {
  store i64 7, ptr @value
  %a = call i64 @guarded_setjmp()
  %first = icmp eq i64 %a, 7
  %f0 = call i32 @check(i1 %first, ptr @direct_name)
  store i64 7, ptr @value
  %b = call i64 @guarded_setjmp_indirect(ptr @_setjmp)
  %second = icmp eq i64 %b, 7
  %f1 = call i32 @check(i1 %second, ptr @indirect_name)
  %c = call i64 @stack_restore_barrier(i64 2, i1 true)
  %third = icmp eq i64 %c, 7
  %f2 = call i32 @check(i1 %third, ptr @stack_name)
  %sum = add i32 %f0, %f1
  %result = add i32 %sum, %f2
  ret i32 %result
}
