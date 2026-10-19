declare void @consume(i64)
define i32 @search(i32 noundef %n, i1 %match) {
entry:
 %wide = zext i32 %n to i64
 br label %loop
loop:
 %i = phi i64 [%wide, %entry], [%next, %body]
 %test_value = trunc i64 %i to i32
 %positive = icmp sgt i32 %test_value, 0
 %exit_value = trunc i64 %i to i32
 br i1 %positive, label %body, label %empty
body:
 %next = add nsw i64 %i, -1
 call void @consume(i64 %next)
 %back = add i64 %next, 1
 %found_value = trunc i64 %back to i32
 br i1 %match, label %found, label %loop
found:
 br label %join
empty:
 br label %join
join:
 %value = phi i32 [%found_value, %found], [%exit_value, %empty]
 ret i32 %value
}
