target triple = "x86_64-unknown-linux-gnu"

define i64 @named_mask(i64 %v) "target-cpu"="skylake-avx512" {
  %r = call i64 asm "knotq $1, $0", "={k3},0"(i64 %v)
  ret i64 %r
}

define i32 @class_mask(i32 %a, i32 %b) "target-cpu"="skylake-avx512" {
  %r = call i32 asm "kxord $1, $2, $0", "=^Yk,^Yk,{k2}"(i32 %a, i32 %b)
  ret i32 %r
}

define i16 @foundation_only(i16 %v) "target-cpu"="knl" {
  ; Two fixed inputs of the same value require two physical mask homes.
  %r = call i16 asm "kandw $1, $2, $0", "=^Yk,{k1},{k2}"(i16 %v, i16 %v)
  ret i16 %r
}

define i1 @mask_bit(i1 %v) "target-cpu"="knl" {
  %r = call i1 asm "knotw $1, $0", "={k3},0"(i1 %v)
  ret i1 %r
}
