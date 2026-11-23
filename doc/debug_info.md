# DWARF debug information

A debugger, profiler or symbolizer reads what the compiler wrote about the
program next to its code: which source function a range of code belongs to,
the types of its parameters and globals, which source line each instruction
came from and where each variable lives. On ELF this is DWARF, in the
`.debug_*` sections. This document describes what the backend carries of
LLVM's debug metadata, the target-neutral package that writes DWARF, the
first milestone (compile unit, types, subprograms, globals) and the
milestones after it, and how the output is tested.

## What LLVM IR carries

Clang's `-g` describes the program in metadata nodes:

- **`!llvm.dbg.cu`** lists the `DICompileUnit`s: producer, language, the
  `DIFile` of the main source, and lists of `enums`, `retainedTypes`,
  `globals` (`DIGlobalVariableExpression`s) and `imports`.
- **Module flags** `"Dwarf Version"` (llc's default is 4 when it is
  missing) and `"Debug Info Version"` (3).
- **Types**: `DIBasicType` (name, size, encoding), `DIDerivedType` (pointer,
  reference, typedef, const, volatile, restrict, member, inheritance, the
  declaration of a static member), `DICompositeType` (structure, class,
  union, enumeration, array; elements, `identifier` for C++ ODR types,
  `DIFlagFwdDecl` for a declaration), `DISubroutineType` (return type
  first, `null` for void and for `...`), `DISubrange`, `DIEnumerator`.
- **Scopes**: `DIFile`, `DINamespace`, composite types, `DISubprogram`.
- **`DISubprogram`**, attached to its function as `!dbg`: name,
  `linkageName`, scope, file, line, `scopeLine`, type, flags
  (`DIFlagPrototyped`, `DIFlagArtificial`, ...), `spFlags`
  (`DISPFlagDefinition`, `DISPFlagLocalToUnit`, `DISPFlagOptimized`), the
  `declaration` inside its class for a member function, and
  `retainedNodes` (variables that must be described even when optimized
  out).
- **Variables**: `DILocalVariable` (with `arg: N` for a parameter),
  `DIGlobalVariable`, attached to its global as `!dbg` through a
  `DIGlobalVariableExpression`.
- **Locations**: `!dbg !DILocation(line, column, scope, inlinedAt)` on
  instructions. `inlinedAt` chains describe inlining.
- **Variable values**: debug records `#dbg_value`, `#dbg_declare`,
  `#dbg_assign`, `#dbg_label` before an instruction, or the older
  `llvm.dbg.*` intrinsic calls with `metadata` arguments.

## What the backend carries today

- **Parsing and printing.** `llvm_ir/metadata.py` keeps metadata as the
  generic tree the text spells: an `MDSpecializedNode` is its kind
  (`"DISubprogram"`) and a list of labeled fields, whose values are
  `MDFieldString`, `MDInteger`, `MDKeyword` (`DW_TAG_pointer_type`,
  `DIFlagPrototyped | DIFlagArtificial`), `ValueAsMetadata` or nodes.
  Nothing interprets debug info. Globals, functions and instructions keep
  their attachments as `(kind, node)` pairs; `DbgRecord` is an instruction
  of its own whose operands are `MetadataAsValue`s.
- **Transfer.** `llvm2mir` turns metadata that passes interpret into
  properties (`!prof`, `!range`, `!tbaa`, ...) and ignores the rest,
  `!dbg` included. A debug record becomes `g.dbg_record [kind=...]` with
  one `g.metadata_as_value` operand per argument; the payloads are not
  kept, but a `ValueAsMetadata` argument becomes a use of its value.
  `llvm.dbg.*` calls take no state (`_no_code_intrinsic()`), and their
  metadata arguments are also uses. Dead-code removal drops both before
  selection.
- **Stripping.** The driver strips a transferred definition to its
  declaration (`strip_definition()`), which clears its metadata
  attachments: the function's `DISubprogram` is lost.
- **MIR text.** The `data` block holds the module flags and their nodes,
  and globals without attachments (`DataPrinter`). No other metadata
  reaches a `.mi` file.
