Invoke the backend by absolute path from another directory. Clang asks
for assembly even if it will turn the assembly into an object.

  $ backend=$(cd "${TESTDIR}/../../.." && pwd)/llpc_backend.py
  $ input=${TESTDIR}/external_backend.ll
  $ mkdir elsewhere && cd elsewhere
  $ "$backend" -mcmodel=small -mrelocation-model=pic -mtls-dialect=gnu -fno-emulated-tls -S "$input" -o 'with spaces.s'
  $ grep -q '^read_counter:' 'with spaces.s' && grep -q '^answer:' 'with spaces.s' && grep -q '^counter:' 'with spaces.s'
  $ grep -q '__tls_get_addr' 'with spaces.s'
  $ "$backend" -mcmodel=small -mrelocation-model=pic -mtls-dialect=gnu -fno-emulated-tls "$input" -o object.s
  $ cmp 'with spaces.s' object.s

The object, and every binary linked from it, names the code generator in
its `.comment`.

  $ cc -w -c object.s -o object.o
  $ readelf -p .comment object.o | grep -o 'lindwurm .*'
  lindwurm 0.1.0

  $ "$backend" -mcmodel=small -mrelocation-model=static -mtls-dialect=gnu -fno-emulated-tls "$input" -o static.s
  $ cmp 'with spaces.s' static.s
  $ "$backend" -mcmodel=small -mrelocation-model=pic -mtls-dialect=gnu2 -fno-emulated-tls "$input" -o gnu2.s
  $ grep -q '@tlsdesc' gnu2.s && grep -q '@tlscall' gnu2.s

Unsupported options fail before compiling.

  $ "$backend" -mcmodel=large "$input" -o rejected.s 2>error
  [1]
  $ grep -q -- '-mcmodel:.*large.*small' error
  $ "$backend" -mrelocation-model=dynamic-no-pic "$input" -o rejected.s 2>error
  [1]
  $ grep -q -- '-mrelocation-model:.*dynamic-no-pic' error
  $ "$backend" -mtls-dialect=other "$input" -o rejected.s 2>error
  [1]
  $ grep -q -- '-mtls-dialect:.*other' error
  $ "$backend" -femulated-tls "$input" -o rejected.s 2>error
  [1]
  $ grep -q -- '-femulated-tls is unsupported' error
  $ "$backend" --stop-before=x86_select_instructions "$input" -o rejected.s 2>error
  [1]
  $ grep -q -- 'unrecognized arguments: --stop-before=' error
  $ test ! -e rejected.s

Split DWARF: -split-dwarf-file names the .dwo file in the skeleton unit and
turns it on; the .dwo sections go into the same assembly, for the
assembler to move. -split-dwarf-output is LLVM's temporary path: it is
accepted, never recorded and never written. Without debug information the
options change nothing.

  $ debug=${TESTDIR}/../../debuginfo/split_dwarf.ll
  $ "$backend" -mcmodel=small -mrelocation-model=pic -split-dwarf-file=lib/a.dwo -split-dwarf-output=/tmp/llpc-split-tmp/a.dwo -S "$debug" -o split.s
  $ grep -o 'section.\.debug_[a-z_]*\.dwo,' split.s | sort -u
  section	.debug_abbrev.dwo,
  section	.debug_info.dwo,
  section	.debug_str.dwo,
  section	.debug_str_offsets.dwo,
  $ grep -o '"lib/a.dwo"' split.s
  "lib/a.dwo"
  "lib/a.dwo"
  $ grep -c 'llpc-split-tmp\|split\.dwo' split.s
  0
  [1]
  $ test ! -e /tmp/llpc-split-tmp
  $ "$backend" -mcmodel=small -mrelocation-model=pic "$debug" -o unsplit.s
  $ grep -c '\.dwo' unsplit.s
  0
  [1]
  $ "$backend" -mcmodel=small -mrelocation-model=pic -split-dwarf-file=a.dwo "$input" -o nodebug.s
  $ cmp 'with spaces.s' nodebug.s

A mitigation the backend does not generate is an error, not left out.

  $ sed 's/) {$/) "target-features"="+retpoline" {/' ${TESTDIR}/../calls/tail_target.ll > retpoline.ll
  $ "$backend" -mcmodel=small -mrelocation-model=pic -S retpoline.ll -o retpoline.s
  llpc_backend.py: @kept: unsupported hardening: target feature '+retpoline'
  [1]
