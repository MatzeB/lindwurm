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

## What the backend carries

- **Parsing and printing.** `llvm_ir/metadata.py` keeps metadata as the
  generic tree the text spells: an `MDSpecializedNode` is its kind
  (`"DISubprogram"`) and a list of labeled fields, whose values are
  `MDFieldString`, `MDInteger`, `MDKeyword` (`DW_TAG_pointer_type`,
  `DIFlagPrototyped | DIFlagArtificial`), `ValueAsMetadata` or nodes.
  Globals, functions and instructions keep their attachments as `(kind,
  node)` pairs; `DbgRecord` is an instruction of its own whose operands are
  `MetadataAsValue`s, each a use of the value it wraps.
- **Records are taken off the code first.** The pipeline's first stage,
  `detach_debug_records()` (`isel/debug_records.py`), keeps the function's
  `DISubprogram`, the `DILocalVariable`s its records and `llvm.dbg.*`
  calls name, the subprograms of the scopes its `!dbg` locations were
  inlined from and the declared subprograms it calls, and erases the
  records, before strength reduction. Erasing records
  filters each block and each affected use list once per function, preserving
  the order of surviving instructions and uses. The transfer
  puts what it kept on `MIFunction.debug` (`FunctionDebug`); called alone,
  `llvm2mir` reads it from the records itself and skips them. `!dbg`
  locations on instructions are read for nothing else yet.
- **GEP preparation keeps metadata references current.** A reverse index
  holds the references in the numbered and named metadata graphs for the
  module being compiled. When lowering replaces a value, it updates the
  affected entries. Inline metadata attached to a function or its
  instructions is visited locally, skipping already indexed nodes.
- **Stripping** the transferred definition (`strip_definition()`) clears
  its attachments; `MIFunction.debug` keeps the subprogram.
- **MIR text.** A function entry `debug !12 variables [!20, !21] inlined
  [!30] called [!40]` names
  the nodes; the `data` block holds `!llvm.dbg.cu`, every node it and the
  functions' entries reach, and the `!dbg` attachments of the globals it
  prints (`DataPrinter`), so a `.mi` capture keeps what emission needs.
- **Emission.** `x86_emit_function()` writes a `.Lfunc_beginN` label, the
  `.file` directives so far and one `.loc` at the entry of a function with
  a subprogram, and records it with the module's `ModuleDebug`; the module
  writer (`_emit_module()` in `cg_test.py`) asks it for the debug sections
  after the globals.

**Why records are not operations.** Their value arguments count as uses,
and passes read use counts: before this, `opt -passes=debugify` on
`test/x86/conditions/indirectbr_multi.ll` kept the dispatch's target read
in every handler, where without debug info it folds into
`jmpq *(%r8,%rax,8)`, and strength reduction chose other induction
variables for `test/inputs/fib.ll`, `heapsort.ll`, `isel_narrow_ops.ll`
and `test/x86/address/lane_offsets.ll` with the records as users. LLVM keeps records out of the instruction list
(RemoveDIs) and machine passes count only non-debug uses for the same
reason. Milestone 3 brings them back as debug operations whose operands
are not uses.

## Design

### Where the information lives

- **Module.** The `MIModule`'s data (the LLVM module) keeps
  `!llvm.dbg.cu`, its nodes and the `!dbg` attachments of globals. The
  data block prints `!llvm.dbg.cu`, every node it and the functions'
  subprograms reach, and the `!dbg` attachments of the globals it prints,
  so a `.mi` file holds what emission needs.
- **Function.** `MIFunction.debug` (`FunctionDebug`): the `DISubprogram`
  the local variables the function's records named, and the subprograms
  inlined into it and called by it, in first-use order, which `strip_definition()` would otherwise drop with the body.
  Selection copies it to its result. Milestones 2 and 3 add locations to
  operations, not here.
- **Emission records.** `x86_emit_function()` records, for a function with
  a subprogram, a `DebugFunction`: the subprogram and variables, its begin
  and end labels, its text section and its position among the module's
  functions. It writes `.file` for the subprogram's file when first needed
  and one `.loc file scopeLine 0` at the entry, as llc does before the
  first instruction. After the globals, `ModuleDebug.finish()` writes the
  debug sections.