- **Emission.** `x86_emit_function()` writes no `.file`/`.loc`, no
  function begin label unless there is an exception table, and the
  `.Lfunc_endN` label. The module writer (`_emit_module()` in `cg_test.py`)
  writes globals and declarations; no `.debug_*` section is written.

**Debug info changes code today.** Because a record's value arguments are
uses, a rule that needs a single use sees two: `opt -passes=debugify` on
`test/x86/conditions/indirectbr_multi.ll` keeps the dispatch's target read
in every handler, where without debug info it folds into
`jmpq *(%r8,%rax,8)`. LLVM keeps records out of the instruction list
(RemoveDIs) and machine passes count only non-debug uses for the same
reason. Milestone 1 stops transferring records and `llvm.dbg.*` calls as
operations; milestone 3 brings them back as debug operations whose
operands are not uses.

## Design

### Where the information lives

- **Module.** The `MIModule`'s data (the LLVM module) keeps
  `!llvm.dbg.cu`, its nodes and the `!dbg` attachments of globals. The
  data block prints `!llvm.dbg.cu`, every node it and the functions'
  subprograms reach, and the `!dbg` attachments of the globals it prints,
  so a `.mi` file holds what emission needs.
- **Function.** `llvm2mir` records the function's debug facts on
  `MIFunction.debug` (`FunctionDebug`): the `DISubprogram` and the local
  variables the function's records name, in first-use order, which
  `strip_definition()` would otherwise drop with the body. MIR prints it as
  a function entry, `debug !12 variables [!20, !21]`, its nodes in the
  data block. Milestones 2 and 3 add locations to operations, not here.
- **Emission records.** `x86_emit_function()` returns, for a function with
  a subprogram, a `DebugFunction`: its symbol, begin and end labels and
  text section. It writes `.file` for the subprogram's file when first
  needed and one `.loc file scopeLine 0` at the entry, as llc does before
  the first instruction. The module writer collects these and, after the
  globals, asks the `debuginfo` package for the debug sections.

### The `debuginfo` package (target-neutral)

| Module | Holds |
|---|---|
| `debuginfo/dwarf.py` | DWARF constants: tags, attributes, forms, languages, encodings, operations, by number and name, parsed from the `DW_*` spellings metadata uses |
| `debuginfo/metadata.py` | Typed views of the DI nodes (`DICompileUnit`, `DIFile`, `DISubprogram`, types, variables, scopes) over `MDSpecializedNode`, read once per node and cached by identity; flag words decoded |
| `debuginfo/die.py` | The DIE tree: a `Die` has a tag, ordered `(attribute, value)` pairs and children. Values are typed: integer constant, string, flag, reference to a `Die`, address of a symbol, label difference, section offset, expression bytes |
| `debuginfo/builder.py` | Metadata to DIEs: the compile unit, a DIE per type node (cached, so each is emitted once, in creation order as llc does), scope DIEs (namespaces, composite types) created on demand, subprograms with their parameters, global variables; the file table |
| `debuginfo/emit.py` | DIEs to sections: forms chosen per value, abbreviations shared between equal (tag, children, attribute, form) lists, DIE offsets computed so `DW_FORM_ref4` is a number, the string table, ranges, written through the target's directive writer |
| `debuginfo/target.py` | `DebugTarget`, the protocol a target implements |
| `debuginfo/reader.py` | ELF relocatable reader and DWARF parser for tests: sections, `RELA` relocations, `.debug_abbrev`, `.debug_info`, `.debug_str`, `.debug_line`'s file table, printed as a normalized tree |
| `debuginfo/verify.py` | Structural checks on what the reader read |

**Target hooks** (`DebugTarget`), all the package needs to know about a
target and its object format:

