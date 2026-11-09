target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @work(i64, i64) nounwind

; Eight handlers each read one value of their own; the dispatch has no reason
; to hold those in registers.
@rare_reads.targets = internal constant [8 x ptr] [ptr blockaddress(@rare_reads, %h0), ptr blockaddress(@rare_reads, %h1), ptr blockaddress(@rare_reads, %h2), ptr blockaddress(@rare_reads, %h3), ptr blockaddress(@rare_reads, %h4), ptr blockaddress(@rare_reads, %h5), ptr blockaddress(@rare_reads, %h6), ptr blockaddress(@rare_reads, %h7)]

define i64 @rare_reads(ptr %a0, ptr %a1, ptr %a2, ptr %a3, ptr %a4, ptr %a5) {
entry:
  %pc0 = getelementptr i64, ptr %a1, i64 0
  %c0 = load i64, ptr %pc0, align 8
  %pc1 = getelementptr i64, ptr %a1, i64 1
  %c1 = load i64, ptr %pc1, align 8
  %pc2 = getelementptr i64, ptr %a1, i64 2
  %c2 = load i64, ptr %pc2, align 8
  %pc3 = getelementptr i64, ptr %a1, i64 3
  %c3 = load i64, ptr %pc3, align 8
  %pc4 = getelementptr i64, ptr %a1, i64 4
  %c4 = load i64, ptr %pc4, align 8
  %pc5 = getelementptr i64, ptr %a1, i64 5
  %c5 = load i64, ptr %pc5, align 8
  %p0 = getelementptr i64, ptr %a2, i64 0
  %r0 = load i64, ptr %p0, align 8
  %p1 = getelementptr i64, ptr %a2, i64 1
  %r1 = load i64, ptr %p1, align 8
  %p2 = getelementptr i64, ptr %a2, i64 2
  %r2 = load i64, ptr %p2, align 8
  %p3 = getelementptr i64, ptr %a2, i64 3
  %r3 = load i64, ptr %p3, align 8
  %p4 = getelementptr i64, ptr %a2, i64 4
  %r4 = load i64, ptr %p4, align 8
  %p5 = getelementptr i64, ptr %a2, i64 5
  %r5 = load i64, ptr %p5, align 8
  %p6 = getelementptr i64, ptr %a2, i64 6
  %r6 = load i64, ptr %p6, align 8
  %p7 = getelementptr i64, ptr %a2, i64 7
  %r7 = load i64, ptr %p7, align 8
  call void @work(i64 0, i64 %c0)
  br label %dispatch
dispatch:
  %ip = phi ptr [ %a0, %entry ], [ %next0, %latch0 ], [ %next1, %latch1 ], [ %next2, %latch2 ], [ %next3, %latch3 ], [ %next4, %latch4 ], [ %next5, %latch5 ], [ %next6, %latch6 ], [ %next7, %latch7 ]
  %op = load i8, ptr %ip, align 1
  %index = zext i8 %op to i64
  %slot = getelementptr [8 x ptr], ptr @rare_reads.targets, i64 0, i64 %index
  %target = load ptr, ptr %slot, align 8
  indirectbr ptr %target, [label %h0, label %h1, label %h2, label %h3, label %h4, label %h5, label %h6, label %h7]
h0:
  %m0x0 = add i64 %index, %c0
  %m0x1 = add i64 %m0x0, %c1
  %m0x2 = add i64 %m0x1, %c2
  %m0x3 = add i64 %m0x2, %c3
  %m0x4 = add i64 %m0x3, %c4
  %m0x5 = add i64 %m0x4, %c5
  call void @work(i64 %r0, i64 %m0x5)
  %stop0 = load i8, ptr %ip, align 1
  %done0 = icmp eq i8 %stop0, 0
  br i1 %done0, label %exit, label %latch0
latch0:
  %next0 = getelementptr i8, ptr %ip, i64 1
  br label %dispatch
h1:
  %m1x0 = add i64 %index, %c0
  %m1x1 = add i64 %m1x0, %c1
  %m1x2 = add i64 %m1x1, %c2
  %m1x3 = add i64 %m1x2, %c3
  %m1x4 = add i64 %m1x3, %c4
  %m1x5 = add i64 %m1x4, %c5
  call void @work(i64 %r1, i64 %m1x5)
  %stop1 = load i8, ptr %ip, align 1
  %done1 = icmp eq i8 %stop1, 0
  br i1 %done1, label %exit, label %latch1
latch1:
  %next1 = getelementptr i8, ptr %ip, i64 1
  br label %dispatch
h2:
  %m2x0 = add i64 %index, %c0
  %m2x1 = add i64 %m2x0, %c1
  %m2x2 = add i64 %m2x1, %c2
  %m2x3 = add i64 %m2x2, %c3
  %m2x4 = add i64 %m2x3, %c4
  %m2x5 = add i64 %m2x4, %c5
  call void @work(i64 %r2, i64 %m2x5)
  %stop2 = load i8, ptr %ip, align 1
  %done2 = icmp eq i8 %stop2, 0
  br i1 %done2, label %exit, label %latch2
latch2:
  %next2 = getelementptr i8, ptr %ip, i64 1
  br label %dispatch
h3:
  %m3x0 = add i64 %index, %c0
  %m3x1 = add i64 %m3x0, %c1
  %m3x2 = add i64 %m3x1, %c2
  %m3x3 = add i64 %m3x2, %c3
  %m3x4 = add i64 %m3x3, %c4
  %m3x5 = add i64 %m3x4, %c5
  call void @work(i64 %r3, i64 %m3x5)
  %stop3 = load i8, ptr %ip, align 1
  %done3 = icmp eq i8 %stop3, 0
  br i1 %done3, label %exit, label %latch3
latch3:
  %next3 = getelementptr i8, ptr %ip, i64 1
  br label %dispatch
h4:
  %m4x0 = add i64 %index, %c0
  %m4x1 = add i64 %m4x0, %c1
  %m4x2 = add i64 %m4x1, %c2
  %m4x3 = add i64 %m4x2, %c3
  %m4x4 = add i64 %m4x3, %c4
  %m4x5 = add i64 %m4x4, %c5
  call void @work(i64 %r4, i64 %m4x5)
  %stop4 = load i8, ptr %ip, align 1
  %done4 = icmp eq i8 %stop4, 0
  br i1 %done4, label %exit, label %latch4
latch4:
  %next4 = getelementptr i8, ptr %ip, i64 1
  br label %dispatch
h5:
  %m5x0 = add i64 %index, %c0
  %m5x1 = add i64 %m5x0, %c1
  %m5x2 = add i64 %m5x1, %c2
  %m5x3 = add i64 %m5x2, %c3
  %m5x4 = add i64 %m5x3, %c4
  %m5x5 = add i64 %m5x4, %c5
  call void @work(i64 %r5, i64 %m5x5)
  %stop5 = load i8, ptr %ip, align 1
  %done5 = icmp eq i8 %stop5, 0
  br i1 %done5, label %exit, label %latch5
latch5:
  %next5 = getelementptr i8, ptr %ip, i64 1
  br label %dispatch
h6:
  %m6x0 = add i64 %index, %c0
  %m6x1 = add i64 %m6x0, %c1
  %m6x2 = add i64 %m6x1, %c2
  %m6x3 = add i64 %m6x2, %c3
  %m6x4 = add i64 %m6x3, %c4
  %m6x5 = add i64 %m6x4, %c5
  call void @work(i64 %r6, i64 %m6x5)
  %stop6 = load i8, ptr %ip, align 1
  %done6 = icmp eq i8 %stop6, 0
  br i1 %done6, label %exit, label %latch6
latch6:
  %next6 = getelementptr i8, ptr %ip, i64 1
  br label %dispatch
h7:
  %m7x0 = add i64 %index, %c0
  %m7x1 = add i64 %m7x0, %c1
  %m7x2 = add i64 %m7x1, %c2
  %m7x3 = add i64 %m7x2, %c3
  %m7x4 = add i64 %m7x3, %c4
  %m7x5 = add i64 %m7x4, %c5
  call void @work(i64 %r7, i64 %m7x5)
  %stop7 = load i8, ptr %ip, align 1
  %done7 = icmp eq i8 %stop7, 0
  br i1 %done7, label %exit, label %latch7
latch7:
  %next7 = getelementptr i8, ptr %ip, i64 1
  br label %dispatch
exit:
  %out = phi i64 [ %c0, %h0 ], [ %c0, %h1 ], [ %c0, %h2 ], [ %c0, %h3 ], [ %c0, %h4 ], [ %c0, %h5 ], [ %c0, %h6 ], [ %c0, %h7 ]
  ret i64 %out
}

