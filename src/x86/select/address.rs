//! Matching `base + index * scale + displacement` addresses (Python's `x86/isel/_isel_address.py`).
//!
//! Arithmetic LEAs and memory operands use the same matcher. Each accepted step opens one generic
//! MIR expression while keeping a representable address; a step which would need another register
//! or an unencodable displacement leaves that value to be computed separately. Matching is
//! bounded and does not reassociate the MIR or transfer overflow flags to other operations.
use super::Result;
use crate::bytes::ByteString;
use crate::hash::HashSet;
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::isel::masked_memory::{MaskedKind, masked_kind_in};
use crate::isel::rewrite::matchers;
use crate::llvm_ir::DataLayout;
use crate::mir::generic::Flags;
use crate::mir::x86_ops::X86Op;
use crate::mir::{Context, DataValue, GenericOp, GenericProps, LlvmType};
use crate::x86::operands::{ConstantAddress, Relocation, Segment};
use num_traits::ToPrimitive;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AddressMatch {
    pub address: Option<ConstantAddress>,
    pub base: Option<ValueId>,
    pub index: Option<ValueId>,
    /// The log2 of the index multiplier.
    pub scale: u8,
    pub segment: Option<Segment>,
}

/// What the matcher needs beyond the context: the layout and the module's data (the locality
/// of global symbols).
pub struct AddressEnv<'a> {
    pub cx: &'a Context,
    pub layout: &'a DataLayout,
    pub data: Option<&'a crate::llvm_ir::Module>,
    pub protected: &'a HashSet<ValueId>,
    /// Pointer sums a load opens whatever their other uses and protection
    /// (`latency_address_folds`).
    pub open_shared: Option<&'a HashSet<ValueId>>,
    /// The function's constant pool (LLVM text): its private definitions are local.
    pub pool: Option<&'a str>,
}

fn opcode(cx: &Context, op: OperationId) -> Option<GenericOp> {
    GenericOp::from_id(cx.opcode(op))
}

fn number_of(cx: &Context, user: OperationId, use_: crate::ir::OperandId) -> usize {
    cx.operation(user)
        .operands()
        .iter()
        .position(|&o| o == use_)
        .expect("an operand of its owner")
}

/// The operation that uses `use_`, if an operation does.
fn user_of(cx: &Context, use_: crate::ir::OperandId) -> Option<OperationId> {
    match cx.operand(use_).owner {
        OperandOwner::Operation(op) => Some(op),
        OperandOwner::Edge(_) => None,
    }
}

/// The operand number of the address an intrinsic call accesses as a load does: a masked load or
/// store, or a prefetch (Python's `call_address_operand`).
pub fn call_address_operand(cx: &Context, operation: OperationId) -> Option<usize> {
    match masked_kind_in(cx, operation) {
        Some(MaskedKind::Load) => return Some(0),
        Some(MaskedKind::Store) => return Some(1),
        _ => {}
    }
    (matchers::callee_name(cx, operation)
        .as_deref()
        .is_some_and(|name| ADDRESSING_INTRINSICS.contains(&name)))
    .then_some(0)
}

/// Whether the use addresses memory: a load's or store's pointer or a call's address operand.
fn addresses_memory(cx: &Context, user: OperationId, number: usize) -> bool {
    let op = opcode(cx, user);
    (op == Some(GenericOp::Load) && number == 0)
        || (op == Some(GenericOp::Store) && number == 1)
        || call_address_operand(cx, user) == Some(number)
}

