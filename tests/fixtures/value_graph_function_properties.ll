$group = comdat any
declare i32 @personality(...)
declare i32 @replacement(...)
define hidden coldcc noundef ptr @properties(ptr noundef %p) local_unnamed_addr addrspace(1) #0 section "s" partition "p" comdat($group) align 8 gc "g" prefix i8 1 prologue i8 2 personality ptr @personality !note !0 {
entry:
  ret ptr %p
}
declare !note !0 void @annotated()
define "on_return" void @attributes(i32 "plain" %a, i32 "key"="value" %b, ptr "brand_new_attribute" %p, ptr "newer"="1, 2" %q) {
entry:
  ret void
}
attributes #0 = { nounwind }
!0 = !{}
