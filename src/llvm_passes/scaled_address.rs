//! The x86 LSR form for a single scaled store address and an exit count.
use super::{parsed, simple_affine_recurrences};
use crate::llvm_ir::syntax::Function;
use crate::llvm_ir::{Opcode, Type};

pub(super) fn rewrite_scaled_address_loop(function: &mut Function) -> bool {
    let [entry, loop_block, exit] = function.blocks.as_slice() else {
        return false;
    };
    let (Some(pointer), Some(limit)) = (function.parameters.first(), function.parameters.get(1))
    else {
        return false;
    };
    if !matches!(pointer.ty, Type::Pointer { address_space: 0 }) || limit.ty != Type::Integer(64) {
        return false;
    }
    let (Some(pointer), Some(limit)) = (pointer.name.as_deref(), limit.name.as_deref()) else {
        return false;
    };
    let (Some(entry_name), Some(loop_name), Some(exit_name)) = (
        entry.label.as_deref(),
        loop_block.label.as_deref(),
        exit.label.as_deref(),
    ) else {
        return false;
    };
    let [phi, scale, gep, access, next, stop, branch] = loop_block.instructions.as_slice() else {
        return false;
    };
    let (Some(index), Some(scale_name), Some(gep_name), Some(next_name), Some(stop_name)) = (
        phi.result.as_deref(),
        scale.result.as_deref(),
        gep.result.as_deref(),
        next.result.as_deref(),
        stop.result.as_deref(),
    ) else {
        return false;
    };
    if function
        .instructions()
        .any(|instruction| matches!(instruction.result.as_deref(), Some("lsr.shl" | "scevgep")))
        || function
            .parameters
            .iter()
            .any(|parameter| matches!(parameter.name.as_deref(), Some("lsr.shl" | "scevgep")))
    {
        return false;
    }
    let (access_bits, shift) = [(16, 1), (32, 2), (64, 3)]
        .into_iter()
        .find(|(bits, shift)| {
            let stride = 1u32 << shift;
            (scale.text == format!("%{scale_name} = mul i64 %{index}, {stride}")
                || scale.text == format!("%{scale_name} = mul nsw i64 %{index}, {stride}"))
                && (access.text.starts_with(&format!("store i{bits} "))
                    || access.text.contains(&format!(" = load i{bits}, ptr ")))
        })
        .unwrap_or((0, 0));
    let address = format!("ptr %{gep_name}");
    let replacement = match access.text.rsplit_once(&address) {
        Some((head, "")) if head.ends_with(", ") => {
            let head = head.trim_end_matches(", ");
            if (access.opcode == Opcode::Store
                && head.starts_with(&format!("store i{access_bits} ")))
                || (access.opcode == Opcode::Load
                    && head.ends_with(&format!(" = load i{access_bits}")))
            {
                Some(format!("{head}, ptr %scevgep"))
            } else {
                None
            }
        }
        _ => None,
    };
    if access_bits == 0
        || replacement.is_none()
        || entry.instructions.len() != 1
        || entry.instructions[0].text != format!("br label %{loop_name}")
        || exit.instructions.len() != 1
        || exit.instructions[0].text != "ret void"
        || !simple_affine_recurrences(function)
            .iter()
            .any(|recurrence| {
                recurrence.header == loop_name
                    && recurrence.preheader == entry_name
                    && recurrence.phi == index
                    && recurrence.update == next_name
                    && recurrence.bits == 64
                    && recurrence.start == "0"
                    && recurrence.step == 1
            })
        || gep.text != format!("%{gep_name} = getelementptr i8, ptr %{pointer}, i64 %{scale_name}")
        || !["add", "add nuw", "add nsw", "add nuw nsw"]
            .iter()
            .any(|opcode| next.text == format!("%{next_name} = {opcode} i64 %{index}, 1"))
        || stop.text != format!("%{stop_name} = icmp eq i64 %{next_name}, %{limit}")
        || branch.text != format!("br i1 %{stop_name}, label %{exit_name}, label %{loop_name}")
    {
        return false;
    }
    function.blocks[1].instructions = vec![
        phi.clone(),
        parsed(&format!("%lsr.shl = shl i64 %{index}, {shift}")),
        parsed(&format!(
            "%scevgep = getelementptr i8, ptr %{pointer}, i64 %lsr.shl"
        )),
        parsed(&replacement.unwrap()),
        next.clone(),
        parsed(&format!(
            "%{stop_name} = icmp eq i64 %{limit}, %{next_name}"
        )),
        branch.clone(),
    ];
    true
}