### The `debuginfo` package (target-neutral)

| Module | Holds |
|---|---|
| `debuginfo/dwarf.py` | DWARF constants by name and number (`TAG["member"]`, `TAG.name(0x0D)`, `TAG.number("DW_TAG_member")`) |
| `debuginfo/metadata.py` | `DI(node)`: typed field access on DI nodes (`string`, `integer`, `node`, `words`, `nodes`); the module's units, its DWARF version, a function's subprogram |
| `debuginfo/die.py` | The DIE tree: a `Die` has a tag, ordered `(attribute, value)` pairs and children. Values say what they are (constant, string, flag, reference, address, length, section offset, expression); the writer picks the form |
| `debuginfo/builder.py` | `UnitBuilder`, metadata to DIEs after llc's `DwarfUnit`: a DIE per type node made where first needed under its scope's DIE, namespaces and classes on demand, subprograms with their parameters, global variables |
| `debuginfo/emit.py` | `write_units()`, DIEs to sections: forms, abbreviations shared between equal (tag, children, attribute, form) lists, DIE offsets so that `DW_FORM_ref4` is a number, the string table, range lists |
| `debuginfo/module.py` | `ModuleDebug`, the module's debug information while it is emitted: the file table and its `.file` directives, the entry rows, the units' code ranges |
| `debuginfo/target.py` | `DebugTarget`, the protocol a target implements |
| `debuginfo/leb128.py` | LEB128 encodings |
| `debuginfo/reader.py` | For tests: ELF relocatable objects (compressed sections, `RELA` relocations, symbols), `.debug_abbrev`, `.debug_info` with every form llc writes, the line table's files |
| `debuginfo/dump.py` | The normalized dump of what the reader read |
| `debuginfo/verify.py` | Structural checks, and `dump_object()`: an object's dump followed by the errors |

**Target hooks** (`DebugTarget`), all the package needs to know about a
target and its object format:

- `address_size` (8 for x86-64) and `comment`, what starts a comment;
- `section(name)`: the directive that switches to a debug section
  (`.section .debug_info,"",@progbits`, `.debug_str` mergeable);
- `private_label(name)`: `.Lname` on ELF;
- `address(expression)`: `.quad sym`; `section_offset(label, section)`:
  `.long label` on ELF, a difference from a section start label on Mach-O;
- `symbol(name)`: the assembly spelling of an LLVM global, as emission
  decides it (`symbol_names`);
- `thread_local_location(symbol)`: a constant directive and the operator
  that consumes it, or no location. On x86 ELF these are `.quad sym@DTPOFF`
  and `DW_OP_GNU_push_tls_address`;
- later: `dwarf_register(register)` (x86-64: RAX 0, RDX 1, RCX 2, RBX 3,
  RSI 4, RDI 5, RBP 6, RSP 7, R8–R15 8–15, XMM0–15 17–32, ...),
  `frame_base(function)` for `DW_AT_frame_base`, and stack slot offsets.

Both ELF targets use `debuginfo.elf.ELFDebugTarget`, including the
section flags of split DWARF. AArch64 uses `//` for comments. On AArch64
ELF a thread-local global keeps its DIE without a location, as in llc.
The entry row and the labels delimiting a subprogram surround the emitted
body and never enter branch range planning.

AArch64 Mach-O uses `__DWARF,__debug_*,regular,debug` and local labels
starting with L. Keep each function in its own range since the linker can
move the atoms independently. Its TLS location feeds the address of the descriptor
to `DW_OP_form_tls_address`. Split DWARF is refused. Only the objects
have been verified. See doc/aarch64_testing.md for linking and dsymutil.

### DWARF choices

- **Version** from the `"Dwarf Version"` module flag, 4 when missing, as
  llc. Versions 4 and 5 are written; the driver rejects any other. Version
  5's header is (length, version, unit type, address size, abbrev
  offset), version 4's (length, version, abbrev offset, address size).
