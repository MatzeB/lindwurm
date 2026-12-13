//! Plans for shuffles of vectors in XMM, YMM and ZMM registers (Python's
//! `x86/isel/shuffle_plan.py`).
//!
//! [`plan_shuffle`] takes the mask of a shuffle of two vectors `a` and `b` of 128, 256 or 512 bits
//! (indices below the lane count pick from `a`, the others from `b`, none for an undefined lane),
//! the lane width and the target's features, and returns the cheapest plan it finds out of the
//! steps of [`Plan`], or none.
//!
//! Most masks are one step. Compositions cover others, as in LLVM's x86 lowering
//! (`lowerShuffleAsLanePermuteAndShuffle()`, `lowerV4F64Shuffle()`,
//! `lowerShuffleAsDecomposedShuffleMerge()` and the rest): put the right halves together and
//! shuffle within them, shuffle within the halves and move qwords across them, shuffle each input
//! and blend, or blend and shuffle the result. Lanes also take the plans of the coarsest lanes
//! their mask moves together.
//!
//! For example, `<0, 8, 1, 9, 4, 12, 5, 13>` of two `<8 x i32>` is the step `punpckldq` of both,
//! and `<4, 12, 5, 13, 6, 14, 7, 15>` that step and its high counterpart's halves put together.
//!
//! Vector legalization asks for a plan to decide whether a shuffle stays in the register and what
//! it costs (`x86/vector_ymm.rs`); selection emits it (`emit_shuffle()` in
//! `x86/select/shuffle_plan.rs`).
use super::features::{
    Feature, FeatureAVX, FeatureAVX2, FeatureAVX512, FeatureBWI, FeatureSSE41, FeatureSSSE3,
    FeatureVBMI, FeatureVLX, Features,
};
use crate::hash::HashMap;
use std::cell::RefCell;
use std::rc::Rc;

/// The lane each lane of the result takes, below the lane count of the first input, from there on
/// of the second; none for an undefined lane.
pub type Mask = Vec<Option<u8>>;

/// The bits of a register, in parts of 128 bits from the lowest on.
pub type Words = [u128; 4];

const ZERO: Words = [0; 4];

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum Plan {
    /// Input `index`: 0 for `a`, 1 for `b`.
    Source(usize),
    /// `vperm2i128 first, second`: result half i is half `halves[i]` of the concatenation of
    /// `first` and `second` (0 to 3), or zero for none. It reads both: halves of one input are a
    /// `Permute` (`take_halves()`).
    Halves {
        first: Rc<Plan>,
        second: Rc<Plan>,
        halves: [Option<u8>; 2],
    },
    /// Lane i of the result is lane `lanes[i]` of `source`: `vpermq` by an immediate for qword
    /// lanes, within each 256 bits, `vpermd` by a vector of indices for the dwords of a YMM
    /// register.
    Permute {
        source: Rc<Plan>,
        width: u32,
        lanes: Mask,
    },
    /// Lane i of the result is lane `lanes[i]` of `first` and `second` together, or of `first`
    /// alone where there is no `second`: with AVX-512 by a vector of indices.
    Table {
        first: Rc<Plan>,
        second: Option<Rc<Plan>>,
        width: u32,
        lanes: Mask,
    },
    /// Lane 0 of `source`, of `width` bits, in every lane.
    Splat {
        source: Rc<Plan>,
        width: u32,
    },
    Step(Step),
}

/// One instruction `op` of `first` and `second`.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct Step {
    pub op: StepOp,
    pub first: Rc<Plan>,
    pub second: Rc<Plan>,
    pub immediate: u32,
    pub control: Words,
    /// The control of `second` in a `PshufbOr` (Python's `immediate` of it).
    pub second_control: Words,
}

/// The steps. Within each 128 bits, the same in all of them: `Pshufd` to `Pblendw`. Within each
/// 128 bits, but not the same: `Shufpd` to `Select`. The others go across them.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum StepOp {
    /// Of `first` alone, `immediate` as in x86.
    Pshufd,
    Shufps,
    /// Of `first` alone.
    Pshuflw,
    Pshufhw,
    /// `punpcklbw` to `punpcklqdq` by the lanes' width, and `punpckhbw` to `punpckhqdq`.
    PunpckLow(u32),
    PunpckHigh(u32),
    /// The bytes from `immediate` on of `first` (the upper part) and `second` (the lower one)
    /// together.
    Palignr,
    /// Words of `second` where `immediate` has a bit.
    Pblendw,
    Shufpd,
    /// Dwords of `second` where `immediate` has a bit.
    Blend,
    /// Dword lanes of `first` by their index in the vector `control`.
    Permilps,
    /// Bytes of `first` by their index in `control`, or zero.
    Pshufb,
    /// Three instructions: a `pshufb` of `first` by `control` and one of `second` by
    /// `second_control`, or-ed together.
    PshufbOr,
    /// The bits of `second` where `control` has them set.
    Select,
    /// Of XMM registers alone: a dword of `second` into `first`.
    Insertps,
    /// The dwords from `immediate` on of `first` (the upper part) and `second` together.
    Align,
    /// The lower two 128-bit lanes of a ZMM register from `first`, the upper two from `second`.
    Shuf128,
}

impl StepOp {
    /// Whether the step reads `first` alone.
    fn unary(self) -> bool {
        matches!(
            self,
            Self::Pshufd | Self::Pshuflw | Self::Pshufhw | Self::Permilps | Self::Pshufb
        )
    }

    /// The vectors the step reads from the constant pool.
    fn controls(self) -> u32 {
        match self {
            Self::Permilps | Self::Pshufb | Self::Select => 1,
            Self::PshufbOr => 2,
            _ => 0,
        }
    }
}

impl Step {
    fn plan(op: StepOp, first: &Rc<Plan>, second: &Rc<Plan>, immediate: u32) -> Plan {
        Self::with_controls(op, first, second, immediate, ZERO, ZERO)
    }

    fn with_controls(
        op: StepOp,
        first: &Rc<Plan>,
        second: &Rc<Plan>,
        immediate: u32,
        control: Words,
        second_control: Words,
    ) -> Plan {
        Plan::Step(Self {
            op,
            first: first.clone(),
            second: second.clone(),
            immediate,
            control,
            second_control,
        })
    }
}

/// What the instructions of the last step of `plan` read, one entry per register operand.
pub fn operands(plan: &Plan) -> impl Iterator<Item = &Rc<Plan>> {
    let (first, second) = match plan {
        Plan::Source(_) => (None, None),
        Plan::Permute { source, .. } | Plan::Splat { source, .. } => (Some(source), None),
        Plan::Table { first, second, .. } => (Some(first), second.as_ref()),
        Plan::Halves { first, second, .. } => (Some(first), Some(second)),
        Plan::Step(step) => (
            Some(&step.first),
            (!step.op.unary()).then_some(&step.second),
        ),
    };
    first.into_iter().chain(second)
}

/// The immediate of the `pshufd` that does the same as a step reading one register twice, or
/// none. Unlike the step, `pshufd` can read it from memory.
pub fn dword_permutation(step: &Step) -> Option<u32> {
    if step.op.unary() || step.first != step.second {
        return None;
    }
    let immediate = step.immediate;
    match step.op {
        StepOp::Shufps => Some(immediate),
        StepOp::Palignr if immediate.is_multiple_of(4) => {
            let first = immediate / 4;
            Some((0..4).map(|i| ((first + i) % 4) << (2 * i)).sum())
        }
        StepOp::PunpckLow(32) => Some(0b0101_0000),
        StepOp::PunpckHigh(32) => Some(0b1111_1010),
        StepOp::PunpckLow(64) => Some(0b0100_0100),
        StepOp::PunpckHigh(64) => Some(0b1110_1110),
        _ => None,
    }
}

