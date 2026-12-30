//! Write the x86 exception tables and module references.
use crate::asm_emit::lsda::{CallSite, LsdaPlan, ModuleExceptions};
use crate::bytes::{ByteString, Raw};
use crate::{bformat, bwrite};
use std::fmt::Write;

// DW_EH_PE_indirect | DW_EH_PE_pcrel | DW_EH_PE_sdata4.
const INDIRECT_PCREL_SDATA4: u32 = 0x9B;
const OMIT: u32 = 0xFF;
const ULEB128: u32 = 0x01;

pub fn stub_name(type_info: &[u8], private_label: &dyn Fn(&[u8]) -> ByteString) -> ByteString {
    private_label(&bformat!("{}.DW.stub", Raw(type_info)))
}

pub fn personality_reference(personality: &[u8]) -> ByteString {
    bformat!("DW.ref.{}", Raw(personality))
}

/// The LSDA `.Lexception<number>` of a function whose code starts at the label `function_begin`.
/// `symbol` maps an IR symbol to its assembly name, `private_label` makes a private label,
/// `section` is the section directive line (no newline, no tab; `.section\t...`). `stubs` is the
/// format's `eh_stubs`. The type infos reached through stubs are added to `module`.
#[allow(clippy::too_many_arguments)]
pub fn write_lsda(
    out: &mut ByteString,
    plan: &LsdaPlan,
    call_sites: &[CallSite],
    number: usize,
    function_begin: &str,
    symbol: &dyn Fn(&[u8]) -> ByteString,
    private_label: &dyn Fn(&[u8]) -> ByteString,
    section: &[u8],
    module: &mut ModuleExceptions,
    stubs: bool,
) {
    let table = &plan.table;
    let infos = &plan.type_infos;
    let has_types = !infos.is_empty() || !table.filters.is_empty();
    let label = private_label(format!("exception{number}").as_bytes());
    let ttbase = private_label(format!("ttbase{number}").as_bytes());
    let ttbase_reference = private_label(format!("ttbaseref{number}").as_bytes());
    let cst_begin = private_label(format!("cst_begin{number}").as_bytes());
    let cst_end = private_label(format!("cst_end{number}").as_bytes());
    bwrite!(out, "{}\n\t.p2align\t2, 0x0\n", Raw(section));
    bwrite!(out, "GCC_except_table{}:\n{}:\n", number, label);
    let _ = writeln!(out, "\t.byte\t{OMIT}");
    if has_types {
        let _ = writeln!(out, "\t.byte\t{INDIRECT_PCREL_SDATA4}");
        bwrite!(
            out,
            "\t.uleb128 {}-{}\n{}:\n",
            ttbase,
            ttbase_reference,
            ttbase_reference
        );
    } else {
        let _ = writeln!(out, "\t.byte\t{OMIT}");
    }
    bwrite!(
        out,
        "\t.byte\t{}\n\t.uleb128 {}-{}\n",
        ULEB128,
        cst_end,
        cst_begin
    );
    bwrite!(out, "{}:\n", cst_begin);
    for site in call_sites {
        let _ = writeln!(out, "\t.uleb128 {}-{function_begin}", site.begin);
        let _ = writeln!(out, "\t.uleb128 {}-{}", site.end, site.begin);
        match &site.pad {
            None => out.push_str("\t.byte\t0\n"),
            Some(pad) => {
                let _ = writeln!(out, "\t.uleb128 {pad}-{function_begin}");
            }
        }
        let _ = writeln!(out, "\t.uleb128 {}", site.action);
    }
    bwrite!(out, "{}:\n", cst_end);
    for record in &table.records {
        let _ = write!(
            out,
            "\t.sleb128 {}\n\t.sleb128 {}\n",
            record.filter, record.next
        );
    }
    if !has_types {
        return;
    }
    out.push_str("\t.p2align\t2, 0x0\n");
    for info in infos.iter().rev() {
        let Some(info) = info else {
            out.push_str("\t.long\t0\n");
            continue;
        };
        if !stubs {
            bwrite!(out, "\t.long\t{}@GOTPCREL+4\n", symbol(info));
            continue;
        }
        module.type_infos.insert(info.clone());
        bwrite!(
            out,
            "\t.long\t{}-.\n",
            stub_name(&symbol(info), private_label)
        );
    }
    bwrite!(out, "{}:\n", ttbase);
    for id in &table.filters {
        let _ = writeln!(out, "\t.uleb128 {id}");
    }
}

/// The type info stubs and the personality references of a module (`x86_emit_exception_data`
/// without its `eh_stubs` check: the caller skips it for formats without stubs).
pub fn write_module_exception_data(
    out: &mut ByteString,
    module: &ModuleExceptions,
    symbol: &dyn Fn(&[u8]) -> ByteString,
    private_label: &dyn Fn(&[u8]) -> ByteString,
) {
    if !module.type_infos.is_empty() {
        out.push_str(".data\n\t.p2align\t3, 0x0\n");
        for info in &module.type_infos {
            let name = symbol(info);
            bwrite!(
                out,
                "{}:\n\t.quad\t{}\n",
                stub_name(&name, private_label),
                name
            );
        }
    }
    for personality in &module.personalities {
        let name = symbol(personality);
        let reference = personality_reference(&name);
        bwrite!(out, ".hidden\t{}\n.weak\t{}\n", reference, reference);
        bwrite!(
            out,
            ".section\t.data.{},\"awG\",@progbits,{},comdat\n",
            reference,
            reference
        );
        bwrite!(out, "\t.p2align\t3, 0x0\n.type\t{},@object\n", reference);
        bwrite!(
            out,
            ".size\t{}, 8\n{}:\n\t.quad\t{}\n",
            reference,
            reference,
            name
        );
    }
}
