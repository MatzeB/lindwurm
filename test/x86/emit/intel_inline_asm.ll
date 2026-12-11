target triple = "x86_64-unknown-linux-gnu"

@intel_global = dso_local global i32 11

define i32 @mixed_dialects(ptr %p) {
  %x = call i32 asm inteldialect "$(movl $1, $0$|mov ${0:k}, $1$)\0Aadd $0, $2", "=r,*m,i,~{flags}"(ptr elementtype(i32) %p, i32 5)
  %y = call i32 asm "$(movl $1, $0$|mov $0, $1$)\0Aaddl $$2, $0", "=r,r,~{flags}"(i32 %x)
  ret i32 %y
}

define ptr @intel_symbol() {
  %p = call ptr asm inteldialect "lea $0, [rip + ${1:c}]", "=r,i"(ptr @intel_global)
  ret ptr %p
}

define i32 @intel_flag(i32 %x) {
  %r = call i32 asm inteldialect "test $1, $1", "={@ccz},r,~{flags}"(i32 %x)
  ret i32 %r
}

define i32 @intel_naked() naked {
  call void asm sideeffect inteldialect "mov eax, $0\0Aret", "i"(i32 7)
  unreachable
}

define i32 @intel_goto(i32 %x) {
  callbr void asm sideeffect inteldialect "test $0, $0\0Ajnz ${1:l}", "r,!i,~{flags}"(i32 %x)
          to label %fallthrough [label %taken]
fallthrough:
  ret i32 3
taken:
  ret i32 8
}
