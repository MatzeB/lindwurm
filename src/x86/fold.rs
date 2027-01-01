//! Folding loads into the instructions that read them (Python `x86/mutate.py:fold_constant_loads`,
//! `x86/flags.py:fold_compared_loads`), with the register/memory form pairs of
//! `gen_tables/folds.rs`.

use crate::graph::loops::compute_loopinfo;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandOwner, OperationId, Trait, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::x86::access::operand_value;
use crate::x86::builder::{Address, Input, MachineBuilder, operand_constraint};
use crate::x86::extension_analysis::{memory_property, opcode_of};
use crate::x86::gen_tables::folds::{FOLD_COMPARISON, RELOAD_FOLDS};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, ConstantAddress, PropValue, Relocation};
use crate::x86::registers::{CLS_VR128, RegisterUnits, sub_8bit_hi, sub_xmm, sub_ymm};
use std::sync::OnceLock;

type Renames = Vec<(&'static str, &'static str)>;
/// By register opcode and folded operand: the memory opcode and its operand renames.
type ReloadFolds = HashMap<(Opcode, &'static str), (Opcode, Renames)>;

fn reload_folds() -> &'static ReloadFolds {
    static FOLDS: OnceLock<ReloadFolds> = OnceLock::new();
    FOLDS.get_or_init(|| {
        RELOAD_FOLDS
            .iter()
            .map(|&(register, operand, memory, renames)| {
                ((register, operand), (memory, renames.to_vec()))
            })
            .collect()
    })
}

fn self_test_fold(opcode: Opcode) -> Option<Opcode> {
    Some(match opcode {
        TEST8rr => CMP8mi,
        TEST16rr => CMP16mi,
        TEST32rr => CMP32mi,
        TEST64rr => CMP64mi32,
        _ => return None,
    })
}

/// The named register operands of an instruction, with their operand indices.
fn named_registers(opcode: Opcode) -> Vec<(&'static str, usize)> {
    opcode
        .info()
        .operands()
        .iter()
        .filter_map(|spec| match *spec {
            OperandSpec::ReadRegister { name, operand, .. } if !name.is_empty() => {
                Some((name, usize::from(operand)))
            }
            _ => None,
        })
        .collect()
}

fn operand_class(
    cx: &Context,
    operation: OperationId,
    number: usize,
) -> Option<crate::mir::ClassConstraint> {
    match cx
        .properties::<OperationProperties>(operation)?
        .operand_constraints
        .get(number)?
    {
        Some(Type::Class(class)) => Some(*class),
        _ => None,
    }
}

/// The memory form of `opcode` for its register operand `index`, and its operand renames.
pub(super) fn reload_form(opcode: Opcode, index: usize) -> Option<&'static (Opcode, Renames)> {
    let (name, _) = named_registers(opcode)
        .into_iter()
        .find(|&(_, at)| at == index)?;
    reload_folds().get(&(opcode, name))
}

/// Read operand `index` of `operation` as `form`, a memory form with its operand renames, from
/// the address of `load`, base and index registers included, in `state`. Returns the
/// replacement; the caller gives the readers of the load's state its state result.
pub(super) fn fold_operand_from(
    cx: &mut Context,
    function: &MIFunction,
    operation: OperationId,
    index: usize,
    load: OperationId,
    form: (Opcode, Renames),
    state: ValueId,
) -> Option<OperationId> {
    let source = memory_property(cx, load, "src")?.clone();
    if let Some(constant) = &source.address
        && let AddressTarget::FrameSlot(name) = &constant.target
    {
        // A read that is wider than its slot.
        let access = form.0.info().operands().iter().find_map(|s| match s {
            OperandSpec::Address { bits, .. } => Some(i64::from(*bits)),
            _ => None,
        })?;
        let slot = function.stack_objects.iter().find(|s| &s.name == name);
        if slot.is_some_and(|s| access > 8 * s.size_bytes as i64) {
            return None;
        }
    }
    let register = |n: i32| (n >= 0).then(|| Input::Now(operand_value(cx, load, n as usize)));
    let address = Address {
        constant: source.address.clone(),
        base: register(source.base),
        index: register(source.index),
        scale: source.scale,
        segment: source.segment,
    };
    fold_operand(cx, operation, index, address, state, Some(form))
}

