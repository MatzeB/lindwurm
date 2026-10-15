use std::collections::HashSet;
use std::hash::Hash;

/// Iterative DFS, preserving root and successor order, including overlapping roots.
pub fn pre_and_postorder<N: Copy + Eq + Hash>(
    roots: impl IntoIterator<Item = N>,
    successors: impl Fn(N) -> Vec<N>,
) -> (Vec<N>, Vec<N>) {
    let mut pre = Vec::new();
    let mut post = Vec::new();
    let mut seen = HashSet::new();
    for root in roots {
        if !seen.insert(root) {
            continue;
        }
        pre.push(root);
        let mut stack = vec![(root, successors(root).into_iter())];
        while let Some((node, iter)) = stack.last_mut() {
            if let Some(next) = iter.next() {
                if seen.insert(next) {
                    pre.push(next);
                    stack.push((next, successors(next).into_iter()));
                }
            } else {
                post.push(*node);
                stack.pop();
            }
        }
    }
    (pre, post)
}

pub fn postorder<N: Copy + Eq + Hash>(
    roots: impl IntoIterator<Item = N>,
    successors: impl Fn(N) -> Vec<N>,
) -> Vec<N> {
    pre_and_postorder(roots, successors).1
}
