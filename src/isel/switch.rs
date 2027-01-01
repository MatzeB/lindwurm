//! Plan switch lowering from generic MIR without mutating it (Python's `isel/switch.py`).
//!
//! [`plan_switch`] returns an immutable decision tree. Targets supply capabilities and heuristic
//! costs, then materialize the chosen tree (`lower_switch`). Integer constants in result
//! expressions are exact unsigned bit patterns; case bounds use signed order. Typed tables carry
//! the target's ABI stride and alignment. Index subtraction wraps at the selector width, *before*
//! extension to a machine index. Indexed nodes perform their range check before indexing or
//! shifting and take `miss` on failure.
//!
//! Transfers retain block-argument bindings and predecessor provenance. Constant-result
//! recognition bypasses only a single empty branch block, or uses an existing direct edge to a
//! common join block.
//!
//! (Floating-point results are not recognized as constant results yet.)
use super::rewrite::matchers;
use crate::hash::HashMap;
use crate::ir::{BlockId, OperationId, ValueId};
use crate::llvm_ir::DataLayout;
use crate::mir::{Context, GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{One, ToPrimitive, Zero};
use std::cmp::Reverse;
use std::collections::BTreeSet;
use std::rc::Rc;

/// Target capabilities and costs; defaults describe a generic 64-bit target.
#[derive(Clone, Debug)]
pub struct SwitchLoweringPolicy {
    pub allow_jump_tables: bool,
    pub allow_bit_tests: bool,
    pub allow_value_tables: bool,
    pub allow_packed_values: bool,
    pub allow_affine_values: bool,
    pub allow_constant_results: bool,
    pub keep_range_checks: bool,
    pub word_bits: u32,
    pub result_widths: Vec<u32>,
    /// Integer entries may be narrower than their result and are zero-extended.
    pub storage_types: Vec<LlvmType>,
    pub min_jump_table_cases: usize,
    pub min_table_density: f64,
    pub max_table_entries: i128,
    pub max_table_bytes: i128,
    pub jump_table_entry_bytes: i128,
    pub max_bit_test_destinations: usize,
    pub min_bit_test_comparisons: usize,
    pub max_peel_cases: usize,
    pub max_search_states: usize,
    pub max_split_candidates: usize,
    pub max_chain_clusters: usize,
    pub branch_cost: f64,
    pub jump_table_cost: f64,
    pub bit_test_cost: f64,
    pub lookup_cost: f64,
    pub constant_cost: f64,
    pub affine_cost: f64,
    pub packed_cost: f64,
    pub size_weight: f64,
}

impl Default for SwitchLoweringPolicy {
    fn default() -> Self {
        Self {
            allow_jump_tables: true,
            allow_bit_tests: true,
            allow_value_tables: true,
            allow_packed_values: true,
            allow_affine_values: true,
            allow_constant_results: true,
            keep_range_checks: false,
            word_bits: 64,
            result_widths: (1..=64).collect(),
            storage_types: vec![
                LlvmType::Integer(8),
                LlvmType::Integer(16),
                LlvmType::Integer(32),
                LlvmType::Integer(64),
                LlvmType::Float,
                LlvmType::Double,
            ],
            min_jump_table_cases: 4,
            min_table_density: 0.1,
            max_table_entries: 4096,
            max_table_bytes: 16384,
            jump_table_entry_bytes: 4,
            max_bit_test_destinations: 3,
            min_bit_test_comparisons: 2,
            max_peel_cases: 2,
            max_search_states: 256,
            max_split_candidates: 4,
            max_chain_clusters: 3,
            branch_cost: 1.0,
            jump_table_cost: 2.0,
            bit_test_cost: 0.5,
            lookup_cost: 1.5,
            constant_cost: 0.1,
            affine_cost: 0.5,
            packed_cost: 0.75,
            size_weight: 0.01,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RangeCheck {
    Required,
    PathBounds,
    FullDomain,
    UnreachableMiss,
}

impl RangeCheck {
    pub fn required(self) -> bool {
        self == Self::Required
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Index {
    pub bits: u32,
    pub base: i128,
    pub size: i128,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Test {
    Equal(i128),
    /// Signed comparison at the switch selector width.
    LessThan(i128),
    InRange(Index),
}

/// Where a case goes: the destination block with the values its block arguments take, or nowhere.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum Action {
    Transfer(Transfer),
    Unreachable,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct Transfer {
    pub destination: BlockId,
    pub predecessor: BlockId,
    /// Each argument of the destination (but its state) with the value the edge gives it.
    pub incoming: Vec<(ValueId, ValueId)>,
}

/// Exact integer encoding in `result_type`.
#[derive(Clone, Debug, PartialEq)]
pub enum ResultExpression {
    Constant {
        result_type: LlvmType,
        value: BigInt,
    },
    /// (multiplier * index + offset) modulo 2**bits, without overflow flags.
    Affine {
        bits: u32,
        multiplier: BigInt,
        offset: BigInt,
    },
    Packed {
        bits: u32,
        element_bits: u32,
        word_bits: u32,
        data: BigInt,
    },
    /// Choose between two integer constants using bit `index` of `mask`.
    Select {
        bits: u32,
        word_bits: u32,
        mask: BigInt,
        if_set: BigInt,
        if_clear: BigInt,
    },
    /// Load a typed entry and convert its integer width to `result_type`.
    Table {
        result_type: LlvmType,
        storage_type: LlvmType,
        stride: i128,
        alignment: i128,
        entries: Vec<BigInt>,
    },
}

#[derive(Clone, Debug)]
pub enum Strategy {
    Action(Action),
    If {
        test: Test,
        yes: Rc<Strategy>,
        no: Rc<Strategy>,
    },
    JumpTable {
        index: Index,
        entries: Vec<Action>,
        miss: Rc<Strategy>,
        range_check: RangeCheck,
    },
    BitTests {
        index: Index,
        masks: Vec<(BigInt, Action)>,
        miss: Rc<Strategy>,
        range_check: RangeCheck,
        /// The last action is an unconditional fallback: no defined input inside the index range
        /// can miss every mask.
        exhaustive: bool,
    },
    ComputeValues {
        index: Index,
        destination: BlockId,
        phis: Vec<ValueId>,
        expressions: Vec<ResultExpression>,
        miss: Rc<Strategy>,
        range_check: RangeCheck,
        /// After the range check, a zero bit takes miss before evaluating expressions.
        valid_mask: Option<BigInt>,
    },
}

pub struct SwitchPlan {
    pub selector: ValueId,
    pub bits: u32,
    pub root: Rc<Strategy>,
}

#[derive(Clone, Debug)]
struct Outcome {
    destination: BlockId,
    phis: Vec<ValueId>,
    phi_types: Vec<LlvmType>,
    values: Vec<BigInt>,
}

fn same_continuation(a: &Outcome, b: &Outcome) -> bool {
    a.destination == b.destination && a.phis == b.phis
}

#[derive(Clone, Debug)]
struct Case {
    value: i128,
    action: Action,
    outcome: Option<Outcome>,
    weight: f64,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
struct Domain {
    low: i128,
    high: i128,
    excluded: BTreeSet<i128>,
}

impl Domain {
    fn new(low: i128, high: i128, excluded: impl IntoIterator<Item = i128>) -> Self {
        // Canonicalize after every split so irrelevant ancestor exclusions do not make
        // equivalent subproblems consume separate search states.
        Self {
            low,
            high,
            excluded: excluded
                .into_iter()
                .filter(|v| low <= *v && *v <= high)
                .collect(),
        }
    }
    fn contains(&self, value: i128) -> bool {
        self.low <= value && value <= self.high && !self.excluded.contains(&value)
    }
    /// The values that are none of `cases` cases in the domain. All values of an i128 and no case
    /// do not fit the result, but nothing asks for them: without cases there is no choice to make.
    fn others(&self, cases: usize) -> u128 {
        span(self.low, self.high).wrapping_sub((self.excluded.len() + cases) as u128)
    }
}

#[derive(Clone, Debug)]
struct Choice {
    node: Rc<Strategy>,
    time: f64,
    size: i128,
}

impl Choice {
    fn of(node: Strategy) -> Self {
        Self {
            node: Rc::new(node),
            time: 0.0,
            size: 0,
        }
    }
    fn score(&self, policy: &SwitchLoweringPolicy) -> f64 {
        self.time + self.size as f64 * policy.size_weight
    }
}

/// How many values there are from `low` to `high`, for all of an i128 modulo 2**128.
pub(super) fn span(low: i128, high: i128) -> u128 {
    (high.wrapping_sub(low) as u128).wrapping_add(1)
}

/// The least and the greatest signed value of `bits` bits, up to 128.
pub(super) fn signed_range(bits: u32) -> (i128, i128) {
    (i128::MIN >> (128 - bits), i128::MAX >> (128 - bits))
}

/// The size of an index from the first of the sorted `cases` to the last. Where it does not fit it
/// is larger than any table or mask, and no such index is used.
fn index_size(cases: &[Case]) -> i128 {
    span(cases[0].value, cases[cases.len() - 1].value)
        .try_into()
        .unwrap_or(i128::MAX)
}

/// `a / b` as Python divides integers: the exact quotient rounded once, where converting large
/// operands first would round them too. `b` is not 0, and the quotient is small.
fn true_division(mut a: u128, b: u128) -> f64 {
    if b <= 1 << f64::MANTISSA_DIGITS {
        return a as f64 / b as f64;
    }
    if a == 0 {
        return 0.0;
    }
    // Binary digits of the quotient, two more than the significand has. A remainder sets the last
    // one, so that converting them rounds as the quotient does.
    let (mut digits, mut exponent) = ((a / b) as u64, 0);
    a %= b;
    while digits >> (f64::MANTISSA_DIGITS + 1) == 0 {
        let carry = a >> 127 != 0;
        a <<= 1;
        let digit = carry || a >= b;
        if digit {
            a = a.wrapping_sub(b);
        }
        digits = digits << 1 | u64::from(digit);
        exponent += 1;
    }
    digits |= u64::from(a != 0);
    digits as f64 * 0.5f64.powi(exponent)
}

/// `value` modulo 2**bits as a signed number.
pub(super) fn signed(value: &BigInt, bits: u32) -> i128 {
    let modulus = BigInt::one() << bits;
    let reduced = ((value % &modulus) + &modulus) % &modulus;
    let signed = if reduced >= (&modulus >> 1) {
        reduced - modulus
    } else {
        reduced
    };
    signed.to_i128().expect("a selector value")
}

pub use crate::graph::block_frequency::py_sum;

fn nonconstant_operations(context: &Context, block: BlockId) -> Vec<OperationId> {
    use GenericOp::*;
    context
        .block(block)
        .operations()
        .iter()
        .copied()
        .filter(|&op| {
            let opcode = context.opcode(op);
            ![
                Constant,
                Fconst,
                Iconst,
                Global,
                ThreadLocal,
                Undef,
                Poison,
                Arbitrary,
                ArbitraryState,
            ]
            .iter()
            .any(|o| o.id() == opcode)
        })
        .collect()
}

fn transfer(context: &Context, edge: crate::ir::EdgeId) -> Action {
    let destination = context.edge(edge).dest;
    let instructions = nonconstant_operations(context, destination);
    if let [only] = instructions[..]
        && context.opcode(only) == GenericOp::Unreachable.id()
    {
        return Action::Unreachable;
    }
    let incoming = context
        .block(destination)
        .arguments()
        .iter()
        .skip(1)
        .map(|&argument| {
            let value = matchers::operand_value(
                context,
                context.edge(edge).operands()[context.value(argument).number()],
            );
            (argument, value)
        })
        .collect();
    Action::Transfer(Transfer {
        destination,
        predecessor: context.edge(edge).source,
        incoming,
    })
}

fn outcome_of(
    context: &Context,
    action: &Action,
    policy: &SwitchLoweringPolicy,
) -> Option<Outcome> {
    if !policy.allow_constant_results {
        return None;
    }
    let Action::Transfer(mut action) = action.clone() else {
        return None;
    };
    let block = action.destination;
    let instructions = nonconstant_operations(context, block);
    if let [only] = instructions[..]
        && context.opcode(only) == GenericOp::Br.id()
        && context.block(block).outgoing().len() == 1
    {
        match transfer(context, context.block(block).outgoing()[0]) {
            Action::Transfer(next) => action = next,
            Action::Unreachable => return None,
        }
    }
    if action.incoming.is_empty() {
        return None;
    }
    let mut values = Vec::new();
    let mut phi_types = Vec::new();
    for &(phi, value) in &action.incoming {
        let phi_type = matchers::value_type(context, phi);
        if matchers::value_type(context, value) != phi_type {
            return None;
        }
        let encoding = if let LlvmType::Integer(bits) = phi_type {
            let integer = matchers::int_constant(context, value)?;
            if !policy.result_widths.contains(&bits) {
                return None;
            }
            let modulus = BigInt::one() << bits;
            ((integer % &modulus) + &modulus) % &modulus
        } else {
            let text = matchers::float_constant(context, value)?;
            if !policy.storage_types.contains(&phi_type) {
                return None;
            }
            let llvm = phi_type.to_llvm()?;
            BigInt::from(crate::llvm_text::floating::parse_value_literal(
                llvm.get(),
                text,
            )?)
        };
        values.push(encoding);
        phi_types.push(phi_type);
    }
    Some(Outcome {
        destination: action.destination,
        phis: action.incoming.iter().map(|&(p, _)| p).collect(),
        phi_types,
        values,
    })
}

struct Planner<'a> {
    bits: u32,
    default: Action,
    default_outcome: Option<Outcome>,
    policy: &'a SwitchLoweringPolicy,
    layout: &'a DataLayout,
    default_weight: f64,
    default_inputs: u128,
    remaining: usize,
    cache: HashMap<(Vec<i128>, Domain, bool), Choice>,
}

fn gcd(a: &BigInt, b: &BigInt) -> BigInt {
    let (mut a, mut b) = (a.magnitude().clone(), b.magnitude().clone());
    while !b.is_zero() {
        (a, b) = (b.clone(), &a % &b);
    }
    BigInt::from(a)
}

/// The inverse of `a` modulo `m` (Python's `pow(a, -1, m)`).
fn mod_inverse(a: &BigInt, m: &BigInt) -> Option<BigInt> {
    let (mut t, mut new_t) = (BigInt::zero(), BigInt::one());
    let (mut r, mut new_r) = (m.clone(), ((a % m) + m) % m);
    while !new_r.is_zero() {
        let q = &r / &new_r;
        (t, new_t) = (new_t.clone(), &t - &q * &new_t);
        (r, new_r) = (new_r.clone(), &r - &q * &new_r);
    }
    if r > BigInt::one() {
        return None;
    }
    Some(((t % m) + m) % m)
}

impl Planner<'_> {
    fn mass(&self, cases: &[Case], domain: &Domain) -> f64 {
        let default_inputs = domain.others(cases.len());
        let share = if self.default_inputs != 0 {
            true_division(default_inputs, self.default_inputs)
        } else {
            0.0
        };
        py_sum(cases.iter().map(|c| c.weight)) + self.default_weight * share
    }

    fn branch(
        &self,
        test: Test,
        yes: Choice,
        no: Choice,
        yes_mass: f64,
        total_mass: f64,
    ) -> Choice {
        let probability = if total_mass != 0.0 {
            yes_mass / total_mass
        } else {
            0.5
        };
        Choice {
            node: Rc::new(Strategy::If {
                test,
                yes: yes.node.clone(),
                no: no.node.clone(),
            }),
            time: self.policy.branch_cost + probability * yes.time + (1.0 - probability) * no.time,
            size: 1 + yes.size + no.size,
        }
    }

    fn check(&self, index: Index, domain: &Domain) -> RangeCheck {
        if self.policy.keep_range_checks {
            return RangeCheck::Required;
        }
        if self.bits < 127 && index.size == 1i128 << self.bits {
            return RangeCheck::FullDomain;
        }
        if index.base <= domain.low && domain.high <= index.base.saturating_add(index.size - 1) {
            return RangeCheck::PathBounds;
        }
        // Every remaining case of this subproblem is inside index. Other cases were excluded by
        // ancestor tests; the original default alone is not sufficient if a caller constructs a
        // table for only part of the cases.
        if self.default == Action::Unreachable {
            return RangeCheck::UnreachableMiss;
        }
        RangeCheck::Required
    }

    fn baseline(&mut self, cases: &[Case], domain: &Domain) -> Choice {
        if cases.is_empty() {
            return Choice::of(Strategy::Action(self.default.clone()));
        }
        if cases.iter().all(|c| c.action == cases[0].action)
            && index_size(cases) == cases.len() as i128
        {
            let index = Index {
                bits: self.bits,
                base: cases[0].value,
                size: cases.len() as i128,
            };
            if !self.check(index, domain).required() {
                return Choice::of(Strategy::Action(cases[0].action.clone()));
            }
            let test = if cases.len() == 1 {
                Test::Equal(index.base)
            } else {
                Test::InRange(index)
            };
            return self.branch(
                test,
                Choice::of(Strategy::Action(cases[0].action.clone())),
                Choice::of(Strategy::Action(self.default.clone())),
                py_sum(cases.iter().map(|c| c.weight)),
                self.mass(cases, domain),
            );
        }
        let middle = cases.len() / 2;
        let best = self.split(cases, domain, middle, false);
        let size = index_size(cases);
        if size <= i128::from(self.policy.word_bits)
            || cases.len() as f64 >= size as f64 * self.policy.min_table_density
        {
            // Dense enough for a table or bit tests: where the search ends, the halves of a
            // large switch still get those.
            let mut choices = vec![best];
            choices.extend(self.indexed_candidates(cases, domain));
            return first_minimum(choices, self.policy);
        }
        best
    }

    fn split(&mut self, cases: &[Case], domain: &Domain, middle: usize, search: bool) -> Choice {
        let pivot = cases[middle].value;
        let left = Domain::new(domain.low, pivot - 1, domain.excluded.iter().copied());
        let right = Domain::new(pivot, domain.high, domain.excluded.iter().copied());
        let (yes, no) = if search {
            (
                self.solve(&cases[..middle], &left, true, false),
                self.solve(&cases[middle..], &right, true, false),
            )
        } else {
            (
                self.baseline(&cases[..middle], &left),
                self.baseline(&cases[middle..], &right),
            )
        };
        let yes_mass = self.mass(&cases[..middle], &left);
        let total = self.mass(cases, domain);
        self.branch(Test::LessThan(pivot), yes, no, yes_mass, total)
    }

    /// The cases of each cluster: runs of consecutive values that share an action.
    fn runs<'c>(&self, cases: &'c [Case]) -> Vec<&'c [Case]> {
        let mut result = Vec::new();
        let mut start = 0;
        for end in 1..=cases.len() {
            if end == cases.len()
                || cases[end].action != cases[start].action
                || cases[end].value != cases[end - 1].value + 1
            {
                result.push(&cases[start..end]);
                start = end;
            }
        }
        result
    }

    /// The cases in the fewest parts that are each one cluster or dense enough for a jump table,
    /// as LLVM's findJumpTables() cuts them before it builds its tree; consecutive parts too
    /// small for a table come back as one.
    fn table_parts<'c>(&self, cases: &'c [Case]) -> Vec<&'c [Case]> {
        let policy = self.policy;
        let runs = self.runs(cases);
        let count = runs.len();
        // The cases in front of each run.
        let mut before = vec![0usize];
        for run in &runs {
            before.push(before[before.len() - 1] + run.len());
        }
        let limit = policy
            .max_table_entries
            .min(policy.max_table_bytes / policy.jump_table_entry_bytes);
        let few = policy.min_jump_table_cases / 2;
        let mut parts = vec![0usize; count + 1];
        let mut score = vec![0usize; count + 1];
        let mut last: Vec<usize> = (0..count).collect();
        for first in (0..count).rev() {
            parts[first] = parts[first + 1] + 1;
            score[first] = score[first + 1] + 8;
            for end in first + 1..count {
                let size = index_size(&cases[before[first]..before[end + 1]]);
                if size > limit {
                    break;
                }
                if ((before[end + 1] - before[first]) as f64)
                    < size as f64 * policy.min_table_density
                {
                    continue;
                }
                let clusters = end - first + 1;
                let mut points = score[end + 1];
                if clusters <= few {
                    points += 4;
                } else if clusters >= policy.min_jump_table_cases {
                    points += 2;
                }
                if parts[end + 1] + 1 < parts[first]
                    || (parts[end + 1] + 1 == parts[first] && points > score[first])
                {
                    parts[first] = parts[end + 1] + 1;
                    score[first] = points;
                    last[first] = end;
                }
            }
        }
        let mut result = Vec::new();
        let mut loose: Option<usize> = None;
        let mut first = 0;
        while first < count {
            let end = last[first];
            if end - first + 1 >= policy.min_jump_table_cases {
                if let Some(start) = loose.take() {
                    result.push(&cases[before[start]..before[first]]);
                }
                result.push(&cases[before[first]..before[end + 1]]);
            } else if loose.is_none() {
                loose = Some(first);
            }
            first = end + 1;
        }
        if let Some(start) = loose {
            result.push(&cases[before[start]..]);
        }
        result
    }

    /// A balanced tree of comparisons over `parts`, each searched by itself.
    fn partitioned(&mut self, parts: &[&[Case]], domain: &Domain) -> Choice {
        if parts.len() == 1 {
            return self.solve(parts[0], domain, true, false);
        }
        let middle = parts.len() / 2;
        let pivot = parts[middle][0].value;
        let left = Domain::new(domain.low, pivot - 1, domain.excluded.iter().copied());
        let right = Domain::new(pivot, domain.high, domain.excluded.iter().copied());
        let below: Vec<Case> = parts[..middle]
            .iter()
            .flat_map(|p| p.iter().cloned())
            .collect();
        let all: Vec<Case> = parts.iter().flat_map(|p| p.iter().cloned()).collect();
        let yes = self.partitioned(&parts[..middle], &left);
        let no = self.partitioned(&parts[middle..], &right);
        let yes_mass = self.mass(&below, &left);
        let total = self.mass(&all, domain);
        self.branch(Test::LessThan(pivot), yes, no, yes_mass, total)
    }

    /// Each cluster tested in turn, the heaviest first, as LLVM lowers a work item of at most
    /// three clusters: an equality for a single value, a range check for a run, none for the last
    /// when the default is unreachable, and no ordered comparison of the selector, so it needs no
    /// sign extension.
    fn chain(&mut self, runs: &[&[Case]], domain: &Domain) -> Choice {
        let mut ordered: Vec<&[Case]> = runs.to_vec();
        ordered.sort_by(|a, b| {
            let (x, y) = (
                -py_sum(a.iter().map(|c| c.weight)),
                -py_sum(b.iter().map(|c| c.weight)),
            );
            x.partial_cmp(&y).unwrap()
        });
        let mut choice = Choice::of(Strategy::Action(self.default.clone()));
        let mut last = ordered.len() as isize - 1;
        if self.default == Action::Unreachable {
            // The last cluster takes what is left without a comparison, as LLVM's lowerWorkItem()
            // folds it when the default is unreachable.
            choice = Choice::of(Strategy::Action(ordered[last as usize][0].action.clone()));
            last -= 1;
        }
        let mut position = last;
        while position >= 0 {
            let run = ordered[position as usize];
            let index = Index {
                bits: self.bits,
                base: run[0].value,
                size: run.len() as i128,
            };
            let test = if run.len() == 1 {
                Test::Equal(index.base)
            } else {
                Test::InRange(index)
            };
            let mut remaining: Vec<Case> = ordered[position as usize..]
                .iter()
                .flat_map(|r| r.iter().cloned())
                .collect();
            remaining.sort_by_key(|c| c.value);
            let yes = Choice::of(Strategy::Action(run[0].action.clone()));
            let mass = self.mass(&remaining, domain);
            choice = self.branch(
                test,
                yes,
                choice,
                py_sum(run.iter().map(|c| c.weight)),
                mass,
            );
            position -= 1;
        }
        choice
    }

    /// LLVM's case clusters: runs of consecutive values that share an action, each with the
    /// comparisons it takes, one for a single value and two for a range.
    fn clusters(&self, cases: &[Case]) -> Vec<(Action, usize)> {
        let mut result = Vec::new();
        let mut start = 0;
        for end in 1..=cases.len() {
            if end == cases.len()
                || cases[end].action != cases[start].action
                || cases[end].value != cases[end - 1].value + 1
            {
                result.push((
                    cases[start].action.clone(),
                    if end - start == 1 { 1 } else { 2 },
                ));
                start = end;
            }
        }
        result
    }

    /// Whether LLVM's isSuitableForBitTests() holds, which makes its buildJumpTable() leave the
    /// range to bit tests: the range fits a word, one destination takes `min_bit_test_comparisons`,
    /// and one destination takes three or more in all, two take five, or three take six.
    fn prefers_bit_tests(&self, clusters: &[(Action, usize)], index: Index) -> bool {
        if !self.policy.allow_bit_tests || index.size > i128::from(self.policy.word_bits) {
            return false;
        }
        let comparisons = comparisons_by_action(clusters);
        let total: usize = comparisons.iter().map(|(_, c)| c).sum();
        let most = comparisons.iter().map(|(_, c)| *c).max().unwrap_or(0);
        most >= self.policy.min_bit_test_comparisons
            && ((comparisons.len() == 1 && total >= 3)
                || (comparisons.len() == 2 && total >= 5)
                || (comparisons.len() == 3 && total >= 6))
    }

    /// The bit tests among `indexed` where [`Self::prefers_bit_tests`] holds for `cases`: LLVM's
    /// findBitTestClusters() forms them whatever the case weights, before comparison chains and
    /// trees are built. The estimated time weighs each comparison by how often it runs, not by how
    /// well it predicts. A chain of data-dependent branches for a character class
    /// (`c == ' ' || c == '\t' || ...`) looks cheaper when its cases are the hot loop-continue
    /// edge, yet mispredicts on every mixed input, where one range check and one `bt` do not.
    fn suited_bit_tests(&self, cases: &[Case], indexed: &[Choice]) -> Option<Choice> {
        if cases.is_empty() {
            return None;
        }
        let index = Index {
            bits: self.bits,
            base: cases[0].value,
            size: index_size(cases),
        };
        if !self.prefers_bit_tests(&self.clusters(cases), index) {
            return None;
        }
        indexed
            .iter()
            .find(|choice| matches!(*choice.node, Strategy::BitTests { .. }))
            .cloned()
    }

    fn indexed_candidates(&mut self, cases: &[Case], domain: &Domain) -> Vec<Choice> {
        let policy = self.policy;
        let index = Index {
            bits: self.bits,
            base: cases[0].value,
            size: index_size(cases),
        };
        let check = self.check(index, domain);
        let guard_cost = if check.required() {
            policy.branch_cost
        } else {
            0.0
        };
        let guard_size = i128::from(check.required());
        let mut choices = Vec::new();
        // Results computed from the index come first: LLVM's SimplifyCFG replaces such a switch
        // (switchToLookupTable()) before instruction selection could make it a jump table.
        let value_choice = self.values(cases, domain, index, check);
        let clusters = self.clusters(cases);
        if value_choice.is_none()
            && policy.allow_jump_tables
            && clusters.len() >= policy.min_jump_table_cases
            && !self.prefers_bit_tests(&clusters, index)
            && index.size <= policy.max_table_entries
            && index.size * policy.jump_table_entry_bytes <= policy.max_table_bytes
            && cases.len() as f64 / index.size as f64 >= policy.min_table_density
        {
            let filler = if self.default == Action::Unreachable {
                cases[0].action.clone()
            } else {
                self.default.clone()
            };
            let mut entries = vec![filler; index.size as usize];
            for case in cases {
                entries[(case.value - index.base) as usize] = case.action.clone();
            }
            choices.push(Choice {
                node: Rc::new(Strategy::JumpTable {
                    index,
                    entries,
                    miss: Rc::new(Strategy::Action(self.default.clone())),
                    range_check: check,
                }),
                time: guard_cost + policy.jump_table_cost,
                size: guard_size + 1,
            });
        }
        if policy.allow_bit_tests && index.size <= i128::from(policy.word_bits) {
            let (mut bits_index, mut bits_check, bits_guard) = (index, check, guard_cost);
            if check.required()
                && index.base > 0
                && cases[cases.len() - 1].value < i128::from(policy.word_bits)
            {
                // As LLVM's lowering of bit tests: where every case fits a word from zero, the
                // mask is shifted by the value itself and the range check compares it, without
                // the subtraction.
                bits_index = Index {
                    bits: self.bits,
                    base: 0,
                    size: cases[cases.len() - 1].value + 1,
                };
                bits_check = self.check(bits_index, domain);
            }
            let mut masks: Vec<(Action, BigInt)> = Vec::new();
            let mut weights: Vec<(Action, f64)> = Vec::new();
            for case in cases {
                let bit = BigInt::one() << (case.value - bits_index.base) as u32;
                match masks.iter_mut().find(|(a, _)| *a == case.action) {
                    Some((_, mask)) => *mask |= bit,
                    None => masks.push((case.action.clone(), bit)),
                }
                match weights.iter_mut().find(|(a, _)| *a == case.action) {
                    Some((_, w)) => *w += case.weight,
                    None => weights.push((case.action.clone(), 0.0 + case.weight)),
                }
            }
            let comparisons = comparisons_by_action(&clusters);
            // A mask of one value is an equality comparison that needs the index and the mask
            // besides, so as LLVM, test masks only where one destination saves comparisons.
            let most = comparisons.iter().map(|(_, c)| *c).max().unwrap_or(0);
            if masks.len() <= policy.max_bit_test_destinations
                && most >= policy.min_bit_test_comparisons
            {
                let weight_of =
                    |action: &Action| weights.iter().find(|(a, _)| a == action).unwrap().1;
                let mut ordered: Vec<Action> = masks.iter().map(|(a, _)| a.clone()).collect();
                ordered.sort_by(|a, b| (-weight_of(a)).partial_cmp(&(-weight_of(b))).unwrap());
                let in_range = Domain::new(
                    bits_index.base,
                    bits_index.base + bits_index.size - 1,
                    domain.excluded.iter().copied(),
                );
                let exhaustive =
                    self.default == Action::Unreachable || in_range.others(cases.len()) == 0;
                let tested: &[Action] = if exhaustive {
                    &ordered[..ordered.len() - 1]
                } else {
                    &ordered
                };
                let mass = self.mass(cases, domain);
                let mut remaining = mass;
                let mut cost = 0.0;
                for action in tested {
                    cost += (if mass != 0.0 { remaining / mass } else { 1.0 })
                        * (policy.bit_test_cost + policy.branch_cost);
                    remaining -= weight_of(action);
                }
                let mask_of =
                    |action: &Action| masks.iter().find(|(a, _)| a == action).unwrap().1.clone();
                choices.push(Choice {
                    node: Rc::new(Strategy::BitTests {
                        index: bits_index,
                        masks: ordered.iter().map(|a| (mask_of(a), a.clone())).collect(),
                        miss: Rc::new(Strategy::Action(self.default.clone())),
                        range_check: bits_check,
                        exhaustive,
                    }),
                    time: bits_guard + cost,
                    size: guard_size + 2 * tested.len() as i128,
                });
            }
        }
        if let Some(value_choice) = value_choice {
            choices.push(value_choice);
        }
        choices
    }

    fn table(&self, result: &LlvmType, storage: &LlvmType, entries: &[BigInt]) -> ResultExpression {
        let llvm = storage.to_llvm().expect("a storage type");
        ResultExpression::Table {
            result_type: result.clone(),
            storage_type: storage.clone(),
            stride: i128::from(
                self.layout
                    .alloc_size(&llvm.types, llvm.get())
                    .expect("a size"),
            ),
            alignment: i128::from(
                self.layout
                    .abi_alignment(&llvm.types, llvm.get())
                    .expect("an alignment"),
            ),
            entries: entries.to_vec(),
        }
    }

    fn expression(
        &self,
        ty: &LlvmType,
        entries: &[BigInt],
        required: &[bool],
    ) -> Option<(ResultExpression, f64, i128)> {
        let policy = self.policy;
        let known: Vec<(usize, &BigInt)> = entries
            .iter()
            .enumerate()
            .filter(|(i, _)| required[*i])
            .collect();
        let (first_index, first) = known[0];
        if known.iter().all(|(_, v)| *v == first) {
            return Some((
                ResultExpression::Constant {
                    result_type: ty.clone(),
                    value: first.clone(),
                },
                policy.constant_cost,
                1,
            ));
        }
        let LlvmType::Integer(bits) = *ty else {
            if !policy.allow_value_tables || !policy.storage_types.contains(ty) {
                return None;
            }
            let expression = self.table(ty, ty, entries);
            let ResultExpression::Table { stride, .. } = &expression else {
                unreachable!()
            };
            let size = entries.len() as i128 * *stride;
            return (size <= policy.max_table_bytes).then_some((
                expression,
                policy.lookup_cost,
                size + 1,
            ));
        };
        let mut choices: Vec<(ResultExpression, f64, i128)> = Vec::new();
        if policy.allow_affine_values {
            // Excluded/undefined holes must not constrain the affine pattern.
            let modulus = BigInt::one() << bits;
            // With a power-of-two modulus, the smallest gcd gives the strongest constraint on the
            // multiplier. Its other solutions are equivalent on all known indices, so one
            // representative suffices to validate.
            let (reference_index, reference) = *known[1..]
                .iter()
                .min_by_key(|(i, _)| gcd(&BigInt::from(*i as i128 - first_index as i128), &modulus))
                .unwrap();
            let distance = BigInt::from(reference_index as i128 - first_index as i128);
            let delta = ((reference - first) % &modulus + &modulus) % &modulus;
            let divisor = gcd(&distance, &modulus);
            if (&delta % &divisor).is_zero() {
                let reduced = &modulus / &divisor;
                let inverse =
                    mod_inverse(&(&distance / &divisor), &reduced).unwrap_or_else(BigInt::zero);
                let multiplier = ((&delta / &divisor) * inverse) % &reduced;
                let offset = ((first - &multiplier * BigInt::from(first_index)) % &modulus
                    + &modulus)
                    % &modulus;
                let all = known
                    .iter()
                    .all(|(i, v)| **v == (&offset + BigInt::from(*i) * &multiplier) % &modulus);
                if all {
                    choices.push((
                        ResultExpression::Affine {
                            bits,
                            multiplier,
                            offset,
                        },
                        policy.affine_cost,
                        2,
                    ));
                }
            }
        }
        let max_entry = entries.iter().max().unwrap();
        let element_bits = (max_entry.bits() as u32).max(1);
        if policy.allow_packed_values && entries.len() as u32 * element_bits <= policy.word_bits {
            let mut data = BigInt::zero();
            for (i, value) in entries.iter().enumerate() {
                data += value << (i as u32 * element_bits);
            }
            choices.push((
                ResultExpression::Packed {
                    bits,
                    element_bits,
                    word_bits: policy.word_bits,
                    data,
                },
                policy.packed_cost,
                3,
            ));
        }
        let mut distinct: Vec<&BigInt> = known.iter().map(|(_, v)| *v).collect();
        distinct.sort();
        distinct.dedup();
        if policy.allow_packed_values
            && entries.len() as u32 <= policy.word_bits
            && distinct.len() == 2
        {
            let (low, high) = (distinct[0].clone(), distinct[1].clone());
            let mut mask = BigInt::zero();
            for (i, value) in &known {
                if **value == high {
                    mask += BigInt::one() << *i as u32;
                }
            }
            choices.push((
                ResultExpression::Select {
                    bits,
                    word_bits: policy.word_bits,
                    mask,
                    if_set: high,
                    if_clear: low,
                },
                policy.packed_cost + 2.0 * policy.constant_cost,
                4,
            ));
        }
        if policy.allow_value_tables {
            let mut storage: Option<(i128, u32, LlvmType)> = None;
            for candidate in &policy.storage_types {
                let LlvmType::Integer(width) = candidate else {
                    continue;
                };
                if *width < element_bits {
                    continue;
                }
                let llvm = candidate.to_llvm().expect("a type");
                let size = i128::from(
                    self.layout
                        .alloc_size(&llvm.types, llvm.get())
                        .expect("a size"),
                );
                let key = (size, *width);
                if storage.as_ref().is_none_or(|(s, w, _)| key < (*s, *w)) {
                    storage = Some((size, *width, candidate.clone()));
                }
            }
            if let Some((_, _, storage)) = storage {
                let expression = self.table(ty, &storage, entries);
                let ResultExpression::Table { stride, .. } = &expression else {
                    unreachable!()
                };
                let size = entries.len() as i128 * *stride;
                if size <= policy.max_table_bytes {
                    choices.push((expression, policy.lookup_cost, size + 1));
                }
            }
        }
        // `min` by cost: the first of equals.
        let mut best: Option<(ResultExpression, f64, i128)> = None;
        for choice in choices {
            let score = choice.1 + policy.size_weight * choice.2 as f64;
            if best
                .as_ref()
                .is_none_or(|b| score < b.1 + policy.size_weight * b.2 as f64)
            {
                best = Some(choice);
            }
        }
        best
    }

    fn values(
        &mut self,
        cases: &[Case],
        domain: &Domain,
        index: Index,
        check: RangeCheck,
    ) -> Option<Choice> {
        let first = cases[0].outcome.clone()?;
        if index.size > self.policy.max_table_entries {
            return None;
        }
        if cases.iter().any(|c| {
            c.outcome
                .as_ref()
                .is_none_or(|o| !same_continuation(&first, o))
        }) {
            return None;
        }
        let default = self.default_outcome.clone();
        let known_default = default
            .as_ref()
            .is_some_and(|d| same_continuation(&first, d));
        let rows: HashMap<i128, &Vec<BigInt>> = cases
            .iter()
            .filter_map(|c| c.outcome.as_ref().map(|o| (c.value, &o.values)))
            .collect();
        let mut valid_mask: Option<BigInt> = None;
        let mut contents: Vec<Vec<BigInt>> = Vec::new();
        let mut required: Vec<bool> = Vec::new();
        for value in index.base..index.base + index.size {
            if let Some(row) = rows.get(&value) {
                contents.push((*row).clone());
                required.push(true);
            } else if !domain.contains(value) || self.default == Action::Unreachable {
                contents.push(first.values.clone());
                required.push(false);
            } else if known_default {
                contents.push(default.as_ref().unwrap().values.clone());
                required.push(true);
            } else {
                if !self.policy.allow_bit_tests || index.size > i128::from(self.policy.word_bits) {
                    return None;
                }
                let mut mask = BigInt::zero();
                for key in rows.keys() {
                    mask += BigInt::one() << (key - index.base) as u32;
                }
                valid_mask = Some(mask);
                contents.push(first.values.clone());
                required.push(false);
            }
        }
        let mut expressions = Vec::new();
        let mut time = if check.required() {
            self.policy.branch_cost
        } else {
            0.0
        };
        let mut size = i128::from(check.required());
        let mut table_bytes = 0i128;
        for column in 0..first.phis.len() {
            let column_values: Vec<BigInt> =
                contents.iter().map(|row| row[column].clone()).collect();
            let (expression, expression_time, expression_size) =
                self.expression(&first.phi_types[column], &column_values, &required)?;
            if let ResultExpression::Table {
                entries, stride, ..
            } = &expression
            {
                table_bytes += entries.len() as i128 * stride;
            }
            expressions.push(expression);
            time += expression_time;
            size += expression_size;
        }
        if table_bytes > self.policy.max_table_bytes {
            return None;
        }
        if valid_mask.is_some() {
            time += self.policy.bit_test_cost + self.policy.branch_cost;
            size += 2;
        }
        Some(Choice {
            node: Rc::new(Strategy::ComputeValues {
                index,
                destination: first.destination,
                phis: first.phis.clone(),
                expressions,
                miss: Rc::new(Strategy::Action(self.default.clone())),
                range_check: check,
                valid_mask,
            }),
            time,
            size,
        })
    }

    fn peeled(&mut self, cases: &[Case], domain: &Domain) -> Vec<Choice> {
        // Python's list of tuples.
        #[allow(clippy::type_complexity)]
        let mut groups: Vec<((BlockId, Vec<ValueId>), Vec<&Case>)> = Vec::new();
        for case in cases {
            if let Some(outcome) = &case.outcome {
                let key = (outcome.destination, outcome.phis.clone());
                match groups.iter_mut().find(|(k, _)| *k == key) {
                    Some((_, members)) => members.push(case),
                    None => groups.push((key, vec![case])),
                }
            }
        }
        let mut exceptions: Vec<Vec<Case>> = Vec::new();
        let mut by_size: Vec<&Vec<&Case>> = groups.iter().map(|(_, g)| g).collect();
        by_size.sort_by_key(|g| Reverse(g.len()));
        for group in by_size {
            let outside = cases.len() - group.len();
            if 0 < outside && outside <= self.policy.max_peel_cases {
                let members: BTreeSet<i128> = group.iter().map(|c| c.value).collect();
                exceptions.push(
                    cases
                        .iter()
                        .filter(|c| !members.contains(&c.value))
                        .cloned()
                        .collect(),
                );
                break; // One largest compatible result group, not arbitrary subsets.
            }
        }
        let mass = self.mass(cases, domain);
        let hot = cases.iter().fold(
            &cases[0],
            |best, c| if c.weight > best.weight { c } else { best },
        );
        if cases.len() > 1 && hot.weight > mass * 0.66 {
            exceptions.push(vec![hot.clone()]);
        }
        let mut choices = Vec::new();
        for peeled in exceptions {
            let removed: BTreeSet<i128> = peeled.iter().map(|c| c.value).collect();
            let rest: Vec<Case> = cases
                .iter()
                .filter(|c| !removed.contains(&c.value))
                .cloned()
                .collect();
            let reduced = Domain::new(
                domain.low,
                domain.high,
                domain
                    .excluded
                    .iter()
                    .copied()
                    .chain(removed.iter().copied()),
            );
            let mut choice = self.solve(&rest, &reduced, false, false);
            let mut total = self.mass(&rest, &reduced);
            let mut ordered: Vec<&Case> = peeled.iter().collect();
            ordered.sort_by(|a, b| {
                a.weight
                    .partial_cmp(&b.weight)
                    .unwrap()
                    .then(b.value.cmp(&a.value))
            });
            for case in ordered {
                total += case.weight;
                choice = self.branch(
                    Test::Equal(case.value),
                    Choice::of(Strategy::Action(case.action.clone())),
                    choice,
                    case.weight,
                    total,
                );
            }
            choices.push(choice);
        }
        choices
    }

    fn solve(&mut self, cases: &[Case], domain: &Domain, peel: bool, root: bool) -> Choice {
        let key = (
            cases.iter().map(|c| c.value).collect::<Vec<_>>(),
            domain.clone(),
            peel,
        );
        if let Some(cached) = self.cache.get(&key) {
            return cached.clone();
        }
        let best = self.baseline(cases, domain);
        if cases.is_empty() || self.remaining == 0 {
            return best;
        }
        self.remaining -= 1;
        let runs = self.runs(cases);
        let indexed = self.indexed_candidates(cases, domain);
        if let Some(suited) = self.suited_bit_tests(cases, &indexed) {
            self.cache.insert(key, suited.clone());
            return suited;
        }
        if root && 1 < runs.len() && runs.len() <= self.policy.max_chain_clusters {
            // LLVM splits a switch only above three clusters; fewer are compared one after
            // another. Parts of a larger switch keep the search, as LLVM's clustering into tables
            // comes first.
            let mut choices = vec![self.chain(&runs, domain)];
            choices.extend(indexed);
            let best = first_minimum(choices, self.policy);
            self.cache.insert(key, best.clone());
            return best;
        }
        let mut choices = vec![best];
        choices.extend(indexed);
        if peel && self.policy.max_peel_cases != 0 {
            choices.extend(self.peeled(cases, domain));
        }
        if cases.len() > 1 {
            // Median guarantees progress; large gaps isolate dense islands.
            let mut pivots = vec![cases.len() / 2];
            let mut gaps: Vec<usize> = (1..cases.len()).collect();
            gaps.sort_by_key(|&i| (Reverse(span(cases[i - 1].value, cases[i].value)), i));
            let median = pivots[0];
            pivots.extend(gaps.into_iter().filter(|&i| i != median));
            for &middle in pivots.iter().take(self.policy.max_split_candidates) {
                choices.push(self.split(cases, domain, middle, true));
            }
        }
        let best = first_minimum(choices, self.policy);
        self.cache.insert(key, best.clone());
        best
    }
}

/// The choice of least score; the first of equals.
fn first_minimum(choices: Vec<Choice>, policy: &SwitchLoweringPolicy) -> Choice {
    let mut best: Option<Choice> = None;
    for choice in choices {
        if best
            .as_ref()
            .is_none_or(|b| choice.score(policy) < b.score(policy))
        {
            best = Some(choice);
        }
    }
    best.expect("a choice")
}

fn comparisons_by_action(clusters: &[(Action, usize)]) -> Vec<(Action, usize)> {
    let mut comparisons: Vec<(Action, usize)> = Vec::new();
    for (action, count) in clusters {
        match comparisons.iter_mut().find(|(a, _)| a == action) {
            Some((_, total)) => *total += count,
            None => comparisons.push((action.clone(), *count)),
        }
    }
    comparisons
}

/// Trusted inclusive signed bounds and relative execution weights. Missing weights default to
/// one. The default weight is distributed uniformly over unmatched input values for costing only.
#[derive(Clone, Debug)]
pub struct SwitchFacts {
    pub lower_bound: i128,
    pub upper_bound: i128,
    pub case_weights: Vec<(i128, f64)>,
    pub default_weight: f64,
}

/// Plan all defined switch executions. The `g.switch` terminator must belong to a MIR function;
/// the caller supplies the target data layout.
pub fn plan_switch(
    context: &Context,
    switch: OperationId,
    policy: &SwitchLoweringPolicy,
    facts: &SwitchFacts,
    layout: &DataLayout,
) -> Result<SwitchPlan, String> {
    let predecessor = context.operation(switch).block.ok_or("a placed switch")?;
    let operands = context.operation(switch).operands();
    let outs = context.block(predecessor).outgoing().to_vec();
    if operands.is_empty() || operands.len() != outs.len() {
        return Err("Malformed switch operands or edges".into());
    }
    let selector = matchers::operand_value(context, operands[0]);
    let LlvmType::Integer(bits) = matchers::value_type(context, selector) else {
        return Err("Switch selector must have a positive integer width".into());
    };
    let selector_type = LlvmType::Integer(bits);
    let (low, high) = signed_range(bits);
    let domain = Domain::new(facts.lower_bound, facts.upper_bound, []);
    if !(low <= domain.low && domain.low <= domain.high && domain.high <= high) {
        return Err("Switch facts must describe a nonempty signed input range".into());
    }
    let mut weights: HashMap<i128, f64> = HashMap::default();
    for &(value, weight) in &facts.case_weights {
        let key = signed(&BigInt::from(value), bits);
        if weights.insert(key, weight).is_some() || !weight.is_finite() || weight < 0.0 {
            return Err("Invalid or duplicate case weight".into());
        }
    }
    let scale = weights
        .values()
        .copied()
        .fold(1.0f64.max(facts.default_weight), f64::max);
    let default = transfer(context, outs[0]);
    let mut cases: Vec<Case> = Vec::new();
    let mut seen: BTreeSet<i128> = BTreeSet::new();
    let mut undefined: BTreeSet<i128> = BTreeSet::new();
    let mut outcomes: HashMap<Action, Option<Outcome>> = HashMap::default();
    let outcome =
        |target: &Action, outcomes: &mut HashMap<Action, Option<Outcome>>| -> Option<Outcome> {
            outcomes
                .entry(target.clone())
                .or_insert_with(|| outcome_of(context, target, policy))
                .clone()
        };
    for (&operand, &edge) in operands[1..].iter().zip(&outs[1..]) {
        let value = matchers::operand_value(context, operand);
        let Some(integer) = matchers::int_constant(context, value) else {
            return Err("Switch cases must be constants of the selector type".into());
        };
        if matchers::value_type(context, value) != selector_type {
            return Err("Switch cases must be constants of the selector type".into());
        }
        let number = signed(integer, bits);
        if !seen.insert(number) {
            return Err("Duplicate switch case".into());
        }
        let target = transfer(context, edge);
        // Only identical transfers are redundant with the default. MIR edges to the same block
        // can pass different block-argument values.
        if target == default {
            continue;
        }
        if domain.contains(number) {
            if target == Action::Unreachable {
                undefined.insert(number);
                continue;
            }
            let target_outcome = outcome(&target, &mut outcomes);
            cases.push(Case {
                value: number,
                action: target,
                outcome: target_outcome,
                weight: weights.get(&number).copied().unwrap_or(1.0) / scale,
            });
        }
    }
    let domain = Domain::new(domain.low, domain.high, undefined.iter().copied());
    cases.sort_by_key(|c| c.value);
    let root = if let Some(integer) = matchers::int_constant(context, selector) {
        let value = signed(integer, bits);
        if !(domain.low <= value && value <= domain.high) {
            return Err("Constant selector contradicts switch facts".into());
        }
        let action = if undefined.contains(&value) {
            Action::Unreachable
        } else {
            cases
                .iter()
                .find(|c| c.value == value)
                .map_or(default.clone(), |c| c.action.clone())
        };
        Rc::new(Strategy::Action(action))
    } else {
        let default_outcome = outcome(&default, &mut outcomes);
        let mut planner = Planner {
            bits,
            default: default.clone(),
            default_outcome,
            policy,
            layout,
            default_weight: if default == Action::Unreachable {
                0.0
            } else {
                facts.default_weight / scale
            },
            default_inputs: domain.others(cases.len()),
            remaining: policy.max_search_states,
            cache: HashMap::default(),
        };
        let mut choice = planner.solve(&cases, &domain, true, true);
        if planner.remaining == 0 && policy.allow_jump_tables {
            // The search ended early, and the parts it did not get to are trees of
            // comparisons. Cut the cases into tables first, as LLVM does, and search what is
            // between them.
            let parts = planner.table_parts(&cases);
            if parts.len() > 1 {
                planner.remaining = policy.max_search_states;
                let partitioned = planner.partitioned(&parts, &domain);
                choice = first_minimum(vec![choice, partitioned], policy);
            }
        }
        choice.node
    };
    Ok(SwitchPlan {
        selector,
        bits,
        root,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn integer_division_rounds_once() {
        // Python's quotients of the same integers.
        for (a, b, quotient) in [
            (0, u128::MAX, 0.0),
            (u128::MAX, u128::MAX, 1.0),
            (u128::MAX - 1, u128::MAX, 1.0),
            (1, u128::MAX, 2.938735877055719e-39),
            (1 << 127, u128::MAX, 0.5),
            ((1 << 53) + 1, (1 << 53) + 3, 0.9999999999999998),
            (6148914691236517205, (1 << 64) - 6, 0.3333333333333333),
            ((1 << 54) + 8, (1 << 54) + 2, 1.0000000000000002),
            (3 << 100, 1 << 100, 3.0),
            (3, 7, 3.0 / 7.0),
        ] {
            assert_eq!(true_division(a, b), quotient, "{a} / {b}");
        }
    }
}
