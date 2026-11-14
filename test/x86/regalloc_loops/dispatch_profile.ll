; An interpreter's dispatch with a profile: seven handlers run alike, the
; eighth once in a thousand rounds. The dispatch carries the instruction
; pointer, the operand stack and five counters, more than there are
; callee-saved registers, and every handler reads them all. Each handler
; has a path taken once in 100,000 rounds that compares a pointer with
; the address of @log, as a promoted indirect call does, and may call
; @note.
;
; - The rare handler reads the instruction pointer and the counters
;   first, so the nearest reader of those arguments of the dispatch is a
;   block that hardly runs, and the calls may clobber the registers that
;   do not survive calls.
; - The address of @log is read in every handler, on paths that hardly
;   run; one definition in front of the loop serves them all.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@log = internal global i64 0
declare void @note(ptr, i64) nounwind
declare void @start(ptr) nounwind

@run.targets = internal constant [8 x ptr] [ptr blockaddress(@run, %h0), ptr blockaddress(@run, %h1), ptr blockaddress(@run, %h2), ptr blockaddress(@run, %h3), ptr blockaddress(@run, %h4), ptr blockaddress(@run, %h5), ptr blockaddress(@run, %h6), ptr blockaddress(@run, %h7)]

define i64 @run(ptr %code, ptr %stack) {
entry:
  %first = load ptr, ptr %stack, align 8
  %begun = icmp eq ptr %first, @log
  br i1 %begun, label %exit, label %dispatch
exit:
  ret i64 0
dispatch:
  %ip = phi ptr [ %code, %entry ], [ %ip.next0, %latch0 ], [ %ip.next1, %latch1 ], [ %ip.next2, %latch2 ], [ %ip.next3, %latch3 ], [ %ip.next4, %latch4 ], [ %ip.next5, %latch5 ], [ %ip.next6, %latch6 ]
  %sp = phi ptr [ %stack, %entry ], [ %sp.next0, %latch0 ], [ %sp.next1, %latch1 ], [ %sp.next2, %latch2 ], [ %sp.next3, %latch3 ], [ %sp.next4, %latch4 ], [ %sp.next5, %latch5 ], [ %sp.next6, %latch6 ]
  %acc0 = phi i64 [ 0, %entry ], [ %acc0.next0, %latch0 ], [ %acc0.next1, %latch1 ], [ %acc0.next2, %latch2 ], [ %acc0.next3, %latch3 ], [ %acc0.next4, %latch4 ], [ %acc0.next5, %latch5 ], [ %acc0.next6, %latch6 ]
  %acc1 = phi i64 [ 1, %entry ], [ %acc1.next0, %latch0 ], [ %acc1.next1, %latch1 ], [ %acc1.next2, %latch2 ], [ %acc1.next3, %latch3 ], [ %acc1.next4, %latch4 ], [ %acc1.next5, %latch5 ], [ %acc1.next6, %latch6 ]
  %acc2 = phi i64 [ 2, %entry ], [ %acc2.next0, %latch0 ], [ %acc2.next1, %latch1 ], [ %acc2.next2, %latch2 ], [ %acc2.next3, %latch3 ], [ %acc2.next4, %latch4 ], [ %acc2.next5, %latch5 ], [ %acc2.next6, %latch6 ]
  %acc3 = phi i64 [ 3, %entry ], [ %acc3.next0, %latch0 ], [ %acc3.next1, %latch1 ], [ %acc3.next2, %latch2 ], [ %acc3.next3, %latch3 ], [ %acc3.next4, %latch4 ], [ %acc3.next5, %latch5 ], [ %acc3.next6, %latch6 ]
  %acc4 = phi i64 [ 4, %entry ], [ %acc4.next0, %latch0 ], [ %acc4.next1, %latch1 ], [ %acc4.next2, %latch2 ], [ %acc4.next3, %latch3 ], [ %acc4.next4, %latch4 ], [ %acc4.next5, %latch5 ], [ %acc4.next6, %latch6 ]
  %op = load i8, ptr %ip, align 1
  %index = zext i8 %op to i64
  %slot = getelementptr [8 x ptr], ptr @run.targets, i64 0, i64 %index
  %target = load ptr, ptr %slot, align 8
  indirectbr ptr %target, [label %h0, label %h1, label %h2, label %h3, label %h4, label %h5, label %h6, label %h7], !prof !0
h0:
  %top0 = load i64, ptr %sp, align 8
  %sum0 = add i64 %top0, 1
  store i64 %sum0, ptr %sp, align 8
  %acc0.next0 = add i64 %acc0, %sum0
  %acc1.next0 = add i64 %acc1, %top0
  %acc2.next0 = add i64 %acc2, %sum0
  %acc3.next0 = add i64 %acc3, %top0
  %acc4.next0 = add i64 %acc4, %sum0
  %odd0 = icmp eq i64 %top0, 1000
  br i1 %odd0, label %slow0, label %latch0, !prof !1
slow0:
  %where0 = inttoptr i64 %sum0 to ptr
  %known0 = icmp eq ptr %where0, @log
  br i1 %known0, label %slower0, label %latch0
slower0:
  call void @note(ptr %where0, i64 %top0)
  br label %latch0
latch0:
  %ip.next0 = getelementptr i8, ptr %ip, i64 1
  %sp.next0 = getelementptr i64, ptr %sp, i64 -1
  br label %dispatch
h1:
  %top1 = load i64, ptr %sp, align 8
  %sum1 = add i64 %top1, 2
  store i64 %sum1, ptr %sp, align 8
  %acc0.next1 = add i64 %acc0, %top1
  %acc1.next1 = add i64 %acc1, %sum1
  %acc2.next1 = add i64 %acc2, %top1
  %acc3.next1 = add i64 %acc3, %sum1
  %acc4.next1 = add i64 %acc4, %top1
  %odd1 = icmp eq i64 %top1, 1001
  br i1 %odd1, label %slow1, label %latch1, !prof !1
slow1:
  %where1 = inttoptr i64 %sum1 to ptr
  %known1 = icmp eq ptr %where1, @log
  br i1 %known1, label %slower1, label %latch1
slower1:
  call void @note(ptr %where1, i64 %top1)
  br label %latch1
latch1:
  %ip.next1 = getelementptr i8, ptr %ip, i64 2
  %sp.next1 = getelementptr i64, ptr %sp, i64 0
  br label %dispatch
h2:
  %top2 = load i64, ptr %sp, align 8
  %sum2 = add i64 %top2, 3
  store i64 %sum2, ptr %sp, align 8
  %acc0.next2 = add i64 %acc0, %sum2
  %acc1.next2 = add i64 %acc1, %top2
  %acc2.next2 = add i64 %acc2, %sum2
  %acc3.next2 = add i64 %acc3, %top2
  %acc4.next2 = add i64 %acc4, %sum2
  %odd2 = icmp eq i64 %top2, 1002
  br i1 %odd2, label %slow2, label %latch2, !prof !1
slow2:
  %where2 = inttoptr i64 %sum2 to ptr
  %known2 = icmp eq ptr %where2, @log
  br i1 %known2, label %slower2, label %latch2
slower2:
  call void @note(ptr %where2, i64 %top2)
  br label %latch2
latch2:
  %ip.next2 = getelementptr i8, ptr %ip, i64 1
  %sp.next2 = getelementptr i64, ptr %sp, i64 1
  br label %dispatch
h3:
  %top3 = load i64, ptr %sp, align 8
  %sum3 = add i64 %top3, 4
  store i64 %sum3, ptr %sp, align 8
  %acc0.next3 = add i64 %acc0, %top3
  %acc1.next3 = add i64 %acc1, %sum3
  %acc2.next3 = add i64 %acc2, %top3
  %acc3.next3 = add i64 %acc3, %sum3
  %acc4.next3 = add i64 %acc4, %top3
  %odd3 = icmp eq i64 %top3, 1003
  br i1 %odd3, label %slow3, label %latch3, !prof !1
slow3:
  %where3 = inttoptr i64 %sum3 to ptr
  %known3 = icmp eq ptr %where3, @log
  br i1 %known3, label %slower3, label %latch3
slower3:
  call void @note(ptr %where3, i64 %top3)
  br label %latch3
latch3:
  %ip.next3 = getelementptr i8, ptr %ip, i64 2
  %sp.next3 = getelementptr i64, ptr %sp, i64 -1
  br label %dispatch
h4:
  %top4 = load i64, ptr %sp, align 8
  %sum4 = add i64 %top4, 5
  store i64 %sum4, ptr %sp, align 8
  %acc0.next4 = add i64 %acc0, %sum4
  %acc1.next4 = add i64 %acc1, %top4
  %acc2.next4 = add i64 %acc2, %sum4
  %acc3.next4 = add i64 %acc3, %top4
  %acc4.next4 = add i64 %acc4, %sum4
  %odd4 = icmp eq i64 %top4, 1004
  br i1 %odd4, label %slow4, label %latch4, !prof !1
slow4:
  %where4 = inttoptr i64 %sum4 to ptr
  %known4 = icmp eq ptr %where4, @log
  br i1 %known4, label %slower4, label %latch4
slower4:
  call void @note(ptr %where4, i64 %top4)
  br label %latch4
latch4:
  %ip.next4 = getelementptr i8, ptr %ip, i64 1
  %sp.next4 = getelementptr i64, ptr %sp, i64 0
  br label %dispatch
h5:
  %top5 = load i64, ptr %sp, align 8
  %sum5 = add i64 %top5, 6
  store i64 %sum5, ptr %sp, align 8
  %acc0.next5 = add i64 %acc0, %top5
  %acc1.next5 = add i64 %acc1, %sum5
  %acc2.next5 = add i64 %acc2, %top5
  %acc3.next5 = add i64 %acc3, %sum5
  %acc4.next5 = add i64 %acc4, %top5
  %odd5 = icmp eq i64 %top5, 1005
  br i1 %odd5, label %slow5, label %latch5, !prof !1
slow5:
  %where5 = inttoptr i64 %sum5 to ptr
  %known5 = icmp eq ptr %where5, @log
  br i1 %known5, label %slower5, label %latch5
slower5:
  call void @note(ptr %where5, i64 %top5)
  br label %latch5
latch5:
  %ip.next5 = getelementptr i8, ptr %ip, i64 2
  %sp.next5 = getelementptr i64, ptr %sp, i64 1
  br label %dispatch
h6:
  %top6 = load i64, ptr %sp, align 8
  %sum6 = add i64 %top6, 7
  store i64 %sum6, ptr %sp, align 8
  %acc0.next6 = add i64 %acc0, %sum6
  %acc1.next6 = add i64 %acc1, %top6
  %acc2.next6 = add i64 %acc2, %sum6
  %acc3.next6 = add i64 %acc3, %top6
  %acc4.next6 = add i64 %acc4, %sum6
  %odd6 = icmp eq i64 %top6, 1006
  br i1 %odd6, label %slow6, label %latch6, !prof !1
slow6:
  %where6 = inttoptr i64 %sum6 to ptr
  %known6 = icmp eq ptr %where6, @log
  br i1 %known6, label %slower6, label %latch6
slower6:
  call void @note(ptr %where6, i64 %top6)
  br label %latch6
latch6:
  %ip.next6 = getelementptr i8, ptr %ip, i64 1
  %sp.next6 = getelementptr i64, ptr %sp, i64 -1
  br label %dispatch
h7:
  %last = load i8, ptr %ip, align 1
  %wide = zext i8 %last to i64
  %all0 = add i64 %wide, %acc0
  %all1 = add i64 %all0, %acc1
  %all2 = add i64 %all1, %acc2
  %all3 = add i64 %all2, %acc3
  %all4 = add i64 %all3, %acc4
  %result = load i64, ptr %sp, align 8
  %sum = add i64 %result, %all4
  ret i64 %sum
}

!0 = !{!"branch_weights", i32 1000, i32 1000, i32 1000, i32 1000, i32 1000, i32 1000, i32 1000, i32 7}
!1 = !{!"branch_weights", i32 1, i32 100000}
