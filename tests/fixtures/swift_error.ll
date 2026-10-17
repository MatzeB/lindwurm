declare void @take(ptr swifterror)
declare void @plain(ptr)
define void @f(ptr swifterror %arg, ptr %ordinary) {
entry:
  %err = alloca swifterror ptr
  %other = alloca ptr
  %counted = alloca swifterror ptr, i32 1
  %loaded = load ptr, ptr %err
  store ptr null, ptr %err
  call void @take(ptr %err)
  call void @plain(ptr swifterror %err)
  call void @take(ptr %arg)
  call void @plain(ptr %ordinary)
  ret void
  uselistorder ptr %err, { 3, 2, 1, 0 }
}
