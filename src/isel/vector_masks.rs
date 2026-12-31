//! Vector masks as integer lanes, before vector legalization (Python's `isel/vector_masks.py`).
//!
//! `lower_vector_masks` replaces `<N x i1>` values by `<N x iW>` integer masks, each lane all ones
//! or all zeros, as packed compares produce them; W is the lane width of the compare that makes a
//! mask ([`MaskTarget::compare_width`]). Masks connected through mask operations form a group, and
//! a group is rewritten only where every operation that makes or reads one of its masks has an
//! integer form: made by `icmp`/`fcmp` (kept, read by a `sext` to their width), by `trunc` of an
//! integer vector (`0 - (x & 1)`), by `and`/`or`/`xor`, `select`, `freeze`, `shufflevector` and
//! `insertelement` of masks, or as block arguments; read by a `select` of data (a blend), by
//! `zext`/`sext`, `extractelement` (the lane's bit of the mask's sign bits), a `bitcast` to `iN`
//! and the `or`, `and` and `xor` reductions (the target's `movmsk` on each 128-bit chunk), and by
//! masked loads and stores the target keeps. Groups with anything else stay `<N x i1>`, as do
//! those with a mask in `exclude`.
use super::masked_memory::{masked_kind, masked_parts, set_masked_mask};
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, matchers};
use super::vector_components::{is_constant_operation, vector_components};
use crate::hash::{HashMap, HashSet};
use crate::ir::{OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::generic_build::{ResultType, build};
use crate::mir::generic::Compare;
use crate::mir::generic::{Fields, Predicate};
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;

/// What the target compares and how it reads a mask's sign bits.
pub trait MaskTarget {
    /// The lane width of the mask a vector `icmp`/`fcmp` makes, none if it has no packed form.
    fn compare_width<X>(&self, cx: &RewriteContext<'_, X>, compare: OperationId) -> Option<u32>;
    /// Lower a scalar bitcast, extract or reduction from the all-ones or zero lanes.
    /// None keeps the shared sign-bit path. The caller replaces the reader and threads state.
    fn read_mask_bits<X>(
        &self,
        _cx: &mut RewriteContext<'_, X>,
        _user: OperationId,
        _lanes: ValueId,
    ) -> Option<ValueId> {
        None
    }
    /// The intrinsic returning an `i32` with the sign bit of each lane of a 128-bit mask of
    /// `width`-bit lanes, and the vector type it takes.
    fn movmsk(&self, width: u32) -> Option<(&'static str, LlvmType)>;
    /// An intrinsic that takes the sign bits of all lanes of a mask of type `ty` at once, lane 0
    /// lowest, and the bits of the integer it returns; none where the chunks of `movmsk()` take
    /// them.
    fn whole_movmsk(&self, _ty: &LlvmType) -> Option<(&'static str, u32)> {
        None
    }
    /// An intrinsic that makes the lanes of a mask of type `ty` (`<N x i1>`) from the bits of an
    /// `iN`, lane 0 from bit 0, and the lane width it makes them at, one of `read` where the
    /// target can; none where a mask made so stays `<N x i1>`. Whether there is one does not
    /// depend on `read`.
    #[allow(clippy::wrong_self_convention)] // Python's `MaskTarget.from_bits()`.
    fn from_bits(&self, _ty: &LlvmType, _read: &[u32]) -> Option<(&'static str, u32)> {
        None
    }
    /// For a target call that reads a mask under its own rules, which the target selects only
    /// with an integer mask, the index of its mask argument and the lane width it reads the mask
    /// at; none for others.
    fn mask_argument<X>(
        &self,
        _cx: &RewriteContext<'_, X>,
        _call: OperationId,
    ) -> Option<(usize, u32)> {
        None
    }
}

type Cx<'a, 'b, X> = &'a mut RewriteContext<'b, X>;

fn vector_of(count: u64, bits: u32) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(LlvmType::Integer(bits)),
    }
}

fn is_mask<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> bool {
    cx.context.value(value).ty != Type::State
        && matches!(cx.value_type(value), LlvmType::Vector { element, .. } if *element == LlvmType::Integer(1))
}

fn is_constant<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> bool {
    matchers::defining_op(cx.context, value)
        .is_some_and(|o| is_constant_operation(cx.context.opcode(o)))
}

/// The lanes of a constant mask, none for an undefined one; no answer for a mask not constant.
pub fn constant_mask<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<Vec<Option<bool>>> {
    let LlvmType::Vector { count, .. } = cx.value_type(value) else {
        return None;
    };
    let count = count as usize;
    if matchers::is_undef_or_poison(cx.context, value) {
        return Some(vec![None; count]);
    }
    if !matchers::matches(cx.context, value, &[GenericOp::Constant]) {
        return None;
    }
    if matchers::is_zeroinitializer(cx.context, value) {
        return Some(vec![Some(false); count]);
    }
    (0..count)
        .map(|lane| {
            let (_, text) = matchers::vector_constant_lane(cx.context, value, lane)?;
            match text.as_str() {
                "true" => Some(Some(true)),
                "false" => Some(Some(false)),
                "undef" | "poison" => Some(None),
                other => other
                    .parse::<BigInt>()
                    .ok()
                    .map(|n| Some(n != BigInt::from(0))),
            }
        })
        .collect()
}

fn element_bits(ty: &LlvmType) -> Option<u32> {
    match ty {
        LlvmType::Integer(bits) if [8, 16, 32, 64].contains(bits) => Some(*bits),
        LlvmType::Float => Some(32),
        LlvmType::Double => Some(64),
        _ => None,
    }
}

pub fn element_type_of(ty: &LlvmType) -> LlvmType {
    vector_element(ty).clone()
}

pub fn lanes_of_vector(ty: &LlvmType) -> u64 {
    lanes_of(ty)
}

fn vector_element(ty: &LlvmType) -> &LlvmType {
    match ty {
        LlvmType::Vector { element, .. } => element,
        other => panic!("{other} is not a vector"),
    }
}

fn lanes_of(ty: &LlvmType) -> u64 {
    match ty {
        LlvmType::Vector { count, .. } => *count,
        other => panic!("{other} is not a vector"),
    }
}

const MASK_LOGIC: [GenericOp; 4] = [
    GenericOp::And,
    GenericOp::Or,
    GenericOp::Xor,
    GenericOp::Freeze,
];
const REDUCTIONS: [&str; 3] = ["or", "and", "xor"];

#[derive(Default)]
struct State {
    width: HashMap<ValueId, u32>,
    new: HashMap<ValueId, ValueId>,
    converted: HashMap<(ValueId, u32), ValueId>,
    dead: Vec<OperationId>,
    bits: HashMap<ValueId, ValueId>,
}

fn name_of<X>(cx: &RewriteContext<'_, X>, op: OperationId) -> Option<GenericOp> {
    GenericOp::from_id(cx.context.opcode(op))
}

fn data_bits<X>(cx: &RewriteContext<'_, X>, ty: &LlvmType) -> Option<u32> {
    match vector_element(ty) {
        LlvmType::Pointer { address_space } => cx
            .layout
            .pointer_size_bits(*address_space)
            .ok()
            .map(|b| b as u32),
        other => element_bits(other),
    }
}

/// Whether `operation`, defining a mask, has an integer form.
fn makes_mask<X, T: MaskTarget>(
    cx: &RewriteContext<'_, X>,
    target: &T,
    operation: OperationId,
) -> bool {
    match name_of(cx, operation) {
        Some(GenericOp::Icmp | GenericOp::Fcmp) => target.compare_width(cx, operation).is_some(),
        Some(GenericOp::Trunc) => {
            let source = cx.value_type(matchers::data_inputs(cx.context, operation)[0]);
            matches!(&source, LlvmType::Vector { element, .. } if matches!(**element, LlvmType::Integer(bits) if [8, 16, 32, 64].contains(&bits)))
        }
        Some(op) if MASK_LOGIC.contains(&op) => true,
        Some(GenericOp::Select) => is_mask(cx, matchers::data_inputs(cx.context, operation)[0]),
        Some(GenericOp::ShuffleVector) => true,
        Some(GenericOp::InsertElement) => {
            matchers::int_constant(cx.context, matchers::data_inputs(cx.context, operation)[2])
                .is_some()
        }
        Some(GenericOp::Bitcast) => bits_width(cx, target, operation, &[]).is_some(),
        _ => false,
    }
}

/// The lane width at which the target makes the mask a `bitcast` of an `iN` defines, whose group
/// is read at the widths `read` (`MaskTarget::from_bits()`), none if it does not.
fn bits_width<X, T: MaskTarget>(
    cx: &RewriteContext<'_, X>,
    target: &T,
    operation: OperationId,
    read: &[u32],
) -> Option<u32> {
    let source = cx.value_type(matchers::data_inputs(cx.context, operation)[0]);
    if !matches!(source, LlvmType::Integer(_)) {
        return None;
    }
    let result = cx.context.operation(operation).results()[0];
    target
        .from_bits(&cx.value_type(result), read)
        .map(|made| made.1)
}

/// The lane widths at which the readers of mask `value` that make no mask of `members` take it.
fn read_widths<X, T: MaskTarget>(
    cx: &RewriteContext<'_, X>,
    target: &T,
    value: ValueId,
    members: &HashSet<ValueId>,
) -> Vec<u32> {
    let context = &*cx.context;
    let mut widths: Vec<u32> = Vec::new();
    for &use_ in context.value(value).uses() {
        let OperandOwner::Operation(user) = context.operand(use_).owner else {
            continue;
        };
        if context
            .operation(user)
            .results()
            .iter()
            .any(|r| members.contains(r))
        {
            continue;
        }
        if let Some(width) = read_width(cx, target, user)
            && !widths.contains(&width)
        {
            widths.push(width);
        }
    }
    widths
}

/// Whether `operation`, reading mask `value` and making no mask, has an integer form.
fn reads_mask<X, T: MaskTarget>(
    cx: &RewriteContext<'_, X>,
    target: &T,
    operation: OperationId,
    value: ValueId,
) -> bool {
    let inputs = matchers::data_inputs(cx.context, operation);
    let result_type = cx
        .context
        .operation(operation)
        .results()
        .first()
        .filter(|&&r| cx.context.value(r).ty != Type::State)
        .map(|&r| cx.value_type(r));
    match name_of(cx, operation) {
        Some(GenericOp::Select) => {
            if inputs[0] != value || inputs[1..].contains(&value) {
                return false;
            }
            result_type.is_some_and(|t| element_bits(vector_element(&t)).is_some())
        }
        Some(GenericOp::Zext | GenericOp::Sext) => {
            matches!(&result_type, Some(LlvmType::Vector { element, .. })
                if matches!(**element, LlvmType::Integer(bits) if [8, 16, 32, 64].contains(&bits)))
        }
        Some(GenericOp::ExtractElement) => {
            inputs[0] == value && matchers::int_constant(cx.context, inputs[1]).is_some()
        }
        Some(GenericOp::Bitcast) => {
            matches!(result_type, Some(LlvmType::Integer(bits)) if bits <= 64)
                && cx.layout.little_endian()
        }
        Some(GenericOp::BuiltinCall) => {
            if masked_kind(cx, operation).is_some() {
                let Ok(parts) = masked_parts(cx, operation) else {
                    return false;
                };
                return parts.mask == value
                    && Some(value) != parts.stored
                    && value != parts.pointer
                    && Some(value) != parts.passthru
                    && data_bits(cx, &parts.ty).is_some();
            }
            if let Some((index, _)) = target.mask_argument(cx, operation) {
                let arguments = cx.call_arguments(operation);
                return arguments[index] == value
                    && arguments.iter().filter(|&&a| a == value).count() == 1;
            }
            let name = cx.callee_name(operation).unwrap_or_default();
            let kind = name.split('.').nth(3).unwrap_or("");
            name.starts_with("llvm.vector.reduce.")
                && REDUCTIONS.contains(&kind)
                && cx.call_arguments(operation) == [value]
        }
        _ => false,
    }
}

/// The masks of the function, joined into groups by the mask operations between them and the
/// edges of mask block arguments.
fn groups<X>(cx: &RewriteContext<'_, X>) -> Vec<Vec<ValueId>> {
    let context = &*cx.context;
    let mut masks: Vec<ValueId> = Vec::new();
    let mut parent: HashMap<ValueId, ValueId> = HashMap::default();
    for block in cx.blocks() {
        for &argument in context.block(block).arguments() {
            if is_mask(cx, argument) {
                masks.push(argument);
                parent.insert(argument, argument);
            }
        }
        for &operation in context.block(block).operations() {
            if is_constant_operation(context.opcode(operation)) {
                continue;
            }
            for &result in context.operation(operation).results() {
                if is_mask(cx, result) {
                    masks.push(result);
                    parent.insert(result, result);
                }
            }
        }
    }
    fn find(parent: &mut HashMap<ValueId, ValueId>, mut value: ValueId) -> ValueId {
        let mut root = value;
        while parent[&root] != root {
            root = parent[&root];
        }
        while parent[&value] != root {
            let next = parent[&value];
            parent.insert(value, root);
            value = next;
        }
        root
    }
    for &value in &masks {
        let sources: Vec<ValueId> = match context.value(value).owner {
            ValueProducer::Block(block) => {
                let number = context.value(value).number();
                context
                    .block(block)
                    .incoming()
                    .iter()
                    .map(|&e| matchers::operand_value(context, context.edge(e).operands()[number]))
                    .collect()
            }
            ValueProducer::Operation(operation) => context
                .operation(operation)
                .operands()
                .iter()
                .filter_map(|&o| context.operand(o).value)
                .collect(),
        };
        for passed in sources {
            if parent.contains_key(&passed) {
                let (a, b) = (find(&mut parent, value), find(&mut parent, passed));
                if a != b {
                    parent.insert(a, b);
                }
            }
        }
    }
    let mut order: Vec<ValueId> = Vec::new();
    let mut by_root: HashMap<ValueId, Vec<ValueId>> = HashMap::default();
    for &value in &masks {
        let root = find(&mut parent, value);
        by_root
            .entry(root)
            .or_insert_with(|| {
                order.push(root);
                Vec::new()
            })
            .push(value);
    }
    order
        .into_iter()
        .map(|r| by_root.remove(&r).unwrap())
        .collect()
}

/// Whether every operation that makes or reads a mask of `group` has an integer form; `Lanes`
/// where it has, but the group is only compares whose lanes are read one by one.
#[derive(PartialEq, Clone, Copy)]
enum Support {
    No,
    Yes,
    Lanes,
}

fn supported<X, T: MaskTarget>(
    cx: &RewriteContext<'_, X>,
    target: &T,
    group: &[ValueId],
) -> Support {
    let context = &*cx.context;
    let members: HashSet<ValueId> = group.iter().copied().collect();
    let mut lanes_only = true;
    for &value in group {
        match context.value(value).owner {
            ValueProducer::Block(block) => {
                let number = context.value(value).number();
                for &edge in context.block(block).incoming() {
                    let passed =
                        matchers::operand_value(context, context.edge(edge).operands()[number]);
                    if !members.contains(&passed) && constant_mask(cx, passed).is_none() {
                        return Support::No;
                    }
                }
            }
            ValueProducer::Operation(owner) => {
                if !makes_mask(cx, target, owner) {
                    return Support::No;
                }
                for &operand in context.operation(owner).operands() {
                    let Some(v) = context.operand(operand).value else {
                        continue;
                    };
                    if context.value(v).ty != Type::State
                        && is_mask(cx, v)
                        && !members.contains(&v)
                        && constant_mask(cx, v).is_none()
                    {
                        return Support::No;
                    }
                }
            }
        }
        for &use_ in context.value(value).uses() {
            match context.operand(use_).owner {
                OperandOwner::Edge(edge) => {
                    let number = context
                        .edge(edge)
                        .operands()
                        .iter()
                        .position(|&o| o == use_)
                        .unwrap();
                    let argument = context.block(context.edge(edge).dest).arguments()[number];
                    if !members.contains(&argument) {
                        return Support::No;
                    }
                }
                OperandOwner::Operation(user) => {
                    if context
                        .operation(user)
                        .results()
                        .iter()
                        .any(|r| members.contains(r))
                    {
                        continue;
                    }
                    if !reads_mask(cx, target, user, value) {
                        return Support::No;
                    }
                    if name_of(cx, user) != Some(GenericOp::ExtractElement) {
                        lanes_only = false;
                    }
                }
            }
        }
    }
    let all_compares = group.iter().all(|&v| {
        matchers::defining_op(context, v).is_some_and(|o| {
            [GenericOp::Icmp, GenericOp::Fcmp]
                .iter()
                .any(|c| c.id() == context.opcode(o))
        })
    });
    if lanes_only && all_compares {
        return Support::Lanes;
    }
    // A lane of an integer's bits is a bit test of the integer.
    let from_bits = group.iter().any(|&v| {
        matchers::defining_op(context, v)
            .is_some_and(|o| context.opcode(o) == GenericOp::Bitcast.id())
    });
    if !lanes_only || !from_bits {
        Support::Yes
    } else {
        Support::No
    }
}

/// The groups to rewrite: those whose every operation has an integer form and that have no mask
/// the caller excludes. A compare whose lanes are only read one by one is better off as a scalar
/// compare per lane, unless another group of its connected vector graph is rewritten.
fn lowered_groups<X, T: MaskTarget>(
    cx: &RewriteContext<'_, X>,
    target: &T,
    excluded: &HashSet<ValueId>,
) -> Vec<Vec<ValueId>> {
    let mut graph: HashMap<ValueId, usize> = HashMap::default();
    for (index, (component, arguments)) in vector_components(cx, &HashSet::default())
        .into_iter()
        .enumerate()
    {
        for operation in component {
            for &result in cx.context.operation(operation).results() {
                graph.insert(result, index);
            }
        }
        for argument in arguments {
            graph.insert(argument, index);
        }
    }
    let mut decided = Vec::new();
    let mut packed: HashSet<usize> = HashSet::default();
    for group in groups(cx) {
        let graphs: HashSet<usize> = group.iter().filter_map(|v| graph.get(v).copied()).collect();
        let support = if group.iter().any(|v| excluded.contains(v)) {
            Support::No
        } else {
            supported(cx, target, &group)
        };
        if support == Support::Yes {
            packed.extend(&graphs);
        }
        decided.push((group, support, graphs));
    }
    decided
        .into_iter()
        .filter(|(_, support, graphs)| {
            *support == Support::Yes || (*support == Support::Lanes && !graphs.is_disjoint(&packed))
        })
        .map(|(group, _, _)| group)
        .collect()
}

/// The lane width of each mask: its compare's, a truncated vector's, or that of the first mask it
/// is made from.
fn widths<X, T: MaskTarget>(
    cx: &RewriteContext<'_, X>,
    target: &T,
    state: &mut State,
    group: &[ValueId],
) {
    let context = &*cx.context;
    let members: HashSet<ValueId> = group.iter().copied().collect();
    let read: Vec<u32> = group
        .iter()
        .flat_map(|&value| read_widths(cx, target, value, &members))
        .collect();
    for &value in group {
        if let ValueProducer::Operation(owner) = context.value(value).owner {
            match name_of(cx, owner) {
                Some(GenericOp::Icmp | GenericOp::Fcmp) => {
                    state.width.insert(
                        value,
                        target.compare_width(cx, owner).expect("a packed compare"),
                    );
                }
                Some(GenericOp::Trunc) => {
                    let source = cx.value_type(matchers::data_inputs(context, owner)[0]);
                    state.width.insert(
                        value,
                        element_bits(vector_element(&source)).expect("integer lanes"),
                    );
                }
                Some(GenericOp::Bitcast) => {
                    let width = bits_width(cx, target, owner, &read).expect("a mask from bits");
                    state.width.insert(value, width);
                }
                _ => {}
            }
        }
    }
    let mut changed = true;
    while changed {
        changed = false;
        for &value in group {
            if state.width.contains_key(&value) {
                continue;
            }
            let sources: Vec<ValueId> = match context.value(value).owner {
                ValueProducer::Block(block) => {
                    let number = context.value(value).number();
                    context
                        .block(block)
                        .incoming()
                        .iter()
                        .map(|&e| {
                            matchers::operand_value(context, context.edge(e).operands()[number])
                        })
                        .collect()
                }
                ValueProducer::Operation(owner) => context
                    .operation(owner)
                    .operands()
                    .iter()
                    .filter_map(|&o| context.operand(o).value)
                    .collect(),
            };
            if let Some(width) = sources.iter().find_map(|s| state.width.get(s).copied()) {
                state.width.insert(value, width);
                changed = true;
            }
        }
    }
    for &value in group {
        // Only constants and masks without a compare: any width does.
        state.width.entry(value).or_insert(32);
    }
    settle_widths(cx, target, state, group);
}

/// The sources of a mask made from masks: the values passed to a block argument, or the operands
/// of its operation.
fn mask_sources<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Vec<ValueId> {
    let context = &*cx.context;
    match context.value(value).owner {
        ValueProducer::Block(block) => {
            let number = context.value(value).number();
            context
                .block(block)
                .incoming()
                .iter()
                .map(|&e| matchers::operand_value(context, context.edge(e).operands()[number]))
                .collect()
        }
        ValueProducer::Operation(owner) => context
            .operation(owner)
            .operands()
            .iter()
            .filter_map(|&o| context.operand(o).value)
            .collect(),
    }
}

/// The lane width at which `user`, which makes no mask, reads one; none where it takes the mask's
/// sign bits at any width.
fn read_width<X, T: MaskTarget>(
    cx: &RewriteContext<'_, X>,
    target: &T,
    user: OperationId,
) -> Option<u32> {
    match name_of(cx, user) {
        Some(GenericOp::BuiltinCall) => {
            if let Some((_, bits)) = target.mask_argument(cx, user) {
                return Some(bits);
            }
            masked_kind(cx, user)?;
            let parts = masked_parts(cx, user).ok()?;
            data_bits(cx, &parts.ty)
        }
        Some(GenericOp::Select | GenericOp::Zext | GenericOp::Sext) => {
            let result = cx.context.operation(user).results()[0];
            element_bits(vector_element(&cx.value_type(result)))
        }
        _ => None,
    }
}

/// Give the masks made from masks the lane widths that need the fewest conversions.
///
/// `widths` gave each the width of its first source. A mask of 64-bit compares combined with one
/// of 32-bit compares for a masked store of 32-bit lanes would so be widened, combined and
/// narrowed again, where the narrowed first mask, which a masked load reads anyway, combines with
/// the second as it is. Conversions are counted as `mask` makes them, one for each mask and width
/// ([`conversions`]). First the masks that mask operations join take one width together, then
/// single masks change theirs, each time only where that leaves strictly fewer conversions, and
/// to the narrowest such width.
///
/// Masks that no compare or truncation feeds keep the default width: no mask arrives in lanes of
/// its own there.
fn settle_widths<X, T: MaskTarget>(
    cx: &RewriteContext<'_, X>,
    target: &T,
    state: &mut State,
    group: &[ValueId],
) {
    let context = &*cx.context;
    let members: HashSet<ValueId> = group.iter().copied().collect();
    let made: Vec<ValueId> = group
        .iter()
        .copied()
        .filter(|&value| match context.value(value).owner {
            ValueProducer::Block(_) => true,
            ValueProducer::Operation(owner) => !matches!(
                name_of(cx, owner),
                Some(GenericOp::Icmp | GenericOp::Fcmp | GenericOp::Trunc | GenericOp::Bitcast)
            ),
        })
        .collect();
    if made.is_empty() {
        return;
    }
    let mut sources: Vec<(ValueId, Vec<ValueId>)> = Vec::new();
    for &value in &made {
        let mut passed: Vec<ValueId> = Vec::new();
        for source in mask_sources(cx, value) {
            if members.contains(&source) && !passed.contains(&source) {
                passed.push(source);
            }
        }
        sources.push((value, passed));
    }
    // The widths at which readers that make no mask take each mask.
    let taken: Vec<(ValueId, Vec<u32>)> = group
        .iter()
        .map(|&value| (value, read_widths(cx, target, value, &members)))
        .collect();
    let mut candidates: Vec<u32> = group.iter().map(|v| state.width[v]).collect();
    candidates.extend(taken.iter().flat_map(|(_, w)| w.iter().copied()));
    candidates.sort_unstable();
    candidates.dedup();
    if candidates.len() < 2 {
        return;
    }
    let mut best = conversions(&state.width, &sources, &taken);
    // The made masks that are sources of one another go together.
    let mut cluster_of: HashMap<ValueId, usize> = HashMap::default();
    let mut clusters: Vec<Vec<ValueId>> = Vec::new();
    for &value in &made {
        cluster_of.insert(value, clusters.len());
        clusters.push(vec![value]);
    }
    for (value, passed) in &sources {
        for source in passed {
            let Some(&other) = cluster_of.get(source) else {
                continue;
            };
            let mine = cluster_of[value];
            if other != mine {
                let moved = std::mem::take(&mut clusters[mine]);
                for &member in &moved {
                    cluster_of.insert(member, other);
                }
                clusters[other].extend(moved);
            }
        }
    }
    let source_of: HashMap<ValueId, &Vec<ValueId>> = sources.iter().map(|(v, p)| (*v, p)).collect();
    // Those with a source of a width of its own: a compare or a truncation.
    let settled: Vec<Vec<ValueId>> = clusters
        .into_iter()
        .filter(|cluster| {
            cluster.iter().any(|value| {
                source_of[value]
                    .iter()
                    .any(|source| !cluster_of.contains_key(source))
            })
        })
        .collect();
    for cluster in &settled {
        let mut chosen: Vec<u32> = cluster.iter().map(|v| state.width[v]).collect();
        for &width in &candidates {
            for &value in cluster {
                state.width.insert(value, width);
            }
            let count = conversions(&state.width, &sources, &taken);
            if count < best {
                best = count;
                chosen = vec![width; cluster.len()];
            }
        }
        for (&value, &width) in cluster.iter().zip(&chosen) {
            state.width.insert(value, width);
        }
    }
    let mut changed = true;
    while changed {
        changed = false;
        for &value in settled.iter().flatten() {
            let mut chosen = state.width[&value];
            for &width in &candidates {
                state.width.insert(value, width);
                let count = conversions(&state.width, &sources, &taken);
                if count < best {
                    best = count;
                    chosen = width;
                    changed = true;
                }
            }
            state.width.insert(value, chosen);
        }
    }
}

/// How many conversions of masks to other lane widths `width` needs: of the sources of each mask
/// made from masks to its width, and of each mask to the widths its readers take it at. Readers
/// share the conversion of a mask to a width.
fn conversions(
    width: &HashMap<ValueId, u32>,
    sources: &[(ValueId, Vec<ValueId>)],
    taken: &[(ValueId, Vec<u32>)],
) -> usize {
    let mut converted: HashSet<(ValueId, u32)> = HashSet::default();
    for (value, widths) in taken {
        let own = width[value];
        for &w in widths {
            if w != own {
                converted.insert((*value, w));
            }
        }
    }
    for (value, passed) in sources {
        let own = width[value];
        for source in passed {
            if width[source] != own {
                converted.insert((*source, own));
            }
        }
    }
    converted.len()
}

fn int_constant<X>(cx: Cx<'_, '_, X>, _anchor: OperationId, bits: u32, number: i128) -> ValueId {
    let modulus = 1i128 << bits.min(100);
    let mut number = number;
    if bits < 100 && number >= modulus / 2 {
        number -= modulus;
    }
    crate::isel::generic_build::build_iconst(
        cx.context,
        cx.function,
        LlvmType::Integer(bits),
        BigInt::from(number),
    )
}

fn vector_constant_text<X>(
    cx: Cx<'_, '_, X>,
    _anchor: OperationId,
    ty: &LlvmType,
    lanes: &[String],
) -> ValueId {
    let element = vector_element(ty).mir_text();
    let text: Vec<String> = lanes.iter().map(|l| format!("{element} {l}")).collect();
    crate::isel::generic_build::build_constant(
        cx.context,
        cx.function,
        &Const::Text(ty.clone(), format!("<{}>", text.join(", "))),
    )
}

fn splat<X>(cx: Cx<'_, '_, X>, anchor: OperationId, lanes: u64, bits: u32, number: i64) -> ValueId {
    vector_constant_text(
        cx,
        anchor,
        &vector_of(lanes, bits),
        &vec![number.to_string(); lanes as usize],
    )
}

fn integer_constant<X>(
    cx: Cx<'_, '_, X>,
    anchor: OperationId,
    lanes: &[Option<bool>],
    bits: u32,
) -> ValueId {
    let text: Vec<String> = lanes
        .iter()
        .map(|l| match l {
            None => "undef".to_string(),
            Some(true) => "-1".to_string(),
            Some(false) => "0".to_string(),
        })
        .collect();
    vector_constant_text(cx, anchor, &vector_of(lanes.len() as u64, bits), &text)
}

/// An anchor in the block for what all readers of mask `value` share: the one that defines its
/// integer mask, which dominates every reader; the block of the first reader need not dominate
/// the others (Python `_at_definition`).
fn after_definition<X>(cx: &RewriteContext<'_, X>, state: &State, value: ValueId) -> OperationId {
    let new = state.new[&value];
    let block = match cx.context.value(new).owner {
        ValueProducer::Block(block) => block,
        ValueProducer::Operation(owner) => cx.block_of(owner),
    };
    cx.context.block(block).terminator().expect("a terminator")
}

/// `value`, a mask of the group or a constant one, as `bits`-bit lanes.
fn mask<X>(
    cx: Cx<'_, '_, X>,
    state: &mut State,
    anchor: OperationId,
    value: ValueId,
    bits: u32,
) -> ValueId {
    if is_constant(cx, value)
        && let Some(lanes) = constant_mask(cx, value)
    {
        return integer_constant(cx, anchor, &lanes, bits);
    }
    if let Some(&done) = state.converted.get(&(value, bits)) {
        return done;
    }
    let base = state.new[&value];
    let width = state.width[&value];
    if width == bits {
        return base;
    }
    let count = lanes_of(&cx.value_type(value));
    // The lanes are all ones or zeros: truncation and sign extension keep that. Every reader
    // shares the conversion.
    let at = after_definition(cx, state, value);
    let result = cx.build_value(
        cx.block_of(at),
        if bits > width {
            GenericOp::Sext
        } else {
            GenericOp::Trunc
        },
        vector_of(count, bits),
        &[base],
        crate::mir::generic::generic_properties(
            if bits > width {
                GenericOp::Sext
            } else {
                GenericOp::Trunc
            },
            Fields::new(),
        )
        .expect("a well-formed record"),
    );
    state.converted.insert((value, bits), result);
    result
}

fn not<X>(cx: Cx<'_, '_, X>, anchor: OperationId, value: ValueId) -> ValueId {
    let ty = cx.value_type(value);
    let LlvmType::Integer(bits) = *vector_element(&ty) else {
        panic!("integer lanes")
    };
    let ones = splat(cx, anchor, lanes_of(&ty), bits, -1);
    cx.build_value(
        cx.block_of(anchor),
        GenericOp::Xor,
        &ty,
        &[value, ones],
        crate::mir::generic::BinOp::new(),
    )
}

/// `(mask & a) | (~mask & b)`, with simpler forms for zero or all-ones operands.
fn blend<X>(
    cx: Cx<'_, '_, X>,
    anchor: OperationId,
    mask_value: ValueId,
    a: ValueId,
    b: ValueId,
) -> ValueId {
    let ty = cx.value_type(a);
    let kind = |cx: &RewriteContext<'_, X>, v: ValueId| -> Option<&'static str> {
        if matchers::is_zeroinitializer(cx.context, v) {
            return Some("zero");
        }
        let number = matchers::splat_int(cx.context, v)?;
        if number == BigInt::from(0) {
            Some("zero")
        } else if number == BigInt::from(-1) {
            Some("ones")
        } else {
            None
        }
    };
    let (a_kind, b_kind) = (kind(cx, a), kind(cx, b));
    if b_kind == Some("zero") {
        return cx.build_value(
            cx.block_of(anchor),
            GenericOp::And,
            &ty,
            &[mask_value, a],
            crate::mir::generic::BinOp::new(),
        );
    }
    if a_kind == Some("zero") {
        let inverted = not(cx, anchor, mask_value);
        return cx.build_value(
            cx.block_of(anchor),
            GenericOp::And,
            &ty,
            &[inverted, b],
            crate::mir::generic::BinOp::new(),
        );
    }
    if a_kind == Some("ones") {
        return cx.build_value(
            cx.block_of(anchor),
            GenericOp::Or,
            &ty,
            &[mask_value, b],
            crate::mir::generic::BinOp::new(),
        );
    }
    if b_kind == Some("ones") {
        let inverted = not(cx, anchor, mask_value);
        return cx.build_value(
            cx.block_of(anchor),
            GenericOp::Or,
            &ty,
            &[inverted, a],
            crate::mir::generic::BinOp::new(),
        );
    }
    let taken = cx.build_value(
        cx.block_of(anchor),
        GenericOp::And,
        &ty,
        &[mask_value, a],
        crate::mir::generic::BinOp::new(),
    );
    let inverted = not(cx, anchor, mask_value);
    let other = cx.build_value(
        cx.block_of(anchor),
        GenericOp::And,
        &ty,
        &[inverted, b],
        crate::mir::generic::BinOp::new(),
    );
    cx.build_value(
        cx.block_of(anchor),
        GenericOp::Or,
        &ty,
        &[taken, other],
        crate::mir::generic::BinOp::new(),
    )
}

/// The integer mask of group member `value`, from its definition.
/// Materialize mask definitions before their readers in unscheduled MIR (Python
/// `_make_dependencies`).
fn make_dependencies<X, T: MaskTarget>(
    cx: Cx<'_, '_, X>,
    target: &T,
    state: &mut State,
    value: ValueId,
) {
    let mut stack = vec![value];
    while let Some(&current) = stack.last() {
        let ValueProducer::Operation(owner) = cx.context.value(current).owner else {
            unreachable!("a mask defined by an operation")
        };
        let dependency = cx
            .context
            .operation(owner)
            .operands()
            .iter()
            .filter_map(|&operand| cx.context.operand(operand).value)
            .find(|source| state.width.contains_key(source) && !state.new.contains_key(source));
        match dependency {
            Some(source) => stack.push(source),
            None => {
                stack.pop();
                make(cx, target, state, current);
            }
        }
    }
}

fn make<X, T: MaskTarget>(cx: Cx<'_, '_, X>, target: &T, state: &mut State, value: ValueId) {
    let ValueProducer::Operation(owner) = cx.context.value(value).owner else {
        return;
    };
    let ty = cx.value_type(value);
    let count = lanes_of(&ty);
    let width = state.width[&value];
    let mask_type = vector_of(count, width);
    let name = name_of(cx, owner).expect("a generic operation");
    let inputs = matchers::data_inputs(cx.context, owner);
    if matches!(name, GenericOp::Icmp | GenericOp::Fcmp) {
        let extended = cx.build_value(
            cx.block_of(owner),
            GenericOp::Sext,
            &mask_type,
            &[value],
            crate::mir::generic::Cast::new(),
        );
        state.new.insert(value, extended);
        return;
    }
    state.dead.push(owner);
    let made = match name {
        GenericOp::Trunc => {
            let one = splat(cx, owner, count, width, 1);
            let low = cx.build_value(
                cx.block_of(owner),
                GenericOp::And,
                &mask_type,
                &[inputs[0], one],
                crate::mir::generic::BinOp::new(),
            );
            let zero = splat(cx, owner, count, width, 0);
            cx.build_value(
                cx.block_of(owner),
                GenericOp::Sub,
                &mask_type,
                &[zero, low],
                crate::mir::generic::BinOp::new(),
            )
        }
        op if MASK_LOGIC.contains(&op) => {
            let operands: Vec<ValueId> = inputs
                .iter()
                .map(|&v| mask(cx, state, owner, v, width))
                .collect();
            cx.build_value(
                cx.block_of(owner),
                op,
                &mask_type,
                &operands,
                crate::mir::generic::generic_properties(op, Fields::new())
                    .expect("a well-formed record"),
            )
        }
        GenericOp::Bitcast => {
            let (name, made) = target.from_bits(&ty, &[width]).expect("a mask from bits");
            assert_eq!(made, width, "a mask from bits at the width of its group");
            call(cx, owner, name, &mask_type, &[inputs[0]])
        }
        GenericOp::Select => {
            let c = mask(cx, state, owner, inputs[0], width);
            let a = mask(cx, state, owner, inputs[1], width);
            let b = mask(cx, state, owner, inputs[2], width);
            blend(cx, owner, c, a, b)
        }
        GenericOp::ShuffleVector => {
            let a = mask(cx, state, owner, inputs[0], width);
            let b = mask(cx, state, owner, inputs[1], width);
            cx.build_value(
                cx.block_of(owner),
                GenericOp::ShuffleVector,
                &mask_type,
                &[a, b, inputs[2]],
                crate::mir::generic::Plain,
            )
        }
        GenericOp::InsertElement => {
            let element = cx.build_value(
                cx.block_of(owner),
                GenericOp::Sext,
                LlvmType::Integer(width),
                &[inputs[1]],
                crate::mir::generic::Cast::new(),
            );
            let base = mask(cx, state, owner, inputs[0], width);
            cx.build_value(
                cx.block_of(owner),
                GenericOp::InsertElement,
                &mask_type,
                &[base, element, inputs[2]],
                crate::mir::generic::Plain,
            )
        }
        other => panic!("no integer form for mask {other:?}"),
    };
    state.new.insert(value, made);
}

fn call<X>(
    cx: Cx<'_, '_, X>,
    anchor: OperationId,
    name: &str,
    ty: &LlvmType,
    arguments: &[ValueId],
) -> ValueId {
    let function_type = LlvmType::Function {
        result: Box::new(ty.clone()),
        parameters: arguments.iter().map(|&a| cx.value_type(a)).collect(),
        variadic: false,
    };
    cx.declare_function(name, &function_type);
    let mut fields = Fields::new()
        .function_type(&function_type)
        .num_arguments(arguments.len());
    fields.set("callee_name", name.to_string());
    fields.set(
        "attributes",
        crate::isel::call_state::unordered_attributes(),
    );
    // The callee's address, a definition nothing reads.
    crate::isel::generic_build::build_constant(
        cx.context,
        cx.function,
        &Const::Global(LlvmType::Pointer { address_space: 0 }, name.to_string()),
    );
    let properties =
        crate::isel::calls::build_call_properties(GenericOp::BuiltinCall, fields, None)
            .expect("a builtin call");
    let block = cx.block_of(anchor);
    let operation = build(
        cx.context,
        block,
        GenericOp::BuiltinCall,
        arguments,
        properties,
    );
    cx.context.add_result(operation, ty.result_type())
}

/// An `iN` (N the lanes, at most 64) of the mask's lanes, lane 0 lowest, from the target's
/// `movmsk` on each 128-bit chunk. Each pair of chunks joins in 32 bits first.
fn sign_bits<X, T: MaskTarget>(
    cx: Cx<'_, '_, X>,
    target: &T,
    state: &mut State,
    anchor: OperationId,
    value: ValueId,
    bits: u32,
) -> ValueId {
    let ty = cx.value_type(value);
    let lanes = lanes_of(&ty);
    let width = state.width[&value];
    let target_width = if target.movmsk(width).is_some() {
        width
    } else {
        8
    };
    let (name, operand_type) = target.movmsk(target_width).expect("a movmsk");
    let mask_value = mask(cx, state, anchor, value, target_width);
    let result_type = LlvmType::Integer(bits);
    if let Some((whole_name, whole_bits)) = target.whole_movmsk(&cx.value_type(mask_value)) {
        let bits_of = call(
            cx,
            anchor,
            whole_name,
            &LlvmType::Integer(whole_bits),
            &[mask_value],
        );
        if whole_bits == bits {
            return bits_of;
        }
        let op = if bits > whole_bits {
            GenericOp::Zext
        } else {
            GenericOp::Trunc
        };
        return cx.build_value(
            cx.block_of(anchor),
            op,
            &result_type,
            &[bits_of],
            crate::mir::generic::generic_properties(op, Fields::new())
                .expect("a well-formed record"),
        );
    }
    let per_chunk = u64::from(128 / target_width);
    let mut parts: Vec<ValueId> = Vec::new();
    let mut first = 0;
    while first < lanes {
        let count = per_chunk.min(lanes - first);
        let indices: Vec<String> = (0..per_chunk)
            .map(|i| {
                if i < count {
                    (first + i).to_string()
                } else {
                    "undef".to_string()
                }
            })
            .collect();
        let poison = crate::isel::generic_build::build_constant(
            cx.context,
            cx.function,
            &Const::Poison(cx.value_type(mask_value)),
        );
        let index_vector = vector_constant_text(cx, anchor, &vector_of(per_chunk, 32), &indices);
        let mut chunk = cx.build_value(
            cx.block_of(anchor),
            GenericOp::ShuffleVector,
            vector_of(per_chunk, target_width),
            &[mask_value, poison, index_vector],
            crate::mir::generic::Plain,
        );
        if cx.value_type(chunk) != operand_type {
            chunk = cx.build_value(
                cx.block_of(anchor),
                GenericOp::Bitcast,
                &operand_type,
                &[chunk],
                crate::mir::generic::Cast::new(),
            );
        }
        let mut part = call(cx, anchor, name, &LlvmType::Integer(32), &[chunk]);
        if count < per_chunk {
            let bound = int_constant(cx, anchor, 32, (1i128 << count) - 1);
            part = cx.build_value(
                cx.block_of(anchor),
                GenericOp::And,
                LlvmType::Integer(32),
                &[part, bound],
                crate::mir::generic::BinOp::new(),
            );
        }
        if (first / per_chunk) % 2 == 1 {
            let shift = int_constant(cx, anchor, 32, per_chunk as i128);
            let high = cx.build_value(
                cx.block_of(anchor),
                GenericOp::Shl,
                LlvmType::Integer(32),
                &[part, shift],
                crate::mir::generic::BinOp::new(),
            );
            let last = parts.len() - 1;
            parts[last] = cx.build_value(
                cx.block_of(anchor),
                GenericOp::Or,
                LlvmType::Integer(32),
                &[parts[last], high],
                crate::mir::generic::BinOp::new(),
            );
        } else {
            parts.push(part);
        }
        first += per_chunk;
    }
    let mut result: Option<ValueId> = None;
    for (n, part) in parts.into_iter().enumerate() {
        let mut part = part;
        if bits != 32 {
            part = cx.build_value(
                cx.block_of(anchor),
                if bits > 32 {
                    GenericOp::Zext
                } else {
                    GenericOp::Trunc
                },
                &result_type,
                &[part],
                crate::mir::generic::generic_properties(
                    if bits > 32 {
                        GenericOp::Zext
                    } else {
                        GenericOp::Trunc
                    },
                    Fields::new(),
                )
                .expect("a well-formed record"),
            );
        }
        if n > 0 {
            let shift = int_constant(cx, anchor, bits, (2 * per_chunk * n as u64) as i128);
            part = cx.build_value(
                cx.block_of(anchor),
                GenericOp::Shl,
                &result_type,
                &[part, shift],
                crate::mir::generic::BinOp::new(),
            );
        }
        result = Some(match result {
            None => part,
            Some(r) => cx.build_value(
                cx.block_of(anchor),
                GenericOp::Or,
                &result_type,
                &[r, part],
                crate::mir::generic::BinOp::new(),
            ),
        });
    }
    result.expect("a mask has lanes")
}

/// For an `or` or `and` reduction of a mask wider than a register: its 128-bit chunks or-ed or
/// and-ed together into one, whose sign bits answer the reduction as the whole mask's would.
fn fold_chunks<X>(
    cx: Cx<'_, '_, X>,
    state: &mut State,
    anchor: OperationId,
    value: ValueId,
    kind: &str,
) -> Option<(ValueId, u64)> {
    let ty = cx.value_type(value);
    let lanes = lanes_of(&ty);
    let width = state.width[&value];
    let per_chunk = u64::from(128 / width);
    if lanes <= per_chunk || !lanes.is_multiple_of(per_chunk) {
        return None;
    }
    let mask_value = mask(cx, state, anchor, value, width);
    let chunk_type = vector_of(per_chunk, width);
    let mut result: Option<ValueId> = None;
    let mut first = 0;
    while first < lanes {
        let indices: Vec<String> = (0..per_chunk).map(|i| (first + i).to_string()).collect();
        let poison = crate::isel::generic_build::build_constant(
            cx.context,
            cx.function,
            &Const::Poison(cx.value_type(mask_value)),
        );
        let index_vector = vector_constant_text(cx, anchor, &vector_of(per_chunk, 32), &indices);
        let chunk = cx.build_value(
            cx.block_of(anchor),
            GenericOp::ShuffleVector,
            &chunk_type,
            &[mask_value, poison, index_vector],
            crate::mir::generic::Plain,
        );
        result = Some(match result {
            None => chunk,
            Some(r) => cx.build_value(
                cx.block_of(anchor),
                if kind == "or" {
                    GenericOp::Or
                } else {
                    GenericOp::And
                },
                &chunk_type,
                &[r, chunk],
                crate::mir::generic::generic_properties(
                    if kind == "or" {
                        GenericOp::Or
                    } else {
                        GenericOp::And
                    },
                    Fields::new(),
                )
                .expect("a well-formed record"),
            ),
        });
        first += per_chunk;
    }
    // A new mask of the same width, for `sign_bits` to read.
    let folded = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Freeze,
        &chunk_type,
        &[result.unwrap()],
        crate::mir::generic::Plain,
    );
    state.width.insert(folded, width);
    state.new.insert(folded, folded);
    Some((folded, per_chunk))
}

