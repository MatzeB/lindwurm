//! LLVM's static branch probabilities for an LLVM IR function (Python's
//! `llvm_analysis/branch_probability.py`).
//!
//! `llvm_branch_probabilities` runs `graph::branch_probability` over the function's blocks
//! with what LLVM's BranchProbabilityInfo reads from the IR: `!prof` branch weights,
//! `unreachable`, calls of `noreturn` and `cold` functions, exception pads, and the
//! comparison that decides a conditional branch.
use crate::bytes::ByteStrExt;
use crate::graph::branch_probability::{
    BranchFacts, FPH_NONTAKEN_WEIGHT, FPH_ORD_WEIGHT, FPH_TAKEN_WEIGHT, FPH_UNO_WEIGHT,
    PH_NONTAKEN_WEIGHT, PH_TAKEN_WEIGHT, UINT32_MAX, WEIGHT_COLD, WEIGHT_NORETURN,
    WEIGHT_UNREACHABLE, WEIGHT_UNWIND, ZH_NONTAKEN_WEIGHT, ZH_TAKEN_WEIGHT,
    compute_successor_probabilities, probabilities_from_weights, taken_probabilities,
};
use crate::llvm_ir::{
    Attribute, AttributeKind, BlockId, FunctionId, InstructionId, IntegerConstantFold, IrError,
    MetadataId, MetadataNodeData, MetadataValue, Module, Opcode, Type, ValueId, ValueKind,
};
use num_traits::ToPrimitive;

fn swap(p: [u64; 2]) -> [u64; 2] {
    [p[1], p[0]]
}

/// Library functions returning zero for equal operands, and something else otherwise
/// (`calcZeroHeuristics`).
fn is_comparison_library_function(name: &str) -> bool {
    matches!(
        name,
        "strcmp" | "strcasecmp" | "strncmp" | "strncasecmp" | "memcmp" | "bcmp"
    )
}

/// The attributes of a function, inline and from groups; for an intrinsic declared without any
/// but string attributes, those LLVM gives it by its name (Python's table).
pub fn function_attributes(
    module: &Module,
    function: FunctionId,
) -> Result<Vec<FunctionAttribute>, IrError> {
    let declared: Vec<&Attribute> = module.function_attributes(function)?;
    let name = module.name(module.function(function)?.value)?;
    if let Some(name) = name
        && declared
            .iter()
            .all(|a| matches!(a, Attribute::String { .. }))
        && let Some(table) = name.to_str().and_then(super::python_intrinsics::lookup)
    {
        return Ok(table
            .iter()
            .map(|&(name, argument)| FunctionAttribute::Named(name, argument))
            .collect());
    }
    Ok(declared
        .into_iter()
        .cloned()
        .map(FunctionAttribute::Declared)
        .collect())
}

/// An attribute of a function: as declared, or from the table of intrinsics.
pub enum FunctionAttribute {
    Declared(Attribute),
    Named(&'static str, Option<&'static str>),
}
impl FunctionAttribute {
    /// Whether this is the flag attribute `name`.
    pub fn is_flag(&self, name: &str) -> bool {
        match self {
            Self::Declared(Attribute::Flag(kind)) => kind.to_string() == name,
            Self::Named(n, None) => *n == name,
            _ => false,
        }
    }
}

/// `CallBase::hasFnAttr()`: on the call or on the function it calls.
pub fn call_has_function_attribute(
    module: &Module,
    call: InstructionId,
    kind: AttributeKind,
) -> Result<bool, IrError> {
    let has = |attributes: &[Attribute]| {
        attributes
            .iter()
            .any(|a| matches!(a, Attribute::Flag(k) if *k == kind))
    };
    let own: Vec<Attribute> = module.call_attributes(call)?.into_iter().cloned().collect();
    if has(&own) {
        return Ok(true);
    }
    // The function's attributes count whatever the call's type, as LLVM reads them through
    // `dyn_cast<Function>(getCalledOperand())`.
    let operands = module
        .instruction(call)?
        .call_operands()
        .ok_or(IrError::InvalidCall)?;
    let callee = module
        .operand(operands.callee)?
        .value
        .ok_or(IrError::BrokenLink)?;
    match module.value(callee)?.kind {
        crate::llvm_ir::ValueKind::Function(function) => Ok(function_attributes(module, function)?
            .iter()
            .any(|a| a.is_flag(&kind.to_string()))),
        _ => Ok(false),
    }
}

