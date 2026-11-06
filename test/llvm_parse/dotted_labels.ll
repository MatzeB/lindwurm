; Labels that begin with dots, as LTO's inlining makes them: a pass prefixes
; a dot to a block name that already begins with one (`.loopexit8` becomes
; `..loopexit8_crit_edge.i`). LLVM prints them unquoted; `...` stays the
; ellipsis of a variadic declaration.
declare i32 @printf(ptr, ...)

define i32 @dotted(i1 %c) {
entry:
  br i1 %c, label %..loopexit8_crit_edge.i, label %...three

..loopexit8_crit_edge.i:
  br label %...three

...three:
  %r = phi i32 [ 1, %..loopexit8_crit_edge.i ], [ 2, %entry ]
  ret i32 %r
}
