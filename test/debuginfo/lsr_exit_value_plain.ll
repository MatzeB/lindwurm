target triple = "x86_64-unknown-linux-gnu"

; The remainder loop in front of an unrolled one (sqlite3VdbeSetNumCols):
; its count-down counter %left is read by its update, the exit phi and
; debug records only. Strength reduction rewrites the exit value from the
; trip count and the counter dies, with -g as without
; (lsr_exit_value_debug.ll is this module with debug information).
define void @mark_records(ptr %records, ptr %owner, i32 %n) {
entry:
  %any = icmp sgt i32 %n, 0
  br i1 %any, label %prologue, label %done

prologue:
  %extra = and i32 %n, 7
  %none = icmp eq i32 %extra, 0
  br i1 %none, label %main.entry, label %remainder

remainder:
  %left = phi i32 [ %left.next, %remainder ], [ %n, %prologue ]
  %p = phi ptr [ %p.next, %remainder ], [ %records, %prologue ]
  %k = phi i32 [ %k.next, %remainder ], [ 0, %prologue ]
  %left.next = add nsw i32 %left, -1
  %flags = getelementptr inbounds nuw i8, ptr %p, i64 36
  store i16 1, ptr %flags, align 4
  %field = getelementptr inbounds nuw i8, ptr %p, i64 16
  store ptr %owner, ptr %field, align 8
  %p.next = getelementptr inbounds nuw i8, ptr %p, i64 48
  %k.next = add i32 %k, 1
  %finished = icmp eq i32 %k.next, %extra
  br i1 %finished, label %main.entry, label %remainder

main.entry:
  %count = phi i32 [ %n, %prologue ], [ %left.next, %remainder ]
  %start = phi ptr [ %records, %prologue ], [ %p.next, %remainder ]
  %short = icmp ult i32 %n, 8
  br i1 %short, label %done, label %main

main:
  %m = phi i32 [ %m.next, %main ], [ %count, %main.entry ]
  %q = phi ptr [ %q.next, %main ], [ %start, %main.entry ]
  %flags0 = getelementptr inbounds nuw i8, ptr %q, i64 36
  store i16 1, ptr %flags0, align 4
  %field0 = getelementptr inbounds nuw i8, ptr %q, i64 16
  store ptr %owner, ptr %field0, align 8
  %flags1 = getelementptr inbounds nuw i8, ptr %q, i64 84
  store i16 1, ptr %flags1, align 4
  %field1 = getelementptr inbounds nuw i8, ptr %q, i64 64
  store ptr %owner, ptr %field1, align 8
  %m.next = add nsw i32 %m, -8
  %q.next = getelementptr inbounds nuw i8, ptr %q, i64 384
  %again = icmp sgt i32 %m, 8
  br i1 %again, label %main, label %done

done:
  ret void
}
