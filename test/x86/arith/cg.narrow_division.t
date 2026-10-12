Signed i8 and i16 division and remainder by constants multiply by the
magic number of their own width in a 32-bit `imul` (x86/isel), and the
dividend's sign extension loads it.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o division.s ${TESTDIR}/narrow_division.ll
  $ sed -n '/^sdiv8_5:/,/retq/p;/^srem16_m7:/,/retq/p' division.s
  sdiv8_5:
  \tmovsbl\t(%rdi), %edi (esc)
  \timull\t$103, %edi, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tshrl\t$31, %ecx (esc)
  \tsarl\t$9, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  srem16_m7:
  \tmovswl\t(%rdi), %eax (esc)
  \timull\t$4294948571, %eax, %ecx (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tshrl\t$31, %edx (esc)
  \tsarl\t$17, %ecx (esc)
  \taddl\t%edx, %ecx (esc)
  \timull\t$4294967289, %ecx, %ecx (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  $ grep -cP '^\t(imulq|movslq)' division.s
  0
  [1]

Every input of each width gives what llc's build gives: the checksum is that
of its output.

  $ cg_test.py -o check.s ${TESTDIR}/narrow_division_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o division division.s check.s && ./division | md5sum
  > fi
  06dc8825d0f671155e5e2dae1566548b  -
