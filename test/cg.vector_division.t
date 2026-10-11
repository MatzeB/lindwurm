Division and remainder of vector lanes by one constant in every lane
(`select_constant_divrem()`, doc/x86_vectors.md): LLVM's multiply-high
sequences, `pmulhuw`/`pmulhw` for words, `pmuludq` of even and odd lanes for
dwords, bytes widened to words and packed back. Different divisors per lane
and qword lanes take the scalar fallback.

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o division.s ${TESTDIR}/vector_division.ll
  $ show() { sed -n "/^$1:/,/retq/p" $2; }
  $ show udiv_v8i16_5 division.s
  udiv_v8i16_5:
  \tmovups\t(%rdi), %xmm0 (esc)
  \tmovups\t.Lconst.udiv_v8i16_5.v128.cccdcccdcccdcccdcccdcccdcccdcccd(%rip), %xmm1 (esc)
  \tpmulhuw\t%xmm1, %xmm0 (esc)
  \tpsrlw\t$2, %xmm0 (esc)
  \tmovups\t%xmm0, (%rdx) (esc)
  \tretq (esc)
  $ show udiv_v16i8_5 division.s
  udiv_v16i8_5:
  \tmovups\t(%rdi), %xmm0 (esc)
  \txorps\t%xmm1, %xmm1 (esc)
  \tmovaps\t%xmm0, %xmm2 (esc)
  \tpunpcklbw\t%xmm1, %xmm2 (esc)
  \tpunpckhbw\t%xmm1, %xmm0 (esc)
  \tmovups\t.Lconst.udiv_v16i8_5.v128.00cd00cd00cd00cd00cd00cd00cd00cd(%rip), %xmm1 (esc)
  \tpmullw\t%xmm1, %xmm2 (esc)
  \tpmullw\t%xmm1, %xmm0 (esc)
  \tpsrlw\t$10, %xmm2 (esc)
  \tpsrlw\t$10, %xmm0 (esc)
  \tpackuswb\t%xmm0, %xmm2 (esc)
  \tmovups\t%xmm2, (%rdx) (esc)
  \tretq (esc)
  $ show sdiv_v4i32_m7 division.s
  sdiv_v4i32_m7:
  \tmovups\t(%rdi), %xmm0 (esc)
  \tmovups\t.Lconst.sdiv_v4i32_m7.v128.6db6db6d6db6db6d6db6db6d6db6db6d(%rip), %xmm1 (esc)
  \tpshufd\t$245, %xmm0, %xmm2 (esc)
  \tpmuludq\t%xmm1, %xmm2 (esc)
  \tpshufd\t$221, %xmm2, %xmm2 (esc)
  \tmovaps\t%xmm0, %xmm3 (esc)
  \tpmuludq\t%xmm1, %xmm3 (esc)
  \tpshufd\t$221, %xmm3, %xmm3 (esc)
  \tpunpckldq\t%xmm2, %xmm3 (esc)
  \tmovaps\t%xmm0, %xmm2 (esc)
  \tpsrad\t$31, %xmm2 (esc)
  \tandps\t%xmm1, %xmm2 (esc)
  \tpsubd\t%xmm2, %xmm3 (esc)
  \tpsubd\t%xmm0, %xmm3 (esc)
  \tpsrad\t$2, %xmm3 (esc)
  \tmovaps\t%xmm3, %xmm0 (esc)
  \tpsrld\t$31, %xmm0 (esc)
  \tpaddd\t%xmm0, %xmm3 (esc)
  \tmovups\t%xmm3, (%rdx) (esc)
  \tretq (esc)
  $ show urem_v8i32_120 division.s
  urem_v8i32_120:
  \tmovups\t.Lconst.urem_v8i32_120.v128.88888889888888898888888988888889(%rip), %xmm0 (esc)
  \tmovups\t(%rdi), %xmm1 (esc)
  \tpshufd\t$245, %xmm1, %xmm2 (esc)
  \tpmuludq\t%xmm0, %xmm2 (esc)
  \tpshufd\t$221, %xmm2, %xmm2 (esc)
  \tmovaps\t%xmm1, %xmm3 (esc)
  \tpmuludq\t%xmm0, %xmm3 (esc)
  \tpshufd\t$221, %xmm3, %xmm3 (esc)
  \tpunpckldq\t%xmm2, %xmm3 (esc)
  \tpsrld\t$6, %xmm3 (esc)
  \tmovaps\t%xmm3, %xmm2 (esc)
  \tpslld\t$7, %xmm2 (esc)
  \tpslld\t$3, %xmm3 (esc)
  \tpsubd\t%xmm3, %xmm2 (esc)
  \tpsubd\t%xmm2, %xmm1 (esc)
  \tmovups\t16(%rdi), %xmm2 (esc)
  \tmovups\t%xmm1, (%rdx) (esc)
  \tpshufd\t$245, %xmm2, %xmm1 (esc)
  \tpmuludq\t%xmm0, %xmm1 (esc)
  \tmovaps\t%xmm2, %xmm3 (esc)
  \tpmuludq\t%xmm0, %xmm3 (esc)
  \tpshufd\t$221, %xmm3, %xmm3 (esc)
  \tpshufd\t$221, %xmm1, %xmm1 (esc)
  \tpunpckldq\t%xmm1, %xmm3 (esc)
  \tpsrld\t$6, %xmm3 (esc)
  \tmovaps\t%xmm3, %xmm0 (esc)
  \tpslld\t$7, %xmm0 (esc)
  \tpslld\t$3, %xmm3 (esc)
  \tpsubd\t%xmm3, %xmm0 (esc)
  \tpsubd\t%xmm0, %xmm2 (esc)
  \tmovups\t%xmm2, 16(%rdx) (esc)
  \tretq (esc)
  $ show sdiv_v16i8_64 division.s
  sdiv_v16i8_64:
  \tmovups\t(%rdi), %xmm0 (esc)
  \txorps\t%xmm1, %xmm1 (esc)
  \tpcmpgtb\t%xmm0, %xmm1 (esc)
  \tpsrlw\t$2, %xmm1 (esc)
  \tmovups\t.Lconst.sdiv_v16i8_64.v128.3f3f3f3f3f3f3f3f3f3f3f3f3f3f3f3f(%rip), %xmm2 (esc)
  \tandps\t%xmm2, %xmm1 (esc)
  \tpaddb\t%xmm1, %xmm0 (esc)
  \tpsrlw\t$6, %xmm0 (esc)
  \tmovups\t.Lconst.sdiv_v16i8_64.v128.03030303030303030303030303030303(%rip), %xmm1 (esc)
  \tandps\t%xmm1, %xmm0 (esc)
  \tmovups\t.Lconst.sdiv_v16i8_64.v128.02020202020202020202020202020202(%rip), %xmm1 (esc)
  \txorps\t%xmm1, %xmm0 (esc)
  \tpsubb\t%xmm1, %xmm0 (esc)
  \tmovups\t%xmm0, (%rdx) (esc)
  \tretq (esc)

