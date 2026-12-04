//! Insertion-ordered maps and sets, as Python's dicts: iteration is in the order of insertion,
//! overwriting a key keeps its place, and removing a key and inserting it again puts it last.

use crate::hash::HashMap;
use std::hash::Hash;

#[derive(Clone, Debug)]
pub struct OrderedMap<K, V> {
    entries: Vec<Option<(K, V)>>,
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

impl<K: Copy + Eq + Hash, V> OrderedMap<K, V> {
    pub fn new() -> Self {
        Self::default()
    }
    pub fn len(&self) -> usize {
        self.index.len()
    }
    pub fn is_empty(&self) -> bool {
        self.index.is_empty()
    }
    pub fn contains_key(&self, key: &K) -> bool {
        self.index.contains_key(key)
    }
    pub fn get(&self, key: &K) -> Option<&V> {
        let at = *self.index.get(key)?;
        self.entries[at].as_ref().map(|(_, v)| v)
    }
    pub fn get_mut(&mut self, key: &K) -> Option<&mut V> {
        let at = *self.index.get(key)?;
        self.entries[at].as_mut().map(|(_, v)| v)
    }
    /// Set `key`: a new key goes last, an existing one keeps its place. Returns the old value.
    pub fn insert(&mut self, key: K, value: V) -> Option<V> {
        if let Some(&at) = self.index.get(&key) {
            let entry = self.entries[at].as_mut().expect("an entry");
            return Some(std::mem::replace(&mut entry.1, value));
        }
        self.index.insert(key, self.entries.len());
        self.entries.push(Some((key, value)));
        None
    }
    pub fn remove(&mut self, key: &K) -> Option<V> {
        let at = self.index.remove(key)?;
        let (_, value) = self.entries[at].take().expect("an entry");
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
        let entries: Vec<_> = std::mem::take(&mut self.entries)
            .into_iter()
            .flatten()
            .collect();
        self.index.clear();
        for (i, (k, _)) in entries.iter().enumerate() {
            self.index.insert(*k, i);
        }
        self.entries = entries.into_iter().map(Some).collect();
        self.head = 0;
    }
    pub fn get_or_insert_with(&mut self, key: K, make: impl FnOnce() -> V) -> &mut V {
        if !self.index.contains_key(&key) {
            self.insert(key, make());
        }
        self.get_mut(&key).expect("an entry")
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

#[derive(Clone, Debug)]
pub struct OrderedSet<K>(OrderedMap<K, ()>);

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

    /// Insertions, removals and first-key takes against a list in insertion order.
    #[test]
    fn iteration_follows_insertion_order_through_removals() {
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
            let key = next(200);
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
            if step % 97 == 0 {
                let entries: Vec<(u64, u64)> = map.iter().map(|(&k, &v)| (k, v)).collect();
                assert_eq!(entries, model);
                assert_eq!(map.len(), model.len());
            }
        }
    }
}
