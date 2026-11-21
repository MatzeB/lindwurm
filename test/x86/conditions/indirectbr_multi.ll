; Computed gotos with several indirectbr per target: every handler of the
; interpreter jumps to the next one itself, as optimizers other than clang's
; front end leave them, and the indirectbrs list different targets.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Opcodes: 0 halt, 1 add IMM, 2 mul IMM, 3 neg, 4 repeat (run the program
; again from the start while the count lasts). `neg` never follows itself
; and `repeat` never follows the dispatch after a repeat, so those
; indirectbrs leave them out; the handlers' phis then have no input from
; them. `halt` is also entered by a direct branch.
@table = internal constant [5 x ptr] [ptr blockaddress(@run, %halt), ptr blockaddress(@run, %add), ptr blockaddress(@run, %mul), ptr blockaddress(@run, %neg), ptr blockaddress(@run, %repeat)]

define i64 @run(ptr %code, i64 %start, i64 %count) {
entry:
  %empty = icmp eq i64 %count, 0
  br i1 %empty, label %halt, label %go

go:
  %go.op = load i32, ptr %code
  %go.pc = getelementptr inbounds i32, ptr %code, i64 1
  %go.index = sext i32 %go.op to i64
  %go.slot = getelementptr inbounds [5 x ptr], ptr @table, i64 0, i64 %go.index
  %go.target = load ptr, ptr %go.slot
  indirectbr ptr %go.target, [label %halt, label %add, label %mul, label %neg, label %repeat]

add:
  %add.acc = phi i64 [ %start, %go ], [ %add.r, %add ], [ %mul.r, %mul ], [ %neg.r, %neg ], [ %add.acc.restart, %restart ], [ %rep.acc, %cont ]
  %add.pc = phi ptr [ %go.pc, %go ], [ %add.next, %add ], [ %mul.next, %mul ], [ %neg.next, %neg ], [ %restart.pc, %restart ], [ %cont.next, %cont ]
  %add.n = phi i64 [ %count, %go ], [ %add.n, %add ], [ %mul.n, %mul ], [ %neg.n, %neg ], [ %rep.n.left, %restart ], [ %rep.n.left, %cont ]
  %add.imm = load i32, ptr %add.pc
  %add.wide = sext i32 %add.imm to i64
  %add.r = add i64 %add.acc, %add.wide
  %add.oppc = getelementptr inbounds i32, ptr %add.pc, i64 1
  %add.op = load i32, ptr %add.oppc
  %add.next = getelementptr inbounds i32, ptr %add.pc, i64 2
  %add.index = sext i32 %add.op to i64
  %add.slot = getelementptr inbounds [5 x ptr], ptr @table, i64 0, i64 %add.index
  %add.target = load ptr, ptr %add.slot
  indirectbr ptr %add.target, [label %halt, label %add, label %mul, label %neg, label %repeat]

mul:
  %mul.acc = phi i64 [ %start, %go ], [ %add.r, %add ], [ %mul.r, %mul ], [ %neg.r, %neg ], [ %add.acc.restart, %restart ], [ %rep.acc, %cont ]
  %mul.pc = phi ptr [ %go.pc, %go ], [ %add.next, %add ], [ %mul.next, %mul ], [ %neg.next, %neg ], [ %restart.pc, %restart ], [ %cont.next, %cont ]
  %mul.n = phi i64 [ %count, %go ], [ %add.n, %add ], [ %mul.n, %mul ], [ %neg.n, %neg ], [ %rep.n.left, %restart ], [ %rep.n.left, %cont ]
  %mul.imm = load i32, ptr %mul.pc
  %mul.wide = sext i32 %mul.imm to i64
  %mul.r = mul i64 %mul.acc, %mul.wide
  %mul.oppc = getelementptr inbounds i32, ptr %mul.pc, i64 1
  %mul.op = load i32, ptr %mul.oppc
  %mul.next = getelementptr inbounds i32, ptr %mul.pc, i64 2
  %mul.index = sext i32 %mul.op to i64
  %mul.slot = getelementptr inbounds [5 x ptr], ptr @table, i64 0, i64 %mul.index
  %mul.target = load ptr, ptr %mul.slot
  indirectbr ptr %mul.target, [label %halt, label %add, label %mul, label %neg, label %repeat]

; Entered by every dispatch but its own.
neg:
  %neg.acc = phi i64 [ %start, %go ], [ %add.r, %add ], [ %mul.r, %mul ], [ %add.acc.restart, %restart ], [ %rep.acc, %cont ]
  %neg.pc = phi ptr [ %go.pc, %go ], [ %add.next, %add ], [ %mul.next, %mul ], [ %restart.pc, %restart ], [ %cont.next, %cont ]
  %neg.n = phi i64 [ %count, %go ], [ %add.n, %add ], [ %mul.n, %mul ], [ %rep.n.left, %restart ], [ %rep.n.left, %cont ]
  %neg.r = sub i64 0, %neg.acc
  %neg.op = load i32, ptr %neg.pc
  %neg.next = getelementptr inbounds i32, ptr %neg.pc, i64 1
  %neg.index = sext i32 %neg.op to i64
  %neg.slot = getelementptr inbounds [5 x ptr], ptr @table, i64 0, i64 %neg.index
  %neg.target = load ptr, ptr %neg.slot
  indirectbr ptr %neg.target, [label %halt, label %add, label %mul, label %repeat]

repeat:
  %rep.acc = phi i64 [ %start, %go ], [ %add.r, %add ], [ %mul.r, %mul ], [ %neg.r, %neg ], [ %add.acc.restart, %restart ]
  %rep.pc = phi ptr [ %go.pc, %go ], [ %add.next, %add ], [ %mul.next, %mul ], [ %neg.next, %neg ], [ %restart.pc, %restart ]
  %rep.n = phi i64 [ %count, %go ], [ %add.n, %add ], [ %mul.n, %mul ], [ %neg.n, %neg ], [ %rep.n.left, %restart ]
  %rep.n.left = sub i64 %rep.n, 1
  %again = icmp ne i64 %rep.n.left, 0
  br i1 %again, label %restart, label %cont

; Two more dispatches, from the start of the program and from after the
; repeat; the second never enters `repeat`.
restart:
  %add.acc.restart = add i64 %rep.acc, 0
  %restart.op = load i32, ptr %code
  %restart.pc = getelementptr inbounds i32, ptr %code, i64 1
  %restart.index = sext i32 %restart.op to i64
  %restart.slot = getelementptr inbounds [5 x ptr], ptr @table, i64 0, i64 %restart.index
  %restart.target = load ptr, ptr %restart.slot
  indirectbr ptr %restart.target, [label %halt, label %add, label %mul, label %neg, label %repeat]

cont:
  %cont.op = load i32, ptr %rep.pc
  %cont.next = getelementptr inbounds i32, ptr %rep.pc, i64 1
  %cont.index = sext i32 %cont.op to i64
  %cont.slot = getelementptr inbounds [5 x ptr], ptr @table, i64 0, i64 %cont.index
  %cont.target = load ptr, ptr %cont.slot
  indirectbr ptr %cont.target, [label %halt, label %add, label %mul, label %neg]

halt:
  %result = phi i64 [ %start, %entry ], [ %start, %go ], [ %add.r, %add ], [ %mul.r, %mul ], [ %neg.r, %neg ], [ %add.acc.restart, %restart ], [ %rep.acc, %cont ]
  ret i64 %result
}

