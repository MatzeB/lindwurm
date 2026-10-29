  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/frame_address.ll" -o frame.s
  $ cg_test.py "${TESTDIR}/frame_address_check.ll" -o check.s
  $ cc -w frame.s check.s -o check
  $ ./check

The frame of the caller, level 1, would need a load through the record:

  $ cat > level1.ll <<'END'
  > declare ptr @llvm.frameaddress.p0(i32 immarg)
  > define ptr @parent_frame() {
  >   %frame = call ptr @llvm.frameaddress.p0(i32 1)
  >   ret ptr %frame
  > }
  > END
  $ cg_test.py level1.ll -o level1.s 2>&1 | tail -1
  ValueError: llvm.frameaddress is supported for the current frame (level 0) only