/// Whether a pointer and its constant-offset descendants only address memory (bounded walk).
pub fn only_addressed(cx: &Context, value: ValueId) -> bool {
    let mut pending = vec![value];
    let mut visited: HashSet<ValueId> = HashSet::default();
    while let Some(pointer) = pending.pop() {
        if visited.contains(&pointer) {
            continue;
        }
        if visited.len() >= 64 {
            return false;
        }
        visited.insert(pointer);
        for &use_ in cx.value(pointer).uses() {
            let Some(user) = user_of(cx, use_) else {
                return false;
            };
            let number = number_of(cx, user, use_);
            if addresses_memory(cx, user, number) {
                continue;
            }
            if opcode(cx, user) == Some(GenericOp::PtrAdd)
                && number == 0
                && matchers::int_constant(
                    cx,
                    matchers::operand_value(cx, cx.operation(user).operands()[1]),
                )
                .is_some()
            {
                pending.push(matchers::result_value(cx, user));
                continue;
            }
            return false;
        }
    }
    true
}

/// Whether every path from the definition requires its register value: the materializing blocks
/// and edges together post-dominate it. Uncovered exits, cycles and large searches leave the
/// address foldable.
fn must_materialize(
    cx: &Context,
    definition: BlockId,
    blocks: &HashSet<BlockId>,
    edges: &HashSet<crate::ir::EdgeId>,
) -> bool {
    let mut pending = vec![(definition, false)];
    let mut active: HashSet<BlockId> = HashSet::default();
    let mut complete: HashSet<BlockId> = HashSet::default();
    while let Some((block, closing)) = pending.pop() {
        if complete.contains(&block) {
            continue;
        }
        if closing {
            active.remove(&block);
            complete.insert(block);
            continue;
        }
        if active.contains(&block) || active.len() + complete.len() >= 64 {
            return false;
        }
        if blocks.contains(&block) {
            complete.insert(block);
            continue;
        }
        let outgoing = cx.block(block).outgoing();
        if outgoing.is_empty() {
            return false;
        }
        active.insert(block);
        pending.push((block, true));
        for &edge in outgoing {
            if edges.contains(&edge) {
                continue;
            }
            let dest = cx.edge(edge).dest;
            if dest == definition {
                return false;
            }
            pending.push((dest, false));
        }
    }
    true
}

/// Pointer sums guaranteed to materialize as register values: those with register uses that
/// cover every path from the definition (Python's `protected_addresses`).
pub fn protected_addresses(cx: &Context, function: &crate::mir::MIFunction) -> HashSet<ValueId> {
    let mut protected = HashSet::default();
    for &block in function.blocks(cx) {
        for &operation in cx.block(block).operations() {
            if opcode(cx, operation) == Some(GenericOp::Add) {
                // A constant add of a direct scalar carried update retains that update: its
                // backedge already needs next in a register; unfolding it into a LEA would
                // overlap old and next again.
                let inputs = matchers::data_inputs(cx, operation);
                let (mut left, mut right) = (inputs[0], inputs[1]);
                if matchers::int_constant(cx, right).is_none() {
                    std::mem::swap(&mut left, &mut right);
                }
                if matchers::int_constant(cx, right).is_some()
                    && crate::isel::generic_analysis::loop_values::is_tested_carried_add(cx, left)
                {
                    protected.insert(left);
                }
                continue;
            }
            if opcode(cx, operation) != Some(GenericOp::PtrAdd) {
                continue;
            }
            let value = matchers::result_value(cx, operation);
            let mut blocks = HashSet::default();
            let mut edges = HashSet::default();
            for &use_ in cx.value(value).uses() {
                match cx.operand(use_).owner {
                    OperandOwner::Edge(edge) => {
                        edges.insert(edge);
                    }
                    OperandOwner::Operation(user) => {
                        if opcode(cx, user) == Some(GenericOp::PtrAdd) {
                            continue;
                        }
                        if addresses_memory(cx, user, number_of(cx, user, use_)) {
                            continue;
                        }
                        blocks.insert(cx.operation(user).block.expect("a placed user"));
                    }
                }
            }
            if (!blocks.is_empty() || !edges.is_empty())
                && must_materialize(cx, block, &blocks, &edges)
            {
                protected.insert(value);
            }
        }
    }
    protected
}

