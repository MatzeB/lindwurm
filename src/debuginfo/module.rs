//! `ModuleDebug`: the debug information of one module while it is emitted (Python
//! `debuginfo/module.py`).
//!
//! The module writer makes one for a module with compile units, lets each function's
//! emission write its line-table row, records the emitted functions, and asks for the debug
//! sections at the end:
//!
//! ```text
//! debug = ModuleDebug::create(module)?        // None without debug info
//! debug.begin_function(out, module, subprogram)   // .file, .loc at the entry
//! debug.add_function(DebugFunction { .. })
//! debug.finish(out, module, target)            // .debug_* sections
//! // split DWARF: a skeleton unit here, the rest in `.dwo` sections
//! debug = ModuleDebug::create_split(module, Some(b"a.dwo".to_vec()), None)?
//! ```
//!
//! It owns the file table: the assembler builds `.debug_line` from the `.file` directives
//! written here, and `DW_AT_decl_file` indexes it.
use super::builder::{DebugFunction, UnitBuilder, expression_operations, is_constant};
use super::die::Value;
use super::dwarf::{AT, FORM, LNCT, TAG};
use super::emit::{
    EncodedUnit, SplitUnit, asm_string, ranges_label, write_split_units, write_units,
};
use super::metadata::{DI, debug_units, dwarf_version, is_kind};
use super::target::DebugTarget;
use crate::bytes::ByteString;
use crate::hash::HashMap;
use crate::llvm_ir::metadata_kinds::MD_DBG;
use crate::llvm_ir::{DebugNodeKind as K, GlobalId, MetadataId, Module};
use std::cell::RefCell;
use std::fmt::Write;

/// A file of the table: (index, directory, name, checksum).
type FileEntry = (u32, Vec<u8>, Vec<u8>, Option<String>);

/// The file table: `.file` directives and the indices `DW_AT_decl_file` names.
pub struct FileTable {
    version: i128,
    md5: bool,
    unit_file: Option<MetadataId>,
    /// By the file's path: two DIFiles may name one file, an absolute name with and without a
    /// directory, which LLVM's assembler takes as one.
    files: HashMap<Vec<u8>, u32>,
    pending: Vec<String>,
    /// Every file of the table: (index, directory, name, checksum).
    entries: Vec<FileEntry>,
}

impl FileTable {
    /// The line table's index of `file`, written as a `.file` directive before the next row
    /// or the debug sections.
    pub fn file_index(&mut self, module: &Module, file: Option<MetadataId>) -> Option<u32> {
        let file = file.filter(|&f| is_kind(module, Some(f), K::File))?;
        if self.files.is_empty() && self.version >= 5 {
            self.add_file(module, self.unit_file, 0);
        }
        let view = DI::new(module, file);
        let key = path(view.string("directory"), view.string("filename"));
        if let Some(&index) = self.files.get(&key) {
            return Some(index);
        }
        let index = self.files.len() as u32 + u32::from(self.version < 5);
        self.add_file(module, Some(file), index);
        Some(index)
    }

    fn add_file(&mut self, module: &Module, file: Option<MetadataId>, index: u32) {
        let view = file.map(|f| DI::new(module, f));
        let directory = view.map_or(&b""[..], |v| v.string("directory"));
        let filename = view.map_or(&b""[..], |v| v.string("filename"));
        self.files.insert(path(directory, filename), index);
        // Every file the table can reach was checked when the table was made.
        let checksum = if self.md5 {
            md5(module, file).unwrap_or_else(|error| panic!("{}", error.0))
        } else {
            None
        };
        self.entries.push((
            index,
            directory.to_vec(),
            filename.to_vec(),
            checksum.clone(),
        ));
        let mut directive;
        if self.version >= 5 {
            directive = format!(
                ".file\t{index} {} {}",
                asm_string(directory),
                asm_string(filename)
            );
            if let Some(checksum) = checksum {
                write!(directive, " md5 0x{checksum}").unwrap();
            }
        } else {
            // GNU as takes a directory and checksums only in DWARF 5 mode, which `.file 0`
            // turns on.
            directive = format!(".file\t{index} {}", asm_string(&path(directory, filename)));
        }
        self.pending.push(directive);
    }

    fn flush(&mut self, out: &mut ByteString) {
        for directive in self.pending.drain(..) {
            writeln!(out, "\t{directive}").unwrap();
        }
    }
}