/// The `!irr_loop !{!"loop_header_weight", i64 N}` among a terminator's metadata attachments:
/// how often a profile saw control enter the block as a header of an irreducible loop, as LLVM's
/// `BasicBlock::getIrrLoopHeaderWeight()` reads it.
pub fn irr_loop_header_weight(module: &Module, instruction: InstructionId) -> Option<u64> {
    for attachment in module.instruction(instruction).ok()?.metadata() {
        if attachment.kind.as_bytes() != b"irr_loop" {
            continue;
        }
        let Some(crate::llvm_ir::MetadataNodeData::Tuple { operands }) =
            module.metadata_node(attachment.node).ok()?.data.as_ref()
        else {
            continue;
        };
        let [
            crate::llvm_ir::MetadataValue::String(name),
            crate::llvm_ir::MetadataValue::TypedValue { operand, .. },
        ] = operands.as_slice()
        else {
            continue;
        };
        if **name != *b"loop_header_weight" {
            continue;
        }
        let Some(value) = module.operand(*operand).ok()?.value else {
            continue;
        };
        if let Ok(IntegerConstantFold::Value(v)) = module.fold_integer_constant(value) {
            let masked = v.to_bigint() & num_bigint::BigInt::from(u64::MAX);
            return masked.to_u64();
        }
    }
    None
}

/// The `!prof !{!"function_entry_count", i64 N}` among a function's metadata attachments, as
/// `Function::getEntryCount()` reads it: none without one, and for the count -1 by which sample
/// profiles say they saw nothing. A synthetic count is no profile.
pub fn function_entry_count(module: &Module, function: crate::llvm_ir::FunctionId) -> Option<u64> {
    for attachment in module.function(function).ok()?.metadata() {
        if attachment.kind.as_bytes() != b"prof" {
            continue;
        }
        let Some(crate::llvm_ir::MetadataNodeData::Tuple { operands }) =
            module.metadata_node(attachment.node).ok()?.data.as_ref()
        else {
            continue;
        };
        let [crate::llvm_ir::MetadataValue::String(name), count, ..] = operands.as_slice() else {
            continue;
        };
        if **name != *b"function_entry_count" {
            continue;
        }
        let crate::llvm_ir::MetadataValue::TypedValue { operand, .. } = count else {
            return None;
        };
        let value = module.operand(*operand).ok()?.value?;
        let Ok(IntegerConstantFold::Value(v)) = module.fold_integer_constant(value) else {
            return None;
        };
        let masked = (v.to_bigint() & num_bigint::BigInt::from(u64::MAX)).to_u64()?;
        return (masked != u64::MAX).then_some(masked);
    }
    None
}

/// `ProfileSummaryCutoffHot`: a count is hot when the counts at least as large make up 99% of all
/// counted executions.
pub const HOT_CUTOFF: i64 = 990000;
/// `ProfileSummaryCutoffCold`.
pub const COLD_CUTOFF: i64 = 999999;

/// The integer of a typed metadata operand, as Python's `ConstantInt.value`.
pub fn metadata_int(module: &Module, value: &MetadataValue) -> Option<num_bigint::BigInt> {
    let MetadataValue::TypedValue { operand, .. } = value else {
        return None;
    };
    let value = module.operand(*operand).ok()?.value?;
    match module.fold_integer_constant(value).ok()? {
        IntegerConstantFold::Value(v) => Some(v.to_bigint()),
        _ => None,
    }
}

