; Two loop-carried values trade places each iteration while thirteen others
; keep every other general purpose register busy: the back edge has no
; register left to break the cycle and swaps them with xchg.

define i64 @swap_loop(i64 %n, i64 %seed) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %a = phi i64 [ %n, %entry ], [ %b, %loop ]
  %b = phi i64 [ %seed, %entry ], [ %a, %loop ]
  %v0 = phi i64 [ 0, %entry ], [ %w0, %loop ]
  %v1 = phi i64 [ 1, %entry ], [ %w1, %loop ]
  %v2 = phi i64 [ 2, %entry ], [ %w2, %loop ]
  %v3 = phi i64 [ 3, %entry ], [ %w3, %loop ]
  %v4 = phi i64 [ 4, %entry ], [ %w4, %loop ]
  %v5 = phi i64 [ 5, %entry ], [ %w5, %loop ]
  %v6 = phi i64 [ 6, %entry ], [ %w6, %loop ]
  %v7 = phi i64 [ 7, %entry ], [ %w7, %loop ]
  %v8 = phi i64 [ 8, %entry ], [ %w8, %loop ]
  %v9 = phi i64 [ 9, %entry ], [ %w9, %loop ]
  %v10 = phi i64 [ 10, %entry ], [ %w10, %loop ]
  %v11 = phi i64 [ 11, %entry ], [ %w11, %loop ]
  %v12 = phi i64 [ 12, %entry ], [ %w12, %loop ]
  %w0 = add i64 %v0, %b
  %w1 = add i64 %v1, %a
  %w2 = add i64 %v2, %b
  %w3 = add i64 %v3, %a
  %w4 = add i64 %v4, %b
  %w5 = add i64 %v5, %a
  %w6 = add i64 %v6, %b
  %w7 = add i64 %v7, %a
  %w8 = add i64 %v8, %b
  %w9 = add i64 %v9, %a
  %w10 = add i64 %v10, %b
  %w11 = add i64 %v11, %a
  %w12 = add i64 %v12, %b
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  %s0 = xor i64 %a, %w0
  %s1 = xor i64 %s0, %w1
  %s2 = xor i64 %s1, %w2
  %s3 = xor i64 %s2, %w3
  %s4 = xor i64 %s3, %w4
  %s5 = xor i64 %s4, %w5
  %s6 = xor i64 %s5, %w6
  %s7 = xor i64 %s6, %w7
  %s8 = xor i64 %s7, %w8
  %s9 = xor i64 %s8, %w9
  %s10 = xor i64 %s9, %w10
  %s11 = xor i64 %s10, %w11
  %s12 = xor i64 %s11, %w12
  %r = xor i64 %s12, %b
  ret i64 %r
}