/// The instructions `plan` takes, each value computed once.
pub fn cost(plan: &Plan) -> u32 {
    weight(plan, &mut Vec::new(), 1, 0)
}

/// What the cheapest plan is chosen by: an instruction counts two, a vector from the constant
/// pool one.
pub fn price(plan: &Plan) -> u32 {
    weight(plan, &mut Vec::new(), 2, 1)
}

fn weight<'a>(plan: &'a Plan, seen: &mut Vec<&'a Plan>, instruction: u32, constant: u32) -> u32 {
    if matches!(plan, Plan::Source(_)) || seen.contains(&plan) {
        return 0;
    }
    seen.push(plan);
    let mut own = instruction;
    match plan {
        Plan::Table { .. } | Plan::Permute { width: 32, .. } => own += constant,
        Plan::Step(step) => {
            own += constant * step.op.controls();
            if step.op == StepOp::PshufbOr {
                own += 2 * instruction;
            }
        }
        _ => {}
    }
    own + operands(plan)
        .map(|operand| weight(operand, seen, instruction, constant))
        .sum::<u32>()
}

/// The cheapest of the plans offered, the first of those that cost the same.
#[derive(Default)]
struct Best(Option<(u32, Plan)>);

impl Best {
    fn offer(&mut self, plan: Plan) {
        let price = price(&plan);
        if self.0.as_ref().is_none_or(|(best, _)| price < *best) {
            self.0 = Some((price, plan));
        }
    }

    fn below(&self, limit: u32) -> bool {
        self.0.as_ref().is_some_and(|(price, _)| *price < limit)
    }

    fn plan(self) -> Option<Plan> {
        self.0.map(|(_, plan)| plan)
    }
}

/// The features the steps depend on, in the order of `Target`'s bits.
const FEATURES: [Feature; 8] = [
    FeatureSSSE3,
    FeatureSSE41,
    FeatureAVX,
    FeatureAVX2,
    FeatureAVX512,
    FeatureVLX,
    FeatureBWI,
    FeatureVBMI,
];
const SSSE3: u8 = 1 << 0;
const SSE41: u8 = 1 << 1;
const AVX: u8 = 1 << 2;
const AVX2: u8 = 1 << 3;
const AVX512: u8 = 1 << 4;
const VLX: u8 = 1 << 5;
const BWI: u8 = 1 << 6;
const VBMI: u8 = 1 << 7;

/// What the features allow on registers of `bits` bits.
#[derive(Clone, Copy)]
struct Target {
    bits: u32,
    features: u8,
}

impl Target {
    fn has(self, feature: u8) -> bool {
        self.features & feature != 0
    }

    /// `feature` of AVX-512 in registers of this width.
    fn evex(self, feature: u8) -> bool {
        self.has(feature) && (self.bits == 512 || self.has(VLX))
    }

    /// `vpermt2*` and `vperm*` of `width`-bit lanes.
    fn table(self, width: u32) -> bool {
        self.evex(match width {
            8 => VBMI,
            16 => BWI,
            _ => AVX512,
        })
    }

    /// `vpshufb`, `vpalignr`, the unpacks of bytes and words.
    fn bytes(self) -> bool {
        self.bits < 512 || self.has(BWI)
    }

    /// `vpbroadcast*` of `width`-bit lanes.
    fn broadcasts(self, width: u32) -> bool {
        if self.bits == 512 {
            width >= 32 || self.has(BWI)
        } else {
            self.has(AVX2)
        }
    }
}

/// The plans found last, at most this many (Python's `lru_cache`).
const CACHED_PLANS: usize = 4096;

type PlanCache = HashMap<(Mask, u32, u8), Option<Plan>>;

thread_local! {
    static PLANS: RefCell<PlanCache> = RefCell::new(HashMap::default());
}

/// The cheapest plan for `mask` over two inputs of as many `width`-bit lanes, or none where none
/// of the steps fit. 256 bits need AVX2, 512 AVX-512F.
pub fn plan_shuffle(mask: &[Option<usize>], width: u32, features: &Features) -> Option<Plan> {
    let mask: Mask = mask.iter().map(|lane| lane.map(|l| l as u8)).collect();
    let features = FEATURES
        .iter()
        .enumerate()
        .map(|(bit, &feature)| u8::from(features.contains(feature)) << bit)
        .sum();
    let key = (mask, width, features);
    PLANS.with_borrow_mut(|plans| {
        if let Some(known) = plans.get(&key) {
            return known.clone();
        }
        if plans.len() >= CACHED_PLANS {
            plans.clear();
        }
        let plan = cheapest_plan(&key.0, width, features);
        plans.insert(key, plan.clone());
        plan
    })
}

fn cheapest_plan(mask: &[Option<u8>], width: u32, features: u8) -> Option<Plan> {
    let bits = mask.len() as u32 * width;
    assert!(matches!(bits, 128 | 256 | 512));
    let target = Target { bits, features };
    let mut best = Best::default();
    for coarse_width in [128, 64, 32, 16, 8] {
        if coarse_width < width || coarse_width >= bits {
            continue;
        }
        let Some(coarse) = coarsen(mask, width, coarse_width) else {
            continue;
        };
        if let Some(plan) = plan_lanes(&coarse, coarse_width, target) {
            best.offer(plan);
        }
        if best.below(3) {
            break;
        }
    }
    best.plan()
}

/// `mask` as one of `coarse`-bit lanes, where it moves groups of lanes that fill such a lane in
/// order.
fn coarsen(mask: &[Option<u8>], width: u32, coarse: u32) -> Option<Mask> {
    let group = (coarse / width) as usize;
    mask.chunks(group)
        .map(|chunk| {
            let Some(first) = chunk.iter().position(Option::is_some) else {
                return Some(None);
            };
            let base = usize::from(chunk[first]?).checked_sub(first)?;
            let in_order = chunk
                .iter()
                .enumerate()
                .all(|(i, lane)| lane.is_none_or(|lane| usize::from(lane) == base + i));
            (base.is_multiple_of(group) && in_order).then_some(Some((base / group) as u8))
        })
        .collect()
}

fn plan_lanes(mask: &[Option<u8>], width: u32, target: Target) -> Option<Plan> {
    let inputs = [Rc::new(Plan::Source(0)), Rc::new(Plan::Source(1))];
    let mut best = Best::default();
    direct_steps(mask, width, [&inputs[0], &inputs[1]], target, &mut best);
    // A composition takes two instructions at least.
    if !best.below(4) {
        compositions(mask, width, &inputs, target, &mut best);
    }
    best.plan()
}

/// The cheapest single step for `mask` over the `inputs`, the first of those that cost the same;
/// an input itself where the mask is it.
fn direct(mask: &[Option<u8>], width: u32, inputs: [&Rc<Plan>; 2], target: Target) -> Option<Plan> {
    let mut best = Best::default();
    direct_steps(mask, width, inputs, target, &mut best);
    best.plan()
}

/// Each defined lane of the mask with its place.
fn defined(mask: &[Option<u8>]) -> impl Iterator<Item = (usize, usize)> + '_ {
    mask.iter()
        .enumerate()
        .filter_map(|(i, lane)| lane.map(|lane| (i, usize::from(lane))))
}

/// The lane each lane of the mask reads, its own for an undefined one.
fn filled(mask: &[Option<u8>]) -> impl Iterator<Item = (usize, usize)> + '_ {
    mask.iter()
        .enumerate()
        .map(|(i, lane)| (i, lane.map_or(i, usize::from)))
}

/// Whether the mask reads the first input and whether the second.
fn sources(mask: &[Option<u8>]) -> [bool; 2] {
    let mut read = [false; 2];
    for (_, lane) in defined(mask) {
        read[lane / mask.len()] = true;
    }
    read
}

