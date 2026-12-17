# Flag scheduling and rematerialization

Implemented in `scheduler/schedule.py` and `x86/flags.py`. The scheduler can
repair flag lifetimes that cannot be satisfied by reordering alone, including
the memory comparisons selected by d37d1b9.

The scheduler owns conflict detection and placement. A target hook makes an
otherwise nonrepeatable flag producer safe to repeat. For x86 memory compares,
that means extracting the load at the original memory position and turning the
comparison into a register operation. Instruction selection can keep choosing
memory forms without predicting their eventual flag lifetimes.

The design follows libfirm's `beflags.c` and the IA-32 `flags_remat()` /
`ia32_turn_back_am()` callbacks. One deliberate difference is that our hook
prepares the producer; the generic scheduler performs the final move or copy.
Returning a result explicitly accommodates opcodes whose result numbering
changes when their state result disappears.

## Interface and ownership

The optional keyword argument on `schedule_function()` is:

```python
type PrepareRematerialization = Callable[[Value], Value | None]

def schedule_function(
    function: MIFunction,
    unspillable_registers: frozenset[Register] = frozenset(),
    recompute_unspillable: RecomputeUnspillable | None = None,
    *,
    prepare_rematerialization: PrepareRematerialization | None = None,
    clone_properties: CloneProperties = clone_scalar_properties,
) -> None: ...
```

The scheduler first accepts an already repeatable producer using a conservative
version of the existing clonability check. Otherwise it invokes the hook.
The hook's contract is:

- Its argument is the particular unspillable result being requested.
- Success returns an equivalent result whose producer is safe to repeat with
  the same ordinary SSA operands. It has no state operands/results, control
  flow, implicit clobbers, or unspillable inputs. Its only unspillable output
  belongs to the requested register family.
- If normalization replaces the original producer, it redirects **all** its
  existing uses to equivalent replacement results. Ordinary results and state
  results must retain their semantics. The scheduler continues with the
  returned result, not a saved result number or an invalidated operation.
- Normalization preserves the existing schedule's data and state ordering.
  It can replace the producer with an adjacent sequence at its old position;
  it does not move instructions to the requested use site.
- Returning `None` means unsupported and leaves the IR unchanged. Validate the
  complete rewrite before mutating anything. Repeated preparation of the
  returned result requires no further normalization.

The scheduler owns consumer groups and selective use replacement. The hook
does not choose which flag consumers should use a rematerialized copy.

The optional `recompute_unspillable` hook from the flag-reuse work offers a
cheaper computation before normalization or cloning. `x86.flags.recompute_flags`
uses CMP for register/immediate SUB, TEST of an existing arithmetic result
when the flag consumers permit it, CMP of the expected and old values for
`lock cmpxchg`, which cannot be repeated, and for the other locked
instructions read for one condition a BT, CMP or TEST of a SETcc's byte that
sets its flags again. Where no SETcc reads them, the x86 preparation hook
makes such an instruction's flags repeatable by adding one right after it,
and the comparison of its byte, which all readers then read
(doc/x86_flags.md, "Flags of a locked test"). In particular, TEST of ADD's result is valid
for ZF/SF users, but cannot reproduce carry or overflow. Both hooks apply to
local clobbers and cross-block consumers, and inserted inputs are checked using
the shared dominator-tree API.

`x86_prepare_flag_rematerialization()` lives in `x86/flags.py`.
The unified pipeline in `cg_test.py` passes it to the scheduler. The
generic scheduler does not import x86 opcode definitions.

## Scheduling sequence

Run before register allocation, while operands and results still denote SSA
values and newly exposed load results can be preserved or spilled normally.

1. Build a topological schedule for every block and put its terminator last.
   Separate this step from flag checking. Do not reject remote flag uses yet.
2. Retain the current inexpensive local reordering attempts: delay the
   producer, delay a clobber, or advance a consumer when dependencies permit.
   Separate their final error check from the attempts themselves. Their
   existing repeated-order guard bounds this optimization phase.
