//! Struct and array values as one value for each scalar or vector in them (Python's
//! `isel/aggregates.py`).
//!
//! [`split_aggregates`] takes the values of structs and arrays apart, as LLVM's SelectionDAGBuilder
//! does for the value types of every instruction (ComputeValueVTs), so that no later pass has to
//! handle an operation on a whole one:
//!
//! ```text
//!     %v = load { i64, [2 x i32] }, ptr %p     three loads, at 0, 8 and 12
//!     %s = select i1 %c, {...} %v, {...} %w    three selects
//!     store {...} %s, ptr %q                   three stores
//! ```
//!
//! A leaf is a member that is no struct or array itself, named by its path of indices: the three
//! above are `(0)`, `(1, 0)` and `(1, 1)`. Loads, stores, selects, freezes and block arguments are
//! split; an `extractvalue` of a leaf becomes the leaf. Whole values are left where something takes
//! or makes one, for selection to place leaf by leaf (`x86/select/aggregate.rs`): the arguments and
//! results of calls and of the function, and the exception value of a landing pad. An `insertvalue`
//! for each leaf builds one, an `extractvalue` takes one apart.
//!
//! Memory is accessed as LLVM does it: each leaf at its offset with the alignment known there, never
//! the padding between them. The accesses of a volatile load or store are volatile and in the order
//! of their offsets. LLVM has no atomic access of a struct or array; one is refused.
use super::generic_build::{
    build_constant_of, build_iconst, build_poison, build_undef, build_values,
};
use super::generic_simplify::constant_definition;
use super::rewrite::builder::{inherit_value_name, replace_pure};
use super::rewrite::{RewriteContext, matchers};
use super::simplify::constant::C;
use super::simplify::context::read_constant;
use super::simplify::insert_extract_value::constant_fields;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::generic::{Indices, Plain};
use crate::mir::state::{input_state, join_states};
use crate::mir::{GenericOp, GenericProps, LlvmType, Type};
use std::rc::Rc;

type Cx<'a, 'b> = &'a mut RewriteContext<'b, ()>;
type R<T> = Result<T, String>;
/// Per leaf of a value the value it comes from, and the path in that.
type Origins = HashMap<Vec<i64>, (ValueId, Vec<i64>)>;

/// From how many uses on all leaves of a value are traced for the extractions that read it, rather
/// than one for each of them.
const TRACED_USES: usize = 8;

/// A scalar or vector in a struct or array: its type, its indices and its offset in bytes.
#[derive(Clone, Debug)]
pub struct Leaf {
    pub ty: LlvmType,
    pub path: Vec<i64>,
    pub offset: u64,
}

/// The scalars and vectors in a struct or array in memory order, those of members that are
/// aggregates too; anything else is itself.
pub fn aggregate_leaves(ty: &LlvmType) -> Vec<LlvmType> {
    match &*ty.resolved() {
        LlvmType::Struct { fields, .. } => fields.iter().flat_map(aggregate_leaves).collect(),
        LlvmType::Array { count, element } => {
            vec![aggregate_leaves(element); *count as usize].concat()
        }
        other => vec![other.clone()],
    }
}

