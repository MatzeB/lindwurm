; Loads folded into BLSR, BLSI, BLSMSK, TZCNT, LZCNT and POPCNT, as llc
; folds them, and the loads that must stay apart. bit_idiom_loads_asm.mi
; holds the assembly, bit_idiom_loads_check.ll checks the results.
target triple = "x86_64-unknown-linux-gnu"

define i32 @blsr_load32(ptr %p) #0 {
  %x = load i32, ptr %p
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  ret i32 %r
}

define i64 @blsr_load64(ptr %p) #0 {
  %x = load i64, ptr %p
  %d = add i64 %x, -1
  %r = and i64 %d, %x
  ret i64 %r
}

define i32 @blsi_load32(ptr %p) #0 {
  %x = load i32, ptr %p
  %n = sub i32 0, %x
  %r = and i32 %x, %n
  ret i32 %r
}

define i64 @blsi_load64(ptr %p) #0 {
  %x = load i64, ptr %p
  %n = sub i64 0, %x
  %r = and i64 %n, %x
  ret i64 %r
}

define i32 @blsmsk_load32(ptr %p) #0 {
  %x = load i32, ptr %p
  %d = add i32 %x, -1
  %r = xor i32 %x, %d
  ret i32 %r
}

define i64 @blsmsk_load64(ptr %p) #0 {
  %x = load i64, ptr %p
  %d = sub i64 %x, 1
  %r = xor i64 %d, %x
  ret i64 %r
}

define i32 @tzcnt_load32(ptr %p) #0 {
  %x = load i32, ptr %p
  %r = call i32 @llvm.cttz.i32(i32 %x, i1 false)
  ret i32 %r
}

define i64 @tzcnt_load64(ptr %p) #0 {
  %x = load i64, ptr %p
  %r = call i64 @llvm.cttz.i64(i64 %x, i1 false)
  ret i64 %r
}

define i32 @lzcnt_load32(ptr %p) #1 {
  %x = load i32, ptr %p
  %r = call i32 @llvm.ctlz.i32(i32 %x, i1 false)
  ret i32 %r
}

define i64 @popcnt_load64(ptr %p) #2 {
  %x = load i64, ptr %p
  %r = call i64 @llvm.ctpop.i64(i64 %x)
  ret i64 %r
}

; The store comes after the load: the folded instruction still reads the
; value from before it.
define i32 @blsr_store_between(ptr %p) #0 {
  %x = load i32, ptr %p
  store i32 0, ptr %p
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  ret i32 %r
}

define i32 @tzcnt_store_between(ptr %p) #0 {
  %x = load i32, ptr %p
  store i32 0, ptr %p
  %r = call i32 @llvm.cttz.i32(i32 %x, i1 false)
  ret i32 %r
}

; The loaded value has another user: it stays in a register.
define i32 @blsi_shared_load(ptr %p, ptr %out) #0 {
  %x = load i32, ptr %p
  store i32 %x, ptr %out
  %n = sub i32 0, %x
  %r = and i32 %x, %n
  ret i32 %r
}

; A volatile load keeps its own instruction.
define i32 @blsmsk_volatile(ptr %p) #0 {
  %x = load volatile i32, ptr %p
  %d = add i32 %x, -1
  %r = xor i32 %x, %d
  ret i32 %r
}

; The load is in another block.
define i32 @blsr_other_block(ptr %p, i1 %c) #0 {
entry:
  %x = load i32, ptr %p
  br i1 %c, label %then, label %else
then:
  %d = add i32 %x, -1
  %r = and i32 %x, %d
  ret i32 %r
else:
  ret i32 0
}

; A narrower load is extended, not read at full width.
define i32 @tzcnt_narrow_load(ptr %p) #0 {
  %b = load i16, ptr %p
  %x = zext i16 %b to i32
  %r = call i32 @llvm.cttz.i32(i32 %x, i1 false)
  ret i32 %r
}

declare i32 @llvm.cttz.i32(i32, i1)
declare i64 @llvm.cttz.i64(i64, i1)
declare i32 @llvm.ctlz.i32(i32, i1)
declare i64 @llvm.ctpop.i64(i64)

attributes #0 = { "target-features"="+bmi" }
attributes #1 = { "target-features"="+lzcnt" }
attributes #2 = { "target-features"="+popcnt" }
