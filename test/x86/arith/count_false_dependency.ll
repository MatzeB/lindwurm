; A 32-bit lzcnt on x86-64-v3, whose tuning breaks its false dependency on
; the destination (TuningLZCNTFalseDeps): the zeroing xorl that LLVM's
; breakPartialRegDependency() writes, which failed an assertion for a
; GR32 destination. Found in zstd's Huffman and entropy code.
; count_false_dependency_asm.mi holds the assembly.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i32 @count_bits(ptr %p, i64 %n) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %add, %loop ]
  %address = getelementptr inbounds i32, ptr %p, i64 %i
  %x = load i32, ptr %address
  %leading = call i32 @llvm.ctlz.i32(i32 %x, i1 false)
  %bits = call i32 @llvm.ctpop.i32(i32 %x)
  %both = xor i32 %leading, %bits
  %add = add i32 %sum, %both
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i32 %add
}

declare i32 @llvm.ctlz.i32(i32, i1)
declare i32 @llvm.ctpop.i32(i32)

attributes #0 = { "target-cpu"="x86-64-v3" }
