//! Vectors and struct members in the form a function boundary gives them (Python's
//! `x86/isel/boundary_values.py`).
//!
//! LLVM passes and returns each scalar or vector of an argument or a result on its own, and one that
//! no register holds as it is in another form ([`boundary_members`]):
//!
//! ```text
//! <2 x float>             the low lanes of a <4 x float>
//! <4 x i1>                a <4 x i32>, whose lowest bits count
//! <3 x i8>, <1 x i64>     each lane as a scalar
//! <8 x float>             two <4 x float> without AVX
//! ```
//!
//! A result whose members do not all find a register returns in memory instead, where each member has
//! the bytes a store of it writes, no more ([`memory_pieces`]):
//!
//! ```text
//! half                    an i16
//! i1, i24                 an i8, zero-extended, an i16 and an i8
//! <3 x float>             a double and a float
//! ```
//!
//! [`legalize_boundary_values`] gives the arguments and results of the function and of its calls the
//! types of these members and pieces, a struct where there are several, and converts between them and
//! the program's values next to the boundary. Values whose form is their own stay as they are. It runs
//! before `split_aggregates`, which connects the conversions to the members themselves, and selection
//! finds only members it can place: in a register, or with one load or store.
use super::abi::{boundary_members, declared_result, memory_pieces, returns_in_memory};
use super::policy::X86Policy;
use super::vector_policy::{element_bits, vector_register_bits};
use crate::ir::{BlockId, OperandId, OperandOwner, OperationId, ValueId};
use crate::isel::aggregates::{Leaf, leaves};
use crate::isel::generic_build::{ResultType, build, build_constant, build_iconst, build_poison};
use crate::isel::rewrite::builder::Const;
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::mir::generic::{BinOp, Branch, Cast, Indices, Plain};
use crate::mir::{GenericOp, LlvmType, Module, Type};

type Cx<'a, 'b> = &'a mut RewriteContext<'b, ()>;
type R<T> = Result<T, String>;
/// The offset and type of each part of a member; the offsets count only in memory.
type Pieces = Vec<(u64, LlvmType)>;

fn vector(element: LlvmType, count: u64) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element),
    }
}

fn shape(ty: &LlvmType) -> Option<(u64, &LlvmType)> {
    match ty {
        LlvmType::Vector { count, element, .. } => Some((*count, element)),
        _ => None,
    }
}

fn is_vector(ty: &LlvmType) -> bool {
    shape(ty).is_some()
}

fn is_mask(ty: &LlvmType) -> bool {
    shape(ty).is_some_and(|(_, element)| *element == LlvmType::Integer(1))
}

fn lanes(ty: &LlvmType) -> u64 {
    shape(ty).expect("a vector").0
}

fn cast(cx: Cx<'_, '_>, block: BlockId, op: GenericOp, ty: &LlvmType, value: ValueId) -> ValueId {
    if cx.value_type(value) == *ty {
        return value;
    }
    cx.build_value(block, op, ty, &[value], Cast::new())
}

/// The `order` of lanes of `first` and `second`, none for one that does not matter.
fn shuffle(
    cx: Cx<'_, '_>,
    block: BlockId,
    first: ValueId,
    second: Option<ValueId>,
    order: &[Option<u64>],
) -> ValueId {
    let ty = cx.value_type(first);
    let (count, element) = shape(&ty).expect("a vector");
    if second.is_none() && order.iter().copied().eq((0..count).map(Some)) {
        return first;
    }
    let indices: Vec<String> = order
        .iter()
        .map(|lane| lane.map_or("i32 poison".into(), |lane| format!("i32 {lane}")))
        .collect();
    let count = order.len() as u64;
    let mask = Const::Text(
        vector(LlvmType::Integer(32), count),
        format!("<{}>", indices.join(", ")),
    );
    let second = second.unwrap_or_else(|| build_poison(cx.context, cx.function, &ty));
    let mask = build_constant(cx.context, cx.function, &mask);
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        vector(element.clone(), count),
        &[first, second, mask],
        Plain,
    )
}

/// A vector of `count` lanes, from `start` on those of `value` there are.
fn slice(cx: Cx<'_, '_>, block: BlockId, value: ValueId, start: u64, count: u64) -> ValueId {
    let there = lanes(&cx.value_type(value));
    let order: Vec<Option<u64>> = (start..start + count)
        .map(|lane| (lane < there).then_some(lane))
        .collect();
    shuffle(cx, block, value, None, &order)
}

