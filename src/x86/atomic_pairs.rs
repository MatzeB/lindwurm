//! Atomic accesses of 128 bits as CMPXCHG16B, before wide integers are split into i64 limbs
//! (`isel/wide_integers.rs`), which leaves atomic accesses whole (Python
//! `x86/isel/atomic_pairs.py`).
//!
//! `R_CMPXCHG_PAIR` makes a `cmpxchg` of i128 the compare-exchange of its two halves, low first,
//! which selection makes LOCK CMPXCHG16B with the expected value in RDX:RAX and the new one in
//! RCX:RBX:
//!
//! ```text
//!     %pair = cmpxchg ptr %p, i128 %e, i128 %n seq_cst seq_cst
//! ```
//!
//! becomes
//!
//! ```text
//!     %r = x86.cmpxchg_pair %p, extract(%e, 0), extract(%e, 1),
//!          extract(%n, 0), extract(%n, 1)        ; {i64, i64, i1}
//!     %old = join_integers(extractvalue %r, 0, extractvalue %r, 1)
//! ```
//!
//! and the `extractvalue`s of `%pair` read `%old` and `extractvalue %r, 2`.
//!
//! An atomic load of i128 is the aligned 16-byte vector load where AVX makes that atomic, as LLVM
//! has it; otherwise it is the compare-exchange of zero with zero, which returns the value and
//! stores it back unchanged only where it is zero. An atomic store is the aligned vector store
//! with AVX, a fence after it where it is `seq_cst`; otherwise an `atomicrmw xchg` whose result
//! nothing reads, which `isel/atomic_expand.rs` makes a compare-exchange loop, as it does every
//! other RMW of i128 ([`atomic_widths`]).
//!
//! CMPXCHG16B needs the CX16 feature, which x86-64 before x86-64-v2 does not promise, and 16-byte
//! alignment, without which it faults: either missing, these accesses raise, where LLVM calls
//! libatomic's `__atomic_*_16`.

use super::features::{FeatureAVX, FeatureCX16};
use super::policy::X86Policy;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::generic_build::{ResultType, build_iconst, build_poison, build_values};
use crate::isel::generic_rewrite::GenericExtra;
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::generic::{
    AtomicCmpXchg, AtomicOrdering, AtomicRmw, Fence, GenericProps, Indices, Load, Plain, Store,
};
use crate::mir::generic::{Fields, piece_properties};
use crate::mir::state::{input_state, state_result};
use crate::mir::x86_ops::X86Op;
use crate::mir::{GenericOp, LlvmType, Type};

fn i64_type() -> LlvmType {
    LlvmType::Integer(64)
}

fn i128_type() -> LlvmType {
    LlvmType::Integer(128)
}

fn halves_type() -> LlvmType {
    LlvmType::Vector {
        count: 2,
        scalable: false,
        element: Box::new(i64_type()),
    }
}

fn pair_fields() -> [LlvmType; 3] {
    [i64_type(), i64_type(), LlvmType::Integer(1)]
}

fn pair_type() -> LlvmType {
    LlvmType::Struct {
        fields: pair_fields().to_vec(),
        packed: false,
    }
}

/// The widths with a compare-exchange: 8 to 64 bits, and 128 with CX16.
pub fn atomic_widths(policy: &X86Policy) -> Vec<u32> {
    let mut widths = vec![8, 16, 32, 64];
    if policy.features.contains(FeatureCX16) {
        widths.push(128);
    }
    widths
}

fn require(cx16: bool, align: i64, what: &str) {
    if !cx16 {
        panic!(
            "Unsupported {what} of i128: CMPXCHG16B needs the cx16 feature (x86-64-v2), libatomic \
             calls are not made"
        );
    }
    // Without an alignment, `cmpxchg` and `atomicrmw` have their size's.
    if align != 0 && align < 16 {
        panic!("Unsupported {what} of i128 aligned to {align}: CMPXCHG16B needs 16");
    }
}