/// Read operand `index` of `operation` from `address` instead, in `state`: the memory form of
/// the instruction in its place, `form` if given. None if there is no such form.
fn fold_operand(
    cx: &mut Context,
    operation: OperationId,
    index: usize,
    address: Address,
    state: ValueId,
    form: Option<(Opcode, Renames)>,
) -> Option<OperationId> {
    let opcode = opcode_of(cx, operation)?;
    let registers = named_registers(opcode);
    let folded = registers
        .iter()
        .find(|&&(_, at)| at == index)
        .map(|&(name, _)| name);
    let value = operand_value(cx, operation, index);
    let repeated = cx
        .operation(operation)
        .operands()
        .iter()
        .filter(|&&o| cx.operand(o).value == Some(value))
        .count()
        > 1;
    let self_test = self_test_fold(opcode).filter(|_| repeated);
    let (memory, renames): (Opcode, Renames) = match self_test {
        Some(memory) => (memory, Vec::new()),
        None => {
            // Folding only one occurrence still needs a reload for the other.
            if repeated {
                return None;
            }
            match form {
                Some(form) => form,
                None => reload_folds().get(&(opcode, folded?))?.clone(),
            }
        }
    };
    if let Some(class) = operand_class(cx, operation, index) {
        // That byte is at offset 1 in the slot; the fold reads offset 0.
        if class.subregister == Some(sub_8bit_hi) {
            return None;
        }
        // The memory form would read past the value's slot.
        if class.outer.is_some() {
            return None;
        }
    }
    let block = cx.operation(operation).block?;
    let mut builder = MachineBuilder::new(memory, block).before(operation);
    // Immediates, such as the one a `cmp` or `test` compares with; a self-test compares with zero.
    let old_layout = opcode.info().properties();
    for field in memory.info().properties() {
        if matches!(field.kind, PropKind::Address(_)) {
            continue;
        }
        if self_test.is_some() {
            builder = builder.value(field.name, PropValue::Int(0));
        } else if let Some(position) = old_layout.iter().position(|f| f.name == field.name) {
            let value = cx.properties::<OperationProperties>(operation)?.fields()[position].clone();
            builder = builder.value(field.name, value);
        }
    }
    let mut old_results = Vec::new();
    let mut moved_low_half: Vec<(usize, usize)> = Vec::new();
    for spec in memory.info().operands() {
        match *spec {
            OperandSpec::ReadState { .. } => builder = builder.state(Input::Now(state)),
            OperandSpec::ReadRegister { name, operand, .. } => {
                let source_name = renames
                    .iter()
                    .find(|(from, _)| *from == name)
                    .map_or(name, |&(_, to)| to);
                let &(_, source) = registers.iter().find(|&&(n, _)| n == source_name)?;
                builder = builder.reg(name, Input::Now(operand_value(cx, operation, source)));
                moved_low_half.push((source, usize::from(operand)));
            }
            OperandSpec::Address { name, .. } => {
                builder = builder.address(name, address.clone());
            }
            _ => {}
        }
    }
    // Python builds the replacement outside of a block, which adds no frame state operand.
    builder = builder.without_frame_state();
    for spec in opcode.info().operands() {
        if let OperandSpec::WriteRegister { result, .. } = *spec {
            old_results.push(cx.operation(operation).results()[usize::from(result)]);
        }
    }
    let built = builder.build(cx).ok()?;
    // Operands that read the XMM or YMM register inside a wider value keep doing so.
    for (source, target) in moved_low_half {
        if let Some(old) = operand_class(cx, operation, source)
            && (old.subregister == Some(sub_xmm) || old.subregister == Some(sub_ymm))
        {
            let op = built.op;
            if let Some(properties) = cx.properties_mut::<OperationProperties>(op)
                && let Some(Some(Type::Class(new))) =
                    properties.operand_constraints.stored_mut().get_mut(target)
            {
                new.class = old.class;
                new.subregister = old.subregister;
            }
        }
    }
    // The register form's results, in the same order.
    let mut new_results = Vec::new();
    for spec in memory.info().operands() {
        if let OperandSpec::WriteRegister { result, .. } = *spec {
            new_results.push(cx.operation(built.op).results()[usize::from(result)]);
        }
    }
    for (old, new) in old_results.into_iter().zip(new_results) {
        // The result is the same value, so it keeps its class too: an EVEX form could write more
        // registers than the VEX form it replaces.
        if let (Type::Class(old), Type::Class(new_class)) = (&cx.value(old).ty, &cx.value(new).ty)
            && old.class != new_class.class
        {
            let mut kept = *new_class;
            kept.class = old.class;
            cx.set_value_type(new, Type::Class(kept));
        }
        cx.replace_uses_with(old, Some(new));
        // The result is the same value in the memory form, so it keeps its name.
        if cx.value_name(new).is_none() {
            cx.copy_value_name(old, new);
        }
    }
    cx.invalidate_operation(operation);
    Some(built.op)
}

