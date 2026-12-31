An extension of a truncation that lost nothing is the truncated value.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.ext_trunc_known.ll
  func @zext_cleared {
    ^entry(%0:state, %x:llvm<i64>):
      %1:llvm<i64> = g.iconst [3]
      %s:llvm<i64> = g.lshr %x, %1
      g.return
      > ^exit %0, %s
    ^exit(%2:state, %3:llvm<i64>):
  }
  func @zext_one_bit_left {
    ^entry(%0:state, %x:llvm<i64>):
      %1:llvm<i64> = g.iconst [2]
      %s:llvm<i64> = g.lshr %x, %1
      %t:llvm<i61> = g.trunc %s
      %z:llvm<i64> = g.zext %t
      g.return
      > ^exit %0, %z
    ^exit(%2:state, %3:llvm<i64>):
  }
  func @sext_copies {
    ^entry(%0:state, %x:llvm<i64>):
      %1:llvm<i64> = g.iconst [40]
      %s:llvm<i64> = g.ashr %x, %1
      g.return
      > ^exit %0, %s
    ^exit(%2:state, %3:llvm<i64>):
  }
  func @sext_too_few {
    ^entry(%0:state, %x:llvm<i64>):
      %1:llvm<i64> = g.iconst [31]
      %s:llvm<i64> = g.ashr %x, %1
      %t:llvm<i32> = g.trunc %s
      %e:llvm<i64> = g.sext %t
      g.return
      > ^exit %0, %e
    ^exit(%2:state, %3:llvm<i64>):
  }
  func @zext_lanes {
    ^entry(%0:state, %x:llvm<<2 x i32>>):
      %1:llvm<<2 x i32>> = g.constant [constant="<2 x i32> <i32 255, i32 127>"]
      %m:llvm<<2 x i32>> = g.and %x, %1
      g.return
      > ^exit %0, %m
    ^exit(%2:state, %3:llvm<<2 x i32>>):
  }
