//! Debug records before the transfer: what they say, taken off the code (Python
//! `isel/debug_records.py`, and `strip_debug_info` of `llvm_ir/transform.py`).
//!
//! A debug record (`#dbg_value(i32 %x, !var, ...)`) or `llvm.dbg.*` call refers to values,
//! and Python's LLVM IR counts that as a use, which passes read as a reason to keep or not to
//! fold a value. Debug information must not change code, so the pipeline's first stage takes
//! what milestone 1 needs, the subprogram and the variables the records name, and erases the
//! records before strength reduction sees them.
use crate::debuginfo::metadata::{is_kind, subprogram_of};
use crate::llvm_ir::{
    BlockItem, DebugNodeKind, FunctionId, InstructionId, IrError, MetadataAsValueData, MetadataId,
    Module, Opcode, OperandId, ValueKind,
};
use crate::mir::{DebugNode, FunctionDebug};

/// A call of an `llvm.dbg.*` function whose result nobody uses: information about the code
/// that must not change it. (A debug record is a block item of its own here.)
pub fn is_debug_call(llvm: &Module, instruction: InstructionId) -> bool {
    let Ok(data) = llvm.instruction(instruction) else {
        return false;
    };
    if data.opcode != Opcode::Call
        || data
            .result
            .is_some_and(|result| llvm.value(result).is_ok_and(|v| !v.has_no_uses()))
    {
        return false;
    }
    crate::isel::calls::direct_callee(llvm, instruction)
        .and_then(|callee| llvm.function(callee).ok())
        .and_then(|callee| llvm.name(callee.value).ok().flatten())
        .is_some_and(|name| name.starts_with(b"llvm.dbg."))
}

/// The debug items of a block: its records and its `llvm.dbg.*` calls.
pub(crate) fn debug_items(llvm: &Module, function: FunctionId) -> Result<Vec<BlockItem>, IrError> {
    let mut items = Vec::new();
    for &block in llvm.function(function)?.blocks() {
        for &item in llvm.block(block)?.items() {
            match item {
                BlockItem::DebugRecord(_) => items.push(item),
                BlockItem::Instruction(instruction) if is_debug_call(llvm, instruction) => {
                    items.push(item)
                }
                BlockItem::Instruction(_) => {}
            }
        }
    }
    Ok(items)
}

pub(crate) fn metadata_operand(llvm: &Module, operand: OperandId) -> Option<MetadataId> {
    let value = llvm.operand(operand).ok()?.value?;
    let ValueKind::MetadataAsValue(id) = llvm.value(value).ok()?.kind else {
        return None;
    };
    match llvm.metadata_as_value(id).ok()?.data() {
        MetadataAsValueData::Node(node) => Some(*node),
        _ => None,
    }
}

pub fn debug_node(llvm: &Module, id: MetadataId) -> DebugNode {
    DebugNode {
        id: Some(id),
        number: llvm.metadata_node(id).ok().and_then(|node| node.number),
    }
}

/// The function's subprogram and the local variables its debug instructions name, in
/// first-use order; None without a subprogram.
pub fn function_debug(
    llvm: &Module,
    function: FunctionId,
) -> Result<Option<FunctionDebug>, IrError> {
    let Some(subprogram) = subprogram_of(llvm, function) else {
        return Ok(None);
    };
    let mut variables: Vec<MetadataId> = Vec::new();
    for item in debug_items(llvm, function)? {
        let operands: &[OperandId] = match item {
            BlockItem::DebugRecord(record) => llvm.debug_record(record)?.operands(),
            BlockItem::Instruction(instruction) => llvm.instruction(instruction)?.operands(),
        };
        for &operand in operands {
            if let Some(node) = metadata_operand(llvm, operand)
                && is_kind(llvm, Some(node), DebugNodeKind::LocalVariable)
                && !variables.contains(&node)
            {
                variables.push(node);
            }
        }
    }
    Ok(Some(FunctionDebug {
        subprogram: debug_node(llvm, subprogram),
        variables: variables.into_iter().map(|v| debug_node(llvm, v)).collect(),
    }))
}

/// The functions the `llvm.dbg.*` calls of `function` call: what Python's data block still
/// finds in a function not yet compiled, whose calls the first stage has not erased yet.
pub fn debug_callees(
    llvm: &Module,
    function: FunctionId,
) -> Result<Vec<crate::llvm_ir::ValueId>, IrError> {
    let mut callees = Vec::new();
    for item in debug_items(llvm, function)? {
        if let BlockItem::Instruction(instruction) = item
            && let Some(callee) = crate::isel::calls::direct_callee(llvm, instruction)
        {
            let value = llvm.function(callee)?.value;
            if !callees.contains(&value) {
                callees.push(value);
            }
        }
    }
    Ok(callees)
}

