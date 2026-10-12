Vectors wider than 128 bits split into 128-bit pieces (isel/vector_legalize.py,
doc/x86_vectors.md): a lane-wise operation works on chunks of lanes that lie
in one piece of each operand, shuffles taking chunks apart and putting
results together where the pieces of the operands differ. Only the graph of
an operation without a packed form takes the scalar fallback.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o wide.s ${TESTDIR}/vector_wide.ll
  $ show() { sed -n "/^$1:/,/retq/p" wide.s; }
  $ show add_v8i32
  add_v8i32:
  \tmovups\t16(%rdi), %xmm0 (esc)
  \tmovups\t16(%rsi), %xmm1 (esc)
  \tpaddd\t%xmm1, %xmm0 (esc)
  \tmovups\t(%rdi), %xmm1 (esc)
  \tmovups\t(%rsi), %xmm2 (esc)
  \tpaddd\t%xmm2, %xmm1 (esc)
  \tmovups\t%xmm1, (%rdx) (esc)
  \tmovups\t%xmm0, 16(%rdx) (esc)
  \tretq (esc)
  $ show sext_v16i8_i32
  sext_v16i8_i32:
  \tmovups\t(%rdi), %xmm0 (esc)
  \txorps\t%xmm1, %xmm1 (esc)
  \txorps\t%xmm2, %xmm2 (esc)
  \tpcmpgtb\t%xmm0, %xmm2 (esc)
  \tmovaps\t%xmm0, %xmm3 (esc)
  \tpunpcklbw\t%xmm2, %xmm3 (esc)
  \txorps\t%xmm2, %xmm2 (esc)
  \tpcmpgtw\t%xmm3, %xmm2 (esc)
  \tpunpcklwd\t%xmm2, %xmm3 (esc)
  \tmovups\t%xmm3, (%rdx) (esc)
  \tmovaps\t%xmm0, %xmm2 (esc)
  \tpsrldq\t$4, %xmm2 (esc)
  \txorps\t%xmm3, %xmm3 (esc)
  \tpcmpgtb\t%xmm2, %xmm3 (esc)
  \tpunpcklbw\t%xmm3, %xmm2 (esc)
  \txorps\t%xmm3, %xmm3 (esc)
  \tpcmpgtw\t%xmm2, %xmm3 (esc)
  \tpunpcklwd\t%xmm3, %xmm2 (esc)
  \tmovups\t%xmm2, 16(%rdx) (esc)
  \tmovaps\t%xmm0, %xmm2 (esc)
  \tpsrldq\t$8, %xmm2 (esc)
  \txorps\t%xmm3, %xmm3 (esc)
  \tpcmpgtb\t%xmm2, %xmm3 (esc)
  \tpunpcklbw\t%xmm3, %xmm2 (esc)
  \txorps\t%xmm3, %xmm3 (esc)
  \tpcmpgtw\t%xmm2, %xmm3 (esc)
  \tpunpcklwd\t%xmm3, %xmm2 (esc)
  \tmovups\t%xmm2, 32(%rdx) (esc)
  \tpsrldq\t$12, %xmm0 (esc)
  \txorps\t%xmm2, %xmm2 (esc)
  \tpcmpgtb\t%xmm0, %xmm2 (esc)
  \tpunpcklbw\t%xmm2, %xmm0 (esc)
  \tpcmpgtw\t%xmm0, %xmm1 (esc)
  \tpunpcklwd\t%xmm1, %xmm0 (esc)
  \tmovups\t%xmm0, 48(%rdx) (esc)
  \tretq (esc)
  $ show trunc_v16i32_i16
  trunc_v16i32_i16:
  \tmovups\t(%rdi), %xmm0 (esc)
  \tpslld\t$16, %xmm0 (esc)
  \tpsrad\t$16, %xmm0 (esc)
  \tmovaps\t%xmm0, %xmm1 (esc)
  \tpackssdw\t%xmm0, %xmm1 (esc)
  \tmovups\t16(%rdi), %xmm0 (esc)
  \tpslld\t$16, %xmm0 (esc)
  \tpsrad\t$16, %xmm0 (esc)
  \tmovaps\t%xmm0, %xmm2 (esc)
  \tpackssdw\t%xmm0, %xmm2 (esc)
  \tpunpcklqdq\t%xmm2, %xmm1 (esc)
  \tmovups\t32(%rdi), %xmm0 (esc)
  \tmovups\t48(%rdi), %xmm2 (esc)
  \tmovups\t%xmm1, (%rdx) (esc)
  \tpslld\t$16, %xmm0 (esc)
  \tpsrad\t$16, %xmm0 (esc)
  \tmovaps\t%xmm0, %xmm1 (esc)
  \tpackssdw\t%xmm0, %xmm1 (esc)
  \tpslld\t$16, %xmm2 (esc)
  \tpsrad\t$16, %xmm2 (esc)
  \tmovaps\t%xmm2, %xmm0 (esc)
  \tpackssdw\t%xmm2, %xmm0 (esc)
  \tpunpcklqdq\t%xmm0, %xmm1 (esc)
  \tmovups\t%xmm1, 16(%rdx) (esc)
  \tretq (esc)
  $ show reduce_add_v8i32
  reduce_add_v8i32:
  \tmovups\t(%rdi), %xmm0 (esc)
  \tmovups\t16(%rdi), %xmm1 (esc)
  \tpaddd\t%xmm1, %xmm0 (esc)
  \tmovaps\t%xmm0, %xmm1 (esc)
  \tpsrldq\t$8, %xmm1 (esc)
  \tpaddd\t%xmm1, %xmm0 (esc)
  \tmovaps\t%xmm0, %xmm1 (esc)
  \tpsrldq\t$4, %xmm1 (esc)
  \tpaddd\t%xmm1, %xmm0 (esc)
  \tmovd\t%xmm0, %eax (esc)
  \tmovl\t%eax, (%rdx) (esc)
  \tretq (esc)
  $ show loop_v8i32
  loop_v8i32:
  \tmovups\t.Lconst.loop_v8i32.v128.00000007000000070000000700000007(%rip), %xmm0 (esc)
  \tpsrldq\t$4, %xmm0 (esc)
  \txorl\t%eax, %eax (esc)
  \txorps\t%xmm1, %xmm1 (esc)
  \tmovups\t.Lconst.loop_v8i32.v128.00000007000000070000000700000007(%rip), %xmm2 (esc)
  \txorps\t%xmm3, %xmm3 (esc)
  \t.p2align\t4 (esc)
  .LBB85_1:
  \tleaq\t(%rdi,%rax,4), %rcx (esc)
  \tmovups\t16(%rcx), %xmm4 (esc)
  \tmovaps\t%xmm4, %xmm5 (esc)
  \tpmuludq\t%xmm2, %xmm5 (esc)
  \tpshufd\t$136, %xmm5, %xmm5 (esc)
  \tpsrldq\t$4, %xmm4 (esc)
  \tpmuludq\t%xmm0, %xmm4 (esc)
  \tpshufd\t$136, %xmm4, %xmm4 (esc)
  \tpunpckldq\t%xmm4, %xmm5 (esc)
  \tpaddd\t%xmm5, %xmm3 (esc)
  \tmovups\t(%rcx), %xmm4 (esc)
  \tmovaps\t%xmm4, %xmm5 (esc)
  \tpmuludq\t%xmm2, %xmm5 (esc)
  \tpshufd\t$136, %xmm5, %xmm5 (esc)
  \tpsrldq\t$4, %xmm4 (esc)
  \tpmuludq\t%xmm0, %xmm4 (esc)
  \tpshufd\t$136, %xmm4, %xmm4 (esc)
  \tpunpckldq\t%xmm4, %xmm5 (esc)
  \tpaddd\t%xmm5, %xmm1 (esc)
  \taddq\t$8, %rax (esc)
  \tcmpq\t$32, %rax (esc)
  \tjb\t.LBB85_1 (esc)
  \tmovups\t%xmm1, (%rdx) (esc)
  \tmovups\t%xmm3, 16(%rdx) (esc)
  \tretq (esc)

