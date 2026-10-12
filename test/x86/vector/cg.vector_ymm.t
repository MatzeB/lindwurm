With AVX2, a vector graph whose operations keep their data in each 128-bit
half of a register takes 256-bit pieces in YMM registers
(doc/x86_vectors.md): selection gives its instructions their VEX 256-bit
forms. Copies, spills and reloads move all 32 bytes, and a function that
writes YMM registers clears their upper halves with `vzeroupper` before it
calls or returns.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o ymm.s ${TESTDIR}/vector_ymm.ll
  $ show() { sed -n "/^$1:/,/retq/p" ymm.s; }
A splat of a scalar is one broadcast, from memory where the scalar is
loaded:

  $ show splat_v8i32
  splat_v8i32:
  \tvmovups\t(%rdi), %ymm0 (esc)
  \tvpbroadcastd\t(%rsi), %ymm1 (esc)
  \tvpmulld\t%ymm1, %ymm0, %ymm0 (esc)
  \tvmovups\t%ymm0, (%rdx) (esc)
  \tvzeroupper (esc)
  \tretq (esc)
  $ show splat_v4double
  splat_v4double:
  \tvbroadcastsd\t(%rsi), %ymm0 (esc)
  \tvmulpd\t(%rdi), %ymm0, %ymm0 (esc)
  \tvmovups\t%ymm0, (%rdx) (esc)
  \tvzeroupper (esc)
  \tretq (esc)

A reduction adds the upper half to the lower one, which 128-bit
instructions read as the XMM register inside the YMM one, and goes on as for
128 bits:

  $ show reduce_add_v8i32
  reduce_add_v8i32:
  \tvmovups\t(%rdi), %ymm0 (esc)
  \tvmovups\t(%rsi), %ymm1 (esc)
  \tvpmulld\t%ymm1, %ymm0, %ymm0 (esc)
  \tvextracti128\t$1, %ymm0, %xmm1 (esc)
  \tvpaddd\t%xmm1, %xmm0, %xmm1 (esc)
  \tvpsrldq\t$8, %xmm1, %xmm0 (esc)
  \tvpaddd\t%xmm0, %xmm1, %xmm1 (esc)
  \tvpsrldq\t$4, %xmm1, %xmm0 (esc)
  \tvpaddd\t%xmm0, %xmm1, %xmm1 (esc)
  \tvmovd\t%xmm1, %eax (esc)
  \tmovl\t%eax, (%rdx) (esc)
  \tvzeroupper (esc)
  \tretq (esc)

Vectors of 128 bits stay in XMM registers next to 256-bit ones: extensions
read an XMM register (`vpmovzx`), truncations work in each half and join
them into one:

  $ show zext_v4i32_i64
  zext_v4i32_i64:
  \tvmovups\t(%rdi), %xmm0 (esc)
  \tvpmovzxdq\t%xmm0, %ymm0 (esc)
  \tvpaddq\t.Lconst.zext_v4i32_i64.v256.0000000000000003000000000000000300000000000000030000000000000003(%rip), %ymm0, %ymm0 (esc)
  \tvmovups\t%ymm0, (%rdx) (esc)
  \tvzeroupper (esc)
  \tretq (esc)
  $ show trunc_v8i32_i16
  trunc_v8i32_i16:
  \tvmovups\t.Lconst.trunc_v8i32_i16.v256.0000000100000001000000010000000100000001000000010000000100000001(%rip), %ymm0 (esc)
  \tvpaddd\t(%rdi), %ymm0, %ymm0 (esc)
  \tvpslld\t$16, %ymm0, %ymm0 (esc)
  \tvpsrad\t$16, %ymm0, %ymm0 (esc)
  \tvextracti128\t$1, %ymm0, %xmm1 (esc)
  \tvpackssdw\t%xmm1, %xmm0, %xmm1 (esc)
  \tvmovups\t%xmm1, (%rdx) (esc)
  \tvzeroupper (esc)
  \tretq (esc)

