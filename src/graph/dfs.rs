use crate::hash::HashSet;
use std::hash::Hash;

/// Iterative DFS, preserving root and successor order, including overlapping roots.
pub fn pre_and_postorder<N: Copy + Eq + Hash, I: IntoIterator<Item = N>>(
    roots: impl IntoIterator<Item = N>,
    successors: impl Fn(N) -> I,
) -> (Vec<N>, Vec<N>) {
    let mut post = Vec::new();
    let pre = depth_first(roots, successors, |_, _| {}, |node| post.push(node));
    (pre, post)
}

pub fn postorder<N: Copy + Eq + Hash, I: IntoIterator<Item = N>>(
    roots: impl IntoIterator<Item = N>,
    successors: impl Fn(N) -> I,
) -> Vec<N> {
    pre_and_postorder(roots, successors).1
}

/// The DFS of [`pre_and_postorder`]: returns the preorder, and reports each tree edge (parent,
/// child) as the walk takes it and each node as it finishes.
pub(crate) fn depth_first<N: Copy + Eq + Hash, I: IntoIterator<Item = N>>(
    roots: impl IntoIterator<Item = N>,
    successors: impl Fn(N) -> I,
    mut tree_edge: impl FnMut(N, N),
    mut finish: impl FnMut(N),
) -> Vec<N> {
    let mut pre = Vec::new();
    let mut seen = HashSet::default();
    for root in roots {
        if !seen.insert(root) {
            continue;
        }
        pre.push(root);
        let mut stack = vec![(root, successors(root).into_iter())];
        while let Some((node, iter)) = stack.last_mut() {
            if let Some(next) = iter.next() {
                if seen.insert(next) {
                    let parent = *node;
                    tree_edge(parent, next);
                    pre.push(next);
                    stack.push((next, successors(next).into_iter()));
                }
            } else {
                finish(*node);
                stack.pop();
            }
        }
    }
    pre
}
