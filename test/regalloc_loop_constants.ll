; Reduced Richards shape: the switch uses two masks and a null pointer in a
; loop with an indirect call. Saved incoming registers are only read at exit.
@last_tag = dso_local global i64 0

define void @walk(ptr %first) {
entry:
  %empty = icmp eq ptr %first, null
  br i1 %empty, label %exit, label %loop
loop:
  %node = phi ptr [ %first, %entry ], [ %next, %join ]
  %state_addr = getelementptr i8, ptr %node, i64 8
  %state = load i32, ptr %state_addr
  switch i32 %state, label %exit [
    i32 0, label %invoke
    i32 1, label %invoke
    i32 2, label %skip
    i32 3, label %payload
    i32 4, label %skip
    i32 5, label %skip
    i32 6, label %skip
    i32 7, label %skip
  ]
payload:
  %payload_addr = getelementptr i8, ptr %node, i64 16
  %p = load ptr, ptr %payload_addr
  br label %invoke
invoke:
  %arg = phi ptr [ null, %loop ], [ null, %loop ], [ %p, %payload ]
  %fn_addr = getelementptr i8, ptr %node, i64 24
  %fn = load ptr, ptr %fn_addr
  %tag_addr = getelementptr i8, ptr %node, i64 32
  %tag = load i64, ptr %tag_addr
  %returned = call ptr %fn(ptr %arg, ptr %node)
  store i64 %tag, ptr @last_tag
  br label %join
skip:
  %link = load ptr, ptr %node
  br label %join
join:
  %next = phi ptr [ %returned, %invoke ], [ %link, %skip ]
  %done = icmp eq ptr %next, null
  br i1 %done, label %exit, label %loop
exit:
  ret void
}
