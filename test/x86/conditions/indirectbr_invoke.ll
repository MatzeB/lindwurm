; Merging the indirectbrs of a function into one dispatch lets a target be
; reached from paths that never passed the definition of a value it reads.
; An invoke's result exists only behind its normal edge: on the paths
; through the landing pad it must be undefined, not the result.

declare i64 @produce()
declare void @consume(i64)
declare i32 @__gxx_personality_v0(...)

define void @normal_single_entry(ptr %first, ptr %second) personality ptr @__gxx_personality_v0 {
entry:
  %r = invoke i64 @produce() to label %normal unwind label %pad
normal:
  indirectbr ptr %first, [label %reads_result, label %shared]
pad:
  %e = landingpad { ptr, i32 } cleanup
  indirectbr ptr %second, [label %shared]
reads_result:
  call void @consume(i64 %r)
  ret void
shared:
  ret void
}

; The normal destination is a loop header, also entered by its back edge.
define void @normal_loop_header(ptr %first, ptr %second) personality ptr @__gxx_personality_v0 {
entry:
  %r = invoke i64 @produce() to label %normal unwind label %pad
normal:
  indirectbr ptr %first, [label %reads_result, label %shared, label %normal]
pad:
  %e = landingpad { ptr, i32 } cleanup
  indirectbr ptr %second, [label %shared]
reads_result:
  call void @consume(i64 %r)
  ret void
shared:
  ret void
}