/// The operands of the tuple node `value` refers to, if it is one.
pub fn tuple_operands<'a>(
    module: &'a Module,
    value: &MetadataValue,
) -> Option<&'a [MetadataValue]> {
    let MetadataValue::Node(id) = value else {
        return None;
    };
    tuple_of(module, *id)
}

pub fn tuple_of(module: &Module, id: MetadataId) -> Option<&[MetadataValue]> {
    match module.metadata_node(id).ok()?.data.as_ref()? {
        MetadataNodeData::Tuple { operands } => Some(operands),
        _ => None,
    }
}

/// The smallest count that the module's instrumentation profile calls hot (Python
/// `profile_hot_count` of `_module_hot_count`): the minimum count of the first `DetailedSummary`
/// entry whose cutoff reaches `HOT_CUTOFF`, as LLVM's `ProfileSummaryInfo::isHotCount()` decides
/// it. None without a summary.
pub fn module_hot_count(module: &Module) -> Option<u64> {
    let summary = profile_summary(module, b"ProfileSummary")?;
    profile_count_at_cutoff(module, summary, HOT_CUTOFF)
}

/// The summary flag `key_name` among the operands of `!llvm.module.flags`: the operands of the
/// first flag with that key, none if its summary is no tuple.
pub fn profile_summary<'a>(module: &'a Module, key_name: &[u8]) -> Option<&'a [MetadataValue]> {
    let flags = module
        .named_metadata_entries()
        .find(|(_, named)| named.name == "llvm.module.flags".into())?
        .1;
    for &flag in &flags.operands {
        let Some(operands) = tuple_of(module, flag) else {
            continue;
        };
        if operands.len() != 3 {
            continue;
        }
        if matches!(&operands[1], MetadataValue::String(key) if **key == *key_name) {
            return tuple_operands(module, &operands[2]);
        }
    }
    None
}

/// The lowest count of the first detailed entry of `summary` reaching `percentile`.
pub fn profile_count_at_cutoff(
    module: &Module,
    summary: &[MetadataValue],
    percentile: i64,
) -> Option<u64> {
    for field in summary {
        let Some(field) = tuple_operands(module, field) else {
            continue;
        };
        if field.len() != 2
            || !matches!(&field[0], MetadataValue::String(name) if **name == *b"DetailedSummary")
        {
            continue;
        }
        let entries = tuple_operands(module, &field[1])?;
        for entry in entries {
            let Some(entry) = tuple_operands(module, entry) else {
                continue;
            };
            if entry.len() != 3 {
                continue;
            }
            if let (Some(cutoff), Some(count)) = (
                metadata_int(module, &entry[0]),
                metadata_int(module, &entry[1]),
            ) && cutoff >= num_bigint::BigInt::from(percentile)
            {
                return (count & num_bigint::BigInt::from(u64::MAX)).to_u64();
            }
        }
    }
    None
}

/// The sum of all counts, the `TotalCount` of `summary`.
pub fn profile_total_count(module: &Module, summary: &[MetadataValue]) -> Option<u64> {
    let value = summary.iter().find_map(|field| {
        let [MetadataValue::String(name), value] = tuple_operands(module, field)? else {
            return None;
        };
        (**name == *b"TotalCount").then_some(value)
    })?;
    (metadata_int(module, value)? & num_bigint::BigInt::from(u64::MAX)).to_u64()
}

/// The weights of `!prof !{!"branch_weights", ...}` as 32-bit values.
pub fn branch_weights(module: &Module, instruction: InstructionId) -> Option<Vec<u64>> {
    let weights = module.instruction_branch_weights(instruction).ok()??;
    weights
        .into_iter()
        .map(|value| match module.fold_integer_constant(value).ok()? {
            IntegerConstantFold::Value(v) => {
                let big = v.to_bigint();
                let masked = big & num_bigint::BigInt::from(UINT32_MAX);
                masked.to_u64()
            }
            _ => None,
        })
        .collect()
}

struct Facts<'a> {
    module: &'a Module,
}