/// Replace `user`, reading mask `value` and making no mask; a masked access reads the integer
/// mask instead.
fn read<X, T: MaskTarget>(
    cx: Cx<'_, '_, X>,
    target: &T,
    state: &mut State,
    user: OperationId,
    value: ValueId,
) {
    let name = name_of(cx, user);
    if name == Some(GenericOp::BuiltinCall) && masked_kind(cx, user).is_some() {
        let parts = masked_parts(cx, user).expect("a masked call");
        let bits = data_bits(cx, &parts.ty).expect("a data width");
        let integer = mask(cx, state, user, value, bits);
        set_masked_mask(cx, user, integer);
        return;
    }
    if name == Some(GenericOp::BuiltinCall)
        && let Some((index, bits)) = target.mask_argument(cx, user)
    {
        let integer = mask(cx, state, user, value, bits);
        set_mask_argument(cx, user, index, integer);
        return;
    }
    let inputs = matchers::data_inputs(cx.context, user);
    let result = cx.context.operation(user).results()[0];
    let ty = if cx.context.value(result).ty == Type::State {
        LlvmType::Void
    } else {
        cx.value_type(result)
    };
    let replacement = match name.expect("a generic operation") {
        GenericOp::Select => {
            let bits = element_bits(vector_element(&ty)).expect("lane bits");
            let integer = vector_of(lanes_of(&ty), bits);
            let (mut a, mut b) = (inputs[1], inputs[2]);
            if ty != integer {
                a = cx.build_value(
                    cx.block_of(user),
                    GenericOp::Bitcast,
                    &integer,
                    &[a],
                    crate::mir::generic::Cast::new(),
                );
                b = cx.build_value(
                    cx.block_of(user),
                    GenericOp::Bitcast,
                    &integer,
                    &[b],
                    crate::mir::generic::Cast::new(),
                );
            }
            let m = mask(cx, state, user, value, bits);
            let mut replacement = blend(cx, user, m, a, b);
            if ty != integer {
                replacement = cx.build_value(
                    cx.block_of(user),
                    GenericOp::Bitcast,
                    &ty,
                    &[replacement],
                    crate::mir::generic::Cast::new(),
                );
            }
            replacement
        }
        op @ (GenericOp::Zext | GenericOp::Sext) => {
            let LlvmType::Integer(bits) = *vector_element(&ty) else {
                panic!("integer lanes")
            };
            let mut replacement = mask(cx, state, user, value, bits);
            if op == GenericOp::Zext {
                let one = splat(cx, user, lanes_of(&ty), bits, 1);
                replacement = cx.build_value(
                    cx.block_of(user),
                    GenericOp::And,
                    &ty,
                    &[replacement, one],
                    crate::mir::generic::BinOp::new(),
                );
            }
            replacement
        }
        _ if let Some(handled) = target.read_mask_bits(cx, user, state.new[&value]) => handled,
        GenericOp::ExtractElement => {
            // The lane's sign bit from the mask's sign bits, which every extract of the mask shares.
            let vector = cx.value_type(value);
            let bits = 8u32.max(1u32 << (64 - (lanes_of(&vector) - 1).leading_zeros()));
            if !state.bits.contains_key(&value) {
                let at = after_definition(cx, state, value);
                let word = sign_bits(cx, target, state, at, value, bits);
                state.bits.insert(value, word);
            }
            let mut word = state.bits[&value];
            let index: i128 = i128::try_from(
                matchers::int_constant(cx.context, inputs[1]).expect("a constant index"),
            )
            .unwrap();
            if index != 0 {
                let shift = int_constant(cx, user, bits, index);
                word = cx.build_value(
                    cx.block_of(user),
                    GenericOp::Lshr,
                    LlvmType::Integer(bits),
                    &[word, shift],
                    crate::mir::generic::BinOp::new(),
                );
            }
            cx.build_value(
                cx.block_of(user),
                GenericOp::Trunc,
                LlvmType::Integer(1),
                &[word],
                crate::mir::generic::Cast::new(),
            )
        }
        GenericOp::Bitcast => {
            let LlvmType::Integer(result_bits) = ty else {
                panic!("an integer")
            };
            let mut replacement = sign_bits(cx, target, state, user, value, result_bits.max(8));
            if cx.value_type(replacement) != ty {
                replacement = cx.build_value(
                    cx.block_of(user),
                    GenericOp::Trunc,
                    &ty,
                    &[replacement],
                    crate::mir::generic::Cast::new(),
                );
            }
            replacement
        }
        GenericOp::BuiltinCall => {
            let callee = cx.callee_name(user).unwrap_or_default();
            let kind = callee.split('.').nth(3).unwrap_or("").to_string();
            let vector = cx.value_type(value);
            let mut lanes = lanes_of(&vector);
            let mut value = value;
            if kind != "xor"
                && let Some((folded, count)) = fold_chunks(cx, state, user, value, &kind)
            {
                value = folded;
                lanes = count;
            }
            let bits = 8u32.max(1u32 << (64 - (lanes - 1).leading_zeros()));
            let word = sign_bits(cx, target, state, user, value, bits);
            let word_type = LlvmType::Integer(bits);
            let boolean = LlvmType::Integer(1);
            match kind.as_str() {
                "or" => {
                    let zero = int_constant(cx, user, bits, 0);
                    cx.build_value(
                        cx.block_of(user),
                        GenericOp::Icmp,
                        &boolean,
                        &[word, zero],
                        Compare::new(Predicate::Ne),
                    )
                }
                "and" => {
                    let all = int_constant(cx, user, bits, (1i128 << lanes) - 1);
                    cx.build_value(
                        cx.block_of(user),
                        GenericOp::Icmp,
                        &boolean,
                        &[word, all],
                        Compare::new(Predicate::Eq),
                    )
                }
                _ => {
                    let count = call(
                        cx,
                        user,
                        &format!("llvm.ctpop.i{bits}"),
                        &word_type,
                        &[word],
                    );
                    cx.build_value(
                        cx.block_of(user),
                        GenericOp::Trunc,
                        &boolean,
                        &[count],
                        crate::mir::generic::Cast::new(),
                    )
                }
            }
        }
        other => panic!("no integer form for the reader {other:?}"),
    };
    cx.context.replace_uses_with(result, Some(replacement));
    // A reduction orders nothing: what came after it follows what came before.
    let states: Vec<ValueId> = cx
        .context
        .operation(user)
        .results()
        .iter()
        .copied()
        .filter(|&r| cx.context.value(r).ty == Type::State)
        .collect();
    if let [after] = states[..] {
        let before = crate::mir::state::input_state(cx.context, user);
        cx.context.replace_uses_with(after, Some(before));
    }
    state.dead.push(user);
}