/// The first `count` lanes of the vectors `parts` of one type, one after the other.
fn join(cx: Cx<'_, '_>, block: BlockId, parts: &[ValueId], count: u64) -> ValueId {
    let mut parts = parts.to_vec();
    while parts.len() > 1 {
        let width = lanes(&cx.value_type(parts[0]));
        let order: Vec<Option<u64>> = (0..2 * width).map(Some).collect();
        parts = parts
            .chunks(2)
            .map(|pair| match *pair {
                [first, second] => shuffle(cx, block, first, Some(second), &order),
                _ => slice(cx, block, pair[0], 0, 2 * width),
            })
            .collect();
    }
    slice(cx, block, parts[0], 0, count)
}

fn extract(cx: Cx<'_, '_>, block: BlockId, value: ValueId, lane: u64) -> ValueId {
    let ty = cx.value_type(value);
    let (_, element) = shape(&ty).expect("a vector");
    let index = build_iconst(cx.context, cx.function, LlvmType::Integer(64), lane);
    cx.build_value(
        block,
        GenericOp::ExtractElement,
        element.clone(),
        &[value, index],
        Plain,
    )
}

fn insert(cx: Cx<'_, '_>, block: BlockId, vector: ValueId, value: ValueId, lane: u64) -> ValueId {
    let ty = cx.value_type(vector);
    let index = build_iconst(cx.context, cx.function, LlvmType::Integer(64), lane);
    cx.build_value(
        block,
        GenericOp::InsertElement,
        ty,
        &[vector, value, index],
        Plain,
    )
}

/// The lanes of the vector type `ty` in 16 bytes.
fn chunk_lanes(ty: &LlvmType) -> u64 {
    u64::from(128 / element_bits(ty))
}

/// A vector as its `vector_members()`.
fn to_members(
    cx: Cx<'_, '_>,
    block: BlockId,
    value: ValueId,
    members: &[LlvmType],
) -> Vec<ValueId> {
    let count = members.len() as u64;
    if !is_vector(&members[0]) {
        return (0..count)
            .map(|lane| extract(cx, block, value, lane))
            .collect();
    }
    let ty = cx.value_type(value);
    if is_mask(&ty) {
        // The comparison that makes most masks gives such lanes.
        return vec![cast(cx, block, GenericOp::Sext, &members[0], value)];
    }
    let width = lanes(&members[0]);
    if width > lanes(&ty) && width > chunk_lanes(&ty) {
        // 16 bytes at a time, as such a vector is loaded or computed.
        let chunk = chunk_lanes(&ty);
        let chunks: Vec<ValueId> = (0..width)
            .step_by(chunk as usize)
            .map(|at| slice(cx, block, value, at, chunk))
            .collect();
        return vec![join(cx, block, &chunks, width)];
    }
    (0..count)
        .map(|index| slice(cx, block, value, index * width, width))
        .collect()
}

/// The vector of type `ty` whose `vector_members()` are `parts`.
fn from_members(cx: Cx<'_, '_>, block: BlockId, parts: &[ValueId], ty: &LlvmType) -> ValueId {
    if !is_vector(&cx.value_type(parts[0])) {
        let mut whole = build_poison(cx.context, cx.function, ty);
        for (lane, &part) in (0..).zip(parts) {
            whole = insert(cx, block, whole, part, lane);
        }
        return whole;
    }
    if is_mask(ty) {
        return cast(cx, block, GenericOp::Trunc, ty, parts[0]);
    }
    join(cx, block, parts, lanes(ty))
}

fn shifted(cx: Cx<'_, '_>, block: BlockId, op: GenericOp, value: ValueId, bits: u64) -> ValueId {
    if bits == 0 {
        return value;
    }
    let ty = cx.value_type(value);
    let amount = build_iconst(cx.context, cx.function, &ty, bits);
    cx.build_value(block, op, &ty, &[value, amount], BinOp::new())
}

/// The integer of the whole bytes of one of `bits`.
fn whole_bytes(bits: u32) -> LlvmType {
    LlvmType::Integer(bits.div_ceil(8) * 8)
}

fn integer_to_pieces(
    cx: Cx<'_, '_>,
    block: BlockId,
    value: ValueId,
    bits: u32,
    pieces: &Pieces,
) -> Vec<ValueId> {
    let value = cast(cx, block, GenericOp::Zext, &whole_bytes(bits), value);
    pieces
        .iter()
        .map(|(offset, piece)| {
            let low = shifted(cx, block, GenericOp::Lshr, value, 8 * offset);
            cast(cx, block, GenericOp::Trunc, piece, low)
        })
        .collect()
}

