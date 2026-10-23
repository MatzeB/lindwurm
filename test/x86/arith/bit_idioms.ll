; BLSR and BSR idioms: full-width scalars, sharing and zero semantics.
target triple = "x86_64-unknown-linux-gnu"

define i32 @clear32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  ret i32 %r
}

define i32 @clear_commute32(i32 %x) #0 {
  %d = add i32 -1, %x
  %r = and i32 %d, %x
  ret i32 %r
}

define i32 @clear_sub32(i32 %x) #0 {
  %d = sub i32 %x, 1
  %r = and i32 %x, %d
  ret i32 %r
}

define i1 @clear_zero32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  %c = icmp eq i32 %r, 0
  ret i1 %c
}

define i1 @clear_nonzero32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  %c = icmp ne i32 %r, 0
  ret i1 %c
}

define i1 @clear_sign32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  %c = icmp slt i32 %r, 0
  ret i1 %c
}

define i1 @clear_positive32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  %c = icmp sgt i32 %r, 0
  ret i1 %c
}

define i1 @clear_small32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  %c = icmp ule i32 %r, 1
  ret i1 %c
}

define i32 @clear_shared32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  %s = xor i32 %r, %d
  ret i32 %s
}

define i32 @clear_base32(i32 %x) #1 {
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  ret i32 %r
}

define i32 @index32(i32 %x) #0 {
  %c = call i32 @llvm.ctlz.i32(i32 %x, i1 true)
  %r = xor i32 %c, 31
  ret i32 %r
}

define i32 @index_base32(i32 %x) #1 {
  %c = call i32 @llvm.ctlz.i32(i32 %x, i1 true)
  %r = xor i32 %c, 31
  ret i32 %r
}

define i32 @index_fast32(i32 %x) #2 {
  %c = call i32 @llvm.ctlz.i32(i32 %x, i1 true)
  %r = xor i32 %c, 31
  ret i32 %r
}

define i32 @index_zero32(i32 %x) #0 {
  %c = call i32 @llvm.ctlz.i32(i32 %x, i1 false)
  %r = xor i32 %c, 31
  ret i32 %r
}

define i32 @index_shared32(i32 %x) #0 {
  %c = call i32 @llvm.ctlz.i32(i32 %x, i1 true)
  %r = xor i32 %c, 31
  %s = add i32 %r, %c
  ret i32 %s
}

define i32 @index_freeze32(i32 %x) #0 {
  %c = call i32 @llvm.ctlz.i32(i32 %x, i1 true)
  %f = freeze i32 %c
  %r = xor i32 %f, 31
  ret i32 %r
}

define i1 @index_is_zero32(i32 %x) #0 {
  %c = call i32 @llvm.ctlz.i32(i32 %x, i1 true)
  %r = xor i32 %c, 31
  %z = icmp eq i32 %r, 0
  ret i1 %z
}

define i32 @index_wrong_mask32(i32 %x) #0 {
  %c = call i32 @llvm.ctlz.i32(i32 %x, i1 true)
  %r = xor i32 %c, 30
  ret i32 %r
}

define i64 @clear64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = and i64 %x, %d
  ret i64 %r
}

define i64 @clear_commute64(i64 %x) #0 {
  %d = add i64 -1, %x
  %r = and i64 %d, %x
  ret i64 %r
}

define i64 @clear_sub64(i64 %x) #0 {
  %d = sub i64 %x, 1
  %r = and i64 %x, %d
  ret i64 %r
}

define i1 @clear_zero64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = and i64 %x, %d
  %c = icmp eq i64 %r, 0
  ret i1 %c
}

define i1 @clear_nonzero64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = and i64 %x, %d
  %c = icmp ne i64 %r, 0
  ret i1 %c
}

define i1 @clear_sign64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = and i64 %x, %d
  %c = icmp slt i64 %r, 0
  ret i1 %c
}

define i1 @clear_positive64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = and i64 %x, %d
  %c = icmp sgt i64 %r, 0
  ret i1 %c
}

define i1 @clear_small64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = and i64 %x, %d
  %c = icmp ule i64 %r, 1
  ret i1 %c
}

define i64 @clear_shared64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = and i64 %x, %d
  %s = xor i64 %r, %d
  ret i64 %s
}

define i64 @clear_base64(i64 %x) #1 {
  %d = add i64 %x, -1
  %r = and i64 %x, %d
  ret i64 %r
}

define i64 @index64(i64 %x) #0 {
  %c = call i64 @llvm.ctlz.i64(i64 %x, i1 true)
  %r = xor i64 %c, 63
  ret i64 %r
}

