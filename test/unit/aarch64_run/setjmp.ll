target triple = "aarch64-unknown-linux-gnu"

declare i32 @_setjmp(ptr) returns_twice
@return_delta = thread_local global i64 0
declare void @jump(ptr, i32) noreturn
declare [9 x i64] @nine(i64)
declare { i64, i64 } @two(i128)

; Take the inner buffer, then the outer. The result includes a stack
; argument, a value computed between the two calls and a volatile local
; that longjmp does not roll back. The indirect call has a stack argument.
define i64 @nested(ptr %outer, ptr %inner, ptr %invoke,
                   i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f) uwtable sspreq {
entry:
  %cell = alloca i64, align 64
  store volatile i64 0, ptr %cell
  %r = call i32 @_setjmp(ptr %outer)
  %first = icmp eq i32 %r, 0
  br i1 %first, label %nested, label %done
nested:
  %ab = add i64 %a, %b
  %cd = add i64 %c, %d
  %sum = add i64 %ab, %cd
  %s = call i32 @_setjmp(ptr %inner)
  %again = icmp eq i32 %s, 0
  br i1 %again, label %jump_in, label %jump_out
jump_in:
  store volatile i64 17, ptr %cell
  call void %invoke(ptr %inner, i64 %a, i64 %b, i64 %c, i64 %d, i64 %e,
                    i64 %f, i64 %sum, i32 23)
  unreachable
jump_out:
  %old = load volatile i64, ptr %cell
  %delta = zext i32 %s to i64
  %v = add i64 %old, %delta
  %next = add i64 %v, %sum
  store volatile i64 %next, ptr %cell
  call void @jump(ptr %outer, i32 29)
  unreachable
done:
  %delta_tls = load volatile i64, ptr @return_delta
  %from_cell = load volatile i64, ptr %cell
  %changed = add i64 %from_cell, %delta_tls
  %after = call i32 asm sideeffect "add ${0:w}, ${1:w}, #0", "=r,r,~{cc}"(i32 %r)
  %code = zext i32 %after to i64
  %t = add i64 %changed, %code
  %u = add i64 %t, %e
  %result = add i64 %u, %f
  ret i64 %result
}

; With a dedicated FP and a large frame, take the second return and then
; use a result passed through X8 and a register pair on normal edges.
define i64 @parts(ptr %buf) "frame-pointer"="all" uwtable {
  %slot = alloca [704 x i8], align 16
  %j = call i32 @_setjmp(ptr %buf)
  %first = icmp eq i32 %j, 0
  br i1 %first, label %again, label %done
again:
  store volatile i64 11, ptr %slot
  call void @jump(ptr %buf, i32 7)
  unreachable
done:
  %v = load volatile i64, ptr %slot
  %x = call [9 x i64] @nine(i64 %v)
  %a = extractvalue [9 x i64] %x, 8
  %y = call { i64, i64 } @two(i128 18446744073709551616)
  %b = extractvalue { i64, i64 } %y, 1
  %sum = add i64 %a, %b
  ret i64 %sum
}

; Bottom saves stay in place even if a frameless early exit looks cheaper.
declare i32 @dirty()
define i64 @small(ptr %p, i1 %skip) "frame-pointer"="none" uwtable {
entry:
  br i1 %skip, label %early, label %save
early:
  ret i64 -1
save:
  %j = call i32 @_setjmp(ptr %p)
  %again = icmp eq i32 %j, 0
  br i1 %again, label %send, label %done
send:
  call void @jump(ptr %p, i32 5)
  unreachable
done:
  %input = call i32 @dirty()
  %val = zext i32 %input to i64
  %r = zext i32 %j to i64
  %result = add i64 %val, %r
  ret i64 %result
}
