; Takeuchi, after the Computer Language Benchmarks Game "recursive".
; Reduced by hand from clang -O2 output; the bounds come from argv so nothing
; folds away at compile time.
;
; The heaviest register pressure in the test set: four recursive call sites,
; three of them nested inside the arguments of the fourth, so all three
; parameters stay live across calls that need the registers themselves.
@.str = private constant [19 x i8] c"Tak(%d,%d,%d): %d\0A\00", align 1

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
  %add = add i32 %n_0, 14
  %add1 = add i32 %n_0, 7
  %call4 = tail call i32 @tak(i32 noundef %add, i32 noundef %add1, i32 noundef %n_0)
  %call5 = tail call i32 (ptr, ...) @printf(ptr noundef nonnull @.str, i32 noundef %add, i32 noundef %add1, i32 noundef %n_0, i32 noundef %call4)
  ret i32 0
}

declare i32 @atoi(ptr noundef)

declare i32 @printf(ptr noundef, ...)

define internal i32 @tak(i32 noundef %x, i32 noundef %y, i32 noundef %z) {
entry:
  %cmp_not15 = icmp slt i32 %y, %x
  br i1 %cmp_not15, label %if_end, label %return

if_end:
  %z_tr18 = phi i32 [ %call4, %if_end ], [ %z, %entry ]
  %y_tr17 = phi i32 [ %call2, %if_end ], [ %y, %entry ]
  %x_tr16 = phi i32 [ %call, %if_end ], [ %x, %entry ]
  %sub = add nsw i32 %x_tr16, -1
  %call = tail call i32 @tak(i32 noundef %sub, i32 noundef %y_tr17, i32 noundef %z_tr18)
  %sub1 = add i32 %y_tr17, -1
  %call2 = tail call i32 @tak(i32 noundef %sub1, i32 noundef %z_tr18, i32 noundef %x_tr16)
  %sub3 = add i32 %z_tr18, -1
  %call4 = tail call i32 @tak(i32 noundef %sub3, i32 noundef %x_tr16, i32 noundef %y_tr17)
  %cmp_not = icmp slt i32 %call2, %call
  br i1 %cmp_not, label %if_end, label %return

return:
  %z_tr_lcssa = phi i32 [ %z, %entry ], [ %call4, %if_end ]
  ret i32 %z_tr_lcssa
}