/// Erase the debug records and `llvm.dbg.*` calls of `function`.
pub fn drop_debug_instructions(llvm: &mut Module, function: FunctionId) -> Result<(), IrError> {
    let items = debug_items(llvm, function)?;
    llvm.erase_block_items(&items)
}

/// [`function_debug`], then erase the debug instructions.
pub fn detach_debug_records(
    llvm: &mut Module,
    function: FunctionId,
) -> Result<Option<FunctionDebug>, IrError> {
    let debug = function_debug(llvm, function)?;
    drop_debug_instructions(llvm, function)?;
    Ok(debug)
}

/// Remove the module's debug information: debug records, `llvm.dbg.*` calls, `!dbg`
/// attachments and `!llvm.dbg.cu` (Python `strip_debug_info`). Code generated for the module
/// must not change; the other metadata stays.
pub fn strip_debug_info(llvm: &mut Module) -> Result<(), IrError> {
    let named: Vec<_> = llvm
        .named_metadata_entries()
        .filter(|(_, named)| named.name.as_bytes() == b"llvm.dbg.cu")
        .map(|(id, _)| id)
        .collect();
    for id in named {
        llvm.erase_named_metadata(id)?;
    }
    let not_dbg = |attachments: &[crate::llvm_ir::MetadataAttachment]| -> Vec<_> {
        attachments
            .iter()
            .filter(|a| a.kind.as_bytes() != b"dbg")
            .cloned()
            .collect()
    };
    let globals: Vec<_> = llvm.globals().map(|(id, _)| id).collect();
    for global in globals {
        let kept = not_dbg(llvm.global(global)?.metadata());
        llvm.set_global_metadata(global, kept)?;
    }
    let functions: Vec<_> = llvm.functions().map(|(id, _)| id).collect();
    for function in functions {
        let kept = not_dbg(llvm.function(function)?.metadata());
        llvm.set_function_metadata(function, kept)?;
        drop_debug_instructions(llvm, function)?;
        for block in llvm.function(function)?.blocks().to_vec() {
            for instruction in llvm.block(block)?.instructions().to_vec() {
                let metadata = llvm.instruction(instruction)?.metadata();
                if metadata.iter().any(|a| a.kind.as_bytes() == b"dbg") {
                    let kept = not_dbg(metadata);
                    llvm.set_instruction_metadata(instruction, kept)?;
                }
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A dropped record leaves no use of a value it describes, alone or in a list.
    #[test]
    fn dropped_records_leave_no_uses() {
        let mut llvm = crate::llvm_parse::parse_module(
            "define void @f(ptr %p, i64 %i) !dbg !3 {
    #dbg_value(i64 %i, !5, !DIExpression(), !6)
    #dbg_value(!DIArgList(ptr %p, i64 %i), !5, !DIExpression(DW_OP_LLVM_arg, 0, DW_OP_LLVM_arg, 1, DW_OP_plus, DW_OP_stack_value), !6)
  ret void
}
!llvm.dbg.cu = !{!0}
!llvm.module.flags = !{!2}
!0 = distinct !DICompileUnit(language: DW_LANG_C99, file: !1, emissionKind: FullDebug)
!1 = !DIFile(filename: \"a.c\", directory: \"/\")
!2 = !{i32 2, !\"Debug Info Version\", i32 3}
!3 = distinct !DISubprogram(name: \"f\", file: !1, type: !4, unit: !0, spFlags: DISPFlagDefinition)
!4 = !DISubroutineType(types: !{null})
!5 = !DILocalVariable(name: \"v\", scope: !3, file: !1)
!6 = !DILocation(line: 1, scope: !3)
",
        )
        .unwrap();
        let function = llvm.functions().next().unwrap().0;
        let arguments = llvm.function(function).unwrap().arguments().to_vec();
        let uses = |llvm: &Module| -> Vec<usize> {
            let count = |&value| llvm.uses(value).unwrap().count();
            arguments.iter().map(count).collect()
        };
        assert_eq!(uses(&llvm), [1, 2]);
        drop_debug_instructions(&mut llvm, function).unwrap();
        assert_eq!(uses(&llvm), [0, 0]);
    }
}
