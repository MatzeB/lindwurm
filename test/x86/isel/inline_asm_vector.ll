target triple = "x86_64-unknown-linux-gnu"

; Inline assembly with operands in XMM and YMM registers (`x`), each
; function reading its vectors from %in and writing its result to %out.

; A 128-bit input: its low lane through a general register.
define void @asm_in128(ptr %in, ptr %out) #0 {
  %v = load <2 x i64>, ptr %in, align 16
  %r = call i64 asm "vmovq $1, $0", "=r,x"(<2 x i64> %v)
  store i64 %r, ptr %out, align 8
  ret void
}

; A 128-bit output from a general register.
define void @asm_out128(ptr %in, ptr %out) #0 {
  %x = load i64, ptr %in, align 8
  %r = call <2 x i64> asm "vmovq $1, $0", "=x,r"(i64 %x)
  store <2 x i64> %r, ptr %out, align 16
  ret void
}

; A tied 128-bit input: the output's register holds it.
define void @asm_tied128(ptr %in, ptr %out) #0 {
  %v = load <2 x i64>, ptr %in, align 16
  %r = call <2 x i64> asm "paddq $0, $0", "=x,0"(<2 x i64> %v)
  store <2 x i64> %r, ptr %out, align 16
  ret void
}

; 256 bits in and out, and a tied 256-bit input.
define void @asm_inout256(ptr %in, ptr %out) #0 {
  %v = load <4 x i64>, ptr %in, align 32
  %r = call <4 x i64> asm "vpaddq $1, $1, $0", "=x,x"(<4 x i64> %v)
  %t = call <4 x i64> asm "vpaddq $0, $1, $0", "=x,x,0"(<4 x i64> %v, <4 x i64> %r)
  store <4 x i64> %t, ptr %out, align 32
  ret void
}

; Two vector outputs, the second written before the input is read.
define void @asm_two128(ptr %in, ptr %out) #0 {
  %v = load <2 x i64>, ptr %in, align 16
  %r = call { <2 x i64>, <2 x i64> } asm "vpaddq $2, $2, $1\0Avmovdqa $2, $0", "=x,=&x,x"(<2 x i64> %v)
  %a = extractvalue { <2 x i64>, <2 x i64> } %r, 0
  %b = extractvalue { <2 x i64>, <2 x i64> } %r, 1
  store <2 x i64> %a, ptr %out, align 16
  %q = getelementptr i8, ptr %out, i64 16
  store <2 x i64> %b, ptr %q, align 16
  ret void
}

; A vector and a pointer out, the pointer tied to an input (xid's
; encodeAndAppendSSE).
define void @asm_vector_pointer(ptr %in, ptr %out) #0 {
  %r = call { <2 x i64>, ptr } asm "movdqa ($1), $0", "=x,=r,1"(ptr %in)
  %v = extractvalue { <2 x i64>, ptr } %r, 0
  store <2 x i64> %v, ptr %out, align 16
  ret void
}

; Two 256-bit outputs of carry-less products (abseil's CRC folding).
define void @asm_clmul256(ptr %in, ptr %out) #0 {
  %v = load <4 x i64>, ptr %in, align 32
  %r = call { <4 x i64>, <4 x i64> } asm "vpclmulqdq $$0x11, $2, $0, $1\0Avpclmulqdq $$0x00, $2, $0, $0", "=x,=&x,x,0"(<4 x i64> %v, <4 x i64> %v)
  %a = extractvalue { <4 x i64>, <4 x i64> } %r, 0
  %b = extractvalue { <4 x i64>, <4 x i64> } %r, 1
  store <4 x i64> %a, ptr %out, align 32
  %q = getelementptr i8, ptr %out, i64 32
  store <4 x i64> %b, ptr %q, align 32
  ret void
}

; Width modifiers: the XMM half of a YMM operand (`x`), the YMM register
; of an XMM one (`t`), and floats.
define void @asm_modifiers(ptr %in, ptr %out) #0 {
  %v = load <4 x i64>, ptr %in, align 32
  %low = call <2 x i64> asm "vmovdqa ${1:x}, ${0:x}", "=x,x"(<4 x i64> %v)
  store <2 x i64> %low, ptr %out, align 16
  %f = load <4 x float>, ptr %in, align 16
  %zero = call <4 x float> asm "vxorps ${0:t}, ${0:t}, ${0:t}", "=x"()
  %sum = fadd <4 x float> %f, %zero
  %q = getelementptr i8, ptr %out, i64 16
  store <4 x float> %sum, ptr %q, align 16
  ret void
}

; Named YMM registers for 256-bit values.
define void @asm_named256(ptr %in, ptr %out) #0 {
  %v = load <4 x i64>, ptr %in, align 32
  %r = call <4 x i64> asm "vmovdqa %ymm1, %ymm2", "={ymm2},{ymm1}"(<4 x i64> %v)
  store <4 x i64> %r, ptr %out, align 32
  ret void
}

attributes #0 = { "target-cpu"="haswell" "target-features"="+avx,+avx2,+pclmul,+vpclmulqdq" }
