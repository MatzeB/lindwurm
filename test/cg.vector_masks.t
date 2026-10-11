Vector masks (isel/vector_masks.py, doc/x86_vectors.md): a compare makes an
integer mask, all ones or zeros in lanes as wide as its operands' (pcmpeq,
pcmpgt, with sign bits flipped for unsigned order, cmpps/cmppd); selects
blend under it (andps, andnps, orps), mask logic works on it, and a bitcast
to an integer or an or/and/xor reduction takes its sign bits with
movmskps/movmskpd/pmovmskb.

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o masks.s ${TESTDIR}/vector_masks.ll
  $ show() { sed -n "/^$1:/,/retq/p" masks.s; }
  $ show icmpc_ult_v8i32
  icmpc_ult_v8i32:
  \tmovups\t16(%rdi), %xmm0 (esc)
  \tmovups\t(%rdi), %xmm1 (esc)
  \tmovups\t.Lconst.icmpc_ult_v8i32.v128.80000000800000008000000080000000(%rip), %xmm2 (esc)
  \tmovaps\t%xmm0, %xmm3 (esc)
  \txorps\t%xmm2, %xmm3 (esc)
  \tmovaps\t%xmm1, %xmm4 (esc)
  \txorps\t%xmm2, %xmm4 (esc)
  \tmovups\t.Lconst.icmpc_ult_v8i32.v128.8000000a8000000a8000000a8000000a(%rip), %xmm2 (esc)
  \tmovaps\t%xmm2, %xmm5 (esc)
  \tpcmpgtd\t%xmm3, %xmm5 (esc)
  \tpcmpgtd\t%xmm4, %xmm2 (esc)
  \tmovaps\t%xmm5, %xmm3 (esc)
  \tandnps\t%xmm0, %xmm3 (esc)
  \tmovups\t.Lconst.icmpc_ult_v8i32.v128.00000001000000010000000100000001(%rip), %xmm0 (esc)
  \tandps\t%xmm0, %xmm5 (esc)
  \torps\t%xmm3, %xmm5 (esc)
  \tmovaps\t%xmm2, %xmm3 (esc)
  \tandps\t%xmm0, %xmm3 (esc)
  \tandnps\t%xmm1, %xmm2 (esc)
  \torps\t%xmm2, %xmm3 (esc)
  \tmovups\t%xmm3, (%rdx) (esc)
  \tmovups\t%xmm5, 16(%rdx) (esc)
  \tretq (esc)
  $ show fcmp_ueq_v4float
  fcmp_ueq_v4float:
  \tmovups\t(%rdi), %xmm0 (esc)
  \tmovups\t.Lconst.fcmp_ueq_v4float.v128.c0ffffffc0ffffffc0ffffffc0ffffff(%rip), %xmm1 (esc)
  \tandps\t%xmm1, %xmm0 (esc)
  \tmovups\t(%rsi), %xmm1 (esc)
  \tmovaps\t%xmm0, %xmm2 (esc)
  \tcmpps\t$0, %xmm1, %xmm2 (esc)
  \tmovaps\t%xmm0, %xmm3 (esc)
  \tcmpps\t$3, %xmm1, %xmm3 (esc)
  \torps\t%xmm3, %xmm2 (esc)
  \tmovaps\t%xmm2, %xmm3 (esc)
  \tandps\t%xmm0, %xmm3 (esc)
  \tandnps\t%xmm1, %xmm2 (esc)
  \torps\t%xmm2, %xmm3 (esc)
  \tmovups\t%xmm3, (%rdx) (esc)
  \tretq (esc)
  $ show bits_v16i8
  bits_v16i8:
  \tmovups\t(%rdi), %xmm0 (esc)
  \tmovups\t(%rsi), %xmm1 (esc)
  \tmovaps\t%xmm0, %xmm2 (esc)
  \tpcmpgtb\t%xmm1, %xmm2 (esc)
  \tmovups\t.Lconst.bits_v16i8.v128.80808080808080808080808080808080(%rip), %xmm1 (esc)
  \txorps\t%xmm1, %xmm0 (esc)
  \tmovups\t.Lconst.bits_v16i8.v128.b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2b2(%rip), %xmm1 (esc)
  \tpcmpgtb\t%xmm0, %xmm1 (esc)
  \torps\t%xmm1, %xmm2 (esc)
  \tpmovmskb\t%xmm2, %eax (esc)
  \tmovzwl\t%ax, %eax (esc)
  \tmovq\t%rax, (%rdx) (esc)
  \tretq (esc)
  $ show reduce_or_v8i32
  reduce_or_v8i32:
  \tmovups\t(%rdi), %xmm0 (esc)
  \tmovups\t(%rsi), %xmm1 (esc)
  \tmovaps\t%xmm0, %xmm2 (esc)
  \tpcmpgtd\t%xmm1, %xmm2 (esc)
  \tmovups\t.Lconst.reduce_or_v8i32.v128.80000000800000008000000080000000(%rip), %xmm1 (esc)
  \txorps\t%xmm1, %xmm0 (esc)
  \tmovups\t.Lconst.reduce_or_v8i32.v128.80000032800000328000003280000032(%rip), %xmm3 (esc)
  \tmovaps\t%xmm3, %xmm4 (esc)
  \tpcmpgtd\t%xmm0, %xmm4 (esc)
  \tandps\t%xmm4, %xmm2 (esc)
  \tmovups\t16(%rdi), %xmm0 (esc)
  \tmovaps\t%xmm0, %xmm4 (esc)
  \txorps\t%xmm1, %xmm4 (esc)
  \tpcmpgtd\t%xmm4, %xmm3 (esc)
  \tmovups\t16(%rsi), %xmm1 (esc)
  \tpcmpgtd\t%xmm1, %xmm0 (esc)
  \tandps\t%xmm3, %xmm0 (esc)
  \torps\t%xmm0, %xmm2 (esc)
  \tmovmskps\t%xmm2, %eax (esc)
  \ttestb\t%al, %al (esc)
  \tsetne\t(%rdx) (esc)
  \tretq (esc)

