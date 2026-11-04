; Indexed fields of incoming frame objects, formed during selection.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare void @touch_scratch(ptr, i64)

define i64 @array_load1(ptr byval([256 x i8]) align 16 %a, i64 %i)  {
  %offset = mul i64 %i, 1
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  ret i64 %old
}

define i64 @array_store1(ptr byval([256 x i8]) align 16 %a, i64 %i, i64 %value)  {
  %offset = mul i64 %i, 1
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  store volatile i64 %value, ptr %p, align 1
  %new = load volatile i64, ptr %p, align 1
  %result = xor i64 %old, %new
  ret i64 %result
}

define i64 @array_load2(ptr byval([256 x i8]) align 16 %a, i64 %i)  {
  %offset = mul i64 %i, 2
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  ret i64 %old
}

define i64 @array_store2(ptr byval([256 x i8]) align 16 %a, i64 %i, i64 %value)  {
  %offset = mul i64 %i, 2
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  store volatile i64 %value, ptr %p, align 1
  %new = load volatile i64, ptr %p, align 1
  %result = xor i64 %old, %new
  ret i64 %result
}

define i64 @array_load4(ptr byval([256 x i8]) align 16 %a, i64 %i)  {
  %offset = mul i64 %i, 4
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  ret i64 %old
}

define i64 @array_store4(ptr byval([256 x i8]) align 16 %a, i64 %i, i64 %value)  {
  %offset = mul i64 %i, 4
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  store volatile i64 %value, ptr %p, align 1
  %new = load volatile i64, ptr %p, align 1
  %result = xor i64 %old, %new
  ret i64 %result
}

define i64 @array_load8(ptr byval([256 x i8]) align 16 %a, i64 %i)  {
  %offset = mul i64 %i, 8
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  ret i64 %old
}

define i64 @array_store8(ptr byval([256 x i8]) align 16 %a, i64 %i, i64 %value)  {
  %offset = mul i64 %i, 8
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  store volatile i64 %value, ptr %p, align 1
  %new = load volatile i64, ptr %p, align 1
  %result = xor i64 %old, %new
  ret i64 %result
}

define i64 @array_load16(ptr byval([256 x i8]) align 16 %a, i64 %i)  {
  %offset = mul i64 %i, 16
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  ret i64 %old
}

define i64 @array_store16(ptr byval([256 x i8]) align 16 %a, i64 %i, i64 %value)  {
  %offset = mul i64 %i, 16
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  store volatile i64 %value, ptr %p, align 1
  %new = load volatile i64, ptr %p, align 1
  %result = xor i64 %old, %new
  ret i64 %result
}

define i64 @array_load_fp(ptr byval([256 x i8]) align 16 %a, i64 %i) "frame-pointer"="all" {
  %offset = mul i64 %i, 8
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  ret i64 %old
}

define i64 @array_store_fp(ptr byval([256 x i8]) align 16 %a, i64 %i, i64 %value) "frame-pointer"="all" {
  %offset = mul i64 %i, 8
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  store volatile i64 %value, ptr %p, align 1
  %new = load volatile i64, ptr %p, align 1
  %result = xor i64 %old, %new
  ret i64 %result
}

define i64 @reversed_load(ptr byval([256 x i8]) align 16 %a, i64 %i)  {
  %baseint = ptrtoint ptr %a to i64
  %sum = add i64 %i, %baseint
  %bits = add i64 %sum, 24
  %p = inttoptr i64 %bits to ptr
  %old = load volatile i64, ptr %p, align 1
  ret i64 %old
}

define i64 @reversed_store(ptr byval([256 x i8]) align 16 %a, i64 %i, i64 %value)  {
  %baseint = ptrtoint ptr %a to i64
  %sum = add i64 %i, %baseint
  %bits = add i64 %sum, 24
  %p = inttoptr i64 %bits to ptr
  %old = load volatile i64, ptr %p, align 1
  store volatile i64 %value, ptr %p, align 1
  %new = load volatile i64, ptr %p, align 1
  %result = xor i64 %old, %new
  ret i64 %result
}

define i64 @dynamic_index(ptr byval([256 x i8]) align 16 %a, i64 %i)  {
  %n = add i64 %i, 33
  %space = alloca i8, i64 %n, align 16
  store volatile i8 5, ptr %space
  call void @touch_scratch(ptr %space, i64 %n)
  %offset = mul i64 %i, 8
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  %lastindex = sub i64 %n, 1
  %last = getelementptr i8, ptr %space, i64 %lastindex
  %x = load volatile i8, ptr %space
  %y = load volatile i8, ptr %last
  %sum = add i8 %x, %y
  %wide = zext i8 %sum to i64
  %result = xor i64 %old, %wide
  ret i64 %result
}

define i64 @wrapping_index(ptr byval([256 x i8]) align 16 %a, i64 %i)  {
  %short = trunc i64 %i to i32
  %product = mul i32 %short, 8
  %offset = zext i32 %product to i64
  %base = getelementptr i8, ptr %a, i64 24
  %p = getelementptr i8, ptr %base, i64 %offset
  %old = load volatile i64, ptr %p, align 1
  ret i64 %old
}

define i64 @local_index(i64 %i) {
  %a = alloca [256 x i8], align 16
  call void @touch_scratch(ptr %a, i64 256)
  %p = getelementptr i8, ptr %a, i64 %i
  %v = load volatile i8, ptr %p, align 1
  %r = zext i8 %v to i64
  ret i64 %r
}
