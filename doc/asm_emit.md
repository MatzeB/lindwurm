# Assembly for an object format

`asm_emit/` writes what assembly says around a target's instructions and
what depends on the object format, not on the target: sections, symbol
names, linkage and visibility, the header of a function's code, global
data, the module footer, and ELF's optional sections (`-function-sections`
and `-data-sections` names, `.stack_sizes`, `.addrsig`). Comparing llc's
output for x86-64 and AArch64 on ELF and on Mach-O shows these the same for
both targets of a format, up to a few spellings that a target supplies.
What is a target's own stays in its package: instructions and their
operands, inline assembly, instruction-specific unwind rules, debug
information, the code and module preamble (x86's `.att_syntax`).

## Exception tables

`asm_emit/lsda.py` plans call sites, actions and types for a function
with landing pads. The target labels the calls and supplies an
`LSDAFormat` giving the section and PC-relative encodings. The type
table and personality use the same indirect encoding. Its displacement
width can be smaller than the pointer in the referenced stub. The module
writer emits these stubs once, after all functions.

For an ELF function in a comdat, `comdat_sections()` puts the function,
its jump tables and its exception table in the same group. The linker
can then discard duplicate definitions together with their tables.

## Object formats

`AssemblyFormat` (asm_emit/format.py) holds the spelling of one object
format, and `ASSEMBLY_FORMATS` the two there are. A target picks one and
refuses the others in its own words (`x86_assembly_format()` rejects COFF).

Mach-O adds the ABI's leading underscore to non-private symbols, uses `L`
temporary labels, selects Mach-O sections, omits ELF's `.type`, `.size`
and GNU-stack note, and finishes with
`.subsections_via_symbols`. It has no section groups, so a comdat's copies
are weak definitions, and no destructor section. `.alt_entry` marks a symbol
inside another one's atom, such as an alias of an offset into an object, so
that the linker does not split there.

With `TargetSyntax.macho_sections`, functions and globals use
`macho_section()` for explicit Mach-O section specifications. It prints
the segment and section, the type and attributes in assembler order and,
for symbol stubs, the entry size. An explicit section takes precedence
over zero fill. Without one, ordinary mutable zero definitions use
`.zerofill` in `__DATA,__common` for external linkage or `__DATA,__bss`
for local linkage. Weak definitions still need their own labels.
An explicit TLS section names the image. Its descriptor stays in
`__DATA,__thread_vars`. Mergeable byte strings with a single trailing
NUL use `__TEXT,__cstring` when aligned below 32 bytes. Weak or linkonce
definitions stay in their coalescable section. Only definitions use
`.private_extern` in this mode.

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

## What a target supplies

A target writes a format with its own `TargetSyntax`, a record of values
(`AssemblyFormat.with_syntax()`); nothing in `asm_emit/` asks which target
it writes for. llc's output for the same programs differs between x86-64
and AArch64 in only these:

- the directives of 2-, 4- and 8-byte integers: `.short`, `.long`, `.quad`
  for x86 and on Mach-O, `.hword`, `.word`, `.xword` for AArch64 on ELF
  (`GENERIC_SYNTAX` has the first, which every assembler reads);
- the prefix of private globals on arm64 Mach-O, `l` (`l_.str`), which
  ld64 needs to relocate references between atoms, while temporary labels
  such as block labels keep `L`;
- the fill of a function's alignment padding: x86 writes `nop`s (`0x90`),
  AArch64 leaves it to the assembler.

A call through the PLT is spelled by the target with its instruction (x86
ELF `call f@PLT`, AArch64 `bl f`), so it is not here.

The comment character differs too, but nothing here writes comments. What
else differs is the target's own: instructions and operands, jump table
entries, the preamble (x86's `.att_syntax`), and Mach-O's `.build_version`,
which llc writes for both targets and our x86 emission leaves out.

## Call frame information

A function with unwind tables gets `.cfi_*` directives, which the
assembler turns into `.eh_frame` (or compact unwind on Mach-O). Their form
is the same for every target: asm_emit/cfi.py has the kinds
(`CFIKind`), a directive with its registers and offset (`CFIDirective`)
and where they go in a laid-out function (`CFIRows`). A directive takes
the target's spelling of registers when it is written
(`CFIDirective.assembly()`: `%rbp` on x86, `x29` on AArch64). Which
directives a function needs is the target's analysis (doc/x86_unwind.md).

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

Before the footer, after the globals, an ELF module with a `CG Profile`
flag gets a `.cg_profile caller, callee, count` line per edge, as llc
writes them (`call_graph_profile()` of `asm_emit/data.py`). The flag is the
profile's call graph, which clang's `CGProfile` pass builds from block
counts of direct calls and value profiles of indirect ones; the assembler
turns the lines into `.llvm.call-graph-profile`, and lld's call graph sort
places hot callers and callees together from it. Without them a profiled
build keeps its block layout but loses the function order. An endpoint is
read through pointer casts, an edge whose endpoint is null (a function
deleted after the profile was taken) is left out, and counts are unsigned.

## Global data

`asm_emit/data.py` (`emit_globals()`) writes the global variables.
Everything follows the module's data layout (`llvm_ir.data_layout`), not
the size a type would have on its own: a constant takes exactly its type's
allocation size, struct fields sit at the layout's offsets with zeros
between them, and an `x86_fp80` is ten bytes padded to sixteen. Vector
elements are packed at their bit width, so a `<9 x i1>` takes two bytes.
Getting that from one place is what makes the data agree with the code's
loads and GEP offsets. The data layout also gives an object's alignment:
AArch64 Linux puts strings at four bytes because its layout prefers `i8`
at 32 bits.

Each scalar evaluates to a relocatable value: a number, or an address plus
an offset, or a difference of two addresses (`sub` of two `ptrtoint`s, the
relative tables of C++ vtables), which the assembler and linker finish.
`getelementptr` expressions become offsets through `decompose_gep()`, casts
pass the value through, and `trunc` of an address writes a narrower
relocation, which the linker checks. `xor` of an address has no relocation
and is refused, as by LLVM.

Where data goes depends on what it holds:

- writable data in `.data`, or in `.bss` when it is all zeros;
- read-only data in `.rodata`, or in `.data.rel.ro` when it holds
  addresses that may need load-time relocation. Lindwurm uses ELF RELRO
  for those constants under the static relocation model too, including
  `.data.rel.ro.<symbol>` with `-data-sections`.
- an explicit `section` wins; a comdat member goes into its section group
  (ELF), so that the linker keeps one copy of a vtable or typeinfo that
  several objects define. On ELF, globals with conflicting flags or types
  for the same explicit section use separate assembler section identities
  (`unique,N`). Matching declarations reuse an identity. Mach-O has no
  groups and relies on `.weak_definition`.

LLVM's `TargetLoweringObjectFile::getKindForGlobal` normally uses
`.rodata` under `Static` on the premise that the linker resolves every
address. GCC's `default_reloc_rw_mask` similarly permits read-only
placement without PIC (`flag_pic ? 3 : 0`). A non-PIE executable can
still need dynamic relocations for shared-library symbols that cannot
be copy-relocated. In the reported HHVM build, C++ typeinfo pointers to
libstdc++'s `class_type_info` vtables needed `R_X86_64_64` relocations.
RELRO lets the loader patch them without `TEXTREL` and keeps the
copy-on-write pages together. LLVM makes a similar exception for AArch64
pointer-authentication constants that need dynamic relocations.
[LLVM change #150418](https://github.com/llvm/llvm-project/commit/2bf35f32330d)
and [GCC relocation policy](https://gcc.gnu.org/onlinedocs/gccint/Sections.html).

Symbols take the same directives as functions (`symbol_directives()`):
`.weak` for linkonce and weak linkage, `.hidden` and `.protected`, `.comm`
for common symbols. Names that are not plain identifiers are quoted, a
leading `\01` means "use as is", and unnamed globals (`@0`) are named
`__unnamed_N` before compilation, since code and data refer to globals by
name. `llvm.global_ctors` and `llvm.global_dtors` become `.init_array` and
`.fini_array` entries (Mach-O `__mod_init_func`), with a priority other than
the default in the section name (`.init_array.101`), in the order of their
priorities. The `llvm.metadata` section itself has no storage. Targets
using native Mach-O sections emit `.no_dead_strip` for each symbol in
`llvm.used`, in initializer order. The linker may discard a symbol kept
only by `llvm.compiler.used`.

An entry's third field, the comdat key, follows LLVM's
`emitXXStructorList()`. Clang keys the dynamic initializer of an inline
variable or a template's static member to the variable, and puts the
initializer in the variable's comdat. If the key is only declared here or is
`available_externally` (`isDeclarationForLinker()`), the entry is left out:
the object that defines the key runs it. Otherwise, on ELF, the entry goes
to a section in the group named by the key's symbol,
`.init_array,"awG",@init_array,<key>,comdat`, so that the linker drops the
entry with the copy of the group it drops; an ungrouped entry would refer to
a discarded initializer, which the linker rejects. Mach-O has no groups and
writes keyed entries like the rest. The format description holds a plain and
a grouped directive for each kind (`StructorSections`).

A thread-local variable's initializer is the image each thread's copy
starts from. ELF puts it in `.tdata`, or in `.tbss` when it is all zeros and
neither constant nor in a section of its own (LLVM's `isSuitableForBSS()`),
with the `T` flag that makes the assembler give the symbol the TLS type; a
comdat member gets its group, an explicit section the same flags, and a
common variable becomes a weak definition, since there are no common TLS
symbols. Mach-O keeps the image under `<symbol>$tlv$init`, in
`__thread_data` or as a `.tbss` zero fill, and the symbol itself names a
descriptor in `__thread_vars`: `__tlv_bootstrap`, a word for the runtime and
the image's address. Code calls the function in the descriptor.
How code reaches the variables, in each TLS model, is the target's
(doc/x86_isel.md for x86).

An alias is another name for its aliasee's address: after every definition
it is written `name = target+offset`, which the assembler resolves to the
aliasee's section and value, with the linkage and visibility directives of a
definition and `.type @function` where the aliasee is a function. C++
compilers need it for constructors and destructors: clang makes the
complete-object constructor (C1) an alias of the base-object one (C2) when
they coincide, and other objects call C1. As llc writes them, a weak alias
takes the weak-reference directive, since Mach-O has no weak definition of
a symbol set to an expression, and on Mach-O an alias of an offset into an
object is an `.alt_entry`, so that the linker does not split the object.

A `blockaddress(@f, %label)` is the private label `.LBA<n>_<f>_<label>`,
`n` being the length of the function's name, which keeps the names apart.
The emitter defines it in front of the block an indirect branch lands in,
after the block's own label. A label that no block carries any more, as
when the block merged into its predecessor, is defined at the end of the
function, as llc writes "Address of block that was removed by CodeGen";
data and code still refer to it. Differences of two labels are resolved by
the assembler (`doc/x86_isel.md`).

A thread-local alias is an alias like any other: the assembler gives it
the aliasee's TLS type, and code reaches it through the same sequences.

An ifunc is a function whose address the dynamic loader asks its resolver
for: `.type name,@gnu_indirect_function` and `name = resolver`, with the
linkage directives of a definition, as llc writes it for ELF. Calls go
through the PLT, which the loader fills with the resolved address. Mach-O
has no such symbol type (llc makes lazy-pointer stubs there); we refuse it.

A vector of addresses, as a vector `getelementptr` makes, is written lane
by lane, each lane the address of its base and indices.

Not supported: constants with pointer authentication.
