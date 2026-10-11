; Two masks in one connected vector graph: one read by a bitcast to an
; integer, which takes movmskpd, and one compare whose lane 0 alone is read.
; A mask left <2 x i1> would take the graph, movmskpd included, to the
; scalar fallback, so the second compare becomes a packed one too.

define i32 @two_groups(ptr %p, ptr %q) {
  %a = load <2 x double>, ptr %p, align 16
  %b = load <2 x double>, ptr %q, align 16
  %c = fcmp olt <2 x double> %a, %b
  %m = bitcast <2 x i1> %c to i2
  %d = fcmp ogt <2 x double> %a, %b
  %e = extractelement <2 x i1> %d, i64 0
  %z = zext i1 %e to i32
  %w = zext i2 %m to i32
  %r = add i32 %z, %w
  ret i32 %r
}