/// The leaves of `ty` in the order of [`aggregate_leaves`].
pub fn leaves(layout: &crate::llvm_ir::DataLayout, ty: &LlvmType) -> R<Vec<Leaf>> {
    let member = |index: u64, offset: u64, inner: &[Leaf], result: &mut Vec<Leaf>| {
        result.extend(inner.iter().map(|leaf| {
            let mut path = Vec::with_capacity(leaf.path.len() + 1);
            path.push(index as i64);
            path.extend(&leaf.path);
            Leaf {
                ty: leaf.ty.clone(),
                path,
                offset: offset + leaf.offset,
            }
        }));
    };
    let mut result = Vec::new();
    match &*ty.resolved() {
        body @ LlvmType::Struct { fields, .. } => {
            let llvm = body.to_llvm().ok_or("a struct the layout cannot size")?;
            let offsets = layout
                .struct_layout(&llvm.types, llvm.get())
                .map_err(|e| e.to_string())?
                .field_offsets;
            for (index, (field, offset)) in fields.iter().zip(offsets).enumerate() {
                member(index as u64, offset, &leaves(layout, field)?, &mut result);
            }
        }
        LlvmType::Array { count, element } => {
            let llvm = element
                .to_llvm()
                .ok_or("an element the layout cannot size")?;
            let stride = layout
                .alloc_size(&llvm.types, llvm.get())
                .map_err(|e| e.to_string())?;
            let inner = leaves(layout, element)?;
            for index in 0..*count {
                member(index, index * stride, &inner, &mut result);
            }
        }
        _ => result.push(Leaf {
            ty: ty.clone(),
            path: Vec::new(),
            offset: 0,
        }),
    }
    Ok(result)
}

fn is_aggregate(cx: &crate::mir::Context, value: ValueId) -> bool {
    let Type::Llvm(text) = &cx.value(value).ty else {
        return false;
    };
    match text.as_bytes() {
        [b'{' | b'[', ..] | [b'<', b'{', ..] => true,
        [b'%', ..] => matches!(
            &*matchers::value_type(cx, value).resolved(),
            LlvmType::Struct { .. } | LlvmType::Array { .. }
        ),
        _ => false,
    }
}

fn gcd(a: u64, b: u64) -> u64 {
    if b == 0 { a } else { gcd(b, a % b) }
}

