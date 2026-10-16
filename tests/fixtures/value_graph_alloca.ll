define void @allocas(i32 %n, i64 %m) {
entry:
  %plain = alloca i32
  %array = alloca i32, i32 4
  %variable = alloca i8, i64 %m, align 16
  %aligned = alloca { i32, ptr }, align 8
  %argument_memory = alloca inalloca <{ i32, i32 }>
  %error = alloca swifterror ptr
  %elsewhere = alloca i32, addrspace(5)
  %all = alloca inalloca i16, i32 %n, align 2, addrspace(5)
  ret void
}
