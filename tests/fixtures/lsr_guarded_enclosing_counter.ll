; An original promised outer counter controls an inner countdown. Its direct
; comparison consumes the current value before the inner preheader.
declare void @tick()
define i32 @nested(i32 noundef %start, i8 %trips) {
entry:
  br label %outer
outer:
  %depth = phi i32 [%start, %entry], [%next_depth, %latch]
  %trip = phi i8 [0, %entry], [%next_trip, %latch]
  %positive = icmp sgt i32 %depth, 0
  br i1 %positive, label %inner, label %latch
inner:
  %j = phi i32 [0, %outer], [%next_j, %inner]
  call void @tick()
  %next_j = add nuw nsw i32 %j, 1
  %done = icmp eq i32 %next_j, %depth
  br i1 %done, label %latch, label %inner
latch:
  %next_depth = add nsw i32 %depth, 1
  %next_trip = add i8 %trip, 1
  %again = icmp ult i8 %next_trip, %trips
  br i1 %again, label %outer, label %exit
exit:
  ret i32 %depth
}