- `address_size` (8 for x86-64), and whether `.uleb128`/`.sleb128` are
  available (they are for GNU as and LLVM's assembler on ELF and Mach-O);
- `section(name)`: the directive that switches to a debug section
  (`.section .debug_info,"",@progbits` for ELF, `.section
  __DWARF,__debug_info,regular,debug` for Mach-O);
- `private_label(name)`: `.Lname` for ELF, `Lname` for Mach-O;
- `address(symbol)`: `.quad sym` and `section_offset(label, section)`:
  `.long label` on ELF, which the assembler relocates; a difference from
  the section's start label on Mach-O;
- `symbol(name)`: the assembly spelling of an LLVM symbol, which
  emission already decides (`symbol_names`);
- later: `dwarf_register(register)` (x86-64: RAX 0, RDX 1, RCX 2, RBX 3,
  RSI 4, RDI 5, RBP 6, RSP 7, R8–R15 8–15, XMM0–15 17–32, ...),
  `frame_base(function)` for `DW_AT_frame_base`, and stack slot offsets.

x86 implements it in `x86/debug_info.py` on top of `_AssemblyFormat`.
Nothing in `debuginfo/` imports `x86/`.

### DWARF choices

- **Version** from the `"Dwarf Version"` module flag, 4 when missing, as
  llc. Versions 4 and 5 are written; an older one is written as 4. Version
  5's header is (length, version, unit type, address size, abbrev
  offset), version 4's (length, version, abbrev offset, address size).
- **Forms.** Strings are `DW_FORM_strp` into `.debug_str`, addresses
  `DW_FORM_addr`, references `DW_FORM_ref4`, high_pc a `DW_FORM_data4`
  length, flags `DW_FORM_flag_present`, constants the smallest
  `DW_FORM_data1/2/4/8` (`DW_FORM_sdata` for negative enumerators and
  bounds), `DW_FORM_sec_offset` for `DW_AT_stmt_list`, `DW_FORM_exprloc`
  for locations. These are valid in both versions. llc's version 5 uses
  `DW_FORM_strx1`/`DW_FORM_addrx` with `.debug_str_offsets` and
  `.debug_addr`, which are smaller but need two more tables; that is an
  encoding difference, not a semantic one, and a later step.
- **Ranges.** A compile unit whose functions are all in `.text` gets
  `DW_AT_low_pc` and `DW_AT_high_pc` from a begin label at the first
  function to an end label written into `.text` after the last one. With
  functions in other sections (comdat groups, `section` attributes) it gets
  `DW_AT_low_pc 0` and `DW_AT_ranges` into `.debug_ranges` (4) or
  `.debug_rnglists` (5), one range per function, as llc writes.
- **Line table.** The assembler builds `.debug_line` from `.file` and
  `.loc` directives; `DW_AT_stmt_list` is the label at the start of the
  (otherwise empty) `.debug_line` section, as llc does. Milestone 1 writes
  the file table (`.file 0` for the unit's file in version 5, then
  `.file N` for the others, with `md5` when the `DIFile` has a checksum)
  and one row per function, which `DW_AT_decl_file` indices need: they
  index this table.
- **CFI.** Frame descriptions stay in `.eh_frame` from the `.cfi_*`
  directives (doc/x86_unwind.md). llc puts a function that needs no unwind
  table into `.debug_frame` when the module has debug info
  (`.cfi_sections .debug_frame`); with `uwtable` on every function, as
  clang emits, nothing changes. Supporting that is a later step.
- **No accelerator tables** (`.debug_names`, `.debug_aranges`): llc writes
  them only on request for ELF.

### Metadata to DIEs (milestone 1)

- **Compile unit**: `DW_AT_producer`, `DW_AT_language`, `DW_AT_name`,
  `DW_AT_stmt_list`, `DW_AT_comp_dir`, the ranges. Children in llc's
  order: the `enums` and `retainedTypes` lists, the subprograms in
  emission order, then the `globals` list; a type's DIE follows where it
  is first needed. Attributes are in llc's order too, so dumps of both
  read alike.
- **Types**: `DW_TAG_base_type` (name, encoding, byte_size),
  `pointer_type`/`reference_type`/`rvalue_reference_type` (no byte_size,
  as llc),
  `typedef`, `const_type`, `volatile_type`, `restrict_type`, `member`
  (name, type, decl, `DW_AT_data_member_location` from the bit offset,
  bit fields with `DW_AT_data_bit_offset`), `structure_type`,
  `class_type`, `union_type` (name, byte_size, decl, `DW_AT_declaration`
  for a forward declaration), `enumeration_type` with `enumerator`s
  (`DW_AT_const_value`, `DW_AT_enum_class`), `array_type` with
  `subrange_type` children (`DW_AT_count`, `DW_AT_lower_bound`, the
  `__ARRAY_SIZE_TYPE__` index type llc invents), `subroutine_type` with
  `formal_parameter` type children and `unspecified_parameters` for `...`,
  `inheritance`, `DW_AT_type` omitted for void.
