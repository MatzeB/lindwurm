; invoke, landingpad and resume. The landing pads are selected but never
; reached yet: no unwind information is emitted (TODO.md).

declare i32 @may_throw(i32)
declare void @destroy(ptr)
declare i32 @__gxx_personality_v0(...)

; Two invokes share a cleanup landing pad; a value lives across both calls
; into the landing pad, and a phi tells which call threw.
define i32 @cleanup(ptr %object, i32 %x) personality ptr @__gxx_personality_v0 {
entry:
  %a = invoke i32 @may_throw(i32 %x)
          to label %second unwind label %lpad
second:
  %b = invoke i32 @may_throw(i32 %a)
          to label %done unwind label %lpad
done:
  %sum = add i32 %a, %b
  ret i32 %sum
lpad:
  %which = phi i32 [ 1, %entry ], [ 2, %second ]
  %exception = landingpad { ptr, i32 }
          cleanup
  call void @destroy(ptr %object)
  %n = call i32 @may_throw(i32 %which)
  resume { ptr, i32 } %exception
}

; The normal destination has another predecessor: the result only feeds a
; phi on the invoke's edge.
define i32 @shared_normal(i1 %c, i32 %x) personality ptr @__gxx_personality_v0 {
entry:
  br i1 %c, label %call, label %join
call:
  %r = invoke i32 @may_throw(i32 %x)
          to label %join unwind label %lpad
join:
  %v = phi i32 [ %r, %call ], [ 0, %entry ]
  ret i32 %v
lpad:
  %e = landingpad { ptr, i32 }
          cleanup
  %merged = phi { ptr, i32 } [ %e, %lpad ]
  br label %rethrow
rethrow:
  %p = phi { ptr, i32 } [ %e, %lpad ]
  %s = extractvalue { ptr, i32 } %p, 1
  %again = insertvalue { ptr, i32 } %p, i32 %s, 1
  resume { ptr, i32 } %again
}