; Too few successors for the rule: ordinary next-use ranking.
@few_targets.targets = internal constant [4 x ptr] [ptr blockaddress(@few_targets, %h0), ptr blockaddress(@few_targets, %h1), ptr blockaddress(@few_targets, %h2), ptr blockaddress(@few_targets, %h3)]

define i64 @few_targets(ptr %a0, ptr %a1, ptr %a2, ptr %a3, ptr %a4, ptr %a5) {
entry:
  %pc0 = getelementptr i64, ptr %a1, i64 0
  %c0 = load i64, ptr %pc0, align 8
  %pc1 = getelementptr i64, ptr %a1, i64 1
  %c1 = load i64, ptr %pc1, align 8
  %pc2 = getelementptr i64, ptr %a1, i64 2
  %c2 = load i64, ptr %pc2, align 8
  %pc3 = getelementptr i64, ptr %a1, i64 3
  %c3 = load i64, ptr %pc3, align 8
  %pc4 = getelementptr i64, ptr %a1, i64 4
  %c4 = load i64, ptr %pc4, align 8
  %pc5 = getelementptr i64, ptr %a1, i64 5
  %c5 = load i64, ptr %pc5, align 8
  %p0 = getelementptr i64, ptr %a2, i64 0
  %r0 = load i64, ptr %p0, align 8
  %p1 = getelementptr i64, ptr %a2, i64 1
  %r1 = load i64, ptr %p1, align 8
  %p2 = getelementptr i64, ptr %a2, i64 2
  %r2 = load i64, ptr %p2, align 8
  %p3 = getelementptr i64, ptr %a2, i64 3
  %r3 = load i64, ptr %p3, align 8
  call void @work(i64 0, i64 %c0)
  br label %dispatch
dispatch:
  %ip = phi ptr [ %a0, %entry ], [ %next0, %latch0 ], [ %next1, %latch1 ], [ %next2, %latch2 ], [ %next3, %latch3 ]
  %op = load i8, ptr %ip, align 1
  %index = zext i8 %op to i64
  %slot = getelementptr [4 x ptr], ptr @few_targets.targets, i64 0, i64 %index
  %target = load ptr, ptr %slot, align 8
  indirectbr ptr %target, [label %h0, label %h1, label %h2, label %h3]
h0:
  %m0x0 = add i64 %index, %c0
  %m0x1 = add i64 %m0x0, %c1
  %m0x2 = add i64 %m0x1, %c2
  %m0x3 = add i64 %m0x2, %c3
  %m0x4 = add i64 %m0x3, %c4
  %m0x5 = add i64 %m0x4, %c5
  call void @work(i64 %r0, i64 %m0x5)
  %stop0 = load i8, ptr %ip, align 1
  %done0 = icmp eq i8 %stop0, 0
  br i1 %done0, label %exit, label %latch0
latch0:
  %next0 = getelementptr i8, ptr %ip, i64 1
  br label %dispatch
h1:
  %m1x0 = add i64 %index, %c0
  %m1x1 = add i64 %m1x0, %c1
  %m1x2 = add i64 %m1x1, %c2
  %m1x3 = add i64 %m1x2, %c3
  %m1x4 = add i64 %m1x3, %c4
  %m1x5 = add i64 %m1x4, %c5
  call void @work(i64 %r1, i64 %m1x5)
  %stop1 = load i8, ptr %ip, align 1
  %done1 = icmp eq i8 %stop1, 0
  br i1 %done1, label %exit, label %latch1
latch1:
  %next1 = getelementptr i8, ptr %ip, i64 1
  br label %dispatch
h2:
  %m2x0 = add i64 %index, %c0
  %m2x1 = add i64 %m2x0, %c1
  %m2x2 = add i64 %m2x1, %c2
  %m2x3 = add i64 %m2x2, %c3
  %m2x4 = add i64 %m2x3, %c4
  %m2x5 = add i64 %m2x4, %c5
  call void @work(i64 %r2, i64 %m2x5)
  %stop2 = load i8, ptr %ip, align 1
  %done2 = icmp eq i8 %stop2, 0
  br i1 %done2, label %exit, label %latch2
latch2:
  %next2 = getelementptr i8, ptr %ip, i64 1
  br label %dispatch
h3:
  %m3x0 = add i64 %index, %c0
  %m3x1 = add i64 %m3x0, %c1
  %m3x2 = add i64 %m3x1, %c2
  %m3x3 = add i64 %m3x2, %c3
  %m3x4 = add i64 %m3x3, %c4
  %m3x5 = add i64 %m3x4, %c5
  call void @work(i64 %r3, i64 %m3x5)
  %stop3 = load i8, ptr %ip, align 1
  %done3 = icmp eq i8 %stop3, 0
  br i1 %done3, label %exit, label %latch3
latch3:
  %next3 = getelementptr i8, ptr %ip, i64 1
  br label %dispatch
exit:
  %out = phi i64 [ %c0, %h0 ], [ %c0, %h1 ], [ %c0, %h2 ], [ %c0, %h3 ]
  ret i64 %out
}

