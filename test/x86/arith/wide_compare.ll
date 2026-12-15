; Comparisons of integers wider than 64 bits, every predicate at widths
; 65, 127, 128, 129, 192 and 256: as a value from arguments (v_), as a
; branch on loads (b_, 7 or 11), as a select (s_, x or y), read by a
; select, a branch and a value in its block (m_: the larger or smaller of
; the two into %out, 7 or 11 plus the value), and read in other blocks
; (x_: 1000 for %k = 0, else 100 plus the value if true, the value if
; false).
; wide_compare_check.ll calls them.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i32 @v_eq_65(i65 %a, i65 %b) {
  %c = icmp eq i65 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_eq_65(ptr %pa, ptr %pb) {
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp eq i65 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_eq_65(i65 %a, i65 %b, ptr %out) {
  %c = icmp eq i65 %a, %b
  %sel = select i1 %c, i65 %a, i65 %b
  store i65 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_eq_65(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp eq i65 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_eq_65(ptr %pa, i65 %b, i32 %x, i32 %y) {
  %a = load i65, ptr %pa
  %c = icmp eq i65 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ne_65(i65 %a, i65 %b) {
  %c = icmp ne i65 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ne_65(ptr %pa, ptr %pb) {
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp ne i65 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ne_65(i65 %a, i65 %b, ptr %out) {
  %c = icmp ne i65 %a, %b
  %sel = select i1 %c, i65 %a, i65 %b
  store i65 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ne_65(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp ne i65 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ne_65(ptr %pa, i65 %b, i32 %x, i32 %y) {
  %a = load i65, ptr %pa
  %c = icmp ne i65 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ult_65(i65 %a, i65 %b) {
  %c = icmp ult i65 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ult_65(ptr %pa, ptr %pb) {
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp ult i65 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ult_65(i65 %a, i65 %b, ptr %out) {
  %c = icmp ult i65 %a, %b
  %sel = select i1 %c, i65 %a, i65 %b
  store i65 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ult_65(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp ult i65 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ult_65(ptr %pa, i65 %b, i32 %x, i32 %y) {
  %a = load i65, ptr %pa
  %c = icmp ult i65 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ule_65(i65 %a, i65 %b) {
  %c = icmp ule i65 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ule_65(ptr %pa, ptr %pb) {
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp ule i65 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ule_65(i65 %a, i65 %b, ptr %out) {
  %c = icmp ule i65 %a, %b
  %sel = select i1 %c, i65 %a, i65 %b
  store i65 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ule_65(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp ule i65 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ule_65(ptr %pa, i65 %b, i32 %x, i32 %y) {
  %a = load i65, ptr %pa
  %c = icmp ule i65 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ugt_65(i65 %a, i65 %b) {
  %c = icmp ugt i65 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ugt_65(ptr %pa, ptr %pb) {
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp ugt i65 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ugt_65(i65 %a, i65 %b, ptr %out) {
  %c = icmp ugt i65 %a, %b
  %sel = select i1 %c, i65 %a, i65 %b
  store i65 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ugt_65(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp ugt i65 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ugt_65(ptr %pa, i65 %b, i32 %x, i32 %y) {
  %a = load i65, ptr %pa
  %c = icmp ugt i65 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_uge_65(i65 %a, i65 %b) {
  %c = icmp uge i65 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_uge_65(ptr %pa, ptr %pb) {
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp uge i65 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_uge_65(i65 %a, i65 %b, ptr %out) {
  %c = icmp uge i65 %a, %b
  %sel = select i1 %c, i65 %a, i65 %b
  store i65 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_uge_65(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp uge i65 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_uge_65(ptr %pa, i65 %b, i32 %x, i32 %y) {
  %a = load i65, ptr %pa
  %c = icmp uge i65 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_slt_65(i65 %a, i65 %b) {
  %c = icmp slt i65 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_slt_65(ptr %pa, ptr %pb) {
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp slt i65 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_slt_65(i65 %a, i65 %b, ptr %out) {
  %c = icmp slt i65 %a, %b
  %sel = select i1 %c, i65 %a, i65 %b
  store i65 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_slt_65(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp slt i65 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_slt_65(ptr %pa, i65 %b, i32 %x, i32 %y) {
  %a = load i65, ptr %pa
  %c = icmp slt i65 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sle_65(i65 %a, i65 %b) {
  %c = icmp sle i65 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sle_65(ptr %pa, ptr %pb) {
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp sle i65 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sle_65(i65 %a, i65 %b, ptr %out) {
  %c = icmp sle i65 %a, %b
  %sel = select i1 %c, i65 %a, i65 %b
  store i65 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sle_65(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp sle i65 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sle_65(ptr %pa, i65 %b, i32 %x, i32 %y) {
  %a = load i65, ptr %pa
  %c = icmp sle i65 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sgt_65(i65 %a, i65 %b) {
  %c = icmp sgt i65 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sgt_65(ptr %pa, ptr %pb) {
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp sgt i65 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sgt_65(i65 %a, i65 %b, ptr %out) {
  %c = icmp sgt i65 %a, %b
  %sel = select i1 %c, i65 %a, i65 %b
  store i65 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sgt_65(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp sgt i65 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sgt_65(ptr %pa, i65 %b, i32 %x, i32 %y) {
  %a = load i65, ptr %pa
  %c = icmp sgt i65 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sge_65(i65 %a, i65 %b) {
  %c = icmp sge i65 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sge_65(ptr %pa, ptr %pb) {
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp sge i65 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sge_65(i65 %a, i65 %b, ptr %out) {
  %c = icmp sge i65 %a, %b
  %sel = select i1 %c, i65 %a, i65 %b
  store i65 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sge_65(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i65, ptr %pa
  %b = load i65, ptr %pb
  %c = icmp sge i65 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sge_65(ptr %pa, i65 %b, i32 %x, i32 %y) {
  %a = load i65, ptr %pa
  %c = icmp sge i65 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_eq_127(i127 %a, i127 %b) {
  %c = icmp eq i127 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_eq_127(ptr %pa, ptr %pb) {
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp eq i127 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_eq_127(i127 %a, i127 %b, ptr %out) {
  %c = icmp eq i127 %a, %b
  %sel = select i1 %c, i127 %a, i127 %b
  store i127 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_eq_127(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp eq i127 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_eq_127(ptr %pa, i127 %b, i32 %x, i32 %y) {
  %a = load i127, ptr %pa
  %c = icmp eq i127 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ne_127(i127 %a, i127 %b) {
  %c = icmp ne i127 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ne_127(ptr %pa, ptr %pb) {
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp ne i127 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ne_127(i127 %a, i127 %b, ptr %out) {
  %c = icmp ne i127 %a, %b
  %sel = select i1 %c, i127 %a, i127 %b
  store i127 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ne_127(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp ne i127 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ne_127(ptr %pa, i127 %b, i32 %x, i32 %y) {
  %a = load i127, ptr %pa
  %c = icmp ne i127 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ult_127(i127 %a, i127 %b) {
  %c = icmp ult i127 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ult_127(ptr %pa, ptr %pb) {
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp ult i127 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ult_127(i127 %a, i127 %b, ptr %out) {
  %c = icmp ult i127 %a, %b
  %sel = select i1 %c, i127 %a, i127 %b
  store i127 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ult_127(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp ult i127 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ult_127(ptr %pa, i127 %b, i32 %x, i32 %y) {
  %a = load i127, ptr %pa
  %c = icmp ult i127 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ule_127(i127 %a, i127 %b) {
  %c = icmp ule i127 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ule_127(ptr %pa, ptr %pb) {
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp ule i127 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ule_127(i127 %a, i127 %b, ptr %out) {
  %c = icmp ule i127 %a, %b
  %sel = select i1 %c, i127 %a, i127 %b
  store i127 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ule_127(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp ule i127 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ule_127(ptr %pa, i127 %b, i32 %x, i32 %y) {
  %a = load i127, ptr %pa
  %c = icmp ule i127 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ugt_127(i127 %a, i127 %b) {
  %c = icmp ugt i127 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ugt_127(ptr %pa, ptr %pb) {
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp ugt i127 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ugt_127(i127 %a, i127 %b, ptr %out) {
  %c = icmp ugt i127 %a, %b
  %sel = select i1 %c, i127 %a, i127 %b
  store i127 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ugt_127(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp ugt i127 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ugt_127(ptr %pa, i127 %b, i32 %x, i32 %y) {
  %a = load i127, ptr %pa
  %c = icmp ugt i127 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_uge_127(i127 %a, i127 %b) {
  %c = icmp uge i127 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_uge_127(ptr %pa, ptr %pb) {
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp uge i127 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_uge_127(i127 %a, i127 %b, ptr %out) {
  %c = icmp uge i127 %a, %b
  %sel = select i1 %c, i127 %a, i127 %b
  store i127 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_uge_127(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp uge i127 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_uge_127(ptr %pa, i127 %b, i32 %x, i32 %y) {
  %a = load i127, ptr %pa
  %c = icmp uge i127 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_slt_127(i127 %a, i127 %b) {
  %c = icmp slt i127 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_slt_127(ptr %pa, ptr %pb) {
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp slt i127 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_slt_127(i127 %a, i127 %b, ptr %out) {
  %c = icmp slt i127 %a, %b
  %sel = select i1 %c, i127 %a, i127 %b
  store i127 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_slt_127(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp slt i127 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_slt_127(ptr %pa, i127 %b, i32 %x, i32 %y) {
  %a = load i127, ptr %pa
  %c = icmp slt i127 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sle_127(i127 %a, i127 %b) {
  %c = icmp sle i127 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sle_127(ptr %pa, ptr %pb) {
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp sle i127 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sle_127(i127 %a, i127 %b, ptr %out) {
  %c = icmp sle i127 %a, %b
  %sel = select i1 %c, i127 %a, i127 %b
  store i127 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sle_127(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp sle i127 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sle_127(ptr %pa, i127 %b, i32 %x, i32 %y) {
  %a = load i127, ptr %pa
  %c = icmp sle i127 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sgt_127(i127 %a, i127 %b) {
  %c = icmp sgt i127 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sgt_127(ptr %pa, ptr %pb) {
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp sgt i127 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sgt_127(i127 %a, i127 %b, ptr %out) {
  %c = icmp sgt i127 %a, %b
  %sel = select i1 %c, i127 %a, i127 %b
  store i127 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sgt_127(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp sgt i127 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sgt_127(ptr %pa, i127 %b, i32 %x, i32 %y) {
  %a = load i127, ptr %pa
  %c = icmp sgt i127 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sge_127(i127 %a, i127 %b) {
  %c = icmp sge i127 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sge_127(ptr %pa, ptr %pb) {
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp sge i127 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sge_127(i127 %a, i127 %b, ptr %out) {
  %c = icmp sge i127 %a, %b
  %sel = select i1 %c, i127 %a, i127 %b
  store i127 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sge_127(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i127, ptr %pa
  %b = load i127, ptr %pb
  %c = icmp sge i127 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sge_127(ptr %pa, i127 %b, i32 %x, i32 %y) {
  %a = load i127, ptr %pa
  %c = icmp sge i127 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_eq_128(i128 %a, i128 %b) {
  %c = icmp eq i128 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_eq_128(ptr %pa, ptr %pb) {
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp eq i128 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_eq_128(i128 %a, i128 %b, ptr %out) {
  %c = icmp eq i128 %a, %b
  %sel = select i1 %c, i128 %a, i128 %b
  store i128 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_eq_128(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp eq i128 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_eq_128(ptr %pa, i128 %b, i32 %x, i32 %y) {
  %a = load i128, ptr %pa
  %c = icmp eq i128 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ne_128(i128 %a, i128 %b) {
  %c = icmp ne i128 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ne_128(ptr %pa, ptr %pb) {
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp ne i128 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ne_128(i128 %a, i128 %b, ptr %out) {
  %c = icmp ne i128 %a, %b
  %sel = select i1 %c, i128 %a, i128 %b
  store i128 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ne_128(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp ne i128 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ne_128(ptr %pa, i128 %b, i32 %x, i32 %y) {
  %a = load i128, ptr %pa
  %c = icmp ne i128 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ult_128(i128 %a, i128 %b) {
  %c = icmp ult i128 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ult_128(ptr %pa, ptr %pb) {
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp ult i128 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ult_128(i128 %a, i128 %b, ptr %out) {
  %c = icmp ult i128 %a, %b
  %sel = select i1 %c, i128 %a, i128 %b
  store i128 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ult_128(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp ult i128 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ult_128(ptr %pa, i128 %b, i32 %x, i32 %y) {
  %a = load i128, ptr %pa
  %c = icmp ult i128 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ule_128(i128 %a, i128 %b) {
  %c = icmp ule i128 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ule_128(ptr %pa, ptr %pb) {
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp ule i128 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ule_128(i128 %a, i128 %b, ptr %out) {
  %c = icmp ule i128 %a, %b
  %sel = select i1 %c, i128 %a, i128 %b
  store i128 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ule_128(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp ule i128 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ule_128(ptr %pa, i128 %b, i32 %x, i32 %y) {
  %a = load i128, ptr %pa
  %c = icmp ule i128 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ugt_128(i128 %a, i128 %b) {
  %c = icmp ugt i128 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ugt_128(ptr %pa, ptr %pb) {
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp ugt i128 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ugt_128(i128 %a, i128 %b, ptr %out) {
  %c = icmp ugt i128 %a, %b
  %sel = select i1 %c, i128 %a, i128 %b
  store i128 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ugt_128(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp ugt i128 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ugt_128(ptr %pa, i128 %b, i32 %x, i32 %y) {
  %a = load i128, ptr %pa
  %c = icmp ugt i128 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_uge_128(i128 %a, i128 %b) {
  %c = icmp uge i128 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_uge_128(ptr %pa, ptr %pb) {
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp uge i128 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_uge_128(i128 %a, i128 %b, ptr %out) {
  %c = icmp uge i128 %a, %b
  %sel = select i1 %c, i128 %a, i128 %b
  store i128 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_uge_128(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp uge i128 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_uge_128(ptr %pa, i128 %b, i32 %x, i32 %y) {
  %a = load i128, ptr %pa
  %c = icmp uge i128 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_slt_128(i128 %a, i128 %b) {
  %c = icmp slt i128 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_slt_128(ptr %pa, ptr %pb) {
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp slt i128 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_slt_128(i128 %a, i128 %b, ptr %out) {
  %c = icmp slt i128 %a, %b
  %sel = select i1 %c, i128 %a, i128 %b
  store i128 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_slt_128(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp slt i128 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_slt_128(ptr %pa, i128 %b, i32 %x, i32 %y) {
  %a = load i128, ptr %pa
  %c = icmp slt i128 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sle_128(i128 %a, i128 %b) {
  %c = icmp sle i128 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sle_128(ptr %pa, ptr %pb) {
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp sle i128 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sle_128(i128 %a, i128 %b, ptr %out) {
  %c = icmp sle i128 %a, %b
  %sel = select i1 %c, i128 %a, i128 %b
  store i128 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sle_128(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp sle i128 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sle_128(ptr %pa, i128 %b, i32 %x, i32 %y) {
  %a = load i128, ptr %pa
  %c = icmp sle i128 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sgt_128(i128 %a, i128 %b) {
  %c = icmp sgt i128 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sgt_128(ptr %pa, ptr %pb) {
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp sgt i128 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sgt_128(i128 %a, i128 %b, ptr %out) {
  %c = icmp sgt i128 %a, %b
  %sel = select i1 %c, i128 %a, i128 %b
  store i128 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sgt_128(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp sgt i128 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sgt_128(ptr %pa, i128 %b, i32 %x, i32 %y) {
  %a = load i128, ptr %pa
  %c = icmp sgt i128 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sge_128(i128 %a, i128 %b) {
  %c = icmp sge i128 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sge_128(ptr %pa, ptr %pb) {
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp sge i128 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sge_128(i128 %a, i128 %b, ptr %out) {
  %c = icmp sge i128 %a, %b
  %sel = select i1 %c, i128 %a, i128 %b
  store i128 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sge_128(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i128, ptr %pa
  %b = load i128, ptr %pb
  %c = icmp sge i128 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sge_128(ptr %pa, i128 %b, i32 %x, i32 %y) {
  %a = load i128, ptr %pa
  %c = icmp sge i128 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_eq_129(i129 %a, i129 %b) {
  %c = icmp eq i129 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_eq_129(ptr %pa, ptr %pb) {
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp eq i129 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_eq_129(i129 %a, i129 %b, ptr %out) {
  %c = icmp eq i129 %a, %b
  %sel = select i1 %c, i129 %a, i129 %b
  store i129 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_eq_129(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp eq i129 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_eq_129(ptr %pa, i129 %b, i32 %x, i32 %y) {
  %a = load i129, ptr %pa
  %c = icmp eq i129 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ne_129(i129 %a, i129 %b) {
  %c = icmp ne i129 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ne_129(ptr %pa, ptr %pb) {
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp ne i129 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ne_129(i129 %a, i129 %b, ptr %out) {
  %c = icmp ne i129 %a, %b
  %sel = select i1 %c, i129 %a, i129 %b
  store i129 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ne_129(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp ne i129 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ne_129(ptr %pa, i129 %b, i32 %x, i32 %y) {
  %a = load i129, ptr %pa
  %c = icmp ne i129 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ult_129(i129 %a, i129 %b) {
  %c = icmp ult i129 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ult_129(ptr %pa, ptr %pb) {
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp ult i129 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ult_129(i129 %a, i129 %b, ptr %out) {
  %c = icmp ult i129 %a, %b
  %sel = select i1 %c, i129 %a, i129 %b
  store i129 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ult_129(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp ult i129 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ult_129(ptr %pa, i129 %b, i32 %x, i32 %y) {
  %a = load i129, ptr %pa
  %c = icmp ult i129 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ule_129(i129 %a, i129 %b) {
  %c = icmp ule i129 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ule_129(ptr %pa, ptr %pb) {
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp ule i129 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ule_129(i129 %a, i129 %b, ptr %out) {
  %c = icmp ule i129 %a, %b
  %sel = select i1 %c, i129 %a, i129 %b
  store i129 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ule_129(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp ule i129 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ule_129(ptr %pa, i129 %b, i32 %x, i32 %y) {
  %a = load i129, ptr %pa
  %c = icmp ule i129 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ugt_129(i129 %a, i129 %b) {
  %c = icmp ugt i129 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ugt_129(ptr %pa, ptr %pb) {
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp ugt i129 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ugt_129(i129 %a, i129 %b, ptr %out) {
  %c = icmp ugt i129 %a, %b
  %sel = select i1 %c, i129 %a, i129 %b
  store i129 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ugt_129(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp ugt i129 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ugt_129(ptr %pa, i129 %b, i32 %x, i32 %y) {
  %a = load i129, ptr %pa
  %c = icmp ugt i129 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_uge_129(i129 %a, i129 %b) {
  %c = icmp uge i129 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_uge_129(ptr %pa, ptr %pb) {
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp uge i129 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_uge_129(i129 %a, i129 %b, ptr %out) {
  %c = icmp uge i129 %a, %b
  %sel = select i1 %c, i129 %a, i129 %b
  store i129 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_uge_129(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp uge i129 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_uge_129(ptr %pa, i129 %b, i32 %x, i32 %y) {
  %a = load i129, ptr %pa
  %c = icmp uge i129 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_slt_129(i129 %a, i129 %b) {
  %c = icmp slt i129 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_slt_129(ptr %pa, ptr %pb) {
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp slt i129 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_slt_129(i129 %a, i129 %b, ptr %out) {
  %c = icmp slt i129 %a, %b
  %sel = select i1 %c, i129 %a, i129 %b
  store i129 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_slt_129(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp slt i129 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_slt_129(ptr %pa, i129 %b, i32 %x, i32 %y) {
  %a = load i129, ptr %pa
  %c = icmp slt i129 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sle_129(i129 %a, i129 %b) {
  %c = icmp sle i129 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sle_129(ptr %pa, ptr %pb) {
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp sle i129 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sle_129(i129 %a, i129 %b, ptr %out) {
  %c = icmp sle i129 %a, %b
  %sel = select i1 %c, i129 %a, i129 %b
  store i129 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sle_129(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp sle i129 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sle_129(ptr %pa, i129 %b, i32 %x, i32 %y) {
  %a = load i129, ptr %pa
  %c = icmp sle i129 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sgt_129(i129 %a, i129 %b) {
  %c = icmp sgt i129 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sgt_129(ptr %pa, ptr %pb) {
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp sgt i129 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sgt_129(i129 %a, i129 %b, ptr %out) {
  %c = icmp sgt i129 %a, %b
  %sel = select i1 %c, i129 %a, i129 %b
  store i129 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sgt_129(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp sgt i129 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sgt_129(ptr %pa, i129 %b, i32 %x, i32 %y) {
  %a = load i129, ptr %pa
  %c = icmp sgt i129 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sge_129(i129 %a, i129 %b) {
  %c = icmp sge i129 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sge_129(ptr %pa, ptr %pb) {
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp sge i129 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sge_129(i129 %a, i129 %b, ptr %out) {
  %c = icmp sge i129 %a, %b
  %sel = select i1 %c, i129 %a, i129 %b
  store i129 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sge_129(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i129, ptr %pa
  %b = load i129, ptr %pb
  %c = icmp sge i129 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sge_129(ptr %pa, i129 %b, i32 %x, i32 %y) {
  %a = load i129, ptr %pa
  %c = icmp sge i129 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_eq_192(i192 %a, i192 %b) {
  %c = icmp eq i192 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_eq_192(ptr %pa, ptr %pb) {
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp eq i192 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_eq_192(i192 %a, i192 %b, ptr %out) {
  %c = icmp eq i192 %a, %b
  %sel = select i1 %c, i192 %a, i192 %b
  store i192 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_eq_192(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp eq i192 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_eq_192(ptr %pa, i192 %b, i32 %x, i32 %y) {
  %a = load i192, ptr %pa
  %c = icmp eq i192 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ne_192(i192 %a, i192 %b) {
  %c = icmp ne i192 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ne_192(ptr %pa, ptr %pb) {
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp ne i192 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ne_192(i192 %a, i192 %b, ptr %out) {
  %c = icmp ne i192 %a, %b
  %sel = select i1 %c, i192 %a, i192 %b
  store i192 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ne_192(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp ne i192 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ne_192(ptr %pa, i192 %b, i32 %x, i32 %y) {
  %a = load i192, ptr %pa
  %c = icmp ne i192 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ult_192(i192 %a, i192 %b) {
  %c = icmp ult i192 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ult_192(ptr %pa, ptr %pb) {
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp ult i192 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ult_192(i192 %a, i192 %b, ptr %out) {
  %c = icmp ult i192 %a, %b
  %sel = select i1 %c, i192 %a, i192 %b
  store i192 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ult_192(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp ult i192 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ult_192(ptr %pa, i192 %b, i32 %x, i32 %y) {
  %a = load i192, ptr %pa
  %c = icmp ult i192 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ule_192(i192 %a, i192 %b) {
  %c = icmp ule i192 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ule_192(ptr %pa, ptr %pb) {
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp ule i192 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ule_192(i192 %a, i192 %b, ptr %out) {
  %c = icmp ule i192 %a, %b
  %sel = select i1 %c, i192 %a, i192 %b
  store i192 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ule_192(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp ule i192 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ule_192(ptr %pa, i192 %b, i32 %x, i32 %y) {
  %a = load i192, ptr %pa
  %c = icmp ule i192 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ugt_192(i192 %a, i192 %b) {
  %c = icmp ugt i192 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ugt_192(ptr %pa, ptr %pb) {
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp ugt i192 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ugt_192(i192 %a, i192 %b, ptr %out) {
  %c = icmp ugt i192 %a, %b
  %sel = select i1 %c, i192 %a, i192 %b
  store i192 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ugt_192(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp ugt i192 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ugt_192(ptr %pa, i192 %b, i32 %x, i32 %y) {
  %a = load i192, ptr %pa
  %c = icmp ugt i192 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_uge_192(i192 %a, i192 %b) {
  %c = icmp uge i192 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_uge_192(ptr %pa, ptr %pb) {
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp uge i192 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_uge_192(i192 %a, i192 %b, ptr %out) {
  %c = icmp uge i192 %a, %b
  %sel = select i1 %c, i192 %a, i192 %b
  store i192 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_uge_192(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp uge i192 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_uge_192(ptr %pa, i192 %b, i32 %x, i32 %y) {
  %a = load i192, ptr %pa
  %c = icmp uge i192 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_slt_192(i192 %a, i192 %b) {
  %c = icmp slt i192 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_slt_192(ptr %pa, ptr %pb) {
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp slt i192 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_slt_192(i192 %a, i192 %b, ptr %out) {
  %c = icmp slt i192 %a, %b
  %sel = select i1 %c, i192 %a, i192 %b
  store i192 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_slt_192(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp slt i192 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_slt_192(ptr %pa, i192 %b, i32 %x, i32 %y) {
  %a = load i192, ptr %pa
  %c = icmp slt i192 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sle_192(i192 %a, i192 %b) {
  %c = icmp sle i192 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sle_192(ptr %pa, ptr %pb) {
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp sle i192 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sle_192(i192 %a, i192 %b, ptr %out) {
  %c = icmp sle i192 %a, %b
  %sel = select i1 %c, i192 %a, i192 %b
  store i192 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sle_192(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp sle i192 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sle_192(ptr %pa, i192 %b, i32 %x, i32 %y) {
  %a = load i192, ptr %pa
  %c = icmp sle i192 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sgt_192(i192 %a, i192 %b) {
  %c = icmp sgt i192 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sgt_192(ptr %pa, ptr %pb) {
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp sgt i192 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sgt_192(i192 %a, i192 %b, ptr %out) {
  %c = icmp sgt i192 %a, %b
  %sel = select i1 %c, i192 %a, i192 %b
  store i192 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sgt_192(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp sgt i192 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sgt_192(ptr %pa, i192 %b, i32 %x, i32 %y) {
  %a = load i192, ptr %pa
  %c = icmp sgt i192 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sge_192(i192 %a, i192 %b) {
  %c = icmp sge i192 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sge_192(ptr %pa, ptr %pb) {
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp sge i192 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sge_192(i192 %a, i192 %b, ptr %out) {
  %c = icmp sge i192 %a, %b
  %sel = select i1 %c, i192 %a, i192 %b
  store i192 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sge_192(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i192, ptr %pa
  %b = load i192, ptr %pb
  %c = icmp sge i192 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sge_192(ptr %pa, i192 %b, i32 %x, i32 %y) {
  %a = load i192, ptr %pa
  %c = icmp sge i192 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_eq_256(i256 %a, i256 %b) {
  %c = icmp eq i256 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_eq_256(ptr %pa, ptr %pb) {
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp eq i256 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_eq_256(i256 %a, i256 %b, ptr %out) {
  %c = icmp eq i256 %a, %b
  %sel = select i1 %c, i256 %a, i256 %b
  store i256 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_eq_256(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp eq i256 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_eq_256(ptr %pa, i256 %b, i32 %x, i32 %y) {
  %a = load i256, ptr %pa
  %c = icmp eq i256 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ne_256(i256 %a, i256 %b) {
  %c = icmp ne i256 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ne_256(ptr %pa, ptr %pb) {
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp ne i256 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ne_256(i256 %a, i256 %b, ptr %out) {
  %c = icmp ne i256 %a, %b
  %sel = select i1 %c, i256 %a, i256 %b
  store i256 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ne_256(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp ne i256 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ne_256(ptr %pa, i256 %b, i32 %x, i32 %y) {
  %a = load i256, ptr %pa
  %c = icmp ne i256 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ult_256(i256 %a, i256 %b) {
  %c = icmp ult i256 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ult_256(ptr %pa, ptr %pb) {
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp ult i256 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ult_256(i256 %a, i256 %b, ptr %out) {
  %c = icmp ult i256 %a, %b
  %sel = select i1 %c, i256 %a, i256 %b
  store i256 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ult_256(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp ult i256 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ult_256(ptr %pa, i256 %b, i32 %x, i32 %y) {
  %a = load i256, ptr %pa
  %c = icmp ult i256 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ule_256(i256 %a, i256 %b) {
  %c = icmp ule i256 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ule_256(ptr %pa, ptr %pb) {
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp ule i256 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ule_256(i256 %a, i256 %b, ptr %out) {
  %c = icmp ule i256 %a, %b
  %sel = select i1 %c, i256 %a, i256 %b
  store i256 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ule_256(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp ule i256 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ule_256(ptr %pa, i256 %b, i32 %x, i32 %y) {
  %a = load i256, ptr %pa
  %c = icmp ule i256 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_ugt_256(i256 %a, i256 %b) {
  %c = icmp ugt i256 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_ugt_256(ptr %pa, ptr %pb) {
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp ugt i256 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_ugt_256(i256 %a, i256 %b, ptr %out) {
  %c = icmp ugt i256 %a, %b
  %sel = select i1 %c, i256 %a, i256 %b
  store i256 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_ugt_256(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp ugt i256 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_ugt_256(ptr %pa, i256 %b, i32 %x, i32 %y) {
  %a = load i256, ptr %pa
  %c = icmp ugt i256 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_uge_256(i256 %a, i256 %b) {
  %c = icmp uge i256 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_uge_256(ptr %pa, ptr %pb) {
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp uge i256 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_uge_256(i256 %a, i256 %b, ptr %out) {
  %c = icmp uge i256 %a, %b
  %sel = select i1 %c, i256 %a, i256 %b
  store i256 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_uge_256(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp uge i256 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_uge_256(ptr %pa, i256 %b, i32 %x, i32 %y) {
  %a = load i256, ptr %pa
  %c = icmp uge i256 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_slt_256(i256 %a, i256 %b) {
  %c = icmp slt i256 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_slt_256(ptr %pa, ptr %pb) {
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp slt i256 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_slt_256(i256 %a, i256 %b, ptr %out) {
  %c = icmp slt i256 %a, %b
  %sel = select i1 %c, i256 %a, i256 %b
  store i256 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_slt_256(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp slt i256 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_slt_256(ptr %pa, i256 %b, i32 %x, i32 %y) {
  %a = load i256, ptr %pa
  %c = icmp slt i256 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sle_256(i256 %a, i256 %b) {
  %c = icmp sle i256 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sle_256(ptr %pa, ptr %pb) {
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp sle i256 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sle_256(i256 %a, i256 %b, ptr %out) {
  %c = icmp sle i256 %a, %b
  %sel = select i1 %c, i256 %a, i256 %b
  store i256 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sle_256(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp sle i256 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sle_256(ptr %pa, i256 %b, i32 %x, i32 %y) {
  %a = load i256, ptr %pa
  %c = icmp sle i256 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sgt_256(i256 %a, i256 %b) {
  %c = icmp sgt i256 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sgt_256(ptr %pa, ptr %pb) {
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp sgt i256 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sgt_256(i256 %a, i256 %b, ptr %out) {
  %c = icmp sgt i256 %a, %b
  %sel = select i1 %c, i256 %a, i256 %b
  store i256 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sgt_256(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp sgt i256 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sgt_256(ptr %pa, i256 %b, i32 %x, i32 %y) {
  %a = load i256, ptr %pa
  %c = icmp sgt i256 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}

define i32 @v_sge_256(i256 %a, i256 %b) {
  %c = icmp sge i256 %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @b_sge_256(ptr %pa, ptr %pb) {
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp sge i256 %a, %b
  br i1 %c, label %t, label %f
t:
  ret i32 7
f:
  ret i32 11
}

define i32 @m_sge_256(i256 %a, i256 %b, ptr %out) {
  %c = icmp sge i256 %a, %b
  %sel = select i1 %c, i256 %a, i256 %b
  store i256 %sel, ptr %out
  %z = zext i1 %c to i32
  br i1 %c, label %t, label %f
t:
  %rt = add i32 %z, 7
  ret i32 %rt
f:
  %rf = add i32 %z, 11
  ret i32 %rf
}

define i32 @x_sge_256(ptr %pa, ptr %pb, i32 %k) {
entry:
  %a = load i256, ptr %pa
  %b = load i256, ptr %pb
  %c = icmp sge i256 %a, %b
  %z = zext i1 %c to i32
  %e = icmp eq i32 %k, 0
  br i1 %e, label %done, label %other
other:
  br i1 %c, label %yes, label %done
yes:
  %ry = add i32 %z, 100
  ret i32 %ry
done:
  %rd = phi i32 [ 1000, %entry ], [ %z, %other ]
  ret i32 %rd
}

define i32 @s_sge_256(ptr %pa, i256 %b, i32 %x, i32 %y) {
  %a = load i256, ptr %pa
  %c = icmp sge i256 %a, %b
  %r = select i1 %c, i32 %x, i32 %y
  ret i32 %r
}
