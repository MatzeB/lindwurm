; Two alternative demanded paths and two clean paths. A use before the join
; prevents the computation from simply sinking into the join block.
define i32 @duplicate_join(i32 %a, i1 %side, i1 %needed, ptr %p) {
entry:
  %x = mul i32 %a, 3
  br i1 %side, label %left, label %right
left:
  br i1 %needed, label %first, label %clean
right:
  br i1 %needed, label %second, label %clean
first:
  store i32 %x, ptr %p
  br label %join
second:
  br label %join
join:
  ret i32 %x
clean:
  ret i32 %a
}

; The first demand is in a loop. Its copy belongs in the preheader, and the
; loop exit must carry that definition to the later demand without repeating it.
define i32 @duplicate_loop(i32 %a, i1 %side, i1 %needed, ptr %p, i32 %n) {
entry:
  %x = mul i32 %a, 3
  br i1 %side, label %left, label %right
left:
  br i1 %needed, label %preheader, label %clean
right:
  br i1 %needed, label %second, label %clean
preheader:
  br label %loop
loop:
  %i = phi i32 [ 0, %preheader ], [ %next, %loop ]
  store volatile i32 %x, ptr %p
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, %n
  br i1 %done, label %join, label %loop
second:
  br label %join
join:
  ret i32 %x
clean:
  ret i32 %a
}