fn signed(value: i128, bits: u32) -> i128 {
    let masked = value & ((1i128 << bits) - 1);
    if masked >= 1i128 << (bits - 1) {
        masked - (1i128 << bits)
    } else {
        masked
    }
}

fn constant(cx: &Context, value: ValueId) -> Option<i128> {
    matchers::int_constant(cx, value).map(|c| c.to_i128().unwrap_or(i128::MAX))
}

fn value_block(cx: &Context, value: ValueId) -> Option<BlockId> {
    cx.value_block(value)
}

fn bits_of(ty: &LlvmType) -> Option<u32> {
    match ty {
        LlvmType::Integer(bits) => Some(*bits),
        _ => None,
    }
}

/// Keep SUB when CSE can share its flags with a local input comparison.
pub fn sub_has_comparison(cx: &Context, sub: OperationId) -> bool {
    let inputs = matchers::data_inputs(cx, sub);
    let (lhs, rhs) = (inputs[0], inputs[1]);
    for &use_ in cx.value(lhs).uses() {
        let Some(comparison) = user_of(cx, use_) else {
            continue;
        };
        if opcode(cx, comparison) != Some(GenericOp::Icmp)
            || cx.operation(comparison).block != cx.operation(sub).block
        {
            continue;
        }
        // A comparison nothing reads is no use.
        let result = matchers::result_value(cx, comparison);
        if cx.value(result).uses().is_empty() {
            continue;
        }
        let compared = matchers::data_inputs(cx, comparison);
        let (compare_lhs, compare_rhs) = (compared[0], compared[1]);
        if compare_lhs != lhs {
            continue;
        }
        if compare_rhs == rhs {
            return true;
        }
        if let (Some(a), Some(b)) = (constant(cx, rhs), constant(cx, compare_rhs)) {
            let bits = bits_of(&matchers::value_type(cx, rhs)).unwrap_or(64);
            if signed(a, bits) == signed(b, bits) {
                return true;
            }
        }
    }
    false
}

fn single_local_use(cx: &Context, value: ValueId) -> bool {
    let uses = cx.value(value).uses();
    if uses.len() != 1 {
        return false;
    }
    match user_of(cx, uses[0]) {
        Some(user) => cx.operation(user).block == value_block(cx, value),
        None => false,
    }
}

/// Whether every use of the pointer is in its block and either addresses memory or adds a
/// constant to it (a binary search's probe and the pointer past it): each use takes the whole sum
/// as its address.
fn addressed_or_offset_locally(cx: &Context, value: ValueId) -> bool {
    let block = value_block(cx, value);
    let uses = cx.value(value).uses();
    for &use_ in uses {
        let Some(user) = user_of(cx, use_) else {
            return false;
        };
        if cx.operation(user).block != block {
            return false;
        }
        let number = number_of(cx, user, use_);
        if addresses_memory(cx, user, number) {
            continue;
        }
        let offset_by_constant = opcode(cx, user) == Some(GenericOp::PtrAdd)
            && number == 0
            && constant(
                cx,
                matchers::operand_value(cx, cx.operation(user).operands()[1]),
            )
            .is_some();
        if !offset_by_constant {
            return false;
        }
    }
    !uses.is_empty()
}

/// Whether `operation` scales an index by 2, 4 or 8 (a `shl` or a `mul`) and every use is the
/// offset of a pointer in its block that only addresses memory.
fn scales_addresses(cx: &Context, operation: OperationId) -> bool {
    let op = opcode(cx, operation);
    if !matches!(op, Some(GenericOp::Shl | GenericOp::Mul)) {
        return false;
    }
    let inputs = matchers::data_inputs(cx, operation);
    let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
    if op == Some(GenericOp::Mul) && constant(cx, lhs).is_some() {
        std::mem::swap(&mut lhs, &mut rhs);
    }
    let Some(amount) = constant(cx, rhs) else {
        return false;
    };
    if constant(cx, lhs).is_some() {
        return false;
    }
    let allowed: &[i128] = if op == Some(GenericOp::Shl) {
        &[1, 2, 3]
    } else {
        &[2, 4, 8]
    };
    if !allowed.contains(&amount) {
        return false;
    }
    let value = matchers::result_value(cx, operation);
    let block = value_block(cx, value);
    let uses = cx.value(value).uses();
    for &use_ in uses {
        let Some(user) = user_of(cx, use_) else {
            return false;
        };
        if opcode(cx, user) != Some(GenericOp::PtrAdd)
            || number_of(cx, user, use_) != 1
            || cx.operation(user).block != block
            || !only_addressed(cx, matchers::result_value(cx, user))
        {
            return false;
        }
    }
    !uses.is_empty()
}