fn integer_from_pieces(
    cx: Cx<'_, '_>,
    block: BlockId,
    parts: &[ValueId],
    pieces: &Pieces,
    bits: u32,
) -> ValueId {
    let whole = whole_bytes(bits);
    let mut result: Option<ValueId> = None;
    for (&part, (offset, _)) in parts.iter().zip(pieces) {
        let part = cast(cx, block, GenericOp::Zext, &whole, part);
        let part = shifted(cx, block, GenericOp::Shl, part, 8 * offset);
        result = Some(match result {
            None => part,
            Some(low) => cx.build_value(block, GenericOp::Or, &whole, &[low, part], BinOp::new()),
        });
    }
    let result = result.expect("a piece");
    cast(
        cx,
        block,
        GenericOp::Trunc,
        &LlvmType::Integer(bits),
        result,
    )
}

/// The vector of 16 bytes with lanes of the type of a piece.
fn piece_vector(piece: &LlvmType) -> LlvmType {
    let size = match piece {
        LlvmType::Pointer { .. } => 8,
        LlvmType::Integer(bits) => u64::from(bits / 8),
        LlvmType::Half => 2,
        LlvmType::Float => 4,
        LlvmType::Double => 8,
        other => panic!("a piece of a vector in memory: {other}"),
    };
    vector(piece.clone(), 16 / size)
}

/// A member of a result as its [`memory_pieces`].
fn to_pieces(cx: Cx<'_, '_>, block: BlockId, value: ValueId, pieces: &Pieces) -> Vec<ValueId> {
    let mut value = value;
    let mut ty = cx.value_type(value);
    if is_vector(&ty) && lanes(&ty) == 1 {
        let lane = extract(cx, block, value, 0);
        return to_pieces(cx, block, lane, pieces);
    }
    if is_mask(&ty) {
        ty = LlvmType::Integer(lanes(&ty) as u32);
        value = cast(cx, block, GenericOp::Bitcast, &ty, value);
    }
    if let LlvmType::Integer(bits) = ty {
        return integer_to_pieces(cx, block, value, bits, pieces);
    }
    if !is_vector(&ty) {
        let [(_, piece)] = &pieces[..] else {
            panic!("a scalar of several pieces")
        };
        return vec![cast(cx, block, GenericOp::Bitcast, piece, value)];
    }
    let whole = pieces.iter().filter(|(_, piece)| is_vector(piece)).count() as u64;
    let chunk = chunk_lanes(&ty);
    let mut rest: Option<ValueId> = None;
    let mut result = Vec::new();
    for (offset, piece) in pieces {
        if is_vector(piece) {
            result.push(slice(cx, block, value, offset / 16 * chunk, chunk));
            continue;
        }
        let rest = *rest.get_or_insert_with(|| slice(cx, block, value, whole * chunk, chunk));
        let in_lanes = piece_vector(piece);
        let source = cast(cx, block, GenericOp::Bitcast, &in_lanes, rest);
        let lane = (offset - 16 * whole) * lanes(&in_lanes) / 16;
        result.push(extract(cx, block, source, lane));
    }
    result
}

/// The member of type `ty` whose [`memory_pieces`] are `parts`.
fn from_pieces(
    cx: Cx<'_, '_>,
    block: BlockId,
    parts: &[ValueId],
    pieces: &Pieces,
    ty: &LlvmType,
) -> ValueId {
    if let Some((1, element)) = shape(ty) {
        let lane = from_pieces(cx, block, parts, pieces, element);
        let poison = build_poison(cx.context, cx.function, ty);
        return insert(cx, block, poison, lane, 0);
    }
    if is_mask(ty) {
        let bits = integer_from_pieces(cx, block, parts, pieces, lanes(ty) as u32);
        return cast(cx, block, GenericOp::Bitcast, ty, bits);
    }
    if let LlvmType::Integer(bits) = ty {
        return integer_from_pieces(cx, block, parts, pieces, *bits);
    }
    let Some((count, element)) = shape(ty) else {
        let &[part] = parts else {
            panic!("a scalar of several pieces")
        };
        return cast(cx, block, GenericOp::Bitcast, ty, part);
    };
    let mut whole: Vec<ValueId> = Vec::new();
    let mut rest: Option<ValueId> = None;
    for (&part, (offset, piece)) in parts.iter().zip(pieces) {
        if is_vector(piece) {
            whole.push(part);
            continue;
        }
        let in_lanes = piece_vector(piece);
        let before = match rest {
            None => build_poison(cx.context, cx.function, &in_lanes),
            Some(rest) => cast(cx, block, GenericOp::Bitcast, &in_lanes, rest),
        };
        // The pieces that are vectors come first.
        let lane = (offset - 16 * whole.len() as u64) * lanes(&in_lanes) / 16;
        rest = Some(insert(cx, block, before, part, lane));
    }
    if let Some(rest) = rest {
        let chunk = vector(element.clone(), chunk_lanes(ty));
        whole.push(cast(cx, block, GenericOp::Bitcast, &chunk, rest));
    }
    join(cx, block, &whole, count)
}

