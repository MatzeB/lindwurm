define void @diamond(i1 %c) {
entry: br i1 %c, label %left, label %right
left: br label %join
right: br label %join
join: ret void
}
define void @two_exits(i1 %c) {
entry: br i1 %c, label %left, label %right
left: ret void
right: ret void
}
define void @infinite_arm(i1 %c) {
entry: br i1 %c, label %a, label %exit
a: br label %b
b: br label %a
exit: ret void
}
define void @disconnected(i1 %c) {
entry: ret void
dead: br label %dead_exit
dead_exit: ret void
loop: br label %loop
}
define void @irreducible(i1 %c) {
entry: br i1 %c, label %a, label %b
a: br i1 %c, label %b, label %exit
b: br i1 %c, label %a, label %exit
exit: ret void
}
define void @exitless_irreducible(i1 %c) {
entry: br i1 %c, label %a, label %b
a: br label %b
b: br i1 %c, label %a, label %b
}
define void @parallel(i32 %x) {
entry: switch i32 %x, label %exit [ i32 0, label %exit i32 1, label %a ]
a: br label %exit
exit: ret void
}
define void @different_exit_kinds(i1 %c) {
entry: br i1 %c, label %normal, label %stop
normal: ret void
stop: unreachable
}
