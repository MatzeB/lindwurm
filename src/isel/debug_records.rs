//! Debug records before the transfer: what they say, taken off the code (Python
//! `isel/debug_records.py`, and `strip_debug_info` of `llvm_ir/transform.py`).
//!
//! A debug record (`#dbg_value(i32 %x, !var, ...)`) or `llvm.dbg.*` call refers to values,
//! and Python's LLVM IR counts that as a use, which passes read as a reason to keep or not to
//! fold a value. Debug information must not change code, so the pipeline's first stage takes
//! what the writer needs, the subprogram, the variables the records name and the subprograms
//! inlined and called, and erases the records before strength reduction sees them.
use crate::debuginfo::metadata::{
    DI, attachment, is_definition, is_kind, scope_subprogram, subprogram_of,
};
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::metadata_kinds::MD_DBG;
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

/// What the function's code says for debug information: its subprogram, the local variables its
/// debug instructions name, the subprograms inlined into it and the declared ones it calls, in
/// first-use order; None without a subprogram. Declarations of called functions count only where
/// the subprogram promises a description of all its calls, as with llc.
pub fn function_debug(
    llvm: &Module,
    function: FunctionId,
) -> Result<Option<FunctionDebug>, IrError> {
    let Some(subprogram) = subprogram_of(llvm, function) else {
        return Ok(None);
    };
    let describes_calls = DI::new(llvm, subprogram).has_word("flags", "DIFlagAllCallsDescribed");
    let mut variables: Vec<MetadataId> = Vec::new();
    let mut inlined: Vec<MetadataId> = Vec::new();
    let mut called: Vec<MetadataId> = Vec::new();
    let mut locations: HashSet<MetadataId> = HashSet::default();
    let mut scopes: HashMap<MetadataId, Option<MetadataId>> = HashMap::default();
    for &block in llvm.function(function)?.blocks() {
        for &item in llvm.block(block)?.items() {
            let operands: &[OperandId] = match item {
                BlockItem::DebugRecord(record) => llvm.debug_record(record)?.operands(),
                BlockItem::Instruction(instruction) if is_debug_call(llvm, instruction) => {
                    llvm.instruction(instruction)?.operands()
                }
                BlockItem::Instruction(instruction) => {
                    let data = llvm.instruction(instruction)?;
                    if let Some(location) = attachment(data.metadata(), MD_DBG) {
                        add_inlined(llvm, location, &mut inlined, &mut locations, &mut scopes);
                    }
                    if describes_calls
                        && let Some(call) = data.call_operands()
                        && let Some(target) = llvm.operand(call.callee)?.value
                        && let ValueKind::Function(callee) = llvm.value(target)?.kind
                        && let Some(callee) = subprogram_of(llvm, callee)
                        && !is_definition(llvm, callee)
                        && !called.contains(&callee)
                    {
                        called.push(callee);
                    }
                    continue;
                }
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
    }
    let nodes = |list: Vec<MetadataId>| list.into_iter().map(|v| debug_node(llvm, v)).collect();
    Ok(Some(FunctionDebug {
        subprogram: debug_node(llvm, subprogram),
        variables: nodes(variables),
        inlined: nodes(inlined),
        called: nodes(called),
    }))
}

/// Add the subprograms that the chain of `inlinedAt` from `location` names. `locations` are the
/// ones seen, `scopes` the subprograms of the scopes seen.
fn add_inlined(
    llvm: &Module,
    location: MetadataId,
    inlined: &mut Vec<MetadataId>,
    locations: &mut HashSet<MetadataId>,
    scopes: &mut HashMap<MetadataId, Option<MetadataId>>,
) {
    let mut location = Some(location);
    while let Some(node) = location
        && locations.insert(node)
    {
        let view = DI::new(llvm, node);
        let (Some(caller), Some(scope)) = (view.node("inlinedAt"), view.node("scope")) else {
            return;
        };
        let subprogram = *scopes
            .entry(scope)
            .or_insert_with(|| scope_subprogram(llvm, Some(scope)));
        if let Some(subprogram) = subprogram
            && !inlined.contains(&subprogram)
        {
            inlined.push(subprogram);
        }
        location = Some(caller);
    }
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
            .filter(|a| a.kind != MD_DBG)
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
                if metadata.iter().any(|a| a.kind == MD_DBG) {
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

    /// A declaration's `!dbg` comes before its node, and the parser fills it in; the code of
    /// `helper` inlined from a lexical block names it (Python
    /// `test_function_debug_names_inlined_and_called_subprograms`).
    #[test]
    fn function_debug_names_inlined_and_called_subprograms() {
        let llvm = crate::llvm_parse::parse_module(
            "define void @caller() !dbg !4 {
  call void @callee(), !dbg !9
  ret void, !dbg !10
}

declare !dbg !11 void @callee()

!llvm.dbg.cu = !{!0}
!llvm.module.flags = !{!2}

!0 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus_14, file: !1, emissionKind: FullDebug)
!1 = !DIFile(filename: \"a.cpp\", directory: \"/src\")
!2 = !{i32 2, !\"Debug Info Version\", i32 3}
!3 = !DISubroutineType(types: !{null})
!4 = distinct !DISubprogram(name: \"caller\", scope: !1, file: !1, line: 1, type: !3, flags: DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition, unit: !0)
!5 = distinct !DISubprogram(name: \"helper\", scope: !1, file: !1, line: 2, type: !3, spFlags: DISPFlagDefinition, unit: !0)
!6 = distinct !DILexicalBlock(scope: !5, file: !1, line: 3)
!7 = distinct !DILocation(line: 5, scope: !4)
!9 = !DILocation(line: 4, scope: !6, inlinedAt: !7)
!10 = !DILocation(line: 6, scope: !4)
!11 = !DISubprogram(name: \"callee\", scope: !1, file: !1, line: 7, type: !3, spFlags: 0)
",
        )
        .unwrap();
        let caller = llvm
            .functions()
            .find(|(_, f)| llvm.name(f.value).ok().flatten() == Some(b"caller".as_slice()))
            .unwrap()
            .0;
        let debug = function_debug(&llvm, caller).unwrap().unwrap();
        let ids = |nodes: &[DebugNode]| nodes.iter().map(|n| n.id).collect::<Vec<_>>();
        assert_eq!(ids(&debug.inlined), [llvm.numbered_metadata(5)]);
        assert_eq!(ids(&debug.called), [llvm.numbered_metadata(11)]);
    }
}
