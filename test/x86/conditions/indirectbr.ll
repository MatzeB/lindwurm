; Computed gotos: indirectbr to the blockaddress constants of a table, of
; code and of other functions' code.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; An interpreter in the style of evalloop: the first opcode dispatches
; through a switch, the others through the table. Every handler has both
; as predecessors, so the edges of the indirectbr are critical and carry
; the accumulator and the program counter.
@dispatch = internal constant [4 x ptr] [ptr blockaddress(@interpret, %halt), ptr blockaddress(@interpret, %add), ptr blockaddress(@interpret, %double), ptr blockaddress(@interpret, %negate)]

define i64 @interpret(ptr %code) {
entry:
  %first = load i32, ptr %code
  %rest = getelementptr inbounds i32, ptr %code, i64 1
  switch i32 %first, label %halt [
    i32 1, label %add
    i32 2, label %double
    i32 3, label %negate
  ]

add:
  %add.acc = phi i64 [ 0, %entry ], [ %acc, %next ]
  %add.pc = phi ptr [ %rest, %entry ], [ %pc.next, %next ]
  %added = add i64 %add.acc, 3
  br label %next

double:
  %double.acc = phi i64 [ 0, %entry ], [ %acc, %next ]
  %double.pc = phi ptr [ %rest, %entry ], [ %pc.next, %next ]
  %doubled = shl i64 %double.acc, 1
  br label %next

negate:
  %negate.acc = phi i64 [ 0, %entry ], [ %acc, %next ]
  %negate.pc = phi ptr [ %rest, %entry ], [ %pc.next, %next ]
  %negated = sub i64 0, %negate.acc
  br label %next

next:
  %acc = phi i64 [ %added, %add ], [ %doubled, %double ], [ %negated, %negate ]
  %pc = phi ptr [ %add.pc, %add ], [ %double.pc, %double ], [ %negate.pc, %negate ]
  %opcode = load i32, ptr %pc
  %pc.next = getelementptr inbounds i32, ptr %pc, i64 1
  %index = sext i32 %opcode to i64
  %slot = getelementptr inbounds [4 x ptr], ptr @dispatch, i64 0, i64 %index
  %target = load ptr, ptr %slot
  indirectbr ptr %target, [label %halt, label %add, label %double, label %negate]

halt:
  %result = phi i64 [ 0, %entry ], [ %acc, %next ]
  ret i64 %result
}

; Addresses in code, chosen by a select; the indirectbr lists a block twice.
define i32 @pick(i1 %which, i32 %x) {
entry:
  %target = select i1 %which, ptr blockaddress(@pick, %one), ptr blockaddress(@pick, %two)
  indirectbr ptr %target, [label %one, label %two, label %one]

one:
  %plus = add i32 %x, 1
  ret i32 %plus

two:
  %times = mul i32 %x, 2
  ret i32 %times
}

; Offsets between the labels, in data, added to one of them in code, as
; GCC's pr70460 has it.
@offsets = internal constant [2 x i32] [
  i32 0,
  i32 trunc (i64 sub (i64 ptrtoint (ptr blockaddress(@relative, %far) to i64), i64 ptrtoint (ptr blockaddress(@relative, %near) to i64)) to i32)
]

define i32 @relative(i64 %i) {
entry:
  %slot = getelementptr inbounds [2 x i32], ptr @offsets, i64 0, i64 %i
  %offset = load i32, ptr %slot
  %wide = sext i32 %offset to i64
  %target = getelementptr inbounds i8, ptr blockaddress(@relative, %near), i64 %wide
  indirectbr ptr %target, [label %near, label %far]

near:
  ret i32 10

far:
  ret i32 20
}

; The address of a block no indirectbr lands in: code generation merges the
; block away, its label stays defined for the data that refers to it.
@merged.address = global ptr blockaddress(@merged, %later)

define i32 @merged(i32 %x) {
entry:
  br label %later

later:
  %y = add i32 %x, 7
  ret i32 %y
}

; A blockaddress of this function that its callers pass in.
define i32 @jump(ptr %target) {
entry:
  indirectbr ptr %target, [label %first, label %second]

first:
  ret i32 100

second:
  ret i32 200
}

define i32 @jump_second() {
  %result = call i32 @jump(ptr blockaddress(@jump, %second))
  ret i32 %result
}

define ptr @jump_first_address() {
  ret ptr blockaddress(@jump, %first)
}
