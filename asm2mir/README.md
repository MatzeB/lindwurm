# Assembly to MIR

`asm2mir` imports baseline x86-64 AT&T assembly into the existing `MIFunction`
representation. The first milestone is the output of `llc -o - test/inputs/euclid.ll`:
its implicit division operands, loop-carried registers, and conditional
fallthroughs become explicit SSA operands and block arguments.

```bash
make generated
llc -o - test/inputs/euclid.ll | uv run python -m asm2mir
uv run python -m asm2mir input.s
uv run python -m asm2mir --void input.s
uv run python -m asm2mir --return-register rax --return-register rdx input.s
llc -o - test/inputs/euclid.ll | uv run python -m asm2mir --cost-only
```

The Python interface is:

```python
from asm2mir import parse_assembly

with open("input.s", encoding="utf-8") as stream:
    functions = parse_assembly(stream)
```

Every returned function passes the MIR verifier and has `scheduled` and
`registers_assigned` set. It can be printed with `mir.print.print_function`,
read back with `x86.parse.parse_mir`, and emitted with `x86_emit_function`.
Instruction order and physical assignments come from the assembly. This is
an import of already allocated code; rerunning scheduling or allocation is
not part of this milestone.

## Function costs

`--cost` writes a per-function cost report to stderr alongside the MIR on
stdout. `--cost-only` writes just the cost report to stdout. Normal import
does not run cost analysis.

Costs use the shared `X86CostModel`, loop analysis, and block-frequency
estimator also used by `cg_test.py --regalloc-cost`. Each report includes
static cost and estimated cost per function entry, with a note when block
frequencies are capped. The default model charges 1 per machine instruction,
plus 1 for a possible load and 1 for a possible store. Direct unconditional
jumps have their normal instruction cost before block layout. These are
heuristic units, not cycles. For the captured Euclid assembly the report is:

```text
Imported function cost for gcd (heuristic units):
  static: 10.000
  weighted per entry: 37.000
```

This measures the imported MIR, including stack adjustments already present
in the assembly, as well as jumps introduced to represent fallthrough before
block layout. The compiler's register-allocation report measures MIR before
frame layout and final emission. Weighted comparisons also depend on the recovered CFG and
the branch heuristic, so different loop shapes can have different frequency
estimates. See [the shared model documentation](../analysis/README.md).

The `simpllc.sh` wrapper disables LLVM tail duplication and emits
position-independent code (`-tail-dup-placement=0 -relocation-model=pic`):

```bash
./simpllc.sh test/inputs/euclid.ll | uv run python -m asm2mir --cost-only
```

