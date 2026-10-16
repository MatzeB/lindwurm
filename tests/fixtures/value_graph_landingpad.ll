@typeinfo = external constant ptr
@replacement = external constant ptr
declare i32 @personality(...)
declare i32 @callee()
define i32 @exception(ptr %local) personality ptr @personality {
entry:
  %result = invoke i32 @callee()
          to label %normal unwind label %exception
normal:
  ret i32 %result
exception:
  %caught = landingpad { ptr, i32 }
          cleanup
          catch ptr @typeinfo
          filter [1 x ptr] [ptr @typeinfo]
  resume { ptr, i32 } %caught
}
