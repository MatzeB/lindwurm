target triple = "aarch64-linux-gnu"

; Both outputs are live. The first write cannot destroy the second input.
define i64 @arithmetic(i64 %x, i64 %y) {
  %p = call {i64,i64} asm "sub $0, $2, $3\0Aadd $1, $2, $3", "=&r,=r,r,r"(i64 %x, i64 %y)
  %a = extractvalue {i64,i64} %p, 0
  %b = extractvalue {i64,i64} %p, 1
  %c = call i64 asm "eor $0, $0, $1", "=r,r,0"(i64 %a, i64 %b)
  %d = call i32 asm "cmp $1, $2", "={@ccgt},r,r"(i64 %c, i64 %x)
  %e = zext i32 %d to i64
  %f = add i64 %c, %e
  ret i64 %f
}

define i64 @replace(ptr %p, i64 %v) {
  %x = call i64 asm sideeffect "ldr $0, $1\0Astr $2, $1", "=&r,=*Q,r,*Q,~{memory}"(ptr elementtype(i64) %p, i64 %v, ptr elementtype(i64) %p)
  %y = load i64, ptr %p
  %sum = add i64 %x, %y
  ret i64 %sum
}

define i64 @frame(i64 %x) uwtable {
  %early = icmp eq i64 %x, 0
  br i1 %early, label %zero, label %body
zero:
  ret i64 0
body:
  call void asm sideeffect "mov x30, xzr\0Amov x19, xzr", "~{lr},~{x19},~{x0}"()
  %y = call i64 asm "add $0, $1, #7", "={x0},{x0}"(i64 %x)
  ret i64 %y
}

define i64 @current(i64 %n) {
  %p = alloca i8, i64 %n, align 16
  call void asm sideeffect "strb ${1:w}, $0", "=*m,rZ,~{memory}"(ptr elementtype(i8) %p, i32 0)
  %sp = call i64 asm sideeffect "mov $0, $1", "=r,{sp}"(i64 undef)
  %i = ptrtoint ptr %p to i64
  %distance = sub i64 %i, %sp
  ret i64 %distance
}
define i64 @dispatch(i64 %x) {
  %r = callbr i64 asm sideeffect "add $0, $1, #7\0Acbz $1, ${2:l}\0Atbnz $1, #0, ${3:l}", "=&r,r,!i,!i,~{lr}"(i64 %x)
      to label %normal [label %zero, label %odd], !prof !0
normal:
  %n = sub i64 %r, 3
  ret i64 %n
zero:
  ret i64 %r
odd:
  %o = add i64 %r, 3
  ret i64 %o
}
!0 = !{!"branch_weights", i32 40, i32 1, i32 39}
define i64 @shared(i64 %x) {
  %r = callbr i64 asm sideeffect "add $0, $0, #1\0Atbz $0, #0, ${2:l}", "=r,0,!i"(i64 %x)
      to label %normal [label %join]
normal:
  %n = sub i64 %r, 3
  br label %join
join:
  %j = phi i64 [ %n, %normal ], [ %r, %0 ]
  %sum = add i64 %j, %r
  ret i64 %sum
}

define i64 @countdown(i64 %x) {
  br label %loop
loop:
  %n = phi i64 [%x, %0], [%r, %loop]
  %r = callbr i64 asm sideeffect "sub $0, $0, #1\0Atbz $0, #63, ${2:l}", "=r,0,!i"(i64 %n)
      to label %done [label %loop]
done:
  ret i64 %r
}
