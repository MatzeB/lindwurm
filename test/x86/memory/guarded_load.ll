; A read already present before a rejecting guard is needed only after it.
; Moving it down must preserve the contents it observes and all other effects.

@pair = external global [2 x i64], align 16
@small = external global i32, align 4

declare void @touch(ptr)

define i64 @guarded_payload(ptr %gatep, ptr %payload, i64 %mask) {
entry:
  %gate = load i64, ptr %gatep, align 8
  %value = load i64, ptr @pair, align 8
  %reject = icmp eq i64 %gate, 0
  br i1 %reject, label %no, label %yes
yes:
  %result = and i64 %value, %mask
  ret i64 %result
no:
  ret i64 0
}

; An edge use belongs to the predecessor, not the phi's join block.
define i64 @guarded_phi(ptr %payload, i1 %take) {
entry:
  %value = load i64, ptr @pair, align 8
  br i1 %take, label %yes, label %no
yes:
  br label %join
no:
  br label %join
join:
  %result = phi i64 [ %value, %yes ], [ 0, %no ]
  ret i64 %result
}

; The new read must remain before the accepted path's write, even though
; that write does not consume its value.
define i64 @target_store(ptr %payload, i1 %take) {
entry:
  %value = load i64, ptr @pair, align 8
  br i1 %take, label %yes, label %no
yes:
  store i64 99, ptr @pair, align 8
  ret i64 %value
no:
  ret i64 0
}

; A possibly aliasing write in the source prevents sinking.
define i64 @source_alias(ptr %payload, i1 %take) {
entry:
  %value = load i64, ptr @pair, align 8
  store i64 99, ptr @pair, align 8
  br i1 %take, label %yes, label %no
yes:
  ret i64 %value
no:
  ret i64 0
}

; A disjoint write may be crossed using the shared byte-range query.
define i64 @source_disjoint(ptr %pair, i1 %take) {
entry:
  %value = load i64, ptr @pair, align 8
  %next = getelementptr i64, ptr @pair, i64 1
  store i64 99, ptr %next, align 8
  br i1 %take, label %yes, label %no
yes:
  ret i64 %value
no:
  ret i64 0
}

define i64 @source_call(ptr %payload, i1 %take) {
entry:
  %value = load i64, ptr @pair, align 8
  call void @touch(ptr @pair)
  br i1 %take, label %yes, label %no
yes:
  ret i64 %value
no:
  ret i64 0
}

; The value is needed on both sides, so no single successor suffices.
define i64 @both_paths(ptr %payload, i1 %take) {
entry:
  %value = load i64, ptr @pair, align 8
  br i1 %take, label %yes, label %no
yes:
  %a = add i64 %value, 2
  ret i64 %a
no:
  %b = add i64 %value, 3
  ret i64 %b
}

define i64 @volatile_payload(ptr %payload, i1 %take) {
entry:
  %value = load volatile i64, ptr @pair, align 8
  br i1 %take, label %yes, label %no
yes:
  ret i64 %value
no:
  ret i64 0
}

define i64 @atomic_payload(ptr %payload, i1 %take) {
entry:
  %value = load atomic i64, ptr @pair monotonic, align 8
  br i1 %take, label %yes, label %no
yes:
  ret i64 %value
no:
  ret i64 0
}

; A load already protected by a guard must not move onto the null fast path.
define i64 @already_guarded(ptr %payload, i1 %take) {
entry:
  br i1 %take, label %yes, label %no
yes:
  %value = load i64, ptr %payload, align 8
  ret i64 %value
no:
  ret i64 0
}

define i32 @guarded32(ptr %payload, i1 %take, i32 %mask) {
entry:
  %value = load i32, ptr @small, align 4
  br i1 %take, label %yes, label %no
yes:
  %result = and i32 %value, %mask
  ret i32 %result
no:
  ret i32 0
}

; Both exits need the value. Their states must use the same joined definition.
define i64 @target_branch(ptr %payload, i1 %take, i1 %choose) {
entry:
  %value = load i64, ptr @pair, align 8
  br i1 %take, label %yes, label %no
yes:
  br i1 %choose, label %one, label %two
one:
  ret i64 %value
two:
  %next = add i64 %value, 1
  ret i64 %next
no:
  ret i64 0
}

; Sink to the preheader, never into the repeatedly entered loop header.
define i64 @nested_loop(ptr %payload, i1 %take, i64 %n) {
entry:
  %value = load i64, ptr @pair, align 8
  br i1 %take, label %preheader, label %no
preheader:
  br label %loop
loop:
  %i = phi i64 [ 0, %preheader ], [ %next, %loop ]
  %sum = phi i64 [ 0, %preheader ], [ %added, %loop ]
  %added = add i64 %sum, %value
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %exit
exit:
  ret i64 %added
no:
  ret i64 0
}

; The direct successor has another entry: sinking there could add reads.
define i64 @multiple_entries(ptr %payload, i1 %direct, i1 %indirect) {
entry:
  %value = load i64, ptr @pair, align 8
  br i1 %direct, label %join, label %other
other:
  br i1 %indirect, label %join, label %no
join:
  ret i64 %value
no:
  ret i64 0
}

; Carrying a dynamic base or index can cost more than the eliminated reads.
define i64 @dynamic_payload(ptr %payload, i1 %take) {
entry:
  %value = load i64, ptr %payload, align 8
  br i1 %take, label %yes, label %no
yes:
  ret i64 %value
no:
  ret i64 0
}

define i64 @indexed_payload(i64 %index, i1 %take) {
entry:
  %p = getelementptr [2 x i64], ptr @pair, i64 0, i64 %index
  %value = load i64, ptr %p, align 8
  br i1 %take, label %yes, label %no
yes:
  ret i64 %value
no:
  ret i64 0
}
