; A unit that defines a function libc also has: the executable exports it
; in .dynsym, with the index of .text as its section (test_bench.py).
define i32 @getopt_long_only(i32 %x) {
  ret i32 %x
}
