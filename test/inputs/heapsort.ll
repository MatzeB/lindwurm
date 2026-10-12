; Heapsort over a malloc'd array, in the spirit of the Computer Language
; Benchmarks Game. Reduced by hand from clang -O2 output; the size comes from
; argv so nothing folds away at compile time.
;
; Does not compile yet: register allocation asserts that a value is live into
; a block with no register, stack slot, or rematerialization recipe. Kept here
; as the reproducer -- it parses and prints back unchanged.
@.str = private constant [31 x i8] c"sorted: %d first: %d last: %d\0A\00", align 1

define void @heapsort(i32 noundef %n, ptr noundef %a) {
entry:
  %shr = ashr i32 %n, 1
  %arrayidx3 = getelementptr inbounds i8, ptr %a, i64 4
  br label %for_cond

for_cond:
  %n_addr_0 = phi i32 [ %n, %entry ], [ %n_addr_1, %for_end ]
  %i_0 = phi i32 [ %shr, %entry ], [ %i_1, %for_end ]
  %cmp = icmp sgt i32 %i_0, 1
  br i1 %cmp, label %if_then, label %if_else

if_then:
  %dec = add nsw i32 %i_0, -1
  %idxprom = zext i32 %dec to i64
  %arrayidx = getelementptr inbounds i32, ptr %a, i64 %idxprom
  %u0 = load i32, ptr %arrayidx, align 4
  br label %if_end10

if_else:
  %idxprom1 = sext i32 %n_addr_0 to i64
  %arrayidx2 = getelementptr inbounds i32, ptr %a, i64 %idxprom1
  %u1 = load i32, ptr %arrayidx2, align 4
  %u2 = load i32, ptr %arrayidx3, align 4
  store i32 %u2, ptr %arrayidx2, align 4
  %dec6 = add i32 %n_addr_0, -1
  %cmp7 = icmp eq i32 %dec6, 1
  br i1 %cmp7, label %if_then8, label %if_end10

if_then8:
  store i32 %u1, ptr %arrayidx3, align 4
  ret void

if_end10:
  %n_addr_1 = phi i32 [ %n_addr_0, %if_then ], [ %dec6, %if_else ]
  %i_1 = phi i32 [ %dec, %if_then ], [ %i_0, %if_else ]
  %t_0 = phi i32 [ %u0, %if_then ], [ %u1, %if_else ]
  %add66 = shl i32 %i_1, 1
  %cmp1267 = icmp sgt i32 %add66, %n_addr_1
  br i1 %cmp1267, label %for_end, label %if_end14

if_end14:
  %add69 = phi i32 [ %add, %if_end28 ], [ %add66, %if_end10 ]
  %j_068 = phi i32 [ %k_0, %if_end28 ], [ %i_1, %if_end10 ]
  %cmp15 = icmp slt i32 %add69, %n_addr_1
  br i1 %cmp15, label %land_lhs_true, label %if_end23

land_lhs_true:
  %idxprom16 = sext i32 %add69 to i64
  %arrayidx17 = getelementptr inbounds i32, ptr %a, i64 %idxprom16
  %u3 = load i32, ptr %arrayidx17, align 4
  %add18 = add i32 %add69, 1
  %idxprom19 = sext i32 %add18 to i64
  %arrayidx20 = getelementptr inbounds i32, ptr %a, i64 %idxprom19
  %u4 = load i32, ptr %arrayidx20, align 4
  %cmp21 = icmp slt i32 %u3, %u4
  %spec_select = select i1 %cmp21, i32 %add18, i32 %add69
  br label %if_end23

if_end23:
  %k_0 = phi i32 [ %add69, %if_end14 ], [ %spec_select, %land_lhs_true ]
  %idxprom24 = sext i32 %k_0 to i64
  %arrayidx25 = getelementptr inbounds i32, ptr %a, i64 %idxprom24
  %u5 = load i32, ptr %arrayidx25, align 4
  %cmp26_not = icmp slt i32 %t_0, %u5
  br i1 %cmp26_not, label %if_end28, label %for_end

if_end28:
  %idxprom31 = sext i32 %j_068 to i64
  %arrayidx32 = getelementptr inbounds i32, ptr %a, i64 %idxprom31
  store i32 %u5, ptr %arrayidx32, align 4
  %add = shl i32 %k_0, 1
  %cmp12 = icmp sgt i32 %add, %n_addr_1
  br i1 %cmp12, label %for_end, label %if_end14

for_end:
  %j_0_lcssa = phi i32 [ %i_1, %if_end10 ], [ %j_068, %if_end23 ], [ %k_0, %if_end28 ]
  %idxprom33 = sext i32 %j_0_lcssa to i64
  %arrayidx34 = getelementptr inbounds i32, ptr %a, i64 %idxprom33
  store i32 %t_0, ptr %arrayidx34, align 4
  br label %for_cond
}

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
  %n_0 = phi i32 [ %call, %if_then ], [ 4000, %entry ]
  %conv = sext i32 %n_0 to i64
  %add = shl nsw i64 %conv, 2
  %shl = add nsw i64 %add, 4
  %call1 = tail call ptr @malloc(i64 noundef %shl)
  %cmp2_not50 = icmp slt i32 %n_0, 1
  br i1 %cmp2_not50, label %for_cond_cleanup, label %for_body_preheader