fn direct_steps(
    mask: &[Option<u8>],
    width: u32,
    inputs: [&Rc<Plan>; 2],
    target: Target,
    best: &mut Best,
) {
    let lanes = mask.len();
    let [mut x, y] = inputs;
    let read = sources(mask);
    let one = read != [true, true];
    let moved: Mask;
    let mut mask = mask;
    match read {
        [false, false] => return best.offer(Plan::Source(0)),
        [false, true] => {
            moved = mask
                .iter()
                .map(|lane| lane.map(|lane| lane - lanes as u8))
                .collect();
            mask = &moved;
            x = y;
        }
        _ => {}
    }
    if one && defined(mask).all(|(i, lane)| lane == i) {
        return best.offer(Plan::clone(x));
    }
    if width == 128 {
        return whole_lanes(mask, [x, y], best);
    }
    if let Some(blend) = blend(mask, width, [x, y], target) {
        best.offer(blend);
    }
    let part = 128 / width as usize;
    if one && defined(mask).all(|(_, lane)| lane == 0) && target.broadcasts(width) {
        best.offer(Plan::Splat {
            source: x.clone(),
            width,
        });
    }
    if defined(mask).all(|(i, lane)| lane % lanes / part == i / part) {
        in_lane(mask, width, [x, y], one, target, best);
    }
    if one && width >= 32 && target.bits == 256 {
        best.offer(Plan::Permute {
            source: x.clone(),
            width,
            lanes: mask.to_vec(),
        });
    }
    if width == 64
        && one
        && target.bits == 512
        && let Some(pattern) = repeated(mask, 4)
    {
        best.offer(Plan::Permute {
            source: x.clone(),
            width: 64,
            lanes: [0, 4]
                .iter()
                .flat_map(|quarter| pattern.iter().map(move |lane| lane.map(|l| quarter + l)))
                .collect(),
        });
    }
    if width >= 32
        && target.bits > 128
        && target.evex(AVX512)
        && let Some((upper, lower, amount)) = rotation(mask, one)
    {
        let inputs = [x, if one { x } else { y }];
        best.offer(Step::plan(
            StepOp::Align,
            inputs[upper],
            inputs[lower],
            amount as u32 * width / 32,
        ));
    }
    if target.table(width) && (target.bits > 128 || !one) {
        best.offer(Plan::Table {
            first: x.clone(),
            second: (!one).then(|| y.clone()),
            width,
            lanes: mask.to_vec(),
        });
    }
}

/// The pattern of `size` lanes that every group of them repeats, as indices into the group of the
/// first input, or from `size` on of the second; none where they differ or a lane leaves its
/// group.
fn repeated(mask: &[Option<u8>], size: usize) -> Option<Mask> {
    let lanes = mask.len();
    let mut pattern: Mask = vec![None; size];
    for (i, lane) in defined(mask) {
        if lane % lanes / size != i / size {
            return None;
        }
        let choice = (lane % lanes % size + if lane >= lanes { size } else { 0 }) as u8;
        let known = &mut pattern[i % size];
        if known.is_some_and(|known| known != choice) {
            return None;
        }
        *known = Some(choice);
    }
    Some(pattern)
}

/// The upper input, the lower one and the shift where `mask` is the lanes from the shift on of
/// the lower input and then those of the upper one, of one input rotated where `one` is set.
fn rotation(mask: &[Option<u8>], one: bool) -> Option<(usize, usize, usize)> {
    let size = mask.len();
    let shift_of = |(i, lane): (usize, usize)| (lane % size + size - i) % size;
    let shift = defined(mask).map(shift_of).next()?;
    if shift == 0 || defined(mask).any(|lane| shift_of(lane) != shift) {
        return None;
    }
    let orders: &[(usize, usize)] = if one { &[(0, 0)] } else { &[(1, 0), (0, 1)] };
    orders
        .iter()
        .find(|&&(upper, lower)| {
            defined(mask)
                .all(|(i, lane)| lane / size == if i + shift < size { lower } else { upper })
        })
        .map(|&(upper, lower)| (upper, lower, shift))
}

/// 128-bit lanes: `vperm2i128`, or of ZMM registers `vshufi64x2`.
fn whole_lanes(mask: &[Option<u8>], inputs: [&Rc<Plan>; 2], best: &mut Best) {
    if let &[low, high] = mask {
        return best.offer(take_halves(inputs, [low, high]));
    }
    if mask.len() != 4 {
        return;
    }
    let mut halves = [None; 2];
    for (i, lane) in defined(mask) {
        let half = &mut halves[i / 2];
        if half.is_some_and(|half| half != lane / 4) {
            return;
        }
        *half = Some(lane / 4);
    }
    let first = halves[0].or(halves[1]).expect("a defined lane");
    let second = halves[1].unwrap_or(first);
    let immediate = filled(mask)
        .map(|(i, lane)| (lane as u32 % 4) << (2 * i))
        .sum();
    best.offer(Step::plan(
        StepOp::Shuf128,
        inputs[first],
        inputs[second],
        immediate,
    ));
}

/// The bits of `width`-bit lane `i` set.
fn set_lane(words: &mut Words, i: usize, width: u32) {
    let bit = i as u32 * width;
    let ones = if width == 128 {
        u128::MAX
    } else {
        (1 << width) - 1
    };
    words[bit as usize / 128] |= ones << (bit % 128);
}

/// Every lane in its place, of either input.
fn blend(mask: &[Option<u8>], width: u32, [x, y]: [&Rc<Plan>; 2], target: Target) -> Option<Plan> {
    let lanes = mask.len();
    if defined(mask).any(|(i, lane)| lane % lanes != i) {
        return None;
    }
    let group_bits = |group: u32, i: usize| ((1u32 << group) - 1) << (i as u32 * group);
    if width >= 32 && target.bits <= 256 && target.has(AVX2) {
        let immediate = defined(mask)
            .filter(|&(_, lane)| lane >= lanes)
            .map(|(i, _)| group_bits(width / 32, i))
            .sum();
        return Some(Step::plan(StepOp::Blend, x, y, immediate));
    }
    if target.bits <= 256
        && width >= 16
        && target.has(SSE41)
        && let Some(pattern) = repeated(mask, 128 / width as usize)
    {
        let immediate = defined(&pattern)
            .filter(|&(_, lane)| lane >= pattern.len())
            .map(|(i, _)| group_bits(width / 16, i))
            .sum();
        return Some(Step::plan(StepOp::Pblendw, x, y, immediate));
    }
    if target.evex(AVX512) || (target.bits <= 256 && target.has(AVX2)) {
        let mut control = ZERO;
        for (i, _) in defined(mask).filter(|&(_, lane)| lane >= lanes) {
            set_lane(&mut control, i, width);
        }
        return Some(Step::with_controls(StepOp::Select, x, y, 0, control, ZERO));
    }
    None
}

/// The orders two operands take the inputs in.
fn orders(one: bool) -> &'static [[usize; 2]] {
    if one { &[[0, 0]] } else { &[[0, 1], [1, 0]] }
}

