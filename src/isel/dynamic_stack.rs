//! Dynamic allocation sizes, stack intrinsics, invoke saves and stack pointer SSA.
use crate::ir::{BlockId, OperationId, ValueId, ValueProducer};
use crate::isel::calls::build_call_properties;
use crate::isel::generic_build::{ResultType, build, build_iconst, build_values};
use crate::isel::generic_rewrite::GenericExtra;
use crate::isel::rewrite::{RewriteContext, builder, matchers};
use crate::mir::generic::{BinOp, Cast, Fields};
use crate::mir::state::{input_state, state_operand, state_result};
use crate::mir::{Context, FixedRegister, GenericOp, GenericProps, LlvmType, MIFunction, Type};
use crate::x86::registers::Register;
use crate::x86::select::CalleeSaved;
use num_bigint::BigInt;
type Result<T> = std::result::Result<T, String>;

/// `"stacksave"` or `"stackrestore"` for a call of that intrinsic.
pub fn stack_intrinsic(cx: &crate::mir::Context, operation: OperationId) -> Option<&'static str> {
    if cx.opcode(operation) != GenericOp::BuiltinCall.id() {
        return None;
    }
    let name = matchers::callee_name(cx, operation)?;
    ["stacksave", "stackrestore"].into_iter().find(|intrinsic| {
        name == format!("llvm.{intrinsic}") || name == format!("llvm.{intrinsic}.p0")
    })
}

fn pointer_type() -> LlvmType {
    LlvmType::Pointer { address_space: 0 }
}

/// Whether the generic `alloca` moves the stack pointer: outside the entry block, of a size known
/// only at run time, or aligned beyond the stack's 16 bytes, which `lower_dynamic_allocas()` has
/// marked (Python `is_dynamic_alloca`).
pub fn is_dynamic_alloca(
    cx: &crate::mir::Context,
    function: &MIFunction,
    alloca: OperationId,
) -> bool {
    let count = matchers::operand_value(cx, cx.operation(alloca).operands()[0]);
    let GenericProps::Alloca(props) = matchers::generic(cx, alloca) else {
        return true;
    };
    cx.operation(alloca).block != function.entry(cx)
        || matchers::int_constant(cx, count).is_none()
        || props.dynamic_size_lowered
}

const STACK_ALIGNMENT: u64 = 16;

fn alloca_alignment(cx: &RewriteContext<'_, GenericExtra>, alloca: OperationId) -> u64 {
    let GenericProps::Alloca(record) = matchers::generic(cx.context, alloca) else {
        panic!("an alloca");
    };
    if record.align != 0 {
        return record.align as u64;
    }
    let crate::mir::Type::Llvm(text) = &record.allocated_type else {
        panic!("an allocated type");
    };
    let llvm = LlvmType::from_mir_text(text)
        .to_llvm()
        .expect("a sized type");
    cx.layout
        .abi_alignment(&llvm.types, llvm.get())
        .expect("an alignment")
}

