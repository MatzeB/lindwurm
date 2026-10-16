@table = constant [2 x ptr] [ptr blockaddress(@target, %left), ptr blockaddress(@target, %right)]
define ptr @target(i1 %pick) {
entry:
  br i1 %pick, label %left, label %right
left:
  ret ptr blockaddress(@target, %left)
right:
  ret ptr blockaddress(@target, %right)
}
define void @other() {
entry:
  ret void
}
