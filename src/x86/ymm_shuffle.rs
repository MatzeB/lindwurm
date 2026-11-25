//! Plans for shuffles of 256-bit vectors in YMM registers (Python's `x86/isel/ymm_shuffle.py`).
//!
//! `plan_shuffle` takes the mask of a shuffle of two 256-bit vectors `a` and `b` (indices below
//! the lane count pick from `a`, the others from `b`, none for an undefined lane) and the lane
//! width, and returns the cheapest plan it finds, or none: a `vperm2i128` of halves, a `vpermq`
//! or `vpermd` of one input, or one instruction that keeps every lane in its 128-bit half, alone
//! or after a `vperm2i128`, or before a `vpermq`, or two permutes and a blend.
use num_bigint::BigInt;
use std::collections::HashSet;

pub type Mask = Vec<Option<usize>>;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum Plan {
    /// Input `index`: 0 for `a`, 1 for `b`.
    Source(usize),
    /// `vperm2i128 first, second`: result half i is half `halves[i]` of the concatenation.
    Halves {
        first: Box<Plan>,
        second: Box<Plan>,
        halves: (Option<usize>, Option<usize>),
    },
    /// Lane i of the result is lane `lanes[i]` of `source`.
    Permute {
        source: Box<Plan>,
        width: u32,
        lanes: Mask,
    },
    /// One instruction `op` of `first` and `second` with `immediate`, which keeps every lane in
    /// its 128-bit half.
    InLane {
        op: &'static str,
        first: Box<Plan>,
        second: Box<Plan>,
        immediate: BigInt,
        extra: (BigInt, BigInt),
    },
}

fn source(index: usize) -> Plan {
    Plan::Source(index)
}

/// The instructions `plan` takes, each value computed once.
pub fn cost(plan: &Plan) -> usize {
    let mut seen = HashSet::new();
    steps(plan, &mut seen)
}

fn steps(plan: &Plan, seen: &mut HashSet<Plan>) -> usize {
    if matches!(plan, Plan::Source(_)) || seen.contains(plan) {
        return 0;
    }
    seen.insert(plan.clone());
    match plan {
        Plan::Source(_) => 0,
        Plan::Permute { source, .. } => steps(source, seen) + 1,
        Plan::Halves { first, second, .. } => steps(first, seen) + steps(second, seen) + 1,
        Plan::InLane {
            op, first, second, ..
        } => {
            let own = if *op == "shuffled_blend" || *op == "pshufb_or" {
                3
            } else {
                1
            };
            steps(first, seen) + steps(second, seen) + own
        }
    }
}

fn cheapest(candidates: Vec<Plan>) -> Option<Plan> {
    let mut best: Option<(usize, Plan)> = None;
    for plan in candidates {
        let c = cost(&plan);
        if best.as_ref().is_none_or(|(b, _)| c < *b) {
            best = Some((c, plan));
        }
    }
    best.map(|(_, p)| p)
}

/// The cheapest plan for `mask` over two 256-bit inputs of `width`-bit lanes.
pub fn plan_shuffle(mask: &[Option<usize>], width: u32) -> Option<Plan> {
    let lanes = (256 / width) as usize;
    assert_eq!(mask.len(), lanes);
    let mut candidates = Vec::new();
    for coarse_width in [128, 64, 32, 16] {
        if coarse_width <= width {
            continue;
        }
        if let Some(coarse) = coarsen(mask, width, coarse_width)
            && let Some(plan) = make_plan(&coarse, coarse_width)
        {
            candidates.push(plan);
        }
    }
    if let Some(plan) = make_plan(mask, width) {
        candidates.push(plan);
    }
    cheapest(candidates)
}

