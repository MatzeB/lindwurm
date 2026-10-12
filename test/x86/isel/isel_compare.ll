; One function per form of `cmp` and `test`. Each returns 1 when the
; comparison holds and 0 otherwise.

define i32 @_cmp_rr(i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

define i32 @_cmp_ri64(i64 %a) {
  %c = icmp ugt i64 %a, 1000
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

; The load on the right: cmp reg, mem.
define i32 @_cmp_rm(i32 %a, ptr %p) {
  %v = load i32, ptr %p
  %c = icmp slt i32 %a, %v
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

; The load on the left: cmp mem, reg, no swap needed.
define i32 @_cmp_mr(ptr %p, i64 %a) {
  %v = load i64, ptr %p
  %c = icmp ult i64 %v, %a
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

; A load and an immediate in one instruction.
define i32 @_cmp_mi(ptr %p) {
  %v = load i32, ptr %p
  %c = icmp sgt i32 %v, 7
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

; Against zero from memory: test cannot take memory twice.
define i32 @_cmp_m0(ptr %p) {
  %v = load i64, ptr %p
  %c = icmp eq i64 %v, 0
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

define i32 @_test_rr(i32 %a) {
  %c = icmp ne i32 %a, 0
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

define i32 @_test_mask(i32 %a) {
  %m = and i32 %a, 12
  %c = icmp eq i32 %m, 0
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

define i32 @_test_and_rr(i64 %a, i64 %b) {
  %m = and i64 %a, %b
  %c = icmp ne i64 %m, 0
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

define i32 @_test_mask_mem(ptr %p) {
  %v = load i32, ptr %p
  %m = and i32 %v, 256
  %c = icmp ne i32 %m, 0
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

; x > -1 is x >= 0, a sign test.
define i32 @_sign_nonneg(i32 %a) {
  %c = icmp sgt i32 %a, -1
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

define i32 @_sign_neg(i64 %a) {
  %c = icmp slt i64 %a, 0
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

; The value is needed as well: the load stays, the compare reads the register.
define i32 @_load_used_twice(ptr %p) {
  %v = load i32, ptr %p
  %c = icmp sgt i32 %v, 7
  %r = select i1 %c, i32 %v, i32 0
  ret i32 %r
}

; A constant on the left, not canonical but legal: the condition turns.
define i32 @_const_left(i32 %a) {
  %c = icmp slt i32 5, %a
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

; The comparison has the subtraction's operands the other way round: it uses
; the subtraction's flags with the condition turned, b < a being a > b.
define i32 @_sub_swapped(i32 %a, i32 %b) {
  %d = sub i32 %a, %b
  %c = icmp slt i32 %b, %a
  %r = select i1 %c, i32 %d, i32 0
  ret i32 %r
}

; Comparing against zero what an instruction just computed: its flags say it
; already. A counter that runs down ends the loop with `dec` and a branch.
define i32 @_flags_dec(i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [ %n, %entry ], [ %next, %loop ]
  %count = phi i32 [ 0, %entry ], [ %count.next, %loop ]
  %count.next = add i32 %count, 3
  %next = add i32 %i, -1
  %done = icmp eq i32 %next, 0
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %count.next
}

; After `and` the flags are those `test` would set: any condition will do.
define i32 @_flags_and_signed(i32 %a, i32 %b) {
  %m = and i32 %a, %b
  %c = icmp slt i32 %m, 0
  %r = select i1 %c, i32 %m, i32 7
  ret i32 %r
}

define i32 @_flags_and_greater(i32 %a, i32 %b) {
  %m = or i32 %a, %b
  %c = icmp sgt i32 %m, 0
  %r = select i1 %c, i32 %m, i32 7
  ret i32 %r
}

; After `add`, OF says overflow: greater than zero still needs the test.
define i32 @_flags_add_greater(i32 %a, i32 %b) {
  %s = add i32 %a, %b
  %c = icmp sgt i32 %s, 0
  %r = select i1 %c, i32 %s, i32 7
  ret i32 %r
}

define i32 @_flags_sub_equal(i32 %a, i32 %b) {
  %d = sub i32 %a, %b
  %c = icmp eq i32 %d, 0
  %r = select i1 %c, i32 100, i32 %d
  ret i32 %r
}

; The addition reads memory; its flags serve all the same.
define i64 @_flags_add_memory(ptr %p, i64 %a) {
  %v = load i64, ptr %p
  %s = add i64 %a, %v
  %c = icmp ne i64 %s, 0
  %r = select i1 %c, i64 %s, i64 5
  ret i64 %r
}

; Testing a single bit is `bt`, which leaves it in CF. The `and 31` in front
; of the index goes: `bt` takes it modulo 32 itself.
define i32 @_bt_shl32(i32 %x, i32 %n) {
  %m = and i32 %n, 31
  %bit = shl nuw i32 1, %m
  %t = and i32 %x, %bit
  %c = icmp ne i32 %t, 0
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

define i32 @_bt_lshr64(i64 %x, i64 %n) {
  %s = lshr i64 %x, %n
  %t = and i64 %s, 1
  %c = icmp eq i64 %t, 0
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

; Bit 40 does not fit `test`'s sign-extended 32-bit immediate.
define i32 @_bt_const64(i64 %x) {
  %t = and i64 %x, 1099511627776
  %c = icmp ne i64 %t, 0
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

; The word is loaded first: `bt` on memory addresses a bit string.
define i32 @_bt_load(ptr %p, i32 %n) {
  %w = load i32, ptr %p
  %bit = shl nuw i32 1, %n
  %t = and i32 %w, %bit
  %c = icmp ne i32 %t, 0
  %r = select i1 %c, i32 1, i32 0
  ret i32 %r
}

; Shifts take their count modulo the register width too.
define i32 @_shl_masked(i32 %x, i32 %n) {
  %m = and i32 %n, 31
  %r = shl i32 %x, %m
  ret i32 %r
}
