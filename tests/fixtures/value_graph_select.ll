define i32 @choose(i32 %a, i32 %b) {
entry:
  %cmp = icmp slt i32 %a, %b
  %pick = select i1 %cmp, i32 %a, i32 %b
  %stable = freeze i32 %pick
  ret i32 %stable
dead:
  unreachable
}
