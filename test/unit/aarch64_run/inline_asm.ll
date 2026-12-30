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
