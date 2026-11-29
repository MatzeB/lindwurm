//! `x86_emit_function` and the module writer: the assembly text (Python `x86/emit.py`,
//! `x86/emit_data.py`, `x86/unwind.py`, `x86/lsda.py` and the module part of `cg_test.py`).
//!
//! * `format`: the object formats (ELF, Mach-O, COFF), symbol names, directives.
//! * `function`: one function's assembly.
//! * `data`: globals, constants and the exception data of the module.
//! * `unwind`, `lsda`: CFI rows and exception tables.

pub mod data;
pub mod format;
pub mod fp80;
pub mod function;
pub mod lsda;
pub mod unwind;

use crate::mir::Module;
use crate::x86::policy::X86Policy;

/// What the writer keeps between the functions of a module (Python's `CGContext` parts for
/// assembly): the text so far, the function number, symbol names.
#[derive(Default)]
pub struct AsmWriter {
    pub out: String,
    pub function_number: usize,
    /// The number of each of the module's functions among all of its definitions.
    pub numbers: Vec<usize>,
    /// Where the output of each function, and with `None` the module's, starts in `out`.
    pub marks: Vec<(Option<String>, usize)>,
    /// The assembly symbols of the module's globals; a function's constant pool adds its own.
    pub global_names: data::GlobalNames,
    /// What the exception tables of the functions so far refer to through indirections.
    pub exceptions: lsda::ModuleExceptions,
    /// `--asm=body`: leave out the lines that frame a function's assembly.
    pub asm_body: bool,
    /// The module's data parsed from its `data` blocks, for a module without `data`.
    pub data_ir: Option<crate::llvm_ir::Module>,
    /// Input was LLVM IR: Python's driver then takes the functions it has compiled for
    /// undefined (their blocks are consumed), so their declarations' directives follow the module.
    pub llvm_input: bool,
    /// The functions emitted so far.
    pub compiled: crate::hash::HashSet<String>,
    /// The module's debug information, whose sections follow its globals (ELF only).
    pub debug: Option<crate::debuginfo::module::ModuleDebug>,
    /// Why the module's debug information cannot be written, such as DWARF 3.
    pub debug_error: Option<String>,
    /// `--no-fp80-stack-regions` makes it false: no shared extended values kept on the x87 stack.
    pub fp80_stack_regions: bool,
}

impl AsmWriter {
    pub fn new(module: &Module) -> Self {
        let mut writer = Self {
            fp80_stack_regions: true,
            ..Self::default()
        };
        if module.data.is_none() && !module.data_blocks.is_empty() {
            let text: Vec<&str> = module.data_blocks.iter().map(|b| b.text.as_str()).collect();
            writer.data_ir = crate::llvm_parse::parse_module_unverified_with_options(
                &text.join("\n"),
                crate::llvm_parse::ParseOptions {
                    detached_block_labels: true,
                    ..Default::default()
                },
            )
            .ok();
        }
        if let Some(ir) = module.data.as_ref().or(writer.data_ir.as_ref()) {
            let object_format = crate::x86::policy::module_object_format(&module.target.triple);
            if let Ok(format) = format::assembly_format(object_format) {
                writer.global_names = data::GlobalNames::new(ir, format);
            }
            if object_format == crate::x86::policy::ObjectFormat::Elf {
                match crate::debuginfo::module::ModuleDebug::create(ir) {
                    Ok(debug) => writer.debug = debug,
                    Err(error) => writer.debug_error = Some(error.0),
                }
            }
        }
        writer
    }
}

/// The lines that frame a function's assembly, which `--asm=body` leaves out: its section, symbol
/// and alignment directives, not the indented ones that align blocks (Python `_FRAME_LINE`).
fn is_frame_line(line: &str) -> bool {
    let word = |c: char| c.is_alphanumeric() || c == '_';
    let Some(rest) = line.strip_prefix('.') else {
        return false;
    };
    for keyword in ["text", "globl", "p2align", "type", "size"] {
        if let Some(after) = rest.strip_prefix(keyword)
            && !after.chars().next().is_some_and(word)
        {
            return true;
        }
    }
    if let Some(rest) = line.strip_prefix(".Lfunc_end") {
        let digits = rest.bytes().take_while(u8::is_ascii_digit).count();
        return digits > 0 && matches!(&rest[digits..], ":" | ":\n");
    }
    false
}

