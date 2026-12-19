; indirectbr_names.ll without value and block names (opt -passes=strip).
; ModuleID = 'indirectbr_names.ll'
source_filename = "indirectbr_names.ll"

@table = constant [2 x ptr] [ptr blockaddress(@dispatch, %7), ptr blockaddress(@dispatch, %8)]

define ptr @second_label() {
  ret ptr blockaddress(@dispatch, %8)
}

define i32 @dispatch(i32 %0, i32 %1) {
  %3 = add i32 %0, %1
  %4 = shl i32 %3, 1
  %5 = getelementptr [2 x ptr], ptr @table, i32 0, i32 %0
  %6 = load ptr, ptr %5, align 8
  indirectbr ptr %6, [label %7, label %8]

7:                                                ; preds = %2
  ret i32 %4

8:                                                ; preds = %2
  ret i32 %3
}
