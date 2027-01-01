//! `x86_emit_function` and the module writer: the assembly text (Python `x86/emit.py`,
//! `asm_emit/data.py`, `x86/unwind.py`, `asm_emit/lsda.py` and the module part of `cg_test.py`).
//!
//! * `asm_emit::format`: the object formats (ELF, Mach-O, COFF), symbol names, directives.
//! * `function`: one function's assembly.
//! * `asm_emit::data`: globals, constants and the exception data of the module.
//! * `unwind`, `asm_emit::lsda`: CFI rows and exception tables.

use crate::asm_emit::data;
use crate::asm_emit::format::emit_module_footer;
use crate::asm_emit::format::{AssemblyFormat, ELF, MACHO};
use crate::x86::policy::ObjectFormat;
pub mod fp80;
pub mod function;
use crate::asm_emit::lsda::{self, LsdaFormat};
pub mod unwind;

use crate::bytes::ByteString;
use crate::mir::Module;
use crate::x86::policy::X86Policy;

fn lsda_format(object_format: ObjectFormat) -> LsdaFormat {
    match object_format {
        ObjectFormat::Elf => LsdaFormat {
            section: ".section\t.gcc_except_table,\"a\",@progbits",
            encoding: 0x1B,
            indirect: 0x9B,
            got_entry: None,
        },
        ObjectFormat::MachO => LsdaFormat {
            section: ".section\t__TEXT,__gcc_except_tab",
            encoding: 0x10,
            indirect: 0x9B,
            got_entry: Some(|out, symbol, _field| {
                crate::bwrite!(out, "\t.long\t{}@GOTPCREL+4\n", symbol)
            }),
        },
        ObjectFormat::Coff => unreachable!("assembly_format rejects COFF"),
    }
}

/// What the writer keeps between the functions of a module (Python's `CGContext` parts for
/// assembly): the text so far, the function number, symbol names.
#[derive(Default)]
pub struct AsmWriter {
    pub out: ByteString,
    pub function_number: usize,
    /// The number of each of the module's functions among all of its definitions.
    pub numbers: Vec<usize>,
    /// Where the output of each function, and with `None` the module's, starts in `out`.
    pub marks: Vec<(Option<ByteString>, usize)>,
    /// The assembly symbols of the module's globals; a function's constant pool adds its own.
    pub global_names: data::GlobalNames,
    /// What the exception tables of the functions so far refer to through indirections.
    pub exceptions: crate::asm_emit::lsda::ModuleExceptions,
    /// `--asm=body`: leave out the lines that frame a function's assembly.
    pub asm_body: bool,
    /// The module's data parsed from its `data` blocks, for a module without `data`.
    pub data_ir: Option<crate::llvm_ir::Module>,
    /// The module's debug information, whose sections follow its globals (ELF only).
    pub debug: Option<crate::debuginfo::module::ModuleDebug>,
    /// Why the module's debug information cannot be written, such as DWARF 3.
    pub debug_error: Option<String>,
    /// `--no-fp80-stack-regions` makes it false: no shared extended values kept on the x87 stack.
    pub fp80_stack_regions: bool,
    /// Whether a function has been written, and with it the module's file-scope assembly.
    pub emitted: bool,
    /// The ELF section layout of `-function-sections` and its relatives, when one is asked for.
    pub sections: Option<crate::asm_emit::elf_sections::ElfSections>,
    /// `-stack-size-section`: the stack-size records.
    pub stack_sizes: Option<crate::asm_emit::stack_metadata::StackSizeSections>,
    /// `-stack-usage-file`: the rows of the `.su` file, one per emitted function.
    pub stack_usage: Option<ByteString>,
    /// The input's path as given, which a `.su` row names without debug information.
    pub input_name: ByteString,
    /// `-use-ctors`: constructors and destructors in `.ctors` and `.dtors`.
    pub use_ctors: bool,
    /// `-x86-asm-syntax=intel`: the preamble selects AT&T for the generated code, and the
    /// module asm stays in Intel syntax.
    pub intel_asm: bool,
    /// `-addrsig`: the address-significant symbols, by LLVM name, written at the module's end.
    pub addrsig: Option<Vec<ByteString>>,
}

impl AsmWriter {
    pub fn new(module: &Module) -> Self {
        Self::with_split_dwarf(module, None)
    }

