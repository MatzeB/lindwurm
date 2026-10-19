# Python llparse bugs found during the Rust port

Record confirmed reference issues here as they are found. Each entry should
include the affected function, a reproducer, the observed and expected behavior,
and a Rust regression when available. Document unsupported features separately;
a deliberate decline is not itself a bug.

Unless otherwise dated, entries below were reproduced on 2026-10-16 against
Python llparse commit
`25e56113b6db2ba06884855ef1eb7b9d163d6f68`. The entries below describe the original failures; see the fix status below.
Python source paths below are relative to
`~/dev/llparse`; LLVM source paths are relative to `~/dev/llvm-project/llvm`.

## Fix status (2026-10-17)

Python `main` now contains fixes through
`af583f584cd339bab94fe36ddfd19d3b73b85670`. The checkout at `~/dev/llparse`
was updated with the user's authorization. The following commits address the
PY-001–020 findings; individual bug descriptions below retain their historical
reproduction details.

| Findings | Fix commit |
| --- | --- |
| PY-001–004, PY-007: loop preparation/LCSSA | `05f38de9` |
| PY-005–006: parser/prototypes/target extensions | `fd9d3fc8` |
| PY-008–010: recurrence traversal/pointers/products | `cf1bef0b` |
| PY-011–013: min/max widths/backedge bounds | `1749e079` |
| PY-014: IVUsers recursion | `e197af88` |
| PY-015: unreachable users | `d393df4c` |
| PY-016: wide immediate extraction | `ed37a8a2` |
| PY-017–018: PHI reuse/poison/post reads | `4b053a33` |
| PY-019: unfolded compare offset | `0458e96d` |
| PY-020: exact compare products and sums | `af583f58` |

Verification on this revision: 63 focused Python unit tests and two parser
transcript tests pass. The PY-019 and PY-020 scripts now accept `--expect-fixed`;
the actual helpers preserve the original truth tables under LLVM verification
and execution. This is targeted fix verification, not full-pass parity. PY-021–026 below are new
open findings on this fixed revision.

The historical pin remains available at `~/dev/llparse_reference_25e56113`.
These two scripts choose it by default when present; `--expect-fixed` chooses
`~/dev/llparse`. Historical reproducers (including the PHI-reuse comparison) can use
`--python-root ~/dev/llparse_reference_25e56113`. Active algebra/analysis/use/
candidate/solver and native-pass oracle manifests now use the fixed revision;
the separate historical reproducers retain their original failure assertions. Generated x86/asm2mir support
in the historical worktree links to the existing generated files; tracked
source remains at the original pin.

## PY-001: LCSSA inserts an illegal token PHI

**Affected:** `isel/loop_simplify.py::form_lcssa`.

On LLVM's `test/Transforms/LCSSA/mixed-catch.ll`, the catchswitch token is defined
inside the loop and used by an outside catchpad. Python inserts a `phi token`
in `catch2` and redirects the catchpad to it. Token values cannot be merged
through PHIs; the LLVM fixture explicitly checks that this block has no PHI.

Expected: leave token uses alone, following LLVM's default
`Loop::isLCSSAForm(..., IgnoreTokens=true)` convention. See
`lib/Analysis/LoopInfo.cpp` and `include/llvm/Analysis/LoopInfo.h`.

Rust regression: [tokens_keep_original_uses_while_ordinary_values_are_closed](../tests/llvm_lcssa_reconstruction.rs).
The LLVM fixture supplies an actual exception-handling case; the Rust test
checks the token exemption together with ordinary value closure.

**Caveat:** Python's subsequent trivial-PHI cleanup removes this PHI, masking
the invalid intermediate IR. Reproduce before cleanup.

## PY-002: LCSSA reports success with an unclosed outside-edge use

**Affected:** `isel/loop_simplify.py::form_lcssa`, called on a loop with a
non-dedicated exit.

Take [lcssa_downstream_merge.ll](../tests/fixtures/lcssa_downstream_merge.ll)
and redirect `b` to `a`. Python inserts one boundary PHI in `a`, with the
original `%next` as the value incoming from `b`. A PHI reads its incoming value
on its predecessor edge: this is an outside-loop use of `%next`, so the result
is still not LCSSA. Ordinary SSA validity alone does not catch it.

Expected: close the use through a boundary in `b` as well, or decline without
edits. LLVM's `lib/Transforms/Utils/LCSSA.cpp` also accounts for outside incoming
PHI uses during reconstruction.

Rust regression: [non_dedicated_exit_inputs_read_another_exit_boundary](../tests/llvm_lcssa_reconstruction.rs).

**Scope:** this concerns the standalone helper. The usual strength-reduction
pipeline calls loop simplification first, which prepares dedicated exits.
Python's documented decline for general downstream SSA reconstruction is a
separate limitation, not this bug.

## PY-003: Parallel edges are counted as one preheader/backedge

**Affected:** `isel/loop_simplify.py::simplify_loop`.

On [loop_simplify_parallel_edges.ll](../tests/fixtures/loop_simplify_parallel_edges.ll),
Python returns `True` without editing the four-block function. The header still
has four predecessor occurrences: two entry edges and two latch edges. The
checks deduplicate predecessor blocks and successor destinations, losing edge
multiplicity.

Expected under LLVM's loop form rules: introduce a preheader and latch so the
header has one entering edge and one backedge. See
`include/llvm/Support/GenericLoopInfoImpl.h` (`getLoopPreheader`, `getLoopLatch`)
and `lib/IR/BasicBlock.cpp` (`isLegalToHoistInto`).

Rust regression: [parallel_entry_and_latch_occurrences_become_single_header_edges](../tests/llvm_linked_loop_simplify.rs).
This is a loop-form discrepancy; it does not by itself establish a miscompile.

## PY-004: Failed loop preparation leaves partial CFG edits

**Affected:** `isel/loop_simplify.py::simplify_loop`.

