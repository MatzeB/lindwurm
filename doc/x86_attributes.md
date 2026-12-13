# Function attributes at the x86 boundary

`x86/policy.py` checks definition attributes before selection. It uses an
explicit allowlist for LLVM 21 and 23. Unknown spellings and attributes
that require unsupported lowering produce a diagnostic. Declarations,
call-site attributes, return attributes and argument attributes have their
own consumers, independent of this check.

The inventory covers function entries in LLVM's `Attributes.td` and string
attributes from Clang CodeGen, the LLVM IR passes, and the shared and x86
backend readers. The groups in `_NO_EFFECT` say why the native code can
ignore each accepted spelling. For example, suffix elision is part of
sample-profile name matching before code generation. `nobuiltin` on a
definition matters to builtin recognition at calls of that definition,
just as `nonlazybind` and `returns_twice` are read at calls. Code
generation already avoids using the red zone.

The vector legalizer uses `prefer-vector-width` to override the tuning
preference for ZMM registers. With AVX-512F and VL, a preferred width
below 512 disables ZMMs unless the required width exceeds 256. Without
VL the full-width forms remain available. An explicit preference with
no required width keeps ZMM legal, as LLVM does when it cannot assume the
IR lacks 512-bit values. The preference survives MIR capture. It also
controls the use of YMM in memory intrinsic expansion. Other
narrower-vector profitability heuristics retain their existing tuning.

## Refused attributes

| Area | Attributes and the required support |
| --- | --- |
| Frame and calling convention | `alignstack`, `stackrealign`, `no-realign-stack`, `split-stack`, `probe-stack`, `stack-probe-size`, `no-stack-arg-probe`, `warn-stack-size`, `no_callee_saved_registers`, `no_caller_saved_registers`, `preallocated`, `safestack`. These describe frame, probing, ABI or stack-diagnostic contracts. |
| Floating-point environment | `denormal-fp-math`, `denormal-fp-math-f32`, `denormal_fpenv`, `noimplicitfloat`, `use-soft-float`, `reciprocal-estimates`. These affect FP assumptions, available instructions or treatment of denormals and estimates. |
| Security and unwind | `nocf_check`, `fn_ret_thunk_extern`, `speculative_load_hardening`, `safeseh`. These require the corresponding CET, thunk, hardening or Windows exception support. |
| Sanitizer-aware frames | `sanitize_address`, `sanitize_hwaddress`, `sanitize_memory`, `sanitize_thread`, `sanitize_type`. LLVM also uses these to suppress shrink wrapping, beyond the IR-level instrumentation. |
| Layout and instrumentation | `allow_direct_access_in_hot_patch_function`, `marked_for_windows_hot_patching`, `patchable-function`, `patchable-function-entry`, `patchable-function-entry-section`, `patchable-function-prefix`, `loader-replaceable`, `tail-pad-to-size`, `tail-pad-value`, `fentry-call`, `instrument-function-entry-inlined`, `instrument-function-exit-inlined`, `function-instrument`, `xray-ignore-loops`, `xray-instruction-threshold`, `xray-log-args`, `xray-skip-entry`, `xray-skip-exit`. These require patch sites, hooks or object records. The two `-inlined` attributes (`-pg`) are consumed by LLVM's code generator, which inserts the calls after inlining; without the suffix the middle end has inserted them already. |
| Selection constraints | `convergent` requires preserving call convergence through machine transforms. `indirect-tls-seg-refs` selects a different TLS addressing form. `trap-func-name` changes trap lowering. |

`nomerge` and `optnone` remain accepted for existing inputs. Preserving
source call sites and skipping all relevant machine optimizations remain
open.
