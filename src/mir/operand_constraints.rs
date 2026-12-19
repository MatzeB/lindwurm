//! One logical constraint per operand, with no backing allocation until
//! the first constraint is set. Keep the length even then so the verifier
//! can still detect operands added without a corresponding slot.
use super::Type;
use std::ops::{Index, IndexMut};

#[derive(Clone, Debug)]
pub enum OperandConstraints {
    Unconstrained(usize),
    Dense(Box<[Option<Type>]>),
}

impl Default for OperandConstraints {
    fn default() -> Self {
        Self::Unconstrained(0)
    }
}

impl OperandConstraints {
    pub fn len(&self) -> usize {
        match self {
            Self::Unconstrained(n) => *n,
            Self::Dense(v) => v.len(),
        }
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }

    pub fn get(&self, index: usize) -> Option<&Option<Type>> {
        match self {
            Self::Unconstrained(n) => (index < *n).then_some(&None),
            Self::Dense(v) => v.get(index),
        }
    }

    /// For passes that change only constraints already present.
    pub(crate) fn stored_mut(&mut self) -> &mut [Option<Type>] {
        match self {
            Self::Unconstrained(_) => &mut [],
            Self::Dense(v) => v,
        }
    }

    pub fn push(&mut self, slot: Option<Type>) {
        match self {
            Self::Unconstrained(n) if slot.is_none() => *n += 1,
            Self::Unconstrained(n) => {
                let mut v = Vec::with_capacity(*n + 1);
                v.resize(*n, None);
                v.push(slot);
                *self = Self::Dense(v.into_boxed_slice());
            }
            Self::Dense(v) => {
                let mut slots = std::mem::take(v).into_vec();
                slots.push(slot);
                *v = slots.into_boxed_slice();
            }
        }
    }

    pub(crate) fn to_vec(&self) -> Vec<Option<Type>> {
        match self {
            Self::Unconstrained(n) => vec![None; *n],
            Self::Dense(v) => v.to_vec(),
        }
    }

    pub fn iter(&self) -> <&Self as IntoIterator>::IntoIter {
        self.into_iter()
    }

    pub(crate) fn remap(&mut self, mapping: &[Option<usize>]) {
        let mut next = Self::Unconstrained(mapping.iter().flatten().count());
        if let Self::Dense(v) = self {
            for (old, new) in mapping.iter().enumerate() {
                if let Some(i) = new
                    && v[old].is_some()
                {
                    next[*i] = v[old].take();
                }
            }
        }
        *self = next;
    }
}

impl PartialEq for OperandConstraints {
    fn eq(&self, other: &Self) -> bool {
        match (self, other) {
            (Self::Unconstrained(a), Self::Unconstrained(b)) => a == b,
            (Self::Dense(a), Self::Dense(b)) => a == b,
            _ => self.iter().eq(other),
        }
    }
}

impl Index<usize> for OperandConstraints {
    type Output = Option<Type>;
    fn index(&self, index: usize) -> &Self::Output {
        self.get(index).expect("operand constraint")
    }
}
impl IndexMut<usize> for OperandConstraints {
    fn index_mut(&mut self, index: usize) -> &mut Self::Output {
        if let Self::Unconstrained(n) = self {
            *self = Self::Dense(vec![None; *n].into_boxed_slice());
        }
        &mut self.stored_mut()[index]
    }
}

impl<'a> IntoIterator for &'a OperandConstraints {
    type Item = &'a Option<Type>;
    type IntoIter =
        std::iter::Chain<std::slice::Iter<'a, Option<Type>>, std::iter::RepeatN<Self::Item>>;
    fn into_iter(self) -> Self::IntoIter {
        let (stored, n): (&[_], _) = match self {
            OperandConstraints::Dense(v) => (v, 0),
            OperandConstraints::Unconstrained(n) => (&[], *n),
        };
        stored.iter().chain(std::iter::repeat_n(&None, n))
    }
}

impl IntoIterator for OperandConstraints {
    type Item = Option<Type>;
    type IntoIter =
        std::iter::Chain<std::vec::IntoIter<Self::Item>, std::iter::RepeatN<Self::Item>>;
    fn into_iter(self) -> Self::IntoIter {
        let (stored, n) = match self {
            Self::Dense(v) => (v.into_vec(), 0),
            Self::Unconstrained(n) => (Vec::new(), n),
        };
        stored.into_iter().chain(std::iter::repeat_n(None, n))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn logical_slots_survive_writes_and_remaps() {
        let mut slots = OperandConstraints::default();
        for _ in 0..7 {
            slots.push(None);
        }
        assert!(matches!(slots, OperandConstraints::Unconstrained(7)));
        assert_eq!(slots.get(6), Some(&None));
        assert_eq!(slots.get(7), None);
        assert_eq!(slots.clone().into_iter().collect::<Vec<_>>(), vec![None; 7]);
        let mut written = slots.clone();
        written[3] = Some(Type::State);
        assert_eq!(slots[3], None);
        written[3] = None;
        assert_eq!(slots, written);
        slots.push(Some(Type::State));
        slots.push(None);
        slots.remap(&[None, None, None, None, None, None, None, Some(1), Some(0)]);
        assert_eq!(slots[1], Some(Type::State));
        slots.remap(&[Some(0), None]);
        assert!(matches!(slots, OperandConstraints::Unconstrained(1)));
    }
}
