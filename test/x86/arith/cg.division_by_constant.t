Division and remainder by constants (`_divide_by_constant()` in x86/isel,
`isel/magic_division.py`). An even divisor whose magic number would need one
bit more shifts the dividend right by its trailing zero bits first, as llc
does: 10^9 = 2^9 * 1953125 needs neither the saturating increment nor the
fix-up then.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o division.s ${TESTDIR}/division_by_constant.ll
  $ show() { sed -n "/^$1:/,/retq/p" division.s; }
  $ show udiv64_bmi2_1000000000
  udiv64_bmi2_1000000000:
  \tmovq\t%rdi, %rdx (esc)
  \tshrq\t$9, %rdx (esc)
  \tmovabsq\t$19342813113834067, %rax (esc)
  \tmulxq\t%rax, %rax, %rax (esc)
  \tshrq\t$11, %rax (esc)
  \tretq (esc)
  $ show urem64_1000000000
  urem64_1000000000:
  \tmovq\t%rdi, %rax (esc)
  \tshrq\t$9, %rax (esc)
  \tmovabsq\t$19342813113834067, %rcx (esc)
  \tmulq\t%rcx (esc)
  \tshrq\t$11, %rdx (esc)
  \timulq\t$1000000000, %rdx, %rdx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsubq\t%rdx, %rax (esc)
  \tretq (esc)
  $ show udiv32_14
  udiv32_14:
  \tmovq\t%rdi, %rax (esc)
  \tshrl\t$1, %eax (esc)
  \tmovl\t$2454267027, %ecx (esc)
  \timulq\t%rcx, %rax (esc)
  \tshrq\t$34, %rax (esc)
  \tretq (esc)

The odd 7 still multiplies the incremented dividend, which saturates at 64
bits:

  $ show udiv64_7
  udiv64_7:
  \tmovq\t%rdi, %rax (esc)
  \taddq\t$1, %rax (esc)
  \tsbbq\t$0, %rax (esc)
  \tmovabsq\t$10540996613548315209, %rcx (esc)
  \tmulq\t%rcx (esc)
  \tmovq\t%rdx, %rax (esc)
  \tshrq\t$2, %rax (esc)
  \tretq (esc)

An exact division multiplies by the inverse of the divisor's odd part, after
a shift for its factors of two:

  $ show udivx64_24
  udivx64_24:
  \tmovq\t%rdi, %rax (esc)
  \tshrq\t$3, %rax (esc)
  \tmovabsq\t$12297829382473034411, %rcx (esc)
  \timulq\t%rcx, %rax (esc)
  \tretq (esc)
  $ show sdivx32_m12
  sdivx32_m12:
  \tsarl\t$2, %edi (esc)
  \timull\t$1431655765, %edi, %eax (esc)
  \tretq (esc)

A signed quotient's sign bit is read before the last arithmetic shift, so the
two run side by side:

  $ show sdiv64_7
  sdiv64_7:
  \tmovq\t%rdi, %rax (esc)
  \tmovabsq\t$5270498306774157605, %rcx (esc)
  \timulq\t%rcx (esc)
  \tmovq\t%rdx, %rax (esc)
  \tshrq\t$63, %rax (esc)
  \tsarq\t$1, %rdx (esc)
  \taddq\t%rdx, %rax (esc)
  \tretq (esc)

A signed division by a power of two above 2 biases a negative dividend with a
`cmov`, as llc does; the remainder masks the biased dividend:

  $ show sdiv64_m8
  sdiv64_m8:
  \ttestq\t%rdi, %rdi (esc)
  \tleaq\t7(%rdi), %rax (esc)
  \tcmovnsq\t%rdi, %rax (esc)
  \tsarq\t$3, %rax (esc)
  \tnegq\t%rax (esc)
  \tretq (esc)
  $ show srem32_8
  srem32_8:
  \ttestl\t%edi, %edi (esc)
  \tleal\t7(%rdi), %eax (esc)
  \tcmovnsl\t%edi, %eax (esc)
  \tandl\t$4294967288, %eax (esc)
  \tsubl\t%eax, %edi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)