On [loop_simplify_unsupported_exit.ll](../tests/fixtures/loop_simplify_unsupported_exit.ll),
Python returns `False` after increasing the function from eight blocks to ten.
It creates a preheader and splits an earlier exit before discovering a later
unsupported exit edge.

Expected for a failure that callers can safely skip: preflight all required
edges before editing, or explicitly expose the partial mutation in the API
contract. The current docstring promises readiness as the return value but does
not promise rollback, so this is recorded as an API/partial-mutation hazard,
not a claim that it violates an explicit atomicity guarantee.

Rust preplans the edits and declines unchanged. Regression:
[a_late_unsupported_exit_prevents_all_planned_preheader_and_exit_edits](../tests/llvm_linked_loop_simplify.rs).

## PY-005: Overload shorthand can merge distinct prototypes under one name

**Affected:** `llvm_parse/parser.py::_declare_intrinsic`.

**Scope:** Python's implicit overload-shorthand extension. Standard LLVM IR
requires consistent call-site function types for an unresolved intrinsic name;
this reproducer intentionally exercises the extension's promise to create
separate declarations for separate prototypes.

On [implicit_intrinsic_overload_collision.ll](../tests/fixtures/implicit_intrinsic_overload_collision.ll),
two calls return `i32` but take `i32` and `i64` respectively. Both generated names
become `llvm.test.overload.i32`. Python silently reuses the first function
object, so the second call points at a declaration with the first call's
parameter type. Its stored call-site prototype still has the second type.

Expected: derive distinct unambiguous names using the intrinsic's actual
mangling rules, or reject the ambiguous shorthand. Rust now rejects this
collision, including collisions with explicit declarations of a different
prototype or with a non-function global. Ordinary compatible overload
shorthand remains supported.

Rust regressions: [llvm_implicit_intrinsics.rs](../tests/llvm_implicit_intrinsics.rs),
`ambiguous_overload_names_cannot_silently_discard_distinct_prototypes` and
`overload_shorthand_reuses_only_compatible_canonical_declarations`.

Run from the Rust repository root with `~/dev/llparse/.venv/bin/python`:

```python
from io import StringIO
from pathlib import Path
import sys
sys.path.insert(0, str(Path.home() / "dev/llparse"))
from llvm_parse.parser import parse
from llvm_ir.instructions import CallBase

module = parse(StringIO(Path("tests/fixtures/implicit_intrinsic_overload_collision.ll").read_text()))
function = next(f for f in module.functions if f.basic_blocks)
calls = [i for b in function for i in b if isinstance(i, CallBase)]
print("same target:", calls[0].operands[0] is calls[1].operands[0])
print("call widths:", [[t.bits for t in c.function_type.parameter_types] for c in calls])
print("target widths:", [[t.bits for t in c.operands[0].value_type.parameter_types] for c in calls])
```

Observed: `same target: True`, call widths `[[32], [64]]`, target widths
`[[32], [32]]`. No downstream miscompile is claimed from this parser observation.

## PY-006: Target extension zero/global properties are not checked

**Reproduced:** 2026-10-17 on the Python revision recorded above.

**Affected:** `llvm_parse/parser.py::_parse_zero_initializer` and `_parse_global`.

Python accepts and prints all three inputs below:

```llvm
define void @f() {
  %x = freeze target("spirv.Image") zeroinitializer
  %y = freeze target("unknown_target_type") zeroinitializer
  ret void
}
```

```llvm
@g = external global target("unknown_target_type")
```

Expected: reject both zero constants and the unknown target-type global. LLVM's
target type table gives `spirv.Image` a pointer layout and global-storage
permission, but no `HasZeroInit`; unknown extensions have neither `HasZeroInit`
nor `CanBeGlobal`. Sizedness or being first class does not imply either property.
See `lib/IR/Type.cpp::getTargetTypeInfo`, the reader's `ValID::t_Zero` handling,
and `Verifier::visitGlobalVariable`. Nix LLVM 21.1.8 independently rejects these
inputs with “invalid type for null constant” or “illegal target extension type”.

Python's zero parser creates `ConstantTargetNone` for any `TargetExtType`, and
its global path has no corresponding target-property check. This is a parser
validation gap; no downstream miscompile is claimed. The Python checkout was
not modified.

Rust regressions: [llvm_target_extensions.rs](../tests/llvm_target_extensions.rs),
including the LLVM acceptance matrix, native rejected-edit snapshots and named
aliases. Internal verifier regressions also construct reciprocal but invalid
constant/global graphs. Local evidence:
`/tmp/llparse_target_extension_python_reference.log` and
`/tmp/llparse_target_extension_llvm_reference.log`.

Reproduce each source separately from the Python checkout using:

```python
from io import StringIO
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module

source = '@g = external global target("unknown_target_type")\n'
module = parse(StringIO(source))
output = StringIO()
print_module(print_context(output, module), module)
print(output.getvalue())
```

## PY-007: LCSSA routes swifterror storage through an illegal PHI

**Reproduced:** 2026-10-17 on the recorded Python revision.

**Affected:** `isel/loop_simplify.py::form_lcssa`.

On [swift_error_lcssa.ll](../tests/fixtures/swift_error_lcssa.ll), Python returns
one exit PHI and redirects the outside call through it. A swifterror alloca
cannot be used by a PHI, and a fixed swifterror call argument must originate
from marked storage or a marked caller parameter. Both restrictions fail.

The Python parser/printer's output before the pass is accepted by Nix LLVM
21.1.8's verifier. After the pass it is rejected with diagnostics identifying
the new PHI as both an illegal storage user and an invalid call argument.
The same input also exposes LLVM-006 in [llvm_bugs.md](llvm_bugs.md): LLVM
21.1.8's own LCSSA pass introduces the same invalid construction. This bug is
therefore not unique to the Python implementation.

