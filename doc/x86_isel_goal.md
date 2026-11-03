# Goal: port x86 instruction selection (`x86_select_instructions`)

Python stage: `x86.isel.x86_select_instructions` (`x86/isel/__init__.py`, 7984 lines, plus the
`_isel_*.py` families, `memops.py`, `divrem.py`, the generic framework in `isel/isel.py`). It
follows `isel.legalize.legalize_scalar_operations` (the last ported stage) and turns legalized
generic MIR into x86 machine MIR. Later stages (`x86_combine`, scheduling, register allocation)
are not part of this goal.

**Goal, one sentence:** port `x86_select_instructions` piece by piece, in the order below, until
the Rust output of `--stop-after=x86.isel.x86_select_instructions` equals Python's on the
corpus, committing each finished work item.

## How selection works in Python (what the framework item must reproduce)

It does not rewrite in place. `isel_begin_function` makes a new `MIFunction`; selection is demand
driven from the terminators: a worklist of `WorklistSSAValue` (an operand waiting for the new
value of a source value) and `WorklistStateValue` (an operand waiting for the new state of a
source instruction). `_isel_value` / `_isel_state` select one source value / instruction and return
the new value, a `Forward` (to another source value) or nothing; `value_map` / `state_map` record
results; blocks and block arguments are created lazily (`isel_block`, `_add_block_arguments`);
`low_priority_worklist` orders late work; `_setup_function_arguments` builds the entry from the ABI
plan. Instructions are made with the builder (`src/x86/builder.rs`).

## Work items (each one commit, in this order; skip nothing silently)

1. **Framework**: `X86ISel` context, value/state maps, the two worklists, lazy blocks and
   block arguments, edges, entry setup from the ABI plan (scalar register arguments only, as the
   ported ABI does), the exit/`ret` path; `selected stage` registered in `driver.rs`
   (`STAGES`, `--stop-after`). Check: functions that return a constant or an argument.
2. **Constants and moves**: `iconst`, `undef`/`poison`/`arbitrary`, copies, `MOV*ri`, `XOR`-zero,
   symbolic addresses (`g.global`), `LEA`.
3. **Scalar integer arithmetic**: add, sub, and, or, xor, neg, not, mul, shifts, rotates,
   `zext`/`sext`/`trunc`, with immediates and the 8/16/32/64-bit forms; arithmetic immediates
   (`_match_arithmetic_immediate`).
4. **Loads, stores, addressing**: address matching (`_match_load_address_operand`, base/index/
   scale/displacement/segment, stack slots), folded loads (`_match_binary_load`), stores,
   `memops.py`.
5. **Compares, flags, branches, selects, switches**: `icmp`, `br`, `SETcc`, `CMOV`, jump tables
   (`_isel_switch`, `branch_conditions`), carry (`_isel_carry`), min/max, abs.
6. **Division, remainder, multiply-high, bit tricks**: `divrem.py`, `ctpop`/`ctlz`/`cttz`,
   `bswap`, funnel shifts, `bitreverse`.
7. **Calls and returns**: direct, indirect, tail calls, invoke/landing pads, varargs
   (`_isel_eh`), the callee-saved copies at returns, `isel_add_callee_save_return_operands`.
8. **Scalar floating point**: moves, arithmetic, conversions, compares, `fp_select`, rounding
   (`_isel_rounding`), the x86 prep ops (`float_neg`, ...).
9. **Vectors**: `_isel_vectors`, `vector.py`, `vector_shifts`, shuffles (`ymm_shuffle`), gathers
   (`_isel_gather`), masked memory, VEX/EVEX choice (`vex.select_vex`).
10. **The long tail**: atomics, fences, TLS (`_isel_tls`), dynamic stack, inline asm, fp80,
    intrinsics, byval/sret copies, `remove_unused_block_arguments`, constant pool pruning,
    frame pointer decision. Each family is its own item.

Do not reorder to chase a feature across items: an input that needs an unported family is skipped
in the check with its reason noted, not half-implemented.

## Check for every item