/// `mask` as one of `coarse`-bit lanes, where it moves groups of lanes that fill such a lane in
/// order.
fn coarsen(mask: &[Option<usize>], width: u32, coarse: u32) -> Option<Mask> {
    let group = (coarse / width) as usize;
    let mut result = Vec::new();
    for chunk in mask.chunks(group) {
        let defined: Vec<(usize, usize)> = chunk
            .iter()
            .enumerate()
            .filter_map(|(i, l)| l.map(|l| (i, l)))
            .collect();
        let Some(&(first_i, first_lane)) = defined.first() else {
            result.push(None);
            continue;
        };
        let base = first_lane as i64 - first_i as i64;
        if base < 0
            || base % group as i64 != 0
            || defined
                .iter()
                .any(|&(i, lane)| lane as i64 != base + i as i64)
        {
            return None;
        }
        result.push(Some(base as usize / group));
    }
    Some(result)
}

fn identity_of(mask: &[Option<usize>], index: usize) -> bool {
    let lanes = mask.len();
    mask.iter()
        .enumerate()
        .all(|(i, l)| l.is_none_or(|l| l == i + index * lanes))
}

fn make_plan(mask: &[Option<usize>], width: u32) -> Option<Plan> {
    let lanes = mask.len();
    if mask.iter().all(Option::is_none) {
        return Some(source(0));
    }
    for index in [0, 1] {
        if identity_of(mask, index) {
            return Some(source(index));
        }
    }
    if width == 128 {
        return Some(Plan::Halves {
            first: Box::new(source(0)),
            second: Box::new(source(1)),
            halves: (mask[0], mask[1]),
        });
    }
    let mut candidates = Vec::new();
    // In order of preference among plans of the same cost: no index vector.
    if let Some(step) = in_lane(mask, width, &source(0), &source(1)) {
        candidates.push(step);
    }
    let sources: HashSet<usize> = mask.iter().flatten().map(|l| l / lanes).collect();
    if sources.len() == 1 && width >= 32 {
        // One input: a permute of its lanes.
        let index = *sources.iter().next().unwrap();
        candidates.push(Plan::Permute {
            source: Box::new(source(index)),
            width,
            lanes: mask.iter().map(|l| l.map(|l| l % lanes)).collect(),
        });
    }
    candidates.extend(halves_then_in_lane(mask, width));
    candidates.extend(in_lane_then_qwords(mask, width));
    if sources.len() == 2 && width >= 32 {
        candidates.push(permutes_and_blend(mask, width));
    }
    cheapest(candidates)
}

fn half_node(halves: (Option<usize>, Option<usize>)) -> Plan {
    let (low, high) = halves;
    for index in [0, 1] {
        if low.is_none_or(|l| l == 2 * index) && high.is_none_or(|h| h == 2 * index + 1) {
            return source(index);
        }
    }
    Plan::Halves {
        first: Box::new(source(0)),
        second: Box::new(source(1)),
        halves,
    }
}

fn halves_then_in_lane(mask: &[Option<usize>], width: u32) -> Vec<Plan> {
    let lanes = mask.len();
    let half = lanes / 2;
    let mut used: [Vec<usize>; 2] = [Vec::new(), Vec::new()];
    for (i, lane) in mask.iter().enumerate() {
        let Some(lane) = lane else { continue };
        let source_half = lane / half;
        if !used[i / half].contains(&source_half) {
            used[i / half].push(source_half);
        }
    }
    if used.iter().any(|h| h.len() > 2) {
        return Vec::new();
    }
    let orders: Vec<Vec<(Option<usize>, Option<usize>)>> = used
        .iter()
        .map(|halves| match halves.len() {
            2 => vec![
                (Some(halves[0]), Some(halves[1])),
                (Some(halves[1]), Some(halves[0])),
            ],
            1 => vec![(Some(halves[0]), None), (None, Some(halves[0]))],
            _ => vec![(None, None)],
        })
        .collect();
    let mut plans = Vec::new();
    for &low in &orders[0] {
        for &high in &orders[1] {
            let first = half_node((low.0, high.0));
            let second = half_node((low.1, high.1));
            let selected = [low, high];
            let mut relative: Mask = Vec::new();
            for (i, lane) in mask.iter().enumerate() {
                let Some(lane) = lane else {
                    relative.push(None);
                    continue;
                };
                let position = i / half;
                let offset = (i / half) * half + lane % half;
                let source_half = lane / half;
                let from_first = selected[position].0 == Some(source_half);
                relative.push(Some(if from_first { offset } else { lanes + offset }));
            }
            if let Some(step) = in_lane(&relative, width, &first, &second)
                && !matches!(step, Plan::Source(_))
            {
                plans.push(step);
            }
        }
    }
    plans
}