- **Forms.** Strings are `DW_FORM_strp` into `.debug_str`, addresses
  `DW_FORM_addr`, references `DW_FORM_ref4`, high_pc a `DW_FORM_data4`
  length, flags `DW_FORM_flag_present`, constants the smallest
  `DW_FORM_data1/2/4/8` (`DW_FORM_sdata` for negative enumerators and
  bounds), `DW_FORM_sec_offset` for `DW_AT_stmt_list`, `DW_FORM_exprloc`
  for locations. Assemblers take LEB128 operands of at most 64 bits, so
  the enumerators of a wider type are `DW_FORM_block1` with the bytes of
  the type's size, as clang writes them, and the writer refuses any other
  constant that is wider. These are valid in both versions. llc's version 5 uses
  `DW_FORM_strx1`/`DW_FORM_addrx` with `.debug_str_offsets` and
  `.debug_addr`, which are smaller but need two more tables; that is an
  encoding difference, not a semantic one, and a later step.
- **Ranges.** A compile unit whose functions follow each other in one
  section gets `DW_AT_low_pc` at the first one's begin label and
  `DW_AT_high_pc` up to the last one's end label. Otherwise (comdat
  groups, or a function without debug info in between) it gets
  `DW_AT_low_pc 0` and `DW_AT_ranges` into `.debug_ranges` (4) or
  `.debug_rnglists` (5, `DW_RLE_start_end` entries), a function that
  follows the previous one in its section extending its range, as llc's
  `addRange()` does.
- **Line table.** The assembler builds `.debug_line` from `.file` and
  `.loc` directives; `DW_AT_stmt_list` is the label at the start of the
  (otherwise empty) `.debug_line` section, as llc does. Milestone 1 writes
  the file table and one row per function, which `DW_AT_decl_file` needs:
  it indexes this table. Version 5 writes `.file 0` for the unit's file,
  then `.file N "directory" "name"` for the others. The module uses `md5`
  only when all source files carry an MD5 checksum. Version 4 writes
  `.file N "directory/name"`:
  GNU as takes a directory and a checksum only in DWARF 5 mode, which
  `.file 0` turns on (llc's version 4 output is for LLVM's assembler).
- **CFI.** Frame descriptions stay in `.eh_frame` from the `.cfi_*`
  directives (doc/x86_unwind.md). llc puts a function that needs no unwind
  table into `.debug_frame` when the module has debug info
  (`.cfi_sections .debug_frame`); with `uwtable` on every function, as
  clang emits, nothing changes. Supporting that is a later step.
- **No accelerator tables** (`.debug_names`, `.debug_aranges`): llc writes
  them only on request for ELF. Nor `.debug_gnu_pubnames`, which llc
  writes for a unit with `nameTableKind: GNU`, as clang's `-gsplit-dwarf`
  asks.

### Split DWARF

With `-gsplit-dwarf` most of the debug information goes into a `.dwo`
file next to the object, which the linker never reads; the object keeps a
small skeleton unit that says where the code and the line table are and
names the `.dwo` file. `cg_test.py --split-dwarf-file=NAME` (and
`llpc_backend.py -split-dwarf-file NAME`, doc/external_backend.md) turns it
on; NAME is what the skeleton records, the logical name clang derives
(task-specific under LTO), not the unit's `splitDebugFilename`, which is
metadata only. The backend writes assembly, so both halves go into the one
`.s`: the full unit's sections carry the `.dwo` suffix and the `e`
(`SHF_EXCLUDE`) flag. LLVM's assembler moves them into the `.dwo` file when
it is given one (`llvm-mc --split-dwarf-file`, clang's object output with
`-gsplit-dwarf`) and keeps them in the object otherwise (`-gsplit-dwarf=single`); GNU as
keeps them. `--split-dwarf-output` is accepted and ignored: the backend
never writes the `.dwo` file and never records its path.