impl Facts<'_> {
    fn terminator(&self, block: BlockId) -> Option<InstructionId> {
        self.module
            .block(block)
            .ok()?
            .instructions()
            .last()
            .copied()
    }

    fn instruction_of(&self, value: ValueId) -> Option<InstructionId> {
        match self.module.value(value).ok()?.kind {
            ValueKind::Instruction(id) => Some(id),
            _ => None,
        }
    }

    fn operand(&self, instruction: InstructionId, index: usize) -> Option<ValueId> {
        let data = self.module.instruction(instruction).ok()?;
        self.module
            .operand(*data.operands().get(index)?)
            .ok()?
            .value
    }

    /// The number of an integer constant, signed; that of an `i1 true` is 1, as Python's
    /// `ConstantInt` has it, where LLVM's `isMinusOne()` holds as well (TODO_PYTHON.md).
    fn integer(&self, value: ValueId) -> Option<i128> {
        match self.module.fold_integer_constant(value).ok()? {
            IntegerConstantFold::Value(v) => {
                let number = v.to_bigint().to_i128()?;
                let boolean = self.integer_bits(value) == Some(1);
                Some(if boolean { number & 1 } else { number })
            }
            _ => None,
        }
    }

    fn opcode(&self, instruction: InstructionId) -> Option<Opcode> {
        Some(self.module.instruction(instruction).ok()?.opcode)
    }

    fn strip_bitcast(&self, value: ValueId) -> ValueId {
        match self.instruction_of(value) {
            Some(i) if self.opcode(i) == Some(Opcode::BitCast) => {
                self.operand(i, 0).unwrap_or(value)
            }
            _ => value,
        }
    }

    fn integer_bits(&self, value: ValueId) -> Option<u32> {
        match *self.module.value_type(value).ok()? {
            Type::Integer(bits) => Some(bits),
            _ => None,
        }
    }

    fn comparison_library_call(&self, value: ValueId) -> bool {
        let Some(call) = self.instruction_of(value) else {
            return false;
        };
        if self.opcode(call) != Some(Opcode::Call) {
            return false;
        }
        let Ok(Some(function)) = self.module.called_function(call) else {
            return false;
        };
        // LLVM ignores whether `getLibFunc()` accepts the prototype, so the callee's name
        // alone counts, where the call's type is the callee's (`getCalledFunction()`).
        let Ok(data) = self.module.function(function) else {
            return false;
        };
        self.module
            .name(data.value)
            .ok()
            .flatten()
            .and_then(<[u8]>::to_str)
            .is_some_and(is_comparison_library_function)
    }

    fn pointer_heuristic(&self, compare: InstructionId) -> Option<[u64; 2]> {
        let left = self.operand(compare, 0)?;
        if !matches!(*self.module.value_type(left).ok()?, Type::Pointer { .. }) {
            return None;
        }
        let likely = taken_probabilities(PH_TAKEN_WEIGHT, PH_NONTAKEN_WEIGHT);
        match self
            .module
            .instruction(compare)
            .ok()?
            .icmp_predicate()?
            .as_str()
        {
            "ne" => Some(likely),
            "eq" => Some(swap(likely)),
            _ => None,
        }
    }

    fn zero_heuristic(&self, compare: InstructionId) -> Option<[u64; 2]> {
        let left = self.operand(compare, 0)?;
        let right = self.strip_bitcast(self.operand(compare, 1)?);
        let right_value = self.integer(right)?;
        if let Some(and) = self.instruction_of(left)
            && self.opcode(and) == Some(Opcode::And)
        {
            let mask = self.strip_bitcast(self.operand(and, 1)?);
            if let Some(mask) = self.integer(mask) {
                let bits = self.integer_bits(left).unwrap_or(64);
                let value = if bits >= 127 {
                    mask
                } else {
                    mask & ((1i128 << bits) - 1)
                };
                if value != 0 && value & (value - 1) == 0 {
                    return None; // A single bit says nothing about its value.
                }
            }
        }
        let predicate = self
            .module
            .instruction(compare)
            .ok()?
            .icmp_predicate()?
            .as_str();
        let likely = if self.comparison_library_call(left) {
            match predicate {
                "eq" => Some(false),
                "ne" => Some(true),
                _ => None,
            }
        } else if right_value == 0 {
            match predicate {
                "eq" | "slt" => Some(false),
                "ne" | "sgt" => Some(true),
                _ => None,
            }
        } else if right_value == 1 {
            (predicate == "slt").then_some(false)
        } else if right_value == -1 {
            // InstCombine canonicalizes x >= 0 into x > -1.
            match predicate {
                "eq" => Some(false),
                "ne" | "sgt" => Some(true),
                _ => None,
            }
        } else {
            None
        }?;
        let zero = taken_probabilities(ZH_TAKEN_WEIGHT, ZH_NONTAKEN_WEIGHT);
        Some(if likely { zero } else { swap(zero) })
    }

    /// `calcFloatingPointHeuristics()`: floats are rarely equal, and NaN is rare. LLVM
    /// means an equality to be unlikely, but tests it with `isTrueWhenEqual()`, which holds
    /// only for the unordered predicates; we do as LLVM does.
    fn float_heuristic(&self, compare: InstructionId) -> Option<[u64; 2]> {
        let likely = taken_probabilities(FPH_TAKEN_WEIGHT, FPH_NONTAKEN_WEIGHT);
        let ordered = taken_probabilities(FPH_ORD_WEIGHT, FPH_UNO_WEIGHT);
        match self
            .module
            .instruction(compare)
            .ok()?
            .fcmp_predicate()?
            .as_str()
        {
            "oeq" | "one" | "une" => Some(likely),
            "ueq" => Some(swap(likely)),
            "ord" => Some(ordered),
            "uno" => Some(swap(ordered)),
            _ => None,
        }
    }

    /// The pointer, zero and floating point heuristics for a branch on `condition`: true
    /// first.
    fn condition(&self, condition: ValueId) -> Option<Vec<u64>> {
        let compare = self.instruction_of(condition)?;
        match self.opcode(compare)? {
            Opcode::ICmp => self
                .pointer_heuristic(compare)
                .or_else(|| self.zero_heuristic(compare)),
            Opcode::FCmp => self.float_heuristic(compare),
            _ => None,
        }
        .map(|p| p.to_vec())
    }

    fn fold_binary(&self, operation: Opcode, left: i128, right: i128, bits: u32) -> Option<i128> {
        let mask: i128 = if bits >= 127 { -1 } else { (1i128 << bits) - 1 };
        if bits > 126 {
            return None;
        }
        let (left, right) = (left & mask, right & mask);
        let signed = |value: i128| {
            if value >> (bits - 1) != 0 {
                value - (1i128 << bits)
            } else {
                value
            }
        };
        let result = match operation {
            Opcode::Add => left.wrapping_add(right),
            Opcode::Sub => left.wrapping_sub(right),
            Opcode::Mul => left.wrapping_mul(right),
            Opcode::And => left & right,
            Opcode::Or => left | right,
            Opcode::Xor => left ^ right,
            Opcode::Shl if right < i128::from(bits) => left << right,
            Opcode::LShr if right < i128::from(bits) => left >> right,
            Opcode::AShr if right < i128::from(bits) => signed(left) >> right,
            Opcode::UDiv if right != 0 => left / right,
            Opcode::URem if right != 0 => left % right,
            _ => return None,
        };
        Some(result & mask)
    }

    fn compare(&self, predicate: &str, left: i128, right: i128, bits: u32) -> Option<bool> {
        let mask: i128 = if bits >= 127 { -1 } else { (1i128 << bits) - 1 };
        let (left, right) = (left & mask, right & mask);
        let sign = 1i128 << (bits - 1);
        let signed = |v: i128| v - (v & sign) * 2;
        Some(match predicate {
            "eq" => left == right,
            "ne" => left != right,
            "ult" => left < right,
            "ule" => left <= right,
            "ugt" => left > right,
            "uge" => left >= right,
            "slt" => signed(left) < signed(right),
            "sle" => signed(left) <= signed(right),
            "sgt" => signed(left) > signed(right),
            "sge" => signed(left) >= signed(right),
            _ => return None,
        })
    }

    /// `computeUnlikelySuccessors()`: in a loop, a branch on a value compared with a constant,
    /// where the value is a phi (through operations with constants) that a successor sets to a
    /// constant, is unlikely to go to that successor when that constant makes the comparison
    /// send control elsewhere: `if (++n >= MAX) n = 0;`.
    fn unlikely(&self, node: BlockId, in_loop: &dyn Fn(BlockId) -> bool) -> Vec<BlockId> {
        self.unlikely_inner(node, in_loop).unwrap_or_default()
    }

    fn unlikely_inner(
        &self,
        node: BlockId,
        in_loop: &dyn Fn(BlockId) -> bool,
    ) -> Option<Vec<BlockId>> {
        let terminator = self.terminator(node)?;
        let data = self.module.instruction(terminator).ok()?;
        if data.opcode != Opcode::Br || data.operands().len() != 3 {
            return None;
        }
        let compare = self.instruction_of(self.operand(terminator, 0)?)?;
        if self.opcode(compare) != Some(Opcode::ICmp) {
            return None;
        }
        let left_value = self.operand(compare, 0)?;
        let left = self.instruction_of(left_value)?;
        let constant = self.integer(self.operand(compare, 1)?)?;
        let bits = self.integer_bits(left_value)?;
        let parent = |i: InstructionId| self.module.instruction(i).ok().map(|d| d.parent);
        let mut chain: Vec<InstructionId> = Vec::new();
        let mut value = left;
        while self.opcode(value) != Some(Opcode::Phi)
            && self
                .opcode(value)
                .is_some_and(|o| o.is_integer_binary_operator())
            && self
                .operand(value, 1)
                .is_some_and(|v| self.integer(v).is_some())
        {
            if !in_loop(parent(value)?) {
                return None;
            }
            chain.push(value);
            value = self.instruction_of(self.operand(value, 0)?)?;
        }
        if self.opcode(value) != Some(Opcode::Phi) || !in_loop(parent(value)?) {
            return None;
        }
        let successors = self.module.successors(node).ok()?;
        let (true_block, false_block) = (successors[0], successors[1]);
        let predicate = self
            .module
            .instruction(compare)
            .ok()?
            .icmp_predicate()?
            .as_str();
        let mut result: Vec<BlockId> = Vec::new();
        let mut seen = vec![value];
        let mut worklist = vec![value];
        while let Some(phi) = worklist.pop() {
            let phi_data = self.module.instruction(phi).ok()?;
            for incoming in phi_data.phi_incomings()? {
                let block = match self
                    .module
                    .value(self.module.operand(incoming.predecessor).ok()?.value?)
                    .ok()?
                    .kind
                {
                    ValueKind::Block(block) => block,
                    _ => continue,
                };
                if !in_loop(block) {
                    continue;
                }
                let incoming_value = self.module.operand(incoming.value).ok()?.value?;
                if let Some(inner) = self.instruction_of(incoming_value)
                    && self.opcode(inner) == Some(Opcode::Phi)
                {
                    if !seen.contains(&inner) {
                        seen.push(inner);
                        worklist.push(inner);
                    }
                    continue;
                }
                let Some(start) = self.integer(incoming_value) else {
                    continue;
                };
                if !successors.contains(&block) {
                    continue;
                }
                let mut folded = Some(start);
                for &operation in chain.iter().rev() {
                    let operand = self.integer(self.operand(operation, 1)?)?;
                    let width =
                        self.integer_bits(self.module.instruction(operation).ok()?.result?)?;
                    folded = folded
                        .and_then(|f| self.fold_binary(self.opcode(operation)?, f, operand, width));
                    if folded.is_none() {
                        break;
                    }
                }
                let Some(folded) = folded else { continue };
                let taken = self.compare(predicate, folded, constant, bits);
                if ((taken == Some(false) && block == true_block)
                    || (taken == Some(true) && block == false_block))
                    && !result.contains(&block)
                {
                    result.push(block);
                }
            }
        }
        Some(result)
    }
}