    /// A writer whose debug information is split DWARF when `split_dwarf_file` names the `.dwo`
    /// file the skeleton records.
    pub fn with_split_dwarf(module: &Module, split_dwarf_file: Option<&str>) -> Self {
        let mut writer = Self {
            fp80_stack_regions: true,
            ..Self::default()
        };
        if module.data.is_none() && !module.data_blocks.is_empty() {
            let text: Vec<&str> = module.data_blocks.iter().map(|b| b.text.as_str()).collect();
            writer.data_ir = crate::llvm_parse::parse_module_unverified_with_options(
                text.join("\n"),
                crate::llvm_parse::ParseOptions {
                    detached_block_labels: true,
                    ..Default::default()
                },
            )
            .ok();
        }
        if let Some(ir) = module.data.as_ref().or(writer.data_ir.as_ref()) {
            let object_format = crate::x86::policy::module_object_format(&module.target.triple);
            if let Ok(format) = assembly_format(object_format) {
                writer.global_names = data::GlobalNames::new(ir, format);
            }
            let units = crate::debuginfo::metadata::emitted_units(ir);
            if !units.is_empty()
                && crate::x86::debug_info::debug_target(
                    &writer.global_names.symbols.names,
                    object_format,
                )
                .is_some()
            {
                let split = split_dwarf_file.map(|name| name.as_bytes().to_vec());
                match crate::debuginfo::module::ModuleDebug::new(
                    ir,
                    units,
                    split,
                    module.debug_files_md5.clone(),
                ) {
                    Ok(debug) => writer.debug = Some(debug),
                    Err(error) => writer.debug_error = Some(error.0),
                }
            }
        }
        writer
    }
}

/// The lines that frame a function's assembly, which `--asm=body` leaves out: its section, symbol
/// and alignment directives, not the indented ones that align blocks (Python `_FRAME_LINE`).
fn is_frame_line(line: &[u8]) -> bool {
    // A character of a word; a byte that is no UTF-8 is none (Python's surrogate).
    let word = |after: &[u8]| {
        after
            .utf8_chunks()
            .next()
            .and_then(|chunk| chunk.valid().chars().next())
            .is_some_and(|c| c.is_alphanumeric() || c == '_')
    };
    let Some(rest) = line.strip_prefix(b".") else {
        return false;
    };
    for keyword in ["text", "globl", "p2align", "type", "size"] {
        if let Some(after) = rest.strip_prefix(keyword.as_bytes())
            && !word(after)
        {
            return true;
        }
    }
    if let Some(rest) = line.strip_prefix(b".Lfunc_end") {
        let digits = rest.iter().take_while(|c| c.is_ascii_digit()).count();
        return digits > 0 && matches!(&rest[digits..], b":" | b":\n");
    }
    false
}

/// The view `--asm=body` gives of the output `text` and its `marks` (Python `asm_body`): each
/// function's part without the lines that frame it. What comes before the first mark and the
/// module's part stay whole.
pub fn asm_body_view(
    text: &[u8],
    marks: &[(Option<ByteString>, usize)],
) -> (ByteString, Vec<(Option<ByteString>, usize)>) {
    let Some(&(_, first)) = marks.first() else {
        return (text.into(), marks.to_vec());
    };
    let mut out = ByteString::from(&text[..first]);
    let mut viewed = Vec::new();
    for (index, (name, start)) in marks.iter().enumerate() {
        let end = marks.get(index + 1).map_or(text.len(), |m| m.1);
        viewed.push((name.clone(), out.len()));
        let part = &text[*start..end];
        if name.is_some() {
            for line in part.split_inclusive(|&c| c == b'\n') {
                if !is_frame_line(line) {
                    out.push_bytes(line);
                }
            }
        } else {
            out.push_bytes(part);
        }
    }
    (out, viewed)
}

