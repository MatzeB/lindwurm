; A PHI that joins an invoke's result with undef from the landing pad's path
; stays when the invoke's normal destination is the join itself: the result
; does not exist on the unwind path. With the normal edge into a block of its
; own, which dominates the join, the PHI is the result.

declare i64 @callee()
declare i32 @__gxx_personality_v0(...)

define i64 @joined_at_normal_destination() personality ptr @__gxx_personality_v0 {
entry:
  %r = invoke i64 @callee() to label %join unwind label %pad
pad:
  %e = landingpad { ptr, i32 } cleanup
  %x = extractvalue { ptr, i32 } %e, 0
  %v = load volatile ptr, ptr %x, align 8
  br label %join
join:
  %p = phi i64 [ undef, %pad ], [ %r, %entry ]
  ret i64 %p
}

define i64 @normal_edge_dominates(i1 %c) personality ptr @__gxx_personality_v0 {
entry:
  %r = invoke i64 @callee() to label %cont unwind label %pad
cont:
  br i1 %c, label %join, label %other
other:
  br label %join
pad:
  %e = landingpad { ptr, i32 } cleanup
  resume { ptr, i32 } %e
join:
  %p = phi i64 [ undef, %other ], [ %r, %cont ]
  ret i64 %p
}