fn in_lane_then_qwords(mask: &[Option<usize>], width: u32) -> Vec<Plan> {
    let lanes = mask.len();
    let half = lanes / 2;
    let group = (64 / width) as usize;
    let chunks: Vec<&[Option<usize>]> = mask.chunks(group).collect();
    let mut options: Vec<Vec<Option<usize>>> = Vec::new();
    for chunk in &chunks {
        let positions: HashSet<usize> =
            chunk.iter().flatten().map(|l| (l % lanes) / half).collect();
        match positions.len() {
            0 => options.push(vec![None]),
            1 => {
                let position = *positions.iter().next().unwrap();
                options.push(vec![Some(2 * position), Some(2 * position + 1)]);
            }
            _ => return Vec::new(),
        }
    }
    let mut plans = Vec::new();
    // The product of the options, the last varying fastest.
    let mut slots_list: Vec<Vec<Option<usize>>> = vec![Vec::new()];
    for option in &options {
        let mut next = Vec::new();
        for prefix in &slots_list {
            for &choice in option {
                let mut extended = prefix.clone();
                extended.push(choice);
                next.push(extended);
            }
        }
        slots_list = next;
    }
    for slots in slots_list {
        if slots
            .iter()
            .enumerate()
            .all(|(k, s)| s.is_none_or(|s| s == k))
        {
            continue; // In place: a shuffle within the halves alone.
        }
        let mut inner: Mask = vec![None; lanes];
        let mut fits = true;
        for (chunk, slot) in chunks.iter().zip(&slots) {
            let Some(slot) = slot else { continue };
            for (i, lane) in chunk.iter().enumerate() {
                let place = slot * group + i;
                let Some(lane) = lane else { continue };
                if inner[place].is_some_and(|existing| existing != *lane) {
                    fits = false;
                }
                inner[place] = Some(*lane);
            }
        }
        if !fits {
            continue;
        }
        // Each lane of the inner shuffle stays at its own position in its half.
        let relative: Mask = inner
            .iter()
            .enumerate()
            .map(|(place, lane)| {
                lane.map(|lane| {
                    (place / half) * half + lane % half + if lane >= lanes { lanes } else { 0 }
                })
            })
            .collect();
        let Some(step) = in_lane(&relative, width, &source(0), &source(1)) else {
            continue;
        };
        plans.push(Plan::Permute {
            source: Box::new(step),
            width: 64,
            lanes: slots,
        });
    }
    plans
}

fn permutes_and_blend(mask: &[Option<usize>], width: u32) -> Plan {
    let lanes = mask.len();
    let from_a: Mask = mask.iter().map(|l| l.filter(|&l| l < lanes)).collect();
    let from_b: Mask = mask
        .iter()
        .map(|l| l.filter(|&l| l >= lanes).map(|l| l - lanes))
        .collect();
    let group = (width / 32) as usize;
    let mut immediate = BigInt::from(0);
    for (i, lane) in mask.iter().enumerate() {
        if lane.is_some_and(|l| l >= lanes) {
            immediate |= ((BigInt::from(1) << group) - 1) << (i * group);
        }
    }
    Plan::InLane {
        op: "blend",
        first: Box::new(permute(source(0), width, from_a)),
        second: Box::new(permute(source(1), width, from_b)),
        immediate,
        extra: (BigInt::from(0), BigInt::from(0)),
    }
}

fn permute(plan: Plan, width: u32, lanes: Mask) -> Plan {
    if lanes
        .iter()
        .enumerate()
        .all(|(i, l)| l.is_none_or(|l| l == i))
    {
        return plan;
    }
    Plan::Permute {
        source: Box::new(plan),
        width,
        lanes,
    }
}