// Loads of whole vectors from the constant pool, and scalar ones.
fn is_pool_load(opcode: Opcode) -> bool {
    matches!(opcode, MOVUPSrm | VMOVUPSrm | VMOVUPSYrm | VMOVUPSZrm)
}

fn is_scalar_pool_load(opcode: Opcode) -> bool {
    matches!(opcode, MOVSSrm | MOVSDrm | VMOVSSrm | VMOVSDrm)
}

/// Blocks in loops containing an operation that destroys every XMM choice.
fn clobbering_loop_blocks(cx: &Context, function: &MIFunction) -> HashSet<BlockId> {
    let clobbers_bank = |operation: OperationId| -> bool {
        let mut units = RegisterUnits::EMPTY;
        for &result in cx.operation(operation).results() {
            if let Type::Register(fixed) = &cx.value(result).ty {
                units.insert(&fixed.register.units());
            }
        }
        if let Some(PropValue::Clobbers(mask)) = opcode_of(cx, operation).and_then(|opcode| {
            let position = opcode
                .info()
                .properties()
                .iter()
                .position(|f| f.name == "clobbers")?;
            cx.properties::<OperationProperties>(operation)?
                .fields()
                .get(position)
        }) {
            units.insert(mask);
        }
        !units.is_empty() && CLS_VR128.members().all(|r| r.units().intersects(&units))
    };
    let clobbering: Vec<BlockId> = function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|&b| cx.block(b).operations().iter().any(|&o| clobbers_bank(o)))
        .collect();
    if clobbering.is_empty() {
        return HashSet::default();
    }
    let entry = function.entry(cx).expect("an entry block");
    let loops = compute_loopinfo(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    let mut affected = HashSet::default();
    for block in clobbering {
        let mut current = loops.node_to_loop.get(&block).copied();
        while let Some(id) = current {
            if loops.loops[id.0].parent.is_none() || affected.contains(&id) {
                break;
            }
            affected.insert(id);
            current = loops.loops[id.0].parent;
        }
    }
    loops
        .order
        .iter()
        .copied()
        .filter(|b| affected.contains(&loops.node_to_loop[b]))
        .collect()
}

/// Direct folds, one reader per block, without widening the pool read.
fn scalar_pool_users(
    cx: &Context,
    result: ValueId,
    width: i16,
) -> Option<Vec<crate::ir::OperandId>> {
    let mut users = Vec::new();
    let mut blocks: HashSet<BlockId> = HashSet::default();
    for &use_ in cx.value(result).uses() {
        let OperandOwner::Operation(user) = cx.operand(use_).owner else {
            return None;
        };
        let opcode = opcode_of(cx, user)?;
        let user_block = cx.operation(user).block?;
        if cx.has_trait(user, &Trait::Unscheduled)
            || blocks.contains(&user_block)
            || cx
                .operation(user)
                .operands()
                .iter()
                .filter(|&&o| cx.operand(o).value == Some(result))
                .count()
                != 1
        {
            return None;
        }
        let number = cx.operand(use_).number();
        let register = named_registers(opcode)
            .into_iter()
            .find(|&(_, at)| at == number)
            .map(|(name, _)| name);
        let entry = register.and_then(|name| reload_folds().get(&(opcode, name)));
        let class = operand_class(cx, user, number);
        let (memory, _) = entry?;
        let class = class?;
        if class.outer.is_some()
            || class.subregister.is_some()
            || memory
                .info()
                .operands()
                .iter()
                .any(|s| matches!(s, OperandSpec::Address { bits, .. } if *bits != width))
        {
            return None;
        }
        users.push(use_);
        blocks.insert(user_block);
    }
    (!users.is_empty()).then_some(users)
}