Without SSE4.2 a compare of 64-bit lanes takes the scalar fallback:

  $ show icmp_sgt_v2i64 | grep -c cmp
  3

Masks are decided per connected vector graph: one that stays `<N x i1>`
takes the graph to the scalar fallback, so where another mask of the graph
becomes integer lanes, a compare whose lanes are only extracted does too.

  $ cg_test.py ${TESTDIR}/vector_mask_graphs.ll | grep -c cmppd
  2

Every function gives what llc's build gives for 200 pseudo-random inputs;
the expected lines are the output of the program built with `llc -O2
-mcpu=x86-64`. The haswell copy compares 64-bit lanes packed and gives the
same.

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo || exit 80
  $ cg_test.py -o check.s ${TESTDIR}/vector_masks_check.ll
  $ cc -w -o masks masks.s check.s 2> /dev/null
  $ ./masks
  icmp_eq_v16i8 16b99ba94ba326b9
  icmp_ne_v16i8 2573d960342a1e8e
  icmp_sgt_v16i8 3ddf98bb7410963b
  icmp_sge_v16i8 3ddf98bb7410963b
  icmp_slt_v16i8 58e55a927022accc
  icmp_sle_v16i8 58e55a927022accc
  icmp_ugt_v16i8 6c599d3c32b2457d
  icmp_uge_v16i8 6c599d3c32b2457d
  icmp_ult_v16i8 3844562538ada062
  icmp_ule_v16i8 3844562538ada062
  icmp_eq_v8i16 d8055e329df58ab9
  icmp_ne_v8i16 2573d960342a1e8e
  icmp_sgt_v8i16 f0d5f06d26567c20
  icmp_sge_v8i16 f0d5f06d26567c20
  icmp_slt_v8i16 8edb6cbb22bdb7c7
  icmp_sle_v8i16 8edb6cbb22bdb7c7
  icmp_ugt_v8i16 09b7d4270df89995
  icmp_uge_v8i16 09b7d4270df89995
  icmp_ult_v8i16 bf3a8382603a51ba
  icmp_ule_v8i16 bf3a8382603a51ba
  icmp_eq_v4i32 9bca2869bf508ab9
  icmp_ne_v4i32 2573d960342a1e8e
  icmp_sgt_v4i32 f2aafa6d96a011c4
  icmp_sge_v4i32 f2aafa6d96a011c4
  icmp_slt_v4i32 2f9522e1d086d9d3
  icmp_sle_v4i32 2f9522e1d086d9d3
  icmp_ugt_v4i32 bcdc1f4154b32d27
  icmp_uge_v4i32 bcdc1f4154b32d27
  icmp_ult_v4i32 71e08ca5e579a0ac
  icmp_ule_v4i32 71e08ca5e579a0ac
  icmp_eq_v8i32 40285c28efea298d
  icmp_ne_v8i32 ed601a3026b60637
  icmp_sgt_v8i32 892245a9731d624c
  icmp_sge_v8i32 892245a9731d624c
  icmp_slt_v8i32 45fc3e5b0f661c5e
  icmp_sle_v8i32 45fc3e5b0f661c5e
  icmp_ugt_v8i32 6a6602aacfcd59d6
  icmp_uge_v8i32 6a6602aacfcd59d6
  icmp_ult_v8i32 32f2a05ebf57b188
  icmp_ule_v8i32 32f2a05ebf57b188
  icmp_eq_v32i8 ca793714e094798d
  icmp_ne_v32i8 ed601a3026b60637
  icmp_sgt_v32i8 58ddcfb0032cff73
  icmp_sge_v32i8 58ddcfb0032cff73
  icmp_slt_v32i8 d4c6546039497e39
  icmp_sle_v32i8 d4c6546039497e39
  icmp_ugt_v32i8 1fc7c5643bc0336c
  icmp_uge_v32i8 1fc7c5643bc0336c
  icmp_ult_v32i8 906ba63bc3b86576
  icmp_ule_v32i8 906ba63bc3b86576
  icmp_eq_v16i16 9d5331b576bd298d
  icmp_ne_v16i16 ed601a3026b60637
  icmp_sgt_v16i16 01ba385a70a5404f
  icmp_sge_v16i16 01ba385a70a5404f
  icmp_slt_v16i16 0ab72d63feca7bb1
  icmp_sle_v16i16 0ab72d63feca7bb1
  icmp_ugt_v16i16 a2c2af95da897641
  icmp_uge_v16i16 a2c2af95da897641
  icmp_ult_v16i16 75e9e4bb89ab9c0f
  icmp_ule_v16i16 75e9e4bb89ab9c0f
  icmp_eq_v2i64 982776bebf508ab9
  icmp_ne_v2i64 2573d960342a1e8e
  icmp_sgt_v2i64 8004edd92697381a
  icmp_sge_v2i64 8004edd92697381a
  icmp_slt_v2i64 5e7e31e2b0d96acd
  icmp_sle_v2i64 5e7e31e2b0d96acd
  icmp_ugt_v2i64 101c1dd637ad17ae
  icmp_uge_v2i64 101c1dd637ad17ae
  icmp_ult_v2i64 5198adbdb843544d
  icmp_ule_v2i64 5198adbdb843544d
  icmp_eq_v4i64 b2b5d7cbefea298d
  icmp_ne_v4i64 ed601a3026b60637
  icmp_sgt_v4i64 c4190b7e5486c8c0
  icmp_sge_v4i64 c4190b7e5486c8c0
  icmp_slt_v4i64 c7466d8948e07aaa
  icmp_sle_v4i64 c7466d8948e07aaa
  icmp_ugt_v4i64 3c6a04c70ce7fa4a
  icmp_uge_v4i64 3c6a04c70ce7fa4a
  icmp_ult_v4i64 abb0831fb789880c
  icmp_ule_v4i64 abb0831fb789880c
  icmpc_ult_v8i32 ed601a3026b60637
  icmpc_ugt_v8i32 7880c620496b6d45
  icmpc_slt_v8i32 0bb7b21e146a4260
  icmpc_eq_v8i32 ed601a3026b60637
  icmpc_sge_v8i32 516f6140a8a6301a
  icmpc_ult_v16i8 faca54eb5b76da52
  icmpc_ugt_v16i8 f3f6dc13f7e1cf89
  icmpc_slt_v16i8 869f4e9b1436b009
  icmpc_eq_v16i8 3e0338d1f1d9c569
  icmpc_sge_v16i8 fdd99a1e7bec5815
  icmpc_ult_v16i16 ed601a3026b60637
  icmpc_ugt_v16i16 8f737a57a959319e
  icmpc_slt_v16i16 b04a88224a8c1393
  icmpc_eq_v16i16 ed601a3026b60637
  icmpc_sge_v16i16 214cd8d2757faded
  fcmp_oeq_v4float 669f8a280bdc6102
  fcmp_ogt_v4float c06788b82ca23f86
  fcmp_oge_v4float c06788b82ca23f86
  fcmp_olt_v4float a6f3e6390642b9ba
  fcmp_ole_v4float a6f3e6390642b9ba
  fcmp_one_v4float 5a57a74be52a1e8e
  fcmp_ord_v4float 5a57a74be52a1e8e
  fcmp_ueq_v4float 8a9f0d720bdc6102
  fcmp_ugt_v4float 8cf9406e2ca23f86
  fcmp_uge_v4float 8cf9406e2ca23f86
  fcmp_ult_v4float ff9f2c230642b9ba
  fcmp_ule_v4float ff9f2c230642b9ba
  fcmp_une_v4float 578d7065e52a1e8e
  fcmp_uno_v4float 8a9f0d720bdc6102
  fcmp_true_v4float 578d7065e52a1e8e
  fcmp_false_v4float 669f8a280bdc6102
  fcmp_oeq_v2double 669f8a280bdc6102
  fcmp_ogt_v2double a33c02dd354e2676
  fcmp_oge_v2double a33c02dd354e2676
  fcmp_olt_v2double 2df8392702e5920a
  fcmp_ole_v2double 2df8392702e5920a
  fcmp_one_v2double 6073d960342a1e8e
  fcmp_ord_v2double 6073d960342a1e8e
  fcmp_ueq_v2double 669f8a280bdc6102
  fcmp_ugt_v2double a33c02dd354e2676
  fcmp_uge_v2double a33c02dd354e2676
  fcmp_ult_v2double 2df8392702e5920a
  fcmp_ule_v2double 2df8392702e5920a
  fcmp_une_v2double 6073d960342a1e8e
  fcmp_uno_v2double 669f8a280bdc6102
  fcmp_true_v2double 6073d960342a1e8e
  fcmp_false_v2double 669f8a280bdc6102
  fcmp_oeq_v8float edacee411d5b1de7
  fcmp_ogt_v8float fcf9101196de21fb
  fcmp_oge_v8float fcf9101196de21fb
  fcmp_olt_v8float 3ca855c5a6a010df
  fcmp_ole_v8float 3ca855c5a6a010df
  fcmp_one_v8float 3895e18c276c6ca3
  fcmp_ord_v8float 3895e18c276c6ca3
  fcmp_ueq_v8float 2b44c090e4449a43
  fcmp_ugt_v8float c12e1a31d3bb581f
  fcmp_uge_v8float c12e1a31d3bb581f
  fcmp_ult_v8float a4e470c9fe883f6b
  fcmp_ule_v8float a4e470c9fe883f6b
  fcmp_une_v8float 932655441bb60637
  fcmp_uno_v8float 2b44c090e4449a43
  fcmp_true_v8float 932655441bb60637
  fcmp_false_v8float edacee411d5b1de7
  fcmp_oeq_v4double edacee411d5b1de7
  fcmp_ogt_v4double 885fbe2bd8622a3b
  fcmp_oge_v4double 885fbe2bd8622a3b
  fcmp_olt_v4double adcbde0081f0bdcb
  fcmp_ole_v4double adcbde0081f0bdcb
  fcmp_one_v4double 56601a3026b60637
  fcmp_ord_v4double 56601a3026b60637
  fcmp_ueq_v4double edacee411d5b1de7
  fcmp_ugt_v4double 885fbe2bd8622a3b
  fcmp_uge_v4double 885fbe2bd8622a3b
  fcmp_ult_v4double adcbde0081f0bdcb
  fcmp_ule_v4double adcbde0081f0bdcb
  fcmp_une_v4double 56601a3026b60637
  fcmp_uno_v4double edacee411d5b1de7
  fcmp_true_v4double 56601a3026b60637
  fcmp_false_v4double edacee411d5b1de7
  logic_v4i32 054ba7edcbfac8aa
  zext_v4i32 988415ec444348a5
  bits_v4i32 6ce985a0641ea5a3
  reduce_or_v4i32 7501636cb8119725
  reduce_and_v4i32 be2d290bc6e06da5
  reduce_xor_v4i32 7501636cb8119725
  extract_v4i32 eedc06934710a7a5
  trunc_v4i32 0681b8c48b597ad6
  logic_v8i32 a483bae1225915e3
  zext_v8i32 6bb86d4f5ecda559
  bits_v8i32 7d3133ee09784603
  reduce_or_v8i32 7501636cb8119725
  reduce_and_v8i32 7501636cb8119725
  reduce_xor_v8i32 7501636cb8119725
  extract_v8i32 0502b6ba9d2ba2a4
  trunc_v8i32 17154a3bac52d5c7
  logic_v16i8 1f95072f92c7291a
  zext_v16i8 4dfbd346ddbbf6aa
  bits_v16i8 a0425453ddb2a2e2
  reduce_or_v16i8 b7cab5858810e524
  reduce_and_v16i8 7501636cb8119725
  reduce_xor_v16i8 af60c4c9c195a425
  extract_v16i8 1c9b1118d71623a5
  trunc_v16i8 0f396e25d6c102d6
  logic_v32i8 2a3584a0c83aad43
  zext_v32i8 53a383ce4a2bdada
  bits_v32i8 e6a1d02eee9da2e2
  reduce_or_v32i8 09a90a6ad0ea6525
  reduce_and_v32i8 7501636cb8119725
  reduce_xor_v32i8 66b02963be31e8a4
  extract_v32i8 637bde2e4fade724
  trunc_v32i8 104f1acf091a7dc7
  logic_v8i16 0ea4e5fc4e72ebc2
  zext_v8i16 d2942f871722a7f5
  bits_v8i16 1ad33f03e1de22cd
  reduce_or_v8i16 137360872ff8dd24
  reduce_and_v8i16 137360872ff8dd24
  reduce_xor_v8i16 137360872ff8dd24
  extract_v8i16 52d92167f5d1aaa4
  trunc_v8i16 a96beb28e8ea7ad6
  logic_v4i64 17ebf3c94fde84eb
  zext_v4i64 07a81486c1a981c2
  bits_v4i64 3d42a22a84179728
  reduce_or_v4i64 7501636cb8119725
  reduce_and_v4i64 b31eea165ba4a8a5
  reduce_xor_v4i64 7501636cb8119725
  extract_v4i64 acbf7ebad7996f25
  trunc_v4i64 d293edc3ac52d5c7
  logic_v16i32 9a2f9387dcb99916
  zext_v16i32 7c6ac3f255b632e8
  bits_v16i32 0a95d6da78eca003
  reduce_or_v16i32 7501636cb8119725
  reduce_and_v16i32 7501636cb8119725
  reduce_xor_v16i32 7501636cb8119725
  extract_v16i32 3fd464ad5e83ab24
  trunc_v16i32 89fb57d6bfb5fbd2
  loop_mask_v8i32 45f21d94e88492a0
  hex_v32i8 828d4ce1d16230a8

  $ cg_test.py -o masks_avx.s ${TESTDIR}/vector_masks_avx.ll
  $ grep -c 'vpcmpgtq' masks_avx.s
  42
  $ cc -w -o masks_avx masks_avx.s check.s 2> /dev/null
  $ ./masks_avx | diff - <(./masks) && echo same
  same

For nehalem (SSE4.2 without AVX): blends are pblendvb, whose mask is XMM0.

  $ cg_test.py -o masks_sse4.s ${TESTDIR}/vector_masks_sse4.ll
  $ grep -c 'pblendvb' masks_sse4.s
  283
  $ cc -w -o masks_sse4 masks_sse4.s check.s 2> /dev/null
  $ ./masks_sse4 | diff - <(./masks) && echo same
  same
