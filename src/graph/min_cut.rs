use std::collections::{BTreeMap, BTreeSet, VecDeque};
pub const INFINITE: u64 = 1 << 60;

fn add(capacity: &mut [BTreeMap<usize, u64>], a: usize, b: usize, cost: u64) {
    let old = capacity[a].get(&b).copied().unwrap_or(0);
    capacity[a].insert(b, old.checked_add(cost).expect("cut capacity overflow"));
    capacity[b].entry(a).or_default();
}

/// Minimum-cost two-way partition. Free ties go to the first side.
/// Costs are (first, second); a directed pair costs when a is first and b second.
pub fn second_side(costs: &[(u64, u64)], pairs: &[(usize, usize, u64)]) -> BTreeSet<usize> {
    let n = costs.len();
    let (source, sink) = (n, n + 1);
    let mut cap = vec![BTreeMap::new(); n + 2];
    for (i, &(first, second)) in costs.iter().enumerate() {
        if second > 0 {
            add(&mut cap, source, i, second);
        }
        if first > 0 {
            add(&mut cap, i, sink, first);
        }
    }
    for &(a, b, c) in pairs {
        assert!(a < n && b < n);
        if c > 0 {
            add(&mut cap, a, b, c);
        }
    }
    loop {
        let mut parent = vec![None; n + 2];
        parent[source] = Some(source);
        let mut queue = VecDeque::from([source]);
        while let Some(a) = queue.pop_front() {
            for (&b, &left) in &cap[a] {
                if left > 0 && parent[b].is_none() {
                    parent[b] = Some(a);
                    queue.push_back(b);
                }
            }
            if parent[sink].is_some() {
                break;
            }
        }
        if parent[sink].is_none() {
            break;
        }
        let mut flow = u64::MAX;
        let mut b = sink;
        while b != source {
            let a = parent[b].unwrap();
            flow = flow.min(cap[a][&b]);
            b = a;
        }
        b = sink;
        while b != source {
            let a = parent[b].unwrap();
            *cap[a].get_mut(&b).unwrap() -= flow;
            let reverse = cap[b].get_mut(&a).unwrap();
            *reverse = reverse
                .checked_add(flow)
                .expect("residual capacity overflow");
            b = a;
        }
    }
    let mut reaching = BTreeSet::from([sink]);
    let mut stack = vec![sink];
    while let Some(b) = stack.pop() {
        for &a in cap[b].keys() {
            if cap[a][&b] > 0 && reaching.insert(a) {
                stack.push(a);
            }
        }
    }
    reaching.retain(|&i| i < n);
    reaching
}