impl BranchFacts<BlockId> for Facts<'_> {
    /// `getInitialEstimatedBlockWeight()`, in its order: lowest weight first.
    fn block_weight(&self, node: BlockId) -> Option<u64> {
        let module = self.module;
        let instructions = module.block(node).ok()?.instructions();
        let calls_with = |kind: AttributeKind| {
            instructions.iter().any(|&i| {
                module
                    .instruction(i)
                    .is_ok_and(|d| d.opcode == Opcode::Call)
                    && call_has_function_attribute(module, i, kind).unwrap_or(false)
            })
        };
        if self.opcode(*instructions.last()?) == Some(Opcode::Unreachable) {
            return Some(if calls_with(AttributeKind::NoReturn) {
                WEIGHT_NORETURN
            } else {
                WEIGHT_UNREACHABLE
            });
        }
        let first = instructions
            .iter()
            .find(|&&i| self.opcode(i) != Some(Opcode::Phi))
            .and_then(|&i| self.opcode(i));
        if matches!(
            first,
            Some(Opcode::LandingPad | Opcode::CatchPad | Opcode::CleanupPad | Opcode::CatchSwitch)
        ) {
            return Some(WEIGHT_UNWIND);
        }
        calls_with(AttributeKind::Cold).then_some(WEIGHT_COLD)
    }

    fn metadata_weights(&self, node: BlockId) -> Option<Vec<u64>> {
        let terminator = self.terminator(node)?;
        if !matches!(
            self.opcode(terminator)?,
            Opcode::Br | Opcode::Switch | Opcode::IndirectBr | Opcode::Invoke | Opcode::CallBr
        ) {
            return None;
        }
        branch_weights(self.module, terminator)
    }

    fn condition_probabilities(&self, node: BlockId) -> Option<Vec<u64>> {
        let terminator = self.terminator(node)?;
        let data = self.module.instruction(terminator).ok()?;
        if data.opcode != Opcode::Br || data.operands().len() != 3 {
            return None;
        }
        self.condition(self.operand(terminator, 0)?)
    }

    fn unlikely_successors(
        &self,
        node: BlockId,
        in_loop: &dyn Fn(BlockId) -> bool,
    ) -> Vec<BlockId> {
        self.unlikely(node, in_loop)
    }
}

