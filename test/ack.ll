; Ackermann, after the Computer Language Benchmarks Game "recursive".
; Reduced by hand from clang -O2 output; the bound comes from argv so nothing
; folds away at compile time.
;
; Two recursive call sites, one of them supplying the argument of the other,
; so a call result has to survive a call.
@.str = private constant [15 x i8] c"Ack(3,%d): %d\0A\00", align 1

define i32 @main(i32 noundef %argc, ptr noundef readonly %argv) {
entry:
  %cmp = icmp eq i32 %argc, 2
  br i1 %cmp, label %if_then, label %if_end

if_then:
  %arrayidx = getelementptr inbounds i8, ptr %argv, i64 8
  %u0 = load ptr, ptr %arrayidx, align 8
  %call = tail call i32 @atoi(ptr noundef %u0)
  br label %if_end

if_end:
  %n_0 = phi i32 [ %call, %if_then ], [ 7, %entry ]
  %call1 = tail call i32 @ack(i32 noundef 3, i32 noundef %n_0)
  %call2 = tail call i32 (ptr, ...) @printf(ptr noundef nonnull @.str, i32 noundef %n_0, i32 noundef %call1)
  ret i32 0
}

declare i32 @atoi(ptr noundef)

declare i32 @printf(ptr noundef, ...)

define internal i32 @ack(i32 noundef %m, i32 noundef %n) {
entry:
  %cmp13 = icmp eq i32 %m, 0
  br i1 %cmp13, label %if_then, label %if_end

if_then:
  %n_tr_lcssa = phi i32 [ %n, %entry ], [ %n_tr_be, %tailrecurse_backedge ]
  %add = add i32 %n_tr_lcssa, 1
  ret i32 %add

if_end:
  %n_tr15 = phi i32 [ %n_tr_be, %tailrecurse_backedge ], [ %n, %entry ]
  %m_tr14 = phi i32 [ %m_tr_be, %tailrecurse_backedge ], [ %m, %entry ]
  %cmp1 = icmp eq i32 %n_tr15, 0
  br i1 %cmp1, label %tailrecurse_backedge, label %if_end3

tailrecurse_backedge:
  %n_tr_be = phi i32 [ %call6, %if_end3 ], [ 1, %if_end ]
  %m_tr_be = add nsw i32 %m_tr14, -1
  %cmp = icmp eq i32 %m_tr_be, 0
  br i1 %cmp, label %if_then, label %if_end

if_end3:
  %sub5 = add i32 %n_tr15, -1
  %call6 = tail call i32 @ack(i32 noundef %m_tr14, i32 noundef %sub5)
  br label %tailrecurse_backedge
}
