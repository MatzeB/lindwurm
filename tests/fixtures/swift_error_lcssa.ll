declare void @take(ptr swifterror)
define void @f(i1 %again) {
entry:
  br label %loop
loop:
  %e = alloca swifterror ptr
  br i1 %again, label %loop, label %exit
exit:
  call void @take(ptr %e)
  ret void
}
