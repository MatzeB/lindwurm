Assembly preserves bytes from LLVM strings on disk and on stdout.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/assembly_bytes.ll"
  $ cg_test.py "$input" -o direct.s
  $ cg_test.py --asm=body "$input" -o body.s
  $ PYTHONIOENCODING=ascii:strict cg_test.py "$input" > stdout.s
  $ llpc_backend.py -mcmodel=small -S "$input" -o external.s
  $ cmp direct.s stdout.s
  $ cmp direct.s external.s
  $ python -c 'from pathlib import Path; line = b"# bytes: \xff\x80\xc3\xa9\rend\n"; text = Path("direct.s").read_bytes(); assert line in text and line in Path("body.s").read_bytes(); assert b".data.raw\xff," in text; assert b"\"symbol\xfe\"" in text'
