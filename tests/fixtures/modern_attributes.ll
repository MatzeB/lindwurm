declare void @hybrid() hybrid_patchable
declare void @uniform() nodivergencesource
declare void @type_checked() sanitize_type
declare void @numerically_checked() sanitize_numerical_stability
declare void @realtime() sanitize_realtime
declare void @blocking() sanitize_realtime_blocking
declare void @elidable() coro_elide_safe
declare noext i8 @no_extension(i8 noext)
declare noext { i32 } @aggregate_extension({ i32 } noext)
declare alignstack(8) i32 @aligned_return()
declare void @release(ptr dead_on_return)
define noext i8 @caller(i8 noext %x, ptr dead_on_return %p) #0 {
entry:
  call void @release(ptr dead_on_return %p)
  %v = call noext i8 @no_extension(i8 noext %x)
  ret i8 %v
}
attributes #0 = { hybrid_patchable nodivergencesource sanitize_type sanitize_numerical_stability sanitize_realtime coro_elide_safe }
