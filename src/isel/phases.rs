//! Cumulative guarantees of generic MIR. Standalone passes leave unknown history alone.
use crate::mir::MIFunction;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum GenericPhase {
    Transferred,
    AggregatesSplit,
    VectorPieces,
    WideIntegersLowered,
    ScalarCarriers,
}

use GenericPhase::*;
pub const PHASES: [GenericPhase; 5] = [
    Transferred,
    AggregatesSplit,
    VectorPieces,
    WideIntegersLowered,
    ScalarCarriers,
];

impl GenericPhase {
    pub fn pass(self) -> &'static str {
        match self {
            Transferred => "llvm2mir",
            AggregatesSplit => "split_aggregates",
            VectorPieces => "legalize_x86_vectors",
            WideIntegersLowered => "lower_wide_integers",
            ScalarCarriers => "legalize_scalar_types",
        }
    }
    pub fn name(self) -> &'static str {
        match self {
            Transferred => "TRANSFERRED",
            AggregatesSplit => "AGGREGATES_SPLIT",
            VectorPieces => "VECTOR_PIECES",
            WideIntegersLowered => "WIDE_INTEGERS_LOWERED",
            ScalarCarriers => "SCALAR_CARRIERS",
        }
    }
    pub fn require(self, function: &MIFunction, before: &str) -> Result<(), String> {
        if let Some(actual) = function.generic_phase.get()
            && actual != self
        {
            return Err(format!(
                "@{}: {before} in phase {} requires phase {} established by {}",
                function.name.to_text(),
                actual.name(),
                self.name(),
                self.pass()
            ));
        }
        Ok(())
    }
    /// Check order before mutation, even when the pass has no work.
    pub fn enter(self, function: &MIFunction) -> Result<(), String> {
        if function.generic_phase.get().is_some_and(|p| p != self) {
            PHASES[self as usize - 1].require(function, self.pass())?;
            function.generic_phase.set(Some(self));
        }
        Ok(())
    }
}

pub fn phase_by_pass(stage: &str) -> Option<GenericPhase> {
    let name = stage.rsplit('.').next()?;
    PHASES.into_iter().find(|p| p.pass() == name)
}