- **Scopes**: a node's DIE goes under its scope's DIE: the unit for a file
  scope, `DW_TAG_namespace` or the composite type otherwise.
- **Subprograms**: `DW_AT_low_pc`, `DW_AT_high_pc`, `DW_AT_name`,
  `DW_AT_linkage_name`, `DW_AT_decl_file`, `DW_AT_decl_line`,
  `DW_AT_prototyped`, `DW_AT_type` for the return type, `DW_AT_external`
  unless local to the unit, `DW_AT_artificial`, `DW_AT_specification` to
  the declaration inside a class (which then carries name, type and
  parameters itself, as llc does), `DW_AT_object_pointer`. Children:
  `formal_parameter`s for the `arg:` variables of `retainedNodes` and of
  the function's records, by argument number, with name, decl and type,
  and no location yet.
- **Globals**: `DW_TAG_variable` with name, type, `DW_AT_external`, decl,
  `DW_AT_linkage_name`, `DW_AT_location` as `DW_OP_addr sym` (with
  `DW_OP_plus_uconst` for a fragment offset expression) when a global
  carries the `DIGlobalVariableExpression`, `DW_AT_specification` for a
  static member's definition.

Where llc writes the same information the tree matches llc's: the same
DIEs with the same attribute values, up to order, forms and offsets.

## Later milestones

2. **Line tables.** `!dbg` locations become a property of every MIR
   operation (`loc`: a `DILocation` node, `None` for none), set by
   `llvm2mir` and kept by every rewrite: an operation built in place of
   another takes its location (`append_operation()` and the builders take
   a source), merged operations take LLVM's merged location (line 0 when
   they differ), spill code and copies take none (line 0 inherits from the
   previous row), the prologue none and the epilogue the return's. The
   verifier checks that a location's scope chain ends in the function's
   subprogram. Emission writes `.loc file line column` whenever the
   location changes, with `prologue_end` after the frame setup,
   `epilogue_begin`, `is_stmt 0` where llc writes it (key instructions:
   `atomGroup`/`atomRank`), and `discriminator`. Scheduling and placement
   move operations freely, so rows go back and forth as llc's do.
3. **Variable locations.** Records come back as debug operations whose
   operands are not uses: no pass may see them in use counts, liveness or
   cost (the invariance check below enforces it). Selection maps them to
   x86 MIR `DBG_VALUE`-like operations naming SSA values; after register
   allocation each names a register or stack slot over a range of
   instructions, which the allocator's assignment and spill plans give.
   Emission turns ranges into `DW_AT_location` (single location) or
   `.debug_loclists`/`.debug_loc` lists; `DW_AT_frame_base` and
   `DW_OP_fbreg` for stack homes; `#dbg_declare` for allocas becomes a
   frame index location; entry values (`DW_OP_entry_value`) for clobbered
   parameters; `DIExpression` operations translated; `#dbg_assign`
   handled as `dbg_value` at first.
4. **Lexical blocks and inlined subroutines.** The scope chain of each
   operation's location (`DILexicalBlock`, `inlinedAt`) gives instruction
   ranges per scope; `DW_TAG_lexical_block`, `DW_TAG_inlined_subroutine`
   with `DW_AT_abstract_origin`, `DW_AT_call_file/line/column`,
   `DW_AT_ranges` for split scopes, and abstract subprogram DIEs
   (`DW_AT_inline`) for functions only inlined.
5. **The rest llc writes**: `DW_TAG_call_site` (`DIFlagAllCallsDescribed`),
   `DW_AT_frame_base`, `.debug_frame` for functions without unwind tables,
   `DW_TAG_imported_declaration`/`module`, template parameters, labels,
   `DW_AT_noreturn`, `DW_AT_calling_convention`, string offsets and the
   address table in version 5, split DWARF, Mach-O sections and
   compression.

