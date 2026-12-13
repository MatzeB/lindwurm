//! Insertion-ordered maps and sets, as Python's dicts: iteration is in the order of insertion,
//! overwriting a key keeps its place, and removing a key and inserting it again puts it last.
//!
//! A map of up to [`SMALL`] entries has no hash table: its keys are compared one by one. The
//! allocator keeps several maps per block, most of them of a few values, and a table costs more
//! memory than the entries it finds.

use crate::hash::HashMap;
use std::hash::Hash;

/// The most entries a map without a hash table has. Measured on sqlite3 and on a function of
/// 9,000 blocks, with limits from 0 to 32: 8 to 16 take the fewest instructions, fewer than a
/// table for every map, and 16 mostly the least memory of those.
const SMALL: usize = 16;

#[derive(Debug)]
pub struct OrderedMap<K, V> {
    /// Without removed entries while there is no table.
    entries: Vec<Option<(K, V)>>,
    /// The place of each key in `entries`; empty for a map that has no table.
    index: HashMap<K, usize>,
    /// No entry before this one is left: taking the first key again and again does not walk
    /// over the removed ones each time.
    head: usize,
}

impl<K, V> Default for OrderedMap<K, V> {
    fn default() -> Self {
        Self {
            entries: Vec::new(),
            index: HashMap::default(),
            head: 0,
        }
    }
}

impl<K: Copy + Eq + Hash, V: Clone> Clone for OrderedMap<K, V> {
    /// The copy has no place for removed entries, and a table only if it needs one.
    fn clone(&self) -> Self {
        let mut entries = Vec::with_capacity(self.len());
        entries.extend(
            self.entries[self.head..]
                .iter()
                .filter(|e| e.is_some())
                .cloned(),
        );
        let mut map = Self {
            entries,
            index: HashMap::default(),
            head: 0,
        };
        if map.entries.len() > SMALL {
            map.make_index();
        }
        map
    }
}

impl<K: Copy + Eq + Hash, V> OrderedMap<K, V> {
    pub fn new() -> Self {
        Self::default()
    }
    pub fn len(&self) -> usize {
        if self.index.is_empty() {
            self.entries.len()
        } else {
            self.index.len()
        }
    }
    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }
    /// The place of `key` in `entries`.
    fn find(&self, key: &K) -> Option<usize> {
        if self.index.is_empty() {
            self.entries
                .iter()
                .position(|entry| matches!(entry, Some((k, _)) if k == key))
        } else {
            self.index.get(key).copied()
        }
    }
    /// Make the table for `entries`, none of which is removed.
    fn make_index(&mut self) {
        self.index.reserve(self.entries.len());
        for (i, (k, _)) in self.entries.iter().flatten().enumerate() {
            self.index.insert(*k, i);
        }
    }
    pub fn contains_key(&self, key: &K) -> bool {
        self.find(key).is_some()
    }
    pub fn get(&self, key: &K) -> Option<&V> {
        let at = self.find(key)?;
        self.entries[at].as_ref().map(|(_, v)| v)
    }
    pub fn get_mut(&mut self, key: &K) -> Option<&mut V> {
        let at = self.find(key)?;
        self.entries[at].as_mut().map(|(_, v)| v)
    }
    /// Set `key`: a new key goes last, an existing one keeps its place. Returns the old value.
    pub fn insert(&mut self, key: K, value: V) -> Option<V> {
        if let Some(at) = self.find(&key) {
            let entry = self.entries[at].as_mut().expect("an entry");
            return Some(std::mem::replace(&mut entry.1, value));
        }
        if !self.index.is_empty() {
            self.index.insert(key, self.entries.len());
        }
        self.entries.push(Some((key, value)));
        if self.index.is_empty() && self.entries.len() > SMALL {
            self.make_index();
        }
        None
    }
    pub fn remove(&mut self, key: &K) -> Option<V> {
        if self.index.is_empty() {
            let at = self.find(key)?;
            return self.entries.remove(at).map(|(_, value)| value);
        }
        let at = self.index.remove(key)?;
        let (_, value) = self.entries[at].take().expect("an entry");
        if self.index.is_empty() {
            self.entries.clear();
            self.head = 0;
            return Some(value);
        }
        if at == self.head {
            while self.head < self.entries.len() && self.entries[self.head].is_none() {
                self.head += 1;
            }
        }
        if self.entries.len() > 32 && self.entries.len() > 2 * self.index.len() {
            self.compact();
        }
        Some(value)
    }
    fn compact(&mut self) {
        self.entries.retain(Option::is_some);
        self.head = 0;
        self.index.clear();
        if self.entries.len() > SMALL {
            self.make_index();
        }
    }
    pub fn get_or_insert_with(&mut self, key: K, make: impl FnOnce() -> V) -> &mut V {
        let at = match self.find(&key) {
            Some(at) => at,
            None => {
                self.insert(key, make());
                self.entries.len() - 1
            }
        };
        let (_, value) = self.entries[at].as_mut().expect("an entry");
        value
    }
    pub fn clear(&mut self) {
        self.entries.clear();
        self.index.clear();
        self.head = 0;
    }
    pub fn iter(&self) -> impl Iterator<Item = (&K, &V)> {
        self.entries[self.head..]
            .iter()
            .flatten()
            .map(|(k, v)| (k, v))
    }
    pub fn iter_mut(&mut self) -> impl Iterator<Item = (&K, &mut V)> {
        self.entries[self.head..]
            .iter_mut()
            .flatten()
            .map(|(k, v)| (&*k, v))
    }
    pub fn keys(&self) -> impl Iterator<Item = K> + '_ {
        self.entries[self.head..].iter().flatten().map(|(k, _)| *k)
    }
    pub fn values(&self) -> impl Iterator<Item = &V> {
        self.entries[self.head..].iter().flatten().map(|(_, v)| v)
    }
}

