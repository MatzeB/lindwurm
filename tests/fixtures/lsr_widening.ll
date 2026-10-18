declare void @take8(i8)
declare void @take64(i64)

define i64 @shared(i8 %start, i1 %again) {
entry:
  %wide_start = zext i8 %start to i64
  br label %loop
loop:
  %n = phi i8 [ %start, %entry ], [ %n_next, %loop ]
  %w = phi i64 [ %wide_start, %entry ], [ %w_next, %loop ]
  %small = mul i8 %n, 4
  %large = mul i64 %w, 4
  %truncated = trunc i64 %w to i8
  call void @take8(i8 %n)
  call void @take8(i8 %small)
  call void @take8(i8 %truncated)
  call void @take64(i64 %w)
  call void @take64(i64 %large)
  %n_next = add i8 %n, 1
  %w_next = add i64 %w, 1
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %large
}

define void @unshared(i8 %start, i64 %other, i1 %again) {
entry:
  br label %loop
loop:
  %n = phi i8 [ %start, %entry ], [ %n_next, %loop ]
  %w = phi i64 [ %other, %entry ], [ %w_next, %loop ]
  call void @take8(i8 %n)
  call void @take64(i64 %w)
  %n_next = add i8 %n, 3
  %w_next = add i64 %w, 7
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
