; A scalar constant inserted into an aggregate is no undef: the undef
; matcher looks into aggregate and vector constants only, and the
; insertion stays.
define { i32, i32 } @constant_field({ i32, i32 } %a) {
  %r = insertvalue { i32, i32 } %a, i32 5, 0
  ret { i32, i32 } %r
}
