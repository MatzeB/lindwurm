; Byte-exact oracle using scalar stores and loads, including unaligned output.
; The inputs cover sign bits, NaN-looking integer bits, zero and mixed fields.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@actual = internal global [18 x i8] zeroinitializer
@expected = internal global [18 x i8] zeroinitializer
@label = private constant [25 x i8] c"integer field reassembly\00"
declare i32 @puts(ptr)
declare void @floating32(float, ptr)
declare void @floating64(double, ptr)
declare void @bytes64(i64, i64, ptr)
declare void @bytes32(i64, i64, ptr)
declare void @words64(i64, i64, ptr)
declare void @words32(i64, i64, ptr)
declare void @dwords64(i64, i64, ptr)
declare void @signed_bytes64(i64, i64, ptr)
declare void @scrambled64(i64, i64, ptr)
declare void @reverse64(i64, i64, ptr)
declare void @shifted64(i64, i64, ptr)
declare void @mixed64(i64, i64, ptr)
declare void @partial64(i64, i64, ptr)
declare void @duplicate64(i64, i64, ptr)
declare void @shared64(i64, i64, ptr)
declare void @encoded(i64, i64, ptr)

define internal void @check(i1 %ok) {
entry:
  br i1 %ok, label %done, label %bad
bad:
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  %unused = call i32 @puts(ptr @label)
  br label %done
done:
  ret void
}

define internal void @reset() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = getelementptr i8, ptr @actual, i64 %i
  %b = getelementptr i8, ptr @expected, i64 %i
  store i8 -91, ptr %a
  store i8 -91, ptr %b
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 18
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @compare() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = getelementptr i8, ptr @actual, i64 %i
  %b = getelementptr i8, ptr @expected, i64 %i
  %av = load i8, ptr %a
  %bv = load i8, ptr %b
  %eq = icmp eq i8 %av, %bv
  call void @check(i1 %eq)
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 18
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Ordinary cases use one scalar store. Special field orders read the bytes
; of that store, keeping the oracle independent of the insertion pattern.
define internal void @reference(i64 %x, i64 %other, i64 %bytes, i32 %mode) {
entry:
  %bits = alloca i64, align 8
  %alt = alloca i64, align 8
  store i64 %x, ptr %bits
  store i64 %other, ptr %alt
  %out = getelementptr i8, ptr @expected, i64 1
  %isencoded = icmp eq i32 %mode, 5
  br i1 %isencoded, label %encode, label %start
encode:
  %small = trunc i64 %x to i32
  %float = sitofp i32 %small to double
  store double %float, ptr %bits
  br label %start
start:
  br label %loop
loop:
  %i = phi i64 [0, %start], [%next, %nextblock]
  %backward = sub i64 7, %i
  %reverse = icmp eq i32 %mode, 1
  %index = select i1 %reverse, i64 %backward, i64 %i
  %p = getelementptr i8, ptr %bits, i64 %index
  %ordinary = load i8, ptr %p
  %wrong = icmp eq i32 %mode, 2
  %third = icmp eq i64 %i, 3
  %correctshift = and i1 %wrong, %third
  br i1 %correctshift, label %shifted, label %mix
shifted:
  %slice = lshr i64 %x, 25
  %shiftbyte = trunc i64 %slice to i8
  br label %emit
mix:
  %ismixed = icmp eq i32 %mode, 3
  %last = icmp eq i64 %i, 7
  %mixlast = and i1 %ismixed, %last
  %ap = getelementptr i8, ptr %alt, i64 %i
  %altbyte = load i8, ptr %ap
  %mixed = select i1 %mixlast, i8 %altbyte, i8 %ordinary
  %partial = icmp eq i32 %mode, 4
  %hole = and i1 %partial, %last
  %byte = select i1 %hole, i8 0, i8 %mixed
  br label %emit
emit:
  %result = phi i8 [%shiftbyte, %shifted], [%byte, %mix]
  br i1 %isencoded, label %encoded, label %raw
encoded:
  %low = and i8 %result, 15
  %ascii = or i8 %low, 48
  %twice = shl i64 %i, 1
  %ep = getelementptr i8, ptr %out, i64 %twice
  %ep1 = getelementptr i8, ptr %ep, i64 1
  store i8 %ascii, ptr %ep
  store i8 %ascii, ptr %ep1
  br label %nextblock
raw:
  %rp = getelementptr i8, ptr %out, i64 %i
  store i8 %result, ptr %rp
  br label %nextblock
nextblock:
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %bytes
  br i1 %more, label %loop, label %done
done:
  %shared = icmp eq i32 %mode, 6
  br i1 %shared, label %sharedcase, label %exit
sharedcase:
  %low8 = and i64 %x, 255
  %sp = getelementptr i8, ptr %out, i64 8
  store i64 %low8, ptr %sp, align 1
  br label %exit
exit:
  ret void
}

define i32 @main() {
entry:
  %out = getelementptr i8, ptr @actual, i64 1
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %seed = phi i64 [0, %entry], [%s2, %loop]
  %s1 = mul i64 %seed, 6364136223846793005
  %s2 = add i64 %s1, 1442695040888963407
  %empty = icmp eq i64 %i, 0
  %ones = icmp eq i64 %i, 1
  %minimum = icmp eq i64 %i, 2
  %maximum = icmp eq i64 %i, 3
  %v0 = select i1 %empty, i64 0, i64 %s2
  %v1 = select i1 %ones, i64 -1, i64 %v0
  %v2 = select i1 %minimum, i64 -9223372036854775808, i64 %v1
  %x = select i1 %maximum, i64 9223372036854775807, i64 %v2
  %other = xor i64 %x, -8613303245920329199
  call void @reset()
  call void @bytes64(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 0)
  call void @compare()
  call void @reset()
  call void @bytes32(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 4, i32 0)
  call void @compare()
  call void @reset()
  call void @words64(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 0)
  call void @compare()
  call void @reset()
  call void @words32(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 4, i32 0)
  call void @compare()
  call void @reset()
  call void @dwords64(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 0)
  call void @compare()
  call void @reset()
  call void @signed_bytes64(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 0)
  call void @compare()
  call void @reset()
  call void @scrambled64(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 0)
  call void @compare()
  call void @reset()
  call void @reverse64(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 1)
  call void @compare()
  call void @reset()
  call void @shifted64(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 2)
  call void @compare()
  call void @reset()
  call void @mixed64(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 3)
  call void @compare()
  call void @reset()
  call void @partial64(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 4)
  call void @compare()
  call void @reset()
  call void @duplicate64(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 4)
  call void @compare()
  call void @reset()
  call void @shared64(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 6)
  call void @compare()
  call void @reset()
  call void @encoded(i64 %x, i64 %other, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 5)
  call void @compare()
  %low32 = trunc i64 %x to i32
  %f32 = bitcast i32 %low32 to float
  %f64 = bitcast i64 %x to double
  call void @reset()
  call void @floating32(float %f32, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 4, i32 0)
  call void @compare()
  call void @reset()
  call void @floating64(double %f64, ptr %out)
  call void @reference(i64 %x, i64 %other, i64 8, i32 0)
  call void @compare()
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 260
  br i1 %more, label %loop, label %done
done:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