/// A scalar or vector of a value and what it crosses as.
struct Member {
    leaf: Leaf,
    pieces: Pieces,
    in_memory: bool,
}

impl Member {
    /// Whether it crosses as it is; selection has the words of an i128.
    fn own(&self) -> bool {
        matches!(&self.pieces[..], [(0, piece)] if *piece == self.leaf.ty)
            || self.leaf.ty == LlvmType::Integer(128)
    }

    fn types(&self) -> Vec<LlvmType> {
        if self.own() {
            vec![self.leaf.ty.clone()]
        } else {
            self.pieces.iter().map(|(_, piece)| piece.clone()).collect()
        }
    }

    fn take_apart(&self, cx: Cx<'_, '_>, block: BlockId, value: ValueId) -> Vec<ValueId> {
        if self.own() {
            vec![value]
        } else if self.in_memory {
            to_pieces(cx, block, value, &self.pieces)
        } else {
            to_members(cx, block, value, &self.types())
        }
    }

    fn put_together(&self, cx: Cx<'_, '_>, block: BlockId, parts: &[ValueId]) -> ValueId {
        if self.own() {
            parts[0]
        } else if self.in_memory {
            from_pieces(cx, block, parts, &self.pieces, &self.leaf.ty)
        } else {
            from_members(cx, block, parts, &self.leaf.ty)
        }
    }
}

/// How a value of type `source` crosses a boundary: as one of `ty`, a struct unless there is a single
/// part, in a register, and `source` is no struct.
struct Form {
    source: LlvmType,
    ty: LlvmType,
    members: Vec<Member>,
}

impl Form {
    fn is_struct(&self) -> bool {
        matches!(self.ty, LlvmType::Struct { .. })
    }

    fn send(&self, cx: Cx<'_, '_>, block: BlockId, value: ValueId) -> ValueId {
        let mut parts = Vec::new();
        for member in &self.members {
            let own = member_of(cx, block, value, &member.leaf.path, &member.leaf.ty);
            parts.extend(member.take_apart(cx, block, own));
        }
        if !self.is_struct() {
            return parts[0];
        }
        let parts = (0..).map(|i| vec![i]).zip(parts).collect::<Vec<_>>();
        build_struct(cx, block, &self.ty, &parts)
    }

    /// Retype `value`, an argument or the result of a call, and give its uses what it stands for,
    /// converted in `block`.
    fn receive(&self, cx: Cx<'_, '_>, block: BlockId, value: ValueId) {
        let uses = cx.context.value(value).uses().to_vec();
        cx.context.set_value_type(value, (&self.ty).result_type());
        if uses.is_empty() {
            return;
        }
        let mut index = 0;
        let mut members = Vec::new();
        for member in &self.members {
            let mut parts = Vec::new();
            for ty in member.types() {
                let path = if self.is_struct() {
                    vec![index]
                } else {
                    vec![]
                };
                parts.push(member_of(cx, block, value, &path, &ty));
                index += 1;
            }
            let whole = member.put_together(cx, block, &parts);
            members.push((member.leaf.path.clone(), whole));
        }
        let whole = if members[0].0.is_empty() {
            members[0].1
        } else {
            build_struct(cx, block, &self.source, &members)
        };
        for use_ in uses {
            cx.context.set_operand(use_, Some(whole));
        }
    }
}

fn member_of(
    cx: Cx<'_, '_>,
    block: BlockId,
    value: ValueId,
    path: &[i64],
    ty: &LlvmType,
) -> ValueId {
    if path.is_empty() {
        return value;
    }
    cx.build_value(
        block,
        GenericOp::ExtractValue,
        ty,
        &[value],
        Indices::new(path.to_vec()),
    )
}

