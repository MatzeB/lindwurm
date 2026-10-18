define void @f(i1 %c, ptr %argument, ptr %slot) {
entry:
  %choice = select i1 %c, ptr blockaddress(@f, %left), ptr blockaddress(@f, %right)
  %loaded = load ptr, ptr %slot
  %mixed = select i1 %c, ptr %choice, ptr %loaded
  %frozen = freeze ptr %choice
  %integer = ptrtoint ptr %choice to i64
  %roundtrip = inttoptr i64 %integer to ptr
  %cast = addrspacecast ptr addrspace(1) addrspacecast (ptr blockaddress(@f, %left) to ptr addrspace(1)) to ptr
  br label %loop
loop:
  %target = phi ptr [%choice, %entry], [%target, %loop]
  br i1 %c, label %loop, label %dispatch
dispatch:
  indirectbr ptr %target, [label %left, label %right]
left:
  ret void
right:
  ret void
dead:
  %x = phi ptr [%y, %dead]
  %y = phi ptr [%x, %dead]
  %with_seed = select i1 %c, ptr blockaddress(@f, %left), ptr %x
  br label %dead
}