/// The operand that reads the pool at `constant`.
fn pool_address(constant: &ConstantAddress) -> Address {
    Address {
        constant: Some(constant.clone()),
        scale: 1,
        ..Address::default()
    }
}

/// The kinds of constant load [`fold_constant_loads`] makes (Python's `vector`, `scalar_local`
/// and `scalar_loop`).
#[derive(Clone, Copy, Debug)]
pub struct ConstantLoadFolds {
    /// A vector constant into its sole reader.
    pub vector: bool,
    /// A scalar constant into its sole reader in its block.
    pub scalar_local: bool,
    /// A scalar constant into the readers in loops that clobber registers.
    pub scalar_loop: bool,
}

impl Default for ConstantLoadFolds {
    fn default() -> Self {
        Self {
            vector: true,
            scalar_local: true,
            scalar_loop: true,
        }
    }
}

/// Read a constant from the pool in the instruction that uses it, where that is its only use and
/// in its block: `paddd .Lconst(%rip)` in place of a `movups` to a register. `folds` allows the
/// kinds.
pub fn fold_constant_loads(
    cx: &mut Context,
    function: &MIFunction,
    folds: ConstantLoadFolds,
) -> bool {
    let mut changed = false;
    let mut clobbering: Option<HashSet<BlockId>> = None;
    for block in function.blocks(cx).to_vec() {
        for load in cx.block(block).operations().to_vec() {
            if !cx.operation_exists(load) {
                continue;
            }
            let Some(opcode) = opcode_of(cx, load) else {
                continue;
            };
            let scalar = is_scalar_pool_load(opcode);
            if (!is_pool_load(opcode) && !scalar) || cx.operation(load).operands().len() != 1 {
                continue;
            }
            if !(if scalar {
                folds.scalar_local || folds.scalar_loop
            } else {
                folds.vector
            }) {
                continue;
            }
            let state = operand_value(cx, load, 0);
            if !is_arbitrary(cx, state) {
                continue;
            }
            let Some(address) = memory_property(cx, load, "src").cloned() else {
                continue;
            };
            let Some(constant) = address.address.clone() else {
                continue;
            };
            if constant.relocation != Relocation::RipRel
                || address.base != -1
                || address.index != -1
            {
                continue;
            }
            let width = opcode
                .info()
                .operands()
                .iter()
                .find_map(|s| match s {
                    OperandSpec::Address { bits, .. } => Some(*bits),
                    _ => None,
                })
                .unwrap_or(0);
            let dst = opcode
                .info()
                .operands()
                .iter()
                .find_map(|s| match s {
                    OperandSpec::WriteRegister {
                        name: "dst",
                        result,
                        ..
                    } => Some(usize::from(*result)),
                    _ => None,
                })
                .expect("a destination");
            let result = cx.operation(load).results()[dst];
            if cx
                .operation(load)
                .results()
                .iter()
                .any(|&r| r != result && !cx.value(r).uses().is_empty())
            {
                continue;
            }
            if scalar {
                let Some(uses) = scalar_pool_users(cx, result, width) else {
                    continue;
                };
                let single_here = uses.len() == 1
                    && matches!(cx.operand(uses[0]).owner, OperandOwner::Operation(o) if cx.operation(o).block == Some(block));
                if !(if single_here {
                    folds.scalar_local
                } else {
                    folds.scalar_loop
                }) {
                    continue;
                }
                if !single_here {
                    if clobbering.is_none() {
                        clobbering = Some(clobbering_loop_blocks(cx, function));
                    }
                    let blocks = clobbering.as_ref().expect("computed");
                    if uses.iter().any(|&u| {
                        !matches!(cx.operand(u).owner, OperandOwner::Operation(o)
                            if cx.operation(o).block.is_some_and(|b| blocks.contains(&b)))
                    }) {
                        continue;
                    }
                }
                for use_ in uses {
                    let OperandOwner::Operation(user) = cx.operand(use_).owner else {
                        continue;
                    };
                    let number = cx.operand(use_).number();
                    fold_operand(cx, user, number, pool_address(&constant), state, None)
                        .expect("a fold");
                }
            } else {
                let [use_] = cx.value(result).uses() else {
                    continue;
                };
                let use_ = *use_;
                let OperandOwner::Operation(user) = cx.operand(use_).owner else {
                    continue;
                };
                if cx.operation(user).block != Some(block)
                    || cx.has_trait(user, &Trait::Unscheduled)
                {
                    continue;
                }
                let number = cx.operand(use_).number();
                if fold_operand(cx, user, number, pool_address(&constant), state, None).is_none() {
                    continue;
                }
            }
            for operand in cx.operation(load).operands().to_vec() {
                cx.set_operand(operand, None);
            }
            cx.invalidate_operation(load);
            changed = true;
        }
    }
    changed
}

