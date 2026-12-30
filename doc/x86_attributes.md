# Function attributes at the x86 boundary

`x86/policy.py` checks definition attributes before selection. It uses an
explicit allowlist for LLVM 21 and 23. Unknown spellings and attributes
that require unsupported lowering produce a diagnostic. Parameter
attributes are checked separately on definitions, call sites and the
declarations they call, before generic lowering. A generic MIR capture
checks the same boundaries from its declaration and call properties.

The inventory covers function entries in LLVM's `Attributes.td` and string
attributes from Clang CodeGen, the LLVM IR passes, and the shared and x86
backend readers. The groups in `_NO_EFFECT` and in the facts of every
target it adds (`llvm_ir/fact_attributes.py`) say why the native code can
ignore each accepted spelling. For example, suffix elision is part of
sample-profile name matching before code generation. `nobuiltin` on a
definition matters to builtin recognition at calls of that definition,
just as `nonlazybind` and `returns_twice` are read at calls. Code
generation already avoids using the red zone.

The vector legalizer uses `prefer-vector-width` to override the tuning
preference for ZMM registers. With AVX-512F and VL, a preferred width
below 512 disables ZMMs unless the required width exceeds 256. Without
VL the full-width forms remain available. Without `min-legal-vector-width`
the required width is 512, whatever the function prefers: like LLVM, we
cannot assume that such IR lacks 512-bit values. Clang writes the attribute
on every function. The preference survives MIR capture. It also
controls the use of YMM in memory intrinsic expansion. Other
narrower-vector profitability heuristics retain their existing tuning.