/// Rewrite each dynamic alloca, and each aligned beyond 16 bytes, into an `alloca i8` of its size
/// in bytes, a multiple of 16, keeping an alignment above 16; whether there was one.
pub fn lower_dynamic_allocas(cx: &mut RewriteContext<'_, GenericExtra>) -> bool {
    let candidates: Vec<OperationId> = cx
        .blocks()
        .into_iter()
        .flat_map(|b| cx.context.block(b).operations().to_vec())
        .filter(|&op| cx.context.opcode(op) == GenericOp::Alloca.id())
        .filter(|&alloca| {
            let GenericProps::Alloca(record) = matchers::generic(cx.context, alloca) else {
                return false;
            };
            (is_dynamic_alloca(cx.context, cx.function, alloca)
                || alloca_alignment(cx, alloca) > STACK_ALIGNMENT)
                && !record.dynamic_size_lowered
        })
        .collect();
    if candidates.is_empty() {
        return false;
    }
    let i64_type = LlvmType::Integer(64);
    for alloca in candidates {
        let GenericProps::Alloca(record) = matchers::generic(cx.context, alloca) else {
            continue;
        };
        if record.inalloca || record.swifterror {
            // Python raises a ValueError here (`isel/dynamic_stack.py`).
            crate::raise::value_error("inalloca and swifterror allocations are not supported");
        }
        let alignment = alloca_alignment(cx, alloca);
        let crate::mir::Type::Llvm(text) = &record.allocated_type else {
            panic!("an allocated type");
        };
        let element = LlvmType::from_mir_text(text)
            .to_llvm()
            .expect("a sized type");
        let element_size = cx
            .layout
            .alloc_size(&element.types, element.get())
            .expect("a size");
        let count = matchers::operand_value(cx.context, cx.context.operation(alloca).operands()[0]);
        let size: ValueId = if let Some(constant) =
            matchers::int_constant(cx.context, count).cloned()
        {
            let LlvmType::Integer(bits) = cx.value_type(count) else {
                panic!("an integer count");
            };
            // Unsigned, like any alloca count.
            let elements = constant & ((BigInt::from(1) << bits) - 1);
            let total = BigInt::from(element_size) * elements;
            let total = (total + (STACK_ALIGNMENT - 1)) & !BigInt::from(STACK_ALIGNMENT - 1);
            if total >= BigInt::from(1) << 31 {
                panic!("Alloca size exceeds a signed 32-bit immediate");
            }
            build_iconst(cx.context, cx.function, &i64_type, total)
        } else {
            let LlvmType::Integer(bits) = cx.value_type(count) else {
                panic!("an integer count");
            };
            let mut count = count;
            let block = cx.block_of(alloca);
            if bits < 64 {
                count = cx.build_value(block, GenericOp::Zext, &i64_type, &[count], Cast::new());
            } else if bits > 64 {
                count = cx.build_value(block, GenericOp::Trunc, &i64_type, &[count], Cast::new());
            }
            if element_size != 1 {
                let size = build_iconst(cx.context, cx.function, &i64_type, element_size);
                count = cx.build_value(
                    block,
                    GenericOp::Mul,
                    &i64_type,
                    &[count, size],
                    BinOp::new(),
                );
            }
            let below = build_iconst(cx.context, cx.function, &i64_type, STACK_ALIGNMENT - 1);
            let rounded = cx.build_value(
                block,
                GenericOp::Add,
                &i64_type,
                &[count, below],
                BinOp::new(),
            );
            let mask = build_iconst(
                cx.context,
                cx.function,
                &i64_type,
                -(STACK_ALIGNMENT as i64),
            );
            cx.build_value(
                block,
                GenericOp::And,
                &i64_type,
                &[rounded, mask],
                BinOp::new(),
            )
        };
        builder::set_operand(cx.context, alloca, 0, size);
        builder::update_fields(cx.context, alloca, |fields| {
            fields.set(
                "allocated_type",
                crate::mir::Type::Llvm(LlvmType::Integer(8).mir_text()),
            );
            fields.set("align", alignment.max(STACK_ALIGNMENT) as i64);
            fields.set("dynamic_size_lowered", true);
        })
        .expect("an alloca record");
    }
    true
}

