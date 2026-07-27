; binary-trees, after the Computer Language Benchmarks Game. Reduced by hand
; from clang -O2 output; the depth comes from argv so nothing folds away at
; compile time. Nodes are two-pointer cells, so every field access is a plain
; pointer-sized getelementptr.
;
; Does not compile yet: instruction selection has no pattern for a null
; pointer constant. Kept here as the reproducer -- it parses and prints back
; unchanged.
@.str = private constant [12 x i8] c"check: %ld\0A\00", align 1

define i32 @main(i32 noundef %argc, ptr noundef readonly %argv) {
entry:
  %cmp = icmp eq i32 %argc, 2
  br i1 %cmp, label %if_end, label %for_body_preheader

if_end:
  %arrayidx = getelementptr inbounds i8, ptr %argv, i64 8
  %u0 = load ptr, ptr %arrayidx, align 8
  %call = tail call i32 @atoi(ptr noundef %u0)
  %cmp1_not10 = icmp slt i32 %call, 4
  br i1 %cmp1_not10, label %for_cond_cleanup, label %for_body_preheader

for_body_preheader:
  %maxdepth_015 = phi i32 [ %call, %if_end ], [ 12, %entry ]
  br label %for_body

for_cond_cleanup:
  %total_0_lcssa = phi i64 [ 0, %if_end ], [ %add, %for_body ]
  %call5 = tail call i32 (ptr, ...) @printf(ptr noundef nonnull @.str, i64 noundef %total_0_lcssa)
  ret i32 0

for_body:
  %depth_012 = phi i32 [ %add4, %for_body ], [ 4, %for_body_preheader ]
  %total_011 = phi i64 [ %add, %for_body ], [ 0, %for_body_preheader ]
  %call2 = tail call ptr @bottom_up_tree(i32 noundef %depth_012)
  %call3 = tail call i64 @item_check(ptr noundef %call2)
  %add = add i64 %call3, %total_011
  tail call void @delete_tree(ptr noundef %call2)
  %add4 = add i32 %depth_012, 2
  %cmp1_not = icmp sgt i32 %add4, %maxdepth_015
  br i1 %cmp1_not, label %for_cond_cleanup, label %for_body
}

declare i32 @atoi(ptr noundef)

define internal ptr @bottom_up_tree(i32 noundef %depth) {
entry:
  %cmp = icmp sgt i32 %depth, 0
  br i1 %cmp, label %if_then, label %common_ret

common_ret:
  %sink9 = phi ptr [ %call, %if_then ], [ null, %entry ]
  %sink = phi ptr [ %call2, %if_then ], [ null, %entry ]
  %call_i7 = tail call ptr @malloc(i64 noundef 16)
  store ptr %sink9, ptr %call_i7, align 8
  %arrayidx1_i8 = getelementptr inbounds i8, ptr %call_i7, i64 8
  store ptr %sink, ptr %arrayidx1_i8, align 8
  ret ptr %call_i7

if_then:
  %sub = add nsw i32 %depth, -1
  %call = tail call ptr @bottom_up_tree(i32 noundef %sub)
  %call2 = tail call ptr @bottom_up_tree(i32 noundef %sub)
  br label %common_ret
}

define internal i64 @item_check(ptr noundef readonly %tree) {
entry:
  %u0 = load ptr, ptr %tree, align 8
  %cmp7 = icmp eq ptr %u0, null
  br i1 %cmp7, label %return, label %if_end

if_end:
  %u1 = phi ptr [ %u3, %if_end ], [ %u0, %entry ]
  %tree_tr9 = phi ptr [ %u2, %if_end ], [ %tree, %entry ]
  %accumulator_tr8 = phi i64 [ %add4, %if_end ], [ 0, %entry ]
  %call = tail call i64 @item_check(ptr noundef nonnull %u1)
  %arrayidx2 = getelementptr inbounds i8, ptr %tree_tr9, i64 8
  %u2 = load ptr, ptr %arrayidx2, align 8
  %add = add i64 %accumulator_tr8, 1
  %add4 = add i64 %add, %call
  %u3 = load ptr, ptr %u2, align 8
  %cmp = icmp eq ptr %u3, null
  br i1 %cmp, label %return_loopexit, label %if_end

return_loopexit:
  %u4 = add i64 %add4, 1
  br label %return

return:
  %accumulator_tr_lcssa = phi i64 [ 1, %entry ], [ %u4, %return_loopexit ]
  ret i64 %accumulator_tr_lcssa
}

define internal void @delete_tree(ptr noundef %tree) {
entry:
  %u0 = load ptr, ptr %tree, align 8
  %cmp_not = icmp eq ptr %u0, null
  br i1 %cmp_not, label %if_end, label %if_then

if_then:
  tail call void @delete_tree(ptr noundef nonnull %u0)
  %arrayidx2 = getelementptr inbounds i8, ptr %tree, i64 8
  %u1 = load ptr, ptr %arrayidx2, align 8
  tail call void @delete_tree(ptr noundef %u1)
  br label %if_end

if_end:
  tail call void @free(ptr noundef nonnull %tree)
  ret void
}

declare i32 @printf(ptr noundef, ...)

declare ptr @malloc(i64 noundef)

declare void @free(ptr noundef)
