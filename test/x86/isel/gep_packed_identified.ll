target triple = "x86_64-unknown-linux-gnu"

%File = type <{ i32, i8, [3 x i8] }>
%Pipe = type <{ %File, i32, i32, i8, [3 x i8] }>

define i8 @notifications_enabled(ptr %pipes, i64 %i) {
  %field = getelementptr inbounds nuw %Pipe, ptr %pipes, i64 %i, i32 3
  %enabled = load i8, ptr %field, align 1
  ret i8 %enabled
}
