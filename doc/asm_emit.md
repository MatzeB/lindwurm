# Assembly for an object format

`asm_emit/` writes what assembly says around a target's instructions and
what depends on the object format, not on the target: sections, symbol
names, linkage and visibility, the header of a function's code, global
data, the module footer, and ELF's optional sections (`-function-sections`
and `-data-sections` names, `.stack_sizes`, `.addrsig`). Comparing llc's
output for x86-64 and AArch64 on ELF and on Mach-O shows these the same for
both targets of a format, up to a few spellings that a target supplies.
What is a target's own stays in its package: instructions and their
operands, inline assembly, unwind tables and exception tables, debug
information, the code and module preamble (x86's `.att_syntax`).

## Object formats

`AssemblyFormat` (asm_emit/format.py) holds the spelling of one object
format, and `ASSEMBLY_FORMATS` the two there are. A target picks one and
refuses the others in its own words (`x86_assembly_format()` rejects COFF).

Mach-O adds the ABI's leading underscore to non-private symbols, uses `L`
temporary labels, selects Mach-O sections, omits ELF's `.type`, `.size`,
PLT suffixes and GNU-stack note, and finishes with
`.subsections_via_symbols`. It has no section groups, so a comdat's copies
are weak definitions, and no destructor section. `.alt_entry` marks a symbol
inside another one's atom, such as an alias of an offset into an object, so
that the linker does not split there.

Names come from `global_symbol_names()`. Only private linkage takes the
temporary label prefix, which keeps the symbol out of the object's symbol
table; internal linkage keeps its name, made local by the absence of
`.globl`, so that a debugger or a backtrace can still name it. A name that
is not a plain identifier is quoted, and a leading `\01` asks for the rest
as it is, without the format's decoration.

`symbol_directives()` writes how a definition is visible: `.globl`, `.weak`
for linkonce and weak linkage (Mach-O `.weak_definition`), `.hidden` and
`.protected` (Mach-O `.private_extern`, no protected). `begin_function()`
writes the start of a function's code from them: section, linkage,
`.p2align` of `function_alignment()`, padded with the target's fill byte
where it has one, the type and the label.

## Module footer

`emit_module_footer()` ends a module. On ELF it declares a non-executable
stack with `.note.GNU-stack`: without that marker, linking can produce a
shared library that requests an executable stack and cannot be loaded with
`dlopen`. Repeated footers are safe when standalone functions are
concatenated, since each function and global selects its own section.

The ELF footer also names the code generator, `.ident "lindwurm 0.1.0"`
(`IDENT` of `passes/version.py`), after the front end's `llvm.ident`
strings. The assembler puts it into `.comment`, which the linker
concatenates, so `readelf -p .comment` shows it for every binary with at
least one object of ours. Benchmark caches key executables by their bytes,
so the string is a fixed name and a version changed by hand, never the Git
revision. Mach-O has no `.comment`; LLVM's assembler accepts `.ident` there
and drops it, so Mach-O output goes without.
