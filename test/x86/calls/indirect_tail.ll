; Register and virtual tail dispatch, including epilogue-sensitive addresses.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@sink.tail = external global i64
declare void @tail_touch()

define i64 @indirect_reg(ptr %fn, ptr %this, i64 %a, i64 %b, i64 %c) {
  %r = tail call i64 %fn(ptr %this, i64 %a, i64 %b, i64 %c)
  ret i64 %r
}

define i64 @indirect_implicit(ptr %fn, ptr %this, i64 %a, i64 %b, i64 %c) {
  %r = call i64 %fn(ptr %this, i64 %a, i64 %b, i64 %c)
  ret i64 %r
}

define i64 @indirect_virtual(ptr %this, i64 %a, i64 %b, i64 %c) {
  %table = load ptr, ptr %this
  %slot = getelementptr ptr, ptr %table, i64 1
  %fn = load ptr, ptr %slot
  %r = tail call i64 %fn(ptr %this, i64 %a, i64 %b, i64 %c)
  ret i64 %r
}

define i64 @indirect_saved_target(ptr %fn, ptr %this, i64 %a, i64 %b, i64 %c) {
  %held = call ptr asm sideeffect "", "={rbx},0"(ptr %fn)
  call void @tail_touch()
  %r = tail call i64 %held(ptr %this, i64 %a, i64 %b, i64 %c)
  ret i64 %r
}

define i64 @indirect_saved_address(ptr %slot, ptr %this, i64 %a, i64 %b, i64 %c) {
  %held = call ptr asm sideeffect "", "={rbx},0"(ptr %slot)
  call void @tail_touch()
  %fn = load ptr, ptr %held
  %r = tail call i64 %fn(ptr %this, i64 %a, i64 %b, i64 %c)
  ret i64 %r
}

define i64 @indirect_after_call(ptr %fn, ptr %this, i64 %a, i64 %b, i64 %c) {
  call void @tail_touch()
  %r = tail call i64 %fn(ptr %this, i64 %a, i64 %b, i64 %c)
  ret i64 %r
}

define i64 @indirect_musttail(ptr %fn, i64 %a, i64 %b, i64 %c) #0 {
  %r = musttail call i64 %fn(ptr %fn, i64 %a, i64 %b, i64 %c)
  ret i64 %r
}

define i64 @indirect_notail(ptr %fn, ptr %this, i64 %a, i64 %b, i64 %c) {
  %r = notail call i64 %fn(ptr %this, i64 %a, i64 %b, i64 %c)
  ret i64 %r
}

define i64 @indirect_disabled(ptr %fn, ptr %this, i64 %a, i64 %b, i64 %c) #0 {
  %r = tail call i64 %fn(ptr %this, i64 %a, i64 %b, i64 %c)
  ret i64 %r
}

define i64 @indirect_stack_arguments(ptr %fn, i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g) {
  %r = tail call i64 %fn(i64 %g, i64 %f, i64 %e, i64 %d, i64 %c, i64 %b, i64 %a)
  ret i64 %r
}

define i64 @indirect_stack_target(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, ptr %fn) {
  %r = tail call i64 %fn(i64 %f, i64 %e, i64 %d, i64 %c, i64 %b, i64 %a)
  ret i64 %r
}

define i64 @indirect_variadic(ptr %slot, i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f) {
  %fn = load ptr, ptr %slot
  %r = tail call i64 (i64, i64, i64, i64, i64, i64, ...) %fn(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f)
  ret i64 %r
}

define i64 @indirect_join(i1 %choose, ptr %left, ptr %right, ptr %this, i64 %a, i64 %b, i64 %c) {
  br i1 %choose, label %l, label %r
l:
  %lr = tail call i64 %left(ptr %this, i64 %a, i64 %b, i64 %c)
  br label %end
r:
  %rr = tail call i64 %right(ptr %this, i64 %a, i64 %b, i64 %c)
  br label %end
end:
  %result = phi i64 [%lr, %l], [%rr, %r]
  ret i64 %result
}

define i64 @indirect_store_barrier(ptr %slot, ptr %replacement, ptr %this, i64 %a, i64 %b, i64 %c) {
  %fn = load ptr, ptr %slot
  store ptr %replacement, ptr %slot
  %r = tail call i64 %fn(ptr %this, i64 %a, i64 %b, i64 %c)
  ret i64 %r
}

define i64 @indirect_volatile(ptr %slot, ptr %this, i64 %a, i64 %b, i64 %c) {
  %fn = load volatile ptr, ptr %slot
  %r = tail call i64 %fn(ptr %this, i64 %a, i64 %b, i64 %c)
  ret i64 %r
}

define i64 @indirect_alloca(ptr %fn, i64 %a, i64 %b, i64 %c) {
  %local = alloca i64
  store i64 %a, ptr %local
  %r = tail call i64 %fn(ptr %local, i64 %a, i64 %b, i64 %c)
  ret i64 %r
}

attributes #0 = { "disable-tail-calls"="true" }