- Differential: `scripts/llvm2mir_compare.py WORKDIR --stop-after=x86.isel.x86_select_instructions
  [--from-stage=...]` (workdir in the scratchpad) compares Rust and Python on the `.ll` and `.mi`
  corpora; the item's inputs (the files that only use the item's families) must match, and the
  number of matching files must not drop afterwards. Record counts in `doc/llvm2mir_port_plan.md`
  (status table) as for the generic passes.
- `cargo test --no-fail-fast` stays green; new rules get unit tests; builder or table gaps found on
  the way are fixed in `src/x86/` with a test, not worked around.
- Commit after each finished item, message `Selection: ...`, ending with the Co-Authored-By line.

## Standing rules

Output must match Python's, including value numbering, operand order and constraints (the text
is the comparison). Where Python looks wrong, port it and note it in `doc/python_bugs.md`.
Remaining Python-repo dependency: the generator still imports `adjust()` for the instruction
table (doc/x86_shared_python_module.md).

## Progress

Measure: `scripts/llvm2mir_compare.py WORKDIR --stop-after=x86.isel.x86_select_instructions
--per-function` (about 40 s; Rust with `LLPARSE_KEEP_GOING=1` reports each function a stage cannot
handle as `unsupported @name: message` and leaves it out, so the rest are compared function by
function; the unsupported messages by count are the work list). Per-function results go to
`WORKDIR/functions-x86_select_instructions.txt`.

| Item | Done | Functions exact (of ~7270) |
| --- | --- | --- |
| 1 Framework (`src/x86/select/`) | yes | 18 |
| 2/4 start: address matcher (`address.rs`), frame slots, allocas, globals/GOT, scalar loads and stores, discarded intrinsics (`memory.rs`) | partly | 156 |
| 3 start: add, sub, neg, LEA, load folding (`fold.rs`, `arithmetic.rs`), read-modify-write (`rmw.rs`) | partly | 193 |
| 5 start: icmp flags and conditions, two-way branches, setcc, returned condition bytes (`compare.rs`, `control.rs`) | partly | 420 |
| 3: zext, sext, trunc and extension facts (`extension.rs`); and, or, xor (`bitwise.rs`); shifts (`shifts.rs`) | partly | 757 |

### Where the port stands (2026-11-02)

Done in `src/x86/select/` (each file names the Python it ports): `mod.rs` (the framework of
`isel/isel.py`: worklists, lazy blocks and block arguments, state references, edges),
`address.rs` (`_isel_address.py`), `memory.rs` (address operands, frame slots named in the printer's
order, allocas, globals and the GOT, scalar loads and stores), `fold.rs` (load folding,
`isel/mir_state.py`), `arithmetic.rs` (add, sub, neg, LEA, narrow memory forms), `rmw.rs`
(read-modify-write), `constants.rs`, `control.rs` (return, unconditional jump), `rules.rs`.