fn half(
    cx: &mut RewriteContext<'_, GenericExtra>,
    block: BlockId,
    value: ValueId,
    index: i64,
) -> ValueId {
    cx.build_value(
        block,
        GenericOp::ExtractInteger,
        i64_type(),
        &[value],
        Indices::new(vec![index]),
    )
}

fn join(
    cx: &mut RewriteContext<'_, GenericExtra>,
    block: BlockId,
    low: ValueId,
    high: ValueId,
) -> ValueId {
    cx.build_value(
        block,
        GenericOp::JoinIntegers,
        i128_type(),
        &[low, high],
        Plain,
    )
}

fn member(
    cx: &mut RewriteContext<'_, GenericExtra>,
    block: BlockId,
    aggregate: ValueId,
    index: usize,
) -> ValueId {
    let ty = pair_fields()[index].clone();
    cx.build_value(
        block,
        GenericOp::ExtractValue,
        ty,
        &[aggregate],
        Indices::new(vec![index as i64]),
    )
}

/// The old value, success and state of the compare-exchange of 128 bits in place of `place`.
fn exchange(
    cx: &mut RewriteContext<'_, GenericExtra>,
    place: OperationId,
    pointer: ValueId,
    expected: (ValueId, ValueId),
    new: (ValueId, ValueId),
    properties: AtomicCmpXchg,
) -> (ValueId, ValueId, ValueId) {
    let block = cx.block_of(place);
    let state = input_state(cx.context, place);
    let results = build_values(
        cx.context,
        block,
        X86Op::CmpXchgPair,
        [pair_type().result_type(), Type::State],
        &[pointer, expected.0, expected.1, new.0, new.1, state],
        properties,
    );
    let (pair, state) = (results[0], results[1]);
    let low = member(cx, block, pair, 0);
    let high = member(cx, block, pair, 1);
    let old = join(cx, block, low, high);
    let success = member(cx, block, pair, 2);
    (old, success, state)
}

fn cas_result_fields() -> [LlvmType; 2] {
    [i128_type(), LlvmType::Integer(1)]
}

fn cas_result_type() -> LlvmType {
    LlvmType::Struct {
        fields: cas_result_fields().to_vec(),
        packed: false,
    }
}

fn gcd(a: u64, b: u64) -> u64 {
    if b == 0 { a } else { gcd(b, a % b) }
}

/// Store a whole compare-exchange result at its field offsets.
fn store_cas_result(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
    parts: (ValueId, ValueId),
) -> Result<(), String> {
    let GenericProps::Store(properties) = matchers::generic(cx.context, operation).clone() else {
        panic!("a store record");
    };
    if properties.volatile || properties.ordering.is_some() {
        return Err("Cannot split a volatile or atomic cmpxchg result store".into());
    }
    let block = cx.block_of(operation);
    let pointer = matchers::data_inputs(cx.context, operation)[1];
    let mut state = input_state(cx.context, operation);
    let cas_result = cas_result_type().to_llvm().expect("a data type");
    let alignment = if properties.align != 0 {
        properties.align as u64
    } else {
        cx.layout
            .abi_alignment(&cas_result.types, cas_result.get())
            .map_err(|e| format!("{e:?}"))?
    };
    let offsets = cx
        .layout
        .struct_layout(&cas_result.types, cas_result.get())
        .map_err(|e| format!("{e:?}"))?
        .field_offsets;
    for (value, offset) in [parts.0, parts.1].into_iter().zip(offsets) {
        let mut address = pointer;
        if offset != 0 {
            let pointer_type = cx.value_type(pointer);
            let amount = build_iconst(cx.context, cx.function, i64_type(), offset);
            address = cx.build_value(
                block,
                GenericOp::PtrAdd,
                &pointer_type,
                &[pointer, amount],
                Plain,
            );
        }
        let record = piece_properties(
            cx.context,
            GenericOp::Store,
            operation,
            Fields::new().align(gcd(alignment, offset) as i64),
        )?;
        state = build_values(
            cx.context,
            block,
            GenericOp::Store,
            [Type::State],
            &[value, address, state],
            record,
        )[0];
    }
    let old = state_result(cx.context, operation);
    cx.context.replace_uses_with(old, Some(state));
    cx.context.invalidate_operation(operation);
    Ok(())
}