## Testing

### The DWARF dumper

`debuginfo/reader.py` reads the object file the assembler makes from our
output and prints its DIE trees in a stable text form; `cg_test.py
--dwarf-dump` assembles the output with `as` (the GNU assembler that
the `.t` tests' `cc` already needs) and writes the dump in place of the
module's assembly, so a `.mi` test with `--postamble` asserts on the tree
in its output block like any other.

Why a reader of our own and not `llvm-dwarfdump`:
- the test environment has GNU binutils but not necessarily the pinned
  LLVM toolchain, which only the bench shell provides;
- the printed form is ours to keep stable: offsets are left out,
  references print as the target's tag and name path (`-> pointer_type ->
  const_type -> "char"`), addresses as `symbol+offset` from the
  relocations, `DW_AT_decl_file` as the file name;
- the same reader is the structural verifier, so both are checked by the
  same tests.

The reader handles the forms llc uses too (`strx*`, `addrx*`,
`str_offsets_base`, `implicit_const`, `loclistx`, `rnglistx`), so the
differential check can read both sides with it. `llvm-dwarfdump --verify`
is the second opinion in the differential script.

### The verifier

`debuginfo/verify.py` checks what the reader read:
- every unit's length matches its DIEs, and every DIE ends where the next
  begins; children lists are terminated;
- every abbreviation used exists, its codes are unique, and the
  attributes' forms are valid for the version;
- every `DW_FORM_ref*` lands on the start of a DIE in the same unit,
  every `DW_AT_type` on a type DIE, `DW_AT_specification` on a
  declaration;
- string offsets fall inside `.debug_str` on a string start;
- `DW_AT_decl_file` indices exist in the line table's file table;
- each subprogram's `[low_pc, high_pc)` lies within its unit's ranges and
  within its section, and no two subprograms overlap.

`cg_test.py --dwarf-dump` runs it on every dump and prints its errors.

### Differential check against llc

`scripts/dwarf_compare.py` compiles each input with llpc and with `llc -O3
-relocation-model=pic`, assembles both with LLVM's assembler, reads both
with the reader, normalizes and compares:
- each tree is reduced to what milestone 1 writes: llc's DIEs and
  attributes that belong to later milestones (`DW_AT_location` of
  parameters, `DW_AT_frame_base`, `DW_AT_call_all_calls`, local
  variables, lexical blocks, inlined subroutines, call sites, abstract
  subprograms of functions only inlined) are dropped, as are forms and
  offsets; addresses compare as symbol plus offset only for labels both
  sides define;
- siblings compare in order, with a reordering pass only for the
  unit's children, whose order follows emission order;
- `llvm-dwarfdump --verify` must pass on our object.

Inputs: no test input or suite IR carries debug info today except
`test/llvm_parse/debug_records.ll`. The script takes:
- the committed `test/debuginfo/*.ll` (clang 23 `-g` output, LLVM-valid,
  directory paths replaced by `/src`);
- every test input after `opt -passes=debugify` from the pinned LLVM,
  which gives each function a subprogram, each value a record and basic
  types: it exercises subprograms, ranges, sections and records across the
  whole corpus;
- `clang -g -O2 -S -emit-llvm` of the sources of the bench suites
  (bzip2, zlib, zstd), for real type graphs.

### Debug info must not change code

The same script compiles each debug input and the input with its debug
info stripped (`strip_debug_info()` in `llvm_ir/transform.py`: records,
`llvm.dbg.*` calls, `!dbg` attachments and `!llvm.dbg.cu` removed) and
compares the assembly after removing `.file`, `.loc`, the `.debug_*`
sections and the labels only they use. Any difference is a bug.
`test/debuginfo/test_code_invariance.py` does the same in the test suite
for the committed inputs and a few debugified ones.

## Toolchain notes

- GNU as 2.46 writes a `.file ... md5 0x...` checksum into `.debug_line`
  byte-reversed (LLVM's assembler writes it as given), so the reader
  prints whether a file has a checksum, not its value.
- Neither assembler writes a line table without `.loc`; a `.debug_line`
  section label alone gives an empty section, which is why milestone 1
  writes one row per function.
