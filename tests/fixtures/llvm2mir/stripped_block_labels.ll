; The data names blocks of functions whose definitions are stripped once they are
; transferred, before the data is written: a named block, an unnamed one numbered after
; the unnamed values before it, and a quoted name.
target triple = "x86_64-unknown-linux-gnu"

@table = internal constant [3 x ptr] [ptr blockaddress(@dispatch, %one), ptr blockaddress(@dispatch, %2), ptr blockaddress(@dispatch, %"two words")]
@later = global ptr blockaddress(@after, %target)

define i32 @dispatch(i32 %i, i32) {
entry:
  %1 = add i32 %i, %0
  %slot = getelementptr inbounds [3 x ptr], ptr @table, i64 0, i32 %1
  %dest = load ptr, ptr %slot
  indirectbr ptr %dest, [label %one, label %2, label %"two words"]
one:
  ret i32 1
2:
  ret i32 3
"two words":
  ret i32 2
}

define void @after() {
entry:
  br label %target
target:
  ret void
}

define ptr @reader() {
  %p = load ptr, ptr @later
  ret ptr %p
}
