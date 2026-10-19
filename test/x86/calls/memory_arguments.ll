; Structs passed in memory (byval) and returned through a pointer (sret),
; for SysV x86-64: the caller copies a byval struct into its outgoing
; argument area, where the callee finds it, and the pointer takes no
; register; a function defined with an sret argument returns that pointer
; in RAX. The callers call functions of memory_arguments_check.ll.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%Big = type { i64, i64, i64 }
%S12 = type { i32, i32, i32 }
%Odd = type { i8, i16, i8, i8 }
%A16 = type { i64, i64 }
%Huge = type { [40 x i64] }
%Packed = type <{ [17 x i64], i16, i8 }>

declare i64 @check_big(i64, ptr byval(%Big) align 8)
declare i64 @check_after_registers(i64, i64, i64, i64, i64, i64, ptr byval(%S12) align 4, i64)
declare i64 @check_huge(ptr byval(%Huge) align 8, double)
declare void @check_make(ptr sret(%Big) align 8, i64)
declare i64 @check_packed(ptr byval(%Packed), i64)

; a + the three members.
define i64 @sum_big(i64 %a, ptr byval(%Big) align 8 %b) {
  %m0 = load i64, ptr %b
  %p1 = getelementptr inbounds i8, ptr %b, i64 8
  %m1 = load i64, ptr %p1
  %p2 = getelementptr inbounds i8, ptr %b, i64 16
  %m2 = load i64, ptr %p2
  %s0 = add i64 %a, %m0
  %s1 = add i64 %s0, %m1
  %s2 = add i64 %s1, %m2
  ret i64 %s2
}

; The callee owns its copy: changing it leaves the caller's struct alone.
define i64 @clobber_big(ptr byval(%Big) align 8 %b) {
  %m0 = load i64, ptr %b
  store i64 0, ptr %b
  ret i64 %m0
}

; The six integer registers are taken; the struct and the i64 after it go on
; the stack. Returns the three members times 1, 10, 100, plus 1000 times x.
define i64 @after_registers(i64 %r1, i64 %r2, i64 %r3, i64 %r4, i64 %r5, i64 %r6, ptr byval(%S12) align 4 %s, i64 %x) {
  %m0 = load i32, ptr %s
  %p1 = getelementptr inbounds i8, ptr %s, i64 4
  %m1 = load i32, ptr %p1
  %p2 = getelementptr inbounds i8, ptr %s, i64 8
  %m2 = load i32, ptr %p2
  %w0 = sext i32 %m0 to i64
  %w1 = sext i32 %m1 to i64
  %w2 = sext i32 %m2 to i64
  %t1 = mul i64 %w1, 10
  %t2 = mul i64 %w2, 100
  %t3 = mul i64 %x, 1000
  %s0 = add i64 %w0, %t1
  %s1 = add i64 %s0, %t2
  %s2 = add i64 %s1, %t3
  ret i64 %s2
}

; A struct of 5 bytes with an odd tail, after a stack argument, and one
; aligned to 16 bytes after it: m0 + 2 m1 + 3 m2 + 4 m3 + 5 a.0 + 6 a.1 + 7 y.
define i64 @odd_and_aligned(i64 %r1, i64 %r2, i64 %r3, i64 %r4, i64 %r5, i64 %r6, i64 %y, ptr byval(%Odd) %o, ptr byval(%A16) align 16 %a) {
  %m0 = load i8, ptr %o
  %p1 = getelementptr inbounds i8, ptr %o, i64 2
  %m1 = load i16, ptr %p1
  %p2 = getelementptr inbounds i8, ptr %o, i64 4
  %m2 = load i8, ptr %p2
  %p3 = getelementptr inbounds i8, ptr %o, i64 5
  %m3 = load i8, ptr %p3
  %a0 = load i64, ptr %a
  %pa1 = getelementptr inbounds i8, ptr %a, i64 8
  %a1 = load i64, ptr %pa1
  %w0 = zext i8 %m0 to i64
  %w1 = zext i16 %m1 to i64
  %w2 = zext i8 %m2 to i64
  %w3 = zext i8 %m3 to i64
  %t1 = mul i64 %w1, 2
  %t2 = mul i64 %w2, 3
  %t3 = mul i64 %w3, 4
  %t4 = mul i64 %a0, 5
  %t5 = mul i64 %a1, 6
  %t6 = mul i64 %y, 7
  %s1 = add i64 %w0, %t1
  %s2 = add i64 %s1, %t2
  %s3 = add i64 %s2, %t3
  %s4 = add i64 %s3, %t4
  %s5 = add i64 %s4, %t5
  %s6 = add i64 %s5, %t6
  ret i64 %s6
}

; The sum of 40 members and d converted, through XMM moves of the copy.
define i64 @sum_huge(ptr byval(%Huge) align 8 %h, double %d) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %add, %loop ]
  %p = getelementptr inbounds i64, ptr %h, i64 %i
  %v = load i64, ptr %p
  %add = add i64 %sum, %v
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 40
  br i1 %done, label %exit, label %loop
exit:
  %di = fptosi double %d to i64
  %r = add i64 %add, %di
  ret i64 %r
}

; Fills the struct with x, x + 1, x + 2.
define void @make_big(ptr sret(%Big) align 8 %out, i64 %x) {
  store i64 %x, ptr %out
  %p1 = getelementptr inbounds i8, ptr %out, i64 8
  %x1 = add i64 %x, 1
  store i64 %x1, ptr %p1
  %p2 = getelementptr inbounds i8, ptr %out, i64 16
  %x2 = add i64 %x, 2
  store i64 %x2, ptr %p2
  ret void
}

; Forwards its own sret pointer: a tail jump, the callee returning the
; pointer in RAX for us.
define void @forward_make(ptr sret(%Big) align 8 %out, i64 %x) {
  tail call void @check_make(ptr sret(%Big) align 8 %out, i64 %x)
  ret void
}

; Callers of the checker's functions, which see what these pass.
define i64 @call_big(ptr %b) {
  %r = call i64 @check_big(i64 7, ptr byval(%Big) align 8 %b)
  ret i64 %r
}

define i64 @call_after_registers(ptr %s) {
  %r = call i64 @check_after_registers(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, ptr byval(%S12) align 4 %s, i64 9)
  ret i64 %r
}

define i64 @call_huge(ptr %h) {
  %r = call i64 @check_huge(ptr byval(%Huge) align 8 %h, double 5.0)
  ret i64 %r
}

; 139 bytes: rep movsq for 17 quadwords, then 2 bytes and 1.
define i64 @call_packed(ptr %p) {
  %r = call i64 @check_packed(ptr byval(%Packed) %p, i64 3)
  ret i64 %r
}

; A struct of the caller's frame, filled by the callee, read after the call.
define i64 @call_make(i64 %x) {
  %s = alloca %Big, align 8
  call void @check_make(ptr sret(%Big) align 8 %s, i64 %x)
  %p2 = getelementptr inbounds i8, ptr %s, i64 16
  %v = load i64, ptr %p2
  ret i64 %v
}