`"probe-stack"="inline-asm"` enables inline stack probes.
`"stack-probe-size"` sets the step in bytes (4096 by default, a positive
multiple of 16 that fits a signed immediate). `no-stack-arg-probe` disables
probing. Named probe helpers still require their own calling convention
and are refused. See [stack probes](x86_isel.md#stack-probes).

## Hardening the backend does not generate

Some mitigations are requested by a target feature or a module flag instead
of an attribute. `check_hardening()` refuses a function under one that has no
implementation here, as ignoring it would give code that passes for hardened:

- target features `retpoline`, `retpoline-indirect-calls`,
  `retpoline-indirect-branches` and `retpoline-external-thunk`
  (`-mretpoline`), `lvi-cfi` and `lvi-load-hardening`, `seses`,
  `harden-sls-ijmp` and `harden-sls-ret` (`-mharden-sls=`), and
  `tagged-globals` (HWASan);
- module flag `kcfi` (`-fsanitize=kcfi`).

The module flags of `-fcf-protection`, `cf-protection-branch` and
`cf-protection-return`, are ignored instead. The code has no ENDBR64, but the
object has no `.note.gnu.property` that claims IBT or SHSTK either, so the
linker leaves the marking off the program and the CPU does not enforce them.
That is safe, and many distributions pass the option by default. Emitting the
note without the ENDBR64 would not be.

A feature that is turned off (`-retpoline`) or a flag of value 0 asks for
nothing. `llpc_backend.py` reports the refusal in one line and exits with
status 1.

## Refused attributes

| Area | Attributes and the required support |
| --- | --- |
| Frame and calling convention | `alignstack`, `stackrealign`, `no-realign-stack`, `split-stack`, named `probe-stack` helpers, `no_callee_saved_registers`, `no_caller_saved_registers`, `preallocated`, `safestack`. These describe frame, probing, ABI or stack-diagnostic contracts. |
| Floating-point environment | `denormal-fp-math`, `denormal-fp-math-f32`, `denormal_fpenv`, `noimplicitfloat`, `use-soft-float`, `reciprocal-estimates`. These affect FP assumptions, available instructions or treatment of denormals and estimates. |
| Security and unwind | `nocf_check`, `fn_ret_thunk_extern`, `speculative_load_hardening`, `safeseh`. These require the corresponding CET, thunk, hardening or Windows exception support. |
| Sanitizer-aware frames | `sanitize_address`, `sanitize_hwaddress`, `sanitize_memory`, `sanitize_thread`, `sanitize_type`. LLVM also uses these to suppress shrink wrapping, beyond the IR-level instrumentation. |
| Layout and instrumentation | `allow_direct_access_in_hot_patch_function`, `marked_for_windows_hot_patching`, `patchable-function`, `patchable-function-entry`, `patchable-function-entry-section`, `patchable-function-prefix`, `loader-replaceable`, `tail-pad-to-size`, `tail-pad-value`, `fentry-call`, `instrument-function-entry-inlined`, `instrument-function-exit-inlined`, `function-instrument`, `xray-ignore-loops`, `xray-instruction-threshold`, `xray-log-args`, `xray-skip-entry`, `xray-skip-exit`. These require patch sites, hooks or object records. The two `-inlined` attributes (`-pg`) are consumed by LLVM's code generator, which inserts the calls after inlining; without the suffix the middle end has inserted them already. |
| Call diagnostics | `dontcall-error`, `dontcall-warn`. LLVM diagnoses the surviving call during instruction selection. |
| Selection constraints | `convergent` requires preserving call convergence through machine transforms. `indirect-tls-seg-refs` selects a different TLS addressing form. `trap-func-name` changes trap lowering. |

`nomerge` and `optnone` remain accepted for existing inputs. Preserving
source call sites and skipping all relevant machine optimizations remain
open.

## Parameter and return attributes

LLVM 21 and 23 use the same parameter and return attribute vocabulary.
The groups below distinguish physical x86-64 SysV ABI behavior from
properties of the value and its uses.

| ABI behavior | Attributes |
| --- | --- |
| Memory arguments or indirect results | `byval` copies an argument to its stack area. `sret` passes the result address as a pointer, which the callee returns in RAX. `byref` describes the memory already referenced by the pointer and uses the ordinary pointer location on x86-64 SysV. |
| Special registers and call frames | `nest` passes a static-chain pointer in R10 and does not consume an ordinary argument register. `swiftself`, `swiftasync` and `swifterror` require R13, R14 and R12 respectively, with additional Swift ABI rules. `inalloca` and `preallocated` require caller-provided argument storage. These five attributes are refused. |
| Width and alignment | `signext`, `zeroext` and `noext` describe high bits at the ABI boundary. `align` is also used for byval slot alignment. The parameter `alignstack` spelling supplies argument stack-alignment information to LLVM's lowering. This backend does not model a separate parameter stack-alignment override. |
| Unchanged register assignment | `inreg` is absent from LLVM's `CC_X86_64_C` and `RetCC_X86_64_C`. Lindwurm accepts it for x86-64 SysV C and ordinary `fastcc` on integer, pointer, supported floating-point and fixed vector values. This includes `sret` pointers and return values. Other conventions and types are refused. The 32-bit x86 conventions do use it. `returned` relates the result to an argument without changing their x86-64 locations. |
| Value and memory facts | `allocalign`, `allocptr`, `captures`, `dead_on_return`, `dead_on_unwind`, `dereferenceable`, `dereferenceable_or_null`, `initializes`, `noalias`, `nofpclass`, `nofree`, `nonnull`, `noundef`, `range`, `readnone`, `readonly`, `writable`, `writeonly`. These do not assign a different register or stack slot. |
| Intrinsic constraints | `elementtype` supplies a pointee type to an intrinsic. `immarg` requires a literal operand. Neither changes the ordinary calling convention. |

The full ABI classifier handles `nest` at entry and at ordinary, indirect,
and tail calls. A call takes the attribute from its own arguments or its
direct callee declaration. R10 is a fixed input at the call, so allocation
must preserve the static chain through the transfer. The indirect tail
target register class already excludes R10. Inline stack probes use R11
as scratch only when it is free.

Preemptible ELF calls and tail jumps carrying a static chain use an
eager GOT entry. LLVM 23 emits a PLT transfer here. The lazy resolver
can overwrite R10 on the first call, so Lindwurm deliberately uses the
GOT to preserve the static chain. Local callees still use direct transfers.

## Pass placement at the external backend boundary

A pass's directory does not determine when its attributes take effect.
The normal Clang IR optimization pipelines, including `-O0`, run
`EntryExitInstrumenterPass(PostInlining=false)` from
`PassBuilderPipelines.cpp`. This consumes `instrument-function-entry`
and `instrument-function-exit` before LLVM sends the optimized module
to the external backend. `TargetPassConfig` runs the separate
`post-inline-ee-instrument` during code generation, so the two
`*-inlined` spellings are refused until Lindwurm can insert the calls.

LLVM's inliner propagates diagnostic locations for `dontcall-error`
and `dontcall-warn`. The diagnostic itself comes later, from
`diagnoseDontCall` in SelectionDAG, FastISel or GlobalISel. These
spellings are refused on definitions. Diagnosing calls to declarations
with these attributes still needs a call-site check.

Sample-profile suffix elision is consumed by sample-profile name
matching. `use-sample-profile` and `profile-sample-accurate` are used
by the profile loader, and `profile-checksum-mismatch` is set by the
sample profile matcher. `no-inline-line-tables` affects the inliner's
debug-location handling, and `instrument` is used by the IR
`InstrumentorPass` in the optimization pipeline. `gc-leaf-function`
is read by statepoint rewriting, and `cfi-canonical-jump-table` by
type-test lowering. None requires an x86 instruction here.

LLVM also reads `nooutline` in MachineOutliner. Lindwurm has no
outliner, so it already meets that constraint. `noredzone` is read by
X86FrameLowering, and Lindwurm already avoids the red zone. The
sanitizer flags that LLVM's machine shrink wrapping checks are listed
under refusals above.