fn opcode(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Option<GenericOp> {
    GenericOp::from_id(cx.context.try_opcode(operation)?)
}

/// The index path of an `insertvalue` or `extractvalue`.
fn indices(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Vec<i64> {
    let GenericProps::Indices(record) = matchers::generic(cx.context, operation) else {
        panic!("an operation with indices")
    };
    record.indices.clone()
}

struct Splitter<'a, 'b> {
    cx: Cx<'a, 'b>,
    parallel_loads: bool,
    /// Where the leaves of a value come from, for values that `trace()` went through or
    /// `build_whole()` made: a value and the path in it, which may come from elsewhere in turn.
    origins: HashMap<ValueId, Origins>,
    /// What took the place of a value that `origins` may still name.
    replaced: HashMap<ValueId, ValueId>,
    /// The leaves of the types seen.
    types: HashMap<LlvmType, Rc<Vec<Leaf>>>,
    /// The constants read, and the members of the structs and arrays in them: reading each leaf of a
    /// constant takes the time of its path.
    constants: HashMap<ValueId, Option<C>>,
    members: HashMap<*const super::simplify::constant::Const, Option<Rc<Vec<C>>>>,
}

impl Splitter<'_, '_> {
    fn leaves(&mut self, ty: &LlvmType) -> R<Rc<Vec<Leaf>>> {
        if let Some(known) = self.types.get(ty) {
            return Ok(known.clone());
        }
        let found = Rc::new(leaves(&self.cx.layout, ty)?);
        self.types.insert(ty.clone(), found.clone());
        Ok(found)
    }

    /// The constant that defines `value`, other than undef and poison.
    fn constant(&mut self, value: ValueId) -> Option<C> {
        if !matchers::matches(self.cx.context, value, &[GenericOp::Constant]) {
            return None;
        }
        let context = &*self.cx.context;
        self.constants
            .entry(value)
            .or_insert_with(|| read_constant(context, value))
            .clone()
    }

    /// Python's `extract_constant()`, with the members of each constant listed once.
    fn extract_constant(&mut self, constant: C, path: &[i64]) -> Option<C> {
        let mut constant = constant;
        for &index in path {
            let data = self.cx.data.as_ref();
            // The map holds the members, and so the constants the keys point at.
            let members = self
                .members
                .entry(Rc::as_ptr(&constant))
                .or_insert_with(|| constant_fields(data, &constant).map(Rc::new))
                .clone()?;
            constant = members.get(usize::try_from(index).ok()?)?.clone();
        }
        Some(constant)
    }

    /// The value of type `ty` with the leaves `parts`.
    fn build_whole(&mut self, block: BlockId, ty: &LlvmType, parts: &[ValueId]) -> R<ValueId> {
        let leaves = self.leaves(ty)?;
        assert_eq!(leaves.len(), parts.len());
        let mut whole = build_poison(self.cx.context, self.cx.function, ty);
        for (leaf, &part) in leaves.iter().zip(parts) {
            whole = self.cx.build_value(
                block,
                GenericOp::InsertValue,
                ty,
                &[whole, part],
                Indices::new(leaf.path.clone()),
            );
        }
        if !leaves.is_empty() {
            let paths = leaves.iter().map(|leaf| leaf.path.clone());
            let parts = parts.iter().map(|&part| (part, Vec::new()));
            self.origins.insert(whole, paths.zip(parts).collect());
        }
        Ok(whole)
    }

    /// Find out where every leaf of `value` comes from in one walk over the insertions that made it.
    /// `origin()` goes over them again for each leaf it is asked for, unless they were traced.
    fn trace(&mut self, value: ValueId) -> R<()> {
        let value = self.current(value);
        if self.origins.contains_key(&value) {
            return Ok(());
        }
        let mut origins = Origins::default();
        let leaves = self.leaves(&self.cx.value_type(value))?;
        let mut left: HashSet<Vec<i64>> = leaves.iter().map(|leaf| leaf.path.clone()).collect();
        let mut at = value;
        while !left.is_empty() && !self.origins.contains_key(&at) {
            let Some(insertion) = matchers::defining_op(self.cx.context, at)
                .filter(|&o| opcode(self.cx, o) == Some(GenericOp::InsertValue))
            else {
                break;
            };
            let inputs = matchers::data_inputs(self.cx.context, insertion);
            let (whole, member) = (inputs[0], inputs[1]);
            let inserted = indices(self.cx, insertion);
            if is_aggregate(self.cx.context, member) {
                self.trace(member)?;
                for leaf in self.leaves(&self.cx.value_type(member))?.iter() {
                    let path = [&inserted[..], &leaf.path].concat();
                    if left.remove(&path) {
                        origins.insert(path, (member, leaf.path.clone()));
                    }
                }
            } else if left.remove(&inserted) {
                origins.insert(inserted, (member, Vec::new()));
            }
            at = self.current(whole);
        }
        if !left.is_empty()
            && let Some(extraction) = matchers::defining_op(self.cx.context, at)
            && opcode(self.cx, extraction) == Some(GenericOp::ExtractValue)
        {
            self.trace(matchers::data_inputs(self.cx.context, extraction)[0])?;
        }
        origins.extend(left.into_iter().map(|path| (path.clone(), (at, path))));
        self.origins.insert(value, origins);
        Ok(())
    }

    /// What `value` was replaced by, if it was.
    fn current(&self, mut value: ValueId) -> ValueId {
        while let Some(&replacement) = self.replaced.get(&value) {
            value = replacement;
        }
        value
    }

    /// The value that has the leaf at `path` of `value`, and where: the leaf itself, with no path,
    /// if an insertion put it there.
    fn origin(&self, value: ValueId, path: &[i64]) -> (ValueId, Vec<i64>) {
        let mut value = self.current(value);
        let mut path = path.to_vec();
        while !path.is_empty() {
            if let Some(known) = self.origins.get(&value) {
                let (from, inner) = &known[&path];
                if (*from, inner) != (value, &path) {
                    value = self.current(*from);
                    path.clone_from(inner);
                    continue;
                }
            }
            let Some(owner) = matchers::defining_op(self.cx.context, value) else {
                break;
            };
            match opcode(self.cx, owner) {
                Some(GenericOp::InsertValue) => {
                    let inputs = matchers::data_inputs(self.cx.context, owner);
                    let inserted = indices(self.cx, owner);
                    if path.starts_with(&inserted) {
                        value = inputs[1];
                        path.drain(..inserted.len());
                    } else {
                        value = inputs[0];
                    }
                }
                Some(GenericOp::ExtractValue) => {
                    value = matchers::data_inputs(self.cx.context, owner)[0];
                    path.splice(0..0, indices(self.cx, owner));
                }
                _ => break,
            }
            value = self.current(value);
        }
        (value, path)
    }

    /// The leaf of `value` at `path`, for a use in `block`.
    fn leaf(&mut self, block: BlockId, value: ValueId, ty: &LlvmType, path: &[i64]) -> ValueId {
        let (value, path) = self.origin(value, path);
        if path.is_empty() {
            return value;
        }
        if matchers::matches(self.cx.context, value, &[GenericOp::Poison]) {
            return build_poison(self.cx.context, self.cx.function, ty);
        }
        if matchers::is_undef_or_poison(self.cx.context, value) {
            return build_undef(self.cx.context, self.cx.function, ty);
        }
        let constant = self.constant(value);
        if let Some(leaf) = constant.and_then(|whole| self.extract_constant(whole, &path)) {
            let (op, properties) = constant_definition(&leaf, self.cx.data.as_ref());
            let entry = self.cx.function.entry(self.cx.context);
            let ty = Type::Llvm(leaf.ty().mir_text());
            return build_constant_of(
                self.cx.context,
                entry.expect("an entry block"),
                op,
                ty,
                properties,
            );
        }
        self.cx.build_value(
            block,
            GenericOp::ExtractValue,
            ty,
            &[value],
            Indices::new(path),
        )
    }

    /// All leaves of `value`, for uses in `block`.
    fn parts(&mut self, block: BlockId, value: ValueId) -> R<Vec<ValueId>> {
        self.trace(value)?;
        let leaves = self.leaves(&self.cx.value_type(value))?;
        Ok(leaves
            .iter()
            .map(|leaf| self.leaf(block, value, &leaf.ty, &leaf.path))
            .collect())
    }

    /// Replace a load, select or freeze by one of each leaf.
    fn split_definition(&mut self, operation: OperationId, name: GenericOp) -> R<()> {
        let result = self.cx.result(operation);
        let ty = self.cx.value_type(result);
        let block = self.cx.block_of(operation);
        let parts = if name == GenericOp::Load {
            self.load(operation)?
        } else {
            // A select's condition and hints are those of every leaf.
            let inputs = matchers::data_inputs(self.cx.context, operation);
            let (condition, split) = inputs.split_at(usize::from(name == GenericOp::Select));
            let sides: Vec<Vec<ValueId>> = split
                .iter()
                .map(|&value| self.parts(block, value))
                .collect::<R<_>>()?;
            let properties = matchers::generic(self.cx.context, operation).clone();
            (0..sides[0].len())
                .map(|index| {
                    let members = sides.iter().map(|side| side[index]);
                    let operands: Vec<ValueId> = condition.iter().copied().chain(members).collect();
                    let ty = self.cx.value_type(sides[0][index]);
                    self.cx
                        .build_value(block, name, &ty, &operands, properties.clone())
                })
                .collect()
        };
        let whole = self.build_whole(block, &ty, &parts)?;
        inherit_value_name(self.cx.context, result, whole);
        self.replace(result, whole);
        self.cx.context.invalidate_operation(operation);
        Ok(())
    }

    fn replace(&mut self, value: ValueId, replacement: ValueId) {
        self.cx.context.replace_uses_with(value, Some(replacement));
        self.replaced.insert(value, replacement);
    }

    fn address(&mut self, block: BlockId, pointer: ValueId, offset: u64) -> ValueId {
        if offset == 0 {
            return pointer;
        }
        let ty = self.cx.value_type(pointer);
        let amount = build_iconst(
            self.cx.context,
            self.cx.function,
            LlvmType::Integer(64),
            offset,
        );
        self.cx
            .build_value(block, GenericOp::PtrAdd, &ty, &[pointer, amount], Plain)
    }

    /// The properties of the access of a leaf at `offset` of `ty`. It is in the alias scopes of the
    /// whole one; the type tag is of the whole.
    fn access(&self, operation: OperationId, ty: &LlvmType, offset: u64) -> R<GenericProps> {
        let mut properties = matchers::generic(self.cx.context, operation).clone();
        let (ordering, align, tbaa) = match &mut properties {
            GenericProps::Load(load) => (&load.ordering, &mut load.align, &mut load.tbaa),
            GenericProps::Store(store) => (&store.ordering, &mut store.align, &mut store.tbaa),
            _ => panic!("a memory access"),
        };
        if ordering.is_some() {
            return Err(format!(
                "Unsupported atomic access of a struct or array: {ty}"
            ));
        }
        let known = if *align == 0 {
            let llvm = ty.to_llvm().ok_or("a type the layout cannot align")?;
            self.cx
                .layout
                .abi_alignment(&llvm.types, llvm.get())
                .map_err(|e| e.to_string())?
        } else {
            *align as u64
        };
        *align = gcd(known, offset) as i64;
        *tbaa = None;
        Ok(properties)
    }

    /// Load the leaves: from the same state, or in order if volatile.
    fn load(&mut self, operation: OperationId) -> R<Vec<ValueId>> {
        let block = self.cx.block_of(operation);
        let pointer = matchers::data_inputs(self.cx.context, operation)[0];
        let ty = self.cx.value_type(self.cx.result(operation));
        let GenericProps::Load(record) = matchers::generic(self.cx.context, operation) else {
            panic!("a load")
        };
        let parallel = self.parallel_loads && !record.volatile;
        let incoming = input_state(self.cx.context, operation);
        let mut state = incoming;
        let (mut parts, mut states) = (Vec::new(), Vec::new());
        for leaf in self.leaves(&ty)?.iter() {
            let address = self.address(block, pointer, leaf.offset);
            let properties = self.access(operation, &ty, leaf.offset)?;
            let loaded = build_values(
                self.cx.context,
                block,
                GenericOp::Load,
                [Type::Llvm(leaf.ty.mir_text()), Type::State],
                &[address, if parallel { incoming } else { state }],
                properties,
            );
            parts.push(loaded[0]);
            state = loaded[1];
            states.push(state);
        }
        if parallel && !parts.is_empty() {
            state = join_states(self.cx.context, block, &states, None);
        }
        let old = self.cx.context.operation(operation).results()[1];
        self.cx.context.replace_uses_with(old, Some(state));
        Ok(parts)
    }

    /// Store the leaves in the order of their offsets.
    fn store(&mut self, operation: OperationId) -> R<()> {
        let block = self.cx.block_of(operation);
        let inputs = matchers::data_inputs(self.cx.context, operation);
        let (value, pointer) = (inputs[0], inputs[1]);
        let ty = self.cx.value_type(value);
        let mut state = input_state(self.cx.context, operation);
        let parts = self.parts(block, value)?;
        for (leaf, part) in self.leaves(&ty)?.iter().zip(parts) {
            let address = self.address(block, pointer, leaf.offset);
            let properties = self.access(operation, &ty, leaf.offset)?;
            state = build_values(
                self.cx.context,
                block,
                GenericOp::Store,
                [Type::State],
                &[part, address, state],
                properties,
            )[0];
        }
        let old = self.cx.context.operation(operation).results()[0];
        self.cx.context.replace_uses_with(old, Some(state));
        self.cx.context.invalidate_operation(operation);
        Ok(())
    }

    /// Arguments for the leaves of a block's `argument`, which gives way to the value they make;
    /// `feed_arguments()` connects them.
    fn add_arguments(&mut self, block: BlockId, argument: ValueId) -> R<Vec<ValueId>> {
        let ty = self.cx.value_type(argument);
        let leaves = self.leaves(&ty)?;
        let parts: Vec<ValueId> = leaves
            .iter()
            .map(|leaf| {
                let ty = Type::Llvm(leaf.ty.mir_text());
                self.cx.context.add_argument(block, ty)
            })
            .collect();
        let whole = self.build_whole(block, &ty, &parts)?;
        self.replace(argument, whole);
        Ok(parts)
    }

    /// Pass the leaves of what each edge passes to `argument`, and remove that.
    fn feed_arguments(&mut self, argument: ValueId, parts: &[ValueId]) -> R<()> {
        let ValueProducer::Block(block) = self.cx.context.value(argument).owner else {
            panic!("a block argument")
        };
        for edge in self.cx.context.block(block).incoming().to_vec() {
            let source = self.cx.context.edge(edge).source;
            let value = passed(self.cx.context, edge, argument);
            for (&part, made) in parts.iter().zip(self.parts(source, value)?) {
                let operand = self
                    .cx
                    .context
                    .add_operand(OperandOwner::Edge(edge), Some(made));
                assert_eq!(
                    self.cx.context.operand(operand).number(),
                    self.cx.context.value(part).number()
                );
            }
        }
        self.cx.context.remove_block_argument(argument);
        Ok(())
    }

    /// Read a leaf where it comes from.
    fn fold_extraction(&mut self, extraction: OperationId) -> R<()> {
        let result = self.cx.result(extraction);
        if is_aggregate(self.cx.context, result) || self.cx.context.value(result).uses().is_empty()
        {
            return Ok(());
        }
        let source = matchers::data_inputs(self.cx.context, extraction)[0];
        let path = indices(self.cx, extraction);
        if self.cx.context.value(source).uses().len() > TRACED_USES {
            self.trace(source)?;
        }
        if self.origin(source, &path).0 != source
            || matchers::matches(self.cx.context, source, &[GenericOp::Constant])
        {
            let block = self.cx.block_of(extraction);
            let ty = self.cx.value_type(result);
            let leaf = self.leaf(block, source, &ty, &path);
            replace_pure(self.cx.context, extraction, leaf);
            self.replaced.insert(result, leaf);
        }
        Ok(())
    }
}

pub(super) fn passed(
    context: &crate::mir::Context,
    edge: crate::ir::EdgeId,
    argument: ValueId,
) -> ValueId {
    let number = context.value(argument).number();
    let operand = context.edge(edge).operands()[number];
    matchers::operand_value(context, operand)
}

pub(crate) fn splits_argument(
    context: &crate::mir::Context,
    function: &crate::mir::MIFunction,
    block: BlockId,
    argument: ValueId,
) -> bool {
    is_aggregate(context, argument) && program_argument(context, function, block, argument)
}

/// Whether a block argument is the program's to split: not one that the function's callers, its
/// returns, the unwinder or a second return set.
pub(super) fn program_argument(
    context: &crate::mir::Context,
    function: &crate::mir::MIFunction,
    block: BlockId,
    argument: ValueId,
) -> bool {
    let properties = &context.block(block).properties;
    Some(block) != function.entry(context)
        && Some(block) != function.exit(context)
        && !properties.landing_pad
        && !properties.abnormal_entry
        && !crate::mir::returns_twice::is_dispatch(context, block)
        // The leaves of a terminator's result could only be taken out behind it, on the edge:
        // selection does that (`invoke`, `callbr`).
        && !context.block(block).incoming().iter().any(|&edge| {
            let terminator = context.block(context.edge(edge).source).terminator();
            let owner = matchers::defining_op(context, passed(context, edge, argument));
            owner.is_some() && owner == terminator
        })
}

/// The whole-aggregate operations replaced with leaf operations.
pub(crate) fn splits_operation(c: &crate::mir::Context, op: OperationId, name: GenericOp) -> bool {
    let value = match name {
        GenericOp::Load | GenericOp::Select | GenericOp::Freeze => c.operation(op).results()[0],
        GenericOp::Store => matchers::data_inputs(c, op)[0],
        _ => return false,
    };
    is_aggregate(c, value)
}

/// Split the struct and array values of the function; return whether there was one.
/// `parallel_loads` as for the transfer: whether the loads of the leaves read from the same state.
pub fn split_aggregates(cx: Cx<'_, '_>, parallel_loads: bool) -> R<bool> {
    super::phases::GenericPhase::AggregatesSplit.enter(cx.function)?;
    crate::mir::identified_types(cx.data.as_ref()).with(|| split(cx, parallel_loads))
}

fn split(cx: Cx<'_, '_>, parallel_loads: bool) -> R<bool> {
    let blocks = cx.blocks();
    let any = blocks.iter().any(|&block| {
        let data = cx.context.block(block);
        let results = data.operations().iter();
        let results = results.flat_map(|&o| cx.context.operation(o).results());
        let mut values = data.arguments().iter().chain(results);
        values.any(|&value| is_aggregate(cx.context, value))
    });
    if !any {
        return Ok(false);
    }
    crate::mir::definition_order::sort_into_definition_order(cx.context, cx.function);
    let blocks = cx.blocks();
    let operations: Vec<OperationId> = blocks
        .iter()
        .flat_map(|&block| cx.context.block(block).operations().to_vec())
        .collect();
    let mut splitter = Splitter {
        cx,
        parallel_loads,
        origins: HashMap::default(),
        replaced: HashMap::default(),
        types: HashMap::default(),
        constants: HashMap::default(),
        members: HashMap::default(),
    };
    let mut arguments = Vec::new();
    for &block in &blocks {
        for argument in splitter.cx.context.block(block).arguments().to_vec() {
            if splits_argument(splitter.cx.context, splitter.cx.function, block, argument) {
                arguments.push((argument, splitter.add_arguments(block, argument)?));
            }
        }
    }
    for operation in operations {
        if let Some(name) = opcode(splitter.cx, operation)
            && splits_operation(splitter.cx.context, operation, name)
        {
            if name == GenericOp::Store {
                splitter.store(operation)?;
            } else {
                splitter.split_definition(operation, name)?;
            }
        }
    }
    for (argument, parts) in arguments {
        splitter.feed_arguments(argument, &parts)?;
    }
    for &block in &blocks {
        for operation in splitter.cx.context.block(block).operations().to_vec() {
            if opcode(splitter.cx, operation) == Some(GenericOp::ExtractValue) {
                splitter.fold_extraction(operation)?;
            }
        }
    }
    remove_unread(splitter.cx, &blocks);
    Ok(true)
}

/// Remove the members and constants that nothing reads any more.
fn remove_unread(cx: Cx<'_, '_>, blocks: &[BlockId]) {
    let mut pending: Vec<OperationId> = blocks
        .iter()
        .flat_map(|&block| cx.context.block(block).operations().to_vec())
        .collect();
    while let Some(operation) = pending.pop() {
        if !cx.context.is_live(operation) {
            continue;
        }
        let removable = matches!(
            opcode(cx, operation),
            Some(
                GenericOp::InsertValue
                    | GenericOp::ExtractValue
                    | GenericOp::Constant
                    | GenericOp::Undef
                    | GenericOp::Poison
            )
        );
        let data = cx.context.operation(operation);
        if !removable
            || data
                .results()
                .iter()
                .any(|&result| !cx.context.value(result).uses().is_empty())
        {
            continue;
        }
        let producers: Vec<OperationId> = data
            .operands()
            .iter()
            .filter_map(|&operand| cx.context.operand(operand).value)
            .filter_map(|value| matchers::defining_op(cx.context, value))
            .collect();
        cx.context.invalidate_operation(operation);
        pending.extend(producers);
    }
}