Every function gives what llc's build gives for 200 pseudo-random inputs;
the expected lines are the output of the program built with `llc -O2
-mcpu=x86-64`, and for the haswell copy with `llc -O2`, whose fused
multiply-add rounds once.

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo || exit 80
  $ cg_test.py -o check.s ${TESTDIR}/vector_wide_check.ll
  $ cc -w -o wide wide.s check.s 2> /dev/null
  $ ./wide
  add_v8i32 b95497c0f9772925
  sub_v8i32 12e5ae1eb337b9ad
  and_v8i32 2a538f6224c42e73
  or_v8i32 809472e058184ab3
  xor_v8i32 d67bcd82bf6f4645
  mul_v8i32 ccadedb20bc7d1cb
  add_v16i16 00c09313109c2925
  sub_v16i16 ed128e1519f4b9ad
  and_v16i16 2a538f6224c42e73
  or_v16i16 809472e058184ab3
  xor_v16i16 d67bcd82bf6f4645
  mul_v16i16 0e1c78237bc7d1cb
  add_v4i64 f06f9aaff9772925
  sub_v4i64 e05e7443b337b9ad
  and_v4i64 2a538f6224c42e73
  or_v4i64 809472e058184ab3
  xor_v4i64 d67bcd82bf6f4645
  mul_v4i64 0a6577930bc7d1cb
  add_v16i32 634b3bc22e689e4b
  sub_v16i32 6e0fdb0e291862e9
  and_v16i32 a2545f437270c5da
  or_v16i32 21e4fe5c21330f66
  xor_v16i32 b0e81425e99c7851
  mul_v16i32 9798e1d80997ad3e
  add_v32i8 304a1b429d583a25
  sub_v32i8 e36597d91398c4ad
  and_v32i8 2a538f6224c42e73
  or_v32i8 809472e058184ab3
  xor_v32i8 d67bcd82bf6f4645
  shl_v8i32_3 94bebea5e35ccdf5
  lshr_v8i32_3 d199f55ab052b8b4
  ashr_v8i32_3 73ff8669f052b8b4
  shl_v16i16_3 46742e845fcccdf5
  lshr_v16i16_3 60394fe8e31998b4
  ashr_v16i16_3 2229c5c6a1a9f8b4
  shl_v4i64_3 c3c47d69e35ccdf5
  lshr_v4i64_3 532468da9052b8b4
  shl_v16i8_3 ac5aaaf6b78be1ad
  lshr_v16i8_3 4ef41748b34df85c
  ashr_v16i8_3 4f0b76216f259ffc
  shl_v32i8_3 a899cb199c0a60f5
  lshr_v32i8_3 9bee157263663134
  ashr_v32i8_3 fbe7773c141ec2b4
  fadd_v4double bb4983fb97730407
  fsub_v4double 62556765a659d0c3
  fmul_v4double 4cb6d213ce03e00d
  fdiv_v4double 086bb89ccb109c3a
  fneg_v4double ed601a3026b60637
  fadd_v8float 172744a76520e548
  fsub_v8float bfaffb4a010be821
  fmul_v8float 16dc0199f0592bf9
  fdiv_v8float 9640e5762ef52219
  fneg_v8float 617d648d26b60637
  fadd_v8double a26447cfc60ea527
  fsub_v8double 93f7ca8d073064f7
  fmul_v8double c6d796386811c64f
  fdiv_v8double 3c426697712a538d
  fneg_v8double 654da74803c025ca
  sext_v16i8_i32 225488f93ccb2b71
  zext_v16i8_i32 c61e5e12e5409271
  sext_v8i16_i64 94b8f224120cc371
  zext_v8i32_i64 107fd9562231dfbe
  sext_v32i8_i16 97f841a81d19c2be
  trunc_v8i64_i32 68e3e68a06c06b3b
  trunc_v16i32_i8 cbf089ebc0fbd309
  trunc_v32i16_i8 4a1e9d14c182323b
  trunc_v16i32_i16 2b0537b497176b3b
  sitofp_v8i32_float 93069dae27ccb83e
  sitofp_v8i32_double 0470b46e6b519725
  uitofp_v8i32_double 991031cb8dd19725
  fptrunc_v8double_float 523e0922806de8a3
  fpext_v8float_double 4d0143cbf8119725
  fptosi_v8float_i32 dc1dbb59520a3dd5
  deinterleave_v64i8 cf1ea9169c0017e5
  reverse_v8i32 5ca017c9a0d74db2
  interleave_v8i32 9abd39c058c654ab
  splat_v8i32 d747bc90b88eb560
  bitcast_v8i32_v4i64 18f51494da42cd7b
  extract_v8i32 d7e0b1067fa05f31
  reduce_add_v8i32 34c9d35439911162
  reduce_xor_v32i8 f3d2a333f1d18c41
  reduce_and_v4i64 32449025e45793bf
  reduce_or_v16i16 e4eb48b220e2c925
  reduce_add_v16i32 98fd79e777184a2a
  reduce_add_v32i8 684d7f2212a67701
  loop_v8i32 53f191fc506dd863
  build_v4i64 f06f9aaff9772925
  build_v8i32 ef56ef4cf9772925
  build_v16i16 8aaecfc53e4a2925
  build_v32i8 3121f39725e3b025
  build_v4double bb4983fb97730407
  build_v8float a9e56ffb6520e548
  trunc_v8i64_i8 b4c7ed232ce9cb85
  trunc_v16i64_i16 7a6af94b651e1f8a
  zext_v16i8_i64 5cf0564257ed2e1c
  sext_v8i8_i64 06aeac49a13a7ae2
  sext_v16i16_i64 59637ba3132d0a6d
  trunc_v32i32_i8 fa2d21a1728fe28a
  mul_v16i8 c57016ea7cf9d9a2
  mul_v32i8 45b45783ce5e0ecb
  mul_v8i8 b61309a0d437a091
  lshr_lanes_v4i64 1e3556e14dead7a3
  shl_lanes_v2i64 0433a269277c1b25
  lshr_lanes_v8i32 22ed90a4b8e4a07b
  ashr_lanes_v4i32 a088428eb8a6d7ed
  ashr_v4i64_13 1712ebd1217e5c41
  ashr_v2i64_63 8eb1a999b238080d
  zext_v3i8_i64 a66a5fd700d523b6
  fmuladd_v8float 111abb1fb3ff3e2f

  $ cg_test.py -o wide_avx.s ${TESTDIR}/vector_wide_avx.ll
  $ cc -w -o wide_avx wide_avx.s check.s 2> /dev/null
  $ ./wide_avx | grep -v fmuladd | diff - <(./wide | grep -v fmuladd) && echo same
  same
  $ ./wide_avx | grep fmuladd
  fmuladd_v8float 5852771451209a33

For nehalem (SSE4.2 without AVX): pshufb, pmovsx/pmovzx and pmulld.

  $ cg_test.py -o wide_sse4.s ${TESTDIR}/vector_wide_sse4.ll
  $ grep -cE 'pshufb|pmovsx|pmulld' wide_sse4.s
  45
  $ cc -w -o wide_sse4 wide_sse4.s check.s 2> /dev/null
  $ ./wide_sse4 | diff - <(./wide) && echo same
  same