/// Debug information the writer does not support, such as DWARF 3.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct UnsupportedDebugInfoError(pub String);

pub struct ModuleDebug {
    pub version: i128,
    units: Vec<MetadataId>,
    files: RefCell<FileTable>,
    functions: Vec<DebugFunction>,
    rows: usize,
    has_line_table: bool,
    /// The `.dwo` file's name as the skeleton records it; None writes no split DWARF.
    split_dwarf_file: Option<Vec<u8>>,
}

impl ModuleDebug {
    /// The debug information of a module with compile units to emit, None without.
    pub fn create(module: &Module) -> Result<Option<Self>, UnsupportedDebugInfoError> {
        Self::create_split(module, None, None)
    }

    /// As [`Self::create`], with split DWARF when `split_dwarf_file` names the `.dwo` file.
    ///
    /// `files_md5` is [`all_debug_files_md5`] of the module before its debug records were
    /// detached, where the caller took it; else it is taken of `module`.
    pub fn create_split(
        module: &Module,
        split_dwarf_file: Option<Vec<u8>>,
        files_md5: Option<Result<bool, UnsupportedDebugInfoError>>,
    ) -> Result<Option<Self>, UnsupportedDebugInfoError> {
        let units: Vec<MetadataId> = debug_units(module)
            .into_iter()
            .filter(|&unit| {
                DI::new(module, unit)
                    .keyword("emissionKind")
                    .is_some_and(|kind| kind != "NoDebug")
            })
            .collect();
        if units.is_empty() {
            return Ok(None);
        }
        let version = dwarf_version(module);
        if version != 4 && version != 5 {
            return Err(UnsupportedDebugInfoError(format!(
                "DWARF version {version} is not supported, only 4 and 5"
            )));
        }
        let unit_file = DI::new(module, units[0]).node("file");
        // Directives are streamed before their first .loc. Decide the whole table's checksum
        // format before writing any of them; every file's checksum is checked first.
        let files_have_md5 = files_md5.unwrap_or_else(|| all_debug_files_md5(module))?;
        let mut md5 = version >= 5;
        for &unit in &units {
            if !md5 {
                break;
            }
            md5 = self::md5(module, DI::new(module, unit).node("file"))?.is_some();
        }
        let md5 = md5 && files_have_md5;
        Ok(Some(Self {
            version,
            files: RefCell::new(FileTable {
                version,
                md5,
                unit_file,
                files: HashMap::default(),
                pending: Vec::new(),
                entries: Vec::new(),
            }),
            units,
            functions: Vec::new(),
            rows: 0,
            has_line_table: false,
            split_dwarf_file,
        }))
    }

    // ------------------------------------------------------------ functions

    /// The line-table row of a function's entry: its subprogram's file and scope line, as
    /// llc writes before the first instruction.
    pub fn begin_function(
        &mut self,
        out: &mut ByteString,
        module: &Module,
        subprogram: MetadataId,
    ) {
        let view = DI::new(module, subprogram);
        if let Some(unit) = view.node("unit")
            && !self.units.contains(&unit)
        {
            return;
        }
        let mut files = self.files.borrow_mut();
        let Some(index) = files.file_index(module, view.node("file")) else {
            return;
        };
        files.flush(out);
        writeln!(out, "\t.loc\t{index} {} 0", view.integer("scopeLine")).unwrap();
        self.rows += 1;
    }

    pub fn add_function(&mut self, function: DebugFunction) {
        self.functions.push(function);
    }

    // ------------------------------------------------------------ module