/// Selects of data under a constant mask: the operand where every lane takes the same, else a
/// blend with the mask as integer constant.
fn constant_selects<X>(cx: Cx<'_, '_, X>) -> bool {
    let mut changed = false;
    for block in cx.blocks() {
        for operation in cx.context.block(block).operations().to_vec() {
            if name_of(cx, operation) != Some(GenericOp::Select)
                || cx.context.operation(operation).results().is_empty()
            {
                continue;
            }
            let inputs = matchers::data_inputs(cx.context, operation);
            let (cond, a, b) = (inputs[0], inputs[1], inputs[2]);
            if !is_mask(cx, cond) || !is_constant(cx, cond) {
                continue;
            }
            let ty = cx.value_type(cx.result(operation));
            let Some(lanes) = constant_mask(cx, cond) else {
                continue;
            };
            if !matches!(ty, LlvmType::Vector { .. }) {
                continue;
            }
            let Some(bits) = element_bits(vector_element(&ty)) else {
                continue;
            };
            let replacement = if lanes.iter().all(|l| *l != Some(false)) {
                a
            } else if lanes.iter().all(|l| *l != Some(true)) {
                b
            } else {
                let integer = vector_of(lanes_of(&ty), bits);
                let (mut x, mut y) = (a, b);
                if ty != integer {
                    x = cx.build_value(
                        cx.block_of(operation),
                        GenericOp::Bitcast,
                        &integer,
                        &[x],
                        crate::mir::generic::Cast::new(),
                    );
                    y = cx.build_value(
                        cx.block_of(operation),
                        GenericOp::Bitcast,
                        &integer,
                        &[y],
                        crate::mir::generic::Cast::new(),
                    );
                }
                let m = integer_constant(cx, operation, &lanes, bits);
                let mut replacement = blend(cx, operation, m, x, y);
                if ty != integer {
                    replacement = cx.build_value(
                        cx.block_of(operation),
                        GenericOp::Bitcast,
                        &ty,
                        &[replacement],
                        crate::mir::generic::Cast::new(),
                    );
                }
                replacement
            };
            let old = cx.result(operation);
            cx.context.replace_uses_with(old, Some(replacement));
            for operand in cx.context.operation(operation).operands().to_vec() {
                cx.context.set_operand(operand, None);
            }
            cx.context.invalidate_operation(operation);
            changed = true;
        }
    }
    changed
}

