declare i32 @callee(i32)
@g = global [2 x i32] zeroinitializer

define i32 @f(i32 %x) {
entry:
  %a = call
    i32
    @callee
    (i32 %x)
    nounwind
    memory
      (none)
    [ "deopt"(i32 %x) ]
  %b = tail call i32
    asm "add $0, $1; literal semicolon", "=r,r"
    (i32 %a)
  call void asm sideeffect
    "first
;still assembly
last", ""()
  %p = getelementptr [2 x i32], ptr
    @g, i64 0, i32 1
  store i32 %b, ptr %p
  ret i32
    add
      (i32 1, i32 2)
}
