//! x86 spells TLS locations with DTPOFF and DW_OP_GNU_push_tls_address.
//! Only ELF debug output is supported.
use crate::bytes::{ByteString, Raw};
use crate::debuginfo::dwarf::OP;
use crate::debuginfo::elf::ELFDebugTarget;
use crate::hash::HashMap;
use crate::x86::policy::ObjectFormat;

pub fn debug_target(
    symbols: &HashMap<ByteString, ByteString>,
    format: ObjectFormat,
) -> Option<ELFDebugTarget<'_>> {
    (format == ObjectFormat::Elf).then_some(ELFDebugTarget {
        symbols,
        comment: "#",
        tls: |symbol| {
            Some((
                crate::bformat!(".quad\t{}@DTPOFF", Raw(symbol)),
                OP.get("GNU_push_tls_address") as u8,
            ))
        },
    })
}