fn build_struct(
    cx: Cx<'_, '_>,
    block: BlockId,
    ty: &LlvmType,
    members: &[(Vec<i64>, ValueId)],
) -> ValueId {
    let mut whole = build_poison(cx.context, cx.function, ty);
    for (path, member) in members {
        whole = cx.build_value(
            block,
            GenericOp::InsertValue,
            ty,
            &[whole, *member],
            Indices::new(path.clone()),
        );
    }
    whole
}

struct Boundaries<'a, 'b> {
    cx: Cx<'a, 'b>,
    policy: &'a X86Policy,
    vector_bits: u32,
}

impl Boundaries<'_, '_> {
    /// How a value of type `ty` crosses, or none for one that does as it is.
    fn form(&self, ty: LlvmType, in_memory: bool) -> R<Option<Form>> {
        if !matches!(
            ty,
            LlvmType::Vector { .. }
                | LlvmType::Struct { .. }
                | LlvmType::Array { .. }
                | LlvmType::Named(_)
                | LlvmType::Half
                | LlvmType::BFloat
        ) {
            return Ok(None); // Any other scalar is a piece itself.
        }
        let mut members = Vec::new();
        for leaf in leaves(&self.cx.layout, &ty)? {
            members.push(Member {
                pieces: self.pieces(&leaf.ty, in_memory)?,
                leaf,
                in_memory,
            });
        }
        if members.iter().all(Member::own) {
            return Ok(None);
        }
        let mut types: Vec<LlvmType> = members.iter().flat_map(Member::types).collect();
        // A result in memory is a struct always, for selection to load.
        let single = types.len() == 1 && is_vector(&ty) && !in_memory;
        Ok(Some(Form {
            source: ty,
            ty: if single {
                types.remove(0)
            } else {
                LlvmType::Struct {
                    fields: types,
                    packed: false,
                }
            },
            members,
        }))
    }

    fn pieces(&self, ty: &LlvmType, in_memory: bool) -> R<Pieces> {
        if in_memory {
            return memory_pieces(ty, &self.cx.layout);
        }
        if !is_vector(ty) {
            return Ok(vec![(0, ty.clone())]);
        }
        let members = boundary_members(ty, self.vector_bits)?;
        if is_mask(ty)
            && lanes(ty) == 64
            && self.vector_bits >= 512
            && !self.policy.features.contains(super::features::FeatureBWI)
        {
            return Err(
                "Unsupported argument or result type <64 x i1>: without avx512bw it takes 64 scalars"
                    .into(),
            );
        }
        Ok(members.into_iter().map(|member| (0, member)).collect())
    }

    /// How a result declared as `declared` returns. `value` may have another type already, as
    /// vectors for `fp128` (`isel/quad.rs`).
    fn result_form(&self, value: ValueId, declared: &LlvmType, convention: u16) -> R<Option<Form>> {
        let in_memory = returns_in_memory(declared, self.vector_bits, convention)?;
        self.form(self.cx.value_type(value), in_memory)
    }

    /// Convert the result of `call`, unless the function returns just that, `returned` being what
    /// it returns as.
    fn call_result(&mut self, call: OperationId, returned: Option<&LlvmType>) -> R<bool> {
        let view = matchers::call_view(self.cx.context, call).ok_or("a call without its record")?;
        let Type::Llvm(text) = view.function_type else {
            return Err("a call without its function type".into());
        };
        let convention = view.calling_convention as u16;
        let LlvmType::Function { result, .. } = LlvmType::from_mir_text(text) else {
            return Err("a call without its function type".into());
        };
        let declared = result.resolved().into_owned();
        if declared == LlvmType::Void {
            return Ok(false);
        }
        let result = matchers::result_value(self.cx.context, call);
        let Some(form) = self.result_form(result, &declared, convention)? else {
            return Ok(false);
        };
        let exit = self.cx.function.exit(self.cx.context);
        let context = &mut *self.cx.context;
        if let &[only] = context.value(result).uses()
            && let OperandOwner::Edge(edge) = context.operand(only).owner
            && Some(context.edge(edge).dest) == exit
            && Some(&form.ty) == returned
        {
            // Nothing between the call and the return, for a tail call.
            context.set_value_type(result, (&form.ty).result_type());
            return Ok(true);
        }
        let receiver = self.receiver(call, result)?;
        form.receive(self.cx, receiver, result);
        Ok(true)
    }

