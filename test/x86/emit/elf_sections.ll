target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

$group = comdat any
$nondedup = comdat nodeduplicate

@live_data = global i32 42
@dead_data = global i32 13
@dead_bss = global i32 0
@readonly = constant i32 3
@address = constant ptr @live_data
@relative = dso_local constant i64 sub (i64 ptrtoint (ptr @relative_target to i64), i64 ptrtoint (ptr @relative to i64))
@relative_target = internal global i32 17
@text = private unnamed_addr constant [4 x i8] c"abc\00"
@long_text = private unnamed_addr constant [20 x i8] c"abcdefghijklmnopqrs\00"
@wide_text = internal unnamed_addr constant [2 x i16] [i16 65, i16 0], align 2
@packed = internal unnamed_addr constant <2 x i64> <i64 3, i64 4>
@tls_zero = thread_local global i32 0
@tls_init = thread_local global i32 5
@common_data = common global i64 0, align 8
@group_data = linkonce_odr global i32 19, comdat($group)
@group_nd = linkonce_odr global i32 20, comdat($nondedup)
@custom_data = global i32 23, section ".data.custom"
@custom_bss = global i32 0, section ".bss.custom"
@custom_merge = internal unnamed_addr constant i32 29, section ".custom_const"
@custom_unique = constant i64 29, section ".custom_const"
@retained_data = internal global i32 31
@llvm.used = appending global [2 x ptr] [ptr @retained, ptr @retained_data], section "llvm.metadata"

define i32 @main() uwtable {
  %value = load i32, ptr @live_data
  %status = sub i32 %value, 42
  ret i32 %status
}

define i32 @discarded() uwtable {
  %a = load i32, ptr @dead_data
  %b = load i32, ptr @dead_bss
  %r = add i32 %a, %b
  ret i32 %r
}

define internal void @retained() {
  ret void
}

define void @placed() section ".text.explicit" {
  ret void
}

define linkonce_odr void @group_fn() comdat($group) {
  ret void
}

define linkonce_odr void @group_ndfn() comdat($nondedup) {
  ret void
}

define void @hot_attr() hot {
  ret void
}

define void @cold_attr() cold {
  ret void
}

define void @startup() !section_prefix !0 {
  ret void
}

define void @profile_hot() !prof !1 {
  ret void
}

define void @profile_cold() !prof !2 {
  ret void
}

define double @pool(double %value) {
  %result = fadd double %value, 3.25
  ret double %result
}

define void @profile_hot_loop(ptr %again) !prof !16 {
entry:
  br label %loop
loop:
  %keep_going = load volatile i1, ptr %again
  br i1 %keep_going, label %loop, label %exit, !prof !17
exit:
  ret void
}

declare void @sample_target()

define void @sample_caller() !prof !16 {
  call void @sample_target(), !prof !18
  ret void
}

!llvm.module.flags = !{!3}
!0 = !{!"function_section_prefix", !"startup"}
!1 = !{!"function_entry_count", i64 5000}
!2 = !{!"function_entry_count", i64 0}
!3 = !{i32 1, !"ProfileSummary", !4}
!4 = !{!5, !6, !7, !8, !9, !10, !11, !12}
!5 = !{!"ProfileFormat", !"InstrProf"}
!6 = !{!"TotalCount", i64 5002}
!7 = !{!"MaxCount", i64 5000}
!8 = !{!"MaxInternalCount", i64 0}
!9 = !{!"MaxFunctionCount", i64 5000}
!10 = !{!"NumCounts", i64 3}
!11 = !{!"NumFunctions", i64 3}
!12 = !{!"DetailedSummary", !13}
!13 = !{!14, !15}
!14 = !{i32 990000, i64 1000, i32 1}
!15 = !{i32 999999, i64 2, i32 3}
!16 = !{!"function_entry_count", i64 10}
!17 = !{!"branch_weights", i32 199, i32 1}
!18 = !{!"branch_weights", i32 4000}