; An argument of the dispatch join is not a live-through value.
@phi_argument.targets = internal constant [8 x ptr] [ptr blockaddress(@phi_argument, %h0), ptr blockaddress(@phi_argument, %h1), ptr blockaddress(@phi_argument, %h2), ptr blockaddress(@phi_argument, %h3), ptr blockaddress(@phi_argument, %h4), ptr blockaddress(@phi_argument, %h5), ptr blockaddress(@phi_argument, %h6), ptr blockaddress(@phi_argument, %h7)]

define i64 @phi_argument(ptr %a0, ptr %a1, ptr %a2, ptr %a3, ptr %a4, ptr %a5) {
entry:
  %pc0 = getelementptr i64, ptr %a1, i64 0
  %c0 = load i64, ptr %pc0, align 8
  %pc1 = getelementptr i64, ptr %a1, i64 1
  %c1 = load i64, ptr %pc1, align 8
  %pc2 = getelementptr i64, ptr %a1, i64 2
  %c2 = load i64, ptr %pc2, align 8
  %pc3 = getelementptr i64, ptr %a1, i64 3
  %c3 = load i64, ptr %pc3, align 8
  %pc4 = getelementptr i64, ptr %a1, i64 4
  %c4 = load i64, ptr %pc4, align 8
  %pc5 = getelementptr i64, ptr %a1, i64 5
  %c5 = load i64, ptr %pc5, align 8
  %p0 = getelementptr i64, ptr %a2, i64 0
  %r0 = load i64, ptr %p0, align 8
  %p1 = getelementptr i64, ptr %a2, i64 1
  %r1 = load i64, ptr %p1, align 8
  %p2 = getelementptr i64, ptr %a2, i64 2
  %r2 = load i64, ptr %p2, align 8
  %p3 = getelementptr i64, ptr %a2, i64 3
  %r3 = load i64, ptr %p3, align 8
  %p4 = getelementptr i64, ptr %a2, i64 4
  %r4 = load i64, ptr %p4, align 8
  %p5 = getelementptr i64, ptr %a2, i64 5
  %r5 = load i64, ptr %p5, align 8
  %p6 = getelementptr i64, ptr %a2, i64 6
  %r6 = load i64, ptr %p6, align 8
  %p7 = getelementptr i64, ptr %a2, i64 7
  %r7 = load i64, ptr %p7, align 8
  call void @work(i64 0, i64 %c0)
  br label %dispatch
dispatch:
  %ip = phi ptr [ %a0, %entry ], [ %next0, %latch0 ], [ %next1, %latch1 ], [ %next2, %latch2 ], [ %next3, %latch3 ], [ %next4, %latch4 ], [ %next5, %latch5 ], [ %next6, %latch6 ], [ %next7, %latch7 ]
  %count = phi i64 [ 0, %entry ], [ %cur0, %latch0 ], [ %cur1, %latch1 ], [ %cur2, %latch2 ], [ %cur3, %latch3 ], [ %cur4, %latch4 ], [ %cur5, %latch5 ], [ %cur6, %latch6 ], [ %cur7, %latch7 ]
  %op = load i8, ptr %ip, align 1
  %index = zext i8 %op to i64
  %slot = getelementptr [8 x ptr], ptr @phi_argument.targets, i64 0, i64 %index
  %target = load ptr, ptr %slot, align 8
  indirectbr ptr %target, [label %h0, label %h1, label %h2, label %h3, label %h4, label %h5, label %h6, label %h7]
h0:
  %m0x0 = add i64 %index, %c0
  %m0x1 = add i64 %m0x0, %c1
  %m0x2 = add i64 %m0x1, %c2
  %m0x3 = add i64 %m0x2, %c3
  %m0x4 = add i64 %m0x3, %c4
  %m0x5 = add i64 %m0x4, %c5
  call void @work(i64 %r0, i64 %m0x5)
  %stop0 = load i8, ptr %ip, align 1
  %done0 = icmp eq i8 %stop0, 0
  br i1 %done0, label %exit, label %latch0
latch0:
  %next0 = getelementptr i8, ptr %ip, i64 1
  %cur0 = add i64 %count, 1
  br label %dispatch
h1:
  %m1x0 = add i64 %index, %c0
  %m1x1 = add i64 %m1x0, %c1
  %m1x2 = add i64 %m1x1, %c2
  %m1x3 = add i64 %m1x2, %c3
  %m1x4 = add i64 %m1x3, %c4
  %m1x5 = add i64 %m1x4, %c5
  call void @work(i64 %r1, i64 %m1x5)
  %stop1 = load i8, ptr %ip, align 1
  %done1 = icmp eq i8 %stop1, 0
  br i1 %done1, label %exit, label %latch1
latch1:
  %next1 = getelementptr i8, ptr %ip, i64 1
  %cur1 = load i64, ptr %next1, align 8
  br label %dispatch
h2:
  %m2x0 = add i64 %index, %c0
  %m2x1 = add i64 %m2x0, %c1
  %m2x2 = add i64 %m2x1, %c2
  %m2x3 = add i64 %m2x2, %c3
  %m2x4 = add i64 %m2x3, %c4
  %m2x5 = add i64 %m2x4, %c5
  call void @work(i64 %r2, i64 %m2x5)
  %stop2 = load i8, ptr %ip, align 1
  %done2 = icmp eq i8 %stop2, 0
  br i1 %done2, label %exit, label %latch2
latch2:
  %next2 = getelementptr i8, ptr %ip, i64 1
  %cur2 = load i64, ptr %next2, align 8
  br label %dispatch
h3:
  %m3x0 = add i64 %index, %c0
  %m3x1 = add i64 %m3x0, %c1
  %m3x2 = add i64 %m3x1, %c2
  %m3x3 = add i64 %m3x2, %c3
  %m3x4 = add i64 %m3x3, %c4
  %m3x5 = add i64 %m3x4, %c5
  call void @work(i64 %r3, i64 %m3x5)
  %stop3 = load i8, ptr %ip, align 1
  %done3 = icmp eq i8 %stop3, 0
  br i1 %done3, label %exit, label %latch3
latch3:
  %next3 = getelementptr i8, ptr %ip, i64 1
  %cur3 = load i64, ptr %next3, align 8
  br label %dispatch
h4:
  %m4x0 = add i64 %index, %c0
  %m4x1 = add i64 %m4x0, %c1
  %m4x2 = add i64 %m4x1, %c2
  %m4x3 = add i64 %m4x2, %c3
  %m4x4 = add i64 %m4x3, %c4
  %m4x5 = add i64 %m4x4, %c5
  call void @work(i64 %r4, i64 %m4x5)
  %stop4 = load i8, ptr %ip, align 1
  %done4 = icmp eq i8 %stop4, 0
  br i1 %done4, label %exit, label %latch4
latch4:
  %next4 = getelementptr i8, ptr %ip, i64 1
  %cur4 = load i64, ptr %next4, align 8
  br label %dispatch
h5:
  %m5x0 = add i64 %index, %c0
  %m5x1 = add i64 %m5x0, %c1
  %m5x2 = add i64 %m5x1, %c2
  %m5x3 = add i64 %m5x2, %c3
  %m5x4 = add i64 %m5x3, %c4
  %m5x5 = add i64 %m5x4, %c5
  call void @work(i64 %r5, i64 %m5x5)
  %stop5 = load i8, ptr %ip, align 1
  %done5 = icmp eq i8 %stop5, 0
  br i1 %done5, label %exit, label %latch5
latch5:
  %next5 = getelementptr i8, ptr %ip, i64 1
  %cur5 = load i64, ptr %next5, align 8
  br label %dispatch
h6:
  %m6x0 = add i64 %index, %c0
  %m6x1 = add i64 %m6x0, %c1
  %m6x2 = add i64 %m6x1, %c2
  %m6x3 = add i64 %m6x2, %c3
  %m6x4 = add i64 %m6x3, %c4
  %m6x5 = add i64 %m6x4, %c5
  call void @work(i64 %r6, i64 %m6x5)
  %stop6 = load i8, ptr %ip, align 1
  %done6 = icmp eq i8 %stop6, 0
  br i1 %done6, label %exit, label %latch6
latch6:
  %next6 = getelementptr i8, ptr %ip, i64 1
  %cur6 = load i64, ptr %next6, align 8
  br label %dispatch
h7:
  %m7x0 = add i64 %index, %c0
  %m7x1 = add i64 %m7x0, %c1
  %m7x2 = add i64 %m7x1, %c2
  %m7x3 = add i64 %m7x2, %c3
  %m7x4 = add i64 %m7x3, %c4
  %m7x5 = add i64 %m7x4, %c5
  call void @work(i64 %r7, i64 %m7x5)
  %stop7 = load i8, ptr %ip, align 1
  %done7 = icmp eq i8 %stop7, 0
  br i1 %done7, label %exit, label %latch7
latch7:
  %next7 = getelementptr i8, ptr %ip, i64 1
  %cur7 = load i64, ptr %next7, align 8
  br label %dispatch
exit:
  %out = phi i64 [ %c0, %h0 ], [ %c0, %h1 ], [ %c0, %h2 ], [ %c0, %h3 ], [ %c0, %h4 ], [ %c0, %h5 ], [ %c0, %h6 ], [ %c0, %h7 ]
  ret i64 %out
}