Lanes go out of and into the 128-bit half that holds them; a chain of
inserts builds each half in an XMM register and puts it in place:

  $ show extract_v8i32
  extract_v8i32:
  \tvmovups\t(%rdi), %ymm0 (esc)
  \tvmovups\t(%rsi), %ymm1 (esc)
  \tvpmulld\t%ymm1, %ymm0, %ymm0 (esc)
  \tvextracti128\t$1, %ymm0, %xmm1 (esc)
  \tvpextrd\t$2, %xmm1, %eax (esc)
  \tvextracti128\t$0, %ymm0, %xmm0 (esc)
  \tvpextrd\t$1, %xmm0, %ecx (esc)
  \taddl\t%ecx, %eax (esc)
  \tmovl\t%eax, (%rdx) (esc)
  \tvzeroupper (esc)
  \tretq (esc)
  $ show build_v4f64
  build_v4f64:
  \tvmovsd\t(%rdi), %xmm0 (esc)
  \tvmovsd\t24(%rdi), %xmm1 (esc)
  \tvshufpd\t$0, %xmm1, %xmm0, %xmm0 (esc)
  \tvxorps\t%ymm1, %ymm1, %ymm1 (esc)
  \tvinserti128\t$0, %xmm0, %ymm1, %ymm1 (esc)
  \tvmovsd\t40(%rdi), %xmm0 (esc)
  \tvmovsd\t56(%rdi), %xmm2 (esc)
  \tvshufpd\t$0, %xmm2, %xmm0, %xmm0 (esc)
  \tvinserti128\t$1, %xmm0, %ymm1, %ymm1 (esc)
  \tvmulpd\t(%rsi), %ymm1, %ymm1 (esc)
  \tvmovups\t%ymm1, (%rdx) (esc)
  \tvzeroupper (esc)
  \tretq (esc)

  $ show loop_v8i32
  loop_v8i32:
  \txorl\t%eax, %eax (esc)
  \tvxorps\t%ymm0, %ymm0, %ymm0 (esc)
  \tvmovups\t.Lconst.loop_v8i32.v256.0000000700000007000000070000000700000007000000070000000700000007(%rip), %ymm1 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tvmovups\t(%rdi,%rax,4), %ymm2 (esc)
  \tvpmulld\t%ymm1, %ymm2, %ymm2 (esc)
  \tvpaddd\t%ymm2, %ymm0, %ymm0 (esc)
  \taddq\t$8, %rax (esc)
  \tcmpq\t$56, %rax (esc)
  \tjb\t.LBB0_1 (esc)
  \tvmovups\t%ymm0, (%rdx) (esc)
  \tvzeroupper (esc)
  \tretq (esc)
  $ show call_v4i64
  call_v4i64:
  \tsubq\t$40, %rsp (esc)
  \tvmovups\t(%rdi), %ymm0 (esc)
  \tvpaddq\t(%rsi), %ymm0, %ymm1 (esc)
  \tvpsrlq\t$32, %ymm0, %ymm2 (esc)
  \tvpmuludq\t%ymm2, %ymm1, %ymm2 (esc)
  \tvpsrlq\t$32, %ymm1, %ymm3 (esc)
  \tvpmuludq\t%ymm0, %ymm3, %ymm3 (esc)
  \tvpaddq\t%ymm3, %ymm2, %ymm2 (esc)
  \tvpsllq\t$32, %ymm2, %ymm2 (esc)
  \tvpmuludq\t%ymm0, %ymm1, %ymm1 (esc)
  \tvpaddq\t%ymm2, %ymm1, %ymm0 (esc)
  \tvmovups\t%ymm0, (%rsp) (esc)
  \tmovq\t%rdx, 32(%rsp) (esc)
  \tvzeroupper (esc)
  \tcallq\topaque@PLT (esc)
  \tvmovups\t(%rsp), %ymm0 (esc)
  \tmovq\t32(%rsp), %rax (esc)
  \tvmovups\t%ymm0, (%rax) (esc)
  \taddq\t$40, %rsp (esc)
  \tvzeroupper (esc)
  \tretq (esc)

More values live across a call than there are registers, each in a 32-byte
slot:

  $ show pressure_v8f32 | grep -c 'vmovups.*%ymm[0-9]*, [0-9]*(%rsp)'
  20

With more broadcasts live in a loop than registers, XMM and YMM values take
registers from each other: evicting a value frees every register that
overlaps the one it is in.

  $ show splat_pressure | grep -c 'vmovups.*(%rsp)'
  12

The results are llc's:

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo || exit 80
  $ cg_test.py -o check.s ${TESTDIR}/vector_ymm_check.ll
  $ cc -w -o ymm ymm.s check.s 2> /dev/null
  $ ./ymm
  loop_v8i32 bdb21eb0660da0aa
  pressure_v8f32 dad0bdb4371cdc8e
  call_v4i64 5e6a9a12e154e2c5
  splat_v8i32 c0e74fedb88eb560
  splat_v4double 48d8f278d74f5c6e
  splat_v32i8 19986cd1e283ca7d
  splat_v16i16 0f39f62bdac2b560
  splat_v4i64 e9b4aa42b88eb560
  splat_v8float 62138b63b0551c85
  reduce_add_v8i32 63e0f9b03c998512
  reduce_add_v4i64 02b1a2a138d243df
  reduce_xor_v32i8 2a5f59077c5dc6dd
  reduce_or_v16i16 43105d5c4cfbe227
  reduce_add_v16i32 76bd5ca9e90ab5e1
  reduce_and_v8i32 b552deb52c41ea71
  sitofp_v8i32 3e91e0630cccb83e
  uitofp_v8i32 5d1cc78592069b49
  fptosi_v8f32 97bf9ea77d00e10c
  zext_v4i32_i64 79292a431440a21b
  sext_v8i16_i32 9b836fd9124e3227
  zext_v8i8_i32 5fd11b68f72d5172
  zext_v8i32_i64 09cba9cecf0f090c
  trunc_v4i64_i32 6d4789f7190acd4c
  trunc_v8i32_i16 375728021004ef80
  trunc_v16i16_i8 9e0d3d5fe94dcf80
  trunc_v8i64_i32 2b718358e60fdae3
  trunc_v4i64_i8 820b6b665aa33e89
  fpext_v4f32 8599dca438119725
  fptrunc_v4f64 250e8de21d36aa6c
  sitofp_v4i32_f64 2e065037d3119725
  fptosi_v4f64_i32 1267b6d2b6df0846
  zext_v16i16_i64 3535f015d1663159
  trunc_v16i64_i16 10d6dedeafab6d72
  splat_lane_v8f32 58f3a60074562788
  extract_v8i32 d7e0b1067fa05f31
  extract_v4f64 a7079eea21bf7be6
  build_v4f64 70e07832cecd9c07
  build_v8i32 8f15ddc43bf57f08
  extract_v32i8 c00f6346df1dc64d
  splat_pressure 70a5c9fe51479a53
