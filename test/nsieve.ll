; Sieve of Eratosthenes, after the Computer Language Benchmarks Game.
; Reduced by hand from clang -O2 output. Counts primes below a bound taken
; from argv, so nothing here folds away at compile time.
;
; Kept inside what the backend selects: no mul/div, no and/or/xor, no switch,
; no alloca, and flags consumed in the block that defines them.
@.str = private constant [21 x i8] c"Primes up to %d: %d\0A\00", align 1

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
  %m_0 = phi i32 [ %call, %if_then ], [ 20000, %entry ]
  %conv_i = sext i32 %m_0 to i64
  %shl_i = shl nsw i64 %conv_i, 2
  %call_i = tail call ptr @malloc(i64 noundef %shl_i)
  %cmp40_i = icmp sgt i32 %m_0, 0
  br i1 %cmp40_i, label %for_body_preheader_i, label %nsieve_exit

for_body_preheader_i:
  %wide_trip_count_i = zext i32 %m_0 to i64
  br label %for_body_i

for_cond2_preheader_i:
  %cmp344_i = icmp ugt i32 %m_0, 2
  br i1 %cmp344_i, label %for_body5_i, label %nsieve_exit

for_body_i:
  %indvars_iv_i = phi i64 [ 0, %for_body_preheader_i ], [ %indvars_iv_next_i, %for_body_i ]
  %arrayidx_i = getelementptr inbounds i32, ptr %call_i, i64 %indvars_iv_i
  store i32 1, ptr %arrayidx_i, align 4
  %indvars_iv_next_i = add nuw nsw i64 %indvars_iv_i, 1
  %exitcond_not_i = icmp eq i64 %indvars_iv_next_i, %wide_trip_count_i
  br i1 %exitcond_not_i, label %for_cond2_preheader_i, label %for_body_i

for_body5_i:
  %indvars_iv49_i = phi i64 [ %indvars_iv_next50_i, %for_inc20_i ], [ 2, %for_cond2_preheader_i ]
  %count_045_i = phi i32 [ %count_1_i, %for_inc20_i ], [ 0, %for_cond2_preheader_i ]
  %arrayidx7_i = getelementptr inbounds i32, ptr %call_i, i64 %indvars_iv49_i
  %u1 = load i32, ptr %arrayidx7_i, align 4
  %cmp8_not_i = icmp eq i32 %u1, 0
  br i1 %cmp8_not_i, label %for_inc20_i, label %if_then_i

if_then_i:
  %indvars_iv49_tr_i = trunc i64 %indvars_iv49_i to i32
  %u2 = shl i32 %indvars_iv49_tr_i, 1
  %cmp1142_i = icmp slt i32 %u2, %m_0
  br i1 %cmp1142_i, label %for_body13_i, label %for_end18_i

for_body13_i:
  %j_043_i = phi i32 [ %add17_i, %for_body13_i ], [ %u2, %if_then_i ]
  %idxprom14_i = sext i32 %j_043_i to i64
  %arrayidx15_i = getelementptr inbounds i32, ptr %call_i, i64 %idxprom14_i
  store i32 0, ptr %arrayidx15_i, align 4
  %add17_i = add i32 %j_043_i, %indvars_iv49_tr_i
  %cmp11_i = icmp slt i32 %add17_i, %m_0
  br i1 %cmp11_i, label %for_body13_i, label %for_end18_i

for_end18_i:
  %inc19_i = add i32 %count_045_i, 1
  br label %for_inc20_i

for_inc20_i:
  %count_1_i = phi i32 [ %inc19_i, %for_end18_i ], [ %count_045_i, %for_body5_i ]
  %indvars_iv_next50_i = add nuw nsw i64 %indvars_iv49_i, 1
  %exitcond54_not_i = icmp eq i64 %indvars_iv_next50_i, %wide_trip_count_i
  br i1 %exitcond54_not_i, label %nsieve_exit, label %for_body5_i

nsieve_exit:
  %count_0_lcssa_i = phi i32 [ 0, %for_cond2_preheader_i ], [ 0, %if_end ], [ %count_1_i, %for_inc20_i ]
  tail call void @free(ptr noundef %call_i)
  %call2 = tail call i32 (ptr, ...) @printf(ptr noundef nonnull @.str, i32 noundef %m_0, i32 noundef %count_0_lcssa_i)
  ret i32 0
}

declare i32 @atoi(ptr noundef)

declare i32 @printf(ptr noundef, ...)

declare ptr @malloc(i64 noundef)

declare void @free(ptr noundef)
