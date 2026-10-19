; The two counters agree modulo 16 after subtracting one from %source.
; Upper bits of %narrowed never escape. The source's full byte stays live.
define i64 @low_counter(i8 noundef %seed, i8 %bias, i16 %trips, i16 %early) {
entry:
  %small = trunc i8 %seed to i4
  %minus = add i4 %small, -1
  %initial = zext i4 %minus to i8
  br label %loop
loop:
  %source = phi i8 [%seed, %entry], [%source_next, %latch]
  %narrowed = phi i8 [%initial, %entry], [%narrowed_next, %latch]
  %turn = phi i16 [0, %entry], [%turn_next, %latch]
  %hash = phi i64 [0, %entry], [%sum, %latch]
  %wide = zext i8 %source to i64
  %biased = add i8 %narrowed, %bias
  %low = trunc i8 %biased to i4
  %value = zext i4 %low to i64
  %mixed = mul i64 %hash, 131
  %one = add i64 %mixed, %wide
  %sum = add i64 %one, %value
  br label %latch
latch:
  %source_next = add i8 %source, -2
  %narrowed_next = add i8 %narrowed, -2
  %turn_next = add i16 %turn, 1
  %last = icmp eq i16 %turn_next, %trips
  %stop = icmp eq i16 %turn_next, %early
  %done = or i1 %last, %stop
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %sum
}