/// Each reachable block with several successors, and the probability of each of its
/// successor slots out of `DENOMINATOR`.
pub fn llvm_branch_probabilities(
    module: &Module,
    function: FunctionId,
    weighted: Option<&mut crate::hash::HashSet<BlockId>>,
) -> Result<Vec<(BlockId, Vec<u64>)>, IrError> {
    let blocks = module.function(function)?.blocks();
    let mut predecessors: crate::hash::HashMap<BlockId, Vec<BlockId>> =
        blocks.iter().map(|&b| (b, Vec::new())).collect();
    for &block in blocks {
        for successor in module.successors(block)? {
            predecessors.entry(successor).or_default().push(block);
        }
    }
    let facts = Facts { module };
    Ok(compute_successor_probabilities(
        blocks[0],
        |block| predecessors.get(&block).cloned().unwrap_or_default(),
        |block| module.successors(block).unwrap_or_default(),
        &facts,
        weighted,
    ))
}

/// For a branch made of a select, true first: its `!prof` weights, as CodeGenPrepare copies
/// them onto the branch, or what the heuristics say of a branch on its condition.
pub fn select_probabilities(module: &Module, select: InstructionId) -> Option<Vec<u64>> {
    let facts = Facts { module };
    if let Some(weights) = branch_weights(module, select)
        && weights.len() == 2
    {
        return Some(probabilities_from_weights(&weights));
    }
    facts.condition(facts.operand(select, 0)?)
}