/// Replace the masks of supported groups by integer masks (see the module documentation). Groups
/// with a mask in `exclude` stay.
pub fn lower_vector_masks<X, T: MaskTarget>(
    cx: Cx<'_, '_, X>,
    target: &T,
    exclude: &HashSet<ValueId>,
) -> bool {
    let mut state = State::default();
    let mut changed = constant_selects(cx);
    changed |= constant_mask_arguments(cx, target);
    let selected = lowered_groups(cx, target, exclude);
    if selected.is_empty() {
        return changed;
    }
    for group in &selected {
        widths(cx, target, &mut state, group);
    }
    // Block arguments first, so that loops find their masks.
    let mut arguments: Vec<ValueId> = Vec::new();
    for group in &selected {
        for &value in group {
            if let ValueProducer::Block(block) = cx.context.value(value).owner {
                let ty = cx.value_type(value);
                let new_type = vector_of(lanes_of(&ty), state.width[&value]);
                let argument = cx
                    .context
                    .add_argument(block, Type::Llvm(new_type.mir_text()));
                state.new.insert(value, argument);
                arguments.push(value);
            }
        }
    }
    let members: HashSet<ValueId> = selected.iter().flatten().copied().collect();
    // In group order, visiting dependencies first when a rewrite appended their definitions
    // after a reader.
    for group in &selected {
        for &value in group {
            if !state.new.contains_key(&value) {
                make_dependencies(cx, target, &mut state, value);
            }
        }
    }
    for &argument in &arguments {
        let ValueProducer::Block(block) = cx.context.value(argument).owner else {
            unreachable!()
        };
        let number = cx.context.value(argument).number();
        let width = state.width[&argument];
        for edge in cx.context.block(block).incoming().to_vec() {
            let passed =
                matchers::operand_value(cx.context, cx.context.edge(edge).operands()[number]);
            let source = cx.context.edge(edge).source;
            let anchor = cx.context.block(source).terminator().expect("a terminator");
            let converted = mask(cx, &mut state, anchor, passed, width);
            cx.context
                .add_operand(OperandOwner::Edge(edge), Some(converted));
        }
    }
    let mut readers: Vec<(OperationId, ValueId)> = Vec::new();
    let mut ordered: Vec<ValueId> = selected.iter().flatten().copied().collect();
    ordered.dedup();
    for value in ordered {
        for use_ in cx.context.value(value).uses().to_vec() {
            let OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
                continue;
            };
            if cx
                .context
                .operation(user)
                .results()
                .iter()
                .any(|r| members.contains(r))
            {
                continue;
            }
            if name_of(cx, user) == Some(GenericOp::Sext)
                && state.new.get(&value) == cx.context.operation(user).results().first()
            {
                continue; // The compare's own extension.
            }
            if !readers.contains(&(user, value)) {
                readers.push((user, value));
            }
        }
    }
    for (user, value) in readers {
        read(cx, target, &mut state, user, value);
    }
    // Old mask operations go; compares stay, read by their extension.
    for &operation in &state.dead {
        for operand in cx.context.operation(operation).operands().to_vec() {
            cx.context.set_operand(operand, None);
        }
    }
    for argument in arguments {
        cx.context.remove_block_argument(argument);
    }
    for operation in state.dead {
        if cx.context.is_live(operation) {
            cx.context.invalidate_operation(operation);
        }
    }
    changed = true;
    changed
}

