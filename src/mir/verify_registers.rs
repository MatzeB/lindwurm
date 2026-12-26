//! Check physical-register lifetimes using only the final MIR (Python's
//! `mir/verify_registers.py`).
//!
//! No allocator snapshots, original-value maps, or pre-allocation liveness are consulted. The
//! backward dataflow starts at every block, so closed cycles and unreachable components are
//! checked too. Block arguments are local definitions; their incoming values are uses on
//! predecessor edges.
//!
//! An assigned register owns all of its register units. Subregister selectors choose the part
//! accessed by an instruction; they do not split that allocation into independently allocated
//! values. Distinct physical registers with disjoint units can coexist, while aliases with
//! intersecting units cannot.
//!
//! An ordinary result may take the register of an operand that dies there. An early-clobber
//! result is written first. Its register shares no unit with any register operand of the
//! instruction except its tied operand. Address registers of memory operands count as reads.
use super::*;
use crate::ir::FastMap as HashMap;
use crate::ir::{OperationId, ValueId, VerifyError};
use crate::x86::operands::PropValue;
use crate::x86::registers::{Register, RegisterUnits};
use std::cell::OnceCell;
use std::collections::BTreeSet;

/// The base allocation of `value`, without applying a use's subregister selector.
pub fn assigned_register(context: &Context, value: ValueId) -> Option<Register> {
    match &context.value(value).ty {
        Type::Register(fixed) => Some(fixed.register),
        Type::Class(class) => class.assigned,
        _ => None,
    }
}

/// The units the clobber mask of `operation` names.
pub(super) fn clobbered_units(c: &Context, operation: OperationId) -> RegisterUnits {
    match crate::x86::extension_analysis::property(c, operation, "clobbers") {
        Some(PropValue::Clobbers(units)) => *units,
        _ => RegisterUnits::EMPTY,
    }
}

/// Inline assembly may write its explicit clobbers before it reads its operands.
/// A call reads its operands first and returns its results in those registers.
pub(crate) fn non_call_clobbers(c: &Context, operation: OperationId) -> RegisterUnits {
    if !c.has_trait(operation, &crate::ir::Trait::Clobbers)
        || crate::x86::extension_analysis::opcode_of(c, operation).is_some_and(|opcode| {
            opcode
                .info()
                .has_trait(crate::x86::instructions::traits::IS_CALL)
        })
    {
        return RegisterUnits::EMPTY;
    }
    clobbered_units(c, operation)
}

/// Only a fixed constraint can put a register in the explicit clobber mask.
/// A fixed result alone does not exclude an input from its register.
pub(crate) fn clobber_overlaps<'a>(
    c: &Context,
    operation: OperationId,
    name: impl Fn(ValueId) -> &'a str,
) -> Vec<String> {
    let clobbers = non_call_clobbers(c, operation);
    let mut messages = Vec::new();
    if clobbers.is_empty() {
        return messages;
    }
    let constraints = crate::x86::regalloc::support::operand_constraints(c, operation);
    for (index, constraint) in constraints.iter().enumerate() {
        if matches!(constraint, Some(Type::Register(_))) {
            continue;
        }
        let operand = c.operation(operation).operands()[index];
        if let Some(value) = c.operand(operand).value
            && let Some(register) = assigned_register(c, value)
            && clobbers.intersects(&register.units())
        {
            messages.push(format!(
                "Operand {index}, {}, in ${}, which the operation clobbers",
                name(value),
                register.name()
            ));
        }
    }
    for &result in c.operation(operation).results() {
        if matches!(c.value(result).ty, Type::Register(_)) {
            continue;
        }
        if let Some(register) = assigned_register(c, result)
            && clobbers.intersects(&register.units())
        {
            messages.push(format!(
                "Result {} in ${}, which the operation clobbers",
                name(result),
                register.name()
            ));
        }
    }
    messages
}

/// The values of a function that have a register, numbered in the order of their definitions.
pub(super) struct RegisterValues {
    values: Vec<(ValueId, Register)>,
    /// Per value of the context its number here, `NONE` without a register.
    numbers: Vec<u32>,
}

const NONE: u32 = u32::MAX;

impl RegisterValues {
    fn new(c: &Context, blocks: &[BlockId]) -> Self {
        let mut result = RegisterValues {
            values: Vec::new(),
            numbers: vec![NONE; c.value_bound()],
        };
        for &block in blocks {
            let values = c.block(block).arguments().iter().copied().chain(
                c.block(block)
                    .operations()
                    .iter()
                    .flat_map(|&o| c.operation(o).results().iter().copied()),
            );
            for value in values {
                let number = &mut result.numbers[value.index()];
                if *number == NONE
                    && let Some(register) = assigned_register(c, value)
                {
                    *number = result.values.len() as u32;
                    result.values.push((value, register));
                }
            }
        }
        result
    }

