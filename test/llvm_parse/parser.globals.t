Global variables in all their forms: types, initializers, constant expressions
and properties, together with the module-level definitions they refer to.
The output normalizes what has more than one spelling -- integers are signed,
floating point values decimal where that is exact, `zeroinitializer` of a
scalar is that scalar's zero, unnamed globals are renumbered -- and parses back
to itself, which test/unit/test_print_roundtrip.py checks.

  $ export PYTHONPATH=${TESTDIR}/../..
  $ python -m llvm_parse.parser ${TESTDIR}/globals.ll
  source_filename = "globals.c"
  target datalayout = "e-m:e-p270:32:32-i64:64-n8:16:32:64-S128"
  target triple = "x86_64-unknown-linux-gnu"
  module asm ".globl from_module_asm"
  module asm(target_features: "+avx,+avx2", target_cpu: "znver4") ".globl _ZSt21ios_base_library_initv"
  %pair = type { i32, i32 }
  %packed = type <{ i8, i32 }>
  %node = type { i32, ptr, %pair }
  %opaque = type opaque
  %0 = type { i8, %1 }
  %1 = type { i16 }
  %"quoted type" = type { ptr }
  $shared = comdat any
  $g_comdat = comdat largest
  $"quoted comdat" = comdat nodeduplicate
  @i_dec = global i32 42
  @i_neg = global i32 -1
  @i_wrap = global i8 -1
  @i_true = global i1 true
  @i_false = global i1 false
  @i_wide = global i128 170141183460469231731687303715884105727
  @i_hex_u = global i32 255
  @i_hex_s = global i16 -1
  @i_zero = global i64 0
  @byte = global b8 7
  @f_half = global half 1.500000e+00
  @f_bfloat = global bfloat -2.000000e+00
  @f_float = global float 1.000000e+00
  @f_float_inexact = global float 0x3FB99999A0000000
  @f_double = global double 2.500000e+10
  @f_double_hex = global double 0x400921FB54442D18
  @f_double_c99 = global double 3.000000e+00
  @f_inf = global double 0x7FF0000000000000
  @f_neg_inf = global float 0xFFF0000000000000
  @f_qnan = global double 0x7FF8000000000000
  @f_snan = global float 0x7FF0000020000000
  @f_nan_payload = global double 0xFFF800000000DEAD
  @f_x86 = global x86_fp80 0xK4000C90FDAA22168C235
  @f_x86_dec = global x86_fp80 0xK3FFF8000000000000000
  @f_fp128 = global fp128 0xL00000000000000004000000000000000
  @f_fp128_dec = global fp128 0xL999999999999999A3FFB999999999999
  @f_fp128_short = global fp128 0xL00000000000000000000000000000001
  @f_ppc = global ppc_fp128 0xM3FF00000000000000000000000000000
  @f_ppc_dec = global ppc_fp128 0xM3FB999999999999ABC5999999999999A
  @f_half_bits = global half 1.000000e+00
  @f_bfloat_bits = global bfloat 1.000000e+00
  @f_new_bits = global float 1.000000e+00
  @f_zero = global double 0.000000e+00
  @p_null = global ptr null
  @p_zero = global ptr null
  @p_as = global ptr addrspace(1) null
  @p_global = global ptr @i_dec
  @p_forward = global ptr @defined_later
  @p_function = global ptr @callee
  @p_unnamed = global ptr @0
  @p_old_style = global ptr @i_dec
  @u_int = global i32 undef
  @u_poison = global ptr poison
  @u_struct = global %pair undef
  @a_zero = global [4 x i32] zeroinitializer
  @a_ints = global [3 x i32] [i32 1, i32 2, i32 3]
  @a_empty = global [0 x i32] []
  @a_string = constant [6 x i8] c"hi\22\5C\0A\00"
  @a_bytes = constant [2 x b8] c"ok"
  @a_alias = constant [2 x i8] c"\5Ct"
  @a_nested = global [2 x [2 x i8]] [[2 x i8] c"ab", [2 x i8] zeroinitializer]
  @a_ptrs = global [2 x ptr] [ptr @i_dec, ptr null]
  @s_literal = global { i32, ptr } { i32 1, ptr @i_neg }
  @s_packed = global <{ i8, i32 }> <{ i8 1, i32 2 }>
  @s_empty = global {} {}
  @s_named = global %pair { i32 3, i32 4 }
  @s_named_packed = global %packed <{ i8 5, i32 6 }>
  @s_nested = global %node { i32 1, ptr @s_nested, %pair { i32 2, i32 3 } }
  @s_numbered = global %0 { i8 1, %1 { i16 2 } }
  @s_quoted = global %"quoted type" zeroinitializer
  @s_zero = global %node zeroinitializer
  @v_ints = global <4 x i32> <i32 1, i32 2, i32 3, i32 4>
  @v_splat = global <2 x float> <float 1.000000e+00, float 1.000000e+00>
  @v_zero = global <8 x i8> zeroinitializer
  @v_ptrs = global <2 x ptr> <ptr @i_dec, ptr null>
  @t_ext = global target("spirv.Event", i32, 1, 2) zeroinitializer
  @e_gep = global ptr getelementptr inbounds ([3 x i32], ptr @a_ints, i64 0, i64 1)
  @e_gep_struct = global ptr getelementptr inbounds nuw (%node, ptr @s_nested, i32 0, i32 2, i32 1)
  @e_gep_vector = global <2 x ptr> getelementptr ({ i8, i8 }, <2 x ptr> zeroinitializer, <2 x i64> zeroinitializer, <2 x i32> <i32 1, i32 1>)
  @e_gep_flags = global ptr getelementptr nusw (i8, ptr @a_string, i64 2)
  @e_gep_inrange = global ptr getelementptr inbounds inrange(-8, 16) ([3 x i32], ptr @a_ints, i64 0, i64 1)
  @e_ptrtoint = global i64 ptrtoint (ptr @i_dec to i64)
  @e_inttoptr = global ptr inttoptr (i64 4096 to ptr)
  @e_trunc = global i32 trunc (i64 ptrtoint (ptr @i_dec to i64) to i32)
  @e_bitcast = global i32 bitcast (float 1.000000e+00 to i32)
  @e_addrspacecast = global ptr addrspace(1) addrspacecast (ptr @i_dec to ptr addrspace(1))
  @e_sub = global i64 sub nuw nsw (i64 ptrtoint (ptr @i_neg to i64), i64 ptrtoint (ptr @i_dec to i64))
  @e_add = global i64 add (i64 ptrtoint (ptr @i_dec to i64), i64 8)
  @e_xor = global i64 xor (i64 ptrtoint (ptr @i_dec to i64), i64 -1)
  @e_extract = global i32 extractelement (<2 x i32> <i32 1, i32 2>, i32 0)
  @e_insert = global <2 x i32> insertelement (<2 x i32> zeroinitializer, i32 1, i32 0)
  @e_shuffle = global <4 x i32> shufflevector (<2 x i32> <i32 1, i32 2>, <2 x i32> undef, <4 x i32> zeroinitializer)
  @e_blockaddress = global ptr blockaddress(@callee, %exit)
  @e_block_table = constant [2 x ptr] [ptr blockaddress(@callee, %middle), ptr blockaddress(@callee, %exit)]
  @e_dso_local = global ptr dso_local_equivalent @callee
  @e_no_cfi = global ptr no_cfi @callee
  @e_ptrauth = global ptr ptrauth (ptr @callee, i32 1)
  @e_ptrauth_full = global ptr ptrauth (ptr @callee, i32 1, i64 1234, ptr @i_dec)
  @l_external = external global i32
  @l_extern_weak = extern_weak global i32
  @l_private = private constant i32 1
  @l_internal = internal global i32 1
  @l_common = common global i32 0
  @l_weak = weak global i32 1
  @l_weak_odr = weak_odr global i32 1
  @l_linkonce = linkonce global i32 1
  @l_linkonce_odr = linkonce_odr constant i32 1
  @l_available = available_externally global i32 1
  @llvm.used = appending global [2 x ptr] [ptr @i_dec, ptr @callee], section "llvm.metadata"
  @llvm.global_ctors = appending global [1 x { i32, ptr, ptr }] [{ i32, ptr, ptr } { i32 65535, ptr @callee, ptr null }]
  @o_hidden = hidden global i32 1
  @o_protected = protected global i32 1
  @o_dso_local = dso_local global i32 1
  @o_dllexport = dllexport global i32 1
  @o_tls = thread_local global i32 1
  @o_tls_ld = thread_local(localdynamic) global i32 1
  @o_tls_ie = thread_local(initialexec) global i32 1
  @o_tls_le = thread_local(localexec) global i32 1
  @o_unnamed_addr = unnamed_addr constant i32 1
  @o_local_unnamed_addr = local_unnamed_addr constant i32 1
  @o_addrspace = addrspace(3) global i32 1
  @o_ext_init = externally_initialized global i32 1
  @o_section = global i32 1, section ".mydata"
  @o_partition = global i32 1, partition "part"
  @o_align = global i32 1, align 64
  @o_code_model = global i32 1, code_model "large"
  @g_comdat = global i32 1, comdat
  @o_comdat_named = global i32 1, comdat($shared)
  @o_comdat_quoted = global i32 1, comdat($"quoted comdat")
  @o_sanitize = global i32 1, no_sanitize_address, no_sanitize_hwaddress, sanitize_memtag, sanitize_address_dyninit
  @o_metadata = global i32 1, !dbg !0, !type !2
  @o_attributes = global i32 1 #0 "inline"="value" "flag"
  @o_everything = internal thread_local(localexec) unnamed_addr addrspace(2) externally_initialized constant [2 x i8] c"x\00", section "s", partition "p", comdat($shared), no_sanitize_address, align 16, !dbg !0 #0
  @"quoted name" = global i32 1
  @"\01_escaped" = global i32 1
  @0 = global i32 10
  @1 = private constant ptr @0
  @2 = global i32 12
  @3 = global ptr @2
  @defined_later = global i32 5
  @alias = alias i32, ptr @i_dec
  @alias_full = weak hidden unnamed_addr alias i32, getelementptr inbounds ([3 x i32], ptr @a_ints, i64 0, i64 2)
  @alias_tls = thread_local alias i32, ptr @o_tls
  @alias_partition = alias i32, ptr @i_dec, partition "part"
  @ifunc = ifunc void (), ptr @resolver
  @ifunc_internal = internal ifunc void (), ptr @resolver
  define void @callee() {
  entry:
    br label %middle
  
  middle:
    br label %exit
  
  exit:
    ret void
  }
  define ptr @resolver() {
  0:
    ret ptr @callee
  }
  define ptr @operands(ptr %p) {
  0:
    %q = getelementptr i8, ptr getelementptr inbounds ([3 x i32], ptr @a_ints, i64 0, i64 1), i64 4
    store ptr blockaddress(@operands, %done), ptr %p
    store float 2.500000e+00, ptr %p
    br label %done
  
  done:
    ret ptr %q
  }
  attributes #0 = { "key"="value" "bare" }
  !llvm.module.flags = !{!3}
  !named.md = !{!0, !1}
  !0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression(DW_OP_plus_uconst, 4))
  !1 = distinct !DIGlobalVariable(name: "o_metadata", scope: null, line: 3, type: !4, isLocal: false, isDefinition: true)
  !2 = !{i64 0, !"typeid", ptr @o_metadata, null, !{}, !5}
  !3 = !{i32 7, !"PIC Level", i32 2}
  !4 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed, flags: DIFlagArtificial | DIFlagPrototyped)
  !5 = distinct !{!5}
