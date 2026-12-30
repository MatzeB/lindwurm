# LLVM text compatibility

The reader targets current textual IR. General upgrades of obsolete
intrinsics, typed pointers, constant expressions, linkage and calling
conventions are out of scope. The explicit x86 bit deposit and extract
upgrade in llvm_ir/intrinsics.py is local to those names and signatures.
For oversized hexadecimal half literals follow newer LLVM releases.

The printer normalizes numbering and writes inferred declarations.
The reader consumes ThinLTO summary records and validates use-list
permutations but retains neither. No pass may depend on use-list order.
Preserving it would require explicit support throughout mutation and
printing. Options on module assembly are covered by
test/llvm_parse/parser.globals.t.

The generated intrinsic table supplies names, overload markers and
function attributes. For implicit declarations the reader infers an
overload from the call sites. For `llvm.fabs` and `llvm.bswap` it checks
the unary signature and derives the overload suffix from the return type.
Other overloads can disagree with the assembler.
The table lacks the type descriptors needed for full validation.

Use scripts/parser_fidelity.py to compare both modules through LLVM's
own assembler and printer. scripts/parser_fidelity_expected.txt records
expected exceptions and the script checks for newly matching cases too.
scripts/parser_inventory.py checks our own read-print-read cycle without
LLVM. scripts/backend_inventory.py measures selection separately.

Bitcode input is excluded independently of which benchmark drivers
compile. Keep constant expressions as written at parse time. Folding
them or reproducing every LLVM verifier check in the reader was set
aside because neither was needed for code generation.
