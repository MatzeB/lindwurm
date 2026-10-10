; Blocks that return, copied into the predecessors that jump to them.

; sqlite3GetVarint's shape: three paths store a value and return a count
; through one join. Each path gets its own store and return, with the count
; set where it returns and no copies for the join.
define i32 @varint(ptr %p, ptr %out) {
entry:
  %b0 = load i8, ptr %p
  %c0 = icmp sgt i8 %b0, -1
  br i1 %c0, label %one, label %more
one:
  %v0 = zext i8 %b0 to i64
  br label %done
more:
  %m0 = and i8 %b0, 127
  %w0 = zext i8 %m0 to i32
  %p1 = getelementptr i8, ptr %p, i64 1
  %b1 = load i8, ptr %p1
  %z1 = zext i8 %b1 to i32
  %c1 = icmp sgt i8 %b1, -1
  %s0 = shl i32 %w0, 7
  br i1 %c1, label %two, label %three
two:
  %o1 = or i32 %s0, %z1
  %v1 = zext i32 %o1 to i64
  br label %done
three:
  %m1 = and i32 %z1, 127
  %o2 = or i32 %m1, %s0
  %s1 = shl i32 %o2, 7
  %p2 = getelementptr i8, ptr %p, i64 2
  %b2 = load i8, ptr %p2
  %z2 = zext i8 %b2 to i32
  %o3 = or i32 %s1, %z2
  %v2 = zext i32 %o3 to i64
  br label %done
done:
  %v = phi i64 [ %v0, %one ], [ %v1, %two ], [ %v2, %three ]
  %n = phi i32 [ 1, %one ], [ 2, %two ], [ 3, %three ]
  store i64 %v, ptr %out
  ret i32 %n
}

; sqlite3VdbeSerialGet's shape: the cases of a jump table end in a jump to
; the return. Each returns itself.
define i32 @serial_get(ptr %buf, i32 %type, ptr %mem) {
entry:
  switch i32 %type, label %other [
    i32 1, label %one
    i32 2, label %two
    i32 3, label %three
    i32 4, label %four
  ]
one:
  %a = load i8, ptr %buf
  %ax = sext i8 %a to i64
  store i64 %ax, ptr %mem
  br label %done
two:
  %b = load i16, ptr %buf
  %bx = sext i16 %b to i64
  store i64 %bx, ptr %mem
  br label %done
three:
  %c = load i32, ptr %buf
  %cx = sext i32 %c to i64
  store i64 %cx, ptr %mem
  br label %done
four:
  %d = load i64, ptr %buf
  store i64 %d, ptr %mem
  br label %done
other:
  store i64 0, ptr %mem
  br label %done
done:
  %n = phi i32 [ 1, %one ], [ 2, %two ], [ 4, %three ], [ 8, %four ], [ 0, %other ]
  ret i32 %n
}

; After allocation the stack frame's release and the return are two
; instructions, which go where they are jumped to.
declare i64 @g(i64)

define i64 @frame(i64 %x, i64 %y, i64 %z) {
entry:
  %a = call i64 @g(i64 %x)
  %b = call i64 @g(i64 %y)
  %c = icmp eq i64 %a, %b
  br i1 %c, label %t, label %e
t:
  %s = add i64 %a, %z
  br label %done
e:
  %d = call i64 @g(i64 %z)
  %m = mul i64 %d, %b
  br label %done
done:
  %r = phi i64 [ %s, %t ], [ %m, %e ]
  ret i64 %r
}

; A tail call leaves the function as a return does: each path passes its
; argument and jumps to the callee itself.
declare void @use(i64)

define void @tail_call_join(i1 %c, i64 %x, i64 %y) {
entry:
  br i1 %c, label %a, label %b
a:
  %ax = add i64 %x, 1
  br label %done
b:
  %by = mul i64 %y, 3
  br label %done
done:
  %v = phi i64 [ %ax, %a ], [ %by, %b ]
  tail call void @use(i64 %v)
  ret void
}

; A join with a call is not copied before allocation, and after it the frame
; makes it too long.
define i64 @join_with_call(i1 %c, i64 %x, i64 %y) {
entry:
  br i1 %c, label %a, label %b
a:
  %ax = add i64 %x, 1
  br label %done
b:
  %by = mul i64 %y, 3
  br label %done
done:
  %v = phi i64 [ %ax, %a ], [ %by, %b ]
  %r = call i64 @g(i64 %v)
  %s = add i64 %r, %v
  ret i64 %s
}