for_body_preheader:
  %u1 = add nuw i32 %n_0, 1
  %smax_cmp = icmp sgt i32 %u1, 2
  %smax = select i1 %smax_cmp, i32 %u1, i32 2
  %wide_trip_count = zext i32 %smax to i64
  br label %for_body

for_cond_cleanup:
  %shr_i = ashr i32 %n_0, 1
  %arrayidx3_i = getelementptr inbounds i8, ptr %call1, i64 4
  br label %for_cond_i

for_cond_i:
  %n_addr_0_i = phi i32 [ %n_0, %for_cond_cleanup ], [ %n_addr_1_i, %for_end_i ]
  %i_0_i = phi i32 [ %shr_i, %for_cond_cleanup ], [ %i_1_i, %for_end_i ]
  %cmp_i = icmp sgt i32 %i_0_i, 1
  br i1 %cmp_i, label %if_then_i, label %if_else_i

if_then_i:
  %dec_i = add nsw i32 %i_0_i, -1
  %idxprom_i = zext i32 %dec_i to i64
  %arrayidx_i = getelementptr inbounds i32, ptr %call1, i64 %idxprom_i
  %u2 = load i32, ptr %arrayidx_i, align 4
  br label %if_end10_i

if_else_i:
  %idxprom1_i = sext i32 %n_addr_0_i to i64
  %arrayidx2_i = getelementptr inbounds i32, ptr %call1, i64 %idxprom1_i
  %u3 = load i32, ptr %arrayidx2_i, align 4
  %u4 = load i32, ptr %arrayidx3_i, align 4
  store i32 %u4, ptr %arrayidx2_i, align 4
  %dec6_i = add i32 %n_addr_0_i, -1
  %cmp7_i = icmp eq i32 %dec6_i, 1
  br i1 %cmp7_i, label %heapsort_exit, label %if_end10_i

if_end10_i:
  %n_addr_1_i = phi i32 [ %n_addr_0_i, %if_then_i ], [ %dec6_i, %if_else_i ]
  %i_1_i = phi i32 [ %dec_i, %if_then_i ], [ %i_0_i, %if_else_i ]
  %t_0_i = phi i32 [ %u2, %if_then_i ], [ %u3, %if_else_i ]
  %add66_i = shl i32 %i_1_i, 1
  %cmp1267_i = icmp sgt i32 %add66_i, %n_addr_1_i
  br i1 %cmp1267_i, label %for_end_i, label %if_end14_i

if_end14_i:
  %add69_i = phi i32 [ %add_i, %if_end28_i ], [ %add66_i, %if_end10_i ]
  %j_068_i = phi i32 [ %k_0_i, %if_end28_i ], [ %i_1_i, %if_end10_i ]
  %cmp15_i = icmp slt i32 %add69_i, %n_addr_1_i
  br i1 %cmp15_i, label %land_lhs_true_i, label %if_end23_i

land_lhs_true_i:
  %idxprom16_i = sext i32 %add69_i to i64
  %arrayidx17_i = getelementptr inbounds i32, ptr %call1, i64 %idxprom16_i
  %u5 = load i32, ptr %arrayidx17_i, align 4
  %add18_i = add i32 %add69_i, 1
  %idxprom19_i = sext i32 %add18_i to i64
  %arrayidx20_i = getelementptr inbounds i32, ptr %call1, i64 %idxprom19_i
  %u6 = load i32, ptr %arrayidx20_i, align 4
  %cmp21_i = icmp slt i32 %u5, %u6
  %spec_select_i = select i1 %cmp21_i, i32 %add18_i, i32 %add69_i
  br label %if_end23_i