fn lane_plan(op: &'static str, first: &Plan, second: &Plan, immediate: impl Into<BigInt>) -> Plan {
    Plan::InLane {
        op,
        first: Box::new(first.clone()),
        second: Box::new(second.clone()),
        immediate: immediate.into(),
        extra: (BigInt::from(0), BigInt::from(0)),
    }
}

/// A step that keeps every lane in its half, for `mask` over `x` and `y`, or none.
fn in_lane(mask: &[Option<usize>], width: u32, x: &Plan, y: &Plan) -> Option<Plan> {
    let lanes = mask.len();
    let half = lanes / 2;
    for (i, lane) in mask.iter().enumerate() {
        if lane.is_some_and(|l| (l % lanes) / half != i / half) {
            return None;
        }
    }
    for (index, plan) in [(0, x), (1, y)] {
        if identity_of(mask, index) {
            return Some(plan.clone());
        }
    }
    match width {
        64 => in_lane_qwords(mask, x, y),
        32 => in_lane_dwords(mask, x, y),
        _ => Some(in_lane_bytes(mask, width, x, y)),
    }
}

/// `vpshufb` by a vector of byte indices into the same half, of one input, or of each and an or of
/// the two.
fn in_lane_bytes(mask: &[Option<usize>], width: u32, x: &Plan, y: &Plan) -> Plan {
    let group = (width / 8) as usize;
    let lanes = mask.len();
    let mut controls = [BigInt::from(0), BigInt::from(0)];
    for (i, lane) in mask.iter().enumerate() {
        for byte in 0..group {
            let position = i * group + byte;
            for (index, control) in controls.iter_mut().enumerate() {
                let selector: u32 = match lane {
                    Some(l) if l / lanes == index => ((l % (lanes / 2)) * group + byte) as u32,
                    _ => 0x80,
                };
                *control |= BigInt::from(selector) << (8 * position);
            }
        }
    }
    let sources: HashSet<usize> = mask.iter().flatten().map(|l| l / lanes).collect();
    if sources.len() == 1 {
        let index = *sources.iter().next().unwrap();
        let chosen = if index == 0 { x } else { y };
        return lane_plan("pshufb", chosen, chosen, controls[index].clone());
    }
    Plan::InLane {
        op: "pshufb_or",
        first: Box::new(x.clone()),
        second: Box::new(y.clone()),
        immediate: controls[0].clone(),
        extra: (controls[1].clone(), BigInt::from(0)),
    }
}

/// `vshufpd`: the low qword of each half from its first operand, the high one from its second.
fn in_lane_qwords(mask: &[Option<usize>], x: &Plan, y: &Plan) -> Option<Plan> {
    let inputs = [x, y];
    for (first, second) in [(0, 1), (1, 0), (0, 0), (1, 1)] {
        let mut immediate = 0u64;
        let mut fits = true;
        for (i, lane) in mask.iter().enumerate() {
            let Some(lane) = lane else { continue };
            if lane / 4 != [first, second][i % 2] {
                fits = false;
                break;
            }
            immediate |= ((lane % 2) as u64) << i;
        }
        if fits {
            return Some(lane_plan(
                "shufpd",
                inputs[first],
                inputs[second],
                immediate,
            ));
        }
    }
    None
}