/// Whether one of `values` is computed from a result of `operation` in its block.
pub(super) fn depends_on_operation(
    cx: &Context,
    values: &[ValueId],
    operation: OperationId,
) -> bool {
    let block = cx.operation(operation).block;
    let mut seen: HashSet<OperationId> = HashSet::default();
    let mut work: Vec<ValueId> = values.to_vec();
    while let Some(value) = work.pop() {
        let crate::ir::ValueProducer::Operation(owner) = cx.value(value).owner else {
            continue;
        };
        if cx.operation(owner).block != block {
            continue;
        }
        if owner == operation {
            return true;
        }
        if !seen.insert(owner) {
            continue;
        }
        work.extend(
            cx.operation(owner)
                .operands()
                .iter()
                .filter_map(|&o| cx.operand(o).value),
        );
    }
    false
}

fn spec_operand(opcode: Opcode, name: &str) -> Option<OperandSpec> {
    opcode
        .info()
        .operands()
        .iter()
        .copied()
        .find(|s| s.name() == name)
}

fn is_anti_dependency_state(opcode: Opcode) -> bool {
    opcode
        .info()
        .operands()
        .iter()
        .any(|s| matches!(s, OperandSpec::AntiDependencyState { .. }))
}

fn fold_compared_load(cx: &mut Context, compare: OperationId) -> bool {
    let Some(opcode) = opcode_of(cx, compare) else {
        return false;
    };
    if cx.has_trait(compare, &Trait::Unscheduled) || cx.operation(compare).results().len() != 1 {
        return false;
    }
    for memory_left in [true, false] {
        let Some(OperandSpec::ReadRegister {
            operand,
            constraint,
            ..
        }) = spec_operand(opcode, if memory_left { "src1" } else { "src2" })
        else {
            continue;
        };
        let number = usize::from(operand);
        let value = operand_value(cx, compare, number);
        let crate::ir::ValueProducer::Operation(load) = cx.value(value).owner else {
            continue;
        };
        if cx.operation(load).block != cx.operation(compare).block {
            continue;
        }
        let Some(load_opcode) = opcode_of(cx, load) else {
            continue;
        };
        let Some(&(_, _, _, memory)) = FOLD_COMPARISON
            .iter()
            .find(|&&(l, c, left, _)| l == load_opcode && c == opcode && left == memory_left)
        else {
            continue;
        };
        if cx.has_trait(load, &Trait::Unscheduled)
            || cx.operation(load).results().len() != 2
            || !is_anti_dependency_state(load_opcode)
            || !is_anti_dependency_state(memory)
        {
            continue;
        }
        let dst = load_opcode
            .info()
            .operands()
            .iter()
            .find_map(|s| match s {
                OperandSpec::WriteRegister { result, .. } => Some(usize::from(*result)),
                _ => None,
            })
            .expect("a destination");
        let loaded = cx.operation(load).results()[dst];
        if value != loaded || cx.value(loaded).uses().len() != 1 {
            continue;
        }
        let Type::Class(default) = operand_constraint(constraint) else {
            continue;
        };
        let Some(actual) = operand_class(cx, compare, number) else {
            continue;
        };
        if !(actual.class == default.class
            && actual.subregister == default.subregister
            && actual.outer.is_none())
        {
            continue;
        }
        let others: Vec<ValueId> = (0..cx.operation(compare).operands().len())
            .filter(|&i| i != number)
            .map(|i| operand_value(cx, compare, i))
            .collect();
        if depends_on_operation(cx, &others, load) {
            continue;
        }
        replace_with_memory_comparison(cx, compare, load, memory, memory_left, &others);
        return true;
    }
    false
}