    /// Write the remaining `.file` directives and the debug sections.
    pub fn finish(&mut self, out: &mut ByteString, module: &Module, target: &dyn DebugTarget) {
        let units: Vec<MetadataId> = self
            .units
            .iter()
            .copied()
            .filter(|&u| {
                DI::new(module, u).keyword("emissionKind").as_deref() != Some("DebugDirectivesOnly")
            })
            .collect();
        let locations = global_locations(module);
        let mut builders: Vec<(UnitBuilder<'_, '_>, Vec<DebugFunction>)> = Vec::new();
        for &unit in &units {
            let view = DI::new(module, unit);
            let functions: Vec<DebugFunction> = self
                .functions
                .iter()
                .filter(|function| {
                    let own = DI::new(module, function.subprogram).node("unit");
                    own == Some(unit) || (units.len() == 1 && own.is_none())
                })
                .cloned()
                .collect();
            // As llc, a unit with neither code nor entities of its own is left out.
            if functions.is_empty()
                && !["enums", "retainedTypes", "globals", "imports", "macros"]
                    .iter()
                    .any(|name| !view.operands(name).is_empty())
            {
                continue;
            }
            let mut builder =
                UnitBuilder::new(module, unit, self.version, &self.files, target, &functions);
            for node in view.nodes("enums") {
                builder.type_die(Some(node));
            }
            for node in view.nodes("retainedTypes") {
                if is_kind(module, Some(node), K::Subprogram) {
                    builder.subprogram_die(node);
                } else {
                    builder.type_die(Some(node));
                }
            }
            for function in &functions {
                builder.add_function(function);
            }
            if !builder.minimal {
                for expression in view.nodes("globals") {
                    add_global(&mut builder, expression, &locations);
                }
                for node in view.nodes("imports") {
                    builder.imported_die(node);
                }
                // An import can make a subprogram with entities of its own.
                let mut index = 0;
                while let Some(&node) = builder.local_entities.get(index) {
                    if is_kind(module, Some(node), K::ImportedEntity) {
                        builder.imported_die(node);
                    } else {
                        add_global(&mut builder, node, &locations);
                    }
                    index += 1;
                }
                builder.finish();
            }
            builders.push((builder, functions));
        }
        let line_label = target.private_label("line_table_start0");
        let explicit = self.rows == 0 && !self.files.borrow().entries.is_empty();
        if !explicit {
            self.files.borrow_mut().flush(out);
        }
        writeln!(out, "{}\n{line_label}:", target.section("debug_line")).unwrap();
        if explicit {
            // Without a `.loc` neither assembler writes GNU as's table, so the file table is
            // written here, with no rows.
            self.files.borrow_mut().pending.clear();
            self.write_line_table(out, target);
        }
        self.has_line_table = self.rows != 0 || explicit;
        if builders.is_empty() {
            return;
        }
        if self.split_dwarf_file.is_some() {
            let mut split = Vec::new();
            for (index, (mut builder, functions)) in builders.into_iter().enumerate() {
                let tag = TAG.get(if self.version >= 5 {
                    "skeleton_unit"
                } else {
                    "compile_unit"
                });
                let skeleton = builder.tree.new_die(tag, None);
                let ranges = self.unit_attributes(
                    &mut builder,
                    &functions,
                    index,
                    &line_label,
                    target,
                    Some(skeleton),
                );
                split.push(SplitUnit {
                    dies: builder.tree,
                    skeleton,
                    unit: builder.die,
                    ranges,
                });
            }
            write_split_units(out, &mut split, self.version, target);
            return;
        }
        let mut encoded = Vec::new();
        for (index, (mut builder, functions)) in builders.into_iter().enumerate() {
            let ranges =
                self.unit_attributes(&mut builder, &functions, index, &line_label, target, None);
            encoded.push(EncodedUnit {
                dies: builder.tree,
                root: builder.die,
                ranges,
            });
        }
        write_units(out, &mut encoded, self.version, target);
    }