; indirectbrs that share targets only through others: those of %entry and
; %left share %both, those of %left and %right share %far, those of %right
; and %pick share %out. They become one dispatch; the indirectbr of %far,
; whose targets no other one enters, stays where it is.
define i32 @groups(i32 %k, i32 %x) {
entry:
  %first = icmp eq i32 %k, 0
  %entry.target = select i1 %first, ptr blockaddress(@groups, %left), ptr blockaddress(@groups, %both)
  indirectbr ptr %entry.target, [label %left, label %both]

left:
  %left.x = add i32 %x, 100
  %second = icmp eq i32 %k, 1
  %left.target = select i1 %second, ptr blockaddress(@groups, %both), ptr blockaddress(@groups, %far)
  indirectbr ptr %left.target, [label %both, label %far]

both:
  %both.v = phi i32 [ %x, %entry ], [ %left.x, %left ]
  %both.r = mul i32 %both.v, 3
  %third = icmp eq i32 %k, 2
  %both.target = select i1 %third, ptr blockaddress(@groups, %right), ptr blockaddress(@groups, %out)
  br label %pick

pick:
  indirectbr ptr %both.target, [label %right, label %out]

right:
  %right.r = add i32 %both.r, 7
  %right.target = select i1 %third, ptr blockaddress(@groups, %far), ptr blockaddress(@groups, %out)
  indirectbr ptr %right.target, [label %far, label %out]

far:
  %far.v = phi i32 [ %left.x, %left ], [ %right.r, %right ]
  %far.r = xor i32 %far.v, 85
  %fourth = icmp ult i32 %far.r, 200
  %far.target = select i1 %fourth, ptr blockaddress(@groups, %small), ptr blockaddress(@groups, %large)
  indirectbr ptr %far.target, [label %small, label %large]

small:
  ret i32 %far.r

large:
  %large.r = sub i32 0, %far.r
  ret i32 %large.r

out:
  %out.v = phi i32 [ %both.r, %pick ], [ %right.r, %right ]
  ret i32 %out.v
}

; Each source reads its target and then overwrites it, so the target read
; must stay before the store: the jump goes where the slot pointed first.
@slot = internal global ptr blockaddress(@overwrite, %old)

define i32 @overwrite(i1 %which) {
entry:
  br i1 %which, label %first, label %second

first:
  %first.target = load ptr, ptr @slot
  store ptr blockaddress(@overwrite, %new), ptr @slot
  indirectbr ptr %first.target, [label %old, label %new]

second:
  %second.target = load ptr, ptr @slot
  store ptr blockaddress(@overwrite, %new), ptr @slot
  indirectbr ptr %second.target, [label %new, label %old]

old:
  %old.r = phi i32 [ 1, %first ], [ 2, %second ]
  ret i32 %old.r

new:
  %new.r = phi i32 [ 10, %first ], [ 20, %second ]
  ret i32 %new.r
}