/// The steps that keep every lane in its 128 bits.
fn in_lane(
    mask: &[Option<u8>],
    width: u32,
    [x, y]: [&Rc<Plan>; 2],
    one: bool,
    target: Target,
    best: &mut Best,
) {
    let lanes = mask.len();
    let part = 128 / width as usize;
    let inputs = [x, if one { x } else { y }];
    if width == 64 {
        qword_unpacks(mask, inputs, one, best);
        if one && let Some(pair) = repeated(mask, 2) {
            let dwords = filled(&pair)
                .flat_map(|(i, lane)| {
                    [0, 1].map(|k| (2 * lane as u32 + k) << (2 * (2 * i as u32 + k)))
                })
                .sum();
            best.offer(Step::plan(StepOp::Pshufd, x, x, dwords));
        }
        for &order in orders(one) {
            if defined(mask).all(|(i, lane)| lane / lanes == order[i % 2]) {
                let immediate = filled(mask).map(|(i, lane)| (lane as u32 % 2) << i).sum();
                best.offer(Step::plan(
                    StepOp::Shufpd,
                    inputs[order[0]],
                    inputs[order[1]],
                    immediate,
                ));
            }
        }
        return;
    }
    if let Some(pattern) = repeated(mask, part) {
        repeated_steps(&pattern, width, inputs, one, target, best);
    }
    if width == 32 && one && target.has(AVX) {
        let mut control = ZERO;
        for (i, lane) in filled(mask) {
            control[i / 4] |= (lane as u128 % 4) << (32 * (i % 4));
        }
        best.offer(Step::with_controls(
            StepOp::Permilps,
            x,
            x,
            0,
            control,
            ZERO,
        ));
    }
    if !target.bytes() || !target.has(SSSE3) {
        return;
    }
    let mut controls = [ZERO; 2];
    let group = width as usize / 8;
    for (i, lane) in mask.iter().enumerate() {
        for byte in 0..group {
            let position = i * group + byte;
            for (index, control) in controls.iter_mut().enumerate() {
                let selector = match lane.map(usize::from) {
                    Some(lane) if lane / lanes == index => lane % part * group + byte,
                    _ => 0x80,
                };
                control[position / 16] |= (selector as u128) << (8 * (position % 16));
            }
        }
    }
    best.offer(if one {
        Step::with_controls(StepOp::Pshufb, x, x, 0, controls[0], ZERO)
    } else {
        Step::with_controls(StepOp::PshufbOr, x, y, 0, controls[0], controls[1])
    });
}

fn qword_unpacks(mask: &[Option<u8>], inputs: [&Rc<Plan>; 2], one: bool, best: &mut Best) {
    for &order in orders(one) {
        for (op, odd) in [(StepOp::PunpckLow(64), 0), (StepOp::PunpckHigh(64), 1)] {
            if defined(mask).all(|(i, lane)| (lane / mask.len(), lane % 2) == (order[i % 2], odd)) {
                best.offer(Step::plan(op, inputs[order[0]], inputs[order[1]], 0));
            }
        }
    }
}

/// `insertps` of one dword into a vector otherwise in place.
fn insertion(mask: &[Option<u8>], inputs: [&Rc<Plan>; 2], one: bool, best: &mut Best) {
    for kept in 0..if one { 1 } else { 2 } {
        let mut moved = defined(mask).filter(|&(i, lane)| lane != 4 * kept + i);
        if let (Some((place, lane)), None) = (moved.next(), moved.next()) {
            best.offer(Step::plan(
                StepOp::Insertps,
                inputs[kept],
                inputs[lane / 4],
                ((lane % 4) << 6 | place << 4) as u32,
            ));
        }
    }
}

/// The steps that do the same in each 128 bits, by an immediate or none; `pattern` is that of one
/// of them (`repeated()`).
fn repeated_steps(
    pattern: &[Option<u8>],
    width: u32,
    inputs: [&Rc<Plan>; 2],
    one: bool,
    target: Target,
    best: &mut Best,
) {
    let part = pattern.len();
    if width == 32 {
        let immediate = dword_immediate(pattern);
        if one {
            best.offer(Step::plan(StepOp::Pshufd, inputs[0], inputs[0], immediate));
        } else {
            for &order in orders(false) {
                if defined(pattern).all(|(i, lane)| lane / 4 == order[i / 2]) {
                    best.offer(Step::plan(
                        StepOp::Shufps,
                        inputs[order[0]],
                        inputs[order[1]],
                        immediate,
                    ));
                }
            }
        }
        if target.bits == 128 && target.has(SSE41) {
            insertion(pattern, inputs, one, best);
        }
    }
    if width < 32 && !target.bytes() {
        return;
    }
    for &order in orders(one) {
        for (op, base) in [
            (StepOp::PunpckLow(width), 0),
            (StepOp::PunpckHigh(width), part / 2),
        ] {
            if defined(pattern).all(|(i, lane)| lane == order[i % 2] * part + base + i / 2) {
                best.offer(Step::plan(op, inputs[order[0]], inputs[order[1]], 0));
            }
        }
    }
    if width == 16 && one {
        // Before `palignr`, whose first operand SSE ties to the result.
        for (op, start) in [(StepOp::Pshuflw, 0), (StepOp::Pshufhw, 4)] {
            let words = start..start + 4;
            if defined(pattern).all(|(i, lane)| {
                if words.contains(&i) {
                    words.contains(&lane)
                } else {
                    lane == i
                }
            }) {
                let immediate = dword_immediate(&pattern[words]);
                best.offer(Step::plan(op, inputs[0], inputs[0], immediate));
            }
        }
    }
    if target.has(SSSE3)
        && target.bytes()
        && let Some((upper, lower, amount)) = rotation(pattern, one)
    {
        best.offer(Step::plan(
            StepOp::Palignr,
            inputs[upper],
            inputs[lower],
            amount as u32 * width / 8,
        ));
    }
}

fn dword_immediate(lanes: &[Option<u8>]) -> u32 {
    filled(lanes)
        .map(|(i, lane)| (lane as u32 % 4) << (2 * i))
        .sum()
}

fn compositions(
    mask: &[Option<u8>],
    width: u32,
    inputs: &[Rc<Plan>; 2],
    target: Target,
    best: &mut Best,
) {
    if width == 128 {
        return;
    }
    let two = sources(mask) == [true, true];
    if target.bits == 256 {
        halves_then_in_lane(mask, width, inputs, target, best);
        in_lane_then_qwords(mask, width, inputs, target, best);
    }
    if target.bits == 512 && width < 32 && target.bytes() {
        wide_rotation(mask, width, two, inputs, best);
        blocks_then_in_lane(mask, width, inputs, target, best);
        in_lane_then_table(mask, width, inputs, target, best);
    }
    if two {
        shuffles_and_blend(mask, width, inputs, target, best);
        blend_and_shuffle(mask, width, inputs, target, best);
        if width == 32
            && let Some(pattern) = repeated(mask, 4)
        {
            two_shufps(&pattern, inputs, best);
        }
    }
    if width == 8 && target.table(16) {
        best.offer(words_then_bytes(mask, inputs, target));
    }
}

/// A rotation of bytes or words over the ZMM register: `valignq` by whole 128-bit lanes, and
/// `vpalignr` of the registers of two such steps.
fn wide_rotation(
    mask: &[Option<u8>],
    width: u32,
    two: bool,
    inputs: &[Rc<Plan>; 2],
    best: &mut Best,
) {
    let lanes = mask.len();
    let found = if two {
        rotation(mask, false)
    } else {
        // Both parts from the one input read.
        let base = usize::from(sources(mask)[1]);
        let mask: Mask = mask
            .iter()
            .map(|lane| lane.map(|lane| lane % lanes as u8))
            .collect();
        rotation(&mask, true).map(|(upper, lower, shift)| (upper + base, lower + base, shift))
    };
    let Some((upper, lower, shift)) = found else {
        return;
    };
    let bytes = shift as u32 * width / 8;
    let (blocks, rest) = (bytes / 16, bytes % 16);
    let register = |block: u32| match block {
        0 => inputs[lower].clone(),
        4 => inputs[upper].clone(),
        _ => Rc::new(Step::plan(
            StepOp::Align,
            &inputs[upper],
            &inputs[lower],
            4 * block,
        )),
    };
    best.offer(Step::plan(
        StepOp::Palignr,
        &register(blocks + 1),
        &register(blocks),
        rest,
    ));
}