`write_split_units()` (`debuginfo/emit.py`) writes, as llc does:
- **The skeleton** in `.debug_info`: `DW_TAG_skeleton_unit` in a
  `DW_UT_skeleton` header (version 5), a `DW_TAG_compile_unit` (version 4)
  with `DW_AT_stmt_list`, `DW_AT_comp_dir`, `DW_AT_dwo_name`
  (`DW_AT_GNU_dwo_name`), the code range (`low_pc`/`high_pc` or
  `DW_AT_ranges`) and `DW_AT_addr_base` (`DW_AT_GNU_addr_base`).
  `ModuleDebug.finish()` builds it next to the full unit and puts these
  attributes there instead. In version 5, `DW_AT_str_offsets_base` follows
  `DW_AT_stmt_list` and points past the header of the skeleton's own
  `.debug_str_offsets` contribution. The directory and DWO name use
  `DW_FORM_strx1`, and each table entry is relocated into the object's
  `.debug_str`. BOLT uses those indexes when rewriting DWO names.
  Version 4 skeleton strings use `DW_FORM_strp`.
- **The full unit** in `.debug_info.dwo` (`DW_UT_split_compile`) with its
  own abbreviations in `.debug_abbrev.dwo`: producer, language, name,
  `DW_AT_dwo_name` and everything below. Nothing in the `.dwo` sections may
  need a relocation, the linker never sees them: strings are indexes
  (`DW_FORM_strx1`/`strx2`/`strx4`, `DW_FORM_GNU_str_index` in version 4)
  into `.debug_str_offsets.dwo`, whose entries are plain offsets into
  `.debug_str.dwo`; addresses are indexes (`DW_FORM_addrx`,
  `DW_FORM_GNU_addr_index`; `DW_OP_addrx`, `DW_OP_GNU_addr_index`) into
  `.debug_addr`, which stays in the object, and a thread-local offset is
  `DW_OP_GNU_const_index` of its entry, as llc writes it in both versions;
  the abbreviation offset is 0; a `high_pc` is a difference of two labels
  of one section. The unit has no line table of its own: its
  `DW_AT_decl_file` indexes the skeleton's.
- **The DWO ID**, which pairs the two, is in both headers (version 5) or a
  `DW_AT_GNU_dwo_id` of both units (version 4): the first 8 bytes of an MD5
  of the full unit's DIE tree, as LLVM's is a hash of the unit's contents.
- **`.debug_addr`**: version 5 with its header, the base after it;
  version 4 (the GNU extension) without one.

Version 4 is the GNU extension that GDB and LLVM read; versions before 4
are rejected as without split DWARF.

### Metadata to DIEs (milestone 1)

- **Compile unit**: `DW_AT_producer`, `DW_AT_language`, `DW_AT_name`,
  `DW_AT_stmt_list`, `DW_AT_comp_dir`, the ranges. Children in llc's
  order: the `enums` and `retainedTypes` lists, the subprograms in
  emission order, then the `globals` list; a type's DIE follows where it
  is first needed. Attributes are in llc's order too, so dumps of both
  read alike. The producer is the front end's, which llc keeps and
  debuggers parse to work around a compiler's quirks, followed by ours in
  parentheses: `clang version 23.1.0 (lindwurm 0.1.0)`. The comparison
  with llc leaves that suffix out.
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
  `inheritance`, `DW_AT_type` omitted for void. Typedefs and members have
  `DW_AT_accessibility`, an anonymous aggregate whose members count as the
  enclosing class's `DW_AT_export_symbols`, a static member the
  `DW_AT_const_value` of its `extraData`. A virtual base has no fixed
  offset: its `DW_AT_data_member_location` is an expression that reads the
  offset from the vtable.
- **Template parameters**: `templateParams` of types, subprograms and
  variables and the `extraData` of a `template_alias` become
  `DW_TAG_template_type_parameter` and `template_value_parameter`,
  `GNU_template_template_param` (`DW_AT_GNU_template_name`) and
  `GNU_template_parameter_pack`, whose children are its parameters;
  `DW_AT_default_value` marks defaults. They come before a type's members
  and a declaration's arguments, and after a definition's. A value is a
  `DW_AT_const_value`, or for a global or function `DW_AT_location` with
  its address as the value (`DW_OP_stack_value`). Tools read them: a
  post-link step that looks for marker types finds its argument here.
- **Constants** follow the signedness of their type, an enumeration's of
  its underlying type; a floating-point constant is its encoding as an
  unsigned number, one of more than 64 bits a block of its type's size.
- **Scopes**: a node's DIE goes under its scope's DIE: the unit for a file
  scope, `DW_TAG_namespace` or the composite type otherwise.