impl<K: Copy + Eq + Hash, V> std::ops::Index<&K> for OrderedMap<K, V> {
    type Output = V;
    fn index(&self, key: &K) -> &V {
        self.get(key).expect("a key of the map")
    }
}

impl<K: Copy + Eq + Hash, V> FromIterator<(K, V)> for OrderedMap<K, V> {
    fn from_iter<I: IntoIterator<Item = (K, V)>>(iter: I) -> Self {
        let mut map = Self::new();
        for (k, v) in iter {
            map.insert(k, v);
        }
        map
    }
}

#[derive(Debug)]
pub struct OrderedSet<K>(OrderedMap<K, ()>);

impl<K: Copy + Eq + Hash> Clone for OrderedSet<K> {
    fn clone(&self) -> Self {
        Self(self.0.clone())
    }
}

impl<K> Default for OrderedSet<K> {
    fn default() -> Self {
        Self(OrderedMap::default())
    }
}

impl<K: Copy + Eq + Hash> OrderedSet<K> {
    pub fn new() -> Self {
        Self::default()
    }
    pub fn len(&self) -> usize {
        self.0.len()
    }
    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }
    pub fn contains(&self, key: &K) -> bool {
        self.0.contains_key(key)
    }
    /// Whether the key is new.
    pub fn insert(&mut self, key: K) -> bool {
        self.0.insert(key, ()).is_none()
    }
    pub fn remove(&mut self, key: &K) -> bool {
        self.0.remove(key).is_some()
    }
    pub fn clear(&mut self) {
        self.0.clear();
    }
    pub fn iter(&self) -> impl Iterator<Item = K> + '_ {
        self.0.keys()
    }
}

impl<K: Copy + Eq + Hash> FromIterator<K> for OrderedSet<K> {
    fn from_iter<I: IntoIterator<Item = K>>(iter: I) -> Self {
        let mut set = Self::new();
        for k in iter {
            set.insert(k);
        }
        set
    }
}

#[cfg(test)]
mod tests {
    use super::OrderedMap;

    /// Insertions, removals and first-key takes against a list in insertion order, for maps
    /// with a hash table, without one, and changing between the two.
    #[test]
    fn iteration_follows_insertion_order_through_removals() {
        for keys in [4, 12, 24, 200] {
            follow_a_list(keys);
        }
    }

    fn follow_a_list(keys: u64) {
        let mut state = 0x2545_f491_4f6c_dd1d_u64;
        let mut next = move |bound: u64| {
            state ^= state << 13;
            state ^= state >> 7;
            state ^= state << 17;
            state % bound
        };
        let mut map: OrderedMap<u64, u64> = OrderedMap::new();
        let mut model: Vec<(u64, u64)> = Vec::new();
        for step in 0..20_000 {
            let key = next(keys);
            match next(4) {
                0 | 1 => {
                    map.insert(key, step);
                    match model.iter_mut().find(|(k, _)| *k == key) {
                        Some(entry) => entry.1 = step,
                        None => model.push((key, step)),
                    }
                }
                2 => {
                    map.remove(&key);
                    model.retain(|(k, _)| *k != key);
                }
                _ => {
                    let first = map.keys().next();
                    if let Some(first) = first {
                        map.remove(&first);
                        assert_eq!(model.remove(0).0, first);
                    }
                }
            }
            let found = model.iter().find(|(k, _)| *k == key).map(|(_, v)| v);
            assert_eq!(map.get(&key), found);
            assert_eq!(map.len(), model.len());
            assert_eq!(map.is_empty(), model.is_empty());
            if step % 97 == 0 {
                if step % 2 == 0 {
                    map = map.clone();
                }
                let entries: Vec<(u64, u64)> = map.iter().map(|(&k, &v)| (k, v)).collect();
                assert_eq!(entries, model);
            }
        }
    }
}
