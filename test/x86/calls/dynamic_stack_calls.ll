; Calls with stack arguments in functions with a dynamic stack
; (x86/isel/_isel_dynamic_stack.py): folly's HeapTimekeeper,
; IndexedMemPoolTest and MPMCPipelineTest have them. An invoke allocates its
; argument area below the arrays and cannot release it behind itself, so RSP
; is saved before it and restored on its normal edge and in its landing pad;
; a musttail call stores into the caller's incoming slots through the frame
; pointer; a plain tail call with stack arguments is an ordinary call.
; dynamic_stack_calls_check.ll checks the results, that RSP comes back to
; where it was after many invokes, thrown and not, and that the array keeps
; its contents.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@_ZTIi = external constant ptr
@leak = global i64 -1

declare ptr @__cxa_allocate_exception(i64)
declare void @__cxa_throw(ptr, ptr, ptr)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()
declare i32 @__gxx_personality_v0(...)
declare ptr @llvm.stacksave.p0()

; a + 2b + 3c + 4d + 5e + 6f + 7g + 8h, two of them on the stack.
define i64 @sum8(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h) noinline {
  %b2 = mul i64 %b, 2
  %c3 = mul i64 %c, 3
  %d4 = mul i64 %d, 4
  %e5 = mul i64 %e, 5
  %f6 = mul i64 %f, 6
  %g7 = mul i64 %g, 7
  %h8 = mul i64 %h, 8
  %s1 = add i64 %a, %b2
  %s2 = add i64 %s1, %c3
  %s3 = add i64 %s2, %d4
  %s4 = add i64 %s3, %e5
  %s5 = add i64 %s4, %f6
  %s6 = add i64 %s5, %g7
  %s7 = add i64 %s6, %h8
  ret i64 %s7
}

; sum8, or throws the int 7 where %h is a multiple of 7.
define i64 @sum8_or_throw(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h) noinline {
  %rem = urem i64 %h, 7
  %throws = icmp eq i64 %rem, 0
  br i1 %throws, label %throw, label %sum
throw:
  %x = call ptr @__cxa_allocate_exception(i64 4)
  store i32 7, ptr %x
  call void @__cxa_throw(ptr %x, ptr @_ZTIi, ptr null)
  unreachable
sum:
  %r = call i64 @sum8(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h)
  ret i64 %r
}

define void @fill(ptr %p, i64 %n, i8 %v) noinline {
entry:
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %done, label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %q = getelementptr i8, ptr %p, i64 %i
  store i8 %v, ptr %q
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

define i64 @bytesum(ptr %p, i64 %n) noinline {
entry:
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %done, label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %t, %loop ]
  %q = getelementptr i8, ptr %p, i64 %i
  %v = load i8, ptr %q
  %w = zext i8 %v to i64
  %t = add i64 %s, %w
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %done
done:
  %r = phi i64 [ 0, %entry ], [ %t, %loop ]
  ret i64 %r
}

; %count invokes of sum8_or_throw with stack arguments below an array of
; %n bytes: each result, or 1000 for each catch, summed, plus the array's
; byte sum after the loop. @leak gets how far RSP moved over the loop.
define i64 @invoke_loop(i64 %n, i64 %count) personality ptr @__gxx_personality_v0 {
entry:
  %buf = alloca i8, i64 %n, align 16
  call void @fill(ptr %buf, i64 %n, i8 3)
  %before = call ptr @llvm.stacksave.p0()
  br label %loop
loop:
  %i = phi i64 [ 1, %entry ], [ %next, %latch ]
  %acc = phi i64 [ 0, %entry ], [ %acc.next, %latch ]
  %r = invoke i64 @sum8_or_throw(i64 1, i64 0, i64 0, i64 0, i64 0, i64 0, i64 %n, i64 %i)
          to label %ok unwind label %pad
ok:
  %acc.ok = add i64 %acc, %r
  br label %latch
pad:
  %lp = landingpad { ptr, i32 } catch ptr null
  %x = extractvalue { ptr, i32 } %lp, 0
  %caught = call ptr @__cxa_begin_catch(ptr %x)
  call void @__cxa_end_catch()
  %acc.caught = add i64 %acc, 1000
  br label %latch
latch:
  %acc.next = phi i64 [ %acc.ok, %ok ], [ %acc.caught, %pad ]
  %next = add i64 %i, 1
  %more = icmp ule i64 %next, %count
  br i1 %more, label %loop, label %done
done:
  %after = call ptr @llvm.stacksave.p0()
  %b = ptrtoint ptr %before to i64
  %a = ptrtoint ptr %after to i64
  %moved = sub i64 %b, %a
  store i64 %moved, ptr @leak
  %bytes = call i64 @bytesum(ptr %buf, i64 %n)
  %total = add i64 %acc.next, %bytes
  ret i64 %total
}

; Its two stack arguments swapped and one recomputed, into the slots this
; function received them in.
define i64 @musttail_swap(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h) {
  %buf = alloca i8, i64 %a, align 16
  call void @fill(ptr %buf, i64 %a, i8 1)
  %s = call i64 @bytesum(ptr %buf, i64 %a)
  %x = add i64 %g, %s
  %r = musttail call i64 @sum8(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %h, i64 %x)
  ret i64 %r
}

; A tail call LLVM may not make into a jump: an ordinary call.
define i64 @tail_vla(i64 %n) {
  %buf = alloca i8, i64 %n, align 16
  call void @fill(ptr %buf, i64 %n, i8 2)
  %s = call i64 @bytesum(ptr %buf, i64 %n)
  %r = tail call i64 @sum8(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 %n, i64 %s)
  ret i64 %r
}