    pub(super) fn len(&self) -> usize {
        self.values.len()
    }

    pub(super) fn find(&self, value: ValueId) -> Option<u32> {
        Some(self.numbers[value.index()]).filter(|&number| number != NONE)
    }

    pub(super) fn register(&self, number: u32) -> Register {
        self.values[number as usize].1
    }

    /// The values of an edge's operands that have a register and are not `arbitrary`.
    fn edge_values(&self, c: &Context, block: BlockId, mut each: impl FnMut(u32)) {
        for &edge in c.block(block).outgoing() {
            for &operand in c.edge(edge).operands() {
                if let Some(value) = c.operand(operand).value
                    && let Some(number) = self.find(value)
                    && !super::state::is_arbitrary(c, value)
                {
                    each(number);
                }
            }
        }
    }

    /// The values live at the end of each block, its edges' operands included, in the order of
    /// their numbers: from each value's reads back to its definition, without requiring an exit
    /// path.
    fn live_outs(&self, c: &Context, blocks: &[BlockId]) -> Vec<Vec<u32>> {
        let mut position = vec![NONE; c.block_bound()];
        for (index, block) in blocks.iter().enumerate() {
            position[block.index()] = index as u32;
        }
        // The block that defines each value, and the reads from before the definition: the value
        // is live into those blocks, and at the end of those whose edges pass it on.
        const ENTERED: bool = false;
        const LEFT: bool = true;
        let mut home = vec![NONE; self.len()];
        let mut reads: Vec<(u32, bool, u32)> = Vec::new();
        for (index, &block) in blocks.iter().enumerate() {
            let index = index as u32;
            let define = |home: &mut Vec<u32>, values: &[ValueId]| {
                for number in values.iter().filter_map(|&value| self.find(value)) {
                    home[number as usize] = index;
                }
            };
            define(&mut home, c.block(block).arguments());
            for &operation in c.block(block).operations() {
                for &operand in c.operation(operation).operands() {
                    if let Some(value) = c.operand(operand).value
                        && let Some(number) = self.find(value)
                        && home[number as usize] != index
                    {
                        reads.push((number, ENTERED, index));
                    }
                }
                define(&mut home, c.operation(operation).results());
            }
            self.edge_values(c, block, |number| reads.push((number, LEFT, index)));
        }
        reads.sort_unstable();
        reads.dedup();

        let mut live_out: Vec<Vec<u32>> = vec![Vec::new(); blocks.len()];
        // Per block, the last value found live into it, and at its end.
        let mut entered = vec![NONE; blocks.len()];
        let mut left = vec![NONE; blocks.len()];
        let mut leaving: Vec<u32> = Vec::new();
        let predecessors = |index: u32, leaving: &mut Vec<u32>| {
            for &edge in c.block(blocks[index as usize]).incoming() {
                let source = position[c.edge(edge).source.index()];
                leaving.extend(Some(source).filter(|&source| source != NONE));
            }
        };
        for reads in reads.chunk_by(|a, b| a.0 == b.0) {
            let number = reads[0].0;
            for &(_, at_end, index) in reads {
                if at_end {
                    leaving.push(index);
                } else if entered[index as usize] != number {
                    entered[index as usize] = number;
                    predecessors(index, &mut leaving);
                }
            }
            while let Some(index) = leaving.pop() {
                let at = index as usize;
                if left[at] == number {
                    continue;
                }
                left[at] = number;
                live_out[at].push(number);
                if home[number as usize] != index && entered[at] != number {
                    entered[at] = number;
                    predecessors(index, &mut leaving);
                }
            }
        }
        live_out
    }
}

struct Checker<'a> {
    context: &'a Context,
    function: &'a MIFunction,
    values: &'a RegisterValues,
    /// Made for the first error.
    names: OnceCell<HashMap<ValueId, String>>,
    errors: &'a mut Vec<VerifyError>,
}

