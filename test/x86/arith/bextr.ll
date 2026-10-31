; Bit fields (x >> shift) & (2^n - 1) in loop nests without calls as BMI's
; bextr where the CPU has a fast one (fast-bextr), as llc selects them, and
; llvm.x86.bmi.bextr, which only code compiled for BMI calls. bextr_asm.mi
; holds the assembly.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Outside a loop a field stays shr and and: CSE would share the control
; word, which would hold a register across the function.
define i32 @field32(i32 %x) #0 {
  %s = lshr i32 %x, 16
  %r = and i32 %s, 63
  ret i32 %r
}

; Six bits from bit 16 of each word read: control 0x610, the load folded.
define i32 @fields32(ptr %p, i64 %n) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %sum.next, %loop ]
  %slot = getelementptr inbounds i32, ptr %p, i64 %i
  %x = load i32, ptr %slot
  %s = lshr i32 %x, 16
  %f = and i32 %s, 63
  %sum.next = add i32 %sum, %f
  %i.next = add nuw i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %done

done:
  ret i32 %sum.next
}

; Twenty bits from bit 20 of 64-bit words: control 0x1414.
define i64 @fields64(ptr %p, i64 %n) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %sum.next, %loop ]
  %slot = getelementptr inbounds i64, ptr %p, i64 %i
  %x = load i64, ptr %slot
  %s = lshr i64 %x, 20
  %f = and i64 %s, 1048575
  %sum.next = add i64 %sum, %f
  %i.next = add nuw i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %done

done:
  ret i64 %sum.next
}

; An arithmetic shift: the field ends below the sign bit.
define i32 @fields_ashr(ptr %p, i64 %n) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %sum.next, %loop ]
  %slot = getelementptr inbounds i32, ptr %p, i64 %i
  %x = load i32, ptr %slot
  %s = ashr i32 %x, 3
  %f = and i32 %s, 255
  %sum.next = add i32 %sum, %f
  %i.next = add nuw i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %done

done:
  ret i32 %sum.next
}

; A table indexed by the integer part of a 16.16 position: the control
; word is set once, before the loop.
define i32 @walk(ptr %table, i32 %pos, i32 %step, i32 %n) #0 {
entry:
  %any = icmp sgt i32 %n, 0
  br i1 %any, label %loop, label %done

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %p = phi i32 [ %pos, %entry ], [ %p.next, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %sum.next, %loop ]
  %s = lshr i32 %p, 16
  %index = and i32 %s, 63
  %wide = zext nneg i32 %index to i64
  %slot = getelementptr inbounds i8, ptr %table, i64 %wide
  %byte = load i8, ptr %slot
  %value = zext i8 %byte to i32
  %sum.next = add i32 %sum, %value
  %p.next = add i32 %p, %step
  %i.next = add nuw nsw i32 %i, 1
  %more = icmp slt i32 %i.next, %n
  br i1 %more, label %loop, label %done

done:
  %result = phi i32 [ 0, %entry ], [ %sum.next, %loop ]
  ret i32 %result
}

; In a loop too, the second byte stays shr and movzx, which can read the
; high byte.
define i32 @second_byte(ptr %p, i64 %n) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %sum.next, %loop ]
  %slot = getelementptr inbounds i32, ptr %p, i64 %i
  %x = load i32, ptr %slot
  %s = lshr i32 %x, 8
  %f = and i32 %s, 255
  %sum.next = add i32 %sum, %f
  %i.next = add nuw i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %done

done:
  ret i32 %sum.next
}

; The shift has another user: it stays, and so does the and.
define i32 @shared_shift(ptr %p, i64 %n, ptr %out) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %sum.next, %loop ]
  %slot = getelementptr inbounds i32, ptr %p, i64 %i
  %x = load i32, ptr %slot
  %s = lshr i32 %x, 16
  store i32 %s, ptr %out
  %f = and i32 %s, 63
  %sum.next = add i32 %sum, %f
  %i.next = add nuw i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %done

done:
  ret i32 %sum.next
}

; A field that would reach past bit 31 is not one.
define i32 @past_the_top(ptr %p, i64 %n) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %sum.next, %loop ]
  %slot = getelementptr inbounds i32, ptr %p, i64 %i
  %x = load i32, ptr %slot
  %s = ashr i32 %x, 28
  %f = and i32 %s, 255
  %sum.next = add i32 %sum, %f
  %i.next = add nuw i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %done

done:
  ret i32 %sum.next
}

; BMI without a fast bextr: shr and and.
define i32 @slow_bextr(ptr %p, i64 %n) #1 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %sum.next, %loop ]
  %slot = getelementptr inbounds i32, ptr %p, i64 %i
  %x = load i32, ptr %slot
  %s = lshr i32 %x, 16
  %f = and i32 %s, 63
  %sum.next = add i32 %sum, %f
  %i.next = add nuw i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %done

done:
  ret i32 %sum.next
}

; A loop that calls a function keeps shr and and: the control word would
; need a callee-saved register across the call.
define i32 @fields_calling(ptr %p, i64 %n) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %sum.next, %loop ]
  %slot = getelementptr inbounds i32, ptr %p, i64 %i
  %x = load i32, ptr %slot
  %s = lshr i32 %x, 5
  %f = and i32 %s, 63
  call void @visit(i32 %f)
  %sum.next = add i32 %sum, %f
  %i.next = add nuw i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %done

done:
  ret i32 %sum.next
}

; So does an inner loop without calls in an outer loop with one: the
; control word would be set in front of the outer loop.
define i32 @fields_nested(ptr %p, i64 %rows, i64 %n) #0 {
entry:
  br label %outer

outer:
  %r = phi i64 [ 0, %entry ], [ %r.next, %row_done ]
  %total = phi i32 [ 0, %entry ], [ %total.next, %row_done ]
  %row = mul i64 %r, %n
  br label %inner

inner:
  %i = phi i64 [ 0, %outer ], [ %i.next, %inner ]
  %sum = phi i32 [ 0, %outer ], [ %sum.next, %inner ]
  %index = add i64 %row, %i
  %slot = getelementptr inbounds i32, ptr %p, i64 %index
  %x = load i32, ptr %slot
  %s = lshr i32 %x, 5
  %f = and i32 %s, 63
  %sum.next = add i32 %sum, %f
  %i.next = add nuw i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %inner, label %row_done

row_done:
  call void @visit(i32 %sum.next)
  %total.next = add i32 %total, %sum.next
  %r.next = add nuw i64 %r, 1
  %again = icmp ult i64 %r.next, %rows
  br i1 %again, label %outer, label %done

done:
  ret i32 %total.next
}

declare void @visit(i32)

; The intrinsic takes the control word in a register, whatever the CPU.
define i32 @intrinsic32(i32 %x, i32 %control) #1 {
  %r = call i32 @llvm.x86.bmi.bextr.32(i32 %x, i32 %control)
  ret i32 %r
}

define i64 @intrinsic64(i64 %x, i64 %control) #1 {
  %r = call i64 @llvm.x86.bmi.bextr.64(i64 %x, i64 %control)
  ret i64 %r
}

declare i32 @llvm.x86.bmi.bextr.32(i32, i32)
declare i64 @llvm.x86.bmi.bextr.64(i64, i64)

attributes #0 = { "target-features"="+bmi,+fast-bextr" }
attributes #1 = { "target-features"="+bmi" }
