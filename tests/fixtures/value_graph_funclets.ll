declare i32 @personality(...)
declare void @callee()
define void @funclets() personality ptr @personality {
entry:
  invoke void @callee()
          to label %done unwind label %dispatch
dispatch:
  %switch = catchswitch within none [label %handler] unwind label %cleanup
handler:
  %pad = catchpad within %switch [ptr null, i32 64]
  call void @callee() [ "funclet"(token %pad) ]
  catchret from %pad to label %done
cleanup:
  %clean = cleanuppad within none []
  cleanupret from %clean unwind to caller
done:
  ret void
}
