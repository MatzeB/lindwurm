Address constants remain in RELRO under the static relocation model.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/relro_static.ll"
  $ llpc_backend.py -mrelocation-model=static "$input" -o shared.s
  $ llpc_backend.py -mrelocation-model=static -data-sections "$input" -o named.s
  $ grep -E '^[[:space:]]*\.section[[:space:]]+\.data\.rel\.ro,"aw",@progbits$' shared.s | wc -l
  1
  $ grep -E '^[[:space:]]*\.section[[:space:]]+\.data\.rel\.ro\.printer,"aw",@progbits$' named.s | wc -l
  1
  $ cc -w -no-pie -Wl,-z,relro named.s -o dynamic
  $ ./dynamic
  relro
