Debug comments and ELF names retain their bytes. DIFile hashes must be hex.

  $ export PATH="${TESTDIR}/../..:$PATH"
  $ sed 's/producer: "test"/producer: "test\\FE"/' "${TESTDIR}/mixed_md5.ll" > debug.ll
  $ printf '%s\n' '@bad1 = global i8 1, section ".data.byteA"' '@bad2 = global i8 2, section ".data.byteB"' >> debug.ll
  $ cg_test.py debug.ll -o debug.s
  $ python -c 'from pathlib import Path; assert b"test\xfe" in Path("debug.s").read_bytes()'
  $ cc -w -c debug.s -o debug.o
  $ PYTHONPATH="${TESTDIR}/../.." python -c 'from pathlib import Path; from debuginfo.reader import read_object; data = Path("debug.o").read_bytes(); data = data.replace(b".data.byteA\0", b".data.byte\xfe\0").replace(b".data.byteB\0", b".data.byte\xff\0"); names = read_object(data).sections; assert all(n in names for n in (".data.byte\udcfe", ".data.byte\udcff"))'

  $ sed 's/0123456789abcdef0123456789abcdef/0123456789abcdef0123456789abcde\\FF/' debug.ll > malformed.ll
  $ cg_test.py malformed.ll -o malformed.s 2> error
  [2]
  $ grep 'error: invalid checksum' error
  cg_test.py: error: invalid checksum

  $ sed 's/directory: "\/src"), line: 2/directory: "\/src", checksumkind: CSK_SHA1, checksum: "0123"), line: 2/' debug.ll > short.ll
  $ cg_test.py short.ll -o short.s 2> error
  [2]
  $ grep 'error: invalid checksum' error
  cg_test.py: error: invalid checksum
