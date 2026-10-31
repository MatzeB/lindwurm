; BLSI (x & -x) and BLSMSK (x ^ (x - 1)) idioms: full-width scalars, sharing
; and flag consumers. lowest_bit_asm.mi holds the assembly,
; lowest_bit_check.ll checks the results.
target triple = "x86_64-unknown-linux-gnu"

define i32 @lowest32(i32 %x) #0 {
  %n = sub i32 0, %x
  %r = and i32 %x, %n
  ret i32 %r
}

define i32 @lowest_commute32(i32 %x) #0 {
  %n = sub i32 0, %x
  %r = and i32 %n, %x
  ret i32 %r
}

define i1 @lowest_zero32(i32 %x) #0 {
  %n = sub i32 0, %x
  %r = and i32 %x, %n
  %c = icmp eq i32 %r, 0
  ret i1 %c
}

define i1 @lowest_sign32(i32 %x) #0 {
  %n = sub i32 0, %x
  %r = and i32 %x, %n
  %c = icmp slt i32 %r, 0
  ret i1 %c
}

define i1 @lowest_positive32(i32 %x) #0 {
  %n = sub i32 0, %x
  %r = and i32 %x, %n
  %c = icmp sgt i32 %r, 0
  ret i1 %c
}

define i32 @lowest_select32(i32 %x, i32 %y) #0 {
  %n = sub i32 0, %x
  %r = and i32 %x, %n
  %c = icmp eq i32 %r, 0
  %s = select i1 %c, i32 %y, i32 %r
  ret i32 %s
}

define i32 @lowest_shared32(i32 %x, ptr %out) #0 {
  %n = sub i32 0, %x
  store i32 %n, ptr %out
  %r = and i32 %x, %n
  ret i32 %r
}

define i32 @lowest_base32(i32 %x) #1 {
  %n = sub i32 0, %x
  %r = and i32 %x, %n
  ret i32 %r
}

define i32 @mask32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = xor i32 %x, %d
  ret i32 %r
}

define i32 @mask_commute32(i32 %x) #0 {
  %d = add i32 -1, %x
  %r = xor i32 %d, %x
  ret i32 %r
}

define i32 @mask_sub32(i32 %x) #0 {
  %d = sub i32 %x, 1
  %r = xor i32 %x, %d
  ret i32 %r
}

define i1 @mask_small32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = xor i32 %x, %d
  %c = icmp ult i32 %r, 16
  ret i1 %c
}

define i1 @mask_zero32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = xor i32 %x, %d
  %c = icmp eq i32 %r, 0
  ret i1 %c
}

define i32 @mask_shared32(i32 %x, ptr %out) #0 {
  %d = add i32 %x, -1
  store i32 %d, ptr %out
  %r = xor i32 %x, %d
  ret i32 %r
}

define i32 @mask_base32(i32 %x) #1 {
  %d = add i32 %x, -1
  %r = xor i32 %x, %d
  ret i32 %r
}

define i64 @lowest64(i64 %x) #0 {
  %n = sub i64 0, %x
  %r = and i64 %x, %n
  ret i64 %r
}

define i64 @lowest_commute64(i64 %x) #0 {
  %n = sub i64 0, %x
  %r = and i64 %n, %x
  ret i64 %r
}

define i1 @lowest_zero64(i64 %x) #0 {
  %n = sub i64 0, %x
  %r = and i64 %x, %n
  %c = icmp eq i64 %r, 0
  ret i1 %c
}

define i1 @lowest_sign64(i64 %x) #0 {
  %n = sub i64 0, %x
  %r = and i64 %x, %n
  %c = icmp slt i64 %r, 0
  ret i1 %c
}

define i1 @lowest_positive64(i64 %x) #0 {
  %n = sub i64 0, %x
  %r = and i64 %x, %n
  %c = icmp sgt i64 %r, 0
  ret i1 %c
}

define i64 @lowest_select64(i64 %x, i64 %y) #0 {
  %n = sub i64 0, %x
  %r = and i64 %x, %n
  %c = icmp eq i64 %r, 0
  %s = select i1 %c, i64 %y, i64 %r
  ret i64 %s
}

define i64 @lowest_shared64(i64 %x, ptr %out) #0 {
  %n = sub i64 0, %x
  store i64 %n, ptr %out
  %r = and i64 %x, %n
  ret i64 %r
}

define i64 @lowest_base64(i64 %x) #1 {
  %n = sub i64 0, %x
  %r = and i64 %x, %n
  ret i64 %r
}

define i64 @mask64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = xor i64 %x, %d
  ret i64 %r
}

define i64 @mask_commute64(i64 %x) #0 {
  %d = add i64 -1, %x
  %r = xor i64 %d, %x
  ret i64 %r
}

define i64 @mask_sub64(i64 %x) #0 {
  %d = sub i64 %x, 1
  %r = xor i64 %x, %d
  ret i64 %r
}

define i1 @mask_small64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = xor i64 %x, %d
  %c = icmp ult i64 %r, 16
  ret i1 %c
}

define i1 @mask_zero64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = xor i64 %x, %d
  %c = icmp eq i64 %r, 0
  ret i1 %c
}

define i64 @mask_shared64(i64 %x, ptr %out) #0 {
  %d = add i64 %x, -1
  store i64 %d, ptr %out
  %r = xor i64 %x, %d
  ret i64 %r
}

define i64 @mask_base64(i64 %x) #1 {
  %d = add i64 %x, -1
  %r = xor i64 %x, %d
  ret i64 %r
}

define i8 @lowest_narrow8(i8 %x) #0 {
  %n = sub i8 0, %x
  %r = and i8 %x, %n
  ret i8 %r
}

define i16 @mask_narrow16(i16 %x) #0 {
  %d = add i16 %x, -1
  %r = xor i16 %x, %d
  ret i16 %r
}

attributes #0 = { "target-features"="+bmi" }
attributes #1 = { "target-features"="-bmi" }