    /// A line table of the file table only, for a module without code: version 5
    /// (directories and files with path forms, and checksums) or 4.
    fn write_line_table(&self, out: &mut ByteString, target: &dyn DebugTarget) {
        let begin = target.private_label("line_table_begin0");
        let header = target.private_label("line_table_header0");
        let prologue = target.private_label("line_table_prologue0");
        let end = target.private_label("line_table_end0");
        let mut lines = vec![format!("\t.long\t{end}-{begin}\n"), format!("{begin}:\n")];
        lines.push(format!("\t.short\t{}\n", self.version));
        if self.version >= 5 {
            lines.push(format!("\t.byte\t{}\n\t.byte\t0\n", target.address_size()));
        }
        lines.push(format!("\t.long\t{prologue}-{header}\n{header}:\n"));
        // Instruction length, ops per instruction (4 and up), default is_stmt, line base,
        // line range, opcode base and its lengths.
        lines.push("\t.byte\t1\n\t.byte\t1\n\t.byte\t1\n\t.byte\t-5\n\t.byte\t14\n".into());
        lines.push("\t.byte\t13\n".into());
        for length in [0, 1, 1, 1, 1, 0, 0, 0, 1, 0, 0, 1] {
            lines.push(format!("\t.byte\t{length}\n"));
        }
        let mut entries = self.files.borrow().entries.clone();
        entries.sort();
        if self.version >= 5 {
            let mut directories: Vec<Vec<u8>> = Vec::new();
            for (_, directory, _, _) in &entries {
                if !directories.contains(directory) {
                    directories.push(directory.clone());
                }
            }
            // One format: DW_LNCT_path as DW_FORM_string.
            lines.push(format!("\t.byte\t1\n\t.uleb128\t{}\n", LNCT.get("path")));
            lines.push(format!("\t.uleb128\t{}\n", FORM.get("string")));
            lines.push(format!("\t.uleb128\t{}\n", directories.len()));
            for directory in &directories {
                lines.push(format!("\t.asciz\t{}\n", asm_string(directory)));
            }
            let checksums = entries
                .iter()
                .all(|(.., checksum)| checksum.as_deref().is_some_and(|c| !c.is_empty()));
            let mut formats = vec![
                (LNCT.get("path"), FORM.get("string")),
                (LNCT.get("directory_index"), FORM.get("udata")),
            ];
            if checksums {
                formats.push((LNCT.get("MD5"), FORM.get("data16")));
            }
            lines.push(format!("\t.byte\t{}\n", formats.len()));
            for (content, form) in formats {
                lines.push(format!("\t.uleb128\t{content}\n\t.uleb128\t{form}\n"));
            }
            lines.push(format!("\t.uleb128\t{}\n", entries.len()));
            for (_, directory, name, checksum) in &entries {
                lines.push(format!("\t.asciz\t{}\n", asm_string(name)));
                let position = directories.iter().position(|d| d == directory).unwrap();
                lines.push(format!("\t.uleb128\t{position}\n"));
                if checksums {
                    let digest = hex_bytes(checksum.as_deref().unwrap());
                    let digest: Vec<String> = digest.iter().map(u8::to_string).collect();
                    lines.push(format!("\t.byte\t{}\n", digest.join(", ")));
                }
            }
        } else {
            lines.push("\t.byte\t0\n".into());
            for (_, directory, name, _) in &entries {
                lines.push(format!(
                    "\t.asciz\t{}\n",
                    asm_string(&path(directory, name))
                ));
                lines.push("\t.uleb128\t0\n\t.uleb128\t0\n\t.uleb128\t0\n".into());
            }
            lines.push("\t.byte\t0\n".into());
        }
        lines.push(format!("{prologue}:\n{end}:\n"));
        for line in lines {
            out.push_str(&line);
        }
    }

