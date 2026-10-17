declare token @llvm.unknown.token()
declare void @llvm.unknown.fixed(metadata, token, x86_amx)
declare x86_amx @llvm.unknown.amx()
declare void @ordinary(...)
declare void @ordinary.fixed()
define void @f(ptr %fp) {
entry:
  %t = call token @llvm.unknown.token()
  %x = call x86_amx @llvm.unknown.amx()
  call void @llvm.unknown.fixed(metadata !0, token %t, x86_amx %x)
  call void (...) @ordinary(metadata !0, token %t, x86_amx %x)
  call void (...) %fp(metadata !0, token %t, x86_amx %x)
  call void %fp(x86_amx %x)
  call void @ordinary.fixed(x86_amx %x)
  ret void
}
!0 = !{}
