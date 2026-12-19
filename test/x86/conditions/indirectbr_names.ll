; The labels of blockaddress constants do not depend on value or block
; names: indirectbr_names_stripped.ll is this module without them (opt
; -passes=strip), and both give the same assembly.

@table = constant [2 x ptr] [ptr blockaddress(@dispatch, %first), ptr blockaddress(@dispatch, %second)]

define ptr @second_label() {
  ret ptr blockaddress(@dispatch, %second)
}

define i32 @dispatch(i32 %index, i32 %value) {
entry:
  %sum = add i32 %index, %value
  %twice = shl i32 %sum, 1
  %slot = getelementptr [2 x ptr], ptr @table, i32 0, i32 %index
  %target = load ptr, ptr %slot
  indirectbr ptr %target, [label %first, label %second]
first:
  ret i32 %twice
second:
  ret i32 %sum
}
