; A call-bearing computed-goto tail joins the program counter, accumulator
; and data-stack pointer. Handler uses of dispatch definitions need SSA
; repair if the tail is copied into its predecessors.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@dispatch_table = internal constant [5 x ptr] [ptr blockaddress(@dispatch_values, %halt), ptr blockaddress(@dispatch_values, %add), ptr blockaddress(@dispatch_values, %push), ptr blockaddress(@dispatch_values, %pop), ptr blockaddress(@dispatch_values, %dispatch)]
@dispatch_sp = global ptr null

declare void @observe(i64)

define i64 @dispatch_values(ptr %code, ptr %stack, i64 %seed) {
entry:
  br label %dispatch

dispatch:
  %pc = phi ptr [ %code, %entry ], [ %joined.pc, %join ], [ %next, %dispatch ]
  %acc = phi i64 [ %seed, %entry ], [ %joined.acc, %join ], [ 1, %dispatch ]
  %sp = phi ptr [ %stack, %entry ], [ %joined.sp, %join ], [ %sp, %dispatch ]
  call void @observe(i64 %acc)
  %opcode = load i64, ptr %pc
  %next = getelementptr i64, ptr %pc, i64 1
  %slot = getelementptr [5 x ptr], ptr @dispatch_table, i64 0, i64 %opcode
  %target = load ptr, ptr %slot
  indirectbr ptr %target, [label %halt, label %add, label %push, label %pop, label %dispatch]

add:
  %immediate = load i64, ptr %next
  %added = add i64 %acc, %immediate
  %after.add = getelementptr i64, ptr %next, i64 1
  br label %join

push:
  store i64 %acc, ptr %sp
  %pushed.sp = getelementptr i64, ptr %sp, i64 1
  br label %join

pop:
  %popped.sp = getelementptr i64, ptr %sp, i64 -1
  %top = load i64, ptr %popped.sp
  %popped = xor i64 %acc, %top
  br label %join

join:
  %joined.pc = phi ptr [ %after.add, %add ], [ %next, %push ], [ %next, %pop ]
  %joined.acc = phi i64 [ %added, %add ], [ %acc, %push ], [ %popped, %pop ]
  %joined.sp = phi ptr [ %sp, %add ], [ %pushed.sp, %push ], [ %popped.sp, %pop ]
  br label %dispatch

halt:
  store ptr %sp, ptr @dispatch_sp
  ret i64 %acc
}