    fn unit_attributes(
        &self,
        builder: &mut UnitBuilder<'_, '_>,
        functions: &[DebugFunction],
        index: usize,
        line_label: &str,
        target: &dyn DebugTarget,
        skeleton: Option<usize>,
    ) -> Option<Vec<(String, String)>> {
        // Those attributes that say where the unit's code and line table are go to `skeleton`
        // if there is one, as llc does: the full unit gets no line table, comp_dir or ranges.
        let mut die = builder.die;
        let module = builder.module;
        let view = DI::new(module, builder.unit);
        let file = view.node("file").map(|f| DI::new(module, f));
        let tree = &mut builder.tree;
        tree.add(
            die,
            AT.get("producer"),
            Value::String(producer(view.string("producer"))),
        );
        if builder.language != 0 {
            tree.add(
                die,
                AT.get("language"),
                Value::constant_form(i128::from(builder.language), "data2"),
            );
        }
        if let Some(file) = file
            && !file.string("filename").is_empty()
        {
            tree.add(
                die,
                AT.get("name"),
                Value::String(file.string("filename").to_vec()),
            );
        }
        let dwo_name = AT.get(if self.version >= 5 {
            "dwo_name"
        } else {
            "GNU_dwo_name"
        });
        if let Some(skeleton) = skeleton {
            let name = self.split_dwarf_file.clone().expect("split DWARF");
            tree.add(die, dwo_name, Value::String(name));
            die = skeleton;
        }
        if self.has_line_table {
            tree.add(
                die,
                AT.get("stmt_list"),
                Value::SectionOffset(line_label.to_string()),
            );
        }
        if let Some(file) = file
            && !file.string("directory").is_empty()
        {
            tree.add(
                die,
                AT.get("comp_dir"),
                Value::String(file.string("directory").to_vec()),
            );
        }
        if skeleton.is_some() {
            let name = self.split_dwarf_file.clone().expect("split DWARF");
            tree.add(die, dwo_name, Value::String(name));
        }
        if functions.is_empty() {
            return None;
        }
        let positions: Vec<usize> = functions.iter().map(|f| f.number).collect();
        let contiguous = positions
            .iter()
            .enumerate()
            .all(|(offset, &position)| position == positions[0] + offset);
        let first_section = &functions[0].section;
        if contiguous && functions.iter().all(|f| &f.section == first_section) {
            tree.add(
                die,
                AT.get("low_pc"),
                Value::Address(functions[0].begin.as_str().into()),
            );
            tree.add(
                die,
                AT.get("high_pc"),
                Value::Length {
                    end: functions.last().unwrap().end.clone(),
                    begin: functions[0].begin.clone(),
                },
            );
            return None;
        }
        tree.add(die, AT.get("low_pc"), Value::Address("0".into()));
        tree.add(
            die,
            AT.get("ranges"),
            Value::SectionOffset(ranges_label(target, index)),
        );
        // A function that follows the last one in its section extends its range, as llc's
        // addRange() does.
        let mut ranges: Vec<(String, String)> = Vec::new();
        let mut previous: Option<(usize, &[u8])> = None;
        for (&position, function) in positions.iter().zip(functions) {
            if previous == Some((position.wrapping_sub(1), function.section.as_bytes())) {
                ranges.last_mut().unwrap().1 = function.end.clone();
            } else {
                ranges.push((function.begin.clone(), function.end.clone()));
            }
            previous = Some((position, function.section.as_bytes()));
        }
        Some(ranges)
    }
}

/// The unit's producer: the front end's, which debuggers parse to work around a compiler's known
/// quirks, followed by this code generator (Python `_producer`).
fn producer(frontend: &[u8]) -> Vec<u8> {
    let ident = crate::version::IDENT.as_bytes();
    if frontend.is_empty() {
        return ident.to_vec();
    }
    [frontend, b" (", ident, b")"].concat()
}

fn path(directory: &[u8], filename: &[u8]) -> Vec<u8> {
    if directory.is_empty() || filename.starts_with(b"/") {
        return filename.to_vec();
    }
    let mut directory = directory;
    while let Some(rest) = directory.strip_suffix(b"/") {
        directory = rest;
    }
    [directory, b"/", filename].concat()
}

/// The metadata the writer may reach: the numbered nodes, the named metadata's operands, the
/// `!dbg` of globals and functions, and the inline nodes the debug records of a function with
/// a subprogram name (Python's `_debug_roots`).
fn debug_roots(module: &Module) -> Vec<MetadataId> {
    let mut roots: Vec<MetadataId> = module
        .metadata_nodes()
        .filter(|(_, node)| node.number.is_some())
        .map(|(id, _)| id)
        .collect();
    for (_, named) in module.named_metadata_entries() {
        roots.extend(named.operands.iter().copied());
    }
    let dbg = |attachments: &[crate::llvm_ir::MetadataAttachment]| -> Vec<MetadataId> {
        attachments
            .iter()
            .filter(|a| a.kind == MD_DBG)
            .map(|a| a.node)
            .collect()
    };
    for (_, global) in module.globals() {
        roots.extend(dbg(global.metadata()));
    }
    for (_, function) in module.functions() {
        roots.extend(dbg(function.metadata()));
    }
    // The writer also uses parameters named by debug records, which may spell a variable's
    // metadata inline rather than by number.
    for (id, function) in module.functions() {
        if dbg(function.metadata()).is_empty() {
            continue;
        }
        let Ok(items) = crate::isel::debug_records::debug_items(module, id) else {
            continue;
        };
        for item in items {
            let operands = match item {
                crate::llvm_ir::BlockItem::DebugRecord(record) => module
                    .debug_record(record)
                    .map(|r| r.operands().to_vec())
                    .unwrap_or_default(),
                crate::llvm_ir::BlockItem::Instruction(instruction) => module
                    .instruction(instruction)
                    .map(|i| i.operands().to_vec())
                    .unwrap_or_default(),
            };
            for operand in operands {
                if let Some(node) = crate::isel::debug_records::metadata_operand(module, operand)
                    && module
                        .metadata_node(node)
                        .is_ok_and(|node| node.number.is_none())
                {
                    roots.push(node);
                }
            }
        }
    }
    roots
}

