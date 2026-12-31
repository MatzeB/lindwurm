target triple = "aarch64-unknown-linux-gnu"

; Two vectors and seven doubles cross the call in the loop, and %d lives
; through it unread. The calls keep only the low halves of V8 to V15: the
; vectors must cross in memory, the doubles may stay in D8 to D15.

declare void @clobber()

define void @rounds(ptr %out, ptr %pv, ptr %pw, double %a, double %b, double %d, i32 %n) {
entry:
  %v = load <2 x double>, ptr %pv
  %w = load <2 x double>, ptr %pw
  br label %head

head:
  %i = phi i32 [ 0, %entry ], [ %i1, %head ]
  %s = phi double [ 0.0, %entry ], [ %s1, %head ]
  %t = phi double [ 1.0, %entry ], [ %t1, %head ]
  %u = phi double [ 2.0, %entry ], [ %u1, %head ]
  %x = phi double [ 3.0, %entry ], [ %x1, %head ]
  %y = phi double [ 4.0, %entry ], [ %y1, %head ]
  %p = phi <2 x double> [ %v, %entry ], [ %p1, %head ]
  %q = phi <2 x double> [ %w, %entry ], [ %q1, %head ]
  call void @clobber()
  %s1 = fadd double %s, %a
  %t1 = fmul double %t, %b
  %u1 = fadd double %u, %b
  %x1 = fsub double %x, %a
  %y1 = fadd double %y, %t1
  %p1 = fadd <2 x double> %p, %w
  %q1 = fmul <2 x double> %q, %v
  %i1 = add i32 %i, 1
  %c = icmp slt i32 %i1, %n
  br i1 %c, label %head, label %exit

exit:
  %sum = fadd <2 x double> %p1, %q1
  %st = fadd double %s1, %t1
  %ux = fadd double %u1, %x1
  %yd = fadd double %y1, %d
  %l = fadd double %st, %ux
  %h = fadd double %yd, %l
  %r0 = insertelement <2 x double> poison, double %l, i64 0
  %r = insertelement <2 x double> %r0, double %h, i64 1
  %res = fadd <2 x double> %sum, %r
  store <2 x double> %res, ptr %out
  ret void
}