type Terms = Vec<(ValueId, u32)>;

/// `value * factor` as address terms: a power of two is a scale, and one more than that is the
/// same register as base and scaled index.
fn expand_multiple(value: ValueId, factor: i128, scale: u32) -> Option<(Terms, i128)> {
    if factor <= 0 {
        return None;
    }
    if factor & (factor - 1) == 0 {
        return Some((vec![(value, scale + factor.trailing_zeros())], 0));
    }
    let rest = factor - 1;
    if rest & (rest - 1) == 0 {
        return Some((
            vec![(value, scale), (value, scale + rest.trailing_zeros())],
            0,
        ));
    }
    None
}

/// Whether `value` is a narrower integer that legalization computes in a `bits`-wide carrier: an
/// `i8` sum is a 32-bit sum whose low 8 bits are the value, so a LEA64_32r may compute it, and the
/// terms it is made of expand as 32-bit ones. Their low bits depend on the low bits of the terms
/// alone (Python `_promoted_integer`).
fn promoted_integer(cx: &Context, value: ValueId, bits: u32) -> bool {
    bits == 32
        && matches!(cx.value(value).ty, crate::mir::Type::Scalar { bits: carrier, source: Some(_), .. } if carrier == bits)
        && matches!(matchers::value_type(cx, value), LlvmType::Integer(width) if width < bits)
}

/// An `or disjoint` adds: its operands have no set bit in common.
fn disjoint_or(cx: &Context, operation: OperationId) -> bool {
    if opcode(cx, operation) != Some(GenericOp::Or) {
        return false;
    }
    let bit = Flags::keyword_bit("disjoint").expect("the disjoint flag");
    matches!(matchers::generic(cx, operation), GenericProps::BinOp(binop) if binop.flags.contains(bit))
}