/// Every way to take one of each of the `options`, the last varying fastest.
fn for_each_choice<T: Copy>(options: &[Vec<T>], mut visit: impl FnMut(&[T])) {
    let mut at = vec![0; options.len()];
    let mut chosen: Vec<T> = options.iter().map(|choices| choices[0]).collect();
    loop {
        visit(&chosen);
        let Some(k) = (0..options.len())
            .rev()
            .find(|&k| at[k] + 1 < options[k].len())
        else {
            return;
        };
        at[k] += 1;
        at[k + 1..].fill(0);
        for k in k..options.len() {
            chosen[k] = options[k][at[k]];
        }
    }
}

/// The 128-bit lanes of one or two registers that each such lane of the result reads put in place
/// by `vshufi64x2`, and a step within them.
fn blocks_then_in_lane(
    mask: &[Option<u8>],
    width: u32,
    inputs: &[Rc<Plan>; 2],
    target: Target,
    best: &mut Best,
) {
    let lanes = mask.len();
    let part = 128 / width as usize;
    let mut options: Vec<Vec<[Option<u8>; 2]>> = Vec::new();
    for chunk in mask.chunks(part) {
        let mut used: Vec<u8> = Vec::new();
        for (_, lane) in defined(chunk) {
            let block = (lane / part) as u8;
            if !used.contains(&block) {
                used.push(block);
            }
        }
        if used.len() > 2 {
            return;
        }
        let (low, high) = (used.first().copied(), used.get(1).copied());
        options.push(if low.is_none() {
            vec![[low, high]]
        } else {
            vec![[low, high], [high, low]]
        });
    }
    for_each_choice(&options, |order| {
        let node = |k: usize| {
            let blocks: Mask = order.iter().map(|pair| pair[k]).collect();
            direct(&blocks, 128, [&inputs[0], &inputs[1]], target).map(Rc::new)
        };
        let Some(first) = node(0) else { return };
        let Some(second) = node(1) else { return };
        let relative: Mask = mask
            .iter()
            .enumerate()
            .map(|(i, lane)| {
                let lane = usize::from((*lane)?);
                let from_second = order[i / part][0] != Some((lane / part) as u8);
                let place = i / part * part + lane % part;
                Some((place + if from_second { lanes } else { 0 }) as u8)
            })
            .collect();
        if let Some(step) = direct(&relative, width, [&first, &second], target)
            && !matches!(step, Plan::Source(_))
        {
            best.offer(step);
        }
    });
}

/// Each input shuffled within its 128-bit lanes so that every qword of the result is a qword of
/// one of them, and those put in place.
fn in_lane_then_table(
    mask: &[Option<u8>],
    width: u32,
    inputs: &[Rc<Plan>; 2],
    target: Target,
    best: &mut Best,
) {
    let lanes = mask.len();
    let part = 128 / width as usize;
    let group = 64 / width as usize;
    let mut inner: [Mask; 2] = [vec![None; lanes], vec![None; lanes]];
    // The chunks each 128-bit lane of the inputs gives, at most two.
    let mut taken: [Vec<&[Option<u8>]>; 8] = Default::default();
    let mut places: Mask = Vec::new();
    for chunk in mask.chunks(group) {
        let Some((_, first)) = defined(chunk).next() else {
            places.push(None);
            continue;
        };
        let block = first / part;
        if defined(chunk).any(|(_, lane)| lane / part != block) {
            return;
        }
        let chunks = &mut taken[block];
        let slot = match chunks.iter().position(|known| *known == chunk) {
            Some(slot) => slot,
            None if chunks.len() == 2 => return,
            None => {
                chunks.push(chunk);
                chunks.len() - 1
            }
        };
        places.push(Some((2 * block + slot) as u8));
        let start = block * part + slot * group;
        for (i, lane) in chunk.iter().enumerate() {
            inner[start / lanes][start % lanes + i] = lane.map(|lane| lane % lanes as u8);
        }
    }
    let step = |k: usize| direct(&inner[k], width, [&inputs[k]; 2], target).map(Rc::new);
    let (Some(first), Some(second)) = (step(0), step(1)) else {
        return;
    };
    if let Some(outer) = direct(&places, 64, [&first, &second], target)
        && !matches!(outer, Plan::Source(_))
    {
        best.offer(outer);
    }
}

/// The input whose halves `halves` are, or a `vperm2i128` of both; an undefined half takes
/// whatever makes it an input.
fn half_node(inputs: &[Rc<Plan>; 2], halves: [Option<u8>; 2]) -> Rc<Plan> {
    let [low, high] = halves;
    for index in [0, 1] {
        let half = 2 * index as u8;
        if low.is_none_or(|low| low == half) && high.is_none_or(|high| high == half + 1) {
            return inputs[index].clone();
        }
    }
    Rc::new(take_halves([&inputs[0], &inputs[1]], halves))
}

/// Each half of the result from a half of the first input (0, 1) or the second (2, 3).
fn take_halves([x, y]: [&Rc<Plan>; 2], halves: [Option<u8>; 2]) -> Plan {
    let uses = |input: u8| halves.iter().flatten().any(|half| half / 2 == input);
    if uses(0) && uses(1) {
        return Plan::Halves {
            first: x.clone(),
            second: y.clone(),
            halves,
        };
    }
    Plan::Permute {
        source: if uses(1) { y } else { x }.clone(),
        width: 64,
        lanes: halves
            .iter()
            .flat_map(|half| [0, 1].map(|k| half.map(|half| half % 2 * 2 + k)))
            .collect(),
    }
}

/// Plans that put the input halves each result half reads into two registers by `vperm2i128`, and
/// then shuffle within the halves.
fn halves_then_in_lane(
    mask: &[Option<u8>],
    width: u32,
    inputs: &[Rc<Plan>; 2],
    target: Target,
    best: &mut Best,
) {
    let lanes = mask.len();
    let half = lanes / 2;
    let mut options: Vec<Vec<[Option<u8>; 2]>> = Vec::new();
    for chunk in mask.chunks(half) {
        let mut used: Vec<u8> = Vec::new();
        for (_, lane) in defined(chunk) {
            let source_half = (lane / half) as u8;
            if !used.contains(&source_half) {
                used.push(source_half);
            }
        }
        options.push(match used[..] {
            [] => vec![[None, None]],
            [only] => vec![[Some(only), None], [None, Some(only)]],
            [first, second] => {
                let (first, second) = (Some(first), Some(second));
                vec![[first, second], [second, first]]
            }
            _ => return,
        });
    }
    for_each_choice(&options, |order| {
        let [low, high] = [order[0], order[1]];
        let first = half_node(inputs, [low[0], high[0]]);
        let second = half_node(inputs, [low[1], high[1]]);
        let relative: Mask = mask
            .iter()
            .enumerate()
            .map(|(i, lane)| {
                let lane = usize::from((*lane)?);
                let from_first = order[i / half][0] == Some((lane / half) as u8);
                let place = i / half * half + lane % half;
                Some((place + if from_first { 0 } else { lanes }) as u8)
            })
            .collect();
        if let Some(step) = direct(&relative, width, [&first, &second], target)
            && !matches!(step, Plan::Source(_))
        {
            best.offer(step);
        }
    });
}

