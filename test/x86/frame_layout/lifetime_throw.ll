target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"

; Stack objects that share storage although their regions meet in code
; that leaves the function: cleanups that read their object, then resume.
; lifetime_throw_check.ll has the helpers: fill() writes a pattern and
; may throw behind it, verify() reports an object that lost its pattern.

@context = internal global [512 x i8] zeroinitializer, align 16

declare void @fill(ptr, i64, i64, i1)
declare void @verify(ptr, i64, i64) nounwind
declare void @publish(ptr) nounwind
declare void @throw_published(i64) noreturn
declare void @jump_published(ptr, i64) noreturn
declare i32 @_setjmp(ptr) returns_twice
declare void @llvm.lifetime.start.p0(ptr)
declare void @llvm.lifetime.end.p0(ptr)
declare i32 @__gxx_personality_v0(...)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()
declare void @__cxa_rethrow() noreturn

; Neither cleanup ends its region, so both objects may be live in %leave.
; No execution has both: they share.
define void @two_temporaries(i1 %throw_a, i1 %throw_b) personality ptr @__gxx_personality_v0 {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %a)
  invoke void @fill(ptr %a, i64 100, i64 8, i1 %throw_a) to label %a_filled unwind label %pad_a
a_filled:
  call void @verify(ptr %a, i64 100, i64 8)
  call void @llvm.lifetime.end.p0(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %b)
  invoke void @fill(ptr %b, i64 200, i64 8, i1 %throw_b) to label %b_filled unwind label %pad_b
b_filled:
  call void @verify(ptr %b, i64 200, i64 8)
  call void @llvm.lifetime.end.p0(ptr %b)
  ret void
pad_a:
  %from_a = landingpad { ptr, i32 } cleanup
  call void @verify(ptr %a, i64 100, i64 8)
  br label %leave
pad_b:
  %from_b = landingpad { ptr, i32 } cleanup
  call void @verify(ptr %b, i64 200, i64 8)
  br label %leave
leave:
  %exception = phi { ptr, i32 } [ %from_a, %pad_a ], [ %from_b, %pad_b ]
  resume { ptr, i32 } %exception
}

; %inner and %next share. %outer is live throughout, smaller than one of
; them and larger than the other, and its cleanup runs behind theirs.
define void @nested(i32 %throws) personality ptr @__gxx_personality_v0 {
entry:
  %outer = alloca [8 x i64], align 16
  %inner = alloca [16 x i64], align 16
  %next = alloca [4 x i64], align 16
  %throw_inner = icmp eq i32 %throws, 1
  %throw_next = icmp eq i32 %throws, 2
  call void @llvm.lifetime.start.p0(ptr %outer)
  call void @fill(ptr %outer, i64 300, i64 8, i1 false)
  call void @llvm.lifetime.start.p0(ptr %inner)
  invoke void @fill(ptr %inner, i64 400, i64 16, i1 %throw_inner) to label %inner_filled unwind label %pad_inner
inner_filled:
  call void @verify(ptr %outer, i64 300, i64 8)
  call void @verify(ptr %inner, i64 400, i64 16)
  call void @llvm.lifetime.end.p0(ptr %inner)
  call void @llvm.lifetime.start.p0(ptr %next)
  invoke void @fill(ptr %next, i64 500, i64 4, i1 %throw_next) to label %next_filled unwind label %pad_next
next_filled:
  call void @verify(ptr %outer, i64 300, i64 8)
  call void @verify(ptr %next, i64 500, i64 4)
  call void @llvm.lifetime.end.p0(ptr %next)
  call void @llvm.lifetime.end.p0(ptr %outer)
  ret void
pad_inner:
  %from_inner = landingpad { ptr, i32 } cleanup
  call void @verify(ptr %inner, i64 400, i64 16)
  br label %clean_outer
pad_next:
  %from_next = landingpad { ptr, i32 } cleanup
  call void @verify(ptr %next, i64 500, i64 4)
  call void @llvm.lifetime.end.p0(ptr %next)
  br label %clean_outer
clean_outer:
  %exception = phi { ptr, i32 } [ %from_inner, %pad_inner ], [ %from_next, %pad_next ]
  call void @verify(ptr %outer, i64 300, i64 8)
  resume { ptr, i32 } %exception
}