impl AddressEnv<'_> {
    /// Replacement terms and a displacement for `value`, or None to keep it intact.
    fn expand(
        &self,
        value: ValueId,
        scale: u32,
        bits: u32,
        force: bool,
        block: Option<BlockId>,
    ) -> Result<Option<(Terms, i128)>> {
        let cx = self.cx;
        let value_type = matchers::value_type(cx, value);
        let fits = match &value_type {
            LlvmType::Integer(width) => *width == bits || promoted_integer(cx, value, bits),
            LlvmType::Pointer { .. } => bits == 64,
            _ => false,
        };
        if !fits {
            return Ok(None);
        }
        let Some(operation) = matchers::defining_op(cx, value) else {
            return Ok(None);
        };
        let open = self.open_shared.is_some_and(|open| open.contains(&value));
        if !force && self.protected.contains(&value) && !open {
            return Ok(None);
        }
        let op = opcode(cx, operation);
        if matches!(op, Some(GenericOp::Inttoptr | GenericOp::Ptrtoint)) {
            let source = matchers::input_value(cx, value, 0);
            // Only transparent, equal-width casts can disappear.
            let transparent = bits == 64
                && matches!(
                    matchers::value_type(cx, source),
                    LlvmType::Pointer { .. } | LlvmType::Integer(64)
                );
            return Ok(transparent.then(|| (vec![(source, scale)], 0)));
        }
        if op == Some(GenericOp::PtrAdd) {
            let inputs = matchers::data_inputs(cx, operation);
            let (base, offset) = (inputs[0], inputs[1]);
            if !(force
                || single_local_use(cx, value)
                || open
                || constant(cx, offset).is_some()
                || only_addressed(cx, value)
                || addressed_or_offset_locally(cx, value))
            {
                return Ok(None);
            }
            let LlvmType::Pointer { address_space } = value_type else {
                return Err("a pointer sum has a pointer type".into());
            };
            let index_bits = self
                .layout
                .index_size_bits(address_space)
                .map_err(|e| e.to_string())?;
            let offset_is_64 = matches!(matchers::value_type(cx, offset), LlvmType::Integer(64));
            if (address_space != 0 && segment_of(address_space).is_none())
                || index_bits != 64
                || !offset_is_64
            {
                return Err(
                    "X86 PtrAdd requires address space zero or a segment's, and 64-bit indices"
                        .into(),
                );
            }
            return Ok(Some((vec![(base, scale), (offset, scale)], 0)));
        }
        if matches!(op, Some(GenericOp::Add | GenericOp::Sub)) || disjoint_or(cx, operation) {
            let inputs = matchers::data_inputs(cx, operation);
            let (lhs, rhs) = (inputs[0], inputs[1]);
            // A constant displacement does not consume another address register.
            let constant_rhs = constant(cx, rhs).is_some();
            let constant_lhs = constant(cx, lhs).is_some();
            let local_constant = cx.operation(operation).block == block
                && (constant_rhs || (op != Some(GenericOp::Sub) && constant_lhs));
            if !(force || single_local_use(cx, value) || local_constant) {
                return Ok(None);
            }
            // Keep an arithmetic operation which can consume a load directly.
            if matchers::matches(cx, rhs, &[GenericOp::Load]) && cx.value(rhs).uses().len() == 1 {
                return Ok(None);
            }
            if op != Some(GenericOp::Sub) {
                return Ok(Some((vec![(lhs, scale), (rhs, scale)], 0)));
            }
            if let Some(amount) = constant(cx, rhs)
                && !sub_has_comparison(cx, operation)
            {
                return Ok(Some((
                    vec![(lhs, scale)],
                    -signed(amount, bits) * (1i128 << scale),
                )));
            }
            return Ok(None);
        }
        if !(force || single_local_use(cx, value) || scales_addresses(cx, operation)) {
            return Ok(None);
        }
        if op == Some(GenericOp::Shl) {
            let inputs = matchers::data_inputs(cx, operation);
            let (lhs, rhs) = (inputs[0], inputs[1]);
            if let Some(amount) = constant(cx, rhs)
                && 0 <= amount
                && amount < i128::from(bits)
            {
                return Ok(Some((vec![(lhs, scale + amount as u32)], 0)));
            }
        } else if op == Some(GenericOp::Mul) {
            let inputs = matchers::data_inputs(cx, operation);
            let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
            if constant(cx, lhs).is_some() {
                std::mem::swap(&mut lhs, &mut rhs);
            }
            if let Some(factor) = constant(cx, rhs)
                && constant(cx, lhs).is_none()
            {
                return Ok(expand_multiple(lhs, factor, scale));
            }
        }
        Ok(None)
    }

    /// Collect constants when their sum fits; otherwise leave them as registers.
    fn normalize_terms(&self, terms: &Terms, offset: i128, bits: u32) -> (Terms, i128) {
        let mut registers = Vec::new();
        let mut total = offset;
        for &(value, scale) in terms {
            match constant(self.cx, value) {
                Some(c) => total += c * (1i128 << scale),
                None => registers.push((value, scale)),
            }
        }
        let total = signed(total, bits);
        if (-(1i128 << 31)..1i128 << 31).contains(&total) {
            (registers, total)
        } else {
            (terms.clone(), offset)
        }
    }

    /// A thread-local variable's offset that is a link-time constant: from the thread pointer
    /// (local exec) or in its module's block (local dynamic).
    fn tls_displacement(&self, value: ValueId) -> Option<(ByteString, Relocation)> {
        let operation = matchers::defining_op(self.cx, value)?;
        if self.cx.opcode(operation) != X86Op::TlsOffset.id() {
            return None;
        }
        let source = matchers::source(self.cx, value)?;
        let relocation = match source.attributes.get("model") {
            Some(DataValue::Enum(name)) if name == "g.tls.local_exec" => Relocation::TpOff,
            Some(DataValue::Enum(name)) if name == "g.tls.local_dynamic" => Relocation::DtpOff,
            _ => return None,
        };
        let Some(DataValue::String(symbol)) = source.attributes.get("symbol") else {
            return None;
        };
        Some((symbol.clone(), relocation))
    }

    fn thread_pointer_segment(&self, value: ValueId) -> bool {
        let Some(operation) = matchers::defining_op(self.cx, value) else {
            return false;
        };
        if self.cx.opcode(operation) != X86Op::ThreadPointer.id() {
            return false;
        }
        matches!(
            matchers::source(self.cx, value).and_then(|s| s.attributes.get("segment")),
            Some(DataValue::Bool(true))
        )
    }

    fn dso_local_global(&self, base: ValueId) -> Option<ByteString> {
        let name = matchers::global_symbol(self.cx, base)?;
        if defined_in_pool(self.pool, name) {
            return Some(name.clone());
        }
        let local = match self
            .data
            .and_then(|data| data.named_global(name.as_bytes()).map(|g| (data, g)))
        {
            Some((data, global)) => data.global_value_is_dso_local(global).ok()?,
            None => matchers::global_declares_dso_local(self.cx, base),
        };
        local.then(|| name.clone())
    }

    fn encode_terms(
        &self,
        terms: &Terms,
        offset: i128,
        segment_allowed: bool,
        space_segment: Option<Segment>,
    ) -> Option<AddressMatch> {
        if !(-(1i128 << 31)..1i128 << 31).contains(&offset) {
            return None;
        }
        // Thread-local terms that take no register: one offset as the symbolic displacement, and
        // the thread pointer as the %fs segment where the address is that of an access.
        let mut tls: Option<(ByteString, Relocation)> = None;

        let mut segment = space_segment;
        let mut registers: Terms = Vec::new();
        for &(value, term_scale) in terms {
            if term_scale == 0 && tls.is_none() {
                tls = self.tls_displacement(value);
                if tls.is_some() {
                    continue;
                }
            }
            if term_scale == 0
                && segment.is_none()
                && segment_allowed
                && self.thread_pointer_segment(value)
            {
                segment = Some(Segment::Fs);
                continue;
            }
            registers.push((value, term_scale));
        }
        if registers.len() > 2 || registers.iter().any(|&(_, scale)| scale > 3) {
            return None;
        }
        let (mut base, mut index, mut scale) = (None, None, 0u32);
        for &(value, term_scale) in &registers {
            if term_scale == 0 && base.is_none() {
                base = Some(value);
            } else if index.is_none() {
                index = Some(value);
                scale = term_scale;
            } else {
                return None;
            }
        }
        if base.is_none() && index.is_some() && scale == 1 {
            // x*2 as x+x: an index without a base needs a four byte displacement.
            base = index;
            scale = 0;
        }
        let offset64 = offset as i64;
        let mut address = (offset != 0).then(|| ConstantAddress::offset(offset64));
        if let Some((symbol, relocation)) = tls {
            address = Some(ConstantAddress {
                offset: offset64,
                relocation,
                target: crate::x86::operands::AddressTarget::Symbol(symbol),
            });
        } else if (segment.is_none() || segment == space_segment)
            && let Some(base_value) = base
            && index.is_none()
            && let Some(symbol) = self.dso_local_global(base_value)
        {
            // RIP-relative addressing cannot have an index. With an index (or a preemptable
            // symbol), leave the symbol to be materialized separately.
            address = Some(ConstantAddress {
                offset: offset64,
                relocation: Relocation::RipRel,
                target: crate::x86::operands::AddressTarget::Symbol(symbol),
            });
            base = None;
        }
        Some(AddressMatch {
            address,
            base,
            index,
            scale: scale as u8,
            segment,
        })
    }

    /// Cover a local expression with an address, retaining shared intermediates. Memory consumers
    /// use the defaults: shared address calculations stay SSA values. Selecting a LEA itself
    /// passes `fold_root` so its root is opened even when the result has several uses. With
    /// `bits` 32 arithmetic and displacements wrap modulo 2**32. A LEA, which ignores segments,
    /// passes `segment` false.
    pub fn match_address(
        &self,
        value: ValueId,
        bits: u32,
        fold_root: bool,
        segment: bool,
    ) -> Result<AddressMatch> {
        let cx = self.cx;
        let block = value_block(cx, value);
        let space_segment = match matchers::value_type(cx, value) {
            LlvmType::Pointer { address_space } if segment => segment_of(address_space),
            _ => None,
        };
        let (mut terms, mut offset) = self.normalize_terms(&vec![(value, 0)], 0, bits);
        let mut result = self
            .encode_terms(&terms, offset, segment, space_segment)
            .ok_or("no address for the value")?;
        'rounds: for _ in 0..32 {
            for index in 0..terms.len() {
                let (term, scale) = terms[index];
                let Some((replacements, displacement)) =
                    self.expand(term, scale, bits, fold_root && term == value, block)?
                else {
                    continue;
                };
                let mut candidate_terms: Terms = terms[..index].to_vec();
                candidate_terms.extend(replacements);
                candidate_terms.extend_from_slice(&terms[index + 1..]);
                let (candidate_terms, candidate_offset) = self.normalize_terms(
                    &candidate_terms,
                    signed(offset + displacement, bits),
                    bits,
                );
                let Some(candidate) =
                    self.encode_terms(&candidate_terms, candidate_offset, segment, space_segment)
                else {
                    continue;
                };
                terms = candidate_terms;
                offset = candidate_offset;
                result = candidate;
                continue 'rounds;
            }
            break;
        }
        Ok(result)
    }
}