/// The assembly of function `index` of `module`, once its passes have run (Python `_emit_function`).
pub fn emit_function(
    module: &mut Module,
    index: usize,
    writer: &mut AsmWriter,
) -> Result<(), String> {
    writer.function_number = writer.numbers.get(index).copied().unwrap_or(index);
    // MIR-owned pool entries are named and emitted with their function; those the final code
    // still reads: passes after selection remove loads that became dead.
    {
        let Module {
            contexts,
            functions,
            ..
        } = &mut *module;
        let context = &mut contexts[index];
        prune_constant_pool(context, &mut functions[index]);
    }
    let policy = X86Policy::for_function(module, index)?;
    let object_format = crate::x86::policy::module_object_format(&module.target.triple);
    let format = assembly_format(object_format)?;
    if let Some(pool) = module.functions[index].constant_pool.as_deref() {
        data::name_constant_pool(pool, &mut writer.global_names.symbols, format)?;
    }
    // The pool's symbols are named before the code refers to them, its text follows the code.
    let mut text = function::emit_function_text(
        module,
        index,
        &policy,
        function::FunctionContext {
            symbols: &writer.global_names.symbols,
            exceptions: &mut writer.exceptions,
            function_number: writer.function_number,
            debug: writer.debug.as_mut(),
            data: module.data.as_ref().or(writer.data_ir.as_ref()),
            fp80_stack_regions: writer.fp80_stack_regions,
            sections: writer.sections.as_mut(),
            stack_sizes: writer.stack_sizes.as_mut(),
        },
    )?;
    if let Some(rows) = &mut writer.stack_usage {
        rows.push_bytes(&crate::asm_emit::stack_metadata::stack_usage_entry(
            &module.functions[index],
            module.data.as_ref().or(writer.data_ir.as_ref()),
            &writer.input_name,
        ));
    }
    if let Some(warning) = crate::asm_emit::stack_metadata::stack_size_warning(
        &module.functions[index],
        module.data.as_ref().or(writer.data_ir.as_ref()),
        policy.warn_stack_size,
    ) {
        eprintln!("{warning}");
    }
    if let Some(pool) = module.functions[index].constant_pool.as_deref() {
        let layout = crate::isel::rewrite::module_layout(&module.target, module.data.as_ref());
        // With the ELF section layout, the entries follow the function's sections.
        let pool_function = writer.sections.as_ref().and_then(|_| {
            let data = module.data.as_ref().or(writer.data_ir.as_ref())?;
            let name = &module.functions[index].name;
            let value = data.named_global(name)?;
            let crate::llvm_ir::ValueKind::Function(id) = data.value(value).ok()?.kind else {
                return None;
            };
            let properties = data.function(id).ok()?.properties();
            Some(crate::asm_emit::elf_sections::PoolFunction {
                symbol: crate::asm_emit::elf_sections::SectionSymbol {
                    name: name.clone(),
                    linkage: properties.linkage,
                },
                comdat: crate::asm_emit::elf_sections::SectionComdat::of(data, properties.comdat),
            })
        });
        data::emit_constant_pool(
            &mut text,
            pool,
            &mut writer.global_names.symbols,
            format,
            &layout,
            writer.sections.as_mut(),
            pool_function.as_ref(),
        )?;
    }
    if writer.asm_body {
        let mut body = ByteString::with_capacity(text.len());
        for line in text.split_inclusive(|&c| c == b'\n') {
            if !is_frame_line(line) {
                body.push_bytes(line);
            }
        }
        text = body;
    }
    if !writer.emitted {
        emit_module_preamble(
            &mut writer.out,
            module.data.as_ref().or(writer.data_ir.as_ref()),
            writer.intel_asm,
        );
    }
    writer
        .marks
        .push((Some(module.functions[index].name.clone()), writer.out.len()));
    writer.out.push_bytes(&text);
    writer.emitted = true;
    Ok(())
}

/// The dialect of the generated code and the module's file-scope assembler text, written before
/// any generated function (Python `x86_emit_module_preamble`).
pub fn emit_module_preamble(
    out: &mut ByteString,
    module: Option<&crate::llvm_ir::Module>,
    intel: bool,
) {
    if intel {
        out.push_str("\t.att_syntax prefix\n");
    }
    let Some(module) = module.filter(|m| !m.module_asm().is_empty()) else {
        return;
    };
    out.push_str("\t.text\n\t#APP\n");
    if intel {
        out.push_str("\t.intel_syntax noprefix\n");
    }
    // LLVM uses each fragment's target_cpu/target_features for its integrated assembler, with
    // no X86 feature directives in textual output. As with llc -no-integrated-as, the
    // downstream assembler reads the fragments.
    for fragment in module.module_asm() {
        out.push_bytes(fragment);
        if !fragment.ends_with(b"\n") {
            out.push_str("\n");
        }
    }
    out.push_str("\t#NO_APP\n");
    out.push_str(if intel {
        "\t.att_syntax prefix\n"
    } else {
        "\t.att_syntax\n"
    });
    out.push_str("\t.text\n");
}