With SSE4.1, signed dwords multiply by `pmuldq`, and `pblendw` puts the
high halves together:

  $ cg_test.py -o division_sse4.s ${TESTDIR}/vector_division_sse4.ll
  $ show sdiv_v4i32_m7 division_sse4.s
  sdiv_v4i32_m7:
  \tmovups\t(%rdi), %xmm0 (esc)
  \tmovups\t.Lconst.sdiv_v4i32_m7.v128.6db6db6d6db6db6d6db6db6d6db6db6d(%rip), %xmm1 (esc)
  \tpshufd\t$245, %xmm0, %xmm2 (esc)
  \tpmuldq\t%xmm1, %xmm2 (esc)
  \tmovaps\t%xmm0, %xmm3 (esc)
  \tpmuldq\t%xmm1, %xmm3 (esc)
  \tpsrlq\t$32, %xmm3 (esc)
  \tpblendw\t$204, %xmm2, %xmm3 (esc)
  \tpsubd\t%xmm0, %xmm3 (esc)
  \tpsrad\t$2, %xmm3 (esc)
  \tmovaps\t%xmm3, %xmm0 (esc)
  \tpsrld\t$31, %xmm0 (esc)
  \tpaddd\t%xmm0, %xmm3 (esc)
  \tmovups\t%xmm3, (%rdx) (esc)
  \tretq (esc)

