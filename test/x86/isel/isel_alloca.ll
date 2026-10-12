declare void @llvm.lifetime.start.p0(i64, ptr)
declare void @llvm.lifetime.end.p0(i64, ptr)
declare void @fill_array(ptr)
declare void @fill_record(ptr)
declare void @fill_packed_record(ptr)
declare i64 @check_two_slots(ptr, ptr)

define i64 @stack_scalar(i64 %value) {
  %slot = alloca i64
  store i64 %value, ptr %slot
  %result = load i64, ptr %slot
  ret i64 %result
}

define i64 @stack_distinct() {
  %a = alloca i64
  %b = alloca i64
  store i64 17, ptr %a
  store i64 29, ptr %b
  %result = tail call i64 @check_two_slots(ptr %a, ptr %b)
  ret i64 %result
}

define i64 @stack_array(i64 %value) {
  %slots = alloca i64, i32 4, align 16
  call void @llvm.lifetime.start.p0(i64 32, ptr %slots)
  %last = getelementptr i64, ptr %slots, i64 3
  store i64 %value, ptr %last
  call void @fill_array(ptr %slots)
  %first_value = load i64, ptr %slots
  %last_value = load i64, ptr %last
  %result = add i64 %first_value, %last_value
  call void @llvm.lifetime.end.p0(i64 32, ptr %slots)
  ret i64 %result
}

define i64 @stack_record() {
  %record = alloca { i8, i64 }
  call void @fill_record(ptr %record)
  %field = getelementptr i8, ptr %record, i64 8
  %value = load i64, ptr %field
  ret i64 %value
}

define i64 @stack_packed_record() {
  %record = alloca <{ i8, i64 }>
  call void @fill_packed_record(ptr %record)
  %field = getelementptr i8, ptr %record, i64 1
  %value = load i64, ptr %field, align 1
  ret i64 %value
}

define i64 @stack_alignment() {
  %slot = alloca i8, align 16
  %address = ptrtoint ptr %slot to i64
  %low = and i64 %address, 15
  ret i64 %low
}

define i64 @stack_zero_alignment() {
  %slot = alloca i64, i32 0, align 16
  %address = ptrtoint ptr %slot to i64
  %low = and i64 %address, 15
  ret i64 %low
}

define void @stack_markers_only() {
  %slot = alloca i64
  call void @llvm.lifetime.start.p0(i64 -1, ptr %slot)
  call void @llvm.lifetime.end.p0(i64 -1, ptr %slot)
  ret void
}

define i64 @stack_branch(i64 %value) {
  %slot = alloca i64
  call void @llvm.lifetime.start.p0(i64 8, ptr %slot)
  store i64 %value, ptr %slot
  %cond = icmp slt i64 %value, 0
  br i1 %cond, label %negative, label %positive
negative:
  %neg = load i64, ptr %slot
  call void @llvm.lifetime.end.p0(i64 8, ptr %slot)
  ret i64 %neg
positive:
  %pos = load i64, ptr %slot
  call void @llvm.lifetime.end.p0(i64 8, ptr %slot)
  ret i64 %pos
}