/// Replace the readers of a whole compare-exchange result `value` with its `parts`: the
/// extractions, and stores of it. An edge passing it to one of `old_arguments` is left for the
/// caller.
fn replace_cas_readers(
    cx: &mut RewriteContext<'_, GenericExtra>,
    value: ValueId,
    parts: (ValueId, ValueId),
    old_arguments: Option<&HashSet<ValueId>>,
) -> Result<(), String> {
    let uses = cx.context.value(value).uses().to_vec();
    for use_ in uses {
        let operand = cx.context.operand(use_);
        let number = operand.number();
        match operand.owner {
            OperandOwner::Edge(edge) => {
                if let Some(old) = old_arguments {
                    let dest = cx.context.edge(edge).dest;
                    if old.contains(&cx.context.block(dest).arguments()[number]) {
                        // The edge's aggregate argument will be removed once its scalar
                        // operands have been wired.
                        continue;
                    }
                }
            }
            OperandOwner::Operation(reader) => {
                if cx.context.opcode(reader) == GenericOp::ExtractValue.id() {
                    let GenericProps::Indices(indices) = matchers::generic(cx.context, reader)
                    else {
                        panic!("an extractvalue's indices");
                    };
                    let [index] = indices.indices[..] else {
                        panic!("an extractvalue of one index");
                    };
                    let result = cx.result(reader);
                    let replacement = if index == 0 { parts.0 } else { parts.1 };
                    cx.context.replace_uses_with(result, Some(replacement));
                    cx.context.invalidate_operation(reader);
                    continue;
                }
                if cx.context.opcode(reader) == GenericOp::Store.id() && number == 0 {
                    store_cas_result(cx, reader, parts)?;
                    continue;
                }
            }
        }
        return Err("Unsupported use of a whole i128 cmpxchg result".into());
    }
    Ok(())
}

/// Give a PHI of a cmpxchg result separate old-value and success arguments.
pub fn split_cmpxchg_arguments(cx: &mut RewriteContext<'_, GenericExtra>) -> Result<bool, String> {
    let cas_result = cas_result_type().result_type();
    let blocks = cx.blocks();
    let mut arguments: Vec<(ValueId, (ValueId, ValueId))> = Vec::new();
    let inner = if blocks.len() >= 2 {
        &blocks[1..blocks.len() - 1]
    } else {
        &[]
    };
    for &block in inner {
        let existing = cx.context.block(block).arguments().to_vec();
        for argument in existing.into_iter().skip(1) {
            if cx.context.value(argument).ty == cas_result {
                let [old, success] = cas_result_fields().map(|t| t.result_type());
                let old = cx.context.add_argument(block, old);
                let success = cx.context.add_argument(block, success);
                arguments.push((argument, (old, success)));
            }
        }
    }
    if arguments.is_empty() {
        return Ok(false);
    }
    let by_argument: HashMap<ValueId, (ValueId, ValueId)> = arguments.iter().copied().collect();
    for &(argument, _) in &arguments {
        let ValueProducer::Block(block) = cx.context.value(argument).owner else {
            unreachable!("a block argument")
        };
        let number = cx.context.value(argument).number();
        for edge in cx.context.block(block).incoming().to_vec() {
            let operand = cx.context.edge(edge).operands()[number];
            let incoming = matchers::operand_value(cx.context, operand);
            let parts = match by_argument.get(&incoming) {
                Some(&parts) => parts,
                None => {
                    let source = cx.context.edge(edge).source;
                    let [old, success] = cas_result_fields();
                    let old = cx.build_value(
                        source,
                        GenericOp::ExtractValue,
                        &old,
                        &[incoming],
                        Indices::new(vec![0]),
                    );
                    let success = cx.build_value(
                        source,
                        GenericOp::ExtractValue,
                        &success,
                        &[incoming],
                        Indices::new(vec![1]),
                    );
                    (old, success)
                }
            };
            for part in [parts.0, parts.1] {
                cx.context.add_operand(OperandOwner::Edge(edge), Some(part));
            }
        }
    }
    let old: HashSet<ValueId> = by_argument.keys().copied().collect();
    for &(argument, parts) in &arguments {
        replace_cas_readers(cx, argument, parts, Some(&old))?;
    }
    for &(argument, _) in &arguments {
        cx.context.remove_block_argument(argument);
    }
    Ok(true)
}