3. Repair the remaining lifetimes with a backward scan, as described below.
   This also replaces the separate cross-block cloning mechanism.
4. Remove unused pure producers/copies created or made obsolete by repair.
   Never remove the extracted load merely because its flags are no longer used.
5. Reject remaining cross-block unspillable uses, except those that survive
   a single edge (doc/scheduling.md, "Flags across an edge"), and check every
   physical flag live range. Set `SCHEDULED` only on success. Check new inputs' availability
   when inserting copies; the surrounding pipeline runs MIR verification.

Scheduling works on a whole function, which supports producer normalization
in another block; there is no entry point for a single block.

## Backward repair

Track a required flag result and the operand uses that need it in the already
visited suffix. Consumers of the same result can share one restored definition.
Use register-unit overlap when identifying clobbers, as the current scheduler
does. The initial x86 implementation has one family, EFLAGS; rematerialization
must not introduce dependencies on another unspillable family.

- Reaching the required producer satisfies the outstanding group.
- Encountering a clobber while a group is outstanding requires its flags to be
  restored immediately after that clobber.
- Encountering a consumer of a different flag result restores the outstanding
  group after that consumer, then starts tracking the consumer's own flags.
- If a consumer also defines/clobbers flags, handle the outstanding suffix
  first and then its input requirements.
- Reaching block entry with a remote producer restores the outstanding result
  before the first ordinary instruction, using the same preparation path.
  Where the producer is in the block's only predecessor, whole-function
  repair first sets the group aside and restores it only if, once every
  block is repaired, its flags do not survive the edge.

At each restoration boundary:

1. Try moving the existing producer to the boundary within the same block.
   Check every result use, including state, ordinary values, flag uses outside
   the pending group, and edge uses. Never move after a terminator.
2. If movement fails, first ask the recomputation hook for a cheaper equivalent
   definition. Accept it only when its ordinary inputs are available. Otherwise
   obtain a repeatable producer: use it directly when
   eligible, otherwise invoke the target hook. Reject unsupported recovery
   with the producer, consumer, clobber, and reason in the diagnostic.
3. Retry movement after normalization. Extracting the load may have removed
   the only dependency preventing the original comparison from moving.
4. Otherwise clone the repeatable producer at the boundary and redirect only
   the outstanding group's uses of the requested result to its corresponding
   clone result. Keep earlier consumers and ordinary result users on the
   original producer.

All operands of an inserted definition must be available at the boundary.
For a producer originally earlier in the same block this follows from the
initial topological order. For a remote producer, check dominance explicitly.
Preparation must preserve this property for any newly exposed load result.

After satisfying a group, the scan continues into the earlier schedule rather
than restarting an unrestricted movement loop. Earlier repairs may insert a
restore before an already repaired suffix, but cannot introduce a clobber
inside its live intervals. Newly inserted restore copies have no unspillable
inputs, so they introduce no recursive flag-repair requirement.

Use operation identities and a mutation-aware predecessor cursor, not list
indices cached across rewrites. Re-read pending uses after preparation; a hook
may have replaced the original result. Other blocks' reverse scans must see
their current instruction lists, including any normalization done remotely.

## x86 unfolding

Start with explicit mappings for 8-, 16-, 32-, and 64-bit `CMP`/`TEST` memory
forms. Do not infer operand semantics from opcode spelling.

| Original | Replacement computation |
| --- | --- |
| `CMP rm` | `CMP rr`, with the load replacing the right operand |
| `CMP mr` | `CMP rr`, with the load replacing the left operand |
| `CMP mi` | `CMP ri`, with the same immediate |
| `TEST mr` | `TEST rr`, using the loaded value and original register |
| `TEST mi` | `TEST ri`, with the same immediate |

For each supported operation:

1. Capture its state input, address, register/immediate operands, access width,
   and existing result uses. Validate the opcode and all required attributes.
2. Build a standalone load followed by the register-form comparison at the
   original operation's position. Preserve the address and exact access width.
   Narrow loads can use the existing zero-extending byte/word load forms, with
   the comparison still reading only its original 8/16 bits.