Every function gives what llc's build gives for every byte value in every
lane, the extremes of words and dwords, and pseudo-random inputs; the
expected lines are the output of the program built with `llc -O2`.

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo || exit 80
  $ cg_test.py -o check.s ${TESTDIR}/vector_division_check.ll
  $ cc -w -o division division.s check.s 2> /dev/null
  $ ./division
  udiv_v16i8_5 671037799a67a35e
  udiv_v16i8_120 e0e73a88371f9883
  udiv_v16i8_7 d05d88fe35014ea3
  udiv_v16i8_64 07bbd6c7ccb8d95c
  udiv_v16i8_1 5db2cddca886f220
  udiv_v16i8_255 74049da24e82ae99
  udiv_v16i8_128 4d23aeda64cd747e
  udiv_v8i16_5 eed250a033542024
  udiv_v8i16_120 5eaddf54046015a8
  udiv_v8i16_7 7e4c4b8f93e24c0e
  udiv_v8i16_64 b507a93152e33a78
  udiv_v8i16_1 5db2cddca886f220
  udiv_v8i16_65535 376434562ae43419
  udiv_v8i16_32768 df722f50424c8fd1
  udiv_v4i32_5 d10ad1231ac44e8e
  udiv_v4i32_120 185e1804ebc85b4d
  udiv_v4i32_7 9d1af23c05993b3d
  udiv_v4i32_64 0039b699a47d2a78
  udiv_v4i32_1 5db2cddca886f220
  udiv_v4i32_4294967295 c6f4d433b1a64a9f
  udiv_v4i32_2147483648 491e303b6079e677
  udiv_v32i8_5 f5ab615ce184dd1f
  udiv_v32i8_120 c23477e60f26b384
  udiv_v16i16_5 e3b80bf5e85f5d3e
  udiv_v16i16_120 866152be88a40e96
  udiv_v8i32_5 4a20e6ec311c927c
  udiv_v8i32_120 007ce0fd14a11ad8
  udiv_v8i8_5 258cce1427b8272f
  udiv_v8i8_120 0928f17459ad7527
  udiv_v4i16_5 ebb88cbe7f1a852e
  udiv_v4i16_120 0214a1d9040d7d73
  udiv_v2i32_5 c4b84cf2a9a82266
  udiv_v2i32_120 e80db82cf123eb0f
  urem_v16i8_5 dde2af8abf151f13
  urem_v16i8_120 4e5e75bef314b2d0
  urem_v16i8_7 78a6baa1c868c618
  urem_v16i8_64 c0b3d2e4dfcc2560
  urem_v16i8_1 ca662abe6cef6725
  urem_v16i8_255 bf40f1024ab53718
  urem_v16i8_128 ec6cff7a3c7108a0
  urem_v8i16_5 d27c2bce7b6680d1
  urem_v8i16_120 8ebb049257f09f58
  urem_v8i16_7 02fc1bad3371a495
  urem_v8i16_64 c40b1682af35f060
  urem_v8i16_1 ca662abe6cef6725
  urem_v8i16_65535 9e86843cf6d70e94
  urem_v8i16_32768 2990baad5cfff220
  urem_v4i32_5 3e473d4ba40988a9
  urem_v4i32_120 115bc57ebf683cf0
  urem_v4i32_7 1c3762fbe984cb5a
  urem_v4i32_64 6580ef35866ff060
  urem_v4i32_1 ca662abe6cef6725
  urem_v4i32_4294967295 d535083b1907c006
  urem_v4i32_2147483648 14273d94a886f220
  urem_v32i8_5 ef6c6430e5a1cd3d
  urem_v32i8_120 459be9ec221ea95f
  urem_v16i16_5 f6b4646e58407c20
  urem_v16i16_120 2fda5d19ed59993f
  urem_v8i32_5 a7170ae93b7f96f6
  urem_v8i32_120 83d4788cd47f788f
  urem_v8i8_5 c8a4e9b6498766a3
  urem_v8i8_120 851813c811e2dde9
  urem_v4i16_5 a4545574ebb0fe24
  urem_v4i16_120 6dde02003480c3f9
  urem_v2i32_5 61a2ca78e638f922
  urem_v2i32_120 5b8177a9d457f7b9
  sdiv_v16i8_5 3aad8b117cbf269f
  sdiv_v16i8_120 6c80566c29090678
  sdiv_v16i8_m7 0fe3bae92c718fb7
  sdiv_v16i8_64 f7d1bc7fa9d5ebb0
  sdiv_v16i8_m1 62ad8671e2549342
  sdiv_v16i8_m128 283eaf5c5b14b725
  sdiv_v16i8_3 07c99db2ef80c310
  sdiv_v8i16_5 42c5bb0bce84c470
  sdiv_v8i16_120 8e0e1a834c7a9c76
  sdiv_v8i16_m7 c154327f75c655b3
  sdiv_v8i16_64 3ec5a277505fdc73
  sdiv_v8i16_m1 aa7ddf89feb2da42
  sdiv_v8i16_m32768 4bbfb1ec9b94449f
  sdiv_v8i16_3 c6d4871485d24945
  sdiv_v4i32_5 81af1c4cdba1f814
  sdiv_v4i32_120 29e541acd3eee030
  sdiv_v4i32_m7 99b9051f687954e9
  sdiv_v4i32_64 cbca1631aab7adf4
  sdiv_v4i32_m1 85aadd1f2726da42
  sdiv_v4i32_m2147483648 badbb99896388d9f
  sdiv_v4i32_3 17f23b206804ea8b
  sdiv_v32i8_5 912cfd2d1c07f381
  sdiv_v32i8_120 2de393027c29bf04
  sdiv_v16i16_5 2512d74632c29dd5
  sdiv_v16i16_120 b55b0525031dad32
  sdiv_v8i32_5 8672b8eccf836efc
  sdiv_v8i32_120 cec70a542febd87f
  sdiv_v8i8_5 2dca97af315232b8
  sdiv_v8i8_120 9a40ee81d81a8adb
  sdiv_v4i16_5 772a689bdd611167
  sdiv_v4i16_120 7cca2a9f7cf51ac8
  sdiv_v2i32_5 4fd440baf86db8b3
  sdiv_v2i32_120 380a747dd0032cff
  srem_v16i8_5 22c937c6e6cf0f26
  srem_v16i8_120 80d266b6ae38ec38
  srem_v16i8_m7 9f96258be50e2010
  srem_v16i8_64 6e3543911e2bd760
  srem_v16i8_m1 ca662abe6cef6725
  srem_v16i8_m128 1be9bad35bd81920
  srem_v16i8_3 655738f7652efc81
  srem_v8i16_5 4ec42319212f6a89
  srem_v8i16_120 c80ae772cd929fc8
  srem_v8i16_m7 c15b3528d60cf862
  srem_v8i16_64 a5e3d3ec9db10da0
  srem_v8i16_m1 ca662abe6cef6725
  srem_v8i16_m32768 b880d3236521f220
  srem_v8i16_3 673574762cb61920
  srem_v4i32_5 a4b4c14259ac8b4b
  srem_v4i32_120 957cd5f65b84e008
  srem_v4i32_m7 466936ba2a7322b4
  srem_v4i32_64 b8df2544ff66ece0
  srem_v4i32_m1 ca662abe6cef6725
  srem_v4i32_m2147483648 44c6c8daa886f220
  srem_v4i32_3 b863f1495ce69f16
  srem_v32i8_5 77f090c7e76ac91b
  srem_v32i8_120 b21bf7afa27f642f
  srem_v16i16_5 9c187aa33ed44ce5
  srem_v16i16_120 b4ea5f0134bf079f
  srem_v8i32_5 e96b9a9cdfdd6260
  srem_v8i32_120 5b3a3220898e5297
  srem_v8i8_5 8ee664f135a035d8
  srem_v8i8_120 7727b078c08160a9
  srem_v4i16_5 b9f802b654857b25
  srem_v4i16_120 ceba00e22c8cbd01
  srem_v2i32_5 6b95c947f69c95d9
  srem_v2i32_120 d84663208bd9fe99

  $ cg_test.py -o division_avx.s ${TESTDIR}/vector_division_avx.ll
  $ cc -w -o division_avx division_avx.s check.s 2> /dev/null
  $ ./division_avx | diff - <(./division) && echo same
  same
  $ cc -w -o division_sse4 division_sse4.s check.s 2> /dev/null
  $ ./division_sse4 | diff - <(./division) && echo same
  same