if_end23_i:
  %k_0_i = phi i32 [ %add69_i, %if_end14_i ], [ %spec_select_i, %land_lhs_true_i ]
  %idxprom24_i = sext i32 %k_0_i to i64
  %arrayidx25_i = getelementptr inbounds i32, ptr %call1, i64 %idxprom24_i
  %u7 = load i32, ptr %arrayidx25_i, align 4
  %cmp26_not_i = icmp slt i32 %t_0_i, %u7
  br i1 %cmp26_not_i, label %if_end28_i, label %for_end_i

if_end28_i:
  %idxprom31_i = sext i32 %j_068_i to i64
  %arrayidx32_i = getelementptr inbounds i32, ptr %call1, i64 %idxprom31_i
  store i32 %u7, ptr %arrayidx32_i, align 4
  %add_i = shl i32 %k_0_i, 1
  %cmp12_i = icmp sgt i32 %add_i, %n_addr_1_i
  br i1 %cmp12_i, label %for_end_i, label %if_end14_i

for_end_i:
  %j_0_lcssa_i = phi i32 [ %i_1_i, %if_end10_i ], [ %k_0_i, %if_end28_i ], [ %j_068_i, %if_end23_i ]
  %idxprom33_i = sext i32 %j_0_lcssa_i to i64
  %arrayidx34_i = getelementptr inbounds i32, ptr %call1, i64 %idxprom33_i
  store i32 %t_0_i, ptr %arrayidx34_i, align 4
  br label %for_cond_i

heapsort_exit:
  store i32 %u3, ptr %arrayidx3_i, align 4
  %cmp10_not53 = icmp slt i32 %n_0, 2
  br i1 %cmp10_not53, label %for_cond_cleanup12, label %for_body13_preheader

for_body13_preheader:
  %u8 = add nuw i32 %n_0, 1
  %smax61_cmp = icmp sgt i32 %u8, 3
  %smax61 = select i1 %smax61_cmp, i32 %u8, i32 3
  %wide_trip_count62 = zext i32 %smax61 to i64
  br label %for_body13

for_body:
  %indvars_iv = phi i64 [ 1, %for_body_preheader ], [ %indvars_iv_next, %while_end ]
  %x_051 = phi i32 [ 1, %for_body_preheader ], [ %x_1, %while_end ]
  %add4 = add i32 %x_051, 7919
  br label %while_cond

while_cond:
  %x_1 = phi i32 [ %add4, %for_body ], [ %sub, %while_cond ]
  %cmp5_not = icmp slt i32 %x_1, %n_0
  %sub = sub i32 %x_1, %n_0
  br i1 %cmp5_not, label %while_end, label %while_cond

while_end:
  %arrayidx7 = getelementptr inbounds i32, ptr %call1, i64 %indvars_iv
  store i32 %x_1, ptr %arrayidx7, align 4
  %indvars_iv_next = add nuw nsw i64 %indvars_iv, 1
  %exitcond = icmp eq i64 %indvars_iv_next, %wide_trip_count
  br i1 %exitcond, label %for_cond_cleanup, label %for_body

for_cond_cleanup12:
  %ok_0_lcssa = phi i32 [ 1, %heapsort_exit ], [ %spec_select, %for_body13 ]
  %arrayidx28 = getelementptr inbounds i32, ptr %call1, i64 %conv
  %u9 = load i32, ptr %arrayidx28, align 4
  %call29 = tail call i32 (ptr, ...) @printf(ptr noundef nonnull @.str, i32 noundef %ok_0_lcssa, i32 noundef %u3, i32 noundef %u9)
  tail call void @free(ptr noundef nonnull %call1)
  ret i32 0

for_body13:
  %u10 = phi i32 [ %u3, %for_body13_preheader ], [ %u11, %for_body13 ]
  %indvars_iv57 = phi i64 [ 2, %for_body13_preheader ], [ %indvars_iv_next58, %for_body13 ]
  %ok_054 = phi i32 [ 1, %for_body13_preheader ], [ %spec_select, %for_body13 ]
  %arrayidx18 = getelementptr inbounds i32, ptr %call1, i64 %indvars_iv57
  %u11 = load i32, ptr %arrayidx18, align 4
  %cmp19 = icmp sgt i32 %u10, %u11
  %spec_select = select i1 %cmp19, i32 0, i32 %ok_054
  %indvars_iv_next58 = add nuw nsw i64 %indvars_iv57, 1
  %exitcond63 = icmp eq i64 %indvars_iv_next58, %wide_trip_count62
  br i1 %exitcond63, label %for_cond_cleanup12, label %for_body13
}

declare i32 @atoi(ptr noundef)

declare ptr @malloc(i64 noundef)

declare i32 @printf(ptr noundef, ...)

declare void @free(ptr noundef)

