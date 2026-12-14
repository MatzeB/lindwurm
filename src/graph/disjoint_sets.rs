//! Disjoint sets of hashable nodes (union-find) (Python's `graph/disjoint_sets.py`).
//!
//! `sets.union(a, b)` puts the sets of `a` and `b` together and `sets.find(a)` names the set `a`
//! is in: two nodes are in one set where `find()` gives the same node. A node nothing was joined to
//! is a set of its own. Which member names a set follows the order of the unions, so iterate the
//! nodes, never the names, where the order can reach output.
use crate::hash::HashMap;
use std::hash::Hash;

#[derive(Debug)]
pub struct DisjointSets<T> {
    parent: HashMap<T, T>,
}

impl<T> Default for DisjointSets<T> {
    fn default() -> Self {
        Self {
            parent: HashMap::default(),
        }
    }
}

impl<T: Copy + Eq + Hash> DisjointSets<T> {
    pub fn find(&mut self, node: T) -> T {
        let mut root = node;
        while let Some(&parent) = self.parent.get(&root) {
            root = parent;
        }
        let mut current = node;
        while let Some(parent) = self.parent.get_mut(&current) {
            current = std::mem::replace(parent, root);
            if current == root {
                break;
            }
        }
        root
    }

    pub fn union(&mut self, a: T, b: T) {
        let (first, second) = (self.find(a), self.find(b));
        if first != second {
            self.parent.insert(first, second);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unions_name_one_set() {
        let mut sets = DisjointSets::default();
        for (a, b) in [(1, 2), (3, 4), (2, 3)] {
            sets.union(a, b);
        }
        let name = sets.find(1);
        assert!([2, 3, 4].iter().all(|&n| sets.find(n) == name));
        assert_eq!(sets.find(5), 5);
    }
}