With this wrapper, Euclid has static cost 10.000 and weighted cost 75.000.
Use `uv run python compare_costs.py` to compare all `test/*.ll` inputs with
this compiler; see [the comparison helper documentation](../analysis/README.md#comparing-with-llc).

## Design

1. **Generated syntax (`generate.py`).** `make generated` produces the ignored
   `asm2mir/gen/table.json` alongside `x86/gen/instructions.py`. Both use the same
   `build/instructions.json`. The new table retains the AT&T alternative of
   `AsmString`, named operand ties, and signed immediate information. The
   existing generator remains responsible for register classes, implicit
   defs/uses, state effects, and MIR operand positions.
2. **Typed matching (`matcher.py`, `operands.py`).** Build a mnemonic index
   once, expanding condition-code suffixes such as `j${cond}`. Candidates
   use parsers for registers, integer immediates, labels, and addresses;
   register classes and immediate bounds distinguish the operand forms.
   Ties recover destinations omitted by two-address assembly syntax.
   Accumulator-only arithmetic encodings normalize to general register
   opcodes; branches use `JCC_1`/`JMP_1`. Generic conditional moves and setcc
   instructions are retained despite LLVM marking them codegen-only.
   Other ambiguities are errors.
   The table excludes pseudo, non-64-bit, and VEX/EVEX encodings, including
   APX variants that can change flag effects despite identical spelling.
3. **CFG recovery (`parser.py`).** Labels and terminators split blocks.
   Conditional branches gain explicit fallthrough successors; ordinary
   fallthroughs gain `JMP_1`. Returns feed the MIR's empty exit block.
   A synthetic ABI entry handles a backedge to the function label.
4. **SSA construction (`ssa.py`).** Lower operand effects, recording unresolved
   reads before each register's first local write and the final definitions.
   Use `ir/ssa_construction.py` to resolve those reads: register aliases share
   dense variable indices, reads are attached before publishing final writes,
   and blocks are sealed once all edges and predecessor definitions are known.
   The helper discovers transitive live-ins on demand and removes trivial
   register arguments, retaining actual loop/merge phis. This replaces the
   importer's liveness fixed point and separate argument simplifier.
   State and ABI exit arguments are created explicitly and remain outside
   simplification. Every block keeps its leading state argument; loads,
   stores, and other modeled side effects thread state in assembly order.

The generic helper supplies register SSA wiring, rather than assembly operand
semantics. The importer still owns call clobbers, register views, constraints
and ties, local read-before-write ordering, the synthetic entry for a backedge
to the function label, and explicit state/ABI edge operands. No changes to the
generic helper are required. Register arguments appear in discovery order;
argument names are assigned after construction to avoid naming removed phis.

EAX/RAX and the other GPR aliases share an SSA variable for the enclosing
64-bit register. Operand/result constraints retain the access width;
32-bit writes define the whole register through x86 zero extension. Explicit
register operands retain assigned register-class constraints and ties, while
implicit operands retain fixed-register constraints.

Assembly lacks function signatures. The default assumes one scalar result in
RAX and the repository's SysV callee-saved registers (including RSP). Use
`return_registers=()` for void or supply a tuple of result registers. Entry
arguments are inferred live-ins, so they may conservatively include registers
read by zeroing idioms such as `xor %eax, %eax`.

### Calls without signatures

Direct `call`/`callq` instructions use a conservative scalar SysV model. Each
call reads all six integer argument registers, RSP, RAX (including the variadic
argument count in AL), and memory state. It defines fresh values for all
baseline caller-clobbered GPRs and EFLAGS, and advances memory state. These
definitions describe the bits left by the call, including ABI-undefined bits;
they do not claim that every register contains a meaningful return value.
Callee-saved registers and RSP retain their definitions across the call.
This prevents later register reads from referring to stale pre-call values
without requiring source signatures. It is intended for inspecting and
re-emitting already allocated scalar code.

A `jmp symbol@PLT`, or a jump to another declared function, is a tail-call
terminator. It consumes argument registers, restored callee-saved registers,
and memory state, with no local successor. Its stack restoration already
appears in the input assembly. Plain jumps to local labels stay CFG edges;
an unknown plain target remains an error. Direct tail jumps have their normal instruction cost,
like other unconditional jumps before block layout. Costs count the call-site instruction and its
memory effects, not execution inside the callee.

## Current boundary

Supported forms include 32/64-bit scalar register operations, conditional
moves, `leal` with 64-bit addressing, integer immediates,
direct local jumps and conditional jumps, direct scalar SysV calls and tail
calls, returns, and
`displacement(base,index,scale)` addresses with optional components. Symbolic
RIP-relative and GOTPCREL addresses are supported, as are absolute symbolic
immediates (a symbol with an optional constant offset) in `movl`, `movq`, and
`movabsq`. These remain relocations in MIR instead of becoming numeric constants.
ELF function annotations,
CFI, debug locations, alignment, and comments are accepted. A file may contain
multiple functions and global data; data sections and typed objects outside
functions are skipped. The API returns functions only, so callers must supply
global definitions when linking re-emitted code. Bare named entry labels work
for small examples.

This is not a general assembler. Partial 8/16-bit GPR writes require a merge
operation and are rejected. Indirect control flow, vector/x87 calling
conventions, vectors, prefixes, numeric local labels, arbitrary
assembler expressions, and embedded data are not implemented. Unreachable
instruction blocks are rejected. Instruction coverage and coarse EFLAGS/state
effects are limited by the existing MIR definitions; no individual-flag SSA
or CPU feature validation is performed. CFI and other object-file metadata
are not preserved. Original encoding choices and source label names are not
preserved either.

## Validation

`test/asm2mir/asm2mir.euclid.s` is captured from LLVM 21.1.8's output for `euclid.ll`.
The paired `.t` test records the imported MIR. Python tests cover operand
selection, implicit defs/uses, ties, aliasing, address/state handling, CFGs,
SSA dominance, MIR text roundtrips, and rejected inputs. When `llc`, a C
compiler, and an x86-64 host are available, an integration test obtains fresh
`llc` output, imports and re-emits it, and executes the resulting GCD function.

`test/asm2mir/test_asm2mir_corpus.py` covers the original 25 supported `.ll` inputs
using fresh `llc` output, MIR text roundtrips, and assembly to object files.
Execution tests also exercise conditional moves, LEA arithmetic, memory
arithmetic, and symbolic addresses. See [SURVEY.md](SURVEY.md) for the broader
38-file survey. A separate binarytrees regression imports and roundtrips all
four functions, supplies the omitted format string, and executes several tree
depths, exercising recursive calls, allocation, printing, and tail calls.

MIR output uses `func @name`, `%name` SSA values, `$x.rdi` register operands,
`x.eflags` register constraints, `$x.cc.equal` condition codes, and
`:sub_32bit` subregister annotations. Unnamed values, including state, receive
numbers in definition order. The file begins with the effective target triple and data layout; see
[MIR syntax](../doc/mir_syntax.md) and [MIR tests](../doc/mir_tests.md) for the
complete grammar and output update workflow.
