; Native invariant fixup discovery: modeled arithmetic, opaque values and edges.
@cell = global i64 23

define i64 @consume(i64 %a, i64 %b, i64 %c) {
entry:
  %ab = add i64 %a, %b
  %result = xor i64 %ab, %c
  ret i64 %result
}
define i64 @ptrconsume(ptr %a, ptr %b, ptr %c) {
entry:
  %ai = ptrtoint ptr %a to i64
  %bi = ptrtoint ptr %b to i64
  %ci = ptrtoint ptr %c to i64
  %ab = add i64 %ai, %bi
  %result = xor i64 %ab, %ci
  ret i64 %result
}
declare void @llvm.lifetime.start.p0(i64 immarg, ptr nocapture)

define i64 @simple(i64 %x, ptr %p, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %preheader
preheader:
  br label %loop
loop:
  %iv = phi i64 [0, %preheader], [%next, %loop]
  %i = phi i8 [0, %preheader], [%i.next, %loop]
  %sum = add i64 %iv, %x
  %seen = call i64 @consume(i64 %sum, i64 %x, i64 %x)
  %next = add i64 %iv, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %seen
}

define i64 @modeled_source(i64 %x, ptr %p, i8 %n, i1 %enter) {
entry:
  %derived = add i64 %x, 7
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %preheader
preheader:
  br label %loop
loop:
  %iv = phi i64 [0, %preheader], [%next, %loop]
  %i = phi i8 [0, %preheader], [%i.next, %loop]
  %sum = add i64 %iv, %derived
  %seen = call i64 @consume(i64 %sum, i64 %derived, i64 %derived)
  %next = add i64 %iv, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %seen
}

define i64 @opaque_source(i64 %x, ptr %p, i8 %n, i1 %enter) {
entry:
  %loaded = load i64, ptr %p
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %preheader
preheader:
  br label %loop
loop:
  %iv = phi i64 [0, %preheader], [%next, %loop]
  %i = phi i8 [0, %preheader], [%i.next, %loop]
  %sum = add i64 %iv, %loaded
  %seen = call i64 @consume(i64 %sum, i64 %loaded, i64 %loaded)
  %next = add i64 %iv, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %seen
}

define i64 @local_source(i64 %x, ptr %p, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %preheader
preheader:
  br label %loop
loop:
  %iv = phi i64 [0, %preheader], [%next, %loop]
  %i = phi i8 [0, %preheader], [%i.next, %loop]
  %loaded = load i64, ptr %p
  %sum = add i64 %iv, %loaded
  %seen = call i64 @consume(i64 %sum, i64 %loaded, i64 %loaded)
  %next = add i64 %iv, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %seen
}

define i64 @phi_edge(i64 %x, ptr %p, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br i1 %enter, label %preheader, label %exit
preheader:
  br label %loop
loop:
  %iv = phi i64 [0, %preheader], [%next, %loop]
  %i = phi i8 [0, %preheader], [%i.next, %loop]
  %sum = add i64 %iv, %x
  %seen = call i64 @consume(i64 %sum, i64 0, i64 0)
  %next = add i64 %iv, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  %merged = phi i64 [%x, %entry], [%x, %loop]
  ret i64 %merged
}

define i64 @outside_return(i64 %x, ptr %p, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %preheader
preheader:
  br label %loop
loop:
  %iv = phi i64 [0, %preheader], [%next, %loop]
  %i = phi i8 [0, %preheader], [%i.next, %loop]
  %sum = add i64 %iv, %x
  %seen = call i64 @consume(i64 %sum, i64 0, i64 0)
  %next = add i64 %iv, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %x
}

define i64 @unreachable(i64 %x, ptr %p, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %preheader
dead:
  %dead.use = call i64 @consume(i64 %x, i64 %x, i64 %x)
  ret i64 %dead.use
preheader:
  br label %loop
loop:
  %iv = phi i64 [0, %preheader], [%next, %loop]
  %i = phi i8 [0, %preheader], [%i.next, %loop]
  %sum = add i64 %iv, %x
  %seen = call i64 @consume(i64 %sum, i64 0, i64 0)
  %next = add i64 %iv, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %seen
}

define i64 @pointer(i64 %x, ptr %p, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %preheader
preheader:
  br label %loop
loop:
  %iv = phi i64 [0, %preheader], [%next, %loop]
  %i = phi i8 [0, %preheader], [%i.next, %loop]
  %addr = getelementptr i8, ptr %p, i64 %iv
  call void @llvm.lifetime.start.p0(i64 -1, ptr %p)
  %seen = call i64 @ptrconsume(ptr %addr, ptr %p, ptr %p)
  %next = add i64 %iv, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %seen
}

define i64 @lifetime_only(i64 %x, ptr %p, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %preheader
preheader:
  br label %loop
loop:
  %iv = phi i64 [0, %preheader], [%next, %loop]
  %i = phi i8 [0, %preheader], [%i.next, %loop]
  %addr = getelementptr i8, ptr %p, i64 %iv
  call void @llvm.lifetime.start.p0(i64 -1, ptr %p)
  %seen = call i64 @ptrconsume(ptr %addr, ptr null, ptr null)
  %next = add i64 %iv, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %seen
}

declare i64 @llvm.smax.i64(i64, i64)

define i64 @complex(i64 %x, ptr %p, i8 %n, i1 %enter) {
entry:
  %loaded = load i64, ptr %p
  %wide = zext i8 %n to i64
  %biased = add i64 %wide, %x
  %quotient = udiv i64 %biased, 3
  %maximum = call i64 @llvm.smax.i64(i64 %quotient, i64 %x)
  %product = mul i64 %maximum, %loaded
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %preheader
preheader:
  br label %loop
loop:
  %iv = phi i64 [0, %preheader], [%next, %loop]
  %i = phi i8 [0, %preheader], [%i.next, %loop]
  %sum = add i64 %iv, %product
  %seen = call i64 @consume(i64 %sum, i64 %x, i64 %x)
  %other = call i64 @consume(i64 %loaded, i64 %loaded, i64 0)
  %next = add i64 %iv, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %seen
}

define i64 @nested(i64 %x, ptr %p, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %outer
outer:
  %oi = phi i64 [%x, %entry], [%oi.next, %latch]
  %oi.index = phi i8 [0, %entry], [%oi.index.next, %latch]
  br label %preheader
preheader:
  br label %loop
loop:
  %iv = phi i64 [0, %preheader], [%next, %loop]
  %i = phi i8 [0, %preheader], [%i.next, %loop]
  %sum = add i64 %iv, %oi
  %seen = call i64 @consume(i64 %sum, i64 %x, i64 %x)
  %next = add i64 %iv, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %latch, label %loop
latch:
  %oi.next = add i64 %oi, 1
  %oi.index.next = add i8 %oi.index, 1
  %outer.stop = icmp eq i8 %oi.index.next, 2
  br i1 %outer.stop, label %exit, label %outer
exit:
  ret i64 %seen
}
