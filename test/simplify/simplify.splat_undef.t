Only the inner splat must be safe to substitute for undef.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.splat_undef.ll
  func @splat {
    ^entry(%0:state, %x:llvm<i32>):
      %1:llvm<<4 x i32>> = g.poison
      %2:llvm<i32> = g.iconst [0]
      %v:llvm<<4 x i32>> = g.insert_element %1, %x, %2
      %3:llvm<<4 x i32>> = g.poison
      %4:llvm<<4 x i32>> = g.constant [constant="<4 x i32> zeroinitializer"]
      %a:llvm<<4 x i32>> = g.shuffle_vector %v, %3, %4
      g.return
      > ^exit %0, %a
    ^exit(%5:state, %6:llvm<<4 x i32>>):
  }
  func @maybe_poison {
    ^entry(%0:state, %x:llvm<i32>):
      %1:llvm<<4 x i32>> = g.poison
      %2:llvm<i32> = g.iconst [0]
      %v:llvm<<4 x i32>> = g.insert_element %1, %x, %2
      %3:llvm<<4 x i32>> = g.poison
      %4:llvm<<4 x i32>> = g.constant [constant="<4 x i32> zeroinitializer"]
      %a:llvm<<4 x i32>> = g.shuffle_vector %v, %3, %4
      %5:llvm<<4 x i32>> = g.undef
      %6:llvm<<4 x i32>> = g.constant [constant="<4 x i32> <i32 1, i32 5, i32 poison, i32 2>"]
      %b:llvm<<4 x i32>> = g.shuffle_vector %a, %5, %6
      g.return
      > ^exit %0, %b
    ^exit(%7:state, %8:llvm<<4 x i32>>):
  }