- **Subprograms**: `DW_AT_low_pc`, `DW_AT_high_pc`, `DW_AT_name`,
  `DW_AT_linkage_name`, `DW_AT_decl_file`, `DW_AT_decl_line`,
  `DW_AT_prototyped`, `DW_AT_type` for the return type, `DW_AT_external`
  unless local to the unit, `DW_AT_artificial`, `DW_AT_specification` to
  the declaration inside a class (which then carries name, type and
  parameters itself, as llc does), `DW_AT_object_pointer` on a definition
  (llc 23 writes none on declarations). Children:
  `formal_parameter`s for the `arg:` variables of `retainedNodes` and of
  the function's records, by argument number, with name, decl and type,
  and no location yet; then what the function declares, which
  `retainedNodes` keeps too: types, static variables (`DW_TAG_variable`
  with its address) and imported names. The types of its local variables
  get their DIEs, the variables come with milestone 3.
- **Inlined and called functions**: what a function's code inlined and
  called reaches is declared as llc declares it, as the scope of local
  types and lambdas, the class of a member function template, the
  declarations of implicit members (a destructor called through an inlined
  one). Each subprogram inlined into a function of the unit gets an
  abstract DIE (`DW_AT_inline`) with its attributes, template parameters
  and parameters, under which its local types go; its concrete DIE, if it
  has code, has `DW_AT_abstract_origin` instead of attributes, and its
  parameters refer to the abstract ones. A definition without code in the
  unit that only scopes something gets an abstract DIE with attributes
  only. A function whose subprogram says `DIFlagAllCallsDescribed` gets
  the declarations of the functions it calls, as llc makes them for its
  call sites. The subprograms come from the code before the transfer: the
  scopes of `inlinedAt` locations, and the callees of calls
  (`FunctionDebug.inlined`, `.called`). llc takes them after instruction
  selection, which drops code; we can declare a function whose inlined
  code llc removed.
- **Imported names**: the unit's `imports` and those in functions'
  `retainedNodes` become `DW_TAG_imported_declaration`/`module` with
  `DW_AT_import`, name and source line, after the globals as with llc.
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
   For AArch64 give a multi-instruction pseudo or an inline assembly
   template one row at its first instruction.
3. **Variable locations.** In AArch64 DWARF Wn and Xn share number n
   (0–30), SP is 31. With a fixed frame pointer use X29 as the base.
   A pre-indexed access uses the updated base, a post-indexed one the
   old base. Changes to the location take effect after the instruction.

   Records come back as debug operations whose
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
   with `DW_AT_abstract_origin`, `DW_AT_call_file/line/column` and
   `DW_AT_ranges` for split scopes. The abstract subprograms they refer to
   are written already. Until then, what a lexical block declares goes
   under its function's DIE.
5. **The rest llc writes**: `DW_TAG_call_site` (`DIFlagAllCallsDescribed`),
   `DW_AT_frame_base`, `.debug_frame` for functions without unwind tables,
   labels,
   `DW_AT_noreturn`, `DW_AT_calling_convention`, string offsets and the
   address table for unsplit version 5 units, Mach-O sections and
   compression. Split DWARF is done (above); its full unit gets lexical
   blocks, inlined subroutines and location lists (`.debug_loclists.dwo`)
   as the unsplit unit does.

### What llc writes and we do not

The type information is complete: compared with llc's on C++ units of
Folly and fbthrift, every type, member, base, template parameter, static
member, namespace, import, declaration and global llc writes is there with
the same attributes. What differs:
- **Only code**: parameter and variable locations and constants
  (milestone 3), local variables, inlined subroutines and lexical blocks
  (milestone 4), call sites with their targets, `DW_AT_frame_base`,
  `DW_AT_call_all_calls`, labels, and the base types llc makes for
  `DW_OP_convert` in locations (`DW_ATE_unsigned_32`).
- **Encoding**: version 5's string offsets, address table, range and
  location list bases of an unsplit unit, and range lists where we write
  a single range.
- **Inlined functions that llc's selection dropped**: we take inlined and
  called subprograms from the code before selection, llc from what is
  left after it. Where all the inlined code of a function goes away in
  selection, we still write its abstract DIE, its declaration and their
  types; llc writes neither. Line tables (milestone 2) give the code's
  locations after selection and can close this.
