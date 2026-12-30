target triple = "aarch64-unknown-linux-gnu"

@_ZTIi = external constant ptr
declare ptr @__cxa_allocate_exception(i64)
declare void @__cxa_throw(ptr, ptr, ptr) noreturn

; Only the third iteration throws. The payload arrived on the stack.
define void @maybe_throw(i64 %n, i32, i32, i32, i32, i32, i32, i32, i32 %payload) uwtable {
  %stop = icmp eq i64 %n, 3
  br i1 %stop, label %throw, label %ok
throw:
  %exc = call ptr @__cxa_allocate_exception(i64 4)
  store i32 %payload, ptr %exc
  call void @__cxa_throw(ptr %exc, ptr @_ZTIi, ptr null)
  unreachable
ok:
  ret void
}

; An intervening frame with no landing pad must propagate the exception.
define void @through(i64 %n, i32, i32, i32, i32, i32, i32, i32, i32 %payload) uwtable {
  %slot = alloca i64, align 8
  store volatile i64 %n, ptr %slot
  call void @maybe_throw(i64 %n, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 %payload)
  %read = load volatile i64, ptr %slot
  ret void
}

define void @before_resume() {
  ret void
}
