; An interpreter loop in the shape of SQLite's sqlite3VdbeExec: more values
; are carried around the dispatch loop than there are callee-saved registers,
; and the loop calls out, so the header keeps some of them in their slots.
; Most cases pass such a value on unchanged, and the join at the latch keeps
; the stack copy those edges bring: only the cases that compute a new value
; store it, rather than the back edge on every round. The output pointer
; that the opcodes flagged in @props compute before the dispatch join is
; carried the same way.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%op = type { i8, i8, i32, i32 }

@props = internal unnamed_addr constant [8 x i8] c"\00\01\00\01\00\00\01\00", align 1

declare void @release(ptr)
declare i64 @mix(i64, i64)

define i64 @run(ptr %ops, ptr %mem, ptr %log, i32 %start) {
entry:
  br label %head

head:
  %pc = phi i32 [ %start, %entry ], [ %pc.next, %latch ]
  %out = phi ptr [ %mem, %entry ], [ %out.latch, %latch ]
  %acc = phi i64 [ 0, %entry ], [ %acc.latch, %latch ]
  %sum = phi i64 [ 1, %entry ], [ %sum.latch, %latch ]
  %count = phi i32 [ 0, %entry ], [ %count.latch, %latch ]
  %h1 = phi i64 [ 0, %entry ], [ %h1.next, %latch ]
  %h2 = phi i64 [ 0, %entry ], [ %h2.next, %latch ]
  %h3 = phi i64 [ 0, %entry ], [ %h3.next, %latch ]
  %pc.ext = sext i32 %pc to i64
  %instr = getelementptr inbounds %op, ptr %ops, i64 %pc.ext
  %code = load i8, ptr %instr, align 4
  %code.ext = zext i8 %code to i64
  %h1.next = add i64 %h1, %code.ext
  %h2.next = xor i64 %h2, %pc.ext
  %h3.next = add i64 %h3, %h1
  %prop.addr = getelementptr inbounds [8 x i8], ptr @props, i64 0, i64 %code.ext
  %prop = load i8, ptr %prop.addr, align 1
  %writes = icmp ne i8 %prop, 0
  br i1 %writes, label %new.out, label %dispatch

new.out:
  %p2.addr = getelementptr inbounds %op, ptr %instr, i64 0, i32 3
  %p2 = load i32, ptr %p2.addr, align 4
  %p2.ext = sext i32 %p2 to i64
  %fresh = getelementptr inbounds i64, ptr %mem, i64 %p2.ext
  call void @release(ptr %fresh)
  br label %dispatch

dispatch:
  %o = phi ptr [ %out, %head ], [ %fresh, %new.out ]
  %p1.addr = getelementptr inbounds %op, ptr %instr, i64 0, i32 2
  %p1 = load i32, ptr %p1.addr, align 4
  switch i8 %code, label %latch [
    i8 0, label %op.halt
    i8 1, label %op.integer
    i8 2, label %op.add
    i8 3, label %op.mix
    i8 4, label %op.log
    i8 5, label %op.count
    i8 6, label %op.copy
    i8 7, label %op.jump
  ]

op.integer:
  %v = sext i32 %p1 to i64
  store i64 %v, ptr %o, align 8
  br label %latch

op.add:
  %old = load i64, ptr %o, align 8
  %p1.add = sext i32 %p1 to i64
  %new = add i64 %old, %p1.add
  store i64 %new, ptr %o, align 8
  %acc.add = add i64 %acc, %new
  br label %latch

op.mix:
  %in = load i64, ptr %o, align 8
  %mixed = call i64 @mix(i64 %in, i64 %sum)
  store i64 %mixed, ptr %o, align 8
  br label %latch

op.log:
  %cur = load i64, ptr %o, align 8
  %slot = getelementptr inbounds i64, ptr %log, i64 %acc
  store i64 %cur, ptr %slot, align 8
  %acc.log = add i64 %acc, 1
  %mixed.log = call i64 @mix(i64 %sum, i64 %cur)
  br label %latch

op.count:
  %count.inc = add i32 %count, 1
  %sum.count = add i64 %sum, %acc
  br label %latch

op.copy:
  %src = load i64, ptr %mem, align 8
  store i64 %src, ptr %o, align 8
  %sum.copy = xor i64 %sum, %src
  br label %latch

op.jump:
  %target = add i32 %p1, -1
  br label %latch

latch:
  %out.latch = phi ptr [ %o, %dispatch ], [ %o, %op.integer ], [ %o, %op.add ], [ %o, %op.mix ], [ %o, %op.log ], [ %o, %op.count ], [ %o, %op.copy ], [ %o, %op.jump ]
  %acc.latch = phi i64 [ %acc, %dispatch ], [ %acc, %op.integer ], [ %acc.add, %op.add ], [ %acc, %op.mix ], [ %acc.log, %op.log ], [ %acc, %op.count ], [ %acc, %op.copy ], [ %acc, %op.jump ]
  %sum.latch = phi i64 [ %sum, %dispatch ], [ %sum, %op.integer ], [ %sum, %op.add ], [ %sum, %op.mix ], [ %mixed.log, %op.log ], [ %sum.count, %op.count ], [ %sum.copy, %op.copy ], [ %sum, %op.jump ]
  %count.latch = phi i32 [ %count, %dispatch ], [ %count, %op.integer ], [ %count, %op.add ], [ %count, %op.mix ], [ %count, %op.log ], [ %count.inc, %op.count ], [ %count, %op.copy ], [ %count, %op.jump ]
  %pc.base = phi i32 [ %pc, %dispatch ], [ %pc, %op.integer ], [ %pc, %op.add ], [ %pc, %op.mix ], [ %pc, %op.log ], [ %pc, %op.count ], [ %pc, %op.copy ], [ %target, %op.jump ]
  %pc.next = add i32 %pc.base, 1
  br label %head

op.halt:
  %r1 = add i64 %acc, %sum
  %r2 = zext i32 %count to i64
  %r3 = add i64 %r1, %r2
  %r4 = load i64, ptr %o, align 8
  %r5 = add i64 %r3, %r4
  %r6 = mul i64 %h1.next, %h2.next
  %r7 = add i64 %r5, %r6
  %r8 = xor i64 %r7, %h3.next
  ret i64 %r8
}
