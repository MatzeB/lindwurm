; Fibonacci, after the Computer Language Benchmarks Game "recursive".
; Reduced by hand from clang -O2 output; the bound comes from argv so nothing
; folds away at compile time.
;
; Clang leaves one call recursive and turns the other into an accumulator
; loop, so this mixes a loop-carried value with a value live across a call.
@.str = private constant [13 x i8] c"Fib(%d): %d\0A\00", align 1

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
  %n_0 = phi i32 [ %call, %if_then ], [ 30, %entry ]
  %call1 = tail call i32 @fib(i32 noundef %n_0)
  %call2 = tail call i32 (ptr, ...) @printf(ptr noundef nonnull @.str, i32 noundef %n_0, i32 noundef %call1)
  ret i32 0
}

declare i32 @atoi(ptr noundef)

declare i32 @printf(ptr noundef, ...)

define internal i32 @fib(i32 noundef %n) {
entry:
  %cmp5 = icmp slt i32 %n, 2
  br i1 %cmp5, label %return, label %if_end

if_end:
  %n_tr7 = phi i32 [ %sub1, %if_end ], [ %n, %entry ]
  %accumulator_tr6 = phi i32 [ %add, %if_end ], [ 0, %entry ]
  %sub = add nsw i32 %n_tr7, -2
  %call = tail call i32 @fib(i32 noundef %sub)
  %sub1 = add nsw i32 %n_tr7, -1
  %add = add i32 %call, %accumulator_tr6
  %cmp = icmp ult i32 %n_tr7, 3
  br i1 %cmp, label %return_loopexit, label %if_end

return_loopexit:
  %u0 = add i32 %add, 1
  br label %return

return:
  %accumulator_tr_lcssa = phi i32 [ 1, %entry ], [ %u0, %return_loopexit ]
  ret i32 %accumulator_tr_lcssa
}
