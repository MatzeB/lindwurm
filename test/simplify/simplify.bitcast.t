Simplify the bitcasts of generic MIR.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.bitcast.ll
  mi_function constant {
    entry(state:state) {
      v:i32 = I_Constant [constant="i32 1065353216"]
      I_Return
      > exit: state, v
    }
    exit(v.0:state, v.1:i32) {
    }
  }
  mi_function vector_constant {
    entry(state:state) {
      v:i32 = I_Constant [constant="i32 131073"]
      I_Return
      > exit: state, v
    }
    exit(v.0:state, v.1:i32) {
    }
  }
  mi_function identity {
    entry(state:state, x:i32) {
      I_Return
      > exit: state, x
    }
    exit(v:state, v.0:i32) {
    }
  }
  mi_function pair {
    entry(state:state, x:i64) {
      I_Return
      > exit: state, x
    }
    exit(v.0:state, v.1:i64) {
    }
  }
  mi_function kept {
    entry(state:state, x:i32) {
      r:float = I_BitCast x
      I_Return
      > exit: state, r
    }
    exit(v:state, v.0:float) {
    }
  }