/// A `cmpxchg` of i128 as `x86.cmpxchg_pair` of its halves.
fn lower_cmpxchg_pair(
    cx: &mut RewriteContext<'_, GenericExtra>,
    cmpxchg: OperationId,
    cx16: bool,
) -> bool {
    let result = cx.result(cmpxchg);
    let LlvmType::Struct { fields, .. } = cx.value_type(result) else {
        panic!("a cmpxchg without a struct result");
    };
    if fields[0] != i128_type() {
        return false;
    }
    let GenericProps::AtomicCmpXchg(properties) = matchers::generic(cx.context, cmpxchg).clone()
    else {
        panic!("a cmpxchg record");
    };
    require(cx16, properties.align, "cmpxchg");
    let block = cx.block_of(cmpxchg);
    let inputs = matchers::data_inputs(cx.context, cmpxchg);
    let (pointer, expected, new) = (inputs[0], inputs[1], inputs[2]);
    let expected_low = half(cx, block, expected, 0);
    let expected_high = half(cx, block, expected, 1);
    let new_low = half(cx, block, new, 0);
    let new_high = half(cx, block, new, 1);
    let (old, success, state) = exchange(
        cx,
        cmpxchg,
        pointer,
        (expected_low, expected_high),
        (new_low, new_high),
        *properties,
    );
    replace_cas_readers(cx, result, (old, success), None).unwrap_or_else(|e| panic!("{e}"));
    let cmpxchg_state = state_result(cx.context, cmpxchg);
    cx.context.replace_uses_with(cmpxchg_state, Some(state));
    cx.context.invalidate_operation(cmpxchg);
    true
}

/// An atomic load of i128: a vector load, or a compare-exchange.
fn lower_atomic_load_pair(
    cx: &mut RewriteContext<'_, GenericExtra>,
    load: OperationId,
    cx16: bool,
    vector_atomic: bool,
) -> bool {
    let GenericProps::Load(properties) = matchers::generic(cx.context, load) else {
        return false;
    };
    let Some(ordering) = properties.ordering else {
        return false;
    };
    let properties = properties.clone();
    let result = cx.result(load);
    if cx.value_type(result) != i128_type() {
        return false;
    }
    require(cx16, properties.align, "atomic load");
    let block = cx.block_of(load);
    let pointer = matchers::data_inputs(cx.context, load)[0];
    let (old, state) = if vector_atomic {
        // Volatile keeps it one access, and in the state chain.
        let mut vector_load = Load::new();
        vector_load.align = properties.align;
        vector_load.volatile = true;
        let state = input_state(cx.context, load);
        let results = build_values(
            cx.context,
            block,
            GenericOp::Load,
            [halves_type().result_type(), Type::State],
            &[pointer, state],
            vector_load,
        );
        let (vector, state) = (results[0], results[1]);
        let mut elements = Vec::new();
        for index in 0..2 {
            let position = build_iconst(cx.context, cx.function, i64_type(), index);
            elements.push(cx.build_value(
                block,
                GenericOp::ExtractElement,
                i64_type(),
                &[vector, position],
                Plain,
            ));
        }
        (join(cx, block, elements[0], elements[1]), state)
    } else {
        let ordering = match ordering {
            AtomicOrdering::Unordered => AtomicOrdering::Monotonic,
            other => other,
        };
        let zero = build_iconst(cx.context, cx.function, i64_type(), 0);
        let mut exchange_properties = AtomicCmpXchg::new(ordering, ordering);
        exchange_properties.align = properties.align;
        exchange_properties.volatile = properties.volatile;
        exchange_properties.sync_scope = properties.sync_scope.clone();
        let (old, _success, state) = exchange(
            cx,
            load,
            pointer,
            (zero, zero),
            (zero, zero),
            exchange_properties,
        );
        (old, state)
    };
    cx.context.replace_uses_with(result, Some(old));
    let load_state = state_result(cx.context, load);
    cx.context.replace_uses_with(load_state, Some(state));
    cx.context.invalidate_operation(load);
    true
}

