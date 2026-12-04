; Reads of static stack objects sink below a rejecting guard as reads of
; globals do (isel/guarded_loads.py). libstdc++'s std::string capacity()
; reads the 8-byte union word of the small-string buffer before the
; `data == local_buf` test; read there, it overlaps the byte stores of the
; previous iteration, and every iteration waits for a failed store forward.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @grow(ptr)

; `s = (char)i` in a loop: the capacity word is read only on the heap side.
define void @assignment_fill(i64 %n) {
entry:
  %s = alloca [32 x i8], align 8
  %len = getelementptr inbounds i8, ptr %s, i64 8
  %buf = getelementptr inbounds i8, ptr %s, i64 16
  store ptr %buf, ptr %s, align 8
  store i64 0, ptr %len, align 8
  store i8 0, ptr %buf, align 8
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %exit, label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %fast ]
  %p = load ptr, ptr %s, align 8
  %local = icmp eq ptr %p, %buf
  %heapcap = load i64, ptr %buf, align 8
  br i1 %local, label %fast, label %heap

heap:
  %fits = icmp ne i64 %heapcap, 0
  br i1 %fits, label %fast, label %slow

slow:
  call void @grow(ptr %s)
  br label %fast

fast:
  %d = load ptr, ptr %s, align 8
  %c = trunc i64 %i to i8
  store i8 %c, ptr %d, align 1
  store i64 1, ptr %len, align 8
  %d2 = load ptr, ptr %s, align 8
  %end = getelementptr inbounds i8, ptr %d2, i64 1
  store i8 0, ptr %end, align 1
  call void asm sideeffect "", "r,~{memory}"(ptr %s)
  %i.next = add nuw i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; The word, which the call may change, is read only where %use holds: it
; sinks there.
define i64 @stack_sunk(i64 %v, i1 %use) {
entry:
  %s = alloca i64, align 8
  store i64 %v, ptr %s, align 8
  call void @grow(ptr %s)
  %w = load i64, ptr %s, align 8
  br i1 %use, label %yes, label %no
yes:
  ret i64 %w
no:
  ret i64 0
}

; A byte store into the word follows the read in its block: the read stays,
; and returns the word from before the store.
define i64 @stack_store_after(i64 %v, i8 %c, i1 %use) {
entry:
  %s = alloca i64, align 8
  store i64 %v, ptr %s, align 8
  call void @grow(ptr %s)
  %w = load i64, ptr %s, align 8
  store i8 %c, ptr %s, align 8
  br i1 %use, label %yes, label %no
yes:
  ret i64 %w
no:
  %x = load i64, ptr %s, align 8
  ret i64 %x
}