3. Redirect the old state result's uses to the load's state result, and the old
   flags result's uses to the new comparison's flags result.
4. Remove the old memory comparison after all uses have been transferred.
   Return the new flags result.

The extracted load stays in its original block and state-chain position.
No memory access is moved across a call/store or repeated for another consumer.
Access width must not widen: an 8-bit comparison must not become a 64-bit load.
Preserve relocation/displacement/scale and remap base/index operands onto the
new load. Preserve any represented memory-access attributes as well; reject
forms whose semantics the rewrite cannot reproduce.

Build fresh operations and constraints with MIR/x86 mutation helpers. Reusing
the old operation and deleting its state operand would shift opcode-fixed
operand indices. A shallow copy of `AddressProperties` would also leave its
base/index positions referring to the old operand list.

The example that motivated this design becomes:

```text
# Before repair: state and value dependencies make the flag lifetime impossible.
s1, f = CMP32mi(s0, p, 0)
s2, r = CALL(s1, other)
y = CMOV(f, r, 0)

# After unfolding and moving the now-pure comparison:
s1, v = LOAD32(s0, p)
s2, r = CALL(s1, other)
f = CMP32ri(v, 0)
y = CMOV(f, r, 0)
```

Here `v` is an ordinary SSA value live across the call. Register allocation
handles it without scheduler-specific spill machinery.

## Cloning and cleanup

The clone helper copies each mutable operand constraint and result constraint
independently, including ties and subregister indices. It rebuilds the
properties' constraint list. The properties themselves come from the target's
`clone_properties()`, the hook that placement, tail duplication and the
allocator's rematerialization use as well (`CloneProperties`,
`mir/mioperation.py`). It copies what passes change in place, above all
addresses, whose operand indices `remap_operands()` rewrites: an address
shared by two operations would follow the operands of either. An operation it
returns None for is not repeated; without a target's hook that is every one
with more than scalar properties. The scheduler itself checks traits, clobbers
and state, and then asks the hook once per copy.

A clone preserves the original operation's computation. Other results of an
arithmetic producer can remain live on the original while the clone's ordinary
results are unused. Such copying is permitted only for repeatable operations.
Flag-consuming arithmetic such as `ADC`/`SBB` is not eligible for this initial
mechanism: its own flag input would introduce another lifetime to repair.

Remove only known-pure operations with no remaining result uses. Do not rerun
whole-function CSE or ordinary scheduling after repair: CSE could reunify the
separate flag definitions, and scheduling could recreate their overlap.

## Scope and validation

The first implementation repairs pure producers and unfolds `CMP`/`TEST`
loads. It does not require flag reuse, condition-code rewriting, predicate
materialization via `SETCC`, or memory-destination arithmetic. A later target
hook can add safe load/ALU/store normalization without changing the interface.

Retain the final flag checks as correctness requirements. The callback is not
permission to copy arbitrary instructions with state, implicit clobbers, or
unspillable inputs.

Regression coverage includes:

- A folded comparison before a call whose result feeds its conditional move;
  execute with a callee that modifies the compared memory, verifying the old
  loaded value is still used.
- Two folded memory comparisons feeding nested selects, which require flag
  restoration without any call.
- Consumers before and after a clobber: preserve the original definition for
  the earlier group and share one restored definition among later compatible
  consumers; multiple clobbers can require multiple copies.
- Cross-block consumers, including multiple successors and loops: keep the
  load at its original memory position and rematerialize only pure operations.
- Every supported width/form, nonsymmetric predicates for `CMP rm` versus
  `CMP mr`, large signed immediates, and preservation of address operands.
- A producer with live ordinary results that prevent moving it but permit
  copying its computation for later flag users.
- Existing movement-only repairs, flag-register aliases, and instructions
  which both consume and define flags.
- Unsupported recovery with no partial target mutation, and independent
  constraints on original and cloned operations.

Run MIR verification immediately after scheduling, then the register verifier
and execution tests through allocation/emission. Run the repository lint and
full test scripts before considering the implementation complete.
