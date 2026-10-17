//! Count-down rewrite for a header whose update and exit test are in a latch.
use super::{
    parsed, phi_incomings, replace_all_local_uses, simple_affine_recurrences, single_global,
};
use crate::llvm_ir::Type;
use crate::llvm_ir::syntax::Function;

pub(super) fn rewrite_two_block_countdown(function: &mut Function) -> bool {
    let [entry, header, latch, exit] = function.blocks.as_slice() else {
        return false;
    };
    let [parameter] = function.parameters.as_slice() else {
        return false;
    };
    let Type::Integer(bits @ (8 | 16 | 32 | 64)) = parameter.ty else {
        return false;
    };
    let Some(limit) = parameter.name.as_deref() else {
        return false;
    };
    let (Some(entry_name), Some(header_name), Some(latch_name), Some(exit_name)) = (
        entry.label.as_deref(),
        header.label.as_deref(),
        latch.label.as_deref(),
        exit.label.as_deref(),
    ) else {
        return false;
    };
    if entry.instructions.len() != 1
        || entry.instructions[0].text != format!("br label %{header_name}")
        || exit.instructions.len() != 1
        || exit.instructions[0].text != "ret void"
        || header.instructions.len() < 4
        || latch.instructions.len() != 3
        || function.instructions().any(|instruction| {
            matches!(
                instruction.result.as_deref(),
                Some("lsr.iv" | "lsr.iv.next")
            )
        })
        || [limit, entry_name, header_name, latch_name, exit_name]
            .iter()
            .any(|name| matches!(*name, "lsr.iv" | "lsr.iv.next"))
    {
        return false;
    }
    let ty = format!("i{bits}");
    let header_instructions = header.instructions.as_slice();
    let phi = &header_instructions[0];
    let distance = &header_instructions[1];
    let calls = &header_instructions[2..header_instructions.len() - 1];
    let header_branch = header_instructions.last().unwrap();
    let [next, stop, latch_branch] = latch.instructions.as_slice() else {
        return false;
    };
    let (Some(counter), Some(distance_name), Some(next_name), Some(stop_name)) = (
        phi.result.as_deref(),
        distance.result.as_deref(),
        next.result.as_deref(),
        stop.result.as_deref(),
    ) else {
        return false;
    };
    let Some((_, incoming)) = phi_incomings(&phi.text, &ty) else {
        return false;
    };
    let preheader = format!("%{entry_name}");
    let backedge = format!("%{latch_name}");
    let next_ref = format!("%{next_name}");
    let valid_incoming = (incoming[0] == "0"
        && incoming[1] == preheader
        && incoming[2] == next_ref
        && incoming[3] == backedge)
        || (incoming[0] == next_ref
            && incoming[1] == backedge
            && incoming[2] == "0"
            && incoming[3] == preheader);
    if !valid_incoming
        || !simple_affine_recurrences(function)
            .iter()
            .any(|recurrence| {
                recurrence.header == header_name
                    && recurrence.preheader == entry_name
                    && recurrence.latch == latch_name
                    && recurrence.phi == counter
                    && recurrence.update == next_name
                    && recurrence.bits == bits
                    && recurrence.start == "0"
                    && recurrence.step == 1
            })
        || distance.text != format!("%{distance_name} = sub {ty} %{limit}, %{counter}")
        || calls.is_empty()
        || calls.iter().any(|call| {
            let Some(callee) = single_global(call) else {
                return true;
            };
            call.text != format!("call void @{callee}({ty} %{distance_name})")
        })
        || header_branch.text != format!("br label %{latch_name}")
        || next.text != format!("%{next_name} = add {ty} %{counter}, 1")
        || stop.text != format!("%{stop_name} = icmp eq {ty} %{next_name}, %{limit}")
        || latch_branch.text
            != format!("br i1 %{stop_name}, label %{exit_name}, label %{header_name}")
    {
        return false;
    }
    let mut rewritten = function.clone();
    if replace_all_local_uses(&mut rewritten, distance_name, "%lsr.iv").is_err() {
        return false;
    }
    let mut new_header = vec![parsed(&format!(
        "%lsr.iv = phi {ty} [%lsr.iv.next, %{latch_name}], [%{limit}, %{entry_name}]"
    ))];
    new_header.extend(
        rewritten.blocks[1].instructions[2..header_instructions.len() - 1]
            .iter()
            .cloned(),
    );
    new_header.push(header_branch.clone());
    rewritten.blocks[1].instructions = new_header;
    rewritten.blocks[2].instructions = vec![
        parsed(&format!("%lsr.iv.next = add {ty} %lsr.iv, -1")),
        parsed(&format!("%{stop_name} = icmp eq {ty} %lsr.iv.next, 0")),
        latch_branch.clone(),
    ];
    *function = rewritten;
    true
}

pub(super) fn is_two_block_countdown(function: &Function) -> bool {
    let [entry, header, latch, exit] = function.blocks.as_slice() else {
        return false;
    };
    let [parameter] = function.parameters.as_slice() else {
        return false;
    };
    let Type::Integer(bits @ (8 | 16 | 32 | 64)) = parameter.ty else {
        return false;
    };
    let (Some(limit), Some(entry_name), Some(header_name), Some(latch_name), Some(exit_name)) = (
        parameter.name.as_deref(),
        entry.label.as_deref(),
        header.label.as_deref(),
        latch.label.as_deref(),
        exit.label.as_deref(),
    ) else {
        return false;
    };
    let ty = format!("i{bits}");
    if header.instructions.len() < 3 {
        return false;
    }
    let Some(phi) = header.instructions.first() else {
        return false;
    };
    let Some(header_branch) = header.instructions.last() else {
        return false;
    };
    let calls = &header.instructions[1..header.instructions.len() - 1];
    let [next, stop, latch_branch] = latch.instructions.as_slice() else {
        return false;
    };
    let Some(stop_name) = stop.result.as_deref() else {
        return false;
    };
    header.instructions.len() >= 3
        && entry.instructions.len() == 1
        && entry.instructions[0].text == format!("br label %{header_name}")
        && exit.instructions.len() == 1
        && exit.instructions[0].text == "ret void"
        && phi.text
            == format!(
                "%lsr.iv = phi {ty} [%lsr.iv.next, %{latch_name}], [%{limit}, %{entry_name}]"
            )
        && !calls.is_empty()
        && calls.iter().all(|call| {
            single_global(call)
                .is_some_and(|callee| call.text == format!("call void @{callee}({ty} %lsr.iv)"))
        })
        && header_branch.text == format!("br label %{latch_name}")
        && next.text == format!("%lsr.iv.next = add {ty} %lsr.iv, -1")
        && stop.text == format!("%{stop_name} = icmp eq {ty} %lsr.iv.next, 0")
        && latch_branch.text
            == format!("br i1 %{stop_name}, label %{exit_name}, label %{header_name}")
}
