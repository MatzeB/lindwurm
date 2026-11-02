; Handwritten transparent phi cycles: writes on entering paths establish
; extension facts, while a carried raw truncation must retain its clearing move.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i64 @carried_index(ptr %table, ptr %data, i32 %n, i1 %update) {
entry:
  %byte = load i8, ptr %data
  %start = zext i8 %byte to i32
  br label %loop
loop:
  %value = phi i32 [ %start, %entry ], [ %next, %back ]
  %remaining = phi i32 [ %n, %entry ], [ %decrement, %back ]
  %done = icmp eq i32 %remaining, 0
  br i1 %done, label %exit, label %choose
choose:
  br i1 %update, label %replace, label %keep
replace:
  %offset = zext i32 %remaining to i64
  %pointer = getelementptr i8, ptr %data, i64 %offset
  %fresh = load volatile i8, ptr %pointer
  %replacement = zext i8 %fresh to i32
  br label %back
keep:
  br label %back
back:
  %next = phi i32 [ %replacement, %replace ], [ %value, %keep ]
  %decrement = sub i32 %remaining, 1
  br label %loop
exit:
  %wide = zext i32 %value to i64
  %address = getelementptr i8, ptr %table, i64 %wide
  %byte.result = load i8, ptr %address
  %result = zext i8 %byte.result to i64
  ret i64 %result
}

define i64 @carried_dirty(i64 %raw, ptr %data, i32 %n, i1 %update) {
entry:
  %start = trunc i64 %raw to i32
  br label %loop
loop:
  %value = phi i32 [ %start, %entry ], [ %next, %back ]
  %remaining = phi i32 [ %n, %entry ], [ %decrement, %back ]
  %done = icmp eq i32 %remaining, 0
  br i1 %done, label %exit, label %choose
choose:
  br i1 %update, label %replace, label %keep
replace:
  %offset = zext i32 %remaining to i64
  %pointer = getelementptr i8, ptr %data, i64 %offset
  %fresh = load volatile i8, ptr %pointer
  %replacement = zext i8 %fresh to i32
  br label %back
keep:
  br label %back
back:
  %next = phi i32 [ %replacement, %replace ], [ %value, %keep ]
  %decrement = sub i32 %remaining, 1
  br label %loop
exit:
  %result = zext i32 %value to i64
  ret i64 %result
}

define i64 @carried_signed(ptr %data, i32 %n, i1 %update) {
entry:
  %byte = load i8, ptr %data
  %start = sext i8 %byte to i32
  br label %loop
loop:
  %value = phi i32 [ %start, %entry ], [ %next, %back ]
  %remaining = phi i32 [ %n, %entry ], [ %decrement, %back ]
  %done = icmp eq i32 %remaining, 0
  br i1 %done, label %exit, label %choose
choose:
  br i1 %update, label %replace, label %keep
replace:
  %offset = zext i32 %remaining to i64
  %pointer = getelementptr i8, ptr %data, i64 %offset
  %fresh = load volatile i8, ptr %pointer
  %replacement = sext i8 %fresh to i32
  br label %back
keep:
  br label %back
back:
  %next = phi i32 [ %replacement, %replace ], [ %value, %keep ]
  %decrement = sub i32 %remaining, 1
  br label %loop
exit:
  %result = sext i32 %value to i64
  ret i64 %result
}
