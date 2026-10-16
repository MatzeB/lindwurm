//! Borrowed views of instruction operand roles. These expose existing slots;
//! assigning values still goes through Module's checked mutation methods.
use super::{Instruction, Opcode, OperandId};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BranchOperands {
    Unconditional {
        destination: OperandId,
    },
    Conditional {
        condition: OperandId,
        true_destination: OperandId,
        false_destination: OperandId,
    },
}

impl BranchOperands {
    /// Unconditional target, or true then false targets. Repeated targets
    /// remain separate operand slots.
    pub fn destinations(&self) -> impl DoubleEndedIterator<Item = OperandId> + Clone + use<> {
        let (first, second) = match *self {
            Self::Unconditional { destination } => (destination, None),
            Self::Conditional {
                true_destination,
                false_destination,
                ..
            } => (true_destination, Some(false_destination)),
        };
        std::iter::once(first).chain(second)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PhiIncoming {
    pub value: OperandId,
    pub predecessor: OperandId,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SwitchCase {
    pub value: OperandId,
    pub destination: OperandId,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SwitchOperands<'a> {
    pub condition: OperandId,
    pub default_destination: OperandId,
    cases: &'a [OperandId],
}

impl<'a> SwitchOperands<'a> {
    /// Non-default cases in their current instruction order. Each item exposes
    /// the original case value and destination slots, including parallel edges.
    pub fn cases(
        &self,
    ) -> impl ExactSizeIterator<Item = SwitchCase> + DoubleEndedIterator + Clone + 'a + use<'a>
    {
        self.cases.chunks_exact(2).map(|pair| SwitchCase {
            value: pair[0],
            destination: pair[1],
        })
    }

    /// All successor slots, default first, preserving parallel occurrences.
    pub fn destinations(&self) -> impl Iterator<Item = OperandId> + Clone + 'a + use<'a> {
        std::iter::once(self.default_destination).chain(self.cases().map(|case| case.destination))
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct GepOperands<'a> {
    pub base: OperandId,
    pub indices: &'a [OperandId],
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CallOperands<'a> {
    pub callee: OperandId,
    /// Ordinary call arguments, excluding operand bundle inputs.
    pub arguments: &'a [OperandId],
    /// Flattened bundle inputs in CallProperties::operand_bundles order.
    /// Instruction::bundle_inputs exposes each individual bundle.
    pub bundle_inputs: &'a [OperandId],
    /// Empty for call, normal/unwind for invoke, default/indirect for callbr.
    pub destinations: &'a [OperandId],
}

impl Instruction {
    /// Operand roles for either branch shape. An unexpected opcode or shape
    /// returns None. Slots may be unfilled during staged construction; this
    /// view does not resolve values or perform semantic verification.
    pub fn branch_operands(&self) -> Option<BranchOperands> {
        if self.opcode != Opcode::Br {
            return None;
        }
        match *self.operands.as_slice() {
            [destination] => Some(BranchOperands::Unconditional { destination }),
            [condition, true_destination, false_destination] => Some(BranchOperands::Conditional {
                condition,
                true_destination,
                false_destination,
            }),
            _ => None,
        }
    }

    /// Switch roles, with default separated from the non-default case list.
    pub fn switch_operands(&self) -> Option<SwitchOperands<'_>> {
        if self.opcode != Opcode::Switch {
            return None;
        }
        let &[condition, default_destination, ref cases @ ..] = self.operands.as_slice() else {
            return None;
        };
        cases.len().is_multiple_of(2).then_some(SwitchOperands {
            condition,
            default_destination,
            cases,
        })
    }

    /// PHI incoming pairs in instruction order, including repeated predecessors.
    /// Empty PHIs under construction produce an empty iterator.
    pub fn phi_incomings(
        &self,
    ) -> Option<impl ExactSizeIterator<Item = PhiIncoming> + DoubleEndedIterator + Clone + '_> {
        if self.opcode != Opcode::Phi || !self.operands.len().is_multiple_of(2) {
            return None;
        }
        Some(self.operands.chunks_exact(2).map(|pair| PhiIncoming {
            value: pair[0],
            predecessor: pair[1],
        }))
    }

    /// GEP base and ordered indices. Source element type and flags live in
    /// gep_properties; uninitialized properties do not hide operand roles.
    pub fn gep_operands(&self) -> Option<GepOperands<'_>> {
        if self.opcode != Opcode::GetElementPtr {
            return None;
        }
        let (&base, indices) = self.operands.split_first()?;
        Some(GepOperands { base, indices })
    }

    /// Separate callee, ordinary arguments, bundle inputs, and CFG destinations
    /// for call/invoke/callbr. Requires initialized call properties and a
    /// compatible operand count, but allows unfilled slots during construction.
    pub fn call_operands(&self) -> Option<CallOperands<'_>> {
        if !matches!(self.opcode, Opcode::Call | Opcode::Invoke | Opcode::CallBr) {
            return None;
        }
        let properties = self.call_properties()?;
        let (&callee, remaining) = self.operands.split_first()?;
        let (arguments, remaining) = remaining.split_at_checked(properties.argument_types.len())?;
        let bundle_count = properties
            .operand_bundles
            .iter()
            .try_fold(0usize, |count, bundle| {
                count.checked_add(bundle.input_types.len())
            })?;
        let (bundle_inputs, destinations) = remaining.split_at_checked(bundle_count)?;
        match self.opcode {
            Opcode::Call if !destinations.is_empty() => return None,
            Opcode::Invoke if destinations.len() != 2 => return None,
            Opcode::CallBr if destinations.is_empty() => return None,
            _ => {}
        }
        Some(CallOperands {
            callee,
            arguments,
            bundle_inputs,
            destinations,
        })
    }
}