/// An atomic store of i128: a vector store, or an exchange.
fn lower_atomic_store_pair(
    cx: &mut RewriteContext<'_, GenericExtra>,
    store: OperationId,
    cx16: bool,
    vector_atomic: bool,
) -> bool {
    let GenericProps::Store(properties) = matchers::generic(cx.context, store) else {
        return false;
    };
    let Some(ordering) = properties.ordering else {
        return false;
    };
    let properties = properties.clone();
    let inputs = matchers::data_inputs(cx.context, store);
    let (value, pointer) = (inputs[0], inputs[1]);
    if cx.value_type(value) != i128_type() {
        return false;
    }
    require(cx16, properties.align, "atomic store");
    let block = cx.block_of(store);
    let state = if vector_atomic {
        let mut vector = build_poison(cx.context, cx.function, &halves_type());
        for index in 0..2 {
            let part = half(cx, block, value, index);
            let position = build_iconst(cx.context, cx.function, i64_type(), index);
            vector = cx.build_value(
                block,
                GenericOp::InsertElement,
                halves_type(),
                &[vector, part, position],
                Plain,
            );
        }
        let mut vector_store = Store::new();
        vector_store.align = properties.align;
        vector_store.volatile = true;
        let state = input_state(cx.context, store);
        let mut state = build_values(
            cx.context,
            block,
            GenericOp::Store,
            [Type::State],
            &[vector, pointer, state],
            vector_store,
        )[0];
        if ordering == AtomicOrdering::SequentiallyConsistent {
            let mut fence = Fence::new(ordering);
            fence.sync_scope = properties.sync_scope.clone();
            state = build_values(
                cx.context,
                block,
                GenericOp::Fence,
                [Type::State],
                &[state],
                fence,
            )[0];
        }
        state
    } else {
        let ordering = match ordering {
            AtomicOrdering::Unordered => AtomicOrdering::Monotonic,
            other => other,
        };
        let mut rmw = AtomicRmw::new("xchg".to_string(), ordering);
        rmw.align = properties.align;
        rmw.volatile = properties.volatile;
        rmw.sync_scope = properties.sync_scope.clone();
        let state = input_state(cx.context, store);
        build_values(
            cx.context,
            block,
            GenericOp::AtomicRmw,
            [i128_type().result_type(), Type::State],
            &[pointer, value, state],
            rmw,
        )[1]
    };
    let store_state = state_result(cx.context, store);
    cx.context.replace_uses_with(store_state, Some(state));
    cx.context.invalidate_operation(store);
    true
}

pub fn atomic_pair_rules(policy: &X86Policy) -> Vec<RewriteRule<GenericExtra>> {
    let cx16 = policy.features.contains(FeatureCX16);
    // Whether an aligned 16-byte vector access is atomic: with AVX, as Intel and AMD document and
    // LLVM relies on.
    let vector_atomic = policy.features.contains(FeatureAVX);
    vec![
        RewriteRule::new("lower_cmpxchg_pair", move |cx, operation| {
            lower_cmpxchg_pair(cx, operation, cx16)
        })
        .on_operations(&[GenericOp::AtomicCmpXchg]),
        RewriteRule::new("lower_atomic_load_pair", move |cx, operation| {
            lower_atomic_load_pair(cx, operation, cx16, vector_atomic)
        })
        .on_operations(&[GenericOp::Load]),
        RewriteRule::new("lower_atomic_store_pair", move |cx, operation| {
            lower_atomic_store_pair(cx, operation, cx16, vector_atomic)
        })
        .on_operations(&[GenericOp::Store]),
    ]
}