/// Plans that shuffle within the halves first, so that each qword of the result is a qword of
/// that shuffle, and then put the qwords in place with `vpermq`.
fn in_lane_then_qwords(
    mask: &[Option<u8>],
    width: u32,
    inputs: &[Rc<Plan>; 2],
    target: Target,
    best: &mut Best,
) {
    let lanes = mask.len();
    let half = lanes / 2;
    let group = 64 / width as usize;
    let mut options: Vec<Vec<Option<u8>>> = Vec::new();
    for chunk in mask.chunks(group) {
        let Some((_, first)) = defined(chunk).next() else {
            options.push(vec![None]);
            continue;
        };
        let position = first % lanes / half;
        if defined(chunk).any(|(_, lane)| lane % lanes / half != position) {
            return;
        }
        let slot = 2 * position as u8;
        options.push(vec![Some(slot), Some(slot + 1)]);
    }
    for_each_choice(&options, |slots| {
        if defined(slots).all(|(k, slot)| slot == k) {
            return; // In place: a shuffle within the halves alone.
        }
        let mut inner: Mask = vec![None; lanes];
        for (k, slot) in defined(slots) {
            for (i, lane) in defined(&mask[k * group..(k + 1) * group]) {
                let known = &mut inner[slot * group + i];
                if known.is_some_and(|known| usize::from(known) != lane) {
                    return;
                }
                *known = Some(lane as u8);
            }
        }
        // Each lane of the inner shuffle stays at its own position in its half: an index into `a`
        // or `b` of the same half.
        let relative: Mask = inner
            .iter()
            .enumerate()
            .map(|(place, lane)| {
                let lane = usize::from((*lane)?);
                let offset = place / half * half + lane % half;
                Some((offset + if lane >= lanes { lanes } else { 0 }) as u8)
            })
            .collect();
        if let Some(step) = direct(&relative, width, [&inputs[0], &inputs[1]], target) {
            best.offer(Plan::Permute {
                source: Rc::new(step),
                width: 64,
                lanes: slots.to_vec(),
            });
        }
    });
}

/// Each input shuffled into place, and the two blended.
fn shuffles_and_blend(
    mask: &[Option<u8>],
    width: u32,
    inputs: &[Rc<Plan>; 2],
    target: Target,
    best: &mut Best,
) {
    let lanes = mask.len();
    let shuffled = |index: usize| {
        let own: Mask = mask
            .iter()
            .map(|lane| lane.filter(|&lane| usize::from(lane) / lanes == index))
            .collect();
        // Bytes and words that leave their half take more than one step.
        if width < 32 {
            plan_lanes(&own, width, target)
        } else {
            direct(&own, width, [&inputs[0], &inputs[1]], target)
        }
        .map(Rc::new)
    };
    let Some(first) = shuffled(0) else { return };
    let Some(second) = shuffled(1) else { return };
    let in_place: Mask = mask
        .iter()
        .enumerate()
        .map(|(i, lane)| lane.map(|lane| (i + usize::from(lane) / lanes * lanes) as u8))
        .collect();
    if let Some(blend) = blend(&in_place, width, [&first, &second], target) {
        best.offer(blend);
    }
}

/// The inputs blended, where no place of both is read, and the result shuffled.
fn blend_and_shuffle(
    mask: &[Option<u8>],
    width: u32,
    inputs: &[Rc<Plan>; 2],
    target: Target,
    best: &mut Best,
) {
    let lanes = mask.len();
    let mut places: Mask = vec![None; lanes];
    for (_, lane) in defined(mask) {
        let known = &mut places[lane % lanes];
        if known.is_some_and(|known| usize::from(known) != lane) {
            return;
        }
        *known = Some(lane as u8);
    }
    let Some(blend) = blend(&places, width, [&inputs[0], &inputs[1]], target) else {
        return;
    };
    let blend = Rc::new(blend);
    let one: Mask = mask
        .iter()
        .map(|lane| lane.map(|lane| lane % lanes as u8))
        .collect();
    if let Some(shuffled) = direct(&one, width, [&blend; 2], target) {
        best.offer(shuffled);
    }
}

/// Four dwords of two inputs, the same in each 128 bits, by two steps: up to two lanes of each by
/// `shufps`, put in place by `pshufd`; or as LLVM's `lowerShuffleWithSHUFPS()`, where one half of
/// the result takes lanes of both inputs and the other half those of one, a `shufps` for the lanes
/// of the mixed half, and one of it and the other's input.
fn two_shufps(pattern: &[Option<u8>], inputs: &[Rc<Plan>; 2], best: &mut Best) {
    let reads = [0, 1].map(|input| {
        let mut lanes: Vec<u8> = Vec::new();
        for lane in pattern.iter().flatten() {
            if lane / 4 == input && !lanes.contains(lane) {
                lanes.push(*lane);
            }
        }
        lanes
    });
    if reads.iter().all(|lanes| lanes.len() <= 2) {
        let picked: Mask = reads
            .iter()
            .flat_map(|lanes| [0, 1].map(|k| Some(lanes[k % lanes.len()])))
            .collect();
        let immediate = dword_immediate(&picked);
        let both = Rc::new(Step::plan(
            StepOp::Shufps,
            &inputs[0],
            &inputs[1],
            immediate,
        ));
        let placed: Mask = pattern
            .iter()
            .map(|lane| {
                let lane = *lane;
                lane.and_then(|_| picked.iter().position(|&pick| pick == lane))
                    .map(|place| place as u8)
            })
            .collect();
        best.offer(Step::plan(
            StepOp::Pshufd,
            &both,
            &both,
            dword_immediate(&placed),
        ));
        return;
    }
    let halves = [&pattern[..2], &pattern[2..]];
    for mixed in [0, 1] {
        let other = halves[1 - mixed];
        let Some((_, pure)) = defined(other).next() else {
            continue;
        };
        let index = pure / 4;
        let &[Some(low), Some(high)] = halves[mixed] else {
            continue;
        };
        if defined(other).any(|(_, lane)| lane / 4 != index) || low / 4 == high / 4 {
            continue;
        }
        let pair = Rc::new(Step::plan(
            StepOp::Shufps,
            &inputs[usize::from(low / 4)],
            &inputs[usize::from(high / 4)],
            dword_immediate(&[Some(low), Some(low), Some(high), Some(high)]),
        ));
        best.offer(if mixed == 1 {
            let immediate = dword_immediate(&[other[0], other[1], Some(0), Some(2)]);
            Step::plan(StepOp::Shufps, &inputs[index], &pair, immediate)
        } else {
            let immediate = dword_immediate(&[Some(0), Some(2), other[0], other[1]]);
            Step::plan(StepOp::Shufps, &pair, &inputs[index], immediate)
        });
    }
}

/// Any shuffle of bytes without `vpermb`: the words that hold the even bytes of the result put in
/// their places (`vpermw`, `vpermt2w`), those that hold the odd ones in another register, and from
/// both the right byte of each word.
fn words_then_bytes(mask: &[Option<u8>], inputs: &[Rc<Plan>; 2], target: Target) -> Plan {
    let mut controls = [ZERO; 2];
    let words = [0, 1].map(|index| {
        let mut places: Mask = Vec::new();
        for (word, pair) in mask.chunks(2).enumerate() {
            let lane = pair[index];
            places.push(lane.map(|lane| lane / 2));
            for byte in [0, 1] {
                let position = 2 * word + byte;
                let selector = match lane {
                    Some(lane) if byte == index => 2 * word % 16 + usize::from(lane) % 2,
                    _ => 0x80,
                };
                controls[index][position / 16] |= (selector as u128) << (8 * (position % 16));
            }
        }
        let plan = direct(&places, 16, [&inputs[0], &inputs[1]], target);
        Rc::new(plan.expect("a shuffle of words"))
    });
    Step::with_controls(
        StepOp::PshufbOr,
        &words[0],
        &words[1],
        0,
        controls[0],
        controls[1],
    )
}