/// Whether an allocation or restore can move the stack pointer.
pub fn has_dynamic_stack(cx: &RewriteContext<'_, GenericExtra>) -> bool {
    cx.function.blocks(cx.context).iter().any(|&block| {
        cx.context
            .block(block)
            .operations()
            .iter()
            .any(|&instruction| {
                (cx.context.opcode(instruction) == GenericOp::Alloca.id()
                    && is_dynamic_alloca(cx.context, cx.function, instruction))
                    || stack_intrinsic(cx.context, instruction) == Some("stackrestore")
            })
    })
}
/// In a function with a dynamic stack, call `llvm.stacksave` before each invoke that passes
/// arguments on the stack and `llvm.stackrestore` of what it saved at the start of its landing
/// pad and of a new block on its normal edge, which release the invoke's argument area on either
/// path; whether there was one. An edge into the dispatch block of abnormal edges gets none: the
/// `longjmp` taking it restores the stack pointer.
pub fn save_stack_around_invokes(
    cx: &mut RewriteContext<'_, GenericExtra>,
    stack_argument_bytes: impl Fn(&RewriteContext<'_, GenericExtra>, OperationId) -> Result<i64>,
) -> Result<bool> {
    let blocks = cx.function.blocks(cx.context).to_vec();
    let mut invokes = Vec::new();
    for &block in &blocks {
        let Some(invoke) = cx.context.block(block).terminator() else {
            continue;
        };
        if cx.context.opcode(invoke) == GenericOp::Invoke.id()
            && stack_argument_bytes(cx, invoke)? != 0
        {
            invokes.push(invoke);
        }
    }
    for &invoke in &invokes {
        if crate::isel::returns_twice::returns_twice(cx.context, cx.data.as_ref(), invoke) {
            // Its normal edge enters its arrival, which the dispatch block enters too; no block
            // may come between (`arrival_call`).
            return Err(
                "A returns-twice call with stack arguments in a function with a dynamic stack"
                    .into(),
            );
        }
        let block = cx
            .context
            .operation(invoke)
            .block
            .expect("an invoke in a block");
        let incoming = state_operand(cx.context, invoke);
        let incoming_value = cx.context.operand(incoming).value.expect("a state");
        let mut fields = Fields::new()
            .function_type(&LlvmType::Function {
                result: Box::new(pointer_type()),
                parameters: Vec::new(),
                variadic: false,
            })
            .num_arguments(0);
        fields.set("callee_name", "llvm.stacksave.p0".to_string());
        let properties = build_call_properties(GenericOp::BuiltinCall, fields, None)?;
        let saved_values = build_values(
            cx.context,
            block,
            GenericOp::BuiltinCall,
            [pointer_type().result_type(), Type::State],
            &[incoming_value],
            properties,
        );
        let (saved, saved_state) = (saved_values[0], saved_values[1]);
        cx.context.set_operand(incoming, Some(saved_state));
        let after = state_result(cx.context, invoke);
        let normal_edge = cx.context.block(block).outgoing()[0];
        let normal = crate::x86::passes::split_edge(cx.context, cx.function, normal_edge);
        let restored = restore_stack(cx.context, normal, saved, after)?;
        let out = cx.context.block(normal).outgoing()[0];
        for operand in cx.context.edge(out).operands().to_vec() {
            if cx.context.operand(operand).value == Some(after) {
                cx.context.set_operand(operand, Some(restored));
            }
        }
        build(
            cx.context,
            normal,
            GenericOp::Br,
            &[],
            crate::mir::generic::Branch::new(),
        );
        // The landing pad, where there is one; the edge into the dispatch block takes the jump
        // of a `longjmp`, which sets the stack pointer of its destination itself
        // (doc/returns_twice.md).
        let side_edges: Vec<_> = cx.context.block(block).outgoing()[1..].to_vec();
        for edge in side_edges {
            let pad = cx.context.edge(edge).dest;
            if crate::mir::returns_twice::is_dispatch(cx.context, pad) {
                continue;
            }
            let entry_state = cx.context.block(pad).arguments()[0];
            let restored = restore_stack(cx.context, pad, saved, entry_state)?;
            cx.context.replace_uses_with(entry_state, Some(restored));
            let ValueProducer::Operation(restore) = cx.context.value(restored).owner else {
                unreachable!("a restore's state result")
            };
            let operand = state_operand(cx.context, restore);
            cx.context.set_operand(operand, Some(entry_state));
        }
    }
    Ok(!invokes.is_empty())
}

/// `llvm.stackrestore` of `saved` in `block`, taking `state`; its state.
fn restore_stack(
    context: &mut crate::mir::Context,
    block: BlockId,
    saved: ValueId,
    state: ValueId,
) -> Result<ValueId> {
    let mut fields = Fields::new()
        .function_type(&LlvmType::Function {
            result: Box::new(LlvmType::Void),
            parameters: vec![pointer_type()],
            variadic: false,
        })
        .num_arguments(1);
    fields.set("callee_name", "llvm.stackrestore.p0".to_string());
    let properties = build_call_properties(GenericOp::BuiltinCall, fields, None)?;
    Ok(build_values(
        context,
        block,
        GenericOp::BuiltinCall,
        [Type::State],
        &[saved, state],
        properties,
    )[0])
}

/// Whether `save_stack_around_invokes()` saved SP before `invoke`.
pub fn saves_stack_before(cx: &crate::mir::Context, invoke: OperationId) -> bool {
    let state = input_state(cx, invoke);
    matches!(
        cx.value(state).owner,
        ValueProducer::Operation(owner) if stack_intrinsic(cx, owner) == Some("stacksave")
    )
}

/// The operations that read SP or write it, in program order: true for a read of the first
/// operand, which threading sets, false for a write of the first result.
pub type StackAccess = (OperationId, bool);

pub fn entry_stack_pointer(cx: &Context, saves: &[CalleeSaved], sp: Register) -> ValueId {
    saves
        .iter()
        .find(
            |saved| matches!(cx.value(saved.entry).ty, Type::Register(fixed) if fixed.register == sp),
        )
        .expect("the entry block has an SP argument")
        .entry
}

/// Give SP SSA form over the finished CFG: each copy of SP reads the value current at its
/// position, each copy into it makes a new one, the exit edges read the one at the returns.
pub fn thread_stack_pointer(
    cx: &mut Context,
    source: &MIFunction,
    function: &MIFunction,
    stack_accesses: &crate::hash::HashMap<OperationId, Vec<StackAccess>>,
    saves: &[CalleeSaved],
    sp: Register,
) {
    if stack_accesses.is_empty() {
        return;
    }
    let entry = function.entry(cx).expect("an entry");
    let exit = function.exit(cx).expect("an exit");
    let entry_sp = entry_stack_pointer(cx, saves, sp);
    let exit_sp = saves
        .iter()
        .find(|s| s.entry == entry_sp)
        .expect("SP is kept")
        .exit;
    let sp_type = || {
        Type::Register(FixedRegister {
            register: sp,
            subregister: None,
            early_clobber: false,
        })
    };
    // In program order: calls are selected in the order of the worklist.
    let mut by_block: Vec<(BlockId, Vec<StackAccess>)> = Vec::new();
    for source_block in source.blocks(cx).to_vec() {
        for instruction in cx.block(source_block).operations().to_vec() {
            for &access in stack_accesses
                .get(&instruction)
                .map(Vec::as_slice)
                .unwrap_or(&[])
            {
                let block = cx.operation(access.0).block.expect("a placed access");
                match by_block.iter_mut().find(|(b, _)| *b == block) {
                    Some((_, list)) => list.push(access),
                    None => by_block.push((block, vec![access])),
                }
            }
        }
    }

    // The value each block leaves behind is known before any is read.
    let mut construct = crate::ir::ssa_construction::SSAConstruct::new();
    construct.write(entry, 0, entry_sp);
    for (block, accesses) in &by_block {
        if let Some(&(write, _)) = accesses.iter().rev().find(|(_, reads)| !reads) {
            construct.write(*block, 0, cx.operation(write).results()[0]);
        }
    }
    let blocks: Vec<BlockId> = function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|&b| b != exit)
        .collect();
    for &block in &blocks {
        construct.seal_predecessors(cx, block);
    }
    for (block, accesses) in &by_block {
        // What the first copy of a block reads comes from its predecessors: an argument where
        // they pass different values.
        let mut current;
        let incoming = cx.block(*block).incoming().to_vec();
        if *block == entry {
            current = entry_sp;
        } else if incoming.len() == 1 {
            current = construct.read(cx, cx.edge(incoming[0]).source, 0, sp_type());
        } else {
            let argument = cx.add_argument(*block, sp_type());
            let number = cx.block(*block).arguments().len() - 1;
            for &edge in &incoming {
                let source = cx.edge(edge).source;
                let value = construct.read(cx, source, 0, sp_type());
                cx.add_operand(crate::ir::OperandOwner::Edge(edge), Some(value));
            }
            let values: std::collections::BTreeSet<Option<ValueId>> = incoming
                .iter()
                .map(|&edge| cx.operand(cx.edge(edge).operands()[number]).value)
                .collect();
            current = argument;
            if values.len() == 1 {
                current = values.into_iter().next().flatten().expect("a value");
                cx.remove_block_argument(argument);
            }
        }
        for &(operation, reads) in accesses {
            if reads {
                let operand = cx.operation(operation).operands()[0];
                cx.set_operand(operand, Some(current));
            } else {
                current = cx.operation(operation).results()[0];
            }
        }
    }
    let number = cx
        .block(exit)
        .arguments()
        .iter()
        .position(|&a| a == exit_sp)
        .expect("the exit's SP");
    for edge in cx.block(exit).incoming().to_vec() {
        let source = cx.edge(edge).source;
        let value = construct.read(cx, source, 0, sp_type());
        let operand = cx.edge(edge).operands()[number];
        cx.set_operand(operand, Some(value));
    }
}