Expected: decline before editing or avoid introducing illegal swifterror uses.
Rust's preflight now declines escaping swifterror storage without changing the
module. Regression: `lcssa_declines_escaping_swift_storage_before_editing_the_loop`
in [llvm_swift_error.rs](../tests/llvm_swift_error.rs).

This concerns the standalone LCSSA stage before trivial-PHI cleanup. Cleanup
can remove this particular single-input PHI, masking the intermediate violation;
no full-pipeline miscompile is claimed. The Python checkout remains unchanged.
The local reproducer `/tmp/llparse_swift_error_lcssa_reference.py` parses a fresh
module, computes its loop/dominator tree, calls form_lcssa, prints before/after
modules and checks both with LLVM. Evidence is retained in
`/tmp/llparse_swift_error_lcssa_reference.log` and its named before/after files.

## PY-008: Deep in-loop recurrence arithmetic raises RecursionError

**Reproduced:** 2026-10-17, Python llparse at the reference revision above,
with the interpreter's default recursion limit of 1000.
**Affected:** llvm_analysis/recurrence.py, Recurrences._describe/_structural/
_arithmetic while describing a long update chain inside a loop.

An i64 header PHI starts at zero and its backedge value is computed by 8,192
successive additions of one. LLVM 21.1.8 verifies the input without diagnostics.
Asking Python to describe the last update raises RecursionError rather than
returning its recurrence or a deliberate unsupported result. The iterative
warm-up applies to instructions outside the loop, leaving this in-loop path
recursive. The expected update is `{8192,+,8192}`; its PHI is `{0,+,8192}`.

Generate the loop with this body (entry branches to loop):

```python
length = 8192
body = [f"%iv = phi i64 [0, %entry], [%v{length - 1}, %loop]"]
for index in range(length):
    operand = "iv" if index == 0 else f"v{index - 1}"
    body.append(f"%v{index} = add i64 %{operand}, 1")
body.append("br label %loop")
```

Parse it, construct LoopRecurrences(function_loops(function)), take the analysis
for loop.header and call describe on the final v8191 instruction. Local evidence
is /tmp/llparse_loop_recurrence_python_depth.json, including the LLVM result,
recursion limit, input SHA-256 and traceback. The generated source is
/tmp/llparse_loop_recurrence_long.ll. No Python source was changed.

**Rust status:** the explicit event stack handles this chain even when the
update is queried before its PHI. The native regression checks both descriptions
in tests/llvm_loop_recurrences.rs. This is a reference robustness failure, not
evidence of an incorrect successful Python transformation.

## PY-009: Recurrence analysis equates distinct non-integral pointer casts

**Reproduced:** 2026-10-17 against the reference revision above.
**Affected:** llvm_analysis/recurrence.py, Recurrences._structural's PtrToInt
case. It turns a pointer base into an ordinary shared integer term without
consulting the module's non-integral address-space properties.

```llvm
target datalayout = "e-p:64:64-p1:64:64-ni:1"
define i64 @f(ptr addrspace(1) %base, i1 %choose) {
entry:
  br label %loop
loop:
  %a = ptrtoint ptr addrspace(1) %base to i64
  %b = ptrtoint ptr addrspace(1) %base to i64
  %difference = sub i64 %a, %b
  br i1 %choose, label %loop, label %exit
exit:
  ret i64 %difference
}
```