/// Give the target calls of `MaskTarget::mask_argument()` that read a constant mask, which is in
/// no group, its integer constant.
fn constant_mask_arguments<X, T: MaskTarget>(cx: Cx<'_, '_, X>, target: &T) -> bool {
    let mut changed = false;
    for block in cx.blocks() {
        for call in cx.context.block(block).operations().to_vec() {
            if name_of(cx, call) != Some(GenericOp::BuiltinCall) {
                continue;
            }
            let Some((index, bits)) = target.mask_argument(cx, call) else {
                continue;
            };
            let mask = cx.call_arguments(call)[index];
            let lanes = if is_constant(cx, mask) {
                constant_mask(cx, mask)
            } else {
                None
            };
            if let Some(lanes) = lanes {
                let integer = integer_constant(cx, call, &lanes, bits);
                set_mask_argument(cx, call, index, integer);
                changed = true;
            }
        }
    }
    changed
}

/// After `lower_vector_masks()`, give the target calls of `MaskTarget::mask_argument()` whose mask
/// stayed `<N x i1>`, one that a function or a load returns or whose lanes a scalar choice selects,
/// its sign extension: the target has no other form for them, and vector legalization extends the
/// mask lane by lane.
pub fn extend_mask_arguments<X, T: MaskTarget>(cx: Cx<'_, '_, X>, target: &T) -> bool {
    let mut changed = false;
    for block in cx.blocks() {
        for call in cx.context.block(block).operations().to_vec() {
            if name_of(cx, call) != Some(GenericOp::BuiltinCall) {
                continue;
            }
            let Some((index, bits)) = target.mask_argument(cx, call) else {
                continue;
            };
            let mask = cx.call_arguments(call)[index];
            if !is_mask(cx, mask) {
                continue;
            }
            let extended_type = vector_of(lanes_of(&cx.value_type(mask)), bits);
            let extended = cx.build_value(
                block,
                GenericOp::Sext,
                &extended_type,
                &[mask],
                crate::mir::generic::Cast::new(),
            );
            set_mask_argument(cx, call, index, extended);
            changed = true;
        }
    }
    changed
}

/// Make `call` read `mask`, an integer mask, as its argument `index`, with the function type that
/// says so (`MaskTarget::mask_argument()`).
pub fn set_mask_argument<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    index: usize,
    mask: ValueId,
) {
    let slot = cx.context.operation(call).operands()[index];
    cx.context.set_operand(slot, Some(mask));
    let name = cx.callee_name(call).expect("a builtin call");
    let old = match &matchers::call_view(cx.context, call)
        .expect("a call")
        .function_type
    {
        Type::Llvm(text) => LlvmType::from_mir_text(text),
        _ => unreachable!("an LLVM function type"),
    };
    let LlvmType::Function {
        result,
        mut parameters,
        variadic,
    } = old
    else {
        unreachable!("a function type");
    };
    parameters[index] = cx.value_type(mask);
    let function_type = LlvmType::Function {
        result,
        parameters,
        variadic,
    };
    cx.declare_function(&name, &function_type);
    if let Some(props) = cx
        .context
        .properties_mut::<crate::mir::OperationProperties>(call)
        && let crate::mir::generic::GenericProps::BuiltinCall(record) = props.generic_mut()
    {
        record.function_type = Type::Llvm(function_type.mir_text());
    }
}