fn replace_with_memory_comparison(
    cx: &mut Context,
    compare: OperationId,
    load: OperationId,
    memory: Opcode,
    memory_left: bool,
    others: &[ValueId],
) {
    let load_opcode = opcode_of(cx, load).expect("a load");
    let address = memory_property(cx, load, "src")
        .expect("an address")
        .clone();
    let state = operand_value(cx, load, 0);
    let operand = |n: i32| (n >= 0).then(|| Input::Now(operand_value(cx, load, n as usize)));
    let frame = {
        let last = cx.operation(load).operands().last().copied();
        address
            .address
            .as_ref()
            .filter(|c| c.relocation == Relocation::StackAddress)
            .and_then(|_| last.and_then(|l| cx.operand(l).value))
    };
    let immediate = crate::x86::extension_analysis::property(cx, compare, "src2").cloned();
    let block = cx.operation(compare).block.expect("a placed comparison");
    let memory_is_immediate = memory
        .info()
        .operands()
        .iter()
        .any(|s| matches!(s, OperandSpec::Immediate { name: "src2", .. }));
    let mut builder = MachineBuilder::new(memory, block)
        .before(compare)
        .state(Input::Now(state));
    if memory_is_immediate {
        if let Some(value) = immediate {
            builder = builder.value("src2", value);
        }
    } else {
        builder = builder.reg(
            if memory_left { "src2" } else { "src1" },
            Input::Now(others[0]),
        );
    }
    builder = builder.address(
        if memory_left { "src1" } else { "src2" },
        Address {
            constant: address.address.clone(),
            base: operand(address.base),
            index: operand(address.index),
            scale: address.scale,
            segment: address.segment,
        },
    );
    // The load's frame-state operand is not carried over.
    let _ = frame;
    builder = builder.without_frame_state();
    let built = builder.build(cx).expect("a memory comparison");
    let flags = built.result("eflags");
    let compare_result = cx.operation(compare).results()[0];
    cx.replace_uses_with(compare_result, Some(flags));
    let load_state = load_opcode
        .info()
        .operands()
        .iter()
        .find_map(|s| match s {
            OperandSpec::AntiDependencyState { result } => Some(usize::from(*result)),
            _ => None,
        })
        .expect("a state result");
    let old_state = cx.operation(load).results()[load_state];
    cx.replace_uses_with(old_state, built.state());
    cx.invalidate_operation(compare);
    cx.invalidate_operation(load);
}

/// Read memory in the integer CMP or TEST that is the only reader of a load in its block.
pub fn fold_compared_loads(cx: &mut Context, function: &MIFunction) {
    let folding: HashSet<Opcode> = FOLD_COMPARISON.iter().map(|&(_, c, _, _)| c).collect();
    for block in function.blocks(cx).to_vec() {
        for operation in cx.block(block).operations().to_vec() {
            if cx.operation_exists(operation)
                && cx.operation(operation).block == Some(block)
                && opcode_of(cx, operation).is_some_and(|o| folding.contains(&o))
            {
                fold_compared_load(cx, operation);
            }
        }
    }
}