impl Checker<'_> {
    fn name(&self, value: ValueId) -> &str {
        self.names
            .get_or_init(|| crate::mir_print::value_names(self.context, self.function))
            .get(&value)
            .map_or("?", String::as_str)
    }

    fn error(&mut self, location: &str, message: String) {
        self.errors.push(VerifyError {
            context: location.to_string(),
            message,
        });
    }

    fn check_overlap(&mut self, location: &str, live: &BTreeSet<u32>, phase: &str) {
        let mut occupied = RegisterUnits::EMPTY;
        let mut seen: Vec<(ValueId, Register)> = Vec::new();
        for &number in live {
            let (value, register) = self.values.values[number as usize];
            if occupied.intersects(&register.units()) {
                for &(other, other_register) in &seen {
                    if register.units().intersects(&other_register.units()) {
                        let message = format!(
                            "Register overlap {phase}: {} (${}) and {} (${})",
                            self.name(other),
                            other_register.name(),
                            self.name(value),
                            register.name()
                        );
                        self.error(location, message);
                    }
                }
            }
            occupied.insert(&register.units());
            seen.push((value, register));
        }
    }

    fn clobber_overlaps(&mut self, block: BlockId, operation: OperationId) {
        for message in clobber_overlaps(self.context, operation, |v| self.name(v)) {
            self.error(
                &format!(
                    "Block ^{}: Operation {}",
                    self.context.block(block).label.to_text(),
                    self.context.operation_name(operation)
                ),
                message,
            );
        }
    }

    fn check_early_clobbers(&mut self, location: &str, operation: OperationId) {
        let c = self.context;
        for &result in c.operation(operation).results() {
            let tied_to = match &c.value(result).ty {
                Type::Register(fixed) if fixed.early_clobber => {
                    crate::x86::regalloc::support::fixed_early_tie(
                        c,
                        operation,
                        c.value(result).number(),
                    )
                }
                Type::Class(class) if class.early_clobber => {
                    crate::x86::regalloc::support::result_tied_operand(
                        c,
                        operation,
                        c.value(result).number(),
                    )
                }
                _ => continue,
            };
            let Some(register) = assigned_register(c, result) else {
                continue;
            };
            for (number, &operand) in c.operation(operation).operands().iter().enumerate() {
                if Some(number) == tied_to {
                    continue;
                }
                let Some(value) = c.operand(operand).value else {
                    continue;
                };
                let Some(other) = assigned_register(c, value) else {
                    continue;
                };
                if register.units().intersects(&other.units()) {
                    let message = format!(
                        "Early-clobber result {} (${}) shares a register with operand {number}, \
                         {} (${})",
                        self.name(result),
                        register.name(),
                        self.name(value),
                        other.name()
                    );
                    self.error(location, message);
                }
            }
        }
    }
}

impl Checker<'_> {
    /// Check the lifetimes in one block, at whose end the values `live` are live.
    ///
    /// Reads happen before writes. Killing results before adding inputs permits a dying operand to
    /// share its result's register. All results are writes, including unused results; an unused
    /// output must not overwrite a crossing value. Explicit clobber masks apply to crossing
    /// values, not to results produced by the same instruction (e.g. a call's return value).
    fn check_block(&mut self, block: BlockId, mut live: BTreeSet<u32>) {
        let c = self.context;
        let values = self.values;
        let location = format!("Block ^{}", c.block(block).label.to_text());
        self.check_overlap(&location, &live, "at block exit");
        for &operation in c.block(block).operations().iter().rev() {
            let at = format!("{location}: Operation {}", c.operation_name(operation));
            self.check_early_clobbers(&at, operation);
            let results = c.operation(operation).results();
            let defined = results.iter().filter_map(|&result| values.find(result));
            live.extend(defined.clone());
            self.check_overlap(&at, &live, "at outputs");
            for value in defined {
                live.remove(&value);
            }
            if c.has_trait(operation, &crate::ir::Trait::Clobbers) {
                let clobbers = clobbered_units(c, operation);
                for &number in &live {
                    let (value, register) = values.values[number as usize];
                    if clobbers.intersects(&register.units()) {
                        let message = format!(
                            "Clobber overwrites live value {} in ${}",
                            self.name(value),
                            register.name()
                        );
                        self.error(&at, message);
                    }
                }
            }
            let reads = c.operation(operation).operands().iter();
            live.extend(
                reads
                    .filter_map(|&operand| c.operand(operand).value)
                    .filter_map(|value| values.find(value)),
            );
            self.check_overlap(&at, &live, "at inputs");
        }
        self.check_overlap(&location, &live, "at block entry");
    }
}

impl MIFunction {
    /// Check an allocated function after structural/constraint checks succeed (Python's
    /// `check_register_lifetimes`). With `ask_first`, only the blocks that are not certainly right.
    pub(super) fn register_lifetime_errors(
        &self,
        c: &Context,
        ask_first: bool,
        errors: &mut Vec<VerifyError>,
    ) {
        let blocks = self.blocks(c);
        let values = RegisterValues::new(c, blocks);
        let mut occupied = super::verify_quick::Occupied::new(&values);
        let mut checker = Checker {
            context: c,
            function: self,
            values: &values,
            names: OnceCell::new(),
            errors,
        };
        // This rule also applies to blocks that pass the quick lifetime check.
        for &block in blocks {
            for &operation in c.block(block).operations() {
                checker.clobber_overlaps(block, operation);
            }
        }
        let live_out = values.live_outs(c, blocks);
        for (&block, live_out) in blocks.iter().zip(&live_out) {
            if !(ask_first && occupied.lifetimes_hold(c, block, live_out)) {
                checker.check_block(block, live_out.iter().copied().collect());
            }
        }
    }
}
