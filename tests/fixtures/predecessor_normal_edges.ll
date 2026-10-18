define i32 @id(i32 %x) {
entry:
  %next = add i32 %x, 1
  ret i32 %next
}
define i32 @personality(...) {
entry:
  ret i32 0
}
define i32 @f(i32 %path, i32 %x) personality ptr @personality {
entry:
  switch i32 %path, label %invoke [i32 0, label %branch i32 1, label %asm i32 2, label %skip]
invoke:
  %iv = invoke i32 @id(i32 %x) to label %join unwind label %handler
branch:
  switch i32 %x, label %join [i32 0, label %join]
asm:
  callbr void asm sideeffect "", "!i"() to label %join [label %indirect]
indirect:
  ret i32 -77
skip:
  br label %join
join:
  %value = phi i32 [%iv, %invoke], [%x, %branch], [%x, %branch], [%x, %asm], [0, %skip]
  ret i32 %value
handler:
  %pad = landingpad {ptr, i32} cleanup
  resume {ptr, i32} %pad
}
