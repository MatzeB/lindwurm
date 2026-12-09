; callbr (asm goto) as INLINEASM_BR: label operands, outputs on every edge,
; indirect targets with other predecessors, several labels, loops.
target triple = "x86_64-unknown-linux-gnu"

; HHVM's form (thrift Protocol.h): a bool range check that jumps away.
define i32 @validate_bool(i8 %v) {
entry:
  callbr void asm sideeffect "cmpb $$1, ${0:b}\0Aja ${1:l}", "r,!i,~{cc},~{dirflag},~{fpsr},~{flags}"(i8 %v)
          to label %ok [label %invalid]
ok:
  ret i32 0
invalid:
  ret i32 1
}

; The output exists on both edges.
define i32 @output_both(i32 %x) {
entry:
  %r = callbr i32 asm "movl $1, $0\0Atestl $0, $0\0Ajz ${2:l}", "=r,r,!i,~{cc}"(i32 %x)
          to label %ok [label %zero]
ok:
  %a = add i32 %r, 1
  ret i32 %a
zero:
  %b = add i32 %r, 100
  ret i32 %b
}

; Paths from both destinations meet: the join takes the output from each.
; %k lives across the template, which clobbers most registers.
define i32 @join(i32 %x, i32 %y) {
entry:
  %k = mul i32 %y, 3
  %r = callbr i32 asm "leal 1($1), $0\0Acmpl $$5, $0\0Ajb ${2:l}", "=r,r,!i,~{cc},~{rax},~{rcx},~{rdx},~{rsi},~{rdi},~{r8},~{r9},~{r10},~{r11}"(i32 %x)
          to label %big [label %small]
big:
  %b = shl i32 %r, 1
  br label %done
small:
  %s = sub i32 %r, 1
  br label %done
done:
  %p = phi i32 [ %b, %big ], [ %s, %small ]
  %q = add i32 %p, %r
  %t = add i32 %q, %k
  ret i32 %t
}

; Three ways out, the labels in constraint order.
define i32 @three_way(i32 %x) {
entry:
  callbr void asm "cmpl $$10, $0\0Ajb ${1:l}\0Acmpl $$20, $0\0Ajb ${2:l}", "r,!i,!i,~{cc}"(i32 %x)
          to label %large [label %small, label %medium]
large:
  ret i32 2
small:
  ret i32 0
medium:
  ret i32 1
}

; The indirect target has another predecessor, and its phi reads the output
; on the template's edge.
define i32 @shared_target(i32 %x, i1 %skip) {
entry:
  br i1 %skip, label %target, label %asm
asm:
  %r = callbr i32 asm "movl $1, $0\0Aaddl $$7, $0\0Ajmp ${2:l}", "=r,r,!i"(i32 %x)
          to label %fall [label %target]
fall:
  ret i32 -1
target:
  %p = phi i32 [ 1000, %entry ], [ %r, %asm ]
  ret i32 %p
}

; A loop whose back edge is the template's jump, the output tied to an input.
define i32 @countdown(i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [ %n, %entry ], [ %j, %loop ]
  %s = phi i32 [ 0, %entry ], [ %t, %loop ]
  %t = add i32 %s, %i
  %j = callbr i32 asm "decl $0\0Ajnz ${2:l}", "=r,0,!i,~{cc}"(i32 %i)
          to label %exit [label %loop]
exit:
  %u = add i32 %t, %j
  ret i32 %u
}

; Two outputs, one of them in a named register.
define i64 @two_outputs(i64 %x) {
entry:
  %pair = callbr { i64, i64 } asm "movq $2, $0\0Amovq $2, $1\0Anegq $1\0Ajs ${3:l}", "=r,={rdx},r,!i,~{cc}"(i64 %x)
          to label %positive [label %negative]
positive:
  %a = extractvalue { i64, i64 } %pair, 0
  ret i64 %a
negative:
  %b = extractvalue { i64, i64 } %pair, 1
  %c = sub i64 0, %b
  ret i64 %c
}