fn in_lane_dwords(mask: &[Option<usize>], x: &Plan, y: &Plan) -> Option<Plan> {
    let inputs = [x, y];
    if mask
        .iter()
        .enumerate()
        .all(|(i, l)| l.is_none_or(|l| l % 8 == i))
    {
        let immediate: u64 = mask
            .iter()
            .enumerate()
            .filter(|(_, l)| l.is_some_and(|l| l >= 8))
            .map(|(i, _)| 1u64 << i)
            .sum();
        return Some(lane_plan("blend", x, y, immediate));
    }
    // The same choice in both halves: (input, dword of its half) per lane.
    let mut pattern: [Option<(usize, usize)>; 4] = [None; 4];
    for (i, lane) in mask.iter().enumerate() {
        let Some(lane) = lane else { continue };
        let choice = (lane / 8, lane % 4);
        if pattern[i % 4].is_some_and(|p| p != choice) {
            return None;
        }
        pattern[i % 4] = Some(choice);
    }
    let used: HashSet<usize> = pattern.iter().flatten().map(|c| c.0).collect();
    let picks: Vec<usize> = pattern
        .iter()
        .enumerate()
        .map(|(k, c)| c.map_or(k, |c| c.1))
        .collect();
    let immediate: u64 = picks
        .iter()
        .enumerate()
        .map(|(k, &p)| (p as u64) << (2 * k))
        .sum();
    if used.len() == 1 {
        let index = *used.iter().next().unwrap();
        return Some(lane_plan("pshufd", inputs[index], inputs[index], immediate));
    }
    for (first, second) in [(0usize, 1usize), (1, 0)] {
        if pattern
            .iter()
            .enumerate()
            .all(|(k, c)| c.is_none_or(|c| c.0 == [first, first, second, second][k]))
        {
            return Some(lane_plan(
                "shufps",
                inputs[first],
                inputs[second],
                immediate,
            ));
        }
        for (op, base) in [("punpckldq", 0usize), ("punpckhdq", 2)] {
            if pattern
                .iter()
                .enumerate()
                .all(|(k, c)| c.is_none_or(|c| c == ([first, second][k % 2], base + k / 2)))
            {
                return Some(lane_plan(op, inputs[first], inputs[second], 0));
            }
        }
        for shift in [1usize, 2, 3] {
            // The lower part's dwords from `shift` on, then the upper one's.
            if pattern.iter().enumerate().all(|(k, c)| {
                c.is_none_or(|c| {
                    c == if k + shift < 4 {
                        (second, k + shift)
                    } else {
                        (first, k + shift - 4)
                    }
                })
            }) {
                return Some(lane_plan(
                    "palignr",
                    inputs[first],
                    inputs[second],
                    4 * shift as u64,
                ));
            }
        }
    }
    let picks_x: Vec<usize> = pattern
        .iter()
        .enumerate()
        .map(|(k, c)| match c {
            Some(c) if c.0 == 0 => c.1,
            _ => k,
        })
        .collect();
    let picks_y: Vec<usize> = pattern
        .iter()
        .enumerate()
        .map(|(k, c)| match c {
            Some(c) if c.0 == 1 => c.1,
            _ => k,
        })
        .collect();
    let blend: u64 = [0usize, 1]
        .iter()
        .flat_map(|h| {
            pattern
                .iter()
                .enumerate()
                .filter(|(_, c)| c.is_some_and(|c| c.0 == 1))
                .map(move |(k, _)| 1u64 << (k + 4 * h))
        })
        .sum();
    let pack = |picks: &[usize]| -> u64 {
        picks
            .iter()
            .enumerate()
            .map(|(k, &p)| (p as u64) << (2 * k))
            .sum()
    };
    Some(Plan::InLane {
        op: "shuffled_blend",
        first: Box::new(x.clone()),
        second: Box::new(y.clone()),
        immediate: BigInt::from(blend),
        extra: (BigInt::from(pack(&picks_x)), BigInt::from(pack(&picks_y))),
    })
}

/// The lane of the first input, `lanes` lanes of `width` bits and at most 128 bits in all, that a
/// shuffle repeats in all lanes: lane 0, or another one, which a shuffle moves down first.
pub fn lane_splat(mask: &[Option<usize>], width: u32, lanes: u64) -> Option<usize> {
    let used: HashSet<usize> = mask.iter().flatten().copied().collect();
    if used.len() != 1 || u64::from(width) * lanes > 128 {
        return None;
    }
    let lane = *used.iter().next().unwrap();
    ((lane as u64) < lanes).then_some(lane)
}