- **Function-local scopes**: a type or static variable declared in a
  lexical block goes under its function (milestone 4).
- **Type units** (`-fdebug-types-section`): every type goes into the
  compile unit; llc can move a type with an identifier into a unit of
  its own in `.debug_info` with `DW_UT_type`.
- **Several compile units** (full LTO): each gets its own copy of what it
  needs, where llc refers across units (`DW_FORM_ref_addr`).

## Testing

### The DWARF dumper

`cg_test.py --dwarf-dump` assembles the whole output with `as` (the GNU
assembler that the `.t` tests' `cc` already needs), reads the object with
`debuginfo/reader.py` and writes the dump (`debuginfo/dump.py`) and the
verifier's errors in place of the module's assembly. A `.mi` test whose
RUN line has the option asserts on the tree in its `// ```postamble`
block like any other output (`test/debuginfo/types_asm.mi`):

```
DW_TAG_subprogram
  DW_AT_low_pc length
  DW_AT_high_pc end of length
  DW_AT_name "length"
  DW_AT_decl_file "/src/types.c"
  DW_AT_decl_line 33
  DW_AT_prototyped true
  DW_AT_type -> DW_TAG_typedef "size_t"
  DW_AT_external true
  DW_TAG_formal_parameter
    DW_AT_name "n"
    DW_AT_decl_file "/src/types.c"
    DW_AT_decl_line 33
    DW_AT_type -> DW_TAG_pointer_type -> DW_TAG_const_type -> DW_TAG_structure_type "node"
```

Why a reader of our own and not `llvm-dwarfdump`:
- the test environment has GNU binutils but not necessarily the pinned
  LLVM toolchain, which only the bench shell provides;
- the printed form is ours to keep stable: no offsets, forms or
  abbreviation numbers; references print as the tag and name path of
  what they point to; addresses as `symbol+offset` from the relocations
  (of two comdat sections with one name the second is `NAME#INDEX`),
  a `high_pc` as `end of f`; `DW_AT_decl_file` as the file's path;
- the same reader is the verifier's, and the differential check reads
  llc's objects with it: it handles the forms llc writes (`strx*`,
  `addrx*`, `implicit_const`, `loclistx`, `rnglistx`, the string offsets
  and address tables) and GNU as's compressed debug sections.

`test/unit/test_dwarf_reader.py` writes a unit by hand, reads it back in
both versions and makes the verifier find a dangling reference and a
file index without a line table; it does the same with a split unit and
makes the verifier find a full unit without a skeleton and a relocation
in a `.dwo` section.

With split DWARF in one object the reader also reads `.debug_info.dwo`
and links each full unit to the skeleton with its DWO ID; the dump prints
the skeleton, then the full unit, whose strings, addresses and files it
reads through the `.dwo` sections and the skeleton
(`test/debuginfo/split_dwarf_asm.mi` for version 5,
`split_dwarf4_asm.mi` for version 4). The DWO ID, a hash, prints as
`<dwo id>`.

### The verifier

`debuginfo/verify.py` checks what the reader read:
- every unit's length matches its DIEs, children lists are terminated
  and not empty, there is one top DIE and it is a unit (a skeleton unit
  for a version 5 skeleton);
- a full unit of `.debug_info.dwo` has a skeleton with its DWO ID, and no
  `.dwo` section has a relocation;
- forms introduced by version 5 appear only in version 5 units;
- every `DW_FORM_ref*` lands on a DIE of the same unit, `DW_AT_type` and
  `DW_AT_containing_type` on a type, `DW_AT_specification` on a
  declaration;
- `DW_FORM_strp` offsets fall inside `.debug_str` at a string's start;
- `DW_AT_decl_file` indexes the unit's line table, which must exist;
- each subprogram's code range lies within its section and its unit's
  range or range list, and no two subprograms overlap.

The ELF reader selects relocations by machine, including AArch64
ABS32 and ABS64 in debug sections.

### Differential check against llc

