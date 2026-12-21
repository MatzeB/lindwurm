//! Hash maps and sets with a fast hasher. Keys here are ids and small values, never input an
//! attacker chooses to collide, so the standard SipHash with its random seed buys nothing; this
//! hashes an integer id by its value, as Python hashes an int or an object's identity.

/// A multiply-rotate hasher in the style of rustc's FxHash.
#[derive(Default, Clone, Copy)]
pub struct FastHasher<const MIX_BYTES: bool>(u64);

pub type IdHasher = FastHasher<true>;

impl<const MIX_BYTES: bool> std::hash::Hasher for FastHasher<MIX_BYTES> {
    fn finish(&self) -> u64 {
        self.0
    }
    fn write(&mut self, bytes: &[u8]) {
        let mut chunks = bytes.chunks_exact(8);
        for chunk in &mut chunks {
            self.write_u64(u64::from_le_bytes(chunk.try_into().expect("8 bytes")));
        }
        let rest = chunks.remainder();
        if !rest.is_empty() {
            // Read the ends directly. Overlap is harmless and avoids a
            // variable-length copy for each short name.
            let word = if !MIX_BYTES {
                let mut last = [0u8; 8];
                last[..rest.len()].copy_from_slice(rest);
                u64::from_le_bytes(last)
            } else if let Some(a) = rest.first_chunk::<4>() {
                let b = rest.last_chunk::<4>().unwrap();
                u64::from(u32::from_le_bytes(*a)) | (u64::from(u32::from_le_bytes(*b)) << 32)
            } else if let Some(a) = rest.first_chunk::<2>() {
                u64::from(u16::from_le_bytes(*a)) | (u64::from(rest[rest.len() - 1]) << 16)
            } else {
                u64::from(rest[0])
            };
            self.write_u64(word ^ ((rest.len() as u64) << 56));
        }
        // Hash tables choose a bucket with the low bits. In a short label like
        // bb12345, changing the last digits only changes the high bits of the
        // little-endian word, even after multiplication. Fold the top 14 bits
        // into the bucket index while retaining the low bits for larger tables.
        // Doing this here also covers borrowed slices and composite keys.
        if MIX_BYTES {
            self.0 ^= self.0.rotate_left(14);
        }
    }
    fn write_u8(&mut self, n: u8) {
        self.write_u64(u64::from(n));
    }
    fn write_u16(&mut self, n: u16) {
        self.write_u64(u64::from(n));
    }
    fn write_u32(&mut self, n: u32) {
        self.write_u64(u64::from(n));
    }
    fn write_u64(&mut self, n: u64) {
        self.0 = (self.0.rotate_left(5) ^ n).wrapping_mul(0x517c_c1b7_2722_0a95);
    }
    fn write_usize(&mut self, n: usize) {
        self.write_u64(n as u64);
    }
}

pub type FastBuild = std::hash::BuildHasherDefault<IdHasher>;
pub type HashMap<K, V> = std::collections::HashMap<K, V, FastBuild>;
pub type HashSet<T> = std::collections::HashSet<T, FastBuild>;

// For existing tables where even the iteration order of byte keys is observable.
type PreviousBuild = std::hash::BuildHasherDefault<FastHasher<false>>;
pub(crate) type PreviousMap<K, V> = std::collections::HashMap<K, V, PreviousBuild>;
pub(crate) type PreviousSet<T> = std::collections::HashSet<T, PreviousBuild>;

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bytes::ByteString;
    use std::hash::BuildHasher;

    #[test]
    fn numbered_labels_spread_over_buckets() {
        let build = FastBuild::default();
        let mut buckets = HashSet::default();
        for i in 10000..20000 {
            let label = format!("bb{i}");
            let bytes = ByteString::from(label.as_str());
            let hash = build.hash_one(&bytes);
            assert_eq!(hash, build.hash_one(label.as_bytes()));
            buckets.insert(hash & 0x3fff);
        }
        assert!(buckets.len() > 4096, "{} distinct buckets", buckets.len());
    }
}
