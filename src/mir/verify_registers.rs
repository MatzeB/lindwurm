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
use crate::bytes::ByteStrExt;
use crate::ir::{FastMap as HashMap, FastSet as HashSet};
use crate::ir::{OperationId, ValueId, VerifyError};
use crate::x86::operands::PropValue;
use crate::x86::registers::Register;
use std::collections::VecDeque;

/// The base allocation of `value`, without applying a use's subregister selector.
pub fn assigned_register(context: &Context, value: ValueId) -> Option<Register> {
    match &context.value(value).ty {
        Type::Register(fixed) => Some(fixed.register),
        Type::Class(class) => class.assigned,
        _ => None,
    }
}

struct Checker<'a> {
    context: &'a Context,
    registers: HashMap<ValueId, Register>,
    order: HashMap<ValueId, usize>,
    names: HashMap<ValueId, String>,
    errors: &'a mut Vec<VerifyError>,
}

impl Checker<'_> {
    fn name(&self, value: ValueId) -> &str {
        self.names.get(&value).map_or("?", String::as_str)
    }

    fn error(&mut self, location: &str, message: String) {
        self.errors.push(VerifyError {
            context: location.to_string(),
            message,
        });
    }

    fn sorted(&self, values: &HashSet<ValueId>) -> Vec<ValueId> {
        let mut sorted: Vec<ValueId> = values.iter().copied().collect();
        sorted.sort_by_key(|value| self.order[value]);
        sorted
    }

    /// The values of an edge's operands that have a register and are not `arbitrary`.
    fn edge_values(&self, block: BlockId) -> Vec<ValueId> {
        let mut result = Vec::new();
        for &edge in self.context.block(block).outgoing() {
            for &operand in self.context.edge(edge).operands() {
                if let Some(value) = self.context.operand(operand).value
                    && self.registers.contains_key(&value)
                    && !super::state::is_arbitrary(self.context, value)
                {
                    result.push(value);
                }
            }
        }
        result
    }

    /// Solve register-value liveness afresh, without requiring an exit path.
    fn live_outs(&self, blocks: &[BlockId]) -> HashMap<BlockId, HashSet<ValueId>> {
        let c = self.context;
        let mut uses: HashMap<BlockId, HashSet<ValueId>> = HashMap::default();
        let mut definitions: HashMap<BlockId, HashSet<ValueId>> = HashMap::default();
        let mut successors: HashMap<BlockId, Vec<BlockId>> = HashMap::default();
        let mut predecessors: HashMap<BlockId, Vec<BlockId>> =
            blocks.iter().map(|&b| (b, Vec::new())).collect();
        for &block in blocks {
            let targets: Vec<BlockId> = c
                .block(block)
                .outgoing()
                .iter()
                .map(|&e| c.edge(e).dest)
                .collect();
            for &target in &targets {
                predecessors.entry(target).or_default().push(block);
            }
            successors.insert(block, targets);
        }
        for &block in blocks {
            let mut defined: HashSet<ValueId> =
                c.block(block).arguments().iter().copied().collect();
            let mut used: HashSet<ValueId> = HashSet::default();
            for &operation in c.block(block).operations() {
                for &operand in c.operation(operation).operands() {
                    if let Some(value) = c.operand(operand).value
                        && self.registers.contains_key(&value)
                        && !defined.contains(&value)
                    {
                        used.insert(value);
                    }
                }
                defined.extend(c.operation(operation).results().iter().copied());
            }
            for value in self.edge_values(block) {
                if !defined.contains(&value) {
                    used.insert(value);
                }
            }
            uses.insert(block, used);
            definitions.insert(block, defined);
        }

        let mut live_in: HashMap<BlockId, HashSet<ValueId>> =
            blocks.iter().map(|&b| (b, HashSet::default())).collect();
        let mut live_out: HashMap<BlockId, HashSet<ValueId>> =
            blocks.iter().map(|&b| (b, HashSet::default())).collect();
        let mut worklist: VecDeque<BlockId> = blocks.iter().rev().copied().collect();
        let mut queued: HashSet<BlockId> = worklist.iter().copied().collect();
        while let Some(block) = worklist.pop_front() {
            queued.remove(&block);
            let mut outgoing: HashSet<ValueId> = self.edge_values(block).into_iter().collect();
            for successor in &successors[&block] {
                if let Some(live) = live_in.get(successor) {
                    outgoing.extend(live.iter().copied());
                }
            }
            let mut incoming = uses[&block].clone();
            incoming.extend(
                outgoing
                    .iter()
                    .copied()
                    .filter(|v| !definitions[&block].contains(v)),
            );
            live_out.insert(block, outgoing);
            if incoming == live_in[&block] {
                continue;
            }
            live_in.insert(block, incoming);
            for &predecessor in &predecessors[&block] {
                if queued.insert(predecessor) {
                    worklist.push_back(predecessor);
                }
            }
        }
        live_out
    }

    fn check_overlap(&mut self, location: &str, live: &HashSet<ValueId>, phase: &str) {
        let mut occupied = crate::x86::registers::RegisterUnits::EMPTY;
        let mut seen: Vec<ValueId> = Vec::new();
        for value in self.sorted(live) {
            let register = self.registers[&value];
            if occupied.intersects(&register.units()) {
                for &other in &seen {
                    let other_register = self.registers[&other];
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
            seen.push(value);
        }
    }

    fn check_early_clobbers(&mut self, location: &str, operation: OperationId) {
        let c = self.context;
        for &result in c.operation(operation).results() {
            let tied_to = match &c.value(result).ty {
                Type::Register(fixed) if fixed.early_clobber => None,
                Type::Class(class) if class.early_clobber => {
                    crate::x86::regalloc::support::result_tied_operand(
                        c,
                        operation,
                        c.value(result).number,
                    )
                }
                _ => continue,
            };
            let Some(&register) = self.registers.get(&result) else {
                continue;
            };
            for (number, &operand) in c.operation(operation).operands().iter().enumerate() {
                if Some(number) == tied_to {
                    continue;
                }
                let Some(value) = c.operand(operand).value else {
                    continue;
                };
                let Some(&other) = self.registers.get(&value) else {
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

impl MIFunction {
    /// Check an allocated function after structural/constraint checks succeed (Python's
    /// `check_register_lifetimes`).
    ///
    /// Reads happen before writes. Killing results before adding inputs permits a dying operand to
    /// share its result's register. All results are writes, including unused results; an unused
    /// output must not overwrite a crossing value. Explicit clobber masks apply to crossing
    /// values, not to results produced by the same instruction (e.g. a call's return value).
    pub(super) fn register_lifetime_errors(&self, c: &Context, errors: &mut Vec<VerifyError>) {
        let blocks = self.blocks(c).to_vec();
        let mut registers: HashMap<ValueId, Register> = HashMap::default();
        let mut order: HashMap<ValueId, usize> = HashMap::default();
        for &block in &blocks {
            let values = c.block(block).arguments().iter().copied().chain(
                c.block(block)
                    .operations()
                    .iter()
                    .flat_map(|&o| c.operation(o).results().iter().copied()),
            );
            for value in values {
                if let Some(register) = assigned_register(c, value)
                    && registers.insert(value, register).is_none()
                {
                    order.insert(value, order.len());
                }
            }
        }
        let mut checker = Checker {
            context: c,
            registers,
            order,
            names: crate::mir_print::value_names(c, self),
            errors,
        };
        let live_out = checker.live_outs(&blocks);
        for &block in &blocks {
            let location = format!(
                "func @{}, block ^{}",
                self.name,
                c.block(block).label.escaped()
            );
            let mut live = live_out[&block].clone();
            checker.check_overlap(&location, &live, "at block exit");
            for &operation in c.block(block).operations().iter().rev() {
                let at = format!(
                    "{location}, x.{}",
                    c.op_name(c.operation(operation).name).name
                );
                checker.check_early_clobbers(&at, operation);
                let defined: HashSet<ValueId> = c
                    .operation(operation)
                    .results()
                    .iter()
                    .copied()
                    .filter(|v| checker.registers.contains_key(v))
                    .collect();
                let outputs: HashSet<ValueId> = live.union(&defined).copied().collect();
                checker.check_overlap(&at, &outputs, "at outputs");
                for value in &defined {
                    live.remove(value);
                }
                if c.has_trait(operation, &crate::ir::Trait::Clobbers) {
                    let clobbers =
                        match crate::x86::extension_analysis::property(c, operation, "clobbers") {
                            Some(PropValue::Clobbers(units)) => *units,
                            _ => crate::x86::registers::RegisterUnits::EMPTY,
                        };
                    for value in checker.sorted(&live) {
                        let register = checker.registers[&value];
                        if clobbers.intersects(&register.units()) {
                            let message = format!(
                                "Clobber overwrites live value {} in ${}",
                                checker.name(value),
                                register.name()
                            );
                            checker.error(&at, message);
                        }
                    }
                }
                for &operand in c.operation(operation).operands() {
                    if let Some(value) = c.operand(operand).value
                        && checker.registers.contains_key(&value)
                    {
                        live.insert(value);
                    }
                }
                checker.check_overlap(&at, &live, "at inputs");
            }
            checker.check_overlap(&location, &live, "at block entry");
        }
    }
}
