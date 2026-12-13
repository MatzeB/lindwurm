target triple = "x86_64-unknown-linux-gnu"

@table = internal global [2 x i32] [i32 5, i32 97]

define i32 @symbol_with_offset() {
  %element = call ptr asm "leaq ${1:p}(%rip), $0", "=r,^Ws"(ptr getelementptr inbounds ([2 x i32], ptr @table, i64 0, i64 1))
  %value = load i32, ptr %element
  ret i32 %value
}

define i32 @symbol_without_offset() {
  %element = call ptr asm "leaq ${1:p}(%rip), $0", "=r,^Ws"(ptr @table)
  %value = load i32, ptr %element
  ret i32 %value
}

define void @symbol_block(i1 %branch) {
entry:
  call void asm sideeffect "# ${0:c}", "^Ws"(ptr blockaddress(@symbol_block, %target))
  br i1 %branch, label %target, label %end
target:
  call void asm sideeffect "nop", ""()
  ret void
end:
  ret void
}