/// The segment a pointer in this address space has: 256 is %gs, 257 %fs, 258 %ss.
pub fn segment_of(address_space: u32) -> Option<Segment> {
    match address_space {
        256 => Some(Segment::Gs),
        257 => Some(Segment::Fs),
        258 => Some(Segment::Ss),
        _ => None,
    }
}

/// Whether the function's constant pool defines the symbol (`@name = private ...`).
pub fn defined_in_pool(pool: Option<&str>, name: impl AsRef<[u8]>) -> bool {
    let name = name.as_ref();
    pool.is_some_and(|pool| {
        pool.lines().any(|line| {
            line.trim_start().strip_prefix('@').is_some_and(|rest| {
                let rest = rest.strip_prefix('"').map_or(rest, |quoted| quoted);
                rest.as_bytes().strip_prefix(name).is_some_and(|after| {
                    let quotes = after.iter().take_while(|&&c| c == b'"').count();
                    after[quotes..].trim_ascii_start().starts_with(b"=")
                })
            })
        })
    })
}

/// The intrinsics whose first argument is an address their instruction takes as its memory
/// operand: the prefetch, and the cache-line and MXCSR operations of x86
/// (`x86/select/cache_state.rs`).
const ADDRESSING_INTRINSICS: [&str; 8] = [
    "llvm.prefetch.p0",
    "llvm.x86.sse2.clflush",
    "llvm.x86.clflushopt",
    "llvm.x86.clwb",
    "llvm.x86.cldemote",
    "llvm.x86.prefetchrs",
    "llvm.x86.sse.ldmxcsr",
    "llvm.x86.sse.stmxcsr",
];
