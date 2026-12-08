; Inline assembly with early-clobber outputs (`=&r`, `+&r`): each template
; writes its outputs before it reads its inputs, so an output in an input's
; register gives a wrong result (or, for a memory operand's address, a fault).
; early_clobber_check.ll calls them.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; 7 + a + b. Both inputs die at the asm, where an ordinary output would
; take one of their registers.
define i32 @sum3(i32 %a, i32 %b) {
  %r = call i32 asm "movl $$7, $0\0A\09addl $1, $0\0A\09addl $2, $0", "=&r,r,r,~{cc}"(i32 %a, i32 %b)
  ret i32 %r
}

; `+&r` of x, x also a plain input: (x + 1) + x, which needs the tied
; input in a copy of x.
define i32 @tied_same(i32 %x) {
  %r = call i32 asm "addl $$1, $0\0A\09addl $1, $0", "=&r,r,0,~{cc}"(i32 %x, i32 %x)
  ret i32 %r
}

; Two early-clobber outputs: a + b and b, returned as 3 * (a + b) + b.
define i32 @two_outputs(i32 %a, i32 %b) {
  %r = call { i32, i32 } asm "movl $$0, $0\0A\09movl $$0, $1\0A\09addl $2, $0\0A\09addl $3, $1\0A\09addl $3, $0", "=&r,=&r,r,r,~{cc}"(i32 %a, i32 %b)
  %s = extractvalue { i32, i32 } %r, 0
  %t = extractvalue { i32, i32 } %r, 1
  %u = mul i32 %s, 3
  %v = add i32 %u, %t
  ret i32 %v
}

; 100 + *p: the output written before the memory operand's address register
; is read.
define i32 @memory(ptr %p) {
  %r = call i32 asm "movl $$100, $0\0A\09addl $1, $0", "=&r,*m,~{cc}"(ptr elementtype(i32) %p)
  ret i32 %r
}

; As xz's range decoder: many outputs, some tied (`+&r`), an input that
; lives on, and inputs held across the asm, under register pressure. The
; template zeroes the untied outputs, then accumulates into all of them.
define i64 @pressure(i64 %a, i64 %b, i64 %t, i64 %u) {
  %r = call { i64, i64, i64, i64, i64, i64, i64 } asm "xorl ${0:k}, ${0:k}\0A\09xorl ${1:k}, ${1:k}\0A\09xorl ${2:k}, ${2:k}\0A\09xorl ${3:k}, ${3:k}\0A\09xorl ${4:k}, ${4:k}\0A\09addq $7, $0\0A\09addq $8, $1\0A\09addq $7, $2\0A\09addq $8, $2\0A\09addq $5, $3\0A\09addq $6, $4\0A\09addq $8, $5\0A\09addq $7, $6", "=&r,=&r,=&r,=&r,=&r,=&r,=&r,r,r,5,6,~{cc}"(i64 %a, i64 %b, i64 %t, i64 %u)
  %r0 = extractvalue { i64, i64, i64, i64, i64, i64, i64 } %r, 0
  %r1 = extractvalue { i64, i64, i64, i64, i64, i64, i64 } %r, 1
  %r2 = extractvalue { i64, i64, i64, i64, i64, i64, i64 } %r, 2
  %r3 = extractvalue { i64, i64, i64, i64, i64, i64, i64 } %r, 3
  %r4 = extractvalue { i64, i64, i64, i64, i64, i64, i64 } %r, 4
  %r5 = extractvalue { i64, i64, i64, i64, i64, i64, i64 } %r, 5
  %r6 = extractvalue { i64, i64, i64, i64, i64, i64, i64 } %r, 6
  ; a, b, t, u live on past the asm.
  %k0 = mul i64 %r0, 3
  %k1 = mul i64 %r1, 5
  %k2 = mul i64 %r2, 7
  %k3 = mul i64 %r3, 11
  %k4 = mul i64 %r4, 13
  %k5 = mul i64 %r5, 17
  %k6 = mul i64 %r6, 19
  %s0 = add i64 %k0, %k1
  %s1 = add i64 %s0, %k2
  %s2 = add i64 %s1, %k3
  %s3 = add i64 %s2, %k4
  %s4 = add i64 %s3, %k5
  %s5 = add i64 %s4, %k6
  %x0 = xor i64 %a, %b
  %x1 = xor i64 %x0, %t
  %x2 = xor i64 %x1, %u
  %x3 = shl i64 %x2, 32
  %s6 = add i64 %s5, %x3
  ret i64 %s6
}

; A byte output: 3 + b.
define i8 @byte(i8 %b) {
  %r = call i8 asm "movb $$3, $0\0A\09addb $1, $0", "=&r,r,~{cc}"(i8 %b)
  ret i8 %r
}

; In a loop, the inputs an element and the running sum, both of which die
; at the asm: the sum of 7 + p[i] + sum over the elements.
define i32 @loop(ptr %p, i64 %n) {
entry:
  br label %body
body:
  %i = phi i64 [ 0, %entry ], [ %i1, %body ]
  %sum = phi i32 [ 0, %entry ], [ %next, %body ]
  %q = getelementptr inbounds i32, ptr %p, i64 %i
  %x = load i32, ptr %q
  %next = call i32 asm "movl $$7, $0\0A\09addl $1, $0\0A\09addl $2, $0", "=&r,r,r,~{cc}"(i32 %x, i32 %sum)
  %i1 = add i64 %i, 1
  %done = icmp eq i64 %i1, %n
  br i1 %done, label %exit, label %body
exit:
  ret i32 %next
}

; As cpuid around a saved rbx (libaegis): an early-clobber output beside
; fixed outputs in eax, ecx and edx, two of them tied to inputs. The output
; takes none of their registers. (x + y) + 7 * 5 + 31 * 13 + 131 * 11.
define i32 @fixed_beside(i32 %x, i32 %y) {
  %r = call { i32, i32, i32, i32 } asm "movl $$5, $1\0A\09movl $$11, %edx\0A\09addl %ecx, %eax\0A\09movl $$13, %ecx", "={ax},=&r,={cx},={dx},0,2,~{cc}"(i32 %x, i32 %y)
  %a = extractvalue { i32, i32, i32, i32 } %r, 0
  %b = extractvalue { i32, i32, i32, i32 } %r, 1
  %c = extractvalue { i32, i32, i32, i32 } %r, 2
  %d = extractvalue { i32, i32, i32, i32 } %r, 3
  %b7 = mul i32 %b, 7
  %c31 = mul i32 %c, 31
  %d131 = mul i32 %d, 131
  %s0 = add i32 %a, %b7
  %s1 = add i32 %s0, %c31
  %s2 = add i32 %s1, %d131
  ret i32 %s2
}

; The second and third arguments of `@weigh` (early_clobber_check.ll)
; ask for edx, which a fixed output or a clobber takes; the ordinary
; output goes elsewhere. weigh(a, b, c, d) is a + 3 * b + 7 * c + 15 * d.
declare i32 @weigh(i32, i32, i32, i32)

; An ordinary output beside a fixed one in edx: weigh(y, 11, x + 1, x).
define i32 @class_beside_fixed(i32 %x, i32 %y) {
  %r = call { i32, i32 } asm "movl $$11, %edx\0A\09leal 1($2), $0", "=r,={dx},r"(i32 %x)
  %a = extractvalue { i32, i32 } %r, 0
  %d = extractvalue { i32, i32 } %r, 1
  %w = call i32 @weigh(i32 %y, i32 %d, i32 %a, i32 %x)
  ret i32 %w
}

; An ordinary output beside a clobber of edx: weigh(y, x, x + 1, x).
define i32 @class_beside_clobber(i32 %x, i32 %y) {
  %a = call i32 asm "leal 1($1), $0\0A\09movl $$11, %edx", "=r,r,~{edx}"(i32 %x)
  %w = call i32 @weigh(i32 %y, i32 %x, i32 %a, i32 %x)
  ret i32 %w
}