/// The lane of the first input, `lanes` lanes of `width` bits and at most 128 bits in all, that a
/// shuffle repeats in all lanes: lane 0, which `vpbroadcast` takes from the XMM register, or
/// another one, which a shuffle or byte shift moves down first, or `vpermq` repeats.
pub fn lane_splat(mask: &[Option<usize>], width: u32, lanes: u64) -> Option<usize> {
    let mut used = mask.iter().flatten().copied();
    let lane = used.next()?;
    if used.any(|other| other != lane) || u64::from(width) * lanes > 128 {
        return None;
    }
    ((lane as u64) < lanes).then_some(lane)
}

/// The plans compute their masks: each runs on labelled bytes with the semantics of the
/// instructions selection emits for its steps (Python's `test/unit/test_shuffle_plan.py`).
#[cfg(test)]
mod tests {
    use super::*;

    const ZERO: u16 = u16::MAX;

    const SSE2: &[Feature] = &[];
    const ALL_SSSE3: &[Feature] = &[FeatureSSSE3];
    const ALL_SSE41: &[Feature] = &[FeatureSSSE3, FeatureSSE41];
    const ALL_AVX2: &[Feature] = &[FeatureSSSE3, FeatureSSE41, FeatureAVX, FeatureAVX2];
    const AVX512F: &[Feature] = &[
        FeatureSSSE3,
        FeatureSSE41,
        FeatureAVX,
        FeatureAVX2,
        FeatureAVX512,
    ];
    const SKX: &[Feature] = &[
        FeatureSSSE3,
        FeatureSSE41,
        FeatureAVX,
        FeatureAVX2,
        FeatureAVX512,
        FeatureVLX,
        FeatureBWI,
    ];
    const ICX: &[Feature] = &[
        FeatureSSSE3,
        FeatureSSE41,
        FeatureAVX,
        FeatureAVX2,
        FeatureAVX512,
        FeatureVLX,
        FeatureBWI,
        FeatureVBMI,
    ];

    /// A xorshift generator.
    struct Random(u64);

    impl Random {
        fn below(&mut self, limit: usize) -> usize {
            self.0 ^= self.0 << 13;
            self.0 ^= self.0 >> 7;
            self.0 ^= self.0 << 17;
            (self.0 >> 16) as usize % limit
        }
        fn chance(&mut self, percent: usize) -> bool {
            self.below(100) < percent
        }
    }

    /// The lanes of `size` bytes `lanes` names, lane 0 for an undefined one, which may hold
    /// anything.
    fn pick(value: &[u16], size: usize, lanes: &[Option<u8>]) -> Vec<u16> {
        lanes
            .iter()
            .flat_map(|lane| {
                let start = usize::from(lane.unwrap_or(0)) * size;
                value[start..start + size].iter().copied()
            })
            .collect()
    }

    fn picks(immediate: u32) -> [Option<u8>; 4] {
        [0, 1, 2, 3].map(|k| Some((immediate >> (2 * k) & 3) as u8))
    }

    fn pshufb(value: &[u16], control: &Words) -> Vec<u16> {
        (0..value.len())
            .map(|i| {
                let selector = (control[i / 16] >> (8 * (i % 16)) & 0xFF) as usize;
                if selector & 0x80 != 0 {
                    ZERO
                } else {
                    value[i / 16 * 16 + (selector & 15)]
                }
            })
            .collect()
    }

    /// Lane by lane of `size` bytes, that of `y` where `second` says.
    fn merge(x: &[u16], y: &[u16], size: usize, second: impl Fn(usize) -> bool) -> Vec<u16> {
        (0..x.len())
            .map(|i| if second(i / size) { y[i] } else { x[i] })
            .collect()
    }

    /// A step on 128 bits of each register.
    fn in_part(op: StepOp, x: &[u16], y: &[u16], immediate: u32) -> Vec<u16> {
        let lanes = picks(immediate);
        let unpack = |width: u32, start: usize| {
            let size = width as usize / 8;
            (start..start + 8)
                .step_by(size)
                .flat_map(|at| [&x[at..at + size], &y[at..at + size]].concat())
                .collect()
        };
        match op {
            StepOp::Pshufd => pick(x, 4, &lanes),
            StepOp::Shufps => [pick(x, 4, &lanes[..2]), pick(y, 4, &lanes[2..])].concat(),
            StepOp::Pshuflw => [pick(x, 2, &lanes), x[8..].to_vec()].concat(),
            StepOp::Pshufhw => [x[..8].to_vec(), pick(&x[8..], 2, &lanes)].concat(),
            StepOp::Palignr => [y, x].concat()[immediate as usize..][..16].to_vec(),
            StepOp::Pblendw => merge(x, y, 2, |word| immediate >> word & 1 == 1),
            StepOp::Insertps => {
                let (place, lane) = (immediate >> 4 & 3, immediate >> 6);
                let mut result = x.to_vec();
                result[4 * place as usize..][..4].copy_from_slice(&y[4 * lane as usize..][..4]);
                result
            }
            StepOp::PunpckLow(width) => unpack(width, 0),
            StepOp::PunpckHigh(width) => unpack(width, 8),
            _ => unreachable!("not the same in each 128 bits"),
        }
    }

    fn run(plan: &Plan, inputs: [&[u16]; 2]) -> Vec<u16> {
        let step = match plan {
            Plan::Source(index) => return inputs[*index].to_vec(),
            Plan::Halves {
                first,
                second,
                halves,
            } => {
                let both = [run(first, inputs), run(second, inputs)].concat();
                return halves
                    .iter()
                    .flat_map(|half| match half {
                        None => vec![ZERO; 16],
                        Some(half) => both[16 * usize::from(*half)..][..16].to_vec(),
                    })
                    .collect();
            }
            Plan::Permute {
                source,
                width,
                lanes,
            } => {
                if *width == 64 {
                    // The immediate is the same for each 256 bits.
                    for (low, high) in lanes.iter().zip(lanes.iter().skip(4)) {
                        assert_eq!(low.map(|low| low + 4), *high);
                    }
                }
                return pick(&run(source, inputs), *width as usize / 8, lanes);
            }
            Plan::Table {
                first,
                second,
                width,
                lanes,
            } => {
                let mut source = run(first, inputs);
                if let Some(second) = second {
                    source.extend(run(second, inputs));
                }
                return pick(&source, *width as usize / 8, lanes);
            }
            Plan::Splat { source, width } => {
                let source = run(source, inputs);
                let size = *width as usize / 8;
                return source[..size].repeat(source.len() / size);
            }
            Plan::Step(step) => step,
        };
        let (x, y) = (run(&step.first, inputs), run(&step.second, inputs));
        let immediate = step.immediate;
        match step.op {
            StepOp::Pshufb => pshufb(&x, &step.control),
            StepOp::PshufbOr => {
                // An or: each byte is a zero in one of the two.
                let (x, y) = (pshufb(&x, &step.control), pshufb(&y, &step.second_control));
                x.iter()
                    .zip(&y)
                    .map(|(&x, &y)| {
                        assert!(x == ZERO || y == ZERO);
                        x.min(y)
                    })
                    .collect()
            }
            StepOp::Select => merge(&x, &y, 1, |byte| {
                let bits = step.control[byte / 16] >> (8 * (byte % 16)) & 0xFF;
                assert!(bits == 0 || bits == 0xFF);
                bits != 0
            }),
            StepOp::Permilps => {
                let lanes: Mask = (0..x.len() / 4)
                    .map(|i| {
                        let lane = step.control[i / 4] >> (32 * (i % 4)) & 3;
                        Some((i / 4 * 4) as u8 + lane as u8)
                    })
                    .collect();
                pick(&x, 4, &lanes)
            }
            StepOp::Blend => merge(&x, &y, 4, |dword| immediate >> dword & 1 == 1),
            StepOp::Align => [&y[..], &x].concat()[4 * immediate as usize..][..x.len()].to_vec(),
            StepOp::Shuf128 => {
                let lanes = picks(immediate);
                [pick(&x, 16, &lanes[..2]), pick(&y, 16, &lanes[2..])].concat()
            }
            StepOp::Shufpd => (0..x.len() / 8)
                .flat_map(|k| {
                    let lane = k / 2 * 2 + (immediate >> k & 1) as usize;
                    [&x, &y][k % 2][8 * lane..][..8].to_vec()
                })
                .collect(),
            op => x
                .chunks(16)
                .zip(y.chunks(16))
                .flat_map(|(x, y)| in_part(op, x, y, immediate))
                .collect(),
        }
    }