define i64 @index_base64(i64 %x) #1 {
  %c = call i64 @llvm.ctlz.i64(i64 %x, i1 true)
  %r = xor i64 %c, 63
  ret i64 %r
}

define i64 @index_fast64(i64 %x) #2 {
  %c = call i64 @llvm.ctlz.i64(i64 %x, i1 true)
  %r = xor i64 %c, 63
  ret i64 %r
}

define i64 @index_zero64(i64 %x) #0 {
  %c = call i64 @llvm.ctlz.i64(i64 %x, i1 false)
  %r = xor i64 %c, 63
  ret i64 %r
}

define i64 @index_shared64(i64 %x) #0 {
  %c = call i64 @llvm.ctlz.i64(i64 %x, i1 true)
  %r = xor i64 %c, 63
  %s = add i64 %r, %c
  ret i64 %s
}

define i64 @index_freeze64(i64 %x) #0 {
  %c = call i64 @llvm.ctlz.i64(i64 %x, i1 true)
  %f = freeze i64 %c
  %r = xor i64 %f, 63
  ret i64 %r
}

define i1 @index_is_zero64(i64 %x) #0 {
  %c = call i64 @llvm.ctlz.i64(i64 %x, i1 true)
  %r = xor i64 %c, 63
  %z = icmp eq i64 %r, 0
  ret i1 %z
}

define i64 @index_wrong_mask64(i64 %x) #0 {
  %c = call i64 @llvm.ctlz.i64(i64 %x, i1 true)
  %r = xor i64 %c, 62
  ret i64 %r
}

define i8 @clear_narrow8(i8 %x) #0 {
  %d = add i8 %x, -1
  %r = and i8 %x, %d
  ret i8 %r
}

define i16 @clear_narrow16(i16 %x) #0 {
  %d = add i16 %x, -1
  %r = and i16 %x, %d
  ret i16 %r
}

define i64 @clear_after_call(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = and i64 %x, %d
  %z = icmp eq i64 %r, 0
  call void @clobber()
  %s = select i1 %z, i64 7, i64 %r
  ret i64 %s
}

define i64 @index_loop(i64 %x) #0 {
  br label %loop
  loop:
  %v = phi i64 [ %x, %0 ], [ %r, %loop ]
  %n = phi i32 [ 4, %0 ], [ %next, %loop ]
  %c = call i64 @llvm.ctlz.i64(i64 %v, i1 true)
  %r = xor i64 %c, 63
  %next = add i32 %n, -1
  %done = icmp eq i32 %next, 0
  br i1 %done, label %exit, label %loop
  exit:
  ret i64 %r
}

define i32 @clear_select_eq32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  %c = icmp eq i32 %r, 0
  %s = select i1 %c, i32 7, i32 %r
  ret i32 %s
}

define i32 @clear_select_sign32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  %c = icmp slt i32 %r, 0
  %s = select i1 %c, i32 7, i32 %r
  ret i32 %s
}

define i32 @clear_select_positive32(i32 %x) #0 {
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  %c = icmp sgt i32 %r, 0
  %s = select i1 %c, i32 7, i32 %r
  ret i32 %s
}

define i32 @index_load32(ptr %p) #0 {
  %x = load i32, ptr %p
  %c = call i32 @llvm.ctlz.i32(i32 %x, i1 true)
  %r = xor i32 %c, 31
  ret i32 %r
}

define i64 @clear_select_eq64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = and i64 %x, %d
  %c = icmp eq i64 %r, 0
  %s = select i1 %c, i64 7, i64 %r
  ret i64 %s
}

define i64 @clear_select_sign64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = and i64 %x, %d
  %c = icmp slt i64 %r, 0
  %s = select i1 %c, i64 7, i64 %r
  ret i64 %s
}

define i64 @clear_select_positive64(i64 %x) #0 {
  %d = add i64 %x, -1
  %r = and i64 %x, %d
  %c = icmp sgt i64 %r, 0
  %s = select i1 %c, i64 7, i64 %r
  ret i64 %s
}

define i64 @index_load64(ptr %p) #0 {
  %x = load i64, ptr %p
  %c = call i64 @llvm.ctlz.i64(i64 %x, i1 true)
  %r = xor i64 %c, 63
  ret i64 %r
}

declare void @clobber()
declare i32 @llvm.ctlz.i32(i32, i1) #3
declare i64 @llvm.ctlz.i64(i64, i1) #3
attributes #0 = { "target-features"="+bmi,+lzcnt,-fast-lzcnt" }
attributes #1 = { "target-features"="-bmi,-lzcnt" }
attributes #2 = { "target-features"="+bmi,+lzcnt,+fast-lzcnt" }
attributes #3 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

