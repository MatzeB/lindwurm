; A register use on just one arm must not protect an address used after
; the join. Protection would pull the address calculation onto both paths.
declare void @consume_pointer(ptr)

define i32 @conditional_materialization(ptr %base, i1 %call) {
entry:
  %address = getelementptr i8, ptr %base, i64 16
  br i1 %call, label %materialize, label %join
materialize:
  call void @consume_pointer(ptr %address)
  br label %join
join:
  %value = load i32, ptr %address
  ret i32 %value
}

; No individual register use post-dominates the load, but the two stores
; together cover every path, so protection needs no extra address executions.
define i32 @covered_materialization(ptr %base, ptr %left_out, ptr %right_out, i1 %left) {
entry:
  %address = getelementptr i8, ptr %base, i64 16
  %value = load i32, ptr %address
  br i1 %left, label %store_left, label %store_right
store_left:
  store ptr %address, ptr %left_out
  ret i32 %value
store_right:
  store ptr %address, ptr %right_out
  ret i32 %value
}
