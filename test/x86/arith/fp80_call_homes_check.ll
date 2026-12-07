target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@a = private constant x86_fp80 0xK4002A000000000000000, align 16 ; 10
@b = private constant x86_fp80 0xK40018000000000000000, align 16 ; 4
@observed = internal global x86_fp80 zeroinitializer, align 16
@failures = internal global i32 0
@divide = private constant [12 x i8] c"x87 divide\00\00"
@stored = private constant [10 x i8] c"x87 store\00"
@raw = private constant [13 x i8] c"x87 raw bits\00"

declare i32 @puts(ptr)
declare double @call_homes(ptr, ptr, ptr)
declare i64 @opaque_call_home(ptr)

define x86_fp80 @read_extended(ptr %address) {
  %value = load volatile x86_fp80, ptr %address, align 16
  ret x86_fp80 %value
}

define internal void @check(i1 %ok, ptr %label) {
  br i1 %ok, label %done, label %bad
bad:
  %unused = call i32 @puts(ptr %label)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  %q = call double @call_homes(ptr @a, ptr @b, ptr @observed)
  %q_ok = fcmp oeq double %q, 2.5
  call void @check(i1 %q_ok, ptr @divide)
  %copy = load x86_fp80, ptr @observed, align 16
  %copy_ok = fcmp oeq x86_fp80 %copy, 0xK4002A000000000000000
  call void @check(i1 %copy_ok, ptr @stored)
  %bits = call i64 @opaque_call_home(ptr @a)
  %bits_ok = icmp eq i64 %bits, -6917529027641081856
  call void @check(i1 %bits_ok, ptr @raw)
  %status = load i32, ptr @failures
  ret i32 %status
}