; The handler's object starts while the one the exception passed is live,
; and only the cleanup of the rethrow reads both.
define void @rethrow(i1 %throws) personality ptr @__gxx_personality_v0 {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [16 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %a)
  invoke void @fill(ptr %a, i64 600, i64 8, i1 %throws) to label %filled unwind label %caught
filled:
  call void @llvm.lifetime.end.p0(ptr %a)
  ret void
caught:
  %pad = landingpad { ptr, i32 } catch ptr null
  %object = extractvalue { ptr, i32 } %pad, 0
  call ptr @__cxa_begin_catch(ptr %object)
  call void @llvm.lifetime.start.p0(ptr %b)
  call void @fill(ptr %b, i64 700, i64 16, i1 false)
  invoke void @__cxa_rethrow() to label %never unwind label %again
never:
  unreachable
again:
  %second = landingpad { ptr, i32 } cleanup
  call void @verify(ptr %b, i64 700, i64 16)
  call void @llvm.lifetime.end.p0(ptr %b)
  call void @__cxa_end_catch()
  call void @verify(ptr %a, i64 600, i64 8)
  resume { ptr, i32 } %second
}

; The handler ends the region of the object it cleaned up, and both its own
; object and the one behind the join use the storage again.
define void @catch_then_reuse(i1 %throws) personality ptr @__gxx_personality_v0 {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  %c = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %a)
  invoke void @fill(ptr %a, i64 800, i64 8, i1 %throws) to label %filled unwind label %caught
filled:
  call void @verify(ptr %a, i64 800, i64 8)
  call void @llvm.lifetime.end.p0(ptr %a)
  br label %join
caught:
  %pad = landingpad { ptr, i32 } catch ptr null
  %object = extractvalue { ptr, i32 } %pad, 0
  call void @verify(ptr %a, i64 800, i64 8)
  call void @llvm.lifetime.end.p0(ptr %a)
  call ptr @__cxa_begin_catch(ptr %object)
  call void @llvm.lifetime.start.p0(ptr %b)
  call void @fill(ptr %b, i64 900, i64 8, i1 false)
  call void @__cxa_end_catch()
  call void @verify(ptr %b, i64 900, i64 8)
  call void @llvm.lifetime.end.p0(ptr %b)
  br label %join
join:
  call void @llvm.lifetime.start.p0(ptr %c)
  call void @fill(ptr %c, i64 1000, i64 8, i1 false)
  call void @verify(ptr %c, i64 1000, i64 8)
  call void @llvm.lifetime.end.p0(ptr %c)
  ret void
}

; Every iteration starts both regions again, entered from the handler or
; from the end of the one before. %all, the largest, is live around it, and
; %last leaves the loop and the function live.
define void @throwing_loop(i64 %count) personality ptr @__gxx_personality_v0 {
entry:
  %all = alloca [16 x i64], align 16
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  %last = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %all)
  call void @fill(ptr %all, i64 1100, i64 16, i1 false)
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %latch ]
  %rest = urem i64 %i, 3
  %throw_a = icmp eq i64 %rest, 1
  %throw_b = icmp eq i64 %rest, 2
  %seed_a = add i64 %i, 1200
  %seed_b = add i64 %i, 1300
  call void @llvm.lifetime.start.p0(ptr %a)
  invoke void @fill(ptr %a, i64 %seed_a, i64 8, i1 %throw_a) to label %a_filled unwind label %pad_a
a_filled:
  call void @verify(ptr %a, i64 %seed_a, i64 8)
  call void @llvm.lifetime.end.p0(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %b)
  invoke void @fill(ptr %b, i64 %seed_b, i64 8, i1 %throw_b) to label %b_filled unwind label %pad_b
