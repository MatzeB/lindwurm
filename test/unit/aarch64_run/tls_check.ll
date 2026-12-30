target triple = "aarch64-linux-gnu"

@counter = external thread_local global i64
@sum = external thread_local global i64
@bad_value = private constant [10 x i8] c"TLS value\00"
@bad_addr = private constant [12 x i8] c"TLS address\00"
@bad_thread = private constant [11 x i8] c"TLS thread\00"
declare i64 @walk(i64, i64, i64, i64, i64, i64, i64, i64)
declare ptr @private_addr()
declare ptr @alias_addr()
declare i32 @pthread_create(ptr, ptr, ptr, ptr)
declare i32 @pthread_join(i64, ptr)
declare i32 @puts(ptr)

define internal i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
good:
  ret i32 0
bad:
  call i32 @puts(ptr %name)
  ret i32 1
}

define internal ptr @worker(ptr %unused) {
  %result = call i64 @walk(i64 3, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7)
  %ok = icmp eq i64 %result, 63
  %s = load i64, ptr @sum
  %sumok = icmp eq i64 %s, 35
  %a = and i1 %ok, %sumok
  %e0 = call i32 @check(i1 %a, ptr @bad_value)
  %addr = call ptr @alias_addr()
  %same = icmp eq ptr %addr, @counter
  %private = call ptr @private_addr()
  %old = load i64, ptr %private
  store i64 0, ptr %private
  %initial = icmp eq i64 %old, 11
  %b = and i1 %same, %initial
  %e1 = call i32 @check(i1 %b, ptr @bad_addr)
  %n = add i32 %e0, %e1
  %errors = inttoptr i32 %n to ptr
  ret ptr %errors
}

define i32 @main() {
  %tid = alloca i64
  %status = alloca ptr
  %create = call i32 @pthread_create(ptr %tid, ptr null, ptr @worker, ptr null)
  %created = icmp eq i32 %create, 0
  br i1 %created, label %join, label %failed
join:
  %t = load i64, ptr %tid
  %j = call i32 @pthread_join(i64 %t, ptr %status)
  %joined = icmp eq i32 %j, 0
  br i1 %joined, label %done, label %failed
failed:
  %err = call i32 @check(i1 false, ptr @bad_thread)
  ret i32 %err
done:
  %p = load ptr, ptr %status
  %q = call ptr @worker(ptr null)
  %a = ptrtoint ptr %p to i32
  %b = ptrtoint ptr %q to i32
  %errors = add i32 %a, %b
  ret i32 %errors
}
