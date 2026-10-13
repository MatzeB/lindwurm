# MIR text syntax

The `.mi` format is llparse's textual MIR. A complete file has target
triple/layout declarations, imports, then zero or more functions:

```text
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
g = import generic
x = import x86
func @abs {
  context { ... }
^entry(%0:state, %x:i32<i32>[x.rdi]):
  %zero:i32<i32> = g.iconst [value=0]
  g.return
  > ^exit %0, %zero
^exit(%1:state, %2:i32<i32>[x.rax]):
}
```

Target declarations are mandatory, nonempty, and file-scoped. Imports follow
them and precede every function. `g` and `x` are canonical aliases for the
generic and x86 dialects; files import only dialects they use, in `g`, then `x`
order. Aliases are file-scoped, unique, and may bind only `generic` or `x86`.
A dialect operation, register, or symbolic constant requires its dialect to be
imported. Unknown dialects, duplicate aliases, undeclared aliases, and old
unqualified spellings are errors with source line numbers.

Functions begin `func @name {`. Global names use LLVM quoting, for example
`@"name with spaces"`. SSA values use `%name`; unnamed values use `%0`, `%1`,
and so on in definition order, including state values. Block labels begin with
`^` and end in a colon. Blocks are not individually braced: a block ends at
the next label or the function's closing brace. Operations are indented two
spaces under labels. Edges use `> ^destination arguments`. Empty functions
have no block labels or operations: `func @empty { }` (normally printed over
multiple lines).

A context, when present, is a braced `context { ... }` entry before the first
block. Its values use the structured data syntax documented in
[Single-pass MIR tests](mir_tests.md). MIR comments start with `//` and run to
the end of the line, except inside quoted strings. `#` is not comment syntax.

Operations use an imported alias and a dialect spelling: `g.iconst`,
`g.select`, or `x.CMOV32rr`. The generic spelling is derived in
`isel/generic_ops.py` by `_spelling()` and `_GENERIC_NAME_OVERRIDES`; the table
below is generated directly from that registry so it remains the reference for
the code's mapping.

| Internal operation | Text spelling |
|---|---|
| `I_Add` | `g.add` |
| `I_AddrSpaceCast` | `g.addr_space_cast` |
| `I_Alloca` | `g.alloca` |
| `I_And` | `g.and` |
| `I_AShr` | `g.ashr` |
| `I_AtomicCmpXchg` | `g.atomic_cmp_xchg` |
| `I_AtomicRMW` | `g.atomic_rmw` |
| `I_BitTest` | `g.bit_test` |
| `I_BitCast` | `g.bitcast` |
| `I_Br` | `g.br` |
| `I_BSwap` | `g.bswap` |
| `I_Call` | `g.call` |
| `I_CallBr` | `g.call_br` |
| `I_CatchPad` | `g.catch_pad` |
| `I_CatchRet` | `g.catch_ret` |
| `I_CatchSwitch` | `g.catch_switch` |
| `I_CleanupPad` | `g.cleanup_pad` |
| `I_CleanupRet` | `g.cleanup_ret` |
| `I_Constant` | `g.constant` |
| `I_DbgRecord` | `g.dbg_record` |
| `I_ExtractElement` | `g.extract_element` |
| `I_ExtractValue` | `g.extract_value` |
| `I_FAdd` | `g.fadd` |
| `I_FCmp` | `g.fcmp` |
| `I_FloatConstant` | `g.fconst` |
| `I_FDiv` | `g.fdiv` |
| `I_Fence` | `g.fence` |
| `I_FMul` | `g.fmul` |
| `I_FNeg` | `g.fneg` |
| `I_FPExt` | `g.fpext` |
| `I_FPToSI` | `g.fptosi` |
| `I_FPToUI` | `g.fptoui` |
| `I_FPTrunc` | `g.fptrunc` |
| `I_Freeze` | `g.freeze` |
| `I_FRem` | `g.frem` |
| `I_FSub` | `g.fsub` |
| `I_GetElementPtr` | `g.gep` |
| `I_Global` | `g.global` |
| `I_ICmp` | `g.icmp` |
| `I_IntConstant` | `g.iconst` |
| `I_IndirectBr` | `g.indirect_br` |
| `I_InlineAsm` | `g.inline_asm` |
| `I_InsertElement` | `g.insert_element` |
| `I_InsertValue` | `g.insert_value` |
| `I_IntToPtr` | `g.inttoptr` |
| `I_Invoke` | `g.invoke` |
| `I_JumpTable` | `g.jump_table` |
| `I_LandingPad` | `g.landing_pad` |
| `I_Load` | `g.load` |
| `I_LShr` | `g.lshr` |
| `I_MetadataAsValue` | `g.metadata_as_value` |
| `I_Mul` | `g.mul` |
| `I_Or` | `g.or` |
| `I_PoisonValue` | `g.poison` |
| `I_PtrAdd` | `g.ptr_add` |
| `I_PtrToAddr` | `g.ptrtoaddr` |
| `I_PtrToInt` | `g.ptrtoint` |
| `I_Resume` | `g.resume` |
| `I_Return` | `g.return` |
| `I_SDiv` | `g.sdiv` |
| `I_Select` | `g.select` |
| `I_SExt` | `g.sext` |
| `I_Shl` | `g.shl` |
| `I_ShuffleVector` | `g.shuffle_vector` |
| `I_SIToFP` | `g.sitofp` |
| `I_SRem` | `g.srem` |
| `I_Store` | `g.store` |
| `I_Sub` | `g.sub` |
| `I_Switch` | `g.switch` |
| `I_ThreadLocal` | `g.thread_local` |
| `I_Trunc` | `g.trunc` |
| `I_UDiv` | `g.udiv` |
| `I_UIToFP` | `g.uitofp` |
| `I_UndefValue` | `g.undef` |
| `I_Unreachable` | `g.unreachable` |
| `I_URem` | `g.urem` |
| `I_VAArg` | `g.va_arg` |
| `I_Xor` | `g.xor` |
| `I_ZExt` | `g.zext` |

Register constraints in type positions omit the sigil: `x.eflags`, `x.rdi`, or
`GR64[x.rax]`; a subregister constraint is `:sub_32bit`. Physical-register
operands use lowercase `$x.rdi`, `$x.rsp`, and `$x.eflags`. Segment values are
`$x.segment.fs`. Generic symbolic values use
`$g.<kind>.<name>`; x86 symbolic values use `$x.<kind>.<name>`. Enum members are
lowercase. The kind component is used consistently because enum member names
collide across categories (for example `none`, `default`, and `internal`); it
makes every enum value unambiguous without relying on parser context. Examples
include `$g.predicate.slt`, `$g.ordering.sequentially_consistent`,
`$g.tail_call.musttail`, and `$x.cc.sign`. A generic attribute with no value is
`null`; `none` is reserved for enum members such as `$g.tail_call.none`, and a
bare `none` produces a hint to use `null`.

The `.mi` spelling is intentionally distinct from LLVM's `.mir` extension.
See [Single-pass MIR tests](mir_tests.md) for capture commands, pass selection,
and the literal-output update workflow.
