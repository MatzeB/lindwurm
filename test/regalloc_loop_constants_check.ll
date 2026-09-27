; Runs @walk of regalloc_loop_constants.ll over lists of 1 to 65 nodes, whose
; states cycle through 0 to 7, then once more with a first state that ends
; the walk and once with no list. The callback checks its argument, counts
; its calls and fills the argument registers with junk through a call, which
; the constants of the walk's loop have to survive. A failed check prints
; the list size; the exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; struct node { ptr next; i32 state; ptr payload; ptr fn; i64 tag; }
%node = type { ptr, i32, ptr, ptr, i64 }

@last_tag = external global i64
@calls = global i32 0
@bad_argument = global i32 0
@ok = private constant [32 x i8] c"loop register preservation: OK\0A\00"
@failed = private constant [20 x i8] c"failed for size %u\0A\00"

declare i32 @printf(ptr, ...)
declare void @walk(ptr)

; Leaves junk in the argument registers and RAX.
define i64 @scribble(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f) {
  %ab = mul i64 %a, %b
  %cd = xor i64 %c, %d
  %ef = sub i64 %e, %f
  %abcd = add i64 %ab, %cd
  %all = mul i64 %abcd, %ef
  ret i64 %all
}

define ptr @callback(ptr %arg, ptr %node) {
  %state_addr = getelementptr inbounds %node, ptr %node, i64 0, i32 1
  %state = load i32, ptr %state_addr
  %payload_addr = getelementptr inbounds %node, ptr %node, i64 0, i32 2
  %payload = load ptr, ptr %payload_addr
  %three = icmp eq i32 %state, 3
  %expected = select i1 %three, ptr %payload, ptr null
  %right = icmp eq ptr %arg, %expected
  br i1 %right, label %count, label %wrong
wrong:
  store i32 1, ptr @bad_argument
  br label %count
count:
  %calls = load i32, ptr @calls
  %more = add i32 %calls, 1
  store i32 %more, ptr @calls
  %junk = call i64 @scribble(i64 -1, i64 -2, i64 -3, i64 -4, i64 -5, i64 -6)
  %next = load ptr, ptr %node
  ret ptr %next
}

define i32 @main() {
entry:
  %nodes = alloca [65 x %node]
  br label %size_loop

size_loop:
  %size = phi i32 [ 1, %entry ], [ %next_size, %checked ]
  %failures = phi i32 [ 0, %entry ], [ %failures_after, %checked ]
  br label %fill

; nodes[i] = { i + 1 < size ? &nodes[i + 1] : null, i % 8, &nodes[i],
;              callback, i + 100 }, counting the calls and the last tag the
; walk should make: states 0, 1 and 3 call.
fill:
  %i = phi i32 [ 0, %size_loop ], [ %i_next, %fill ]
  %expected_calls = phi i32 [ 0, %size_loop ], [ %calls_next, %fill ]
  %expected_tag = phi i64 [ 0, %size_loop ], [ %tag_next, %fill ]
  %i64 = zext i32 %i to i64
  %this = getelementptr inbounds [65 x %node], ptr %nodes, i64 0, i64 %i64
  %i_next = add i32 %i, 1
  %i_next64 = zext i32 %i_next to i64
  %following = getelementptr inbounds [65 x %node], ptr %nodes, i64 0, i64 %i_next64
  %has_next = icmp ult i32 %i_next, %size
  %link = select i1 %has_next, ptr %following, ptr null
  store ptr %link, ptr %this
  %state = urem i32 %i, 8
  %state_addr = getelementptr inbounds %node, ptr %this, i64 0, i32 1
  store i32 %state, ptr %state_addr
  %payload_addr = getelementptr inbounds %node, ptr %this, i64 0, i32 2
  store ptr %this, ptr %payload_addr
  %fn_addr = getelementptr inbounds %node, ptr %this, i64 0, i32 3
  store ptr @callback, ptr %fn_addr
  %tag = add i64 %i64, 100
  %tag_addr = getelementptr inbounds %node, ptr %this, i64 0, i32 4
  store i64 %tag, ptr %tag_addr
  %zero_or_one = icmp ult i32 %state, 2
  %is_three = icmp eq i32 %state, 3
  %calling = or i1 %zero_or_one, %is_three
  %one_more = add i32 %expected_calls, 1
  %calls_next = select i1 %calling, i32 %one_more, i32 %expected_calls
  %tag_next = select i1 %calling, i64 %tag, i64 %expected_tag
  %filled = icmp eq i32 %i_next, %size
  br i1 %filled, label %run, label %fill

run:
  store i32 0, ptr @calls
  store i64 0, ptr @last_tag
  call void @walk(ptr %nodes)
  %calls1 = load i32, ptr @calls
  %tag1 = load i64, ptr @last_tag
  %first_state = getelementptr inbounds %node, ptr %nodes, i64 0, i32 1
  store i32 99, ptr %first_state
  call void @walk(ptr %nodes)
  call void @walk(ptr null)
  %calls2 = load i32, ptr @calls
  %tag2 = load i64, ptr @last_tag
  %bad = load i32, ptr @bad_argument
  %ok1 = icmp eq i32 %calls1, %calls_next
  %ok2 = icmp eq i64 %tag1, %tag_next
  %ok3 = icmp eq i32 %calls2, %calls_next
  %ok4 = icmp eq i64 %tag2, %tag_next
  %ok5 = icmp eq i32 %bad, 0
  %ok12 = and i1 %ok1, %ok2
  %ok34 = and i1 %ok3, %ok4
  %ok1234 = and i1 %ok12, %ok34
  %ok = and i1 %ok1234, %ok5
  br i1 %ok, label %checked, label %fail

fail:
  %p = call i32 (ptr, ...) @printf(ptr @failed, i32 %size)
  %one_more_failure = add i32 %failures, 1
  store i32 0, ptr @bad_argument
  br label %checked

checked:
  %failures_after = phi i32 [ %failures, %run ], [ %one_more_failure, %fail ]
  %next_size = add i32 %size, 1
  %done = icmp eq i32 %next_size, 66
  br i1 %done, label %exit, label %size_loop

exit:
  %clean = icmp eq i32 %failures_after, 0
  br i1 %clean, label %report, label %out
report:
  %r = call i32 (ptr, ...) @printf(ptr @ok)
  br label %out
out:
  ret i32 %failures_after
}