/// The view `--asm=body` gives of the output `text` and its `marks` (Python `asm_body`): each
/// function's part without the lines that frame it. What comes before the first mark and the
/// module's part stay whole.
pub fn asm_body_view(
    text: &str,
    marks: &[(Option<String>, usize)],
) -> (String, Vec<(Option<String>, usize)>) {
    let Some(&(_, first)) = marks.first() else {
        return (text.to_string(), marks.to_vec());
    };
    let mut out = text[..first].to_string();
    let mut viewed = Vec::new();
    for (index, (name, start)) in marks.iter().enumerate() {
        let end = marks.get(index + 1).map_or(text.len(), |m| m.1);
        viewed.push((name.clone(), out.len()));
        let part = &text[*start..end];
        if name.is_some() {
            out.extend(
                part.split_inclusive('\n')
                    .filter(|line| !is_frame_line(line)),
            );
        } else {
            out.push_str(part);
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
    writer.compiled.insert(module.functions[index].name.clone());
    // MIR-owned pool entries are named and emitted with their function; those the final code
    // still reads: passes after selection remove loads that became dead.
    {
        let Module {
            contexts,
            functions,
            ..
        } = &mut *module;
        let context = &mut contexts[index];
        data::prune_constant_pool(context, &mut functions[index]);
    }
    let policy = X86Policy::for_function(module, index)?;
    let format = format::assembly_format(policy.object_format)?;
    if let Some(pool) = module.functions[index].constant_pool.as_deref() {
        data::name_constant_pool(pool, &mut writer.global_names.symbols, format)?;
    }
    // The pool's symbols are named before the code refers to them, its text follows the code.
    let mut pool_text = String::new();
    if let Some(pool) = module.functions[index].constant_pool.as_deref() {
        let layout = crate::isel::rewrite::module_layout(&module.target, module.data.as_ref());
        data::emit_constant_pool(
            &mut pool_text,
            pool,
            &mut writer.global_names.symbols,
            format,
            &layout,
        )?;
    }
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
        },
    )?;
    text.push_str(&pool_text);
    if writer.asm_body {
        text = text
            .split_inclusive('\n')
            .filter(|line| !is_frame_line(line))
            .collect();
    }
    writer
        .marks
        .push((Some(module.functions[index].name.clone()), writer.out.len()));
    writer.out.push_str(&text);
    Ok(())
}

/// What follows the functions: exception data, globals, declarations' directives and the footer
/// (Python `_emit_module`).
pub fn finish_module(module: &Module, writer: &mut AsmWriter) -> Result<(), String> {
    let format = format::assembly_format(crate::x86::policy::module_object_format(
        &module.target.triple,
    ))?;
    writer.marks.push((None, writer.out.len()));
    if format.eh_stubs {
        let names = &writer.global_names.symbols;
        lsda::write_module_exception_data(
            &mut writer.out,
            &writer.exceptions,
            &|name| names.symbol_name(format, name),
            &|name| format.private_label(name),
        );
    }
    let Some(ir) = module.data.as_ref().or(writer.data_ir.as_ref()) else {
        writer.out.push_str(format.module_footer);
        return Ok(());
    };
    let layout = crate::isel::rewrite::module_layout(&module.target, Some(ir));
    // The functions the module only declares: those that no function of it defines.
    let defined: crate::hash::HashSet<&str> = module
        .functions
        .iter()
        .map(|f| f.name.as_str())
        .filter(|name| !(writer.llvm_input && writer.compiled.contains(*name)))
        .collect();
    let declarations: Vec<_> = ir
        .functions()
        .filter(|(_, f)| {
            let consumed = writer.llvm_input
                && ir
                    .name(f.value)
                    .ok()
                    .flatten()
                    .is_some_and(|n| writer.compiled.contains(n));
            (f.declaration || consumed)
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
    )?;
    if let Some(debug) = &mut writer.debug {
        let target = crate::x86::debug_info::X86DebugTarget {
            symbols: &writer.global_names.symbols.names,
        };
        debug.finish(&mut writer.out, ir, &target);
    }
    Ok(())
}