b_filled:
  call void @verify(ptr %b, i64 %seed_b, i64 8)
  call void @llvm.lifetime.end.p0(ptr %b)
  br label %latch
pad_a:
  %from_a = landingpad { ptr, i32 } catch ptr null
  call void @verify(ptr %a, i64 %seed_a, i64 8)
  call void @llvm.lifetime.end.p0(ptr %a)
  br label %handler
pad_b:
  %from_b = landingpad { ptr, i32 } catch ptr null
  call void @verify(ptr %b, i64 %seed_b, i64 8)
  call void @llvm.lifetime.end.p0(ptr %b)
  br label %handler
handler:
  %pad = phi { ptr, i32 } [ %from_a, %pad_a ], [ %from_b, %pad_b ]
  %object = extractvalue { ptr, i32 } %pad, 0
  call ptr @__cxa_begin_catch(ptr %object)
  call void @__cxa_end_catch()
  br label %latch
latch:
  call void @verify(ptr %all, i64 1100, i64 16)
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %count
  br i1 %more, label %loop, label %behind
behind:
  call void @llvm.lifetime.start.p0(ptr %last)
  call void @fill(ptr %last, i64 1400, i64 8, i1 false)
  call void @publish(ptr %last)
  %leaves = icmp ugt i64 %count, 6
  br i1 %leaves, label %leave, label %stay
leave:
  call void @throw_published(i64 1400)
  unreachable
stay:
  call void @llvm.lifetime.end.p0(ptr %last)
  call void @llvm.lifetime.end.p0(ptr %all)
  ret void
}

; The callee that never returns reads the live object through a pointer it
; was not passed. The blocks of both calls have no successors.
define void @escaped(i32 %leaves) {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @fill(ptr %a, i64 1500, i64 8, i1 false)
  call void @publish(ptr %a)
  %in_a = icmp eq i32 %leaves, 1
  br i1 %in_a, label %leave_a, label %a_done
leave_a:
  call void @throw_published(i64 1500)
  unreachable
a_done:
  call void @llvm.lifetime.end.p0(ptr %a)
  call void @llvm.lifetime.start.p0(ptr %b)
  call void @fill(ptr %b, i64 1600, i64 8, i1 false)
  call void @publish(ptr %b)
  %in_b = icmp eq i32 %leaves, 2
  br i1 %in_b, label %leave_b, label %b_done
leave_b:
  call void @throw_published(i64 1600)
  unreachable
b_done:
  call void @verify(ptr %b, i64 1600, i64 8)
  call void @llvm.lifetime.end.p0(ptr %b)
  ret void
}

; The jump leaves %a live and comes back into the frame: an abnormal edge
; leads from the call to the code behind the setjmp, where %b starts.
; %kept is live across both returns.
define i32 @jump_back(i1 %jumps) {
entry:
  %kept = alloca [4 x i64], align 16
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %kept)
  call void @fill(ptr %kept, i64 1700, i64 4, i1 false)
  %r = call i32 @_setjmp(ptr @context) returns_twice
  %first = icmp eq i32 %r, 0
  br i1 %first, label %initial, label %resumed
initial:
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @fill(ptr %a, i64 1800, i64 8, i1 false)
  call void @publish(ptr %a)
  br i1 %jumps, label %jump, label %stay
jump:
  call void @jump_published(ptr @context, i64 1800)
  unreachable
stay:
  call void @llvm.lifetime.end.p0(ptr %a)
  br label %done
resumed:
  call void @llvm.lifetime.start.p0(ptr %b)
  call void @fill(ptr %b, i64 1900, i64 8, i1 false)
  call void @verify(ptr %b, i64 1900, i64 8)
  call void @llvm.lifetime.end.p0(ptr %b)
  br label %done
done:
  call void @verify(ptr %kept, i64 1700, i64 4)
  call void @llvm.lifetime.end.p0(ptr %kept)
  ret i32 %r
}