On AArch64 Mach-O the script verifies objects with llvm-dwarfdump and
compares named types, members, subprograms and file-scope variables
from its text output. This is a narrower check than the ELF reader's
comparison below. In particular it does not compare nesting or ranges.

`scripts/dwarf_compare.py --llvm-bin DIR [--debugify] FILE.ll...` checks,
for each input:
1. that our code does not change with debug info (below);
2. that LLVM's assembler (also GNU as on x86) takes our output and our
   verifier and `llvm-dwarfdump --verify` find no error;
3. that our DIE tree matches llc's (`-O3 -relocation-model=pic`). Both
   objects are read with our reader and reduced to what milestone 1
   writes: llc's DIEs and attributes of later milestones go (parameter
   locations, frame bases, call sites and the declarations only they name,
   local variables but not static ones, labels, inlined subroutines; what
   a lexical block declares counts as its function's), as do the units'
   code ranges,
   which the subprograms' cover, the table bases, and on both sides the
   types only removed DIEs used. `DW_OP_addrx` compares as `DW_OP_addr`,
   an address without a symbol (a private string) as such, and an empty
   function's end (llc's, where we write a trap) as a function end. The
   unit's children compare as a set, all others in order, attributes as a
   set.

`--split-dwarf` runs the same steps with split DWARF from both compilers
under one `.dwo` name (llc with `-minimize-addr-in-v5=Disabled`, so that
each subprogram has its own `low_pc` as ours, not a range list from a
shared base address). LLVM's assembler then also writes a `.dwo` file
(`llvm-mc --split-dwarf-file`): both files must pass `llvm-dwarfdump
--verify`, the object must keep no `.dwo` section and the `.dwo` file no
relocation. The trees compare skeleton with skeleton and full unit with
full unit.

Inputs: no test input or suite IR carried debug info except
`test/llvm_parse/debug_records.ll`. The script takes:
- the committed `test/debuginfo/*.ll`: clang 23 `-g -O2` output for C
  (DWARF 5) and C++ (DWARF 4), with `-fdebug-prefix-map` to `/src`;
- every test input after `opt -passes=debugify` from the pinned LLVM,
  which gives each function a subprogram, each value a record and basic
  types: subprograms, ranges, sections and records across the corpus;
- `clang -g -O2 -S -emit-llvm` of bench suite sources, for real type
  graphs (not committed).

### Debug info must not change code

`cg_test.py --strip-debug-info` removes the input's debug information
(`strip_debug_info()` in `llvm_ir/transform.py`: records, `llvm.dbg.*`
calls, `!dbg` attachments and `!llvm.dbg.cu`). The assembly with and
without it must be identical once `.file`, `.loc`, the `.Lfunc_beginN`
labels and the `.debug_*` sections at the end are left out
(`code_lines()` in `debuginfo/verify.py`); any other difference is a bug.
The differential script checks this on every input (for `--debugify`
against opt's output stripped, as opt's printing alone may change what we
compile), and also against our code for `opt --strip-debug`'s output: our
stripping shares `drop_debug_instructions()` with the pipeline, so a debug
use that survives it changes both alike (the wrappers of the values records
describe once did, and kept counters from strength reduction).
`test/unit/test_debug_code_invariance.py` checks the committed inputs, and
compares two of them with their copies without debug information:
`test/debuginfo/debugify_dispatch.ll`, whose records once kept target
reads from folding into the jumps, and `lsr_exit_value_debug.ll`, whose
counter they kept alive.

## Toolchain notes

- GNU as 2.46 writes a `.file ... md5 0x...` checksum into `.debug_line`
  byte-reversed (LLVM's assembler writes it as given), so the reader
  prints whether a file has a checksum, not its value.
- GNU as writes no line table without a `.loc` (LLVM's assembler writes
  one with the files of the `.file` directives), which is why milestone 1
  writes one row per function. A module without code, such as one of
  tables only, gets a file table written out explicitly instead of
  `.file` directives, with no rows.
- LLVM's assembler takes two `.file` entries for one path (an absolute
  name with and without a directory) as one and leaves the second number
  unassigned, so the file table is keyed by path.
- GNU as compresses debug sections by default (`SHF_COMPRESSED`, zlib);
  the reader decompresses them.
