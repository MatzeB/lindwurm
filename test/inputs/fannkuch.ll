; fannkuch-redux, after the Computer Language Benchmarks Game.
; Reduced by hand from clang -O1 output; the bound comes from argv so nothing
; folds away at compile time. Prints the checksum, then Pfannkuchen(n).
;
; Does not compile yet: the scheduler cannot order one block where an ADD32rr
; falls between a CMP32ri and the JCC_1 reading its flags. Kept here as the
; input that wants that fixed -- it parses and prints back unchanged.
@.str = private constant [22 x i8] c"Pfannkuchen(%d) = %d\0A\00", align 1
@.str.1 = private constant [4 x i8] c"%d\0A\00", align 1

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
  %conv_i = sext i32 %n_0 to i64
  %shl_i = shl nsw i64 %conv_i, 2
  %call_i = tail call ptr @malloc(i64 noundef %shl_i)
  %call1_i = tail call ptr @malloc(i64 noundef %shl_i)
  %call2_i = tail call ptr @malloc(i64 noundef %shl_i)
  %cmp158_i = icmp sgt i32 %n_0, 0
  br i1 %cmp158_i, label %for_body_preheader_i, label %for_cond4_preheader_i

for_body_preheader_i:
  %wide_trip_count_i = zext i32 %n_0 to i64
  br label %for_body_i

for_cond4_preheader_i:
  %wide_trip_count177_i = zext i32 %n_0 to i64
  br label %for_cond4_i

for_body_i:
  %indvars_iv_i = phi i64 [ 0, %for_body_preheader_i ], [ %indvars_iv_next_i, %for_body_i ]
  %arrayidx_i = getelementptr inbounds i32, ptr %call1_i, i64 %indvars_iv_i
  %u1 = trunc i64 %indvars_iv_i to i32
  store i32 %u1, ptr %arrayidx_i, align 4
  %indvars_iv_next_i = add nuw nsw i64 %indvars_iv_i, 1
  %exitcond_not_i = icmp eq i64 %indvars_iv_next_i, %wide_trip_count_i
  br i1 %exitcond_not_i, label %for_cond4_preheader_i, label %for_body_i

for_cond4_i:
  %r_0_i = phi i32 [ %r_4_i, %cleanup84_i ], [ %n_0, %for_cond4_preheader_i ]
  %checksum_0_i = phi i32 [ %checksum_1_i, %cleanup84_i ], [ 0, %for_cond4_preheader_i ]
  %parity_0_i = phi i32 [ %parity_1_i, %cleanup84_i ], [ 0, %for_cond4_preheader_i ]
  %maxflips_0_i = phi i32 [ %spec_select_i, %cleanup84_i ], [ 0, %for_cond4_preheader_i ]
  %retval_0_i = phi i32 [ %retval_1_i, %cleanup84_i ], [ 0, %for_cond4_preheader_i ]
  %cmp5_not160_i = icmp eq i32 %r_0_i, 1
  br i1 %cmp5_not160_i, label %for_cond9_preheader_i, label %while_body_i

for_cond9_preheader_i:
  br i1 %cmp158_i, label %for_body12_i, label %while_cond20_preheader_i

while_body_i:
  %r_1161_i = phi i32 [ %sub_i, %while_body_i ], [ %r_0_i, %for_cond4_i ]
  %sub_i = add i32 %r_1161_i, -1
  %idxprom7_i = sext i32 %sub_i to i64
  %arrayidx8_i = getelementptr inbounds i32, ptr %call2_i, i64 %idxprom7_i
  store i32 %r_1161_i, ptr %arrayidx8_i, align 4
  %cmp5_not_i = icmp eq i32 %sub_i, 1
  br i1 %cmp5_not_i, label %for_cond9_preheader_i, label %while_body_i

while_cond20_preheader_i:
  %u2 = load i32, ptr %call_i, align 4
  %cmp22_not166_i = icmp eq i32 %u2, 0
  br i1 %cmp22_not166_i, label %while_end43_i, label %while_body24_i

for_body12_i:
  %indvars_iv174_i = phi i64 [ %indvars_iv_next175_i, %for_body12_i ], [ 0, %for_cond9_preheader_i ]
  %arrayidx14_i = getelementptr inbounds i32, ptr %call1_i, i64 %indvars_iv174_i
  %u3 = load i32, ptr %arrayidx14_i, align 4
  %arrayidx16_i = getelementptr inbounds i32, ptr %call_i, i64 %indvars_iv174_i
  store i32 %u3, ptr %arrayidx16_i, align 4
  %indvars_iv_next175_i = add nuw nsw i64 %indvars_iv174_i, 1
  %exitcond178_not_i = icmp eq i64 %indvars_iv_next175_i, %wide_trip_count177_i
  br i1 %exitcond178_not_i, label %while_cond20_preheader_i, label %for_body12_i

while_body24_i:
  %u4 = phi i32 [ %u8, %for_end41_i ], [ %u2, %while_cond20_preheader_i ]
  %flips_0167_i = phi i32 [ %inc42_i, %for_end41_i ], [ 0, %while_cond20_preheader_i ]
  %add_i = add i32 %u4, 1
  %shr_i = ashr i32 %add_i, 1
  %cmp26164_i = icmp sgt i32 %shr_i, 0
  br i1 %cmp26164_i, label %for_body28_preheader_i, label %for_end41_i

for_body28_preheader_i:
  %wide_trip_count182_i = zext i32 %shr_i to i64
  br label %for_body28_i

