target triple = "x86_64-unknown-linux-gnu"

@llvm.compiler.used = appending global [1 x ptr] [ptr @anchor], section "llvm.metadata"

define internal void @anchor() naked nounwind section ".text.naked.anchor" {
  unreachable
}

define i64 @naked_add(i64 %unused) #0 {
  call void asm sideeffect "movq %rdi, %rax", "~{rax},~{dirflag},~{fpsr},~{flags}"()
  call void asm sideeffect "addq $0, %rax\0A\09retq", "i,~{rax},~{cc}"(i64 37)
  unreachable
}

define void @naked_return() naked nounwind {
  call void asm sideeffect "nop", ""()
  ret void
}

define i32 @naked_constant() naked nounwind {
  ret i32 42
}

define signext i1 @naked_signed_bool() naked nounwind {
  ret i1 true
}

define zeroext i8 @naked_unsigned_byte() naked nounwind {
  ret i8 -1
}

attributes #0 = { naked nounwind "frame-pointer"="all" }