    fn check(mask: &[Option<usize>], width: u32, features: &[Feature]) -> Option<Plan> {
        let mut set = Features::default();
        for &feature in features {
            set.insert(feature);
        }
        let plan = plan_shuffle(mask, width, &set)?;
        let size = width as usize / 8;
        let both: Vec<u16> = (0..2 * (mask.len() * size) as u16).collect();
        let (a, b) = both.split_at(mask.len() * size);
        let result = run(&plan, [a, b]);
        assert_eq!(result.len(), a.len());
        for (i, lane) in mask.iter().enumerate() {
            if let Some(lane) = lane {
                assert_eq!(
                    result[i * size..][..size],
                    both[lane * size..][..size],
                    "{mask:?} {plan:?}"
                );
            }
        }
        Some(plan)
    }

    /// Masks from anywhere, within each 128 bits, the same in each of them, with the lanes in
    /// place, and rotations within 128 bits and over the register, of one or two inputs, some
    /// of their lanes undefined.
    #[test]
    fn random_masks() {
        let mut random = Random(0x9E37_79B9_7F4A_7C15);
        for (bits, features) in [
            (128, SSE2),
            (128, ALL_SSSE3),
            (128, ALL_SSE41),
            (128, ALL_AVX2),
            (128, SKX),
            (128, ICX),
            (256, ALL_AVX2),
            (256, AVX512F),
            (256, SKX),
            (256, ICX),
            (512, AVX512F),
            (512, SKX),
            (512, ICX),
        ] {
            for width in [8, 16, 32, 64] {
                let (lanes, part) = (bits / width, 128 / width);
                for round in 0..360 {
                    let undefined = [0, 0, 20, 60][random.below(4)];
                    let inputs: &[usize] = [&[0][..], &[1], &[0, 1]][random.below(3)];
                    let two = inputs.len() == 2;
                    let shift = random.below(part);
                    let pattern: Vec<(usize, usize)> = (0..part)
                        .map(|_| (inputs[random.below(inputs.len())], random.below(part)))
                        .collect();
                    let mask: Vec<Option<usize>> = (0..lanes)
                        .map(|i| {
                            let (start, at) = (i / part * part, i % part);
                            let input = inputs[random.below(inputs.len())] * lanes;
                            let lane = match round % 6 {
                                0 => input + random.below(lanes),
                                1 => input + start + random.below(part),
                                2 => pattern[at].0 * lanes + start + pattern[at].1,
                                3 => input + i,
                                4 => {
                                    let upper = two && at + shift >= part;
                                    start + (at + shift) % part + if upper { lanes } else { 0 }
                                }
                                _ => (i + shift) % (inputs.len() * lanes),
                            };
                            (!random.chance(undefined)).then_some(lane)
                        })
                        .collect();
                    let plan = check(&mask, width as u32, features);
                    if features.contains(&FeatureSSSE3)
                        && (bits == 128 || width >= 32 || features.contains(&FeatureBWI))
                    {
                        assert!(plan.is_some(), "{mask:?}");
                    }
                }
            }
        }
    }

    /// Two permutes and a blend take any shuffle of qwords.
    #[test]
    fn every_qword_mask() {
        let choices: Vec<Option<usize>> = (0..9).map(|i| (i < 8).then_some(i)).collect();
        for_each_choice(&vec![choices; 4], |mask| {
            let plan = check(mask, 64, ALL_AVX2).expect("a plan");
            assert!(cost(&plan) <= 3, "{mask:?}");
        });
    }

    /// Every unpack and rotation within 128 bits, and every rotation of dwords or qwords over the
    /// register, is one instruction with AVX-512BW.
    #[test]
    fn single_steps() {
        for (bits, width) in [128, 256, 512]
            .into_iter()
            .flat_map(|bits| [8, 16, 32, 64].map(|width| (bits, width)))
        {
            let (lanes, part) = (bits / width, 128 / width);
            let mut masks: Vec<Vec<usize>> = Vec::new();
            for (first, second) in [(0, lanes), (lanes, 0), (0, 0), (lanes, lanes)] {
                for base in [0, part / 2] {
                    let input = |i: usize| if i % 2 == 1 { second } else { first };
                    masks.push(
                        (0..lanes)
                            .map(|i| i / part * part + base + i % part / 2 + input(i))
                            .collect(),
                    );
                }
                for shift in 1..part {
                    let input = |at: usize| if at + shift >= part { second } else { first };
                    masks.push(
                        (0..lanes)
                            .map(|i| i / part * part + (i % part + shift) % part + input(i % part))
                            .collect(),
                    );
                }
            }
            if width >= 32 {
                for shift in 1..lanes {
                    masks.push((shift..shift + lanes).collect());
                }
            }
            for mask in masks {
                let mask: Vec<Option<usize>> = mask.into_iter().map(Some).collect();
                let plan = check(&mask, width as u32, SKX).expect("a plan");
                assert_eq!(cost(&plan), 1, "{mask:?} {plan:?}");
            }
        }
    }

    /// `vshufi64x2` takes two lanes of one register, two of another.
    #[test]
    fn lanes_of_128_bits() {
        for (low, high) in [(0, 0), (0, 4), (4, 0), (4, 4)] {
            for picks in 0..256 {
                let mask: Vec<Option<usize>> = (0..8)
                    .map(|i| {
                        let input = if i < 4 { low } else { high };
                        Some(2 * (input + (picks >> (i / 2 * 2) & 3)) + i % 2)
                    })
                    .collect();
                let plan = check(&mask, 64, AVX512F).expect("a plan");
                assert!(cost(&plan) <= 1, "{mask:?}");
            }
        }
    }

    /// The shapes of the loops the plans were written for, and what they cost.
    #[test]
    fn known_plans() {
        let costs = |mask: Vec<usize>, width: u32| {
            let mask: Vec<Option<usize>> = mask.into_iter().map(Some).collect();
            cost(&check(&mask, width, ALL_AVX2).expect("a plan"))
        };
        // vshufpd and vpermpd; vshufps and vpermq.
        assert_eq!(costs(vec![0, 2, 4, 6], 64), 2);
        assert_eq!(costs((0..16).step_by(2).collect(), 32), 2);
        // vperm2f128 and vshufpd; vperm2i128 and vpalignr.
        assert_eq!(costs((3..7).collect(), 64), 2);
        assert_eq!(costs((7..15).collect(), 32), 2);
        // vpermd, vpshufd, vperm2i128.
        assert_eq!(costs((0..8).rev().collect(), 32), 1);
        assert_eq!(costs((0..8).map(|i| i ^ 1).collect(), 32), 1);
        assert_eq!(costs(vec![0, 1, 4, 5], 64), 1);
        // Bytes reversed in each half, vpshufb, and as a whole, vperm2i128 and vpshufb.
        assert_eq!(costs((0..32).map(|i| i ^ 15).collect(), 8), 1);
        assert_eq!(costs((0..32).rev().collect(), 8), 2);
        // The words of each dword swapped.
        assert_eq!(costs((0..16).map(|i| i ^ 1).collect(), 16), 1);
    }
}