Rules for the unported paths: a rule that Python would send down a path not ported yet
(carry arithmetic, BMI2 `bzhi`, vectors, fp80, atomics, lifetime markers, a comparison's flags)
returns an error naming it, so the output is Python's wherever it is produced at all.

Next, in the order of the unsupported counts (`LLPARSE_KEEP_GOING`, see Progress): the
comparison and flags machinery (`_isel_condition`, `_select_icmp_flags`, `_isel_icmp_flags`,
`_isel_br` with two edges, `setcc` for returned conditions, selects: Python lines ~2610-3450 and
the `_value_icmp`/`_isel_select` rules; needs the loop info `_source_loops`), then the bitwise rules
(`_isel_bitwise`, `_isel_byte_logic`, the BMI patterns), shifts and casts (`_isel_shl`,
`_isel_zext`, `_isel_sext`, `_isel_trunc`), multiplication and division, vector stores and loads
(2104 functions wait on them), calls (the largest family after that).

Update (757 exact, 0 differing): the unported paths named in the error messages are the work list;
at this point the largest are vector and fp80 stores (2121 functions), calls (about 1100 across the
state and value rules), functions whose calling convention is not planned yet (409: aggregates,
stack arguments, variadics), division and remainder (about 900: `_value_divrem`, `_state_divrem`,
`_divide_by_constant`, `x86/isel/divrem.py`), `extract_element` and the other vector rules, builtin
calls (intrinsics), and `mul`.

Update (1583 exact, 0 differing): division and remainder, including by constants (`divrem.rs`,
`isel/magic_division.rs`, `isel/mir_bounds.rs`), are in. Still open among the scalar rules: `mul`
(87), `select` (169), `bswap`, the BMI idioms (66+), and the fast 32-bit divide of a 64-bit value
(`I_DIV64r_FAST32`, an opcode outside the generated table).

Update (2310 exact, 0 differing): `mul`, integer `select`, calls with register arguments (direct, through a register, through memory, through the GOT; `calls.rs`) and tail jumps (`control.rs`
`match_tail_call`) are in. Open, by count: vector and fp80 stores (2193), functions and calls whose
calling convention the Rust ABI planning does not cover (409 + 114: aggregates, stack arguments,
variadics, sret), intrinsics (`g.builtin_call`, 319), `extract_element` and the other vector rules
(295), `extract_integer` and wide integers (269), `bitcast` (126).

Update (3823 exact, 0 differing): vectors are started (`vectors.rs`: YMM forms, constants through the
constant pool, plain loads and stores, packed arithmetic and logic with load folding, blends and
and-not of masks, compare masks, integer extensions and truncations, constant division,
`bitcast`/`freeze`), scalar floating point (`floating.rs`: arithmetic, `freeze`, bitcasts, address
space casts) and the single-instruction intrinsics (`intrinsics.rs`: `ctlz`, `cttz`, `ctpop`,
`bswap`, `sqrt`, rounding). Open, by count: functions and calls with a calling convention beyond
registers of scalars (409 + 190 + 65 variadic; `x86/calling_convention.py` in full, stack
arguments, `byval`, `sret`, aggregate parts through `aggregate_parts`, which also feeds
`extract_integer` (269)), `extract_element` (320), `shuffle_vector` (280), `insert_element` (94),
vector zero tests (81), `movmsk` intrinsics, BMI idioms (77 + 61), vector `mul` and `ashr`,
`fcmp` and the floating-point flags, carry arithmetic, funnel shifts, divisibility tests.

Update (6663 exact of 7224, 0 differing): since the last update the following are in:
vector shuffles (128 and 256 bit), insert/extract, compare masks, extensions, truncations, packed
shifts and multiplies, constant division, bit counts, reductions, conversions, fneg, splat loads,
zero tests, fused multiply-add; scalar floating-point (arithmetic, compares with parity
conditions, conversions); the BMI and BMI2 idioms and bit scan indices; funnel shifts and
rotates; carry chains and adc/sbb on comparison flags; divisibility, subset and promoted compares;
the full register calling convention (wide integers, structs, vectors, variadic calls) with
`aggregate_parts` for arguments, results, returns and phis; loop information of the source
(`loops.rs`). Open (561): x87 values and fp80 (about 70), stack arguments (39) and variadic
function bodies (`va_start`), byte inserts in pairs (29), traps in functions with unwind tables
(28: `TRAP_KEEP` is outside the generated table), `gather` (25), inserts/truncations/reductions of
256-bit vectors, saturating truncations, dynamic allocas, inline assembly (22), `umul_high` and
wide multiplication (20), `indirect_br`, `invoke`, TLS operations, atomics.

Update (6953 exact of 7269, 0 differing; 316 unsupported, 3 files the LLVM parser rejects): also
in: stack arguments (in and out), variadic calls, wide multiplication (`mul`/`mulx`), gathers,
256-bit shuffles/inserts/truncations/reductions, saturating truncations, byte inserts in pairs,
bit reversal, `pdep`/`pext`, `with.overflow` intrinsics, odd-width stores, vector funnel shifts and
rounding, floating-point selects, loop-dependent choices (`loops.rs`, `bextr`, byte logic as flags).

What is left (counts of functions) and why:
- Opcodes outside the generated table (Python defines them in `x86/trap.py`, `fp80*.py`,
  `lifetime.py`, `division.py`): `TRAP_KEEP` (28, traps in functions with unwind tables), the x87
  pseudo instructions (about 70: fp80 values, arguments, results, stores), `LIFETIME_START/END`
  (15), `DIV64r_FAST32` (2). The generator needs a way to take these from Python (an extras list
  with their operand specs) before they can be selected or parsed.
- Dynamic allocas (19, `_isel_dynamic_stack.py`), inline assembly (22, `_isel_inline_asm.py`),
  thread-local operations (about 25, `_isel_tls.py` and the segment folding of the address
  matcher), exceptions (`invoke`, `landingpad`, 7), `indirect_br`/`jump_table` (13), atomics
  (about 8), `byval`/`sret`/results in memory (about 40: `return_pointer` conventions), vectors on
  the stack, a few single intrinsics (`frameaddress`, `stackrestore`, `masked.store`,
  `set.rounding`, `get.rounding`, `prefetch`).

Update (7026 exact of 7269, 0 differing; 243 unsupported): the generator now also emits the
opcodes Python defines itself (`extra_instructions()` in `scripts/generate_x86_tables.py`:
`TRAP_KEEP`, `LIFETIME_START/END`, `DIV64r_FAST32`), so traps in functions with unwind tables,
lifetime markers (`lifetime.rs`), the fast 32-bit divide, thread-local operations (`tls.rs`),
atomics (`atomics.rs`), indirect branches, `loop_infinite` and `fence` are in. Open: the x87
pseudo instructions and fp80 values (58 opcodes in `x86/fp80.py`, expression fusion, ABI
bridges, about 90 functions), dynamic allocas (20), inline assembly (22), `invoke` and landing
pads with the exception table (16), `byval`/`sret` and results in memory (about 45), masked
memory intrinsics, `jump_table`, rounding-mode intrinsics.

Update (7158 exact of 7269, 0 differing; 111 unsupported): byval/sret and results in memory
(`memory_arguments.rs`), masked memory, `frameaddress`, `prefetch`, rounding-mode intrinsics
(`rounding.rs`), jump tables (`jump_table.rs`), bit tests, blockaddress constants, tail calls
with several result registers and sret forwarding, identified struct types in conventions
(`with_identified_types`), vector arguments on the stack and dynamic allocas with
`stacksave`/`stackrestore` and call areas (`dynamic_stack.rs`) are in. Open: x87/fp80 (about 66
functions: the 58 pseudo instructions of `x86/fp80.py`, expression fusion, ABI bridges),
`invoke`/landing pads with the exception table (17, `_isel_eh.py`), inline assembly (25,
`_isel_inline_asm.py`), variadic function bodies (3).

Update (7269 exact of 7269, 0 differing, 0 unsupported; all 512 readable corpus files equal as
whole files): the selection port is finished. Since the last update came invoke and landing pads
with the exception table (`exceptions.rs`, `MIFunction::type_infos`), inline assembly as
`INLINEASM` (`inline_asm.rs`, `x86/inline_asm.rs`), variadic functions and `va_arg`
(`varargs.rs`), and the x87 pseudo instructions with their ABI (`fp80.rs`: arithmetic,
comparisons, conversions, fused `X87_EXPR` expressions, loads and stores, results on the x87
stack through the native call variants `X87_CALL__...` and the `X87_TO/FROM_ABI` bridges). The
tables gained the x87 pseudos, expression and call variants (`x87_instructions()` in the
generator reads Python's `x86/fp80*.py`). `x86.isel.x86_select_instructions` is now part of the
driver's default pipeline (`UNPORTED` is empty).

Not covered by this port, as in Python's output: nothing after selection (combine, scheduling,
register allocation), and the three LLVM files the Rust LLVM parser cannot read yet
(`test/llvm_parse/{debug_records,function_headers,globals}.ll`), plus 12 files Python itself
fails on.