/// What follows the functions: exception data, globals, declarations' directives and the footer
/// (Python `_emit_module`).
pub fn finish_module(module: &Module, writer: &mut AsmWriter) -> Result<(), String> {
    let object_format = crate::x86::policy::module_object_format(&module.target.triple);
    let format = assembly_format(object_format)?;
    if !writer.emitted {
        emit_module_preamble(
            &mut writer.out,
            module.data.as_ref().or(writer.data_ir.as_ref()),
            writer.intel_asm,
        );
    }
    writer.marks.push((None, writer.out.len()));
    if lsda_format(object_format).stubs() {
        let names = &writer.global_names.symbols;
        lsda::write_module_exception_data(
            &mut writer.out,
            &writer.exceptions,
            &|name| names.symbol_name(format, name),
            &|name| format.private_symbol(name),
        );
    }
    let Some(ir) = module.data.as_ref().or(writer.data_ir.as_ref()) else {
        emit_module_footer(&mut writer.out, format, None);
        return Ok(());
    };
    let layout = crate::isel::rewrite::module_layout(&module.target, Some(ir));
    // The functions the module only declares: those that no function of it defines.
    let defined: crate::hash::HashSet<&[u8]> =
        module.functions.iter().map(|f| f.name.as_bytes()).collect();
    let declarations: Vec<_> = ir
        .functions()
        .filter(|(_, f)| {
            f.declaration
                && !ir
                    .name(f.value)
                    .ok()
                    .flatten()
                    .is_some_and(|n| defined.contains(n))
        })
        .map(|(id, _)| id)
        .collect();
    data::emit_globals(
        &mut writer.out,
        ir,
        &writer.global_names,
        format,
        &layout,
        &declarations,
        true,
        writer.sections.as_mut(),
        None,
        writer.use_ctors,
    )?;
    if let Some(debug) = &mut writer.debug {
        let target =
            crate::x86::debug_info::debug_target(&writer.global_names.symbols.names, object_format)
                .expect("debug writer has a target");
        debug.finish(&mut writer.out, ir, &target);
    }
    if let Some(names) = &writer.addrsig {
        writer.out.push_str("\t.addrsig\n");
        for name in names {
            let symbol = writer.global_names.symbols.names.get(name).ok_or_else(|| {
                format!(
                    "address-significant symbol @{} is not in the module",
                    name.escaped()
                )
            })?;
            writer.out.push_str("\t.addrsig_sym ");
            writer.out.push_bytes(symbol);
            writer.out.push('\n');
        }
    }
    Ok(())
}

pub fn assembly_format(object_format: ObjectFormat) -> Result<&'static AssemblyFormat, String> {
    match object_format {
        ObjectFormat::Elf => Ok(&ELF),
        ObjectFormat::MachO => Ok(&MACHO),
        ObjectFormat::Coff => Err("x86 emission does not support coff".into()),
    }
}

/// Drop the pool entries no final address of the function refers to (Python
/// `prune_constant_pool`).
pub fn prune_constant_pool(context: &crate::mir::Context, function: &mut crate::mir::MIFunction) {
    use crate::hash::HashSet;
    use crate::mir::OperationProperties;
    use crate::x86::operands::{AddressTarget, PropValue};
    let Some(pool) = function.constant_pool.clone() else {
        return;
    };
    let mut symbols: HashSet<ByteString> = HashSet::default();
    for &block in function.blocks(context) {
        for &operation in context.block(block).operations() {
            let Some(properties) = context.properties::<OperationProperties>(operation) else {
                continue;
            };
            for value in properties.fields() {
                let constant = match value {
                    PropValue::Asm(asm) => {
                        for entry in &asm.entries {
                            if let Some(a) = &entry.address
                                && let Some(c) = &a.address
                                && let AddressTarget::Symbol(name) = &c.target
                            {
                                symbols.insert(name.clone());
                            }
                        }
                        continue;
                    }
                    PropValue::Mem(address) => address.address.as_ref(),
                    PropValue::Address(constant) => Some(constant),
                    _ => None,
                };
                if let Some(constant) = constant
                    && let AddressTarget::Symbol(name) = &constant.target
                {
                    symbols.insert(name.clone());
                }
            }
        }
    }
    let kept: Vec<&str> = pool
        .lines()
        .filter(|line| {
            let Some(rest) = line.trim_start().strip_prefix('@') else {
                // The indentation in front of the closing brace of a parsed pool is no entry.
                return !line.trim().is_empty();
            };
            let name = match rest.strip_prefix('"') {
                Some(quoted) => quoted.split('"').next().unwrap_or(""),
                None => rest.split([' ', '=']).next().unwrap_or(""),
            };
            symbols.contains(name.as_bytes())
        })
        .collect();
    function.constant_pool = if kept.is_empty() {
        None
    } else {
        Some(kept.join("\n"))
    };
}