for_body28_i:
  %indvars_iv179_i = phi i64 [ 0, %for_body28_preheader_i ], [ %indvars_iv_next180_i, %for_body28_i ]
  %arrayidx30_i = getelementptr inbounds i32, ptr %call_i, i64 %indvars_iv179_i
  %u5 = load i32, ptr %arrayidx30_i, align 4
  %u6 = trunc i64 %indvars_iv179_i to i32
  %sub31_i = sub i32 %u4, %u6
  %idxprom32_i = sext i32 %sub31_i to i64
  %arrayidx33_i = getelementptr inbounds i32, ptr %call_i, i64 %idxprom32_i
  %u7 = load i32, ptr %arrayidx33_i, align 4
  store i32 %u7, ptr %arrayidx30_i, align 4
  store i32 %u5, ptr %arrayidx33_i, align 4
  %indvars_iv_next180_i = add nuw nsw i64 %indvars_iv179_i, 1
  %exitcond183_not_i = icmp eq i64 %indvars_iv_next180_i, %wide_trip_count182_i
  br i1 %exitcond183_not_i, label %for_end41_i, label %for_body28_i

for_end41_i:
  %inc42_i = add i32 %flips_0167_i, 1
  %u8 = load i32, ptr %call_i, align 4
  %cmp22_not_i = icmp eq i32 %u8, 0
  br i1 %cmp22_not_i, label %while_end43_i, label %while_body24_i

while_end43_i:
  %flips_0_lcssa_i = phi i32 [ 0, %while_cond20_preheader_i ], [ %inc42_i, %for_end41_i ]
  %spec_select_i_cmp = icmp sgt i32 %flips_0_lcssa_i, %maxflips_0_i
  %spec_select_i = select i1 %spec_select_i_cmp, i32 %flips_0_lcssa_i, i32 %maxflips_0_i
  %cmp46_i = icmp eq i32 %parity_0_i, 0
  %u9 = sub i32 0, %flips_0_lcssa_i
  %checksum_1_p_i = select i1 %cmp46_i, i32 %flips_0_lcssa_i, i32 %u9
  %checksum_1_i = add i32 %checksum_1_p_i, %checksum_0_i
  br label %for_cond52_i

for_cond52_i:
  %r_2_i = phi i32 [ 1, %while_end43_i ], [ %r_3_i, %while_end69_i ]
  %cmp53_not_i = icmp eq i32 %r_2_i, %n_0
  br i1 %cmp53_not_i, label %if_then55_i, label %if_end57_i

if_then55_i:
  %call56_i = tail call i32 (ptr, ...) @printf(ptr noundef nonnull @.str.1, i32 noundef %checksum_1_i)
  tail call void @free(ptr noundef nonnull %call_i)
  tail call void @free(ptr noundef %call1_i)
  tail call void @free(ptr noundef %call2_i)
  br label %cleanup84_i

if_end57_i:
  %u10 = load i32, ptr %call1_i, align 4
  %cmp60168_i = icmp sgt i32 %r_2_i, 0
  br i1 %cmp60168_i, label %while_body62_preheader_i, label %while_end69_i

while_body62_preheader_i:
  %wide_trip_count187_i = zext i32 %r_2_i to i64
  br label %while_body62_i

while_body62_i:
  %indvars_iv184_i = phi i64 [ 0, %while_body62_preheader_i ], [ %indvars_iv_next185_i, %while_body62_i ]
  %indvars_iv_next185_i = add nuw nsw i64 %indvars_iv184_i, 1
  %arrayidx65_i = getelementptr inbounds i32, ptr %call1_i, i64 %indvars_iv_next185_i
  %u11 = load i32, ptr %arrayidx65_i, align 4
  %arrayidx67_i = getelementptr inbounds i32, ptr %call1_i, i64 %indvars_iv184_i
  store i32 %u11, ptr %arrayidx67_i, align 4
  %exitcond188_not_i = icmp eq i64 %indvars_iv_next185_i, %wide_trip_count187_i
  br i1 %exitcond188_not_i, label %while_end69_i, label %while_body62_i

while_end69_i:
  %idxprom70_i = sext i32 %r_2_i to i64
  %arrayidx71_i = getelementptr inbounds i32, ptr %call1_i, i64 %idxprom70_i
  store i32 %u10, ptr %arrayidx71_i, align 4
  %arrayidx73_i = getelementptr inbounds i32, ptr %call2_i, i64 %idxprom70_i
  %u12 = load i32, ptr %arrayidx73_i, align 4
  %dec74_i = add i32 %u12, -1
  store i32 %dec74_i, ptr %arrayidx73_i, align 4
  %cmp77_i = icmp slt i32 %dec74_i, 1
  %inc81_i = select i1 %cmp77_i, i32 1, i32 0
  %r_3_i = add i32 %r_2_i, %inc81_i
  br i1 %cmp77_i, label %for_cond52_i, label %for_end82_i

for_end82_i:
  %sub83_i = sub i32 1, %parity_0_i
  br label %cleanup84_i

cleanup84_i:
  %r_4_i = phi i32 [ %n_0, %if_then55_i ], [ %r_3_i, %for_end82_i ]
  %parity_1_i = phi i32 [ %parity_0_i, %if_then55_i ], [ %sub83_i, %for_end82_i ]
  %retval_1_i = phi i32 [ %spec_select_i, %if_then55_i ], [ %retval_0_i, %for_end82_i ]
  br i1 %cmp53_not_i, label %fannkuch_exit, label %for_cond4_i

fannkuch_exit:
  %call2 = tail call i32 (ptr, ...) @printf(ptr noundef nonnull @.str, i32 noundef %n_0, i32 noundef %retval_1_i)
  ret i32 0
}

declare i32 @atoi(ptr noundef)

declare i32 @printf(ptr noundef, ...)

declare ptr @malloc(i64 noundef)

declare void @free(ptr noundef)