LLVM 21.1.8 verifies this input. Python describe(difference) reports constant
zero. That equality is not valid for the address-space contract: the pointer's
integer representation may depend on environmental state, and two distinct
casts need not agree. The [LLVM non-integral pointer specification](https://github.com/llvm/llvm-project/blob/llvmorg-21.1.8/llvm/docs/LangRef.rst#non-integral-pointer-type)
explicitly discusses this subtraction. This observation concerns an invalid
analysis fact; an end-to-end machine-code miscompilation was not demonstrated.

Evidence: /tmp/llparse_nonintegral_recurrence_audit.json records the complete
input, successful LLVM verification and Python's zero start/step and constant
classification. Source also resides in /tmp/llparse_nonintegral_recurrence.ll.

**Rust status:** the new analysis leaves non-integral pointer casts opaque,
using the supplied native DataLayout. Distinct loop-local conversions remain
distinct variant terms. Subtracting an integer SSA result from itself still
cancels, as it should. A native regression covers both cases. No Python source
was modified, and this difference is not forced to match the reference.

## PY-010: Single-product normalization recursively explores unused subproducts

**Reproduced:** 2026-10-17 against the reference revision above.
**Affected:** llvm_analysis/recurrence.py, LoopRecurrences._factorize/_without.

Building one product of sixteen independent i64 argument terms exceeds a local
three-second subprocess limit; the four-factor control completes successfully.
The reproducer performs only algebra construction, with no loop traversal or
transformation. The issue is structural: _factorize computes the product with
one factor removed *before* finding whether there is another summand to combine.
_without constructs another normalized single-product form, recursively entering
_factorize again. A lone product has no other summand, so this recursive subset
exploration cannot produce a useful common-factor rewrite.

Minimal algebra setup after parsing sixteen i64 arguments into `arguments`:

```python
manager = LoopRecurrences([])
forms = [manager.linear(64, 0, [(value, 1)]) for value in arguments]
product = forms[0]
for form in forms[1:]:
    product = manager.multiply(product, form)
```

The complete child program, successful control and bounded timeout observation
are in /tmp/llparse_product_subexpressions_python.json. A timeout establishes
this resource problem under the recorded bound, not that the operation can never
finish or that its eventual mathematical result is wrong.

**Rust status:** normalization returns immediately for fewer than two summands
and finds a common-factor partner before constructing remainder products.
The sixteen-factor regression retains one flat product, bounds the arena size
and independently evaluates it. Native term ranks stay deterministic but do not
reproduce allocations of unused reference subproducts. No Python source was
modified.

## PY-011: Min/max flattening crosses a truncation and loses operand widths

**Reproduced:** 2026-10-17 against the reference revision above.
**Affected:** llvm_analysis/recurrence.py, LoopRecurrences.min_max and min/max
node construction; isel/lsr_expand.py, Expander._min_max.

The LLVM-verified reproducer is tests/fixtures/recurrence_minmax_truncation.ll:
an i16 unsigned maximum is truncated to i8, then combined with i8 7 using
llvm.umax.i8. Python flattens the nested same-kind maximum without checking its
width, describing the outer value as `(7 umax a umax b)`. The descriptor is i8,
but its operands have widths [8, 16, 16]. Passing node_of's result to
Expander.expand produces an i16 result for the requested i8 expression.

Truncation cannot commute with this maximum. For a=256 and b=255 the original
expression returns 7; truncating each input before comparison would return 255,
and truncating the flattened maximum afterward would return 0. These examples
show the lost semantics; an end-to-end machine-code miscompile was not tested.
The observed reference defect is the mixed-width description and expansion.

Reproduce by parsing the fixture, constructing function_loops and LoopRecurrences,
describing `%outer`, then calling node_of and Expander.expand at that instruction.
The recorded input, LLVM verification status, description, node and actual
expanded result width are in /tmp/llparse_minmax_truncation_python.json.

**Rust status:** same-kind min/max flattening requires equal widths. Native
algebra and loop-description regressions retain the i16 maximum behind its i8
truncation and preserve the outer i8 result. This intentional difference is kept
separate from ordinary Python parity fixtures. No Python source was modified.

## PY-012: A non-unit counter can wrap before its reported backedge bound

**Reproduced:** 2026-10-17 against the reference revision above.
**Affected:** llvm_analysis/recurrence.py, _exit_count.

In tests/fixtures/recurrence_range_bugs.ll, `overshoot` starts an i8 counter at
zero, adds 100 after each successful header test and continues while the counter
is unsigned-less-than 250. Python reports a maximum of 3 backedges, computing the
ceiling of (250 - 0) / 100. It checks whether the comparison limit fits, but not
whether the actual final counter for that count fits. The third update wraps
300 to 44, so it does not reach the exit. Independent modular execution takes
23 backedges and exits with counter 252.

**Rust status:** count proofs check the actual endpoint start + step * count,
including overshoot. Native analysis declines this case and still proves the
nonwrapping control with bound 200 (two backedges). The error demonstrated here
is the reported count; an end-to-end machine-code miscompile was not tested.

## PY-013: A bypassable latch exit does not bound all loop backedges

**Reproduced:** 2026-10-17 against the reference revision above.
**Affected:** llvm_analysis/recurrence.py, LoopRecurrences.max_backedge_count.

The `bypass` function in tests/fixtures/recurrence_range_bugs.ll has two latches.
Both increment the counter by one, but only `fast` tests whether its next value
is less than 3. `slow` returns to the header unconditionally. Python takes the
minimum of candidate exit counts and reports at most 2 backedges without proving
that each iteration executes the chosen exit test. With choose=false, every
iteration takes slow and the loop can run forever. The counter cycles through
all 256 values; Python also reports the incorrect unsigned recurrence range
[0, 2] rather than a conservative range containing those values.

**Rust status:** a candidate exit test must dominate every backedge source.
Native count and recurrence-range queries decline this case. An end-to-end
machine-code miscompile was not tested.

### Reproduce PY-012 and PY-013

From the Rust root, using the Python checkout's interpreter:

```sh
~/dev/llparse/.venv/bin/python scripts/reproduce_python_recurrence_range_bugs.py --opt /path/to/opt
```

The committed script only reads Python source and changes in-memory parsed IR.
It checks the reference counts, independently executes the wrapping counter,
checks the erroneous bypass recurrence range and optionally verifies the input
with opt. The recorded LLVM 21.1.8 run is
/tmp/llparse_recurrence_range_python_bugs.json. Native regressions are in
llvm_recurrence_ranges.rs. No Python source was modified.

## PY-014: IVUsers traversal overflows after recurrence descriptions are warmed

**Reproduced:** 2026-10-17 against the reference revision above.
**Affected:** isel/strength_reduction.py, collect_uses.add_users_if_interesting.

A loop has one i64 induction PHI and an independent simple increment. A side
chain of 8,192 additions consumes that PHI and ends at a void call. Describing
all 8,198 instructions first succeeds at the default recursion limit of 1,000;
collect_uses then raises RecursionError after entering 998 instructions. This
isolates the recursive user walk from PY-008's deep recurrence evaluation.
The same program shape with 32 additions succeeds and reports one terminal use.

Reproduce from the Rust root:

```sh
~/dev/llparse/.venv/bin/python scripts/reproduce_python_iv_user_depth.py --opt /path/to/opt
~/dev/llparse/.venv/bin/python scripts/reproduce_python_iv_user_depth.py --length 32 --opt /path/to/opt
```

The script constructs the program in memory, optionally verifies it with LLVM,
warms every instruction description and records collection's result without
changing the recursion limit or Python source. LLVM 21.1.8 verifies both runs:
/tmp/llparse_iv_user_python_depth.json and
/tmp/llparse_iv_user_python_depth_control.json.

**Rust status:** counter-user collection uses an explicit event stack and a
precomputed instruction layout order. The 8,192-addition regression completes,
reports the final call's single source value/operand slot, and visits all 8,195
relevant instructions. No Python source was modified.

## PY-015: Post-increment classification looks up an unreachable dominator node

**Reproduced:** 2026-10-17 against the reference revision above.
**Affected:** isel/strength_reduction.py, _Instance._should_use_post_increment.

The LLVM-verified tests/fixtures/lsr_use_unreachable.ll has an ordinary counted
loop, a reachable exit reading its counter and an unreachable block that also
reads that counter. collect_uses records both returns. Calling the actual
post-increment helper on the dead-block use raises KeyError for its absent
dominator-tree node. The reachable exit use is the positive control and returns
True. This demonstrates the helper failure; an end-to-end pipeline failure was
not tested, and prior dead-block cleanup may avoid it in some pipelines.

Reproduce from the Rust root:

```sh
~/dev/llparse/.venv/bin/python scripts/reproduce_python_post_increment_unreachable.py --opt /path/to/opt
```

The committed script reads Python source, parses an in-memory module and calls
the reference helper with its actual loop membership/latch/dominator tree.
The LLVM 21.1.8 observation is in
/tmp/llparse_post_increment_unreachable_python.json.

**Rust status:** classification checks reachability before dominance queries,
returns an explicit Unreachable decision for the dead user and still marks the
reachable exit post-increment. Native tests cover both. No Python source was
modified.

## Reproduce PY-001 through PY-004

Run from the Rust repository root using `~/dev/llparse/.venv/bin/python`.
The script only parses and mutates in-memory modules. It needs the Python and
LLVM checkouts at the paths above, but no LLVM executable or Rust build.

```python
from io import StringIO
from itertools import count
from pathlib import Path
import sys

sys.path.insert(0, str(Path.home() / 'dev/llparse'))
from graph.dominance import compute_dominator_tree
from llvm_analysis.loops import function_loops
from llvm_parse.parser import parse
from isel.loop_simplify import form_lcssa, simplify_loop


def load(source, header):
    module = parse(StringIO(source))
    function = next(f for f in module.functions if f.basic_blocks)
    loop = next(l for l in function_loops(function) if l.header.name == header)
    serial = count()
    fresh = lambda base: f'{base}.bug_repro.{next(serial)}'
    return function, loop, fresh


def close(function, loop, fresh):
    tree = compute_dominator_tree(function.basic_blocks[0], lambda b: b.predecessors(), lambda b: b.successors())
    return form_lcssa(loop, tree, fresh)

source = (Path.home() / 'dev/llvm-project/llvm/test/Transforms/LCSSA/mixed-catch.ll').read_text()
f, loop, fresh = load(source, 'for.cond')
added = close(f, loop, fresh)
print('PY-001:', [(p.name, str(p.type)) for p in added])

source = Path('tests/fixtures/lcssa_downstream_merge.ll').read_text().replace('b:\n  br label %join', 'b:\n  br label %a')
f, loop, fresh = load(source, 'loop')
added = close(f, loop, fresh)
unclosed = [(p.operands[i].name, p.parent.name, p.operands[i + 1].name)
            for p in added for i in range(0, len(p.operands), 2)
            if p.operands[i].parent in loop.blocks and p.operands[i + 1] not in loop.blocks]
print('PY-002: added=', len(added), 'unclosed=', unclosed)

for issue, file, header in [
    ('PY-003', 'loop_simplify_parallel_edges.ll', 'header'),
    ('PY-004', 'loop_simplify_unsupported_exit.ll', 'loop'),
]:
    f, loop, fresh = load(Path('tests/fixtures', file).read_text(), header)
    before = len(f.basic_blocks)
    ready = simplify_loop(loop, fresh)
    print(issue, 'ready=', ready, 'blocks=', (before, len(f.basic_blocks)),
          'header predecessors=', len(list(loop.header.predecessors())))
```

Expected observations on the recorded Python revision:

- `PY-001`: the added PHI has token type.
- `PY-002`: one added PHI; unclosed use `('next', 'a', 'b')`.
- `PY-003`: `ready=True`, blocks `(4, 4)`, four header predecessors.
- `PY-004`: `ready=False`, blocks `(8, 10)`.

When an upstream fix lands, retain its reproducer and record the fixing revision
and the changed observation here.

## PY-016: ExtractImmediate loses the high bits of a wide integer

**Affected:** `isel/lsr_formula.py::Registers._extract_immediate`, reproduced
2026-10-17 at the pinned Python revision above.

For an i128 register with constant `2^80 + 7`, `extract_immediate` returns an
immediate of 7 and a zero remainder. Adding them reconstructs 7, losing `2^80`.
The inner helper converts the constant to i64 and clears the entire constant
rather than subtracting the extracted immediate. The outer helper preserves the
original when the low 64 bits are zero, so `2^80` alone is a passing control;
the ordinary i128 constant 7 also passes.

Reproduce with `~/dev/llparse/.venv/bin/python scripts/reproduce_python_wide_immediate.py`.
The script calls the actual register helper and checks reconstruction independently
with Python integer arithmetic; it does not change the reference checkout.
This is a helper-level correctness bug; no end-to-end miscompilation is claimed.
The native `llvm_lsr_fixups` regression reconstructs constants modulo widths
1, 8, 32, 64, 128 and 257, retaining wide high bits in the remainder.

## PY-017: Existing-counter reuse can introduce poison into a wrapping node

**Affected:** `isel/lsr_expand.py::Expander._reusable_phi` and
`_plain_increment_of`, reproduced 2026-10-17 at the pinned Python revision.

The node model represents plain modular arithmetic; it carries no `nsw`, `nuw`,
`exact`, range or other poison-generating promises. `_plain_increment_of` checks
only instruction classes, operand order and step availability. It accepts an
`Add` carrying `nsw`, and `_reusable_phi` compares descriptions that omit that
promise. It also accepts promises in a counter's described start/step dependency
slice, such as `lshr exact` or a modeled min/max call with a return `range`.

`poison_counter` in `tests/fixtures/lsr_expand_reuse.ll` has an unused i8 PHI
starting at 127 and incremented by `add nsw i8 ..., 1`. An independent index runs
exactly two iterations, and the original function returns the defined constant
-128. Requesting an unflagged AddRecNode with start 127 and step 1 should produce
-128 at the exit. Python reuses the flagged PHI. Its first update computes
127 + 1, outside the signed i8 range, so the PHI read in the second iteration is
poison. The unchanged LLVM LangRef's add semantics specify poison on signed
overflow with `nsw` (`llvm/docs/LangRef.rst`, add section, pinned checkout).

Reproduce the actual Python helper decisions and inspect the selected update's
flags with:

```sh
~/dev/llparse/.venv/bin/python scripts/compare_lsr_phi_reuse.py --rust-binary ../llparse_rusty_target/debug/examples/lsr_expand --opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

The script checks the Python revision and all 17 reuse cases. Five deliberately
differ to avoid introducing poison; the other twelve match. Both diagnostics
prepare scalar GEPs, which already weakens the inbounds fixture before reuse;
Rust separately tests that an unprepared inbounds update cannot be reused.
The overflow witness is a signed-range check plus inspection of the actual
Python-selected update's `nsw` flag. LLVM verifies the outputs and reduces the
native unflagged counter to -128. An optimizer's ability to refine poison to a
defined value is not used as an oracle for the Python loop's definedness.

This is an expansion-helper contract bug, not a demonstrated full LSR pipeline
miscompilation. Rust's `flagged_unused_phi_cannot_poison_a_new_wrapping_counter`
regression constructs the plain modular root, rejects the unrelated flagged
PHI, and verifies/executes the generated loop with LLVM. Source PHIs and flags
remain untouched. Reuse also checks modeled dependencies for poison-generating
promises, stopping at opaque SSA leaves that are already inputs of the requested
expression. Harmless metadata/function attributes and opaque flagged inputs are
passing controls. The Python checkout has not been modified.

## PY-018: Inner-counter reuse ignores post-increment reads in its start

**Affected:** `isel/lsr_expand.py::Expander._reusable_phi`, reproduced
2026-10-17 at the pinned Python revision.

The reuse lookup compares the unqualified AddRecNode to the source PHI's node.
It does not account for `post_increment` when the start or step contains an
outer recurrence. Reusing the old inner PHI then bypasses expansion of the
modified outer read.

In `pointer_nested` from `tests/fixtures/lsr_expand_dag.ll`, outer `%p` starts at
`%base` and advances 16 bytes; inner `%q` starts at the current `%p` and advances
8 bytes. Request `%q` with `post_increment={outer}`. Its start must use `%p + 16`,
while its own read remains pre-increment. Python returns the existing `%q`, whose
start used the unincremented `%p`. With base 4096, two outer iterations and three
inner iterations, the requested value is 4144; Python produces 4128.

The same `compare_lsr_phi_reuse.py` command documented for PY-017 calls the actual
Python Expander with that post-increment set. It asserts the reused-PHI identity,
verifies both modules with LLVM, and executes them to check the exact values:
4144 native and 4128 Python. This demonstrates an expansion-helper error; no
full LSR pipeline miscompilation is claimed.

Rust's `an_outer_post_increment_changes_an_inner_counters_start_and_prevents_reuse`
regression declines the existing inner PHI when a counter in its start/step is
read post-increment. It checks both pre/post reads of the inner counter, including
64 LLVM executions across varying outer/inner trip counts. A default read still
reuses the original PHI without emitting instructions. The dependency walk is
iterative. The Python checkout has not been modified.

## PY-019: Negative-scaled compare expansion gives an unfolded offset the wrong sign

**Affected:** `isel/strength_reduction.py::_Instance._expand_fixup`, reproduced
2026-10-17 at the pinned Python revision.

For an ICMP_ZERO formula with scale -1, a nonzero folded offset and a nonzero
unfolded offset, the helper moves the scaled register to the comparison's left
side but leaves the unfolded offset positive. Its sign must also change.

The reproducer's formula is `-iv - 5 + 5`, with fixup offset 42. It reconstructs
`42 - iv`, so equality with zero means `iv == 42`. Python accepts the formula
through its actual `legal_use` helper, then rewrites the comparison as
`iv + 5 == 37`, meaning `iv == 32`. The correct folded form is
`iv - 5 == 37`. This uses plain modular i8 arithmetic, with no poison promises.

```sh
~/dev/llparse/.venv/bin/python scripts/reproduce_python_icmp_unfolded.py --opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

The script checks the reference revision, invokes the actual `_rewrite` and
`_expand_fixup` helpers, verifies both modules and executes the original and
rewritten functions with LLVM at inputs 32 and 42. The truth values are reversed.
It does not change the Python checkout. This is a legal-formula expansion bug;
it has not been shown that the default candidate search selects this formula,
and no full-pass miscompilation is claimed.

Rust regression: `negative_scaled_compare_accounts_for_both_immediate_offsets`
in `tests/llvm_lsr_application.rs`, using the same `lsr_apply.ll` fixture and
checking both inputs with LLVM execution.

## PY-020: Compare rescaling proves no-wrap after modular multiplication has already lost bits

**Affected:** `isel/strength_reduction.py::_Instance._scalable_compare` and
`_generate_icmp_zero_scales`, reproduced 2026-10-17 at the pinned revision.

For an unflagged i8 recurrence `{0,+,64}`, scaling by 4 first constructs the
modular product `{0,+,0}`. The helper then checks this collapsed product's range,
rather than proving that multiplication of the original values is exact. It
accepts the zero register even though the original recurrence is nonzero at
iterations 1, 2 and 3.

The reproducer invokes actual `_generate_icmp_zero_scales`, `_insert_formula`
(including target legality), and `_rewrite`/`_expand_fixup` with interesting factor
4. The generated formula replaces `iv == 0` with an always-true comparison.
`collapse(2)` returns false before rewriting and true afterward. An independent
iteration counter bounds execution; no overflow flags or poison assumptions
are involved. LLVM verifies both modules and executes five inputs for each.
The default collector/search has not been shown to select this factor/formula;
this establishes a generator/rewrite-helper bug, not a full-pass miscompilation.

```sh
~/dev/llparse/.venv/bin/python scripts/reproduce_python_compare_scale.py --opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

Fixture: `tests/fixtures/lsr_compare_scales.ll`. Native regressions in
`tests/llvm_lsr_compare_scales.rs` reject the collapsed even scale and require
zero preservation of the complete comparison equation, including offsets.
Range proofs use the original expression and include one extra iteration for
post-increment reads. Odd factors are units modulo 2^bits and remain valid even
without range bounds. The Python checkout remains unchanged.

## PY-021: Post-increment normalization makes the first value depend on a poison stride

**Affected:** `isel/strength_reduction.py::_normalized` and
`isel/lsr_expand.py::Expander._add_rec` / counter initialization. Reproduced
2026-10-17 with the full `x86_strength_reduce` pass on fixed main
`af583f584cd339bab94fe36ddfd19d3b73b85670`; this finding remains open.

Fixture: `tests/fixtures/lsr_poison_exit.ll`. The source PHI is `{0,+,step}`.
Its first value is zero even if the argument `step` is poison. A call taking
that value as `noundef` may return false immediately, after which the function
returns zero. The unused update on that exit path may be poison without UB.

The pass marks the call/exit read post-increment and normalizes the recurrence
to `{-step,+,step}`. Expansion emits a strict `sub 0, step` initial value and
an `add phi, step` for the first call argument. With a poison stride, that
argument is poison rather than zero; passing it as `noundef` introduces UB.
This does not depend on selecting an unusual formula or on wrap flags.

```sh
~/dev/llparse/.venv/bin/python scripts/reproduce_python_poison_stride.py --opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

The script runs the actual full Python pass, checks first-iteration strict
poison propagation directly over its native operands, and optionally asks LLVM
to verify both modules. It supports `--expect-fixed` for a future fix. This is
not a runtime poison detector: LLVM execution/optimization can refine poison
and therefore may conceal the problem.

Rust canonicalizes the shifted start before emitting a new post-increment
counter. Existing-PHI reuse separately checks initial-value and stride
provenance and declines an unshifted reuse when shifting cancels an initial
term. Regressions cover the full default pipeline plus simple and factored
symbolic strides with unrelated poisonous matching PHIs:
`tests/llvm_exit_conditions.rs` and `tests/llvm_lsr_expansion.rs`.

## PY-022: Maximum-bound rewriting ignores which equality edge exits

**Affected:** `isel/strength_reduction.py::_Instance._optimize_max` /
`_optimize_loop_term_cond`. Reproduced 2026-10-17 on fixed main
`af583f584cd339bab94fe36ddfd19d3b73b85670`; remains open.

The matcher turns a unit counter's `i == smax(1,n)` into `i >= n` without
checking that equality exits the loop. In `wrong_edge` from
`tests/fixtures/lsr_maximum_bounds.ll`, equality instead continues the loop.
For n=1 the original executes two iterations and returns i8 1. The actual full
Python pass emits `icmp sge` on the continuing edge; it now continues until the
counter wraps to a negative number and returns i8 -64 (bit pattern 192).
The program has no overflow flags, poison assumptions or unbounded execution.
Both original and transformed modules verify with LLVM, and lli produces those
different results.

```sh
~/dev/llparse/.venv/bin/python scripts/reproduce_python_maximum_edge.py --opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

The script invokes the actual full pass and supports `--expect-fixed`. LLVM's
OptimizeMax additionally requires a computed trip count to match the select;
that is absent here. Native maximum preparation proves the equality edge exits,
its test dominates the latch and its bound is invariant. Offset bounds also
require a signed no-overflow proof. `tests/llvm_maximum_bounds.rs` verifies the
reversed-edge decline and executes all 256 n values through the native full
pipeline against the original. Bypassable/changing/wrapping bound guards have
separate native cases; they are not additional claimed Python reproductions.

## PY-023: Shifted PHIs can recover from poison while equal strict recurrences cannot

**Affected:** `llvm_analysis/recurrence.py::_shifted` and
`isel/strength_reduction.py::_replace_congruent_phis` /
`_replace_congruent_increment`. Reproduced on fixed main
`af583f584cd339bab94fe36ddfd19d3b73b85670` on 2026-10-18; remains open.

Fixture: `tests/fixtures/recurrence_poison_lag.ll`. With poison x, strict counter
`s={x,+,-x}` stays poison. Counter q starts at zero, and lagged PHI t starts at x
but reads q's previous value. On iteration one, t therefore recovers the defined
initial zero from q, although its modular algebra also describes `{x,+,-x}`.
A fixed independent counter exits after two iterations and returns that zero.
The actual congruent-PHI helper replaces t with s, changing that defined return
to poison. The fixture's add-zero backedge avoids any PHI placement violation;
LLVM verifies both original and transformed modules.

```sh
~/dev/llparse/.venv/bin/python scripts/reproduce_python_poison_lag.py --opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

The reproducer invokes actual cleanup helpers and checks strict poison over two
iterations. It supports `--expect-fixed`. This is not a full-pass selection
claim or runtime poison detector; optimizers can refine poison and conceal it.

Native analysis now keeps a lag opaque when its canonical initial expression
requires poison inputs absent from its following value's start. Nested
recurrences stay atomic: future-stride dependencies do not prove poison in a
current initial value. Known noundef arguments and freeze results permit the
otherwise safe description. Regressions in `tests/llvm_recurrence_poison_lags.rs`
cover query order, nested loops, these non-poison cases and primary-pass
execution with poison arguments. This was also an issue in native analysis,
not solely in Python; cleanup development exposed it before commit.

## PY-024: Congruent-PHI cleanup introduces canceled initial poison dependencies

**Affected:** `isel/strength_reduction.py::_replace_congruent_phis` /
`_replace_congruent_increment`. Reproduced on fixed main
`af583f584cd339bab94fe36ddfd19d3b73b85670` on 2026-10-18; remains open.

Fixture: `tests/fixtures/lsr_congruent_poison_initial.ll`. Counter a starts at
`(x-x)-1`, while b starts at literal -1. Both have stride one, so the modular
recurrence descriptions agree. With poison x, a stays poison while b remains
defined. The independent two-iteration control counter exits with b=0.
The actual Python cleanup chooses the first PHI a and replaces b with it,
changing that defined return zero to poison. Both modules LLVM-verify.
Unlike PY-023, both PHIs here are ordinary strict self recurrences: the issue
is choosing a representative with additional canceled initial dependencies.

```sh
~/dev/llparse/.venv/bin/python scripts/reproduce_python_poison_lag.py --fixture tests/fixtures/lsr_congruent_poison_initial.ll --opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

This invokes the actual cleanup helpers and evaluates strict poison over two
iterations. It supports `--expect-fixed`. This is a helper-level correctness
reproducer, not a claim that full-pass selection always reaches this case or
an LLVM runtime poison detector.

Native cleanup reuses expansion's separate initial/stride definedness proof
to choose b instead, or declines when neither source is safe and their cyclic
SSA computations differ. Exact cyclic congruence also permits identical flagged
updates without equating independently produced opaque values. Regressions in
`tests/llvm_congruent_ivs.rs` cover canceled initial dependencies, different
poison sources, weaker/identical overflow promises and execution with poison x.
The analogous flag-strength concern in cleanup is covered by native tests;
the concrete Python reproducer above establishes canceled-input introduction.

## PY-025: PHI widening expands an invoke result before its definition

**Affected:** `isel/strength_reduction.py::_rewrite_phi` / `_expand_fixup` and
`isel/lsr_expand.py::Expander`. Reproduced on fixed main
`af583f584cd339bab94fe36ddfd19d3b73b85670` on 2026-10-18; remains open.

Fixture: `tests/fixtures/lsr_invoke_phi_edge.ll`. A loop invokes an i32 identity
function and feeds its result into a single-input PHI in the normal destination.
A selected basic formula holds the same value zero-extended to i64 and truncates
it back to i32 for the PHI, so it is equivalent for every input bit pattern.
The actual rewrite helper only splits certain critical edges with multiple
incoming pairs. For this single-input PHI it expands before the predecessor's
terminator: the invoke itself. The emitted zext therefore reads the invoke
result before it exists. LLVM verifies the original and rejects the transformed
module with `Instruction does not dominate all uses!`.

```sh
~/dev/llparse/.venv/bin/python scripts/reproduce_python_invoke_phi.py --opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

This invokes the actual helpers with an equivalent selected formula; it does
not establish that the automatic full-pass solver selects that formula.
`--expect-fixed` checks a future fix. `--prepare-edge` first invokes the existing
Python split helper on the normal edge, then the same rewrite LLVM-verifies.
Thus the issue is result availability at the expansion point, independently of
the usual source/destination successor-count definition of a critical edge.

Native application rejects the unprepared point with UnavailableValue and leaves
the source slots unchanged. The native `split_phi_incoming_edge` API prepares
the precise normal edge while retaining PHI operand IDs. Rebuilding analysis
and application snapshots then emits both casts in the new edge block. The
regression in `tests/llvm_phi_edges.rs` LLVM-verifies and executes original and
transformed loops at eight i32 boundaries. Unwind/indirect splitting remains
explicitly unsupported; automatic default-pipeline edge preparation is separate
remaining work, not claimed as implemented by this fix.

## PY-026: Chain generation introduces poison from an overflowing head

**Affected:** `isel/strength_reduction.py::_generate_chain`. Reproduced on
`af583f584cd339bab94fe36ddfd19d3b73b85670` on 2026-10-18; remains open.

Fixture: `tests/fixtures/lsr_chain_poison.ll`. Two counters have equal modular
recurrences, but the chosen chain head is `mul nsw i32 %i, 2`. On the first
iteration `%i` is 2147483647, making the head poison. Its original consumer
freezes it and masks it to zero. Independent counter `%j` starts at -2 and
produces defined stores of 2 and 6. Actual chain collection retains the head;
generation rewrites these stores as head+4 and then +4, introducing poison.
Algebraic recurrence equality alone does not establish safe source reuse.

```sh
~/dev/llparse/.venv/bin/python scripts/reproduce_python_chain_poison.py --opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

The script checks the original constants and the transformed strict def-use
paths through the actual helpers. Both modules LLVM-verify; verification does
not prove semantic equivalence. This is a helper-level finding, not a claim
about automatic full-pass selection or an observed runtime poison detector.
`--expect-fixed` checks that a future fix avoids these dependencies.

Native chain expansion rejects the unsafe source with `UnprovenDefinedness`
and rolls back emitted instructions and operand edits. The regression is in
`tests/llvm_lsr_chain_expansion.rs`. A separate conservative guard also declines
unproven symbolic increments: splitting an unfrozen undef-bearing expression
into repeated uses needs more than modular algebra. Such a decline alone is
not recorded as another Python bug.

## PY-027: Expansion misses reuse of equal integer literals

**Affected:** `isel/lsr_expand.py::Expander._scan`. Reproduced on
`af583f584cd339bab94fe36ddfd19d3b73b85670` on 2026-10-19; open.
This is a missed optimization, with no wrong-code claim.

The six-instruction scan compares both operands by object identity. Integer
constants are not uniqued, so a fresh `ConstantInt(i32, 1)` misses an existing
plain `add i32 %x, 1`, even when the left operand is identical. Passing the
existing RHS object does find it. Both additions can remain live:

```llvm
%a = add i32 %x, 1
store i32 %a, ptr %out
%duplicate = add i32 %x, 1
ret i32 %duplicate
```

Run the actual expansion helper and LLVM verifier:

```sh
~/dev/llparse/.venv/bin/python scripts/reproduce_python_literal_reuse.py --opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

`--expect-fixed` checks a future reuse fix. A read-only scan probe of the actual
G_do_miller pipeline also records two such misses. Its freshly printed result
is byte-identical to the frozen reference output; no Python sources changed.
Probe: `/tmp/llparse-lsr-reference-literal-scan-01.json`. Sharing still needs
definedness/stable-choice checks; this observation does not authorize general
CSE of independent undef reads.
