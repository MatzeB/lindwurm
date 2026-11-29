//! Tables keyed by the ids of one function's arena: a slot per id, as the ids are dense within
//! the function's [`Context`](super::Context). They take the place of hash maps keyed by ids.
//!
//! Neither table iterates in id order on purpose: where a map was iterated, the order it gave
//! must be kept, and the caller says which order that is (usually a list it already has).
use std::marker::PhantomData;

/// An id of a context's arena, numbered from 0.
pub trait DenseId: Copy {
    fn index(self) -> usize;
}

/// A map from ids to values, a slot per id up to the largest one inserted.
#[derive(Clone, Debug)]
pub struct IdMap<K, V> {
    slots: Vec<Option<V>>,
    len: usize,
    key: PhantomData<fn(K)>,
}

impl<K, V> Default for IdMap<K, V> {
    fn default() -> Self {
        Self {
            slots: Vec::new(),
            len: 0,
            key: PhantomData,
        }
    }
}

impl<K: DenseId, V> IdMap<K, V> {
    pub fn new() -> Self {
        Self::default()
    }
    /// A map with room for the ids below `bound` (a context's count of such ids).
    pub fn with_bound(bound: usize) -> Self {
        let mut slots = Vec::with_capacity(bound);
        slots.resize_with(bound, || None);
        Self {
            slots,
            len: 0,
            key: PhantomData,
        }
    }
    pub fn len(&self) -> usize {
        self.len
    }
    pub fn is_empty(&self) -> bool {
        self.len == 0
    }
    pub fn get(&self, key: &K) -> Option<&V> {
        self.slots.get(key.index()).and_then(Option::as_ref)
    }
    pub fn get_mut(&mut self, key: &K) -> Option<&mut V> {
        self.slots.get_mut(key.index()).and_then(Option::as_mut)
    }
    pub fn contains_key(&self, key: &K) -> bool {
        self.get(key).is_some()
    }
    fn slot(&mut self, key: K) -> &mut Option<V> {
        let index = key.index();
        if index >= self.slots.len() {
            self.slots.resize_with(index + 1, || None);
        }
        &mut self.slots[index]
    }
    /// Set the value of `key`; the previous one.
    pub fn insert(&mut self, key: K, value: V) -> Option<V> {
        let previous = self.slot(key).replace(value);
        if previous.is_none() {
            self.len += 1;
        }
        previous
    }
    pub fn remove(&mut self, key: &K) -> Option<V> {
        let previous = self.slots.get_mut(key.index()).and_then(Option::take);
        if previous.is_some() {
            self.len -= 1;
        }
        previous
    }
    /// The value of `key`, made by `make` if there is none.
    pub fn get_or_insert_with(&mut self, key: K, make: impl FnOnce() -> V) -> &mut V {
        let len = &mut self.len;
        let slot = {
            let index = key.index();
            if index >= self.slots.len() {
                self.slots.resize_with(index + 1, || None);
            }
            &mut self.slots[index]
        };
        slot.get_or_insert_with(|| {
            *len += 1;
            make()
        })
    }
}

impl<K: DenseId, V: Default> IdMap<K, V> {
    /// The value of `key`, a default one if there is none.
    pub fn get_or_default(&mut self, key: K) -> &mut V {
        self.get_or_insert_with(key, V::default)
    }
}

impl<K: DenseId, V> std::ops::Index<&K> for IdMap<K, V> {
    type Output = V;
    fn index(&self, key: &K) -> &V {
        self.get(key).expect("an id of the map")
    }
}

impl<K: DenseId, V> std::ops::IndexMut<&K> for IdMap<K, V> {
    fn index_mut(&mut self, key: &K) -> &mut V {
        self.get_mut(key).expect("an id of the map")
    }
}

impl<K: DenseId, V> FromIterator<(K, V)> for IdMap<K, V> {
    fn from_iter<I: IntoIterator<Item = (K, V)>>(entries: I) -> Self {
        let mut map = Self::new();
        for (key, value) in entries {
            map.insert(key, value);
        }
        map
    }
}

/// A set of ids, a bit per id up to the largest one inserted.
#[derive(Clone, Debug)]
pub struct IdSet<K> {
    words: Vec<u64>,
    len: usize,
    key: PhantomData<fn(K)>,
}

impl<K> Default for IdSet<K> {
    fn default() -> Self {
        Self {
            words: Vec::new(),
            len: 0,
            key: PhantomData,
        }
    }
}

impl<K: DenseId> IdSet<K> {
    pub fn new() -> Self {
        Self::default()
    }
    pub fn with_bound(bound: usize) -> Self {
        Self {
            words: vec![0; bound.div_ceil(64)],
            len: 0,
            key: PhantomData,
        }
    }
    pub fn len(&self) -> usize {
        self.len
    }
    pub fn is_empty(&self) -> bool {
        self.len == 0
    }
    pub fn contains(&self, key: &K) -> bool {
        let index = key.index();
        self.words
            .get(index / 64)
            .is_some_and(|word| word & (1 << (index % 64)) != 0)
    }
    /// Add `key`; whether it was new.
    pub fn insert(&mut self, key: K) -> bool {
        let index = key.index();
        if index / 64 >= self.words.len() {
            self.words.resize(index / 64 + 1, 0);
        }
        let word = &mut self.words[index / 64];
        let bit = 1 << (index % 64);
        let new = *word & bit == 0;
        *word |= bit;
        self.len += usize::from(new);
        new
    }
    /// Remove `key`; whether it was there.
    pub fn remove(&mut self, key: &K) -> bool {
        let index = key.index();
        let Some(word) = self.words.get_mut(index / 64) else {
            return false;
        };
        let bit = 1 << (index % 64);
        let present = *word & bit != 0;
        *word &= !bit;
        self.len -= usize::from(present);
        present
    }
}

impl<K> IdSet<K> {
    /// Add the ids of `other` (a bitwise or).
    pub fn union_with(&mut self, other: &IdSet<K>) {
        if other.words.len() > self.words.len() {
            self.words.resize(other.words.len(), 0);
        }
        for (word, &more) in self.words.iter_mut().zip(&other.words) {
            *word |= more;
        }
        self.len = self.words.iter().map(|w| w.count_ones() as usize).sum();
    }
}

impl<K> PartialEq for IdSet<K> {
    fn eq(&self, other: &Self) -> bool {
        let (short, long) = if self.words.len() <= other.words.len() {
            (&self.words, &other.words)
        } else {
            (&other.words, &self.words)
        };
        self.len == other.len
            && short.iter().zip(long.iter()).all(|(a, b)| a == b)
            && long[short.len()..].iter().all(|&w| w == 0)
    }
}

impl<K: DenseId> FromIterator<K> for IdSet<K> {
    fn from_iter<I: IntoIterator<Item = K>>(keys: I) -> Self {
        let mut set = Self::new();
        for key in keys {
            set.insert(key);
        }
        set
    }
}
