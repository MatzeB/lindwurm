# Running passes

`passes/run.py` wraps individual pass calls with optional IR printing, hooks,
and stop points. It does not own the pipeline or depend on a particular IR or
target. The caller decides which passes run and handles early termination.
`cg_test.py` describes its pipeline as named stages sharing one IR/configuration
context. LLVM compilation and standalone MIR execution select from that same
list; see [mir_tests.md](mir_tests.md) for capture and literal-output tests.

For debugging a function in a large module, `cg_test.py --function=NAME`
runs the backend only for that definition. Names are exact LLVM names without
the leading `@`; repeat the option to select multiple functions. Missing names
and declarations without definitions are errors. Parsing still reads the whole
module, and assembly output still includes module globals, so references and
attributes retain their original context. Unselected function bodies are omitted;
the output is intended for debugging and may not link on its own. Function
numbering stays the same as in a full compile. The filter also applies to pass
printing, stop points, and cost reports.

`run_pass(ctx, function, arg)` is for in-place passes. It ignores the return
value, which may be a change flag or preservation information, and uses the
mutated input for after-hooks, printing, and stopping. It returns `None`.
`run_pass_transform(ctx, function, arg)` returns the pass result and uses that
result for its after-boundary, including when it has a different type or is
`None`.

Both runners forward additional positional and keyword arguments to the pass,
for example `run_pass(ctx, x86_layout_frame, function, policy)`. Hooks, printing
and stop points still operate on the IR argument, and the original pass name is
preserved. This lets a pipeline keep target configuration separate from its IR.

## Boundaries

Each invocation proceeds in this order:

1. Print the input if requested by `print_before` or `print_before_index`.
2. Honor `stop_before` or `stop_before_index`, raising `PassPipelineStopped`
   with the input.
3. Run `hooks_before` in registration order.
4. Execute the pass.
5. Run `hooks_after` in registration order with the resulting IR.
6. Print the resulting IR if requested by `print_after` or `print_after_index`.
7. Honor `stop_after` or `stop_after_index`, raising `PassPipelineStopped`
   with the resulting IR.

Hooks receive `(context, pass_name, value)` and can query the current
`context.pass_index`. A caller can register a verifier that checks only objects
of its IR type, followed by a cost reporter. Verification thus
finishes before after-printing or stopping, and cost reporting still runs when
stopping immediately after the measured pass. Before-hooks can take snapshots
for those reports; they are skipped when the pass is stopped before execution.
Exceptions from a hook or pass propagate immediately, without running the
remaining hooks or treating the failure as a successful stop.

Hooks belong to the `PassRunContext` and apply to every pass run through it,
across functions or IR types. `CGContext` owns one such context and registers
verification and optional cost reporting once. The after-layout hook reports
final costs before emission, including a stop immediately after layout.
Each allocation's before-hook
captures its input costs; the after-hook reports them and clears the snapshot.

`PassPipelineStopped.value` is the actual object at the boundary. Callers may
print it to a separate output stream and end the current pipeline, while still
processing other functions. It is a control-flow exception, not a pass failure.

## Names and printing

`pass_name(function)` returns `function.__module__ + "." + function.__qualname__`,
falling back to `repr()` for callables without a name. The runner uses this name
for pass selection and hooks. Using `__qualname__` preserves enclosing class names
for methods and enclosing function names for nested functions. `cg_test.py` accepts these
function names in its pass options, such as
`--stop-after=x86.regalloc.x86_allocate_registers`. Dump headings use the same
names directly. Unknown names are rejected by the driver; unique leaf names
and the legacy MIR aliases resolve to these canonical qualified names.

`pass_index` counts invocations from zero across all functions sharing a
context. Both boundaries of an invocation use the same index, with headings
such as `// 0 Before x86.isel.x86_select_instructions` and
`// 0 After x86.isel.x86_select_instructions`. The counter advances when the
invocation ends, including stops and failures; a stop-before consumes an index
even though its pass body does not run.

`print_before_index` and `print_after_index` select lists of indexes;
`stop_before_index` and `stop_after_index` each select one index or `None`.
Name and index selections are combined: either match selects the boundary,
and matching both prints only once. The CLI interprets decimal digits as an
index and other arguments as names, so `--stop-after=7` targets one invocation,
while `--stop-after=x86.isel.x86_select_instructions` applies in each function.
Repeated print options may mix names and indexes.

`"*"` in `print_before` or `print_after` prints every pass at that boundary.
`cg_test.py -v` uses `print_after=["*"]`, so it includes any new pipeline passes
without maintaining a separate list of names.

Printing uses `str(value)`, so the caller installs the relevant IR printers.
The runner preserves a printer's trailing newline without adding a blank line.
Printing goes to `print_out` (stderr by default); the caller owns the stream.