/// Whether every `DIFile` the writer may reach has an MD5 checksum (Python's `_debug_files`
/// under `_md5`), after checking the checksum of each.
pub fn all_debug_files_md5(module: &Module) -> Result<bool, UnsupportedDebugInfoError> {
    let mut all = true;
    for root in debug_roots(module) {
        let mut pending = vec![root];
        while let Some(node) = pending.pop() {
            let Some(data) = module
                .metadata_node(node)
                .ok()
                .and_then(|n| n.data.as_ref())
            else {
                continue;
            };
            let children: Vec<&crate::llvm_ir::MetadataValue> = match data {
                crate::llvm_ir::MetadataNodeData::Specialized { kind, fields } => {
                    if *kind == K::File {
                        if md5(module, Some(node))?.is_none() {
                            all = false;
                        }
                        continue;
                    }
                    fields.iter().map(|(_, value)| value).collect()
                }
                crate::llvm_ir::MetadataNodeData::Tuple { operands } => operands.iter().collect(),
            };
            // Every numbered child is visited as a root, including cycles.
            for child in children {
                if let crate::llvm_ir::MetadataValue::Node(child) = child
                    && module
                        .metadata_node(*child)
                        .is_ok_and(|node| node.number.is_none())
                {
                    pending.push(*child);
                }
            }
        }
    }
    Ok(all)
}

/// Check a `DIFile`'s checksum, and return it if it can be written as MD5.
fn md5(
    module: &Module,
    file: Option<MetadataId>,
) -> Result<Option<String>, UnsupportedDebugInfoError> {
    let Some(file) = file else {
        return Ok(None);
    };
    let view = DI::new(module, file);
    if view.field("checksumkind").is_none() && view.field("checksum").is_none() {
        return Ok(None);
    }
    let kind = view.keyword("checksumkind");
    let checksum = view.string("checksum");
    let length = match kind.as_deref() {
        Some("CSK_MD5") => Some(32),
        Some("CSK_SHA1") => Some(40),
        Some("CSK_SHA256") => Some(64),
        _ => None,
    };
    if Some(checksum.len()) != length || !checksum.iter().all(u8::is_ascii_hexdigit) {
        return Err(UnsupportedDebugInfoError("invalid checksum".into()));
    }
    Ok((kind.as_deref() == Some("CSK_MD5"))
        .then(|| String::from_utf8(checksum.to_vec()).expect("hex digits")))
}

fn hex_bytes(text: &str) -> Vec<u8> {
    (0..text.len() / 2)
        .map(|i| u8::from_str_radix(&text[2 * i..2 * i + 2], 16).expect("a hex checksum"))
        .collect()
}

/// The variable of a `DIGlobalVariableExpression` that the unit or a function lists, where the
/// module's globals hold it.
fn add_global(builder: &mut UnitBuilder<'_, '_>, expression: MetadataId, locations: &Locations) {
    let module = builder.module;
    let Some(variable) = DI::new(module, expression).node("var") else {
        return;
    };
    let mut found = locations.get(&variable).cloned().unwrap_or_default();
    let own = DI::new(module, expression).node("expr");
    if found.is_empty() || is_constant_expression(module, own) {
        found.push((None, own));
    }
    builder.global_die(variable, &found);
}

fn is_constant_expression(module: &Module, expression: Option<MetadataId>) -> bool {
    expression_operations(module, expression).is_some_and(|operations| is_constant(&operations))
}

type Locations = HashMap<MetadataId, Vec<(Option<GlobalId>, Option<MetadataId>)>>;

/// For each `DIGlobalVariable`, the globals that carry it as `!dbg` with their expressions.
fn global_locations(module: &Module) -> Locations {
    let mut result: Locations = HashMap::default();
    for (id, global) in module.globals() {
        for attachment in global.metadata() {
            if attachment.kind != MD_DBG
                || !is_kind(module, Some(attachment.node), K::GlobalVariableExpression)
            {
                continue;
            }
            let view = DI::new(module, attachment.node);
            if let Some(variable) = view.node("var") {
                result
                    .entry(variable)
                    .or_default()
                    .push((Some(id), view.node("expr")));
            }
        }
    }
    result
}