    /// The block that has the result of `call` to itself: that of an invoke exists past the normal
    /// edge only.
    fn receiver(&mut self, call: OperationId, result: ValueId) -> R<BlockId> {
        let block = self.cx.block_of(call);
        let context = &mut *self.cx.context;
        if context.opcode(call) != GenericOp::Invoke.id() {
            return Ok(block);
        }
        let edge = context.block(block).outgoing()[0];
        let dest = context.edge(edge).dest;
        if context.block(dest).properties.abnormal_entry {
            return Err(format!(
                "Unsupported result type of a returns-twice call: {}",
                matchers::value_type(context, result)
            ));
        }
        let passed = context
            .value(result)
            .uses()
            .iter()
            .any(|&use_| context.operand(use_).owner == OperandOwner::Edge(edge));
        if context.block(dest).incoming().len() == 1 && !passed {
            return Ok(dest);
        }
        let receiver = super::passes::split_edge(context, self.cx.function, edge);
        build(context, receiver, GenericOp::Br, &[], Branch::new());
        Ok(receiver)
    }

    fn run(&mut self, declared: Option<(LlvmType, u16)>) -> R<bool> {
        let function = self.cx.function;
        let is_state =
            |cx: &RewriteContext<'_, ()>, value: ValueId| cx.context.value(value).ty == Type::State;
        let exit = function.exit(self.cx.context).expect("an exit block");
        let result = self
            .cx
            .context
            .block(exit)
            .arguments()
            .iter()
            .copied()
            .find(|&value| !is_state(self.cx, value));
        let mut returned = None;
        if let Some(result) = result {
            let (declared, convention) =
                declared.unwrap_or_else(|| (self.cx.value_type(result), super::abi::C));
            returned = self.result_form(result, &declared, convention)?;
            if let Some(form) = &returned {
                let ty = (&form.ty).result_type();
                self.cx.context.set_value_type(result, ty);
            }
        }
        let mut changed = returned.is_some();
        let entry = function.entry(self.cx.context).expect("an entry block");
        for argument in self.cx.context.block(entry).arguments().to_vec() {
            if !is_state(self.cx, argument)
                && let Some(form) = self.form(self.cx.value_type(argument), false)?
            {
                form.receive(self.cx, entry, argument);
                changed = true;
            }
        }
        for block in self.cx.blocks() {
            for operation in self.cx.context.block(block).operations().to_vec() {
                let opcode = self.cx.context.opcode(operation);
                if opcode != GenericOp::Call.id() && opcode != GenericOp::Invoke.id() {
                    continue;
                }
                for operand in call_operands(self.cx, operation) {
                    let value = matchers::operand_value(self.cx.context, operand);
                    if let Some(form) = self.form(self.cx.value_type(value), false)? {
                        let sent = form.send(self.cx, block, value);
                        self.cx.context.set_operand(operand, Some(sent));
                        changed = true;
                    }
                }
                changed |= self.call_result(operation, returned.as_ref().map(|form| &form.ty))?;
            }
        }
        if let Some(form) = &returned {
            for edge in self.cx.context.block(exit).incoming().to_vec() {
                let source = self.cx.context.edge(edge).source;
                for operand in self.cx.context.edge(edge).operands().to_vec() {
                    let value = matchers::operand_value(self.cx.context, operand);
                    // A tail call's result has the type by now.
                    if !is_state(self.cx, value) && self.cx.value_type(value) == form.source {
                        let sent = form.send(self.cx, source, value);
                        self.cx.context.set_operand(operand, Some(sent));
                    }
                }
            }
        }
        Ok(changed)
    }
}

fn call_operands(cx: &RewriteContext<'_, ()>, call: OperationId) -> Vec<OperandId> {
    let count = matchers::call_arguments(cx.context, call).len();
    cx.context.operation(call).operands()[1..1 + count].to_vec()
}

/// Give the arguments and results of the function and of its calls the types they cross the boundary
/// in; whether one changed.
pub fn legalize_boundary_values(module: &mut Module, function: usize) -> R<bool> {
    let name = module.functions[function].name.clone();
    let declared = declared_result(module, &name);
    let Module {
        contexts,
        functions,
        data,
        target,
        ..
    } = module;
    let policy = X86Policy::for_function_parts(functions, function, target, data.as_ref())?;
    let layout = crate::isel::rewrite::module_layout(target, data.as_ref());
    let mut cx = RewriteContext::new(&mut contexts[function], &functions[function], data, ())
        .with_layout(layout);
    let identified = crate::mir::identified_types(cx.data.as_ref());
    let mut boundaries = Boundaries {
        cx: &mut cx,
        policy: &policy,
        vector_bits: vector_register_bits(&policy),
    };
    identified.with(|| boundaries.run(declared))
}
