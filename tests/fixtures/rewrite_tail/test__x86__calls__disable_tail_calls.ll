; Calls in tail position under "disable-tail-calls" and `notail`: only a
; `musttail` call jumps, as in llc. disable_tail_calls_check.ll tells a jump
; from a call by the stack depth at which @probe runs.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i64 @probe()

define i64 @jumps() {
  %r = tail call i64 @probe()
  ret i64 %r
}

define i64 @disabled() #0 {
  %r = tail call i64 @probe()
  ret i64 %r
}

define i64 @disabled_musttail() #0 {
  %r = musttail call i64 @probe()
  ret i64 %r
}

define i64 @notail_call() {
  %r = notail call i64 @probe()
  ret i64 %r
}

; duplicate_returns_for_tail_calls() leaves the join alone here: its copies
; of the return would not make jumps.
define i64 @disabled_join(i1 %c) #0 {
entry:
  br i1 %c, label %then, label %else
then:
  %a = tail call i64 @probe()
  br label %join
else:
  %b = tail call i64 @probe()
  br label %join
join:
  %r = phi i64 [ %a, %then ], [ %b, %else ]
  ret i64 %r
}

define i64 @enabled_join(i1 %c) {
entry:
  br i1 %c, label %then, label %else
then:
  %a = tail call i64 @probe()
  br label %join
else:
  %b = tail call i64 @probe()
  br label %join
join:
  %r = phi i64 [ %a, %then ], [ %b, %else ]
  ret i64 %r
}

attributes #0 = { "disable-tail-calls"="true" }
