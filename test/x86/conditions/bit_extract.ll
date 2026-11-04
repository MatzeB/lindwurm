; Handwritten bit-extraction/equality shapes, independent of benchmark code.
; A selected bit is compared with an unrestricted word, not just zero.
; Variable shifts mask their counts; unbounded/shared forms are negative cases.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@branch_observer = internal global i64 0

define i64 @bit_eq_imm_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, 18
  %bit = and i32 %shift, 1
  %condition = icmp eq i32 %y, %bit
  %alternate = xor i32 %x, 994
  %chosen = select i1 %condition, i32 %x, i32 %alternate
  %out = add i32 %chosen, 0
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_eq_masked_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp eq i32 %bit, %y
  %alternate = xor i32 %x, 994
  %chosen = select i1 %condition, i32 %x, i32 %alternate
  %out = add i32 %chosen, 0
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_ne_branch_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp ne i32 %bit, %y
  %alternate = xor i32 %x, 994
  br i1 %condition, label %yes, label %no
yes:
  %yes_ext = zext i32 %x to i64
  store volatile i64 %yes_ext, ptr @branch_observer
  br label %join
no:
  %no_ext = zext i32 %alternate to i64
  store volatile i64 %no_ext, ptr @branch_observer
  br label %join
join:
  %out = phi i32 [ %x, %yes ], [ %alternate, %no ]
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_zero_test_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp ne i32 %bit, 0
  %out = zext i1 %condition to i32
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_zext_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp ne i32 %bit, 0
  %out = zext i1 %condition to i32
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_sext_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp ne i32 %bit, 0
  %out = sext i1 %condition to i32
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_adc_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp ne i32 %bit, 0
  %carry = zext i1 %condition to i32
  %out = add i32 %y, %carry
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_sbb_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp ne i32 %bit, 0
  %carry = zext i1 %condition to i32
  %out = sub i32 %y, %carry
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_load_eq_32(ptr %pointer, i64 %wide_n, i64 %wide_y) {
  %x = load i32, ptr %pointer, align 1
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp eq i32 %y, %bit
  %alternate = xor i32 %x, 994
  %chosen = select i1 %condition, i32 %x, i32 %alternate
  %out = add i32 %chosen, 0
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_unbounded_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %n
  %bit = and i32 %shift, 1
  %condition = icmp eq i32 %bit, %y
  %alternate = xor i32 %x, 994
  %chosen = select i1 %condition, i32 %x, i32 %alternate
  %out = add i32 %chosen, 0
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_two_bits_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 3
  %condition = icmp eq i32 %bit, %y
  %alternate = xor i32 %x, 994
  %chosen = select i1 %condition, i32 %x, i32 %alternate
  %out = add i32 %chosen, 0
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_shared_shift_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp eq i32 %bit, %y
  %alternate = xor i32 %x, 994
  %chosen = select i1 %condition, i32 %x, i32 %alternate
  %out = add i32 %chosen, %shift
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_shared_bit_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp eq i32 %bit, %y
  %alternate = xor i32 %x, 994
  %chosen = select i1 %condition, i32 %x, i32 %alternate
  %out = add i32 %chosen, %bit
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_live_flags_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp ne i32 %bit, 0
  %carry = zext i1 %condition to i32
  %sum = add i32 %x, %y
  %overflow = icmp ult i32 %sum, %x
  %adjusted = add i32 %sum, %carry
  %overflow_word = zext i1 %overflow to i32
  %out = xor i32 %adjusted, %overflow_word
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_live_equal_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp eq i32 %bit, %y
  %alternate = xor i32 %x, 994
  %chosen = select i1 %condition, i32 %x, i32 %alternate
  %sum = add i32 %x, %y
  %overflow = icmp ult i32 %sum, %x
  %ovword = zext i1 %overflow to i32
  %out = xor i32 %chosen, %ovword
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_shared_condition_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp eq i32 %bit, %y
  %alternate = xor i32 %x, 994
  %saved_condition = zext i1 %condition to i64
  store volatile i64 %saved_condition, ptr @branch_observer
  call void @flag_clobber()
  %chosen = select i1 %condition, i32 %x, i32 %alternate
  %out = add i32 %chosen, 0
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_bts_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %mask = shl i32 1, %count
  %out = or i32 %x, %mask
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_btr_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %mask = shl i32 1, %count
  %inverse = xor i32 %mask, -1
  %out = and i32 %x, %inverse
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_btc_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 31
  %mask = shl i32 1, %count
  %out = xor i32 %x, %mask
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_eq_imm_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, 63
  %bit = and i64 %shift, 1
  %condition = icmp eq i64 %y, %bit
  %alternate = xor i64 %x, 994
  %chosen = select i1 %condition, i64 %x, i64 %alternate
  %out = add i64 %chosen, 0
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_eq_masked_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp eq i64 %bit, %y
  %alternate = xor i64 %x, 994
  %chosen = select i1 %condition, i64 %x, i64 %alternate
  %out = add i64 %chosen, 0
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_ne_branch_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp ne i64 %bit, %y
  %alternate = xor i64 %x, 994
  br i1 %condition, label %yes, label %no
yes:
  %yes_ext = add i64 %x, 0
  store volatile i64 %yes_ext, ptr @branch_observer
  br label %join
no:
  %no_ext = add i64 %alternate, 0
  store volatile i64 %no_ext, ptr @branch_observer
  br label %join
join:
  %out = phi i64 [ %x, %yes ], [ %alternate, %no ]
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_zero_test_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp ne i64 %bit, 0
  %out = zext i1 %condition to i64
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_zext_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp ne i64 %bit, 0
  %out = zext i1 %condition to i64
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_sext_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp ne i64 %bit, 0
  %out = sext i1 %condition to i64
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_adc_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp ne i64 %bit, 0
  %carry = zext i1 %condition to i64
  %out = add i64 %y, %carry
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_sbb_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp ne i64 %bit, 0
  %carry = zext i1 %condition to i64
  %out = sub i64 %y, %carry
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_load_eq_64(ptr %pointer, i64 %wide_n, i64 %wide_y) {
  %x = load i64, ptr %pointer, align 1
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp eq i64 %y, %bit
  %alternate = xor i64 %x, 994
  %chosen = select i1 %condition, i64 %x, i64 %alternate
  %out = add i64 %chosen, 0
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_unbounded_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %n
  %bit = and i64 %shift, 1
  %condition = icmp eq i64 %bit, %y
  %alternate = xor i64 %x, 994
  %chosen = select i1 %condition, i64 %x, i64 %alternate
  %out = add i64 %chosen, 0
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_two_bits_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 3
  %condition = icmp eq i64 %bit, %y
  %alternate = xor i64 %x, 994
  %chosen = select i1 %condition, i64 %x, i64 %alternate
  %out = add i64 %chosen, 0
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_shared_shift_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp eq i64 %bit, %y
  %alternate = xor i64 %x, 994
  %chosen = select i1 %condition, i64 %x, i64 %alternate
  %out = add i64 %chosen, %shift
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_shared_bit_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp eq i64 %bit, %y
  %alternate = xor i64 %x, 994
  %chosen = select i1 %condition, i64 %x, i64 %alternate
  %out = add i64 %chosen, %bit
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_live_flags_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp ne i64 %bit, 0
  %carry = zext i1 %condition to i64
  %sum = add i64 %x, %y
  %overflow = icmp ult i64 %sum, %x
  %adjusted = add i64 %sum, %carry
  %overflow_word = zext i1 %overflow to i64
  %out = xor i64 %adjusted, %overflow_word
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_live_equal_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp eq i64 %bit, %y
  %alternate = xor i64 %x, 994
  %chosen = select i1 %condition, i64 %x, i64 %alternate
  %sum = add i64 %x, %y
  %overflow = icmp ult i64 %sum, %x
  %ovword = zext i1 %overflow to i64
  %out = xor i64 %chosen, %ovword
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_shared_condition_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp eq i64 %bit, %y
  %alternate = xor i64 %x, 994
  %saved_condition = zext i1 %condition to i64
  store volatile i64 %saved_condition, ptr @branch_observer
  call void @flag_clobber()
  %chosen = select i1 %condition, i64 %x, i64 %alternate
  %out = add i64 %chosen, 0
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_bts_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %mask = shl i64 1, %count
  %out = or i64 %x, %mask
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_btr_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %mask = shl i64 1, %count
  %inverse = xor i64 %mask, -1
  %out = and i64 %x, %inverse
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_btc_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 63
  %mask = shl i64 1, %count
  %out = xor i64 %x, %mask
  %result = add i64 %out, 0
  ret i64 %result
}

define i64 @bit_eq_masked_8(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i8
  %n = trunc i64 %wide_n to i8
  %y = trunc i64 %wide_y to i8
  %count = and i8 %n, 7
  %shift = lshr i8 %x, %count
  %bit = and i8 %shift, 1
  %condition = icmp eq i8 %bit, %y
  %alternate = xor i8 %x, 994
  %chosen = select i1 %condition, i8 %x, i8 %alternate
  %out = add i8 %chosen, 0
  %result = zext i8 %out to i64
  ret i64 %result
}

define i64 @bit_eq_masked_16(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i16
  %n = trunc i64 %wide_n to i16
  %y = trunc i64 %wide_y to i16
  %count = and i16 %n, 15
  %shift = lshr i16 %x, %count
  %bit = and i16 %shift, 1
  %condition = icmp eq i16 %bit, %y
  %alternate = xor i16 %x, 994
  %chosen = select i1 %condition, i16 %x, i16 %alternate
  %out = add i16 %chosen, 0
  %result = zext i16 %out to i64
  ret i64 %result
}

define i64 @bit_partial_mask_32(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = trunc i64 %wide_x to i32
  %n = trunc i64 %wide_n to i32
  %y = trunc i64 %wide_y to i32
  %count = and i32 %n, 15
  %shift = lshr i32 %x, %count
  %bit = and i32 %shift, 1
  %condition = icmp eq i32 %bit, %y
  %alternate = xor i32 %x, 994
  %chosen = select i1 %condition, i32 %x, i32 %alternate
  %out = add i32 %chosen, 0
  %result = zext i32 %out to i64
  ret i64 %result
}

define i64 @bit_partial_mask_64(i64 %wide_x, i64 %wide_n, i64 %wide_y) {
  %x = add i64 %wide_x, 0
  %n = add i64 %wide_n, 0
  %y = add i64 %wide_y, 0
  %count = and i64 %n, 31
  %shift = lshr i64 %x, %count
  %bit = and i64 %shift, 1
  %condition = icmp eq i64 %bit, %y
  %alternate = xor i64 %x, 994
  %chosen = select i1 %condition, i64 %x, i64 %alternate
  %out = add i64 %chosen, 0
  %result = add i64 %out, 0
  ret i64 %result
}

define void @flag_clobber() {
  %v = load volatile i64, ptr @branch_observer
  %w = add i64 %v, 7
  store volatile i64 %w, ptr @branch_observer
  ret void
}