Every function gives what llc's build gives for dividends of its width: all
of them at 8 and 16 bits; at 32 and 64 boundaries, multiples of the divisor
and their neighbours, and pseudo-random values of every magnitude. The
expected lines are the output of the program built with `llc -O2`.

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw bmi2 /proc/cpuinfo || exit 80
  $ cg_test.py -o check.s ${TESTDIR}/division_by_constant_check.ll
  $ cc -w -o division division.s check.s 2> /dev/null
  $ ./division
  udiv8_1                  4242dc5249c33625
  udiv8_2                  0e3683759d531325
  udiv8_3                  1e588c6f6137f2e6
  udiv8_4                  315b2232f2c9ea25
  udiv8_5                  5995e00f37093aa5
  udiv8_6                  1c1ed82a57b7d553
  udiv8_7                  ce452368f2fee321
  udiv8_8                  8aaa66ca4ef899a5
  udiv8_10                 8cbd06dc655887f3
  udiv8_12                 ecf34a5c967ca119
  udiv8_14                 8ae9451932b8cc6b
  udiv8_24                 4814777619f3ef8d
  udiv8_28                 9988260b96bf8939
  udiv8_60                 d4f3ad42872f818d
  udiv8_100                037610aec7f39949
  udiv8_127                38e1276d5e8c6068
  udiv8_255                d80ac558736bb572
  udiv8_254                d80761587368d5af
  udiv8_128                f0a2521be20307a5
  udiv8_129                cd2dbd8b82f9e4a4
  udiv8_192                08d08c55aa5b3f65
  urem8_1                  d80ac658736bb725
  urem8_2                  79efd4508e0be925
  urem8_3                  4badaf0221a098b4
  urem8_4                  80db3c4e2b86c625
  urem8_5                  c5e25acba2e94f4d
  urem8_6                  19b6a7db624a8a9d
  urem8_7                  a836d16613ca5fa5
  urem8_8                  e5c9d4e774097e25
  urem8_10                 0f899a0bf654d695
  urem8_12                 23d28e26a7c992b5
  urem8_14                 c09b7774ce57d3fd
  urem8_24                 af74f7a078fdfd85
  urem8_28                 a8196793fccaf7d5
  urem8_60                 d4956a2b2994f385
  urem8_100                12db1013835a4105
  urem8_127                166495206110ab7c
  urem8_255                42424d5249c24328
  urem8_254                3f78a2524763ed39
  urem8_128                cecea146e86b0625
  urem8_129                ad6c9ca7aff1275a
  urem8_192                60e5487269539d25
  sdiv8_1                  4242dc5249c33625
  sdiv8_2                  42af91b3247cf1e5
  sdiv8_3                  c932fa780ccb0905
  sdiv8_4                  540ec641889a5a85
  sdiv8_5                  fee2d6df7be250f4
  sdiv8_6                  29f3eae6b2c19886
  sdiv8_7                  849af6fdd67646dd
  sdiv8_8                  e4c6c8ca269fb5d5
  sdiv8_10                 ab38630c781d9d11
  sdiv8_12                 45df4d9272494a83
  sdiv8_14                 e6906be7438d9efa
  sdiv8_24                 ccc1db2ccbd331ee
  sdiv8_28                 0e80a440bda020e9
  sdiv8_60                 071ddf443256e1ab
  sdiv8_100                0f44d5ee8692ef8a
  sdiv8_127                e9967fbd1f5769f8
  sdiv8_m1                 76df5f9583792225
  sdiv8_m2                 93ae764006a107e5
  sdiv8_m3                 f27d67a33b566249
  sdiv8_m7                 036b19e5bbcae919
  sdiv8_m8                 1dafcc707ddca775
  sdiv8_m10                1f80d83819b7fa79
  sdiv8_m12                a0cc5dd19c4e80e7
  sdiv8_126                16ab19606dfb1bb2
  sdiv8_m128               e5c5494ef1913524
  sdiv8_m127               b848e3e7e3d1c0ae
  sdiv8_64                 48dd92db0d6deadb
  sdiv8_m64                dcf73e98d0c877a7
  srem8_1                  d80ac658736bb725
  srem8_2                  b9b4330031dbbf25
  srem8_3                  60847808d3b53785
  srem8_4                  2d148a5bc7e664a5
  srem8_5                  590daca6085077fe
  srem8_6                  963e9074ebdf4497
  srem8_7                  f85119c81ff848cd
  srem8_8                  ab7c92a3793510a5
  srem8_10                 6c1589b210298a05
  srem8_12                 a1ce9f023807e4bd
  srem8_14                 fda1c3cfc5363867
  srem8_24                 5b1051cbf87d3b5d
  srem8_28                 2d0e55bf42ce5915
  srem8_60                 ca6a2b308d934fdd
  srem8_100                1d0928ea7b1ed4b1
  srem8_127                3ebe86cc14098f5c
  srem8_m1                 d80ac658736bb725
  srem8_m2                 b9b4330031dbbf25
  srem8_m3                 60847808d3b53785
  srem8_m7                 f85119c81ff848cd
  srem8_m8                 ab7c92a3793510a5
  srem8_m10                6c1589b210298a05
  srem8_m12                a1ce9f023807e4bd
  srem8_126                8daae7f85dc2c407
  srem8_m128               389be17a99d1d5a5
  srem8_m127               3ebe86cc14098f5c
  srem8_64                 7437523a8f4046a5
  srem8_m64                7437523a8f4046a5
  udivx8_1                 4242dc5249c33625
  udivx8_2                 0e3683759d531325
  udivx8_3                 1e588c6f6137f2e6
  udivx8_4                 315b2232f2c9ea25
  udivx8_5                 5995e00f37093aa5
  udivx8_6                 1c1ed82a57b7d553
  udivx8_7                 ce452368f2fee321
  udivx8_8                 8aaa66ca4ef899a5
  udivx8_10                8cbd06dc655887f3
  udivx8_12                ecf34a5c967ca119
  udivx8_14                8ae9451932b8cc6b
  udivx8_24                4814777619f3ef8d
  udivx8_28                9988260b96bf8939
  udivx8_60                d4f3ad42872f818d
  udivx8_100               037610aec7f39949
  udivx8_127               38e1276d5e8c6068
  udivx8_255               d80ac558736bb572
  udivx8_254               d80761587368d5af
  udivx8_128               f0a2521be20307a5
  udivx8_129               cd2dbd8b82f9e4a4
  udivx8_192               08d08c55aa5b3f65
  sdivx8_1                 4242dc5249c33625
  sdivx8_2                 42af91b3247cf1e5
  sdivx8_3                 c932fa780ccb0905
  sdivx8_4                 540ec641889a5a85
  sdivx8_5                 fee2d6df7be250f4
  sdivx8_6                 29f3eae6b2c19886
  sdivx8_7                 849af6fdd67646dd
  sdivx8_8                 e4c6c8ca269fb5d5
  sdivx8_10                ab38630c781d9d11
  sdivx8_12                45df4d9272494a83
  sdivx8_14                e6906be7438d9efa
  sdivx8_24                ccc1db2ccbd331ee
  sdivx8_28                0e80a440bda020e9
  sdivx8_60                071ddf443256e1ab
  sdivx8_100               0f44d5ee8692ef8a
  sdivx8_127               e9967fbd1f5769f8
  sdivx8_m1                4b16e90f7d7860c7
  sdivx8_m2                93ae764006a107e5
  sdivx8_m3                f27d67a33b566249
  sdivx8_m7                036b19e5bbcae919
  sdivx8_m8                1dafcc707ddca775
  sdivx8_m10               1f80d83819b7fa79
  sdivx8_m12               a0cc5dd19c4e80e7
  sdivx8_126               16ab19606dfb1bb2
  sdivx8_m128              e5c5494ef1913524
  sdivx8_m127              b848e3e7e3d1c0ae
  sdivx8_64                48dd92db0d6deadb
  sdivx8_m64               dcf73e98d0c877a7
  udiv16_1                 bf31ec86759b2325
  udiv16_2                 a2f27627200f2325
  udiv16_3                 4b3f25412a797fe6
  udiv16_4                 997881c22dab2325
  udiv16_5                 a82b89363fd7d2a5
  udiv16_6                 0d647410e1b8d253
  udiv16_7                 03fab687c44cb1e0
  udiv16_8                 dc55c2caaa33a325
  udiv16_10                86216d57d24c51f3
  udiv16_12                715277380c8a6f99
  udiv16_14                35ea30f169ad171f
  udiv16_24                19ec064cbf9b984d
  udiv16_28                c683ea62fb5be7cd
  udiv16_60                e6cbbc82f4dc318d
  udiv16_100               c68cad0902a4ec85
  udiv16_127               61d3904abd4e3531
  udiv16_641               e605439f56bdd1da
  udiv16_1000              f524318f0d3f40bd
  udiv16_65535             eb05042ea5b62172
  udiv16_65534             eb01a02ea5b341af
  udiv16_32768             6645f4b1cc86a325
  udiv16_32769             170ac2a4a663a324
  udiv16_32767             2adf65099a0282e8
  udiv16_49152             b7f208b4191e6325
  urem16_1                 eb05052ea5b62325
  urem16_2                 f531a8bbe1e82325
  urem16_3                 9ce6338decf18fb4
  urem16_4                 c5c2e43322c52325
  urem16_5                 9a2ec12b5db7174d
  urem16_6                 1e1ff1146f24cb9d
  urem16_7                 ada602d4b024a084
  urem16_8                 f49f14ea357d2325
  urem16_10                6b34a48f804fc495
  urem16_12                fe5078d6b7b6afb5
  urem16_14                39d2dba83bb35cb9
  urem16_24                1f42e26fb59ee285
  urem16_28                ce46ec193c359085
  urem16_60                5cbc35d550abd085
  urem16_100               b4e5e1a864577aa5
  urem16_127               85e0ec4e6ffbbb65
  urem16_641               171a364dac79fe9a
  urem16_1000              6adc4febd765ed05
  urem16_65535             bf5a5d8675dfdb28
  urem16_65534             a702b284ae316039
  urem16_32768             d7deb0cd48632325
  urem16_32769             8f8e1f9ca5945cda
  urem16_32767             2947f7b9485abffc
  urem16_49152             2e405b506dc22325
  sdiv16_1                 bf31ec86759b2325
  sdiv16_2                 6a832f1c13676325
  sdiv16_3                 9c3d4c6e8360f205
  sdiv16_4                 986a952b41728325
  sdiv16_5                 3d202b14c56296f4
  sdiv16_6                 02411777ea2cda46
  sdiv16_7                 871a0892cb38af98
  sdiv16_8                 24545076ce981325
  sdiv16_10                e988062fda2d8551
  sdiv16_12                1b68c109fffa54e3
  sdiv16_14                d5d0a613f5405439
  sdiv16_24                767e73657fbbb81e
  sdiv16_28                143111794142a53b
  sdiv16_60                8201ba26028aeacb
  sdiv16_100               d98d371d824123cc
  sdiv16_127               a985d77965b19a0d
  sdiv16_641               d130a88535db3f90
  sdiv16_1000              6c51fc28fa6e0205
  sdiv16_m1                aed7265eaafd2325
  sdiv16_m2                d8115bb611c26325
  sdiv16_m3                6a4aa4e133225d49
  sdiv16_m7                8a359f1950337e46
  sdiv16_m8                7a96308bd4b5d325
  sdiv16_m10               9474cf4e98ea3839
  sdiv16_m12               ba369f60fb13cac7
  sdiv16_m1000             af16c7515dbe4b05
  sdiv16_32767             16f7ed963d9b8bf8
  sdiv16_32766             d446e1c8b98deab2
  sdiv16_m32768            924bb227cd342324
  sdiv16_m32767            f9da14de179645ae
  sdiv16_16384             0d5574751c0ddcdb
  sdiv16_m16384            0541449aa6a4a327
  srem16_1                 eb05052ea5b62325
  srem16_2                 046f2f706bbe2325
  srem16_3                 c2ca17c097e9e885
  srem16_4                 8fca0f712f43a325
  srem16_5                 afd9dab6f27716fe
  srem16_6                 b5edef9f6258e097
  srem16_7                 1ac7c19a131421ac
  srem16_8                 57a7742c59bfa325
  srem16_10                2114f4ed74761505
  srem16_12                8bd064ae8181733d
  srem16_14                54c733786f809765
  srem16_24                877af9921f5377dd
  srem16_28                e0989ba21194cadd
  srem16_60                1f3c51205fd2925d
  srem16_100               3495676390324c99
  srem16_127               09c1288c62eb33e5
  srem16_641               cd8419d8564b25a6
  srem16_1000              48ca714f9cff4025
  srem16_m1                eb05052ea5b62325
  srem16_m2                046f2f706bbe2325
  srem16_m3                c2ca17c097e9e885
  srem16_m7                1ac7c19a131421ac
  srem16_m8                57a7742c59bfa325
  srem16_m10               2114f4ed74761505
  srem16_m12               8bd064ae8181733d
  srem16_m1000             48ca714f9cff4025
  srem16_32767             927b5eb949c78f5c
  srem16_32766             b585486716978e07
  srem16_m32768            470808d31b2aa325
  srem16_m32767            927b5eb949c78f5c
  srem16_16384             746d5a088863a325
  srem16_m16384            746d5a088863a325
  udivx16_1                bf31ec86759b2325
  udivx16_2                a2f27627200f2325
  udivx16_3                4b3f25412a797fe6
  udivx16_4                997881c22dab2325
  udivx16_5                a82b89363fd7d2a5
  udivx16_6                0d647410e1b8d253
  udivx16_7                03fab687c44cb1e0
  udivx16_8                dc55c2caaa33a325
  udivx16_10               86216d57d24c51f3
  udivx16_12               715277380c8a6f99
  udivx16_14               35ea30f169ad171f
  udivx16_24               19ec064cbf9b984d
  udivx16_28               c683ea62fb5be7cd
  udivx16_60               e6cbbc82f4dc318d
  udivx16_100              c68cad0902a4ec85
  udivx16_127              61d3904abd4e3531
  udivx16_641              e605439f56bdd1da
  udivx16_1000             f524318f0d3f40bd
  udivx16_65535            eb05042ea5b62172
  udivx16_65534            eb01a02ea5b341af
  udivx16_32768            6645f4b1cc86a325
  udivx16_32769            170ac2a4a663a324
  udivx16_32767            2adf65099a0282e8
  udivx16_49152            b7f208b4191e6325
  sdivx16_1                bf31ec86759b2325
  sdivx16_2                6a832f1c13676325
  sdivx16_3                9c3d4c6e8360f205
  sdivx16_4                986a952b41728325
  sdivx16_5                3d202b14c56296f4
  sdivx16_6                02411777ea2cda46
  sdivx16_7                871a0892cb38af98
  sdivx16_8                24545076ce981325
  sdivx16_10               e988062fda2d8551
  sdivx16_12               1b68c109fffa54e3
  sdivx16_14               d5d0a613f5405439
  sdivx16_24               767e73657fbbb81e
  sdivx16_28               143111794142a53b
  sdivx16_60               8201ba26028aeacb
  sdivx16_100              d98d371d824123cc
  sdivx16_127              a985d77965b19a0d
  sdivx16_641              d130a88535db3f90
  sdivx16_1000             6c51fc28fa6e0205
  sdivx16_m1               58c116de74856bc7
  sdivx16_m2               d8115bb611c26325
  sdivx16_m3               6a4aa4e133225d49
  sdivx16_m7               8a359f1950337e46
  sdivx16_m8               7a96308bd4b5d325
  sdivx16_m10              9474cf4e98ea3839
  sdivx16_m12              ba369f60fb13cac7
  sdivx16_m1000            af16c7515dbe4b05
  sdivx16_32767            16f7ed963d9b8bf8
  sdivx16_32766            d446e1c8b98deab2
  sdivx16_m32768           924bb227cd342324
  sdivx16_m32767           f9da14de179645ae
  sdivx16_16384            0d5574751c0ddcdb
  sdivx16_m16384           0541449aa6a4a327
  udiv32_1                 c5f20bdf00b746ff
  udiv32_2                 97d2976c7638abc9
  udiv32_3                 5e5cb59d63c48585
  udiv32_4                 37e2019c7b3d9c62
  udiv32_5                 a1de082439129fd4
  udiv32_6                 16f7d774222926d3
  udiv32_7                 8b9c84e883b40771
  udiv32_8                 5c918e0227eaedba
  udiv32_10                da6fd5c46607c9ec
  udiv32_12                03c28da25686eab6
  udiv32_14                000997181c48bcb4
  udiv32_24                88922707886ada62
  udiv32_28                f423f703ebd1486d
  udiv32_60                acadc506f1fc4e2a
  udiv32_100               d299d2ed6181535f
  udiv32_127               7968a70d4df54fcd
  udiv32_641               4b8a11c660ecd936
  udiv32_1000              1aafb4be7f24c9f8
  udiv32_6700417           6a413cae501c3e54
  udiv32_1000000000        f0d8b3c4c13e9983
  udiv32_1048576           9b007d4f06bc46dc
  udiv32_2147483647        321b57c52b639cd8
  udiv32_4294967295        70b0b4636327d10b
  udiv32_4294967294        95cbdeae363e5c93
  udiv32_2147483648        1e4830714aa2626f
  udiv32_2147483649        06489078ad3d9f75
  udiv32_3221225472        b09a8022d9539b04
  urem32_1                 0071e11a1e70360d
  urem32_2                 305370b947c2d533
  urem32_3                 a73574aa5cea1255
  urem32_4                 b5c69f2d9b45e843
  urem32_5                 4afc9e5d07296e9c
  urem32_6                 29b46f0eab75c5af
  urem32_7                 39b0c5e8fd3f4a33
  urem32_8                 597bf852259d91f7
  urem32_10                130ace88188461e9
  urem32_12                25f7ad0a9e2e13db
  urem32_14                c8538d2f3e0ad995
  urem32_24                e9c6ffe79c452687
  urem32_28                6ddc009f629c7557
  urem32_60                d0a6c11ade5320d3
  urem32_100               41dbf5c6ccf4517f
  urem32_127               f93d263455b4f1f9
  urem32_641               09c218dd58f32b60
  urem32_1000              1179b46b376ea497
  urem32_6700417           f39fd8973b6ca1fe
  urem32_1000000000        3a52755f27bc87bf
  urem32_1048576           8c2dd20efeb4bfbf
  urem32_2147483647        2a86651fcf014406
  urem32_4294967295        e6f576fd0a6c3fd5
  urem32_4294967294        0e1fce30b23edc4b
  urem32_2147483648        fcb13b7ac4e4bfbf
  urem32_2147483649        b11737d31c857897
  urem32_3221225472        f5f8c1c704e4bfbf
  sdiv32_1                 52e448664759f95f
  sdiv32_2                 bd760b65acc8e2df
  sdiv32_3                 f26b2e86eeb0a203
  sdiv32_4                 a804abbc90bf691e
  sdiv32_5                 f64ea5577040b3d9
  sdiv32_6                 846188869b412abf
  sdiv32_7                 5ce1d50a7ef54c1c
  sdiv32_8                 eb4dcb1cd6afae6b
  sdiv32_10                71988b740db6a458
  sdiv32_12                363cb588f1e367f7
  sdiv32_14                a6db98d028aa1115
  sdiv32_24                11204ce5e7cf7dbe
  sdiv32_28                65b5327c2dc46390
  sdiv32_60                5b9f7ce4af608821
  sdiv32_100               ac222eec5955f6a9
  sdiv32_127               0cecd7d09862ac9c
  sdiv32_641               cfa09d8080b32a55
  sdiv32_1000              192c3d25d52b1825
  sdiv32_6700417           3437182217da8b9f
  sdiv32_1000000000        9d1d57a59fa9f831
  sdiv32_1048576           894017e1c0716287
  sdiv32_2147483647        538453baca70c2ea
  sdiv32_m1                ef9fbf92110626d9
  sdiv32_m2                eabfdf43838aafa2
  sdiv32_m3                f9f228ab27b63b85
  sdiv32_m7                df6b70ad955a5201
  sdiv32_m8                90b0d7fca087a906
  sdiv32_m10               cc9953d6ac31eaf0
  sdiv32_m12               086e34eed2e5bc3d
  sdiv32_m1000             5c5e9568668e4dd9
  sdiv32_m1048576          d1a33709e8ee80fe
  sdiv32_m1000000000       20b3a62fd2a32738
  sdiv32_2147483646        30c470912deca596
  sdiv32_m2147483648       e8d8c90baa018207
  sdiv32_m2147483647       f4ac7b8d407186db
  sdiv32_1073741824        834adcb34682820e
  sdiv32_m1073741824       843cccb892e70e2c
  srem32_1                 0071e11a1e70360d
  srem32_2                 e436d50940cecc17
  srem32_3                 11a608d4d24345d5
  srem32_4                 0d3707e26a0bff13
  srem32_5                 274bcb1bbbaa426f
  srem32_6                 a69e6f3ae22cf917
  srem32_7                 de92ef41bdb33e42
  srem32_8                 1dea2faa197db3df
  srem32_10                14373ff7686820c1
  srem32_12                60d113e4e8c7e68f
  srem32_14                36953fc28d7be447
  srem32_24                8dd7a2035554b4b7
  srem32_28                21dc8c750922b42b
  srem32_60                8bccb1977dde1927
  srem32_100               9ab3225fd40403e7
  srem32_127               2d6b2693ea773116
  srem32_641               62bf7ed1d64706cb
  srem32_1000              fc32c6973acd8edf
  srem32_6700417           e8e39846b7b9f285
  srem32_1000000000        a2effde87b3e73bf
  srem32_1048576           4e3459287fa4bfbf
  srem32_2147483647        0b459ed3764d95e4
  srem32_m1                b68898d66c1110cf
  srem32_m2                8d32b92f905c7af9
  srem32_m3                953e0e365c840fc3
  srem32_m7                5ccab54f1a9f2e11
  srem32_m8                e3457aaa080ecd87
  srem32_m10               5183dd8ad612ada1
  srem32_m12               50a868c36f5b8a9f
  srem32_m1000             360b2db5291b33ef
  srem32_m1048576          ce30f4cb9254bfbf
  srem32_m1000000000       e3b66a47df9011bf
  srem32_2147483646        c413f0b9bf75d4a9
  srem32_m2147483648       5f0ad90cc4e4bfbf
  srem32_m2147483647       b89f217f3137ae2d
  srem32_1073741824        99f3578c04e4bfbf
  srem32_m1073741824       a0cec94704e4bfbf
  udivx32_1                c5f20bdf00b746ff
  udivx32_2                97d2976c7638abc9
  udivx32_3                5e5cb59d63c48585
  udivx32_4                37e2019c7b3d9c62
  udivx32_5                a1de082439129fd4
  udivx32_6                16f7d774222926d3
  udivx32_7                8b9c84e883b40771
  udivx32_8                5c918e0227eaedba
  udivx32_10               da6fd5c46607c9ec
  udivx32_12               03c28da25686eab6
  udivx32_14               000997181c48bcb4
  udivx32_24               88922707886ada62
  udivx32_28               f423f703ebd1486d
  udivx32_60               acadc506f1fc4e2a
  udivx32_100              d299d2ed6181535f
  udivx32_127              7968a70d4df54fcd
  udivx32_641              4b8a11c660ecd936
  udivx32_1000             1aafb4be7f24c9f8
  udivx32_6700417          6a413cae501c3e54
  udivx32_1000000000       f0d8b3c4c13e9983
  udivx32_1048576          9b007d4f06bc46dc
  udivx32_2147483647       321b57c52b639cd8
  udivx32_4294967295       17a59501b4155339
  udivx32_4294967294       95cbdeae363e5c93
  udivx32_2147483648       1e4830714aa2626f
  udivx32_2147483649       06489078ad3d9f75
  udivx32_3221225472       b09a8022d9539b04
  sdivx32_1                52e448664759f95f
  sdivx32_2                bd760b65acc8e2df
  sdivx32_3                f26b2e86eeb0a203
  sdivx32_4                a804abbc90bf691e
  sdivx32_5                f64ea5577040b3d9
  sdivx32_6                846188869b412abf
  sdivx32_7                5ce1d50a7ef54c1c
  sdivx32_8                eb4dcb1cd6afae6b
  sdivx32_10               71988b740db6a458
  sdivx32_12               363cb588f1e367f7
  sdivx32_14               a6db98d028aa1115
  sdivx32_24               11204ce5e7cf7dbe
  sdivx32_28               65b5327c2dc46390
  sdivx32_60               5b9f7ce4af608821
  sdivx32_100              ac222eec5955f6a9
  sdivx32_127              0cecd7d09862ac9c
  sdivx32_641              cfa09d8080b32a55
  sdivx32_1000             192c3d25d52b1825
  sdivx32_6700417          3437182217da8b9f
  sdivx32_1000000000       9d1d57a59fa9f831
  sdivx32_1048576          894017e1c0716287
  sdivx32_2147483647       538453baca70c2ea
  sdivx32_m1               ef9fbf92110626d9
  sdivx32_m2               eabfdf43838aafa2
  sdivx32_m3               f9f228ab27b63b85
  sdivx32_m7               df6b70ad955a5201
  sdivx32_m8               90b0d7fca087a906
  sdivx32_m10              cc9953d6ac31eaf0
  sdivx32_m12              086e34eed2e5bc3d
  sdivx32_m1000            5c5e9568668e4dd9
  sdivx32_m1048576         d1a33709e8ee80fe
  sdivx32_m1000000000      20b3a62fd2a32738
  sdivx32_2147483646       30c470912deca596
  sdivx32_m2147483648      e8d8c90baa018207
  sdivx32_m2147483647      f4ac7b8d407186db
  sdivx32_1073741824       834adcb34682820e
  sdivx32_m1073741824      843cccb892e70e2c
  udiv64_1                 703cf84a6beefc6c
  udiv64_2                 907617b54c1a6d48
  udiv64_3                 2642891072195c27
  udiv64_4                 15189ccb83921c45
  udiv64_5                 c35133563d1a3a77
  udiv64_6                 633c4b337edb3165
  udiv64_7                 42dbbbf3d730517b
  udiv64_8                 d091ae727191ba9e
  udiv64_10                4d3e2b98d14da1f2
  udiv64_12                5727b2e554472cb2
  udiv64_14                a488f9a50aec0efa
  udiv64_24                93c335e75b24d667
  udiv64_28                b879a65d1c3c8aa4
  udiv64_60                d3dd7297989df79c
  udiv64_100               70616b7da27e30f6
  udiv64_127               92f6aedd1da85980
  udiv64_641               c8553c5783f1e779
  udiv64_1000              f2215f0e91b57bd3
  udiv64_6700417           8939d4d0557120f5
  udiv64_1000000000        42f54a9fbe57239a
  udiv64_1048576           dd282522f8c3d301
  udiv64_2147483647        609e5a890c75faec
  udiv64_2305843009213693951 9eecac3c495662f3
  udiv64_18446744073709551615 a940c1418c83ca64
  udiv64_18446744073709551614 f8449a3965ed6dd8
  udiv64_9223372036854775808 c2a31045b6fcce57
  udiv64_9223372036854775809 d822225ce0bbfaf6
  udiv64_9223372036854775807 359de2c31b17eb58
  udiv64_1000000000000000000 735647590071ec05
  udiv64_13835058055282163712 c3948449df189c23
  urem64_1                 0071e11a1e70360d
  urem64_2                 23a6f2e738d6304e
  urem64_3                 5a76aa54a47b03d4
  urem64_4                 814785141746c7e4
  urem64_5                 acdf4bbe84b3f1d0
  urem64_6                 87d47a325767d088
  urem64_7                 5a72563f1da9e160
  urem64_8                 9dd41e62c73ea334
  urem64_10                934ffb4cea00721a
  urem64_12                d0e0fc701b792578
  urem64_14                c57646e84c50b01a
  urem64_24                29c4353ed7e7073c
  urem64_28                dee41846f97a2c40
  urem64_60                814528b0b0683430
  urem64_100               6f779b2061f663f8
  urem64_127               764e7c7646f3690f
  urem64_641               724b92dffad92d9c
  urem64_1000              70d18d0a7d67cd2c
  urem64_6700417           24d0f3903450a07e
  urem64_1000000000        2c67460f2d1ca62c
  urem64_1048576           45749f396af8982c
  urem64_2147483647        e7cdb6e177325ebd
  urem64_2305843009213693951 8ddd1d590f99d940
  urem64_18446744073709551615 c21f3fec9f0beddf
  urem64_18446744073709551614 458c2ceb15a5cf2e
  urem64_9223372036854775808 303705df4858982c
  urem64_9223372036854775809 2344bc5dfb214367
  urem64_9223372036854775807 9b1313f5ee378ee3
  urem64_1000000000000000000 257fc36b9fd8982c
  urem64_13835058055282163712 303705df4858982c
  sdiv64_1                 b26f46f000f979cc
  sdiv64_2                 ba389d74165f1fb9
  sdiv64_3                 8b8aa78d2abf51b1
  sdiv64_4                 d923f72a85d6d24a
  sdiv64_5                 0cb568464a3b20e1
  sdiv64_6                 b2b140e118e137b0
  sdiv64_7                 fb9580d9ef07e438
  sdiv64_8                 be38db98b7535bea
  sdiv64_10                b918dc6a41d2a4a0
  sdiv64_12                d3b8feafab5c3062
  sdiv64_14                cea7ce7ea41a77f9
  sdiv64_24                ec0326dde448a231
  sdiv64_28                abbd02c635624bc6
  sdiv64_60                d9d09864b38d6884
  sdiv64_100               fbf83931421b236d
  sdiv64_127               2267ffce10bcae87
  sdiv64_641               156b32118f1749f6
  sdiv64_1000              3aab15d76a57162c
  sdiv64_6700417           ec4a73f913aaa49e
  sdiv64_1000000000        8254aea4c3ef2526
  sdiv64_1048576           ffafac8d882cd77d
  sdiv64_2147483647        e455061121ec8f8c
  sdiv64_2305843009213693951 de82bcb7ab4a3ddb
  sdiv64_m1                8277ea48727d07ea
  sdiv64_m2                dd9448a9f6e431dc
  sdiv64_m3                b4bff64108e54c0b
  sdiv64_m7                45fbfd0c3a5e7359
  sdiv64_m8                4c63052eccda8fed
  sdiv64_m10               911d9792262ab8d8
  sdiv64_m12               02d37910be5d502e
  sdiv64_m1000             63888a8b5b42f042
  sdiv64_m1048576          8c5eab8e3720a830
  sdiv64_m1000000000       1a2b8eadfbc54062
  sdiv64_9223372036854775807 b233f27d251b92d5
  sdiv64_9223372036854775806 80eb36d884298cc9
  sdiv64_m9223372036854775808 8ada99312f4115e4
  sdiv64_m9223372036854775807 51b0c3f8b329a3ae
  sdiv64_4611686018427387904 a4c87ce80eed2e7b
  sdiv64_m4611686018427387904 7cdd3f967c06d3af
  srem64_1                 0071e11a1e70360d
  srem64_2                 636fb36190b28f70
  srem64_3                 eae0afd080f19be0
  srem64_4                 46c1c954c0ec74c8
  srem64_5                 2cf5167112400476
  srem64_6                 6f6e8edb558222c6
  srem64_7                 04d566347abae125
  srem64_8                 eb65913477c77624
  srem64_10                0710ac8c19fcda8e
  srem64_12                c5055ad7984ef7d8
  srem64_14                ef654ccd1dcb51f8
  srem64_24                ba6e2f4dafaa2d8c
  srem64_28                2848c6ac1bfcdf68
  srem64_60                1c7471609481b2b8
  srem64_100               a9666be35b1925ec
  srem64_127               0e0655097c7122ac
  srem64_641               b668bb774345d2b7
  srem64_1000              5f3a87afcda02b24
  srem64_6700417           2799394157223509
  srem64_1000000000        cd24de6cdbe1d22c
  srem64_1048576           996b303f7838982c
  srem64_2147483647        df5a63a025f667d1
  srem64_2305843009213693951 b53877179169020a
  srem64_m1                3b2c8359a0ff8fbd
  srem64_m2                2b42f3240dd8f276
  srem64_m3                ef9b801f3dda22a2
  srem64_m7                23c0f3800115b894
  srem64_m8                434180ef5a34e05c
  srem64_m10               b96219316fd14b76
  srem64_m12               6298b3b2833dff48
  srem64_m1000             c0a97327ffc5cd94
  srem64_m1048576          28a4e8b95108982c
  srem64_m1000000000       6109213ee31b862c
  srem64_9223372036854775807 8407a89877d48354
  srem64_9223372036854775806 b8da4eeeadc1e504
  srem64_m9223372036854775808 b03705df4858982c
  srem64_m9223372036854775807 483a6066c632c931
  srem64_4611686018427387904 b03705df4858982c
  srem64_m4611686018427387904 303705df4858982c
  udivx64_1                703cf84a6beefc6c
  udivx64_2                907617b54c1a6d48
  udivx64_3                2642891072195c27
  udivx64_4                15189ccb83921c45
  udivx64_5                c35133563d1a3a77
  udivx64_6                633c4b337edb3165
  udivx64_7                42dbbbf3d730517b
  udivx64_8                d091ae727191ba9e
  udivx64_10               4d3e2b98d14da1f2
  udivx64_12               5727b2e554472cb2
  udivx64_14               a488f9a50aec0efa
  udivx64_24               93c335e75b24d667
  udivx64_28               b879a65d1c3c8aa4
  udivx64_60               d3dd7297989df79c
  udivx64_100              70616b7da27e30f6
  udivx64_127              92f6aedd1da85980
  udivx64_641              c8553c5783f1e779
  udivx64_1000             f2215f0e91b57bd3
  udivx64_6700417          8939d4d0557120f5
  udivx64_1000000000       42f54a9fbe57239a
  udivx64_1048576          dd282522f8c3d301
  udivx64_2147483647       609e5a890c75faec
  udivx64_2305843009213693951 9eecac3c495662f3
  udivx64_18446744073709551615 766ae3e5e8167732
  udivx64_18446744073709551614 f8449a3965ed6dd8
  udivx64_9223372036854775808 c2a31045b6fcce57
  udivx64_9223372036854775809 d822225ce0bbfaf6
  udivx64_9223372036854775807 359de2c31b17eb58
  udivx64_1000000000000000000 735647590071ec05
  udivx64_13835058055282163712 c3948449df189c23
  sdivx64_1                b26f46f000f979cc
  sdivx64_2                ba389d74165f1fb9
  sdivx64_3                8b8aa78d2abf51b1
  sdivx64_4                d923f72a85d6d24a
  sdivx64_5                0cb568464a3b20e1
  sdivx64_6                b2b140e118e137b0
  sdivx64_7                fb9580d9ef07e438
  sdivx64_8                be38db98b7535bea
  sdivx64_10               b918dc6a41d2a4a0
  sdivx64_12               d3b8feafab5c3062
  sdivx64_14               cea7ce7ea41a77f9
  sdivx64_24               ec0326dde448a231
  sdivx64_28               abbd02c635624bc6
  sdivx64_60               d9d09864b38d6884
  sdivx64_100              fbf83931421b236d
  sdivx64_127              2267ffce10bcae87
  sdivx64_641              156b32118f1749f6
  sdivx64_1000             3aab15d76a57162c
  sdivx64_6700417          ec4a73f913aaa49e
  sdivx64_1000000000       8254aea4c3ef2526
  sdivx64_1048576          ffafac8d882cd77d
  sdivx64_2147483647       e455061121ec8f8c
  sdivx64_2305843009213693951 de82bcb7ab4a3ddb
  sdivx64_m1               8277ea48727d07ea
  sdivx64_m2               dd9448a9f6e431dc
  sdivx64_m3               b4bff64108e54c0b
  sdivx64_m7               45fbfd0c3a5e7359
  sdivx64_m8               4c63052eccda8fed
  sdivx64_m10              911d9792262ab8d8
  sdivx64_m12              02d37910be5d502e
  sdivx64_m1000            63888a8b5b42f042
  sdivx64_m1048576         8c5eab8e3720a830
  sdivx64_m1000000000      1a2b8eadfbc54062
  sdivx64_9223372036854775807 b233f27d251b92d5
  sdivx64_9223372036854775806 80eb36d884298cc9
  sdivx64_m9223372036854775808 8ada99312f4115e4
  sdivx64_m9223372036854775807 51b0c3f8b329a3ae
  sdivx64_4611686018427387904 a4c87ce80eed2e7b
  sdivx64_m4611686018427387904 7cdd3f967c06d3af
  udiv64_half_14           b6bad025ead18bbc
  udiv64_half_7            61c6e37b6ef5e902
  urem64_mask40_1000000000 937e53a60a89d46c
  udiv64_mask40_1000000000 6d7912b568d3de4d
  udiv64_zext_7            cd9138fb68916c7b
  udiv64_zext_641          c9253a4c50b9f323
  udiv64_shr3_6700417      60f505f5a487cf6d
  udiv32_half_14           f75fbe50c7602a58
  udiv32_half_7            c028347c5448c17b
  urem32_half_28           30b75c5998e894c5
  udiv64_bmi2_7            42dbbbf3d730517b
  udiv64_bmi2_10           4d3e2b98d14da1f2
  udiv64_bmi2_14           a488f9a50aec0efa
  udiv64_bmi2_28           b879a65d1c3c8aa4
  udiv64_bmi2_1000000000   42f54a9fbe57239a
  udiv64_bmi2_1000000000000000000 735647590071ec05
  udiv64_bmi2_18446744073709551614 f8449a3965ed6dd8
  urem64_bmi2_7            5a72563f1da9e160
  urem64_bmi2_10           934ffb4cea00721a
  urem64_bmi2_14           c57646e84c50b01a
  urem64_bmi2_28           dee41846f97a2c40
  urem64_bmi2_1000000000   2c67460f2d1ca62c
  urem64_bmi2_1000000000000000000 257fc36b9fd8982c
  urem64_bmi2_18446744073709551614 458c2ceb15a5cf2e
